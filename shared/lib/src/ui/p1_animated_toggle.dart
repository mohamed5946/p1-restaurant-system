import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'qadora_brand.dart';

/// iOS-style smooth animated toggle switch WITHOUT any ON/OFF or شغال/مقفول text beside it.
class P1AnimatedToggle extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color activeColor;
  final Color inactiveColor;
  final String? semanticLabel;

  const P1AnimatedToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor = QadoraPalette.royalPurple,
    this.inactiveColor = const Color(0xFFD5CFE2),
    this.semanticLabel,
  });

  @override
  State<P1AnimatedToggle> createState() => _P1AnimatedToggleState();
}

class _P1AnimatedToggleState extends State<P1AnimatedToggle> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 230);

    return Semantics(
      label: widget.semanticLabel,
      toggled: widget.value,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTapUp: enabled
            ? (_) {
                setState(() => _pressed = false);
                HapticFeedback.lightImpact();
                widget.onChanged?.call(!widget.value);
              }
            : null,
        child: Opacity(
          opacity: enabled ? 1.0 : 0.48,
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            width: 51,
            height: 31,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              color: widget.value ? widget.activeColor : widget.inactiveColor,
              borderRadius: BorderRadius.circular(999),
            ),
            child: AnimatedAlign(
              duration: duration,
              curve: Curves.easeOutBack,
              alignment: widget.value
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: _pressed ? 30 : 26,
                height: 26,
                decoration: BoxDecoration(
                  color: widget.value ? QadoraPalette.gold : Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
