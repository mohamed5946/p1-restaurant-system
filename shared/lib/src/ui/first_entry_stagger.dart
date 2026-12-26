import 'package:flutter/material.dart';

/// Tracks item IDs that have already completed their first-entry animation in a list scope,
/// guaranteeing items NEVER re-hide or re-animate when scrolling up or down.
class FirstEntryRegistry {
  final Set<String> _seenKeys = <String>{};

  bool markSeenAndShouldAnimate(String uniqueKey) {
    return _seenKeys.add(uniqueKey);
  }

  bool hasSeen(String uniqueKey) => _seenKeys.contains(uniqueKey);
}

class FirstEntryStaggerItem extends StatefulWidget {
  final String itemKey;
  final int index;
  final FirstEntryRegistry registry;
  final Widget child;

  const FirstEntryStaggerItem({
    super.key,
    required this.itemKey,
    required this.index,
    required this.registry,
    required this.child,
  });

  @override
  State<FirstEntryStaggerItem> createState() => _FirstEntryStaggerItemState();
}

class _FirstEntryStaggerItemState extends State<FirstEntryStaggerItem>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;
  late final bool _shouldAnimate;

  @override
  void initState() {
    super.initState();
    _shouldAnimate = widget.registry.markSeenAndShouldAnimate(widget.itemKey);
    if (_shouldAnimate) {
      final ctrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 360),
      );
      _ctrl = ctrl;
      final delayMs = (widget.index.clamp(0, 8)) * 42;
      if (delayMs == 0) {
        ctrl.forward();
      } else {
        Future<void>.delayed(Duration(milliseconds: delayMs), () {
          if (mounted) ctrl.forward();
        });
      }
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _ctrl;
    if (!_shouldAnimate || ctrl == null || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    final curved = CurvedAnimation(parent: ctrl, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.10),
          end: Offset.zero,
        ).animate(curved),
        child: widget.child,
      ),
    );
  }
}
