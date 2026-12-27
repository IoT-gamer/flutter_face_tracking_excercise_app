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

  // Outlier detection fields
  final List<List<double>> originalCoordinates;
  final List<List<double>> filteredCoordinates;
  final List<bool> adjustedPoints;
  final int totalPoints;
  final int totalOutliersDetected;
  final int currentOutliers;
  final double outlierPercentage;
  final bool showOutlierVisualization;

  // FFT-related fields
  final double dominantFrequency;
  final double maxAmplitude;
  final List<double> frequencies;
  final List<double> amplitudes;
  final bool showFrequencyChart;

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
    required this.originalCoordinates,
    required this.filteredCoordinates,
    required this.adjustedPoints,
    required this.totalPoints,
    required this.totalOutliersDetected,
    required this.currentOutliers,
    required this.outlierPercentage,
    required this.showOutlierVisualization,
    required this.dominantFrequency,
    required this.maxAmplitude,
    required this.frequencies,
    required this.amplitudes,
    required this.showFrequencyChart,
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
      originalCoordinates: const [],
      filteredCoordinates: const [],
      adjustedPoints: const [],
      totalPoints: 0,
      totalOutliersDetected: 0,
      currentOutliers: 0,
      outlierPercentage: 0.0,
      showOutlierVisualization: false,
      dominantFrequency: 0.0,
      maxAmplitude: 0.0,
      frequencies: const [],
      amplitudes: const [],
      showFrequencyChart: false,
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
    originalCoordinates,
    filteredCoordinates,
    adjustedPoints,
    totalPoints,
    totalOutliersDetected,
    currentOutliers,
    outlierPercentage,
    showOutlierVisualization,
    dominantFrequency,
    maxAmplitude,
    frequencies,
    amplitudes,
    showFrequencyChart,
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
    List<List<double>>? originalCoordinates,
    List<List<double>>? filteredCoordinates,
    List<bool>? adjustedPoints,
    int? totalPoints,
    int? totalOutliersDetected,
    int? currentOutliers,
    double? outlierPercentage,
    bool? showOutlierVisualization,
    double? dominantFrequency,
    double? maxAmplitude,
    List<double>? frequencies,
    List<double>? amplitudes,
    bool? showFrequencyChart,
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
      originalCoordinates: originalCoordinates ?? this.originalCoordinates,
      filteredCoordinates: filteredCoordinates ?? this.filteredCoordinates,
      adjustedPoints: adjustedPoints ?? this.adjustedPoints,
      totalPoints: totalPoints ?? this.totalPoints,
      totalOutliersDetected:
          totalOutliersDetected ?? this.totalOutliersDetected,
      currentOutliers: currentOutliers ?? this.currentOutliers,
      outlierPercentage: outlierPercentage ?? this.outlierPercentage,
      showOutlierVisualization:
          showOutlierVisualization ?? this.showOutlierVisualization,
      dominantFrequency: dominantFrequency ?? this.dominantFrequency,
      maxAmplitude: maxAmplitude ?? this.maxAmplitude,
      frequencies: frequencies ?? this.frequencies,
      amplitudes: amplitudes ?? this.amplitudes,
      showFrequencyChart: showFrequencyChart ?? this.showFrequencyChart,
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
