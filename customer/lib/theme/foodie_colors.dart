import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

/// Qadora Customer visual palette:
/// Royal Purple (`#5E2299`), Deep Purple (`#342F50`), Golden Yellow (`#FAAE09`)
/// with dark readable ink (`#1F1230`), warm golden orange (`#EA9508`),
/// soft neutral cards, dark purple toast, and parabolic fly-to-cart overlay.
class FoodieColors {
  const FoodieColors._();

  static const Color royalPurple = QadoraPalette.royalPurple;
  static const Color deepPurple = QadoraPalette.deepPurple;
  static const Color nightPurple = QadoraPalette.plumDark;
  static const Color midPurple = QadoraPalette.midPurple;
  static const Color softPurple = QadoraPalette.purpleWash;

  static const Color gold = QadoraPalette.gold;
  static const Color goldBright = Color(0xFFFFC02E);
  static const Color goldOrange = QadoraPalette.goldOrange;
  static const Color goldSoft = QadoraPalette.goldWash;
  static const Color goldInk = QadoraPalette.goldInk;

  static const Color emerald = QadoraPalette.emerald;
  static const Color emeraldSoft = QadoraPalette.emeraldWash;

  static const Color bg = QadoraPalette.surfaceBg;
  static const Color surface = Color(0xFFFFFFFF);
  static const Color fieldBg = QadoraPalette.fieldBg;
  static const Color fieldBorder = QadoraPalette.cardBorder;

  static const Color text = QadoraPalette.titleInk;
  static const Color textSecondary = QadoraPalette.mutedInk;
  static const Color textMuted = Color(0xFF8E849E);
  static const Color border = QadoraPalette.cardBorder;

  static const Color darkToast = QadoraPalette.plumDark;
  static const Color danger = QadoraPalette.crimson;
  static const Color dangerSoft = QadoraPalette.crimsonWash;
  static const Color warn = QadoraPalette.amber;
  static const Color warnSoft = QadoraPalette.amberWash;

  static Color parseHexColor(String hex, {Color fallback = royalPurple}) {
    final cleaned = hex.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      final rgb = int.tryParse(cleaned, radix: 16);
      if (rgb != null) {
        return Color(0xFF000000 | rgb);
      }
    } else if (cleaned.length == 8) {
      final argb = int.tryParse(cleaned, radix: 16);
      if (argb != null) {
        return Color(argb);
      }
    }
    return fallback;
  }

  static IconData categoryIconFor(String iconKey) => qadoraCategoryIcon(iconKey);
}

IconData qadoraCategoryIcon(String iconKey) {
  switch (iconKey.trim().toLowerCase()) {
    case 'all':
      return Icons.restaurant_menu_rounded;
    case 'koshary':
      return Icons.rice_bowl_rounded;
    case 'tagine':
      return Icons.soup_kitchen_rounded;
    case 'crepe':
      return Icons.brunch_dining_rounded;
    case 'pizza':
      return Icons.local_pizza_rounded;
    case 'addons':
    case 'sides':
      return Icons.tapas_rounded;
    case 'dessert':
      return Icons.bakery_dining_rounded;
    case 'drinks':
      return Icons.local_drink_rounded;
    default:
      return Icons.restaurant_rounded;
  }
}

// ============================================================================
// REUSABLE QADORA CUSTOMER VISUAL PRIMITIVES
// ============================================================================

class FoodImage extends StatelessWidget {
  final String url;
  final IconData fallbackIcon;
  final BoxFit fit;
  final Color? fallbackBg;

  const FoodImage({
    super.key,
    required this.url,
    required this.fallbackIcon,
    this.fit = BoxFit.cover,
    this.fallbackBg,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      return Container(
        color: fallbackBg ?? FoodieColors.softPurple,
        alignment: Alignment.center,
        child: Icon(fallbackIcon, size: 34, color: FoodieColors.royalPurple),
      );
    }
    return Image.network(
      trimmed,
      fit: fit,
      errorBuilder: (_, _, _) => Container(
        color: fallbackBg ?? FoodieColors.softPurple,
        alignment: Alignment.center,
        child: Icon(fallbackIcon, size: 34, color: FoodieColors.royalPurple),
      ),
      loadingBuilder: (_, child, progress) {
        if (progress == null) {
          return child;
        }
        return Container(
          color: fallbackBg ?? FoodieColors.softPurple,
          alignment: Alignment.center,
          child: const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: FoodieColors.gold,
            ),
          ),
        );
      },
    );
  }
}

class FoodieAnimatedBadge extends StatelessWidget {
  final int count;
  final Color borderColor;

  const FoodieAnimatedBadge({
    super.key,
    required this.count,
    this.borderColor = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    if (count <= 0) {
      return const SizedBox.shrink();
    }
    return TweenAnimationBuilder<double>(
      key: ValueKey<int>(count),
      tween: Tween<double>(begin: 1.35, end: 1.0),
      duration: const Duration(milliseconds: 340),
      curve: Curves.elasticOut,
      builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
      child: Container(
        constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
        padding: const EdgeInsets.symmetric(horizontal: 5),
        decoration: BoxDecoration(
          color: FoodieColors.gold,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: borderColor, width: 2),
        ),
        alignment: Alignment.center,
        child: Text(
          P1Formatters.toWesternDigits('$count'),
          style: const TextStyle(
            color: FoodieColors.goldInk,
            fontSize: 10,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}

/// Multi-select choice pill badge used strictly for dish add-on selection (not an on/off setting).
class QadoraOptionMultiIndicator extends StatelessWidget {
  final bool selected;

  const QadoraOptionMultiIndicator({super.key, required this.selected});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutBack,
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: selected ? FoodieColors.gold : Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? FoodieColors.goldOrange : const Color(0xFFCFC7DC),
          width: 2,
        ),
      ),
      alignment: Alignment.center,
      child: selected
          ? const Icon(
              Icons.check_rounded,
              size: 14,
              color: FoodieColors.goldInk,
            )
          : const Icon(
              Icons.add_rounded,
              size: 13,
              color: FoodieColors.textMuted,
            ),
    );
  }
}

/// Single-choice radio indicator used for dish option groups and address/branch selection cards.
class FoodieOptionRadio extends StatelessWidget {
  final bool selected;

  const FoodieOptionRadio({super.key, required this.selected});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: selected ? FoodieColors.royalPurple : Colors.transparent,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? FoodieColors.royalPurple : const Color(0xFFCFC7DC),
          width: 2,
        ),
      ),
      alignment: Alignment.center,
      child: AnimatedScale(
        scale: selected ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        child: Container(
          width: 8,
          height: 8,
          decoration: const BoxDecoration(
            color: FoodieColors.gold,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

class FoodieFloatCircleButton extends StatelessWidget {
  final IconData icon;
  final bool shaded;
  final VoidCallback onTap;
  final Color? iconColor;
  final String? tooltip;

  const FoodieFloatCircleButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.shaded = true,
    this.iconColor,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final btn = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: shaded
              ? FoodieColors.softPurple
              : Colors.white.withValues(alpha: 0.92),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 19, color: iconColor ?? FoodieColors.text),
      ),
    );
    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

// ============================================================================
// DARK PURPLE FLOATING TOAST OVERLAY (Cancellable Timer -> Safe in Widget Tests)
// ============================================================================

OverlayEntry? _activeFoodieToastEntry;

void dismissActiveFoodieToast() {
  _activeFoodieToastEntry?.remove();
  _activeFoodieToastEntry = null;
}

void showFoodieToast(
  BuildContext context, {
  required String title,
  String? subtitle,
  IconData icon = Icons.check_rounded,
}) {
  dismissActiveFoodieToast();
  final overlay = Overlay.maybeOf(context);
  if (overlay == null) {
    return;
  }

  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _FoodieDarkToastWidget(
      title: P1Formatters.toWesternDigits(title),
      subtitle:
          subtitle != null ? P1Formatters.toWesternDigits(subtitle) : null,
      icon: icon,
      onDismissed: () {
        if (_activeFoodieToastEntry == entry) {
          entry.remove();
          _activeFoodieToastEntry = null;
        }
      },
    ),
  );
  _activeFoodieToastEntry = entry;
  overlay.insert(entry);
}

class _FoodieDarkToastWidget extends StatefulWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final VoidCallback onDismissed;

  const _FoodieDarkToastWidget({
    required this.title,
    required this.icon,
    required this.onDismissed,
    this.subtitle,
  });

  @override
  State<_FoodieDarkToastWidget> createState() => _FoodieDarkToastWidgetState();
}

class _FoodieDarkToastWidgetState extends State<_FoodieDarkToastWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<Offset> _slide;
  late final Animation<double> _fade;
  Timer? _autoDismissTimer;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      reverseDuration: const Duration(milliseconds: 200),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.35),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutBack));
    _fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _ctrl.forward();

    _autoDismissTimer = Timer(const Duration(milliseconds: 2100), () async {
      if (!mounted) {
        return;
      }
      await _ctrl.reverse();
      if (mounted) {
        widget.onDismissed();
      }
    });
  }

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    return Positioned(
      left: 16,
      right: 16,
      bottom: bottomInset + 96,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Material(
          color: Colors.transparent,
          child: FadeTransition(
            opacity: _fade,
            child: SlideTransition(
              position: _slide,
              child: GestureDetector(
                onTap: widget.onDismissed,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: FoodieColors.darkToast,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: FoodieColors.gold.withValues(alpha: 0.35),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.28),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: const BoxDecoration(
                          color: FoodieColors.gold,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          widget.icon,
                          size: 17,
                          color: FoodieColors.goldInk,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (widget.subtitle != null &&
                                widget.subtitle!.isNotEmpty)
                              Text(
                                widget.subtitle!,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.78),
                                  fontSize: 11.5,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// PARABOLIC QUADRATIC BEZIER FLY-TO-CART OVERLAY
// ============================================================================

void launchFlyToCart({
  required BuildContext context,
  required GlobalKey sourceKey,
  required GlobalKey targetKey,
  required String imageUrl,
  required IconData fallbackIcon,
  required VoidCallback onArrive,
}) {
  if (MediaQuery.disableAnimationsOf(context)) {
    onArrive();
    return;
  }
  final srcBox = sourceKey.currentContext?.findRenderObject() as RenderBox?;
  final dstBox = targetKey.currentContext?.findRenderObject() as RenderBox?;
  final overlay = Overlay.maybeOf(context);

  if (srcBox == null || dstBox == null || overlay == null) {
    onArrive();
    return;
  }

  final srcPos = srcBox.localToGlobal(
    Offset(srcBox.size.width / 2, srcBox.size.height / 2),
  );
  final dstPos = dstBox.localToGlobal(
    Offset(dstBox.size.width / 2, dstBox.size.height / 2),
  );

  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _FlyingDishArc(
      start: srcPos,
      end: dstPos,
      imageUrl: imageUrl,
      fallbackIcon: fallbackIcon,
      onComplete: () {
        entry.remove();
        onArrive();
      },
    ),
  );
  overlay.insert(entry);
}

class _FlyingDishArc extends StatefulWidget {
  final Offset start;
  final Offset end;
  final String imageUrl;
  final IconData fallbackIcon;
  final VoidCallback onComplete;

  const _FlyingDishArc({
    required this.start,
    required this.end,
    required this.imageUrl,
    required this.fallbackIcon,
    required this.onComplete,
  });

  @override
  State<_FlyingDishArc> createState() => _FlyingDishArcState();
}

class _FlyingDishArcState extends State<_FlyingDishArc>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 540),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onComplete();
        }
      });
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final control = Offset(
      (widget.start.dx + widget.end.dx) / 2 - 46,
      math.min(widget.start.dy, widget.end.dy) - 108,
    );

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, _) {
        final t = Curves.easeInOutCubic.transform(_ctrl.value);
        final inv = 1.0 - t;
        final x = inv * inv * widget.start.dx +
            2 * inv * t * control.dx +
            t * t * widget.end.dx;
        final y = inv * inv * widget.start.dy +
            2 * inv * t * control.dy +
            t * t * widget.end.dy;
        final scale = 1.05 - (0.68 * t);
        final opacity = _ctrl.value > 0.85 ? (1.0 - _ctrl.value) / 0.15 : 1.0;

        return Positioned(
          left: x - 28,
          top: y - 28,
          child: IgnorePointer(
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: scale,
                child: Transform.rotate(
                  angle: t * 0.42,
                  child: Container(
                    width: 56,
                    height: 56,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: FoodieColors.gold,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: FoodieColors.royalPurple.withValues(alpha: 0.3),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: ClipOval(
                      child: FoodImage(
                        url: widget.imageUrl,
                        fallbackIcon: widget.fallbackIcon,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
