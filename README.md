# Flutter Face Tracking Exercise App

A Flutter application for real-time exercise activity detection and step counting using a stationary front-facing camera. The app relies on **10-second on-device calibration** for any custom exercise machine (treadmill, elliptical, rower, stair climber, etc.) using a pure-Dart signal-processing and 2D trajectory prototype matcher—no offline model training or dataset collection required.

## Overview

This app uses the device's front camera and Google's ML Kit to track facial movements while exercising on a stationary machine. Calibrate any machine in a single 10-second capture: the app extracts your characteristic 2D head-bobbing ("butterfly") trajectory and rhythmic cadence, builds a scale- and tilt-invariant prototype stored locally on-device, detects live exercise vs. standing immediately, and tracks your real-time step count and cadence (steps/min).

## Features

- **10-Second On-Device Machine Calibration:** Calibrate custom exercise machines (`Elliptical`, `Treadmill`, `Rower`, `Stair Climber`, or custom names) directly on the phone with zero offline training
- **Real-Time Step Counter & Cadence HUD:** Counts steps per frame from vertical head-bobbing motion with live steps-per-minute (`spm`) readout, one-tap reset, and a top-right visibility toggle
- **Live vs. Calibrated Trajectory Overlay:** Real-time `CustomPaint` visualization rendering the calibrated 16×16 density heatmap beneath your live time-faded head trajectory, with live match score vs. threshold readout
- **Pure-Dart Prototype Matcher:** Background isolate pipeline combining face-size normalization, uniform 25 Hz resampling, zero-phase 2nd-order Butterworth bandpass filtering (0.35–5.0 Hz), autocorrelation + energy gating, and rotation/flip-augmented 16×16 butterfly grid matching
- **Hysteresis State Smoothing:** Prevents flickering during brief pauses or start/stop transitions and gates step counting so idle movement is ignored
- **Persistent Machine Profiles:** Save, manage, and delete multiple calibrated machine prototypes locally (`exercise_prototypes.json`)
- **Real-time Face Detection & Tracking:** ML Kit front-camera tracking with automatic face-loss (`-9999`) guard so momentary tracking dropouts do not corrupt the coordinate buffer or trigger false steps
- **Outlier Detection & Frequency Analysis:** Median Absolute Deviation (MAD) outlier filtering with interactive visualization and FFT cadence analysis (Hz and steps/min)

## Requirements

- Flutter SDK installed (Dart SDK >= 3.14.3)
- Camera permissions

## Dependencies

- `camera`: For accessing device camera
- `google_mlkit_face_detection`: For face detection and bounding-box tracking
- `bloc` / `flutter_bloc`: For state management
- `equatable`: For value equality
- `path_provider`: For local storage of calibrated prototypes
- `circular_buffer`: For storing rolling sequences of coordinates
- `integral_isolates`: For off-main-thread face detection, FFT, and prototype matching
- `wakelock_plus`: To keep screen on during tracking
- `fftea`: For frequency analysis of face movements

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

### 10-Second On-Device Calibration Mode

1. Launch the app, grant camera permissions, and mount your phone on a stationary surface facing you.
2. Tap **Start Detection** to begin face tracking.
3. Tap **Calibrate Machine (10s)**, pick a preset (`Elliptical`, `Treadmill`, `Rower`, `Stair Climber`) or enter a custom name, and tap **Start 10s Capture**.
4. Begin exercising immediately for 10 seconds. The **Trajectory** overlay opens automatically so you can watch your live head-motion trace form during the countdown (the first ~1.5 seconds are discarded automatically as warm-up).
5. When the countdown finishes, the calibrated cyan 16×16 heatmap locks in behind your live trajectory, a machine chip appears above the bottom panel, and live predictions and gated step counting begin immediately.
6. Use the top-right toggles to show or hide **Trajectory**, **Frequency Analysis**, **Outlier Viz**, or **Steps**. Tap the refresh icon on the top-left STEPS HUD to reset the current count, or tap the `×` on a machine chip to delete its saved prototype.

## Data Processing

### 10-Second Calibration & Prototype Matching (`PrototypeMatcherService`)

* **Scale & Rate Normalization:** Raw face centers are normalized by the rolling median face size (`sqrt(width * height)`) for distance invariance and linearly resampled to a uniform 25 Hz grid using per-frame timestamps.
* **Zero-Phase Bandpass Filter:** A cascaded 2nd-order Butterworth high-pass (0.35 Hz) and low-pass (5.0 Hz) filter removes slow posture drift and high-frequency bounding-box jitter without phase distortion.
* **Periodicity & Energy Gate:** Computes normalized autocorrelation across plausible cadence lags (0.4–3.0 Hz) weighted by a clamped RMS energy ratio relative to calibration, rejecting idle sway and aperiodic fidgeting without requiring negative calibration recordings. 
* **Augmented 2D Butterfly Grid:** Projects the normalized `(x, y)` trajectory onto a Gaussian-blurred 16×16 density grid. During calibration, templates are augmented across ±10° rotations and horizontal flips to tolerate phone-mount tilt changes across sessions.
* **Adaptive Threshold & Hysteresis:** Sets a 1-class threshold automatically from the calibration windows' self-scores and applies hysteresis (`ActivityHysteresis`) so brief pauses do not cause UI flicker.


### Real-Time Step Counting (`StepCounterService`)

* **Online Bandpass Filtering:** Normalizes vertical (`y`) head motion by face size and applies a time-aware 1st-order EMA high-pass (0.5 Hz) and low-pass (3.5 Hz) filter per camera frame with O(1) overhead.
* **Adaptive Peak & Trough Detection:** Scales the peak amplitude threshold to the active prototype's calibrated RMS (`calibRms`), requires a trough re-arm between peaks, and enforces a 250 ms refractory period (up to 240 spm) to prevent double-counting. 
* **Activity & Dropout Gating:** Only increments steps when `ActivityHysteresis` confirms active exercise (when prototypes exist) and resets filter state on ML Kit face-loss (`-9999`) or frame gaps without losing the accumulated count.
* **Cadence Estimation:** Computes real-time steps per minute (spm) from the median inter-step interval across recent steps and resets to 0 after 2.5 seconds of inactivity.


### Outlier Detection & Frequency Analysis

* **Outlier Filtering (MAD):** Detects and linearly interpolates coordinate spikes for JSON export, FFT, and the optional Outlier Visualization overlay.
* **Frequency Analysis (FFT):** Computes dominant horizontal cadence in Hz and steps/min in a background isolate via `fftea`.

## Storage

* **Saved Prototypes:** Stored in the app documents directory as `exercise_prototypes.json`


## Project Structure

```
lib/
├── constants/
│   └── constants.dart                    # Application constants
├── cubit/
│   ├── face_detection_cubit.dart         # State management, calibration, prediction & step loop
│   └── face_detection_state.dart         # State definitions
├── device/
│   └── mlkit_face_camera_repository.dart # Camera, ML Kit face center, size & timestamps
├── screens/
│   └── face_tracking_screen.dart         # Main camera UI, calibration dialog & HUD overlays
├── services/
│   ├── prototype_matcher_service.dart    # 10s calibration, Butterworth DSP & 2D butterfly matcher
│   ├── step_counter_service.dart         # Per-frame vertical head-bob step & cadence counter
│   └── fft_service.dart                  # Fast Fourier Transform service
├── utils/
│   └── outlier_detection_utils.dart      # MAD outlier detection algorithm
├── widgets/
│   ├── dot_painter.dart                  # Face tracking dot overlay
│   ├── step_counter_widget.dart          # Real-time step count & spm HUD overlay
│   ├── trajectory_comparison_widget.dart # Live vs. calibrated 16x16 butterfly trajectory overlay
│   ├── frequency_bar_chart_widget.dart   # Frequency spectrum & cadence display
│   ├── metadata_indicator_widget.dart    # FPS, buffer & prototype count HUD
│   ├── model_results_widget.dart         # Activity prediction & confidence bar
│   ├── outlier_visualization_widget.dart # MAD outlier visualization
│   └── status_message_widget.dart        # Toast/status banner
└── main.dart                             # Application entry point
```

## Troubleshooting

* **Calibration fails ("Not enough valid face frames"):** Ensure your face stays inside the camera frame with adequate lighting for the full 10-second capture.
* **False positives or missed detections:** Recalibrate from your normal workout pace and distance; check the Trajectory overlay to confirm the live trail overlaps the cyan calibrated heatmap.
* **Missed or double-counted steps:** Ensure your calibrated prototype is active (green HUD border). If needed, adjust the `calibRms` threshold multiplier or `_minStepIntervalMs` in `StepCounterService`.
* **Camera not initializing:** Verify camera permissions are granted.

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## Acknowledgments

- Google ML Kit for face detection capabilities
- Flutter team for the excellent framework
- fftea package for Fast Fourier Transform calculations