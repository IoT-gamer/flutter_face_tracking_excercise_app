import 'package:material_ui/material_ui.dart';

class StepCounterWidget extends StatelessWidget {
  final int stepCount;
  final double stepsPerMinute;
  final bool isExercising;
  final bool isVisible;
  final VoidCallback onReset;

  const StepCounterWidget({
    super.key,
    required this.stepCount,
    required this.stepsPerMinute,
    required this.isExercising,
    required this.isVisible,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    if (!isVisible) {
      return const SizedBox.shrink();
    }

    final Color accentColor = isExercising
        ? Colors.greenAccent
        : Colors.white70;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.black.withAlpha(179),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isExercising
              ? Colors.greenAccent.withOpacity(0.6)
              : Colors.white24,
          width: 1.0,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.directions_walk, color: accentColor, size: 16),
              const SizedBox(width: 4),
              const Text(
                'STEPS',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.8,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: onReset,
                child: const Icon(
                  Icons.refresh,
                  color: Colors.white60,
                  size: 16,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '$stepCount',
            style: TextStyle(
              color: accentColor,
              fontSize: 28,
              fontWeight: FontWeight.bold,
              height: 1.1,
              decoration: TextDecoration.none,
            ),
          ),
          Text(
            '${stepsPerMinute.toStringAsFixed(0)} spm',
            style: TextStyle(
              color: Colors.cyan[200],
              fontSize: 12,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }
}
