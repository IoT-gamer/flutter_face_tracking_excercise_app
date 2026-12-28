part of 'face_detection_cubit.dart';

class FaceDetectionState extends Equatable {
  final CameraController? cameraController;
  final bool isSmiling;
  final int centerX;
  final int centerY;
  final CircularBuffer<List<double>> queue;
  final String error;
  final String statusMessage;

  // Activity prediction fields
  final String currentActivity;
  final double confidenceScore;

  // Few-shot calibration & trajectory visualization fields
  final bool isCalibrating;
  final int calibrationSecondsLeft;
  final String calibratingMachineName;
  final List<String> savedPrototypes;
  final bool showTrajectoryOverlay;
  final List<List<double>> liveTrajectory;
  final List<double> calibratedGrid;
  final String matchedPrototypeName;
  final double matchRawScore;
  final double matchThreshold;

  // Step counter fields
  final int stepCount;
  final double stepsPerMinute;
  final bool showStepCounter;

  bool get hasPrototypes => savedPrototypes.isNotEmpty;

  const FaceDetectionState({
    this.cameraController,
    required this.isSmiling,
    required this.centerX,
    required this.centerY,
    required this.queue,
    required this.error,
    required this.statusMessage,
    required this.currentActivity,
    required this.confidenceScore,
    required this.isCalibrating,
    required this.calibrationSecondsLeft,
    required this.calibratingMachineName,
    required this.savedPrototypes,
    required this.showTrajectoryOverlay,
    required this.liveTrajectory,
    required this.calibratedGrid,
    required this.matchedPrototypeName,
    required this.matchRawScore,
    required this.matchThreshold,
    required this.stepCount,
    required this.stepsPerMinute,
    required this.showStepCounter,
  });

  factory FaceDetectionState.initial() {
    return FaceDetectionState(
      cameraController: null,
      isSmiling: false,
      centerX: -9999,
      centerY: -9999,
      queue: CircularBuffer<List<double>>(AppConstants.sequenceLength),
      error: '',
      statusMessage: '',
      currentActivity: 'Unknown',
      confidenceScore: 0.0,
      isCalibrating: false,
      calibrationSecondsLeft: 0,
      calibratingMachineName: '',
      savedPrototypes: const [],
      showTrajectoryOverlay: false,
      liveTrajectory: const [],
      calibratedGrid: const [],
      matchedPrototypeName: '',
      matchRawScore: 0.0,
      matchThreshold: 0.0,
      stepCount: 0,
      stepsPerMinute: 0.0,
      showStepCounter: true,
    );
  }

  @override
  List<Object?> get props => [
    cameraController,
    isSmiling,
    centerX,
    centerY,
    queue,
    error,
    statusMessage,
    currentActivity,
    confidenceScore,
    isCalibrating,
    calibrationSecondsLeft,
    calibratingMachineName,
    savedPrototypes,
    showTrajectoryOverlay,
    liveTrajectory,
    calibratedGrid,
    matchedPrototypeName,
    matchRawScore,
    matchThreshold,
    stepCount,
    stepsPerMinute,
    showStepCounter,
  ];

  @override
  bool get stringify => true;

  FaceDetectionState copyWith({
    CameraController? cameraController,
    bool? isSmiling,
    int? centerX,
    int? centerY,
    CircularBuffer<List<double>>? queue,
    String? error,
    String? statusMessage,
    String? currentActivity,
    double? confidenceScore,
    bool? isCalibrating,
    int? calibrationSecondsLeft,
    String? calibratingMachineName,
    List<String>? savedPrototypes,
    bool? showTrajectoryOverlay,
    List<List<double>>? liveTrajectory,
    List<double>? calibratedGrid,
    String? matchedPrototypeName,
    double? matchRawScore,
    double? matchThreshold,
    int? stepCount,
    double? stepsPerMinute,
    bool? showStepCounter,
  }) {
    return FaceDetectionState(
      cameraController: cameraController ?? this.cameraController,
      isSmiling: isSmiling ?? this.isSmiling,
      centerX: centerX ?? this.centerX,
      centerY: centerY ?? this.centerY,
      queue: queue ?? this.queue,
      error: error ?? this.error,
      statusMessage: statusMessage ?? this.statusMessage,
      currentActivity: currentActivity ?? this.currentActivity,
      confidenceScore: confidenceScore ?? this.confidenceScore,
      isCalibrating: isCalibrating ?? this.isCalibrating,
      calibrationSecondsLeft:
          calibrationSecondsLeft ?? this.calibrationSecondsLeft,
      calibratingMachineName:
          calibratingMachineName ?? this.calibratingMachineName,
      savedPrototypes: savedPrototypes ?? this.savedPrototypes,
      showTrajectoryOverlay:
          showTrajectoryOverlay ?? this.showTrajectoryOverlay,
      liveTrajectory: liveTrajectory ?? this.liveTrajectory,
      calibratedGrid: calibratedGrid ?? this.calibratedGrid,
      matchedPrototypeName: matchedPrototypeName ?? this.matchedPrototypeName,
      matchRawScore: matchRawScore ?? this.matchRawScore,
      matchThreshold: matchThreshold ?? this.matchThreshold,
      stepCount: stepCount ?? this.stepCount,
      stepsPerMinute: stepsPerMinute ?? this.stepsPerMinute,
      showStepCounter: showStepCounter ?? this.showStepCounter,
    );
  }
}
