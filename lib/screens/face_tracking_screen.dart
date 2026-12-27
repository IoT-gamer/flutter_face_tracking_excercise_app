import 'package:camera/camera.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/constants.dart';
import '../cubit/face_detection_cubit.dart';
import '../device/mlkit_face_camera_repository.dart';
import '../widgets/dot_painter.dart';
import '../widgets/frequency_bar_chart_widget.dart';
import '../widgets/metadata_indicator_widget.dart';
import '../widgets/model_results_widget.dart';
import '../widgets/outlier_visualization_widget.dart';
import '../widgets/status_message_widget.dart';
import '../widgets/step_counter_widget.dart';
import '../widgets/trajectory_comparison_widget.dart';

class FaceTrackingScreen extends StatelessWidget {
  const FaceTrackingScreen({
    super.key,
    required this.mlkitFaceCameraRepository,
  });

  final MLKITFaceCameraRepository mlkitFaceCameraRepository;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => FaceDetectionCubit(
        mlkitFaceCameraRepository: mlkitFaceCameraRepository,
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
  final TextEditingController _machineNameController = TextEditingController();

  @override
  void dispose() {
    _machineNameController.dispose();
    context.read<FaceDetectionCubit>().cleanUp();
    super.dispose();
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
                      _machineNameController.text = preset;
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _machineNameController,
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
                final name = _machineNameController.text.trim();
                if (name.isNotEmpty) {
                  cubit.calibrateCustomMachine(name);
                  _machineNameController.clear();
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
          final double overlaysBottomOffset = state.hasPrototypes ? 190 : 150;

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

              // Prototype prediction results - positioned at the top
              if (state.hasPrototypes)
                Positioned(
                  top: state.statusMessage.isNotEmpty ? 120 : 50,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Column(
                      children: [
                        ModelResultsWidget(
                          isVisible: state.hasPrototypes,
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
                      prototypeCount: state.savedPrototypes.length,
                    ),
                    if (state.hasPrototypes)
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
                    Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: GestureDetector(
                        onTap: () {
                          faceDetectionCubit.toggleStepCounter();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 5,
                            horizontal: 10,
                          ),
                          decoration: BoxDecoration(
                            color: state.showStepCounter
                                ? Colors.teal.withOpacity(0.75)
                                : Colors.black.withOpacity(0.7),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                state.showStepCounter
                                    ? Icons.directions_walk
                                    : Icons.directions_walk_outlined,
                                color: Colors.white,
                                size: 16,
                              ),
                              const SizedBox(width: 4),
                              const Text(
                                'Steps',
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

              // Step counter HUD - top-left
              Positioned(
                top: 10,
                left: 10,
                child: StepCounterWidget(
                  stepCount: state.stepCount,
                  stepsPerMinute: state.stepsPerMinute,
                  isExercising:
                      state.currentActivity != AppConstants.activityStanding &&
                      state.currentActivity != 'Unknown',
                  isVisible: state.showStepCounter,
                  onReset: () => faceDetectionCubit.resetStepCount(),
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
                    if (state.hasPrototypes)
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
                          onPressed:
                              state.cameraController == null ||
                                  state.isCalibrating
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

                    // Start detection button
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 6,
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () async {
                            await faceDetectionCubit.setUpFaceDetection();
                            faceDetectionCubit.subscribeToFaceDetection();
                          },
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          child: const Text('Start Detection'),
                        ),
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
