import 'package:material_ui/material_ui.dart';

class MetadataIndicatorWidget extends StatelessWidget {
  final int fps;
  final int queueLength;
  final int maxQueueLength;
  final int prototypeCount;

  const MetadataIndicatorWidget({
    super.key,
    required this.fps,
    required this.queueLength,
    required this.maxQueueLength,
    required this.prototypeCount,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.black.withAlpha(179),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            'FPS: $fps',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              decoration: TextDecoration.none,
            ),
          ),
          Text(
            'Points: $queueLength/$maxQueueLength',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              decoration: TextDecoration.none,
            ),
          ),
          if (prototypeCount > 0)
            Text(
              'Prototypes: $prototypeCount',
              style: const TextStyle(
                color: Colors.green,
                fontSize: 12,
                fontWeight: FontWeight.bold,
                decoration: TextDecoration.none,
              ),
            ),
        ],
      ),
    );
  }
}
