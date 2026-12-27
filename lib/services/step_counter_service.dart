import 'dart:collection';
import 'dart:math' as math;

class StepCounterSnapshot {
  final int stepCount;
  final double stepsPerMinute;
  final bool stepDetected;

  const StepCounterSnapshot({
    required this.stepCount,
    required this.stepsPerMinute,
    required this.stepDetected,
  });
}

/// Real-time per-frame vertical head-bob step counter.
class StepCounterService {
  static const double _hpCutoffHz = 0.5;
  static const double _lpCutoffHz = 3.5;
  static const double _minStepIntervalMs = 250.0; // Caps at 240 spm
  static const double _cadenceTimeoutMs = 2500.0;
  static const double _fallbackMinAmplitude = 0.015; // Face-height units
  static const int _cadenceHistorySize = 6;

  int _stepCount = 0;
  double _stepsPerMinute = 0.0;

  // Online filter state
  bool _filterInitialized = false;
  double _baselineY = 0.0;
  double _filteredY = 0.0;
  double _prev1Y = 0.0;
  double _prev2Y = 0.0;
  double _lastTsMs = 0.0;

  // Peak/trough state machine
  bool _isArmed = true;
  double _lastStepTsMs = 0.0;
  final ListQueue<double> _recentStepTimestamps = ListQueue<double>();

  int get stepCount => _stepCount;
  double get stepsPerMinute => _stepsPerMinute;

  /// Clears filter memory without resetting the total step count.
  /// Call this when ML Kit temporarily loses the face (-9999).
  void resetFilter() {
    _filterInitialized = false;
    _baselineY = 0.0;
    _filteredY = 0.0;
    _prev1Y = 0.0;
    _prev2Y = 0.0;
    _lastTsMs = 0.0;
    _isArmed = true;
  }

  /// Resets total steps, cadence, and filter state.
  void resetAll() {
    _stepCount = 0;
    _stepsPerMinute = 0.0;
    _lastStepTsMs = 0.0;
    _recentStepTimestamps.clear();
    resetFilter();
  }

  /// Processes a single normalized face sample `[x, y, faceSize, timestampMs]`.
  ///
  /// [isExercising] gates counting using the active prototype hysteresis state.
  /// [calibRms] scales the peak threshold to the calibrated machine's motion amplitude.
  StepCounterSnapshot processSample({
    required double y,
    required double faceSize,
    required double timestampMs,
    required bool isExercising,
    double calibRms = 0.0,
  }) {
    // Scale-normalize Y by face size (matching PrototypeMatcherService)
    final double yNorm = faceSize > 1e-4 ? (y / faceSize) : y;

    if (!_filterInitialized) {
      _baselineY = yNorm;
      _filteredY = 0.0;
      _prev1Y = 0.0;
      _prev2Y = 0.0;
      _lastTsMs = timestampMs;
      _filterInitialized = true;
      return StepCounterSnapshot(
        stepCount: _stepCount,
        stepsPerMinute: _stepsPerMinute,
        stepDetected: false,
      );
    }

    final double dtSec = (timestampMs - _lastTsMs) / 1000.0;
    _lastTsMs = timestampMs;

    // Reset filter on large timestamp gaps or out-of-order frames
    if (dtSec <= 0.0 || dtSec > 0.5) {
      resetFilter();
      return StepCounterSnapshot(
        stepCount: _stepCount,
        stepsPerMinute: _stepsPerMinute,
        stepDetected: false,
      );
    }

    // Time-aware 1st-order EMA high-pass (drift removal) + low-pass (jitter removal)
    final double rcHp = 1.0 / (2.0 * math.pi * _hpCutoffHz);
    final double alphaHp = dtSec / (rcHp + dtSec);
    _baselineY += alphaHp * (yNorm - _baselineY);
    final double detrended = yNorm - _baselineY;

    final double rcLp = 1.0 / (2.0 * math.pi * _lpCutoffHz);
    final double alphaLp = dtSec / (rcLp + dtSec);
    final double currY = _filteredY + alphaLp * (detrended - _filteredY);

    // Adaptive peak threshold in face-height units
    final double peakThreshold = calibRms > 0.0
        ? math.max(_fallbackMinAmplitude, calibRms * 0.22)
        : _fallbackMinAmplitude;

    bool stepDetected = false;

    // Re-arm once the signal crosses back down past the trough threshold
    if (!_isArmed && currY <= -peakThreshold * 0.35) {
      _isArmed = true;
    }

    // Detect 3-point local maximum at _prev1Y
    final bool isLocalPeak = _prev1Y > _prev2Y && _prev1Y >= currY;
    final bool refractoryPassed =
        (timestampMs - _lastStepTsMs) >= _minStepIntervalMs;

    if (isExercising &&
        _isArmed &&
        isLocalPeak &&
        _prev1Y >= peakThreshold &&
        refractoryPassed) {
      _stepCount++;
      _lastStepTsMs = timestampMs;
      _isArmed = false;
      stepDetected = true;

      _recentStepTimestamps.addLast(timestampMs);
      if (_recentStepTimestamps.length > _cadenceHistorySize) {
        _recentStepTimestamps.removeFirst();
      }
      _stepsPerMinute = _computeMedianSpm();
    } else if (_lastStepTsMs > 0 &&
        (timestampMs - _lastStepTsMs) > _cadenceTimeoutMs) {
      _stepsPerMinute = 0.0;
    }

    _prev2Y = _prev1Y;
    _prev1Y = currY;
    _filteredY = currY;

    return StepCounterSnapshot(
      stepCount: _stepCount,
      stepsPerMinute: _stepsPerMinute,
      stepDetected: stepDetected,
    );
  }

  double _computeMedianSpm() {
    if (_recentStepTimestamps.length < 2) return _stepsPerMinute;
    final list = _recentStepTimestamps.toList();
    final intervals = <double>[];
    for (int i = 1; i < list.length; i++) {
      final dt = list[i] - list[i - 1];
      if (dt >= _minStepIntervalMs && dt <= _cadenceTimeoutMs) {
        intervals.add(dt);
      }
    }
    if (intervals.isEmpty) return 0.0;
    intervals.sort();
    final int mid = intervals.length ~/ 2;
    final double medianMs = intervals.length.isOdd
        ? intervals[mid]
        : 0.5 * (intervals[mid - 1] + intervals[mid]);
    return medianMs > 0 ? 60000.0 / medianMs : 0.0;
  }
}
