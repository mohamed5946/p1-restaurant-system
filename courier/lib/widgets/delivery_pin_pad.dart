import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/courier_palette.dart';

/// Dedicated 4-digit Western-digit delivery PIN confirmation card:
/// - 4 LTR numeric digit boxes with auto-advance, backspace retreat, and clipboard paste
/// - Converts any Eastern Arabic numerals into Western digits 0-9
/// - Wrong PIN shows exact red error reason, shakes horizontally, and clears all 4 boxes
class DeliveryPinConfirmationCard extends StatefulWidget {
  final int cashToCollectPiasters;
  final bool isSubmitting;
  final String? errorMessageAr;
  final Future<bool> Function(String pin) onSubmitPin;
  final VoidCallback? onPinEdited;

  const DeliveryPinConfirmationCard({
    super.key,
    required this.cashToCollectPiasters,
    required this.isSubmitting,
    required this.errorMessageAr,
    required this.onSubmitPin,
    this.onPinEdited,
  });

  @override
  State<DeliveryPinConfirmationCard> createState() =>
      _DeliveryPinConfirmationCardState();
}

class _DeliveryPinConfirmationCardState
    extends State<DeliveryPinConfirmationCard>
    with SingleTickerProviderStateMixin {
  final List<TextEditingController> _controllers =
      List<TextEditingController>.generate(4, (_) => TextEditingController());
  final List<FocusNode> _focusNodes = List<FocusNode>.generate(
    4,
    (_) => FocusNode(),
  );
  late final AnimationController _shakeCtrl;

  @override
  void initState() {
    super.initState();
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
  }

  @override
  void dispose() {
    _shakeCtrl.dispose();
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  String get _combinedPin => _controllers
      .map((c) => P1Formatters.toWesternDigits(c.text.trim()))
      .join();

  bool get _isComplete => RegExp(r'^\d{4}$').hasMatch(_combinedPin);

  void _distributeDigits(String raw) {
    final digits = P1Formatters.toWesternDigits(
      raw,
    ).replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return;
    widget.onPinEdited?.call();
    setState(() {
      for (int i = 0; i < 4; i++) {
        _controllers[i].text = i < digits.length ? digits[i] : '';
      }
    });
    final targetIndex = digits.length >= 4 ? 3 : digits.length;
    _focusNodes[targetIndex].requestFocus();
  }

  Future<void> _pasteFromClipboard() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = clip?.text ?? '';
    if (raw.isNotEmpty) {
      _distributeDigits(raw);
    }
  }

  void _onBoxChanged(int index, String raw) {
    final clean = P1Formatters.toWesternDigits(
      raw,
    ).replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.length > 1) {
      _distributeDigits(clean);
      return;
    }

    widget.onPinEdited?.call();
    setState(() {
      _controllers[index].value = TextEditingValue(
        text: clean,
        selection: TextSelection.collapsed(offset: clean.length),
      );
    });

    if (clean.isNotEmpty && index < 3) {
      _focusNodes[index + 1].requestFocus();
    } else if (clean.isEmpty && index > 0) {
      _focusNodes[index - 1].requestFocus();
    }
  }

  void _clearAllBoxes() {
    setState(() {
      for (final c in _controllers) {
        c.clear();
      }
    });
    if (mounted) {
      _focusNodes.first.requestFocus();
    }
  }

  Future<void> _handleConfirm() async {
    if (!_isComplete || widget.isSubmitting) return;
    final pin = _combinedPin;
    final ok = await widget.onSubmitPin(pin);
    if (!mounted) return;
    if (!ok) {
      HapticFeedback.heavyImpact();
      _shakeCtrl.forward(from: 0);
      _clearAllBoxes();
    } else {
      HapticFeedback.mediumImpact();
      for (final c in _controllers) {
        c.clear();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasError =
        widget.errorMessageAr != null && widget.errorMessageAr!.isNotEmpty;
    final cashText = P1Formatters.formatMoneyFullPiasters(
      widget.cashToCollectPiasters,
    );

    return AnimatedBuilder(
      animation: _shakeCtrl,
      builder: (_, child) {
        final dx =
            math.sin(_shakeCtrl.value * math.pi * 5) *
            9.0 *
            (1.0 - _shakeCtrl.value);
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: CourierPalette.cardDecoration(
          borderColor: hasError
              ? CourierPalette.dangerRed
              : CourierPalette.limeVolt,
          borderWidth: 1.8,
          radius: 22,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: hasError
                        ? CourierPalette.dangerWash
                        : CourierPalette.limeWash,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    Icons.pin_rounded,
                    color: hasError
                        ? CourierPalette.dangerRed
                        : CourierPalette.forestInk,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'كود تأكيد التسليم (4 أرقام)',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: CourierPalette.bodyInk,
                        ),
                      ),
                      Text(
                        'اطلب الكود الشفهي من العميل عند الباب بعد تحصيل $cashText',
                        style: const TextStyle(
                          fontSize: 12,
                          color: CourierPalette.mutedInk,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: widget.isSubmitting ? null : _pasteFromClipboard,
                  icon: const Icon(Icons.content_paste_rounded, size: 15),
                  label: const Text(
                    'لصق',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // 4 Western-digit boxes in strict LTR order
            Directionality(
              textDirection: TextDirection.ltr,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: List<Widget>.generate(4, (idx) {
                  return SizedBox(
                    width: 60,
                    height: 62,
                    child: TextField(
                      key: ValueKey<String>('delivery_pin_box_$idx'),
                      controller: _controllers[idx],
                      focusNode: _focusNodes[idx],
                      enabled: !widget.isSubmitting,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      inputFormatters: const <TextInputFormatter>[
                        WesternDigitsTextInputFormatter(),
                      ],
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w900,
                        color: hasError
                            ? CourierPalette.dangerRed
                            : CourierPalette.forestInk,
                      ),
                      decoration: InputDecoration(
                        counterText: '',
                        contentPadding: EdgeInsets.zero,
                        filled: true,
                        fillColor: hasError
                            ? CourierPalette.dangerWash
                            : CourierPalette.surfaceMuted,
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(15),
                          borderSide: BorderSide(
                            color: hasError
                                ? CourierPalette.dangerRed
                                : CourierPalette.borderSubtle,
                            width: 1.6,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(15),
                          borderSide: const BorderSide(
                            color: CourierPalette.mossGreen,
                            width: 2.2,
                          ),
                        ),
                      ),
                      onChanged: (val) => _onBoxChanged(idx, val),
                    ),
                  );
                }),
              ),
            ),

            if (hasError) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: CourierPalette.dangerWash,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: CourierPalette.dangerRed.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: CourierPalette.dangerRed,
                      size: 19,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.errorMessageAr!,
                        style: const TextStyle(
                          color: CourierPalette.dangerInk,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: ElevatedButton.icon(
                key: const ValueKey<String>('confirm_delivery_pin_btn'),
                onPressed: (_isComplete && !widget.isSubmitting)
                    ? _handleConfirm
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: CourierPalette.limeVolt,
                  foregroundColor: CourierPalette.limeInk,
                  disabledBackgroundColor: const Color(0xFFE3E8DE),
                  disabledForegroundColor: const Color(0xFF919A8D),
                  elevation: 0,
                  shape: const StadiumBorder(),
                ),
                icon: widget.isSubmitting
                    ? const SizedBox(
                        width: 19,
                        height: 19,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.3,
                          color: CourierPalette.limeInk,
                        ),
                      )
                    : const Icon(Icons.verified_rounded),
                label: Text(
                  widget.isSubmitting
                      ? 'جارٍ التحقق وتأكيد التسليم...'
                      : 'تأكيد التسليم وتحصيل النقدية',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
