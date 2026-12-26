import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:integral_isolates/integral_isolates.dart';
import 'package:path_provider/path_provider.dart';

/// Saved 10-second calibration prototype for a single exercise machine.
class ExercisePrototype {
  final String name;
  final double calibRms;
  final double threshold;
  final List<List<double>> templates; // Augmented 16x16 L2-normalized grids
  final List<double> displayGrid; // 0-deg unflipped 16x16 heatmap for UI
  final DateTime createdAt;

  const ExercisePrototype({
    required this.name,
    required this.calibRms,
    required this.threshold,
    required this.templates,
    required this.displayGrid,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'calibRms': calibRms,
    'threshold': threshold,
    'templates': templates,
    'displayGrid': displayGrid,
    'createdAt': createdAt.toIso8601String(),
  };

  factory ExercisePrototype.fromJson(Map<String, dynamic> json) {
    final templates = (json['templates'] as List)
        .map((t) => (t as List).map((v) => (v as num).toDouble()).toList())
        .toList();
    final displayGrid = json['displayGrid'] != null
        ? (json['displayGrid'] as List)
              .map((v) => (v as num).toDouble())
              .toList()
        : (templates.isNotEmpty ? templates.first : <double>[]);

    return ExercisePrototype(
      name: json['name'] as String,
      calibRms: (json['calibRms'] as num).toDouble(),
      threshold: (json['threshold'] as num).toDouble(),
      templates: templates,
      displayGrid: displayGrid,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
  }
}

/// Result returned for each live window.
class PrototypeMatchResult {
  final String activity; // Matched machine name or 'standing'
  final String
  matchedPrototypeName; // Best-scoring prototype name (even if below threshold)
  final double confidence; // 0.0 .. 1.0 UI-friendly score
  final double rawScore;
  final double threshold;
  final double cadenceHz;
  final bool isExercising;
  final List<List<double>>
  liveTrajectory; // [[x, y], ...] normalized to [-1, 1]
  final List<double> calibratedGrid; // 256 floats (16x16)

  const PrototypeMatchResult({
    required this.activity,
    required this.matchedPrototypeName,
    required this.confidence,
    required this.rawScore,
    required this.threshold,
    required this.cadenceHz,
    required this.isExercising,
    required this.liveTrajectory,
    required this.calibratedGrid,
  });
}

/// Smooths state transitions so brief pauses or transition windows don't flicker.
class ActivityHysteresis {
  final int enterHitsRequired;
  final int exitMissesRequired;

  String _currentActivity = 'standing';
  int _consecutiveHits = 0;
  int _consecutiveMisses = 0;
  String? _pendingActivity;

  ActivityHysteresis({this.enterHitsRequired = 3, this.exitMissesRequired = 4});

  String update(PrototypeMatchResult raw) {
    if (raw.isExercising) {
      _consecutiveMisses = 0;
      if (_currentActivity == raw.activity) {
        _consecutiveHits = enterHitsRequired;
        return _currentActivity;
      }
      if (_pendingActivity == raw.activity) {
        _consecutiveHits++;
      } else {
        _pendingActivity = raw.activity;
        _consecutiveHits = 1;
      }
      if (_consecutiveHits >= enterHitsRequired) {
        _currentActivity = raw.activity;
        _pendingActivity = null;
      }
    } else {
      _consecutiveHits = 0;
      _pendingActivity = null;
      if (_currentActivity != 'standing') {
        _consecutiveMisses++;
        if (_consecutiveMisses >= exitMissesRequired) {
          _currentActivity = 'standing';
          _consecutiveMisses = 0;
        }
      }
    }
    return _currentActivity;
  }

  void reset() {
    _currentActivity = 'standing';
    _consecutiveHits = 0;
    _consecutiveMisses = 0;
    _pendingActivity = null;
  }
}

/// Few-shot / 10-second on-device calibration & matching service.
class PrototypeMatcherService {
  static const String _storageFilename = 'exercise_prototypes.json';
  static const int _gridSize = 16;
  static const List<double> _rotationAnglesDeg = [-10.0, -5.0, 0.0, 5.0, 10.0];
  static const double _lowCutHz = 0.35;
  static const double _highCutHz = 5.0;
  static const double _minCadenceHz = 0.40;
  static const double _maxCadenceHz = 3.00;
  static const double _targetResampleHz = 25.0;

  static final StatefulIsolate _isolate = StatefulIsolate(
    backpressureStrategy: ReplaceBackpressureStrategy(),
  );

  final Map<String, ExercisePrototype> _prototypes = {};

  List<ExercisePrototype> get prototypes => _prototypes.values.toList();
  bool get hasPrototypes => _prototypes.isNotEmpty;

  void dispose() {
    _isolate.dispose();
  }

  Future<File> get _storageFile async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_storageFilename');
  }

  Future<void> loadPrototypes() async {
    try {
      final file = await _storageFile;
      if (!file.existsSync()) return;
      final content = await file.readAsString();
      if (content.isEmpty) return;
      final decoded = jsonDecode(content) as List<dynamic>;
      _prototypes.clear();
      for (final item in decoded) {
        final proto = ExercisePrototype.fromJson(item as Map<String, dynamic>);
        _prototypes[proto.name] = proto;
      }
    } catch (e) {
      print('Error loading prototypes: $e');
    }
  }

  Future<void> _persistPrototypes() async {
    final file = await _storageFile;
    final payload = _prototypes.values.map((p) => p.toJson()).toList();
    await file.writeAsString(jsonEncode(payload));
  }

  Future<void> deletePrototype(String name) async {
    _prototypes.remove(name);
    await _persistPrototypes();
  }

  /// Calibrates a custom exercise machine from a ~10-second recording.
  ///
  /// [rawFrames] is a list of `[x, y]` or `[x, y, faceSize, timestampMs]` points.
  /// Automatically discards the first ~1.5s warm-up if enough frames exist,
  /// slices overlapping 100-frame windows, and builds rotated/flipped templates.
  Future<ExercisePrototype> calibrateFromRecording({
    required String name,
    required List<List<double>> rawFrames,
    int fallbackFps = 30,
    int windowLength = 100,
  }) async {
    final protoMap = await _isolate.compute(_buildPrototypeIsolate, {
      'name': name,
      'frames': rawFrames,
      'fps': fallbackFps.toDouble(),
      'windowLength': windowLength,
    });

    final proto = ExercisePrototype.fromJson(protoMap);
    _prototypes[proto.name] = proto;
    await _persistPrototypes();
    return proto;
  }

  /// Matches a live window (typically 80–100 frames) against all saved prototypes.
  ///
  /// Also runs when no prototypes are saved yet so the UI can render `liveTrajectory`
  /// during an active 10-second calibration.
  Future<PrototypeMatchResult> matchWindow(
    List<List<double>> windowFrames, {
    int fallbackFps = 30,
  }) async {
    if (windowFrames.length < 30) {
      return const PrototypeMatchResult(
        activity: 'standing',
        matchedPrototypeName: '',
        confidence: 0.0,
        rawScore: 0.0,
        threshold: 0.0,
        cadenceHz: 0.0,
        isExercising: false,
        liveTrajectory: [],
        calibratedGrid: [],
      );
    }

    final result = await _isolate.compute(_matchWindowIsolate, {
      'frames': windowFrames,
      'fps': fallbackFps.toDouble(),
      'prototypes': _prototypes.values.map((p) => p.toJson()).toList(),
    });

    final liveTraj = (result['liveTrajectory'] as List)
        .map((pt) => (pt as List).map((v) => (v as num).toDouble()).toList())
        .toList();
    final calibGrid = (result['calibratedGrid'] as List)
        .map((v) => (v as num).toDouble())
        .toList();

    return PrototypeMatchResult(
      activity: result['activity'] as String,
      matchedPrototypeName: result['matchedPrototypeName'] as String,
      confidence: (result['confidence'] as num).toDouble(),
      rawScore: (result['rawScore'] as num).toDouble(),
      threshold: (result['threshold'] as num).toDouble(),
      cadenceHz: (result['cadenceHz'] as num).toDouble(),
      isExercising: result['isExercising'] as bool,
      liveTrajectory: liveTraj,
      calibratedGrid: calibGrid,
    );
  }

  // ==================== ISOLATE ENTRYPOINTS ====================

  static Map<String, dynamic> _buildPrototypeIsolate(
    Map<dynamic, dynamic> params,
  ) {
    final String name = params['name'] as String;
    final List<List<double>> rawFrames = (params['frames'] as List)
        .map((p) => (p as List).map((v) => (v as num).toDouble()).toList())
        .toList();
    final double fallbackFps = (params['fps'] as num).toDouble();
    final int windowLen = params['windowLength'] as int;

    // Filter out invalid sentinel frames (e.g. -9999 / screenSize)
    final valid = rawFrames
        .where((p) => p.length >= 2 && p[0].abs() < 10.0 && p[1].abs() < 10.0)
        .toList();

    if (valid.length < 40) {
      throw StateError('Not enough valid face frames for calibration.');
    }

    // Discard first 1.5s warm-up if recording is long enough (> 5s)
    final int trimStart = valid.length > (windowLen * 1.8)
        ? (fallbackFps * 1.5).round()
        : 0;
    final trimmed = valid.sublist(trimStart);

    // Slice into overlapping windows (stride ~ 0.5 * windowLen)
    final windows = <List<List<double>>>[];
    final int effectiveWin = math.min(windowLen, trimmed.length);
    final int stride = math.max(15, effectiveWin ~/ 2);
    for (
      int start = 0;
      start + effectiveWin <= trimmed.length;
      start += stride
    ) {
      windows.add(trimmed.sublist(start, start + effectiveWin));
    }
    if (windows.isEmpty) {
      windows.add(trimmed);
    }

    // Preprocess each calibration window
    final processed = <_ProcessedWindow>[];
    for (final w in windows) {
      processed.add(_preprocessWindow(w, fallbackFps));
    }

    // Median RMS across calibration windows
    final rmsValues = processed.map((w) => w.rms).toList()..sort();
    final double calibRms = _medianSorted(rmsValues);

    // Average 0-deg unflipped 16x16 grids for UI heatmap display
    final displayGrid = List<double>.filled(_gridSize * _gridSize, 0.0);
    for (final w in processed) {
      final g = _makeButterflyGrid(w.x, w.y, angleDeg: 0.0, flipX: false);
      for (int i = 0; i < displayGrid.length; i++) {
        displayGrid[i] += g[i];
      }
    }
    double displayNormSq = 0.0;
    for (final v in displayGrid) {
      displayNormSq += v * v;
    }
    final double displayNorm = math.sqrt(displayNormSq) + 1e-8;
    for (int i = 0; i < displayGrid.length; i++) {
      displayGrid[i] /= displayNorm;
    }

    // Build augmented 16x16 butterfly templates (cap to 5 representative windows)
    final step = math.max(1, processed.length ~/ 5);
    final templates = <List<double>>[];
    for (int i = 0; i < processed.length; i += step) {
      final w = processed[i];
      for (final angle in _rotationAnglesDeg) {
        templates.add(
          _makeButterflyGrid(w.x, w.y, angleDeg: angle, flipX: false),
        );
        templates.add(
          _makeButterflyGrid(w.x, w.y, angleDeg: angle, flipX: true),
        );
      }
    }

    // Self-score calibration windows to derive an adaptive 1-class threshold
    final selfScores = <double>[];
    for (final w in processed) {
      final s = _scoreProcessedWindow(w, calibRms, templates);
      selfScores.add(s.score);
    }
    selfScores.sort();
    final double calibMedianScore = _medianSorted(selfScores);
    final double threshold = (0.82 * calibMedianScore).clamp(0.45, 0.72);

    return ExercisePrototype(
      name: name,
      calibRms: calibRms,
      threshold: threshold,
      templates: templates,
      displayGrid: displayGrid,
      createdAt: DateTime.now(),
    ).toJson();
  }

  static Map<String, dynamic> _matchWindowIsolate(
    Map<dynamic, dynamic> params,
  ) {
    final List<List<double>> frames = (params['frames'] as List)
        .map((p) => (p as List).map((v) => (v as num).toDouble()).toList())
        .toList();
    final double fallbackFps = (params['fps'] as num).toDouble();
    final List<ExercisePrototype> protos = (params['prototypes'] as List)
        .map((j) => ExercisePrototype.fromJson(j as Map<String, dynamic>))
        .toList();

    final valid = frames
        .where((p) => p.length >= 2 && p[0].abs() < 10.0 && p[1].abs() < 10.0)
        .toList();

    if (valid.length < 30) {
      return {
        'activity': 'standing',
        'matchedPrototypeName': '',
        'confidence': 0.0,
        'rawScore': 0.0,
        'threshold': 0.0,
        'cadenceHz': 0.0,
        'isExercising': false,
        'liveTrajectory': <List<double>>[],
        'calibratedGrid': <double>[],
      };
    }

    final processed = _preprocessWindow(valid, fallbackFps);
    final liveTrajectory = _normalizeForDisplay(processed.x, processed.y);

    if (protos.isEmpty) {
      final acfX = _autocorrPeak(processed.x, processed.fs);
      final acfY = _autocorrPeak(processed.y, processed.fs);
      final cadenceHz = acfX.peak >= acfY.peak ? acfX.freqHz : acfY.freqHz;
      return {
        'activity': 'standing',
        'matchedPrototypeName': '',
        'confidence': 0.0,
        'rawScore': 0.0,
        'threshold': 0.0,
        'cadenceHz': cadenceHz,
        'isExercising': false,
        'liveTrajectory': liveTrajectory,
        'calibratedGrid': <double>[],
      };
    }

    ExercisePrototype? bestProto;
    double bestScore = -1.0;
    double bestCadence = 0.0;

    for (final proto in protos) {
      final res = _scoreProcessedWindow(
        processed,
        proto.calibRms,
        proto.templates,
      );
      if (res.score > bestScore) {
        bestScore = res.score;
        bestCadence = res.cadenceHz;
        bestProto = proto;
      }
    }

    if (bestProto == null) {
      return {
        'activity': 'standing',
        'matchedPrototypeName': '',
        'confidence': 0.0,
        'rawScore': 0.0,
        'threshold': 0.0,
        'cadenceHz': 0.0,
        'isExercising': false,
        'liveTrajectory': liveTrajectory,
        'calibratedGrid': <double>[],
      };
    }

    final bool isExercising = bestScore >= bestProto.threshold;
    // Map rawScore cleanly to [0.5, 1.0] confidence for ModelResultsWidget
    final double confidence = isExercising
        ? (0.5 +
                  0.5 *
                      ((bestScore - bestProto.threshold) /
                          (1.0 - bestProto.threshold + 1e-6)))
              .clamp(0.5, 1.0)
        : (1.0 - (bestScore / (bestProto.threshold + 1e-6)) * 0.5).clamp(
            0.5,
            1.0,
          );

    return {
      'activity': isExercising ? bestProto.name : 'standing',
      'matchedPrototypeName': bestProto.name,
      'confidence': confidence,
      'rawScore': bestScore,
      'threshold': bestProto.threshold,
      'cadenceHz': bestCadence,
      'isExercising': isExercising,
      'liveTrajectory': liveTrajectory,
      'calibratedGrid': bestProto.displayGrid,
    };
  }

  // ==================== DSP & MATCHING CORE ====================

  static _ProcessedWindow _preprocessWindow(
    List<List<double>> frames,
    double fallbackFps,
  ) {
    List<double> xs = frames.map((p) => p[0]).toList();
    List<double> ys = frames.map((p) => p[1]).toList();
    double fs = fallbackFps;

    // 1. Optional face-size scale normalization if frame has [x, y, faceSize, ...]
    if (frames.first.length >= 3) {
      final sizes = frames.map((p) => p[2]).where((s) => s > 1e-4).toList()
        ..sort();
      if (sizes.isNotEmpty) {
        final medSize = _medianSorted(sizes);
        xs = xs.map((v) => v / medSize).toList();
        ys = ys.map((v) => v / medSize).toList();
      }
    }

    // 2. Optional uniform resampling to 25 Hz if frame has [x, y, faceSize, timestampMs]
    if (frames.first.length >= 4) {
      final ts = frames.map((p) => p[3]).toList();
      final durationMs = ts.last - ts.first;
      if (durationMs > 500.0) {
        final resampled = _resampleUniform(ts, xs, ys, _targetResampleHz);
        xs = resampled.x;
        ys = resampled.y;
        fs = _targetResampleHz;
      }
    }

    // 3. Linear detrend
    xs = _linearDetrend(xs);
    ys = _linearDetrend(ys);

    // 4. Zero-phase 2nd-order Butterworth bandpass (0.35 Hz HP + 5.0 Hz LP)
    final hp = _biquadHighpass(_lowCutHz, fs);
    final lp = _biquadLowpass(math.min(_highCutHz, fs * 0.45), fs);
    xs = _applyBiquadZeroPhase(_applyBiquadZeroPhase(xs, hp), lp);
    ys = _applyBiquadZeroPhase(_applyBiquadZeroPhase(ys, hp), lp);

    // 5. Joint RMS energy
    double sqSum = 0.0;
    for (int i = 0; i < xs.length; i++) {
      sqSum += xs[i] * xs[i] + ys[i] * ys[i];
    }
    final double rms = math.sqrt(sqSum / xs.length);

    return _ProcessedWindow(x: xs, y: ys, fs: fs, rms: rms);
  }

  static _ScoreResult _scoreProcessedWindow(
    _ProcessedWindow w,
    double calibRms,
    List<List<double>> templates,
  ) {
    final acfX = _autocorrPeak(w.x, w.fs);
    final acfY = _autocorrPeak(w.y, w.fs);
    final double acf = math.max(acfX.peak, acfY.peak);
    final double cadenceHz = acfX.peak >= acfY.peak ? acfX.freqHz : acfY.freqHz;

    // Clamped energy ratio penalizes tiny standing sway
    final double eRatio = math.min(w.rms / (0.35 * calibRms + 1e-8), 1.0);
    final double gateScore = acf * eRatio;

    // Max cosine similarity across augmented 16x16 butterfly templates
    final liveGrid = _makeButterflyGrid(w.x, w.y);
    double maxSim = 0.0;
    for (final t in templates) {
      double dot = 0.0;
      for (int i = 0; i < liveGrid.length; i++) {
        dot += t[i] * liveGrid[i];
      }
      if (dot > maxSim) maxSim = dot;
    }

    final double combined = 0.5 * gateScore + 0.5 * maxSim * eRatio;
    return _ScoreResult(score: combined, cadenceHz: cadenceHz);
  }

  static List<List<double>> _normalizeForDisplay(
    List<double> xs,
    List<double> ys,
  ) {
    final int n = xs.length;
    if (n == 0) return const [];
    double sqSum = 0.0;
    for (int i = 0; i < n; i++) {
      sqSum += xs[i] * xs[i] + ys[i] * ys[i];
    }
    final double scale = math.sqrt(sqSum / (2.0 * n)) + 1e-8;
    return List<List<double>>.generate(
      n,
      (i) => [
        (xs[i] / (2.5 * scale)).clamp(-1.0, 1.0),
        (ys[i] / (2.5 * scale)).clamp(-1.0, 1.0),
      ],
    );
  }

  static ({List<double> x, List<double> y}) _resampleUniform(
    List<double> ts,
    List<double> xs,
    List<double> ys,
    double targetHz,
  ) {
    final double t0 = ts.first;
    final double tEnd = ts.last;
    final double dt = 1000.0 / targetHz;
    final int nOut = math.max(30, ((tEnd - t0) / dt).floor() + 1);
    final outX = List<double>.filled(nOut, 0.0);
    final outY = List<double>.filled(nOut, 0.0);

    int j = 0;
    for (int i = 0; i < nOut; i++) {
      final t = t0 + i * dt;
      while (j < ts.length - 2 && ts[j + 1] < t) {
        j++;
      }
      final span = ts[j + 1] - ts[j];
      final alpha = span > 1e-6 ? ((t - ts[j]) / span).clamp(0.0, 1.0) : 0.0;
      outX[i] = xs[j] + (xs[j + 1] - xs[j]) * alpha;
      outY[i] = ys[j] + (ys[j + 1] - ys[j]) * alpha;
    }
    return (x: outX, y: outY);
  }

  static List<double> _linearDetrend(List<double> seq) {
    final int n = seq.length;
    if (n < 2) return List<double>.from(seq);
    final double meanX = (n - 1) / 2.0;
    double meanY = 0.0;
    for (final v in seq) {
      meanY += v;
    }
    meanY /= n;

    double num = 0.0;
    double den = 0.0;
    for (int i = 0; i < n; i++) {
      final dx = i - meanX;
      num += dx * (seq[i] - meanY);
      den += dx * dx;
    }
    final double slope = den > 1e-12 ? num / den : 0.0;
    final double intercept = meanY - slope * meanX;
    return List<double>.generate(n, (i) => seq[i] - (slope * i + intercept));
  }

  static List<double> _biquadLowpass(double fc, double fs) {
    final w0 = 2.0 * math.pi * fc / fs;
    final c = math.cos(w0);
    final s = math.sin(w0);
    final alpha = s / math.sqrt2; // Q = 1/sqrt(2) Butterworth
    final a0 = 1.0 + alpha;
    return [
      (1.0 - c) / (2.0 * a0),
      (1.0 - c) / a0,
      (1.0 - c) / (2.0 * a0),
      (-2.0 * c) / a0,
      (1.0 - alpha) / a0,
    ];
  }

  static List<double> _biquadHighpass(double fc, double fs) {
    final w0 = 2.0 * math.pi * fc / fs;
    final c = math.cos(w0);
    final s = math.sin(w0);
    final alpha = s / math.sqrt2;
    final a0 = 1.0 + alpha;
    return [
      (1.0 + c) / (2.0 * a0),
      -(1.0 + c) / a0,
      (1.0 + c) / (2.0 * a0),
      (-2.0 * c) / a0,
      (1.0 - alpha) / a0,
    ];
  }

  static List<double> _applyBiquadZeroPhase(
    List<double> xs,
    List<double> coeff,
  ) {
    final int n = xs.length;
    final int pad = math.min(12, n - 1);
    final padded = List<double>.filled(n + 2 * pad, 0.0);

    // Reflection padding to suppress edge transients
    for (int i = 0; i < pad; i++) {
      padded[i] = 2.0 * xs[0] - xs[pad - i];
    }
    for (int i = 0; i < n; i++) {
      padded[pad + i] = xs[i];
    }
    for (int i = 0; i < pad; i++) {
      padded[pad + n + i] = 2.0 * xs[n - 1] - xs[n - 2 - i];
    }

    List<double> runPass(List<double> seq) {
      final b0 = coeff[0], b1 = coeff[1], b2 = coeff[2];
      final a1 = coeff[3], a2 = coeff[4];
      final out = List<double>.filled(seq.length, 0.0);
      double x1 = seq[0], x2 = seq[0], y1 = seq[0], y2 = seq[0];
      for (int i = 0; i < seq.length; i++) {
        final x0 = seq[i];
        final y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
        out[i] = y0;
        x2 = x1;
        x1 = x0;
        y2 = y1;
        y1 = y0;
      }
      return out;
    }

    final fwd = runPass(padded);
    final rev = runPass(fwd.reversed.toList()).reversed.toList();
    return rev.sublist(pad, pad + n);
  }

  static ({double peak, double freqHz}) _autocorrPeak(
    List<double> sig,
    double fs,
  ) {
    final int n = sig.length;
    double mean = 0.0;
    for (final v in sig) {
      mean += v;
    }
    mean /= n;

    double energy = 0.0;
    final centered = List<double>.filled(n, 0.0);
    for (int i = 0; i < n; i++) {
      final d = sig[i] - mean;
      centered[i] = d;
      energy += d * d;
    }
    if (energy < 1e-10) return (peak: 0.0, freqHz: 0.0);

    final int minLag = math.max(2, (fs / _maxCadenceHz).floor());
    final int maxLag = math.min(n - 1, (fs / _minCadenceHz).floor());
    if (minLag >= maxLag) return (peak: 0.0, freqHz: 0.0);

    double bestR = 0.0;
    int bestLag = minLag;
    for (int lag = minLag; lag <= maxLag; lag++) {
      double dot = 0.0;
      for (int i = 0; i < n - lag; i++) {
        dot += centered[i] * centered[i + lag];
      }
      final double r = dot / energy;
      if (r > bestR) {
        bestR = r;
        bestLag = lag;
      }
    }
    return (peak: bestR, freqHz: fs / bestLag);
  }

  static List<double> _makeButterflyGrid(
    List<double> xs,
    List<double> ys, {
    double angleDeg = 0.0,
    bool flipX = false,
  }) {
    final int n = xs.length;
    final double rad = angleDeg * math.pi / 180.0;
    final double c = math.cos(rad);
    final double s = math.sin(rad);

    final rx = List<double>.filled(n, 0.0);
    final ry = List<double>.filled(n, 0.0);
    double sqSum = 0.0;

    for (int i = 0; i < n; i++) {
      final double x = flipX ? -xs[i] : xs[i];
      final double y = ys[i];
      final double nx = c * x - s * y;
      final double ny = s * x + c * y;
      rx[i] = nx;
      ry[i] = ny;
      sqSum += nx * nx + ny * ny;
    }

    final double scale = math.sqrt(sqSum / (2.0 * n)) + 1e-8;
    final grid = List<double>.filled(_gridSize * _gridSize, 0.0);

    for (int i = 0; i < n; i++) {
      final double px = (rx[i] / (2.5 * scale)).clamp(-1.0, 1.0);
      final double py = (ry[i] / (2.5 * scale)).clamp(-1.0, 1.0);
      final int bx = ((px + 1.0) * 0.5 * (_gridSize - 1)).floor();
      final int by = ((py + 1.0) * 0.5 * (_gridSize - 1)).floor();
      grid[by * _gridSize + bx] += 1.0;
    }

    // Separable 5-tap Gaussian blur (sigma = 1.0)
    const kernel = [0.06136, 0.24477, 0.38774, 0.24477, 0.06136];
    final tmp = List<double>.filled(_gridSize * _gridSize, 0.0);
    for (int r = 0; r < _gridSize; r++) {
      for (int col = 0; col < _gridSize; col++) {
        double acc = 0.0;
        for (int d = -2; d <= 2; d++) {
          final cc = (col + d).clamp(0, _gridSize - 1);
          acc += grid[r * _gridSize + cc] * kernel[d + 2];
        }
        tmp[r * _gridSize + col] = acc;
      }
    }

    final blurred = List<double>.filled(_gridSize * _gridSize, 0.0);
    double normSq = 0.0;
    for (int r = 0; r < _gridSize; r++) {
      for (int col = 0; col < _gridSize; col++) {
        double acc = 0.0;
        for (int d = -2; d <= 2; d++) {
          final rr = (r + d).clamp(0, _gridSize - 1);
          acc += tmp[rr * _gridSize + col] * kernel[d + 2];
        }
        blurred[r * _gridSize + col] = acc;
        normSq += acc * acc;
      }
    }

    final double norm = math.sqrt(normSq) + 1e-8;
    for (int i = 0; i < blurred.length; i++) {
      blurred[i] /= norm;
    }
    return blurred;
  }

  static double _medianSorted(List<double> sorted) {
    if (sorted.isEmpty) return 0.0;
    final int mid = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[mid]
        : 0.5 * (sorted[mid - 1] + sorted[mid]);
  }
}

class _ProcessedWindow {
  final List<double> x;
  final List<double> y;
  final double fs;
  final double rms;

  const _ProcessedWindow({
    required this.x,
    required this.y,
    required this.fs,
    required this.rms,
  });
}

class _ScoreResult {
  final double score;
  final double cadenceHz;

  const _ScoreResult({required this.score, required this.cadenceHz});
}
