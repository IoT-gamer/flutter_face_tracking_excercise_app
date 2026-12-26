import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bloc/bloc.dart';
import 'package:camera/camera.dart';
import 'package:circular_buffer/circular_buffer.dart';
import 'package:equatable/equatable.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../constants/constants.dart';
import '../device/mlkit_face_camera_repository.dart';
import '../models/face_tracking_session.dart';
import '../services/fft_service.dart';
import '../services/model_service.dart';
import '../services/prototype_matcher_service.dart';
import '../utils/outlier_detection_utils.dart';

part 'face_detection_state.dart';

class FaceDetectionCubit extends Cubit<FaceDetectionState> {
  FaceDetectionCubit({
    required MLKITFaceCameraRepository mlkitFaceCameraRepository,
    required ModelService modelService,
  }) : _mlkitFaceCameraRepository = mlkitFaceCameraRepository,
       _modelService = modelService,
       _fftService = FFTService(),
       _prototypeMatcher = PrototypeMatcherService(),
       _hysteresis = ActivityHysteresis(),
       super(FaceDetectionState.initial());

  final MLKITFaceCameraRepository _mlkitFaceCameraRepository;
  final ModelService _modelService;
  final FFTService _fftService;
  final PrototypeMatcherService _prototypeMatcher;
  final ActivityHysteresis _hysteresis;

  StreamSubscription? _faceDetectionStreamSubscription;
  CameraController? _cameraController;
  late File _dataFile;
  late double _screenWidth;
  late double _screenHeight;

  Timer? _predictionTimer;
  Timer? _fftTimer;
  Timer? _recordingTimer;
  Timer? _timeoutTimer;
  Timer? _calibrationTickTimer;

  final List<List<double>> _calibrationBuffer = [];

  static const String _faceDataFilename = AppConstants.faceDataFilename;

  // Get path for saving face detection result
  Future<String?> get _localPath async {
    final directory = await getExternalStorageDirectory();
    print('directory path: ${directory?.path}');
    return directory?.path;
  }

  // Get unified data file for saving face detection results
  Future<File> get _localDataFile async {
    final path = await _localPath;
    return File('$path/$_faceDataFilename');
  }

  // Load saved 10-second calibration prototypes from local storage
  Future<void> _loadSavedPrototypes() async {
    await _prototypeMatcher.loadPrototypes();
    final names = _prototypeMatcher.prototypes.map((p) => p.name).toList();
    if (names.isEmpty) return;

    final firstProto = _prototypeMatcher.prototypes.first;
    emit(
      state.copyWith(
        savedPrototypes: names,
        modelAvailable: true,
        modelLoaded: true,
        calibratedGrid: firstProto.displayGrid,
        matchedPrototypeName: firstProto.name,
        matchThreshold: firstProto.threshold,
      ),
    );
  }

  // Check if offline TFLite model is available and load it (fallback when no prototypes exist)
  Future<void> checkModelAvailability() async {
    try {
      final isAvailable = await _modelService.areModelsInAssets();
      emit(
        state.copyWith(
          modelAvailable: isAvailable || _prototypeMatcher.hasPrototypes,
        ),
      );

      if (isAvailable) {
        final isLoaded = await _modelService.initialize();
        emit(
          state.copyWith(
            modelLoaded: isLoaded || _prototypeMatcher.hasPrototypes,
            statusMessage: isLoaded
                ? 'Model loaded successfully'
                : 'Failed to load model',
          ),
        );

        if (isLoaded) {
          Future.delayed(
            const Duration(seconds: AppConstants.statusMessageDuration),
            () {
              if (!isClosed) emit(state.copyWith(statusMessage: ''));
            },
          );
        }
      }
    } catch (e) {
      emit(
        state.copyWith(
          error: 'Error checking model availability: ${e.toString()}',
          modelAvailable: _prototypeMatcher.hasPrototypes,
          modelLoaded: _prototypeMatcher.hasPrototypes,
        ),
      );
    }
  }

  // Helper method to get a deep-copied List from CircularBuffer
  List<List<double>> _queueToList(CircularBuffer<List<double>> queue) {
    final result = <List<double>>[];
    for (var i = 0; i < queue.length; i++) {
      result.add(List<double>.from(queue[i]));
    }
    return result;
  }

  // Extract 2D [x, y] pairs for TFLite fallback, MAD outlier viz, and JSON export
  List<List<double>> _extractXY(List<List<double>> frames) {
    return frames.map((p) => <double>[p[0], p[1]]).toList();
  }

  // Start periodic predictions (runs for prototypes, active calibration, or offline model)
  void startPeriodicPredictions() {
    if (_predictionTimer == null &&
        (state.modelLoaded ||
            _prototypeMatcher.hasPrototypes ||
            state.isCalibrating)) {
      _predictionTimer = Timer.periodic(
        const Duration(milliseconds: 350),
        (_) => _makePrediction(),
      );
    }
  }

  // Start periodic FFT computations
  void startPeriodicFFT() {
    if (_fftTimer == null) {
      _fftTimer = Timer.periodic(
        const Duration(milliseconds: 750),
        (_) => _computeFFT(),
      );
    }
  }

  // Stop periodic predictions
  void stopPeriodicPredictions() {
    _predictionTimer?.cancel();
    _predictionTimer = null;
  }

  // Stop periodic FFT computations
  void stopPeriodicFFT() {
    _fftTimer?.cancel();
    _fftTimer = null;
  }

  // Compare original and filtered coordinates to find outliers
  List<bool> _findAdjustedPoints(
    List<List<double>> original,
    List<List<double>> filtered,
  ) {
    final adjustedPoints = List<bool>.filled(original.length, false);
    if (original.isEmpty || filtered.isEmpty) {
      return adjustedPoints;
    }

    const double epsilon = 0.0001;
    for (int i = 0; i < original.length && i < filtered.length; i++) {
      final double xDiff = (original[i][0] - filtered[i][0]).abs();
      final double yDiff = (original[i][1] - filtered[i][1]).abs();
      adjustedPoints[i] = xDiff > epsilon || yDiff > epsilon;
    }
    return adjustedPoints;
  }

  // Reset outlier statistics
  void resetOutlierStats() {
    emit(
      state.copyWith(
        totalPoints: 0,
        totalOutliersDetected: 0,
        currentOutliers: 0,
        outlierPercentage: 0.0,
      ),
    );
  }

  // Extract X coordinates from a list of [x, y] coordinate pairs
  List<double> _extractXCoordinates(List<List<double>> coordinates) {
    return coordinates.map((point) => point[0]).toList();
  }

  // Compute FFT on the filtered coordinates
  Future<void> _computeFFT() async {
    if (state.filteredCoordinates.length < 20) return;

    try {
      final xCoordinates = _extractXCoordinates(state.filteredCoordinates);
      final fftResults = await _fftService.computeDominantFrequency(
        xCoordinates,
        AppConstants.cameraFps,
      );

      if (isClosed) return;
      emit(
        state.copyWith(
          dominantFrequency: fftResults['dominantFrequency'],
          maxAmplitude: fftResults['maxAmplitude'],
          frequencies: List<double>.from(fftResults['frequencies']),
          amplitudes: List<double>.from(fftResults['amplitudes']),
        ),
      );
    } catch (e) {
      print('Error computing FFT: $e');
    }
  }

  // Toggle frequency chart visibility
  void toggleFrequencyChart() {
    if (state.dominantFrequency > 0.0 || state.showFrequencyChart) {
      emit(state.copyWith(showFrequencyChart: !state.showFrequencyChart));
    }
  }

  // Toggle live vs. calibrated trajectory overlay
  void toggleTrajectoryOverlay() {
    emit(state.copyWith(showTrajectoryOverlay: !state.showTrajectoryOverlay));
  }

  // Toggle outlier visualization
  void toggleOutlierVisualization() {
    emit(
      state.copyWith(showOutlierVisualization: !state.showOutlierVisualization),
    );
  }

  // Start a 10-second on-device calibration capture for a custom machine
  Future<void> calibrateCustomMachine(String machineName) async {
    if (state.isCalibrating) return;
    final trimmed = machineName.trim();
    if (trimmed.isEmpty) return;

    _calibrationBuffer.clear();
    int secondsLeft = 10;

    emit(
      state.copyWith(
        isCalibrating: true,
        calibrationSecondsLeft: secondsLeft,
        calibratingMachineName: trimmed,
        showTrajectoryOverlay: true,
        statusMessage: 'Start "$trimmed" now — capturing 10s...',
      ),
    );

    startPeriodicPredictions();

    _calibrationTickTimer?.cancel();
    _calibrationTickTimer = Timer.periodic(const Duration(seconds: 1), (
      timer,
    ) async {
      secondsLeft--;
      if (secondsLeft > 0) {
        if (!isClosed) {
          emit(state.copyWith(calibrationSecondsLeft: secondsLeft));
        }
        return;
      }

      timer.cancel();
      _calibrationTickTimer = null;

      try {
        final proto = await _prototypeMatcher.calibrateFromRecording(
          name: trimmed,
          rawFrames: List<List<double>>.from(_calibrationBuffer),
          fallbackFps: AppConstants.cameraFps,
        );
        _hysteresis.reset();

        if (!isClosed) {
          emit(
            state.copyWith(
              isCalibrating: false,
              calibrationSecondsLeft: 0,
              calibratingMachineName: '',
              savedPrototypes: _prototypeMatcher.prototypes
                  .map((p) => p.name)
                  .toList(),
              modelAvailable: true,
              modelLoaded: true,
              calibratedGrid: proto.displayGrid,
              matchedPrototypeName: proto.name,
              matchThreshold: proto.threshold,
              statusMessage: 'Calibrated "${proto.name}"!',
            ),
          );
        }
      } catch (e) {
        if (!isClosed) {
          emit(
            state.copyWith(
              isCalibrating: false,
              calibrationSecondsLeft: 0,
              calibratingMachineName: '',
              statusMessage: 'Calibration failed: $e',
            ),
          );
        }
      }

      Future.delayed(
        const Duration(seconds: AppConstants.statusMessageDuration),
        () {
          if (!isClosed) emit(state.copyWith(statusMessage: ''));
        },
      );
    });
  }

  // Delete a saved calibrated machine prototype
  Future<void> deletePrototype(String name) async {
    await _prototypeMatcher.deletePrototype(name);
    final remaining = _prototypeMatcher.prototypes;
    final remainingNames = remaining.map((p) => p.name).toList();
    _hysteresis.reset();

    final hasOfflineModel = _modelService.isModelLoaded;
    emit(
      state.copyWith(
        savedPrototypes: remainingNames,
        modelAvailable: remaining.isNotEmpty || hasOfflineModel,
        modelLoaded: remaining.isNotEmpty || hasOfflineModel,
        calibratedGrid: remaining.isNotEmpty
            ? remaining.first.displayGrid
            : const [],
        matchedPrototypeName: remaining.isNotEmpty ? remaining.first.name : '',
        matchThreshold: remaining.isNotEmpty ? remaining.first.threshold : 0.0,
        statusMessage: 'Removed "$name"',
      ),
    );

    Future.delayed(
      const Duration(seconds: AppConstants.statusMessageDuration),
      () {
        if (!isClosed) emit(state.copyWith(statusMessage: ''));
      },
    );
  }

  // Run periodic prediction via few-shot prototype matcher (preferred) or TFLite fallback
  Future<void> _makePrediction() async {
    if ((!state.modelLoaded &&
            !_prototypeMatcher.hasPrototypes &&
            !state.isCalibrating) ||
        state.queue.isEmpty) {
      return;
    }

    try {
      final originalFrames = _queueToList(state.queue);
      if (originalFrames.length < 10) return;

      // Keep 2D MAD filtering updated for OutlierVisualizationWidget and FFTService
      final originalXY = _extractXY(originalFrames);
      final filteredXY = OutlierDetectionUtils.filterOutliersMAD(
        originalXY.map((p) => List<double>.from(p)).toList(),
        threshold: AppConstants.madOutlierThreshold,
      );
      final adjustedPoints = _findAdjustedPoints(originalXY, filteredXY);

      final int currentOutliers = adjustedPoints
          .where((adjusted) => adjusted)
          .length;
      final int newTotalPoints = state.totalPoints + originalXY.length;
      final int newTotalOutliers =
          state.totalOutliersDetected + currentOutliers;
      final double newOutlierPercentage = newTotalPoints > 0
          ? (newTotalOutliers / newTotalPoints * 100)
          : 0.0;

      // Primary path: on-device few-shot butterfly prototype matcher
      if (_prototypeMatcher.hasPrototypes || state.isCalibrating) {
        final match = await _prototypeMatcher.matchWindow(
          originalFrames,
          fallbackFps: AppConstants.cameraFps,
        );
        if (isClosed) return;

        final String smoothedActivity = _prototypeMatcher.hasPrototypes
            ? _hysteresis.update(match)
            : state.currentActivity;

        emit(
          state.copyWith(
            currentActivity: smoothedActivity,
            confidenceScore: match.confidence,
            dominantFrequency: match.cadenceHz > 0
                ? match.cadenceHz
                : state.dominantFrequency,
            liveTrajectory: match.liveTrajectory,
            calibratedGrid: match.calibratedGrid.isNotEmpty
                ? match.calibratedGrid
                : state.calibratedGrid,
            matchedPrototypeName: match.matchedPrototypeName.isNotEmpty
                ? match.matchedPrototypeName
                : state.matchedPrototypeName,
            matchRawScore: match.rawScore,
            matchThreshold: match.threshold > 0
                ? match.threshold
                : state.matchThreshold,
            originalCoordinates: originalXY,
            filteredCoordinates: filteredXY,
            adjustedPoints: adjustedPoints,
            currentOutliers: currentOutliers,
            totalPoints: newTotalPoints,
            totalOutliersDetected: newTotalOutliers,
            outlierPercentage: newOutlierPercentage,
          ),
        );
        return;
      }

      // Fallback path: offline-trained 1D CNN TFLite model
      if (!_modelService.isModelLoaded) return;
      final prediction = await _modelService.runInference(filteredXY);
      if (isClosed) return;

      emit(
        state.copyWith(
          currentActivity: prediction['class'],
          confidenceScore: prediction['confidence'],
          originalCoordinates: originalXY,
          filteredCoordinates: filteredXY,
          adjustedPoints: adjustedPoints,
          currentOutliers: currentOutliers,
          totalPoints: newTotalPoints,
          totalOutliersDetected: newTotalOutliers,
          outlierPercentage: newOutlierPercentage,
        ),
      );
    } catch (e) {
      print('Error making prediction: $e');
    }
  }

  // Create isolate for face detection
  Future<void> createIsolate() async {
    try {
      await _mlkitFaceCameraRepository.createIsolate();
    } catch (e) {
      emit(state.copyWith(error: e.toString()));
    }
  }

  // Get camera
  Future<void> getCamera() async {
    try {
      await _mlkitFaceCameraRepository.getCamera();
    } catch (e) {
      emit(state.copyWith(error: e.toString()));
    }
  }

  // Initialize camera
  Future<void> initializeCamera() async {
    try {
      _cameraController = await _mlkitFaceCameraRepository.initializeCamera();
      emit(state.copyWith(cameraController: _cameraController));
    } catch (e) {
      emit(state.copyWith(error: e.toString()));
    }
  }

  // Set up face detection
  Future<void> setUpFaceDetection() async {
    try {
      await getCamera();
      await initializeCamera();
      await createIsolate();
      _dataFile = await _localDataFile;
      _screenWidth = state.cameraController!.value.previewSize!.height;
      _screenHeight = state.cameraController!.value.previewSize!.width;

      resetOutlierStats();
      emit(state.copyWith(showFrequencyChart: false));

      await _loadSavedPrototypes();
      await checkModelAvailability();
    } catch (e) {
      emit(state.copyWith(error: e.toString()));
    }
  }

  // Toggle recording state for an activity
  void toggleRecording(String activityType) {
    if (state.isRecording) {
      final currentlyRecording = state.recordingActivity;
      stopRecording();
      if (currentlyRecording != activityType) {
        _startRecording(activityType);
      }
    } else {
      _startRecording(activityType);
    }
  }

  // Start the timers and update state
  void _startRecording(String activityType) {
    emit(
      state.copyWith(
        isRecording: true,
        recordingActivity: activityType,
        statusMessage: 'Recording $activityType started...',
      ),
    );

    saveFaceData(activityType);

    _recordingTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      saveFaceData(activityType);
    });

    _timeoutTimer = Timer(const Duration(seconds: 120), () {
      stopRecording();
      if (!isClosed) {
        emit(
          state.copyWith(
            statusMessage: 'Recording automatically stopped (120s limit)',
          ),
        );
      }
    });
  }

  // Stop all recording timers and reset state
  void stopRecording() {
    _recordingTimer?.cancel();
    _recordingTimer = null;
    _timeoutTimer?.cancel();
    _timeoutTimer = null;

    if (!isClosed) {
      emit(
        state.copyWith(
          isRecording: false,
          recordingActivity: '',
          statusMessage: 'Recording stopped',
        ),
      );
    }

    Future.delayed(
      const Duration(seconds: AppConstants.statusMessageDuration),
      () {
        if (!isClosed && !state.isRecording) {
          emit(state.copyWith(statusMessage: ''));
        }
      },
    );
  }

  // Save face detection result to file with activity type (preserves 2-column [x, y] schema)
  Future<void> saveFaceData(String activityType) async {
    try {
      emit(state.copyWith(statusMessage: 'Saving $activityType data...'));

      final originalXY = _extractXY(_queueToList(state.queue));
      final filteredXY = OutlierDetectionUtils.filterOutliersMAD(
        originalXY.map((p) => List<double>.from(p)).toList(),
        threshold: AppConstants.madOutlierThreshold,
      );
      final adjustedPoints = _findAdjustedPoints(originalXY, filteredXY);
      final int outliers = adjustedPoints.where((adjusted) => adjusted).length;

      final session = FaceTrackingSession(
        timestamp: DateTime.now(),
        activityType: activityType,
        sequenceLength: AppConstants.sequenceLength,
        cameraFps: AppConstants.cameraFps,
        coordinates: filteredXY,
      );

      List<dynamic> sessions = [];
      if (await _dataFile.exists()) {
        try {
          final content = await _dataFile.readAsString();
          if (content.isNotEmpty) {
            sessions = jsonDecode(content);
          }
        } catch (e) {
          print('Error reading existing data: $e');
        }
      }

      sessions.add(session.toJson());
      await _dataFile.writeAsString(jsonEncode(sessions));

      emit(
        state.copyWith(
          statusMessage: '$activityType data saved successfully!',
          originalCoordinates: originalXY,
          filteredCoordinates: filteredXY,
          adjustedPoints: adjustedPoints,
          currentOutliers: outliers,
        ),
      );

      Future.delayed(
        const Duration(seconds: AppConstants.statusMessageDuration),
        () {
          if (!isClosed) emit(state.copyWith(statusMessage: ''));
        },
      );
    } catch (e) {
      emit(
        state.copyWith(
          error: e.toString(),
          statusMessage: 'Error saving $activityType data',
        ),
      );
      print('Error saving face data: $e');

      Future.delayed(
        const Duration(seconds: AppConstants.statusMessageDuration),
        () {
          if (!isClosed) emit(state.copyWith(statusMessage: ''));
        },
      );
    }
  }

  Future<void> deleteAllFaceData() async {
    try {
      emit(state.copyWith(statusMessage: 'Deleting saved data...'));

      if (await _dataFile.exists()) {
        await _dataFile.delete();
      }

      emit(state.copyWith(statusMessage: 'Data deleted successfully!'));

      Future.delayed(
        const Duration(seconds: AppConstants.statusMessageDuration),
        () {
          if (!isClosed) emit(state.copyWith(statusMessage: ''));
        },
      );
    } catch (e) {
      emit(
        state.copyWith(
          error: e.toString(),
          statusMessage: 'Error deleting data',
        ),
      );

      Future.delayed(
        const Duration(seconds: AppConstants.statusMessageDuration),
        () {
          if (!isClosed) emit(state.copyWith(statusMessage: ''));
        },
      );
    }
  }

  // Export face tracking data to a user-selected location
  Future<void> exportFaceData() async {
    try {
      emit(state.copyWith(statusMessage: 'Selecting export location...'));

      final fileToExport = await _localDataFile;
      if (!await fileToExport.exists()) {
        emit(state.copyWith(statusMessage: 'No data available to export.'));
        Future.delayed(
          const Duration(seconds: AppConstants.statusMessageDuration),
          () {
            if (!isClosed) emit(state.copyWith(statusMessage: ''));
          },
        );
        return;
      }

      final bytes = await fileToExport.readAsBytes();
      final Uri? outputFile = await FilePicker.saveFile(
        dialogTitle: 'Export Face Tracking Data',
        fileName: AppConstants.faceDataFilename,
        allowedExtensions: ['json'],
        bytes: bytes,
      );

      if (outputFile == null) {
        emit(state.copyWith(statusMessage: 'Export canceled.'));
      } else {
        emit(state.copyWith(statusMessage: 'Data exported successfully!'));
      }

      Future.delayed(
        const Duration(seconds: AppConstants.statusMessageDuration),
        () {
          if (!isClosed) emit(state.copyWith(statusMessage: ''));
        },
      );
    } catch (e) {
      emit(
        state.copyWith(
          error: e.toString(),
          statusMessage: 'Error exporting data',
        ),
      );
      print('Error exporting face data: $e');

      Future.delayed(
        const Duration(seconds: AppConstants.statusMessageDuration),
        () {
          if (!isClosed) emit(state.copyWith(statusMessage: ''));
        },
      );
    }
  }

  Future<void> subscribeToFaceDetection() async {
    print('subscribing to face detection');
    if (_faceDetectionStreamSubscription != null) {
      return;
    }

    try {
      _faceDetectionStreamSubscription = _mlkitFaceCameraRepository
          .faceDetectionStream()
          .listen((face) {
            final double smileProb =
                (face['smilingProbability'] as num?)?.toDouble() ?? 0.0;
            final double centerX = (face['center']['x'] as num).toDouble();
            final double centerY = (face['center']['y'] as num).toDouble();

            // Skip pushing sentinel values into the buffer when ML Kit loses the face
            if (centerX == -9999 || centerY == -9999) {
              emit(
                state.copyWith(
                  isSmiling: false,
                  centerX: -9999,
                  centerY: -9999,
                ),
              );
              return;
            }

            final double faceSize =
                ((face['faceSize'] as num?)?.toDouble() ?? 0.0) / _screenHeight;
            final double tsMs =
                (face['timestampMs'] as num?)?.toDouble() ??
                DateTime.now().millisecondsSinceEpoch.toDouble();

            final sample = <double>[
              centerX / _screenWidth,
              centerY / _screenHeight,
              faceSize,
              tsMs,
            ];

            if (state.isCalibrating) {
              _calibrationBuffer.add(sample);
            }

            final updatedQueue = CircularBuffer<List<double>>(
              AppConstants.sequenceLength,
            );
            for (var i = 0; i < state.queue.length; i++) {
              updatedQueue.add(List<double>.from(state.queue[i]));
            }
            updatedQueue.add(sample);

            emit(
              state.copyWith(
                isSmiling: smileProb > AppConstants.smilingThreshold,
                centerX: centerX.toInt(),
                centerY: centerY.toInt(),
                queue: updatedQueue,
              ),
            );
          });

      startPeriodicPredictions();
      startPeriodicFFT();
    } catch (e) {
      print('error subscribing to face detection: $e');
      emit(state.copyWith(error: e.toString()));
    }
  }

  // Unsubscribe from faceDetectionStream
  Future<void> unsubscribeFromFaceDetection() async {
    try {
      await _faceDetectionStreamSubscription?.cancel();
      _faceDetectionStreamSubscription = null;
      _calibrationTickTimer?.cancel();
      _calibrationTickTimer = null;
      stopPeriodicPredictions();
      stopPeriodicFFT();
      stopCameraImageStream();
      stopRecording();
    } catch (e) {
      emit(state.copyWith(error: e.toString()));
    }
  }

  // Stop camera image stream
  Future<void> stopCameraImageStream() async {
    try {
      _mlkitFaceCameraRepository.stopImageStream();
    } catch (e) {
      emit(state.copyWith(error: e.toString()));
    }
  }

  // Dispose stateful isolate
  Future<void> disposeStatefulIsolate() async {
    try {
      _mlkitFaceCameraRepository.statefulIsolateDispose();
    } catch (e) {
      emit(state.copyWith(error: e.toString()));
    }
  }

  // Clean up
  void cleanUp() {
    print('cleaning up');
    _calibrationTickTimer?.cancel();
    _calibrationTickTimer = null;
    stopPeriodicPredictions();
    stopPeriodicFFT();
    stopCameraImageStream();
    disposeStatefulIsolate();
    _modelService.dispose();
    _fftService.dispose();
    _prototypeMatcher.dispose();
    stopRecording();
  }
}
