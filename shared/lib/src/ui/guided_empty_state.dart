import 'package:flutter/material.dart';

/// Guided empty state widget with icon, clear explanation, and an actionable CTA button.
class GuidedEmptyState extends StatelessWidget {
  final IconData icon;
  final String titleAr;
  final String subtitleAr;
  final String actionLabelAr;
  final VoidCallback onAction;
  final Color accentColor;
  final Color accentInkColor;

  const GuidedEmptyState({
    super.key,
    required this.icon,
    required this.titleAr,
    required this.subtitleAr,
    required this.actionLabelAr,
    required this.onAction,
    this.accentColor = const Color(0xFF9BE03F),
    this.accentInkColor = const Color(0xFF172706),
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.18),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 32, color: accentInkColor),
            ),
            const SizedBox(height: 14),
            Text(
              titleAr,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF151912),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitleAr,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF687066),
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            ElevatedButton(
              onPressed: onAction,
              style: ElevatedButton.styleFrom(
                backgroundColor: accentColor,
                foregroundColor: accentInkColor,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 12,
                ),
                shape: const StadiumBorder(),
              ),
              child: Text(
                actionLabelAr,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
