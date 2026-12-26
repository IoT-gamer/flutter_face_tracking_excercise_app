import 'package:camera/camera.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/constants.dart';
import '../cubit/face_detection_cubit.dart';
import '../device/mlkit_face_camera_repository.dart';
import '../services/model_service.dart';
import '../widgets/dot_painter.dart';
import '../widgets/frequency_bar_chart_widget.dart';
import '../widgets/metadata_indicator_widget.dart';
import '../widgets/model_results_widget.dart';
import '../widgets/outlier_visualization_widget.dart';
import '../widgets/status_message_widget.dart';
import '../widgets/trajectory_comparison_widget.dart';

class FaceTrackingScreen extends StatelessWidget {
  const FaceTrackingScreen({
    super.key,
    required this.mlkitFaceCameraRepository,
    required this.modelService,
  });

  final MLKITFaceCameraRepository mlkitFaceCameraRepository;
  final ModelService modelService;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => FaceDetectionCubit(
        mlkitFaceCameraRepository: mlkitFaceCameraRepository,
        modelService: modelService,
      ),
      child: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _customActivityController =
      TextEditingController();

  @override
  void dispose() {
    _customActivityController.dispose();
    context.read<FaceDetectionCubit>().cleanUp();
    super.dispose();
  }

  void _showCustomActivityDialog(
    BuildContext context,
    FaceDetectionCubit cubit,
  ) {
    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Save Custom Activity'),
          content: TextField(
            controller: _customActivityController,
            decoration: const InputDecoration(hintText: 'Enter activity name'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                if (_customActivityController.text.isNotEmpty) {
                  cubit.toggleRecording(_customActivityController.text);
                  _customActivityController.clear();
                  Navigator.pop(dialogContext);
                }
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  void _showCalibrateMachineDialog(
    BuildContext context,
    FaceDetectionCubit cubit,
  ) {
    const presets = ['Elliptical', 'Treadmill', 'Rower', 'Stair Climber'];
    showDialog(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          title: const Text('Calibrate Machine (10s)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Pick a machine or enter a custom name, then start exercising immediately for 10 seconds.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: presets.map((preset) {
                  return ActionChip(
                    label: Text(preset),
                    onPressed: () {
                      _customActivityController.text = preset;
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _customActivityController,
                decoration: const InputDecoration(
                  hintText: 'Machine / exercise name',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final name = _customActivityController.text.trim();
                if (name.isNotEmpty) {
                  cubit.calibrateCustomMachine(name);
                  _customActivityController.clear();
                  Navigator.pop(dialogContext);
                }
              },
              child: const Text('Start 10s Capture'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final faceDetectionCubit = context.read<FaceDetectionCubit>();
    final size = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: Colors.black,
      body: BlocBuilder<FaceDetectionCubit, FaceDetectionState>(
        builder: (context, state) {
          final double overlaysBottomOffset = state.savedPrototypes.isNotEmpty
              ? 295
              : 255;

          return Stack(
            fit: StackFit.expand,
            children: [
              if (state.cameraController != null)
                CameraPreview(state.cameraController!),
              if (state.cameraController != null &&
                  state.centerX != -9999 &&
                  state.centerY != -9999)
                CustomPaint(
                  painter: DotPainter(
                    Offset(
                      size.width -
                          state.centerX.toDouble() *
                              size.width /
                              state.cameraController!.value.previewSize!.height,
                      state.centerY.toDouble() *
                          size.height /
                          state.cameraController!.value.previewSize!.width,
                    ),
                  ),
                ),

              // Live vs. Calibrated Trajectory & Frequency Bar Chart
              Positioned(
                bottom: overlaysBottomOffset,
                left: 0,
                right: 0,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TrajectoryComparisonWidget(
                      liveTrajectory: state.liveTrajectory,
                      calibratedGrid: state.calibratedGrid,
                      machineLabel: state.isCalibrating
                          ? state.calibratingMachineName
                          : state.matchedPrototypeName,
                      isExercising:
                          state.currentActivity !=
                              AppConstants.activityStanding &&
                          state.currentActivity != 'Unknown',
                      isCalibrating: state.isCalibrating,
                      calibrationSecondsLeft: state.calibrationSecondsLeft,
                      rawScore: state.matchRawScore,
                      threshold: state.matchThreshold,
                      isVisible: state.showTrajectoryOverlay,
                    ),
                    FrequencyBarChartWidget(
                      dominantFrequency: state.dominantFrequency,
                      maxAmplitude: state.maxAmplitude,
                      frequencies: state.frequencies,
                      amplitudes: state.amplitudes,
                      isVisible: state.showFrequencyChart,
                    ),
                  ],
                ),
              ),

              // Status message display
              if (state.statusMessage.isNotEmpty)
                Positioned(
                  top: 50,
                  left: 0,
                  right: 0,
                  child: StatusMessageWidget(message: state.statusMessage),
                ),

              // Model / prototype prediction results - positioned at the top
              if (state.modelAvailable)
                Positioned(
                  top: state.statusMessage.isNotEmpty ? 120 : 50,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Column(
                      children: [
                        ModelResultsWidget(
                          modelAvailable: state.modelAvailable,
                          modelLoaded: state.modelLoaded,
                          currentActivity: state.currentActivity,
                          confidenceScore: state.confidenceScore,
                        ),
                        if (state.showOutlierVisualization &&
                            state.filteredCoordinates.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8.0),
                            child: OutlierVisualizationWidget(
                              originalCoordinates: state.originalCoordinates,
                              filteredCoordinates: state.filteredCoordinates,
                              adjustedPoints: state.adjustedPoints,
                              totalPoints: state.totalPoints,
                              totalOutliersDetected:
                                  state.totalOutliersDetected,
                              currentOutliers: state.currentOutliers,
                              outlierPercentage: state.outlierPercentage,
                              showVisualization: state.showOutlierVisualization,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

              // Metadata indicator with outlier, frequency, and trajectory toggles
              Positioned(
                top: 10,
                right: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MetadataIndicatorWidget(
                      fps: AppConstants.cameraFps,
                      queueLength: state.queue.length,
                      maxQueueLength: AppConstants.sequenceLength,
                      modelLoaded: state.modelLoaded,
                    ),
                    if (state.modelLoaded)
                      Padding(
                        padding: const EdgeInsets.only(top: 8.0),
                        child: GestureDetector(
                          onTap: () {
                            faceDetectionCubit.toggleOutlierVisualization();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              vertical: 5,
                              horizontal: 10,
                            ),
                            decoration: BoxDecoration(
                              color: state.showOutlierVisualization
                                  ? Colors.green.withOpacity(0.7)
                                  : Colors.black.withOpacity(0.7),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  state.showOutlierVisualization
                                      ? Icons.visibility
                                      : Icons.visibility_off,
                                  color: Colors.white,
                                  size: 16,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Outlier Viz (${state.outlierPercentage.toStringAsFixed(1)}%)',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: GestureDetector(
                        onTap: () {
                          faceDetectionCubit.toggleFrequencyChart();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 5,
                            horizontal: 10,
                          ),
                          decoration: BoxDecoration(
                            color: state.showFrequencyChart
                                ? Colors.blue.withOpacity(0.7)
                                : Colors.black.withOpacity(0.7),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                state.showFrequencyChart
                                    ? Icons.analytics
                                    : Icons.analytics_outlined,
                                color: Colors.white,
                                size: 16,
                              ),
                              const SizedBox(width: 4),
                              const Text(
                                'Frequency Analysis',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: GestureDetector(
                        onTap: () {
                          faceDetectionCubit.toggleTrajectoryOverlay();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 5,
                            horizontal: 10,
                          ),
                          decoration: BoxDecoration(
                            color: state.showTrajectoryOverlay
                                ? Colors.cyan.withOpacity(0.75)
                                : Colors.black.withOpacity(0.7),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                state.showTrajectoryOverlay
                                    ? Icons.gesture
                                    : Icons.gesture_outlined,
                                color: Colors.white,
                                size: 16,
                              ),
                              const SizedBox(width: 4),
                              const Text(
                                'Trajectory',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Bottom control panel
              Positioned(
                bottom: 24,
                left: 0,
                right: 0,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Saved calibrated machines strip
                    if (state.savedPrototypes.isNotEmpty)
                      SizedBox(
                        height: 38,
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          scrollDirection: Axis.horizontal,
                          itemCount: state.savedPrototypes.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, index) {
                            final name = state.savedPrototypes[index];
                            final isActive = state.currentActivity == name;
                            return InputChip(
                              label: Text(
                                name,
                                style: TextStyle(
                                  color: isActive ? Colors.black : Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              backgroundColor: isActive
                                  ? Colors.greenAccent
                                  : Colors.black.withOpacity(0.75),
                              deleteIconColor: isActive
                                  ? Colors.black87
                                  : Colors.white70,
                              onDeleted: () =>
                                  faceDetectionCubit.deletePrototype(name),
                            );
                          },
                        ),
                      ),

                    // 10-second calibration trigger
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 6,
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: state.isCalibrating
                              ? null
                              : () => _showCalibrateMachineDialog(
                                  context,
                                  faceDetectionCubit,
                                ),
                          icon: Icon(
                            state.isCalibrating
                                ? Icons.timer
                                : Icons.auto_fix_high,
                            color: Colors.white,
                          ),
                          label: Text(
                            state.isCalibrating
                                ? 'Calibrating "${state.calibratingMachineName}" (${state.calibrationSecondsLeft}s)...'
                                : 'Calibrate Machine (10s)',
                            style: const TextStyle(color: Colors.white),
                          ),
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            backgroundColor: Colors.teal.shade600,
                          ),
                        ),
                      ),
                    ),

                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () async {
                                await faceDetectionCubit.setUpFaceDetection();
                                faceDetectionCubit.subscribeToFaceDetection();
                              },
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                              ),
                              child: const Text('Start Detection'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Builder(
                              builder: (context) {
                                final bool isWalking =
                                    state.isRecording &&
                                    state.recordingActivity ==
                                        AppConstants.activityWalking;
                                return ElevatedButton(
                                  onPressed: () =>
                                      faceDetectionCubit.toggleRecording(
                                        AppConstants.activityWalking,
                                      ),
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    backgroundColor: isWalking
                                        ? Colors.red.shade700
                                        : null,
                                  ),
                                  child: Text(
                                    isWalking ? 'Stop Walking' : 'Save Walking',
                                    style: TextStyle(
                                      color: isWalking ? Colors.white : null,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),

                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Expanded(
                            child: Builder(
                              builder: (context) {
                                final bool isStanding =
                                    state.isRecording &&
                                    state.recordingActivity ==
                                        AppConstants.activityStanding;
                                return ElevatedButton(
                                  onPressed: () =>
                                      faceDetectionCubit.toggleRecording(
                                        AppConstants.activityStanding,
                                      ),
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    backgroundColor: isStanding
                                        ? Colors.red.shade700
                                        : null,
                                  ),
                                  child: Text(
                                    isStanding
                                        ? 'Stop Standing'
                                        : 'Save Standing',
                                    style: TextStyle(
                                      color: isStanding ? Colors.white : null,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Builder(
                              builder: (context) {
                                final bool isCustom =
                                    state.isRecording &&
                                    state.recordingActivity !=
                                        AppConstants.activityWalking &&
                                    state.recordingActivity !=
                                        AppConstants.activityStanding;

                                return ElevatedButton(
                                  onPressed: () {
                                    if (state.isRecording && isCustom) {
                                      faceDetectionCubit.stopRecording();
                                    } else {
                                      _showCustomActivityDialog(
                                        context,
                                        faceDetectionCubit,
                                      );
                                    }
                                  },
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    backgroundColor: isCustom
                                        ? Colors.red.shade700
                                        : Colors.green.shade700,
                                  ),
                                  child: Text(
                                    isCustom
                                        ? 'Stop ${state.recordingActivity}'
                                        : 'Custom Activity',
                                    style: const TextStyle(color: Colors.white),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),

                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () =>
                                  faceDetectionCubit.exportFaceData(),
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                backgroundColor: Colors.blue.shade700,
                              ),
                              child: const Text(
                                'Export Data',
                                style: TextStyle(color: Colors.white),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: () =>
                                  faceDetectionCubit.deleteAllFaceData(),
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                backgroundColor: Colors.red.shade700,
                              ),
                              child: const Text(
                                'Delete Data',
                                style: TextStyle(color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
