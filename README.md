# Flutter Face Tracking Exercise App

A Flutter application for real-time exercise activity detection and face movement data collection using a stationary front-facing camera. The app supports **10-second on-device calibration** for any custom exercise machine (treadmill, elliptical, rower, stair climber, etc.) using a pure-Dart signal-processing and 2D trajectory prototype matcher—no offline model retraining required—while retaining full support for offline-trained TensorFlow Lite (`flutter_litert`) models and labeled JSON data export.

## Overview

This app uses the device's front camera and Google's ML Kit to track facial movements while exercising on a stationary machine.

- **On-Device Few-Shot Calibration (Primary Mode):** Calibrate any exercise machine in a single 10-second capture. The app extracts your characteristic 2D head-bobbing ("butterfly") trajectory and rhythmic cadence, builds a scale- and tilt-invariant prototype stored locally on-device, and detects live exercise vs. standing immediately.
- **Offline ML & Data Collection Mode:** Record labeled face-tracking sessions (`walking`, `standing`, or custom activities) to JSON for offline training, or fall back to an offline-trained `.tflite` classifier when no on-device prototypes are saved.

## Features

- **10-Second On-Device Machine Calibration:** Calibrate custom exercise machines (`Elliptical`, `Treadmill`, `Rower`, `Stair Climber`, or custom names) directly on the phone with zero offline training
- **Live vs. Calibrated Trajectory Overlay:** Real-time `CustomPaint` visualization rendering the calibrated 16×16 density heatmap beneath your live time-faded head trajectory, with live match score vs. threshold readout
- **Pure-Dart Prototype Matcher:** Background isolate pipeline combining face-size normalization, uniform 25 Hz resampling, zero-phase 2nd-order Butterworth bandpass filtering (0.35–5.0 Hz), autocorrelation + energy gating, and rotation/flip-augmented 16×16 butterfly grid matching
- **Hysteresis State Smoothing:** Prevents flickering during brief pauses or start/stop transitions
- **Persistent Machine Profiles:** Save, manage, and delete multiple calibrated machine prototypes locally (`exercise_prototypes.json`)
- **Real-time Face Detection & Tracking:** ML Kit front-camera tracking with automatic face-loss (`-9999`) guard so momentary tracking dropouts do not corrupt the coordinate buffer
- **Outlier Detection & Frequency Analysis:** Median Absolute Deviation (MAD) outlier filtering with interactive visualization and FFT cadence analysis (Hz and steps/min)
- **Offline TFLite Fallback & Data Export:** Supports `.tflite` models via `flutter_litert` and exports labeled 2D coordinate sessions to `face_tracking_data.json`

## Requirements

- Flutter SDK installed (Dart SDK >= 3.14.3)
- Camera permissions

## Dependencies

- `camera`: For accessing device camera
- `google_mlkit_face_detection`: For face detection and bounding-box tracking
- `bloc` / `flutter_bloc`: For state management
- `equatable`: For value equality
- `path_provider`: For local storage of prototypes and tracking data
- `circular_buffer`: For storing rolling sequences of coordinates
- `integral_isolates`: For off-main-thread face detection, FFT, and prototype matching
- `wakelock_plus`: To keep screen on during tracking
- `flutter_litert`: For running offline-trained TFLite models (fallback)
- `fftea`: For frequency analysis of face movements
- `file_picker`: For exporting tracking data to user-selected directories

## Installation

**1. Clone the repository:**
```bash
git clone [https://github.com/IoT-gamer/flutter_face_tracking_excercise_app.git](https://github.com/IoT-gamer/flutter_face_tracking_excercise_app.git)
cd flutter_face_tracking_excercise_app
```

**2. Install dependencies:**
```bash
flutter pub get
```

**3. Run the app:**
```bash
flutter run
```

## Usage

### 10-Second On-Device Calibration Mode (Recommended)

1. Launch the app, grant camera permissions, and mount your phone on a stationary surface facing you.
2. Tap **Start Detection** to begin face tracking.
3. Tap **Calibrate Machine (10s)**, pick a preset (`Elliptical`, `Treadmill`, `Rower`, `Stair Climber`) or enter a custom name, and tap **Start 10s Capture**.
4. Begin exercising immediately for 10 seconds. The **Trajectory** overlay opens automatically so you can watch your live head-motion trace form during the countdown (the first ~1.5 seconds are discarded automatically as warm-up).
5. When the countdown finishes, the calibrated cyan 16×16 heatmap locks in behind your live trajectory, a machine chip appears above the bottom panel, and live predictions begin immediately.
6. Toggle **Trajectory** in the top-right corner at any time to show or hide the live vs. calibrated comparison, or tap the `×` on a machine chip to delete its saved prototype.

### Data Collection Mode

1. Launch the app and grant camera permissions
2. Position your device on a stable surface with the front camera facing you
3. Tap "Start Detection" to begin face tracking
4. Perform the desired activity (walking, standing, or a custom activity). 
5. Tap the appropriate activity button (e.g., "Save Walking") to begin continuous recording. The button will change color to indicate it is actively recording.
6. While recording is toggled on, the app automatically saves your face tracking data in 5-second intervals.
7. Tap the active button again to stop recording. (Note: To prevent infinite background recording, the app will automatically time out and stop recording after 120 seconds).
8. Collect multiple samples for better ML training results
9. Use the "Export Data" button to save the `face_tracking_data.json` file to a custom folder on your device.
10. Use the "Delete Data" button to clear all saved data if needed
11. Toggle "Outlier Viz" to view outlier detection visualization
12. Toggle "Frequency Analysis" to view motion frequency analysis

### Offline Model Prediction Mode (Fallback)

If no on-device prototypes are calibrated and you want to use an offline-trained model:

1. Place `face_activity_classifier.tflite` and `class_names.json` in `assets/models/` and ensure `assets/models/ `is listed in `pubspec.yaml`.
2. Launch the app and tap **Start Detection**—predictions will automatically fall back to the TFLite model.

## Data Processing

### 10-Second Calibration & Prototype Matching (`PrototypeMatcherService`)

* **Scale & Rate Normalization:** Raw face centers are normalized by the rolling median face size (`sqrt(width * height`)) for distance invariance and linearly resampled to a uniform 25 Hz grid using per-frame timestamps.
* **Zero-Phase Bandpass Filter:** A cascaded 2nd-order Butterworth high-pass (0.35 Hz) and low-pass (5.0 Hz) filter removes slow posture drift and high-frequency bounding-box jitter without phase distortion.
* **Periodicity & Energy Gate:** Computes normalized autocorrelation across plausible cadence lags (0.4–3.0 Hz) weighted by a clamped RMS energy ratio relative to calibration, rejecting idle sway and aperiodic fidgeting without requiring negative calibration recordings. 
* **Augmented 2D Butterfly Grid:** Projects the normalized `(x, y)` trajectory onto a Gaussian-blurred 16×16 density grid. During calibration, templates are augmented across ±10° rotations and horizontal flips to tolerate phone-mount tilt changes across sessions.
* **Adaptive Threshold & Hysteresis:** Sets a 1-class threshold automatically from the calibration windows' self-scores and applies hysteresis (`ActivityHysteresis`) so brief pauses do not cause UI flicker.

### Outlier Detection & Frequency Analysis

* **Outlier Filtering (MAD):** Detects and linearly interpolates coordinate spikes for JSON export, FFT, and the optional Outlier Visualization overlay.
* **Frequency Analysis (FFT):** Computes dominant horizontal cadence in Hz and steps/min in a background isolate via `fftea`.

## Data Format & Storage

* **Saved Prototypes:** Stored in the app documents directory as `exercise_prototypes.json`
* **Exported Training Sessions:** Preserves the 2-column `[x, y]` normalized coordinate schema in `face_tracking_data.json`:.


  ```json
  [
    {
      "timestamp": "2025-03-30T12:34:56.789Z",
      "activityType": "walking",
      "sequenceLength": 100,
      "cameraFps": 30,
      "coordinates": [[0.45, 0.32], [0.46, 0.33], ...]
    },
    {
      "timestamp": "2025-03-30T12:40:12.345Z",
      "activityType": "standing",
      "sequenceLength": 100,
      "cameraFps": 30,
      "coordinates": [[0.50, 0.50], [0.51, 0.51], ...]
    }
  ]
  ```

## Project Structure

```
lib/
├── constants/
│   └── constants.dart                    # Application constants
├── cubit/
│   ├── face_detection_cubit.dart         # State management, calibration & prediction loop
│   └── face_detection_state.dart         # State definitions
├── device/
│   └── mlkit_face_camera_repository.dart # Camera, ML Kit face center, size & timestamps
├── models/
│   └── face_tracking_session.dart        # Data model for exported JSON sessions
├── screens/
│   └── face_tracking_screen.dart         # Main camera UI, calibration dialog & overlays
├── services/
│   ├── prototype_matcher_service.dart    # 10s calibration, Butterworth DSP & 2D butterfly matcher
│   ├── model_service.dart                # Offline TFLite (flutter_litert) fallback service
│   └── fft_service.dart                  # Fast Fourier Transform service
├── utils/
│   └── outlier_detection_utils.dart      # MAD outlier detection algorithm
├── widgets/
│   ├── dot_painter.dart                  # Face tracking dot overlay
│   ├── trajectory_comparison_widget.dart # Live vs. calibrated 16x16 butterfly trajectory overlay
│   ├── frequency_bar_chart_widget.dart   # Frequency spectrum & cadence display
│   ├── metadata_indicator_widget.dart    # FPS and buffer status
│   ├── model_results_widget.dart         # Activity prediction & confidence bar
│   ├── outlier_visualization_widget.dart # MAD outlier visualization
│   └── status_message_widget.dart        # Toast/status banner
└── main.dart                             # Application entry point
```

## Troubleshooting

* **Calibration fails ("Not enough valid face frames"):** Ensure your face stays inside the camera frame with adequate lighting for the full 10-second capture.
* **False positives or missed detections:** Recalibrate from your normal workout pace and distance; check the Trajectory overlay to confirm the live trail overlaps the cyan calibrated heatmap.
* **Camera not initializing:** Verify camera permissions are granted.
* **Offline model not loading:** Confirm `face_activity_classifier.tflite` and `class_names.json` are in `assets/models/` and declared in `pubspec.yaml`.

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## Acknowledgments

- Google ML Kit for face detection capabilities
- TensorFlow Lite for on-device machine learning inferencing
- Flutter team for the excellent framework
- fftea package for Fast Fourier Transform calculations