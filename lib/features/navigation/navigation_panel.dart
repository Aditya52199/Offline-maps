import 'package:flutter/material.dart';

class NavigationPanel extends StatelessWidget {
  final String destinationName;
  final String distance;
  final String duration;
  final VoidCallback onStopNavigation;

  /// When true the route is a straight-line fallback, not a real road route.
  final bool isStraightLine;

  const NavigationPanel({
    super.key,
    required this.destinationName,
    required this.distance,
    required this.duration,
    required this.onStopNavigation,
    this.isStraightLine = false,
  });

  @override
  Widget build(BuildContext context) {
    final routeLabel = isStraightLine ? 'Straight line' : 'Road route';
    final routeIcon  = isStraightLine ? Icons.warning_amber_rounded : Icons.alt_route;
    final routeColor = isStraightLine ? Colors.orange : Colors.green;

    return Card(
      elevation: 10,
      shadowColor: Colors.black38,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top banner
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  const Icon(Icons.navigation, color: Colors.blue, size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Navigate to',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.blueGrey,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          destinationName,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.grey),
                    onPressed: onStopNavigation,
                  ),
                ],
              ),
            ),

            if (isStraightLine)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded,
                        size: 14, color: Colors.orange.shade700),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Road not found in offline graph — showing straight-line estimate',
                        style: TextStyle(
                            fontSize: 11, color: Colors.orange.shade700),
                      ),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _metric(Icons.straighten, distance, 'Distance', Colors.blue),
                _metric(Icons.timer_outlined, duration, 'Est. Time', Colors.orange),
                _metric(routeIcon, '100%', routeLabel, routeColor),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(IconData icon, String value, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: color.withAlpha(20),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
                fontWeight: FontWeight.bold, fontSize: 15, color: color),
          ),
          Text(
            label,
            style: TextStyle(
                color: Colors.grey.shade600,
                fontSize: 11,
                fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}
