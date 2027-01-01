import 'package:flutter/material.dart';
import '../formatting/p1_formatters.dart';
import 'qadora_brand.dart';

class FloatingPillNavItem {
  final IconData icon;
  final IconData? activeIcon;
  final String label;
  final int badgeCount;

  const FloatingPillNavItem({
    required this.icon,
    required this.label,
    this.activeIcon,
    this.badgeCount = 0,
  });
}

/// Floating pill bottom navigation bar in Qadora Purple & Golden Yellow:
/// - Outer rounded corners are 100% transparent (`Scaffold.extendBody = true`).
/// - Deep Purple floating pill bar with soft elevation shadow.
/// - Active item highlighted as a Golden Yellow capsule with dark readable text (`QadoraPalette.goldInk`).
class FloatingPillNav extends StatelessWidget {
  /// Geometry contract shared with QadoraLayout.bottomClearance.
  static const double barHeight = 64;
  static const double bottomMargin = 14;
  final int currentIndex;
  final List<FloatingPillNavItem> items;
  final ValueChanged<int> onTap;
  final Color barBackgroundColor;
  final Color activePillColor;
  final Color activeTextColor;
  final Color inactiveTextColor;
  final Color badgeColor;
  final Color badgeTextColor;

  const FloatingPillNav({
    super.key,
    required this.currentIndex,
    required this.items,
    required this.onTap,
    this.barBackgroundColor = QadoraPalette.deepPurple,
    this.activePillColor = QadoraPalette.gold,
    this.activeTextColor = QadoraPalette.goldInk,
    this.inactiveTextColor = const Color(0xFFE5DEF2),
    this.badgeColor = QadoraPalette.gold,
    this.badgeTextColor = QadoraPalette.goldInk,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return Material(
      color: Colors.transparent,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          bottomInset > 0 ? bottomInset + 8 : 14,
        ),
        child: Container(
          height: barHeight,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: barBackgroundColor.withValues(alpha: 0.97),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.14),
              width: 1.1,
            ),
            boxShadow: [
              BoxShadow(
                color: QadoraPalette.plumDark.withValues(alpha: 0.28),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List<Widget>.generate(items.length, (index) {
              final item = items[index];
              final active = index == currentIndex;
              final fg = active ? activeTextColor : inactiveTextColor;
              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTap(index),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: active ? activePillColor : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: [
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              active ? (item.activeIcon ?? item.icon) : item.icon,
                              size: 21,
                              color: fg,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.visible,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                                color: fg,
                              ),
                            ),
                          ],
                        ),
                        if (item.badgeCount > 0)
                          Positioned(
                            top: 2,
                            right: 8,
                            child: TweenAnimationBuilder<double>(
                              key: ValueKey<int>(item.badgeCount),
                              tween: Tween<double>(begin: 1.32, end: 1.0),
                              duration: const Duration(milliseconds: 320),
                              curve: Curves.elasticOut,
                              builder: (_, scale, child) =>
                                  Transform.scale(scale: scale, child: child),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minWidth: 18,
                                  minHeight: 18,
                                ),
                                padding: const EdgeInsets.symmetric(horizontal: 5),
                                decoration: BoxDecoration(
                                  color: active
                                      ? QadoraPalette.royalPurple
                                      : badgeColor,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: active
                                        ? QadoraPalette.gold
                                        : barBackgroundColor,
                                    width: 1.5,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  P1Formatters.toWesternDigits('${item.badgeCount}'),
                                  style: TextStyle(
                                    color: active ? Colors.white : badgeTextColor,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
