import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class TrajectoryComparisonWidget extends StatelessWidget {
  final List<List<double>> liveTrajectory; // Normalized [-1, 1] points
  final List<double> calibratedGrid; // Flattened 16x16 density grid
  final String machineLabel;
  final bool isExercising;
  final bool isCalibrating;
  final int calibrationSecondsLeft;
  final double rawScore;
  final double threshold;
  final bool isVisible;

  const TrajectoryComparisonWidget({
    super.key,
    required this.liveTrajectory,
    required this.calibratedGrid,
    required this.machineLabel,
    required this.isExercising,
    required this.isCalibrating,
    required this.calibrationSecondsLeft,
    required this.rawScore,
    required this.threshold,
    required this.isVisible,
  });

  @override
  Widget build(BuildContext context) {
    if (!isVisible && !isCalibrating) {
      return const SizedBox.shrink();
    }

    final Color liveColor = isCalibrating
        ? Colors.orangeAccent
        : (isExercising ? Colors.greenAccent : Colors.amberAccent);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withAlpha(190),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isCalibrating
              ? Colors.orangeAccent.withOpacity(0.7)
              : (isExercising
                    ? Colors.greenAccent.withOpacity(0.6)
                    : Colors.white24),
          width: 1.2,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  isCalibrating
                      ? 'Calibrating: $machineLabel (${calibrationSecondsLeft}s)'
                      : (machineLabel.isNotEmpty
                            ? 'Trajectory vs. $machineLabel'
                            : 'Live Head Trajectory'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    decoration: TextDecoration.none,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (!isCalibrating && threshold > 0)
                Text(
                  '${rawScore.toStringAsFixed(2)} / ${threshold.toStringAsFixed(2)}',
                  style: TextStyle(
                    color: liveColor,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    decoration: TextDecoration.none,
                  ),
                ),
            ],
          ),
          if (isCalibrating) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ((10 - calibrationSecondsLeft) / 10.0).clamp(0.0, 1.0),
                backgroundColor: Colors.grey[800],
                valueColor: const AlwaysStoppedAnimation<Color>(
                  Colors.orangeAccent,
                ),
                minHeight: 6,
              ),
            ),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: 168,
            height: 168,
            child: CustomPaint(
              painter: TrajectoryComparisonPainter(
                liveTrajectory: liveTrajectory,
                calibratedGrid: calibratedGrid,
                liveColor: liveColor,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (calibratedGrid.isNotEmpty) ...[
                _legendDot(
                  Colors.cyanAccent.withOpacity(0.7),
                  'Calibrated',
                  isSquare: true,
                ),
                const SizedBox(width: 16),
              ],
              _legendDot(liveColor, isCalibrating ? 'Capturing' : 'Live'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _legendDot(Color color, String label, {bool isSquare = false}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            shape: isSquare ? BoxShape.rectangle : BoxShape.circle,
            borderRadius: isSquare ? BorderRadius.circular(2) : null,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            color: Colors.grey[300],
            fontSize: 11,
            decoration: TextDecoration.none,
          ),
        ),
      ],
    );
  }
}

class TrajectoryComparisonPainter extends CustomPainter {
  final List<List<double>> liveTrajectory;
  final List<double> calibratedGrid;
  final Color liveColor;

  static const int _gridSize = 16;

  TrajectoryComparisonPainter({
    required this.liveTrajectory,
    required this.calibratedGrid,
    required this.liveColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = Colors.grey[900]!.withOpacity(0.8);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
      bgPaint,
    );

    // 1. Crosshair axes (centered at 0,0)
    final axisPaint = Paint()
      ..color = Colors.white.withOpacity(0.15)
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      axisPaint,
    );
    canvas.drawLine(
      Offset(size.width / 2, 0),
      Offset(size.width / 2, size.height),
      axisPaint,
    );

    // 2. Calibrated 16x16 butterfly density heatmap
    if (calibratedGrid.length == _gridSize * _gridSize) {
      double maxVal = 0.0;
      for (final v in calibratedGrid) {
        if (v > maxVal) maxVal = v;
      }
      if (maxVal > 1e-8) {
        final cellW = size.width / _gridSize;
        final cellH = size.height / _gridSize;
        for (int r = 0; r < _gridSize; r++) {
          for (int c = 0; c < _gridSize; c++) {
            final norm = (calibratedGrid[r * _gridSize + c] / maxVal).clamp(
              0.0,
              1.0,
            );
            if (norm < 0.08) continue;
            final cellPaint = Paint()
              ..color = Colors.cyanAccent.withOpacity(norm * 0.55)
              ..style = PaintingStyle.fill;
            canvas.drawRect(
              Rect.fromLTWH(c * cellW, r * cellH, cellW + 0.5, cellH + 0.5),
              cellPaint,
            );
          }
        }
      }
    }

    // 3. Live trajectory polyline with time-fading trail
    if (liveTrajectory.length >= 2) {
      final n = liveTrajectory.length;
      Offset toCanvas(List<double> pt) {
        final x = ((pt[0] + 1.0) * 0.5).clamp(0.0, 1.0) * size.width;
        final y = ((pt[1] + 1.0) * 0.5).clamp(0.0, 1.0) * size.height;
        return Offset(x, y);
      }

      for (int i = 0; i < n - 1; i++) {
        final t = (i + 1) / n; // Older = fainter, newer = brighter
        final segPaint = Paint()
          ..color = liveColor.withOpacity(0.15 + 0.85 * math.pow(t, 1.4))
          ..strokeWidth = 1.2 + 1.8 * t
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          toCanvas(liveTrajectory[i]),
          toCanvas(liveTrajectory[i + 1]),
          segPaint,
        );
      }

      // Highlight current head position
      final head = toCanvas(liveTrajectory.last);
      canvas.drawCircle(
        head,
        5.5,
        Paint()..color = liveColor.withOpacity(0.35),
      );
      canvas.drawCircle(head, 3.0, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant TrajectoryComparisonPainter oldDelegate) => true;
}
