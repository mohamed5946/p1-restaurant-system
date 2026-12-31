import 'package:flutter/material.dart';
import 'qadora_brand.dart';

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
    this.accentColor = QadoraPalette.gold,
    this.accentInkColor = QadoraPalette.goldInk,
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
              decoration: const BoxDecoration(
                color: QadoraPalette.purpleWash,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 32, color: QadoraPalette.royalPurple),
            ),
            const SizedBox(height: 14),
            Text(
              titleAr,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: QadoraPalette.titleInk,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitleAr,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: QadoraPalette.mutedInk,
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
