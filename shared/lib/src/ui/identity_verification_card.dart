import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../contracts/gateways.dart';
import '../formatting/p1_formatters.dart';

/// Mandatory Identity Verification Card per spec:
/// - Centered card with Shield & Lock icon
/// - 6 numeric digit boxes (Western digits 0-9)
/// - Auto-advance on digit input, clipboard paste distributes across all 6 boxes
/// - Verify button enabled ONLY when all 6 digits are complete
/// - Correct = green state displaying "Identity verified"
/// - Incorrect = red state, clears digits, horizontal shake, remaining attempts & lockout countdown
class IdentityVerificationCard extends StatefulWidget {
  final String titleAr;
  final String subtitleAr;
  final Future<OtpVerifyResult> Function(String code) onVerifyCode;
  final VoidCallback? onRequestNewCode;
  final VoidCallback? onVerifiedSuccess;
  final String? demoCodeHint;

  const IdentityVerificationCard({
    super.key,
    this.titleAr = 'تحقق من الهوية',
    this.subtitleAr = 'أدخل كود التحقق المكون من 6 أرقام لإثبات الهوية',
    required this.onVerifyCode,
    this.onRequestNewCode,
    this.onVerifiedSuccess,
    this.demoCodeHint,
  });

  @override
  State<IdentityVerificationCard> createState() =>
      _IdentityVerificationCardState();
}

class _IdentityVerificationCardState extends State<IdentityVerificationCard>
    with SingleTickerProviderStateMixin {
  final List<TextEditingController> _controllers =
      List<TextEditingController>.generate(6, (_) => TextEditingController());
  final List<FocusNode> _focusNodes =
      List<FocusNode>.generate(6, (_) => FocusNode());

  late final AnimationController _shakeCtrl;
  bool _submitting = false;
  bool _verified = false;
  bool _hasError = false;
  int _attemptsLeft = 4;
  int _lockedSecondsRemaining = 0;
  String? _statusMessage;
  Timer? _lockTimer;

  @override
  void initState() {
    super.initState();
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    _shakeCtrl.dispose();
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  String get _combinedCode =>
      _controllers.map((c) => P1Formatters.toWesternDigits(c.text.trim())).join();

  bool get _isComplete =>
      !_locked &&
      !_verified &&
      RegExp(r'^\d{6}$').hasMatch(_combinedCode);

  bool get _locked => _lockedSecondsRemaining > 0;

  void _distributePastedDigits(String raw) {
    final normalized = P1Formatters.toWesternDigits(raw)
        .replaceAll(RegExp(r'[^0-9]'), '');
    if (normalized.isEmpty) return;
    setState(() {
      _hasError = false;
      for (int i = 0; i < 6; i++) {
        _controllers[i].text = i < normalized.length ? normalized[i] : '';
      }
    });
    final nextFocus = normalized.length >= 6 ? 5 : normalized.length;
    _focusNodes[nextFocus].requestFocus();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final txt = data?.text ?? '';
    if (txt.isNotEmpty) {
      _distributePastedDigits(txt);
    }
  }

  void _onBoxChanged(int index, String raw) {
    final clean = P1Formatters.toWesternDigits(raw).replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.length > 1) {
      _distributePastedDigits(clean);
      return;
    }
    setState(() {
      _hasError = false;
      _controllers[index].value = TextEditingValue(
        text: clean,
        selection: TextSelection.collapsed(offset: clean.length),
      );
    });
    if (clean.isNotEmpty && index < 5) {
      _focusNodes[index + 1].requestFocus();
    } else if (clean.isEmpty && index > 0) {
      _focusNodes[index - 1].requestFocus();
    }
  }

  void _clearAllBoxes() {
    for (final c in _controllers) {
      c.clear();
    }
    if (mounted) {
      _focusNodes.first.requestFocus();
    }
  }

  void _startLockCountdown(int lockedUntilMs) {
    _lockTimer?.cancel();
    final diffSec =
        ((lockedUntilMs - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();
    setState(() {
      _lockedSecondsRemaining = diffSec > 0 ? diffSec : 60;
    });
    _lockTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_lockedSecondsRemaining <= 1) {
        timer.cancel();
        setState(() {
          _lockedSecondsRemaining = 0;
          _hasError = false;
          _statusMessage = null;
        });
      } else {
        setState(() => _lockedSecondsRemaining--);
      }
    });
  }

  Future<void> _submitVerify() async {
    if (!_isComplete || _submitting) return;
    final code = _combinedCode;
    setState(() {
      _submitting = true;
      _hasError = false;
    });

    final result = await widget.onVerifyCode(code);
    if (!mounted) return;

    if (result.verified) {
      setState(() {
        _submitting = false;
        _verified = true;
        _hasError = false;
        _statusMessage = 'Identity verified';
      });
      HapticFeedback.mediumImpact();
      widget.onVerifiedSuccess?.call();
    } else {
      HapticFeedback.heavyImpact();
      _shakeCtrl.forward(from: 0);
      setState(() {
        _submitting = false;
        _verified = false;
        _hasError = true;
        _attemptsLeft = result.attemptsLeft;
        _statusMessage = result.message;
      });
      _clearAllBoxes();
      if (result.lockedUntil > DateTime.now().millisecondsSinceEpoch ||
          result.attemptsLeft <= 0) {
        _startLockCountdown(
          result.lockedUntil > 0
              ? result.lockedUntil
              : DateTime.now().millisecondsSinceEpoch + 60000,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final borderColor = _verified
        ? const Color(0xFF16A34A)
        : _hasError || _locked
            ? const Color(0xFFE5484D)
            : const Color(0xFFE3E7DF);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Center(
        child: AnimatedBuilder(
          animation: _shakeCtrl,
          builder: (_, child) {
            final dx = math.sin(_shakeCtrl.value * math.pi * 5) *
                10.0 *
                (1.0 - _shakeCtrl.value);
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: Container(
            constraints: const BoxConstraints(maxWidth: 400),
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: borderColor, width: 1.8),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.09),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Shield + Lock Icon Header
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: _verified
                        ? const Color(0xFFDCFCE7)
                        : (_hasError || _locked)
                            ? const Color(0xFFFFE4E6)
                            : const Color(0xFFEEFAD8),
                    shape: BoxShape.circle,
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Icon(
                        Icons.shield_rounded,
                        size: 36,
                        color: _verified
                            ? const Color(0xFF15803D)
                            : (_hasError || _locked)
                                ? const Color(0xFFE5484D)
                                : const Color(0xFF4C6224),
                      ),
                      Icon(
                        _verified ? Icons.check_rounded : Icons.lock_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  widget.titleAr,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 18.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF151912),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  widget.subtitleAr,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF687066),
                    height: 1.4,
                  ),
                ),
                if (widget.demoCodeHint != null &&
                    widget.demoCodeHint!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F6EE),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'كود التجربة الحالي: ${P1Formatters.toWesternDigits(widget.demoCodeHint!)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF384A18),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 18),

                // 6 Western-digit boxes (LTR order left-to-right for digits!)
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List<Widget>.generate(6, (idx) {
                      return SizedBox(
                        width: 46,
                        height: 54,
                        child: TextField(
                          key: ValueKey<String>('otp_box_$idx'),
                          controller: _controllers[idx],
                          focusNode: _focusNodes[idx],
                          enabled: !_locked && !_verified && !_submitting,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: _verified
                                ? const Color(0xFF15803D)
                                : _hasError
                                    ? const Color(0xFFE5484D)
                                    : const Color(0xFF151912),
                          ),
                          decoration: InputDecoration(
                            counterText: '',
                            contentPadding: EdgeInsets.zero,
                            filled: true,
                            fillColor: _verified
                                ? const Color(0xFFF0FDF4)
                                : _hasError
                                    ? const Color(0xFFFFF1F2)
                                    : const Color(0xFFF6F7F9),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(13),
                              borderSide: BorderSide(
                                color: _hasError
                                    ? const Color(0xFFE5484D)
                                    : const Color(0xFFDCE1D8),
                                width: 1.5,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(13),
                              borderSide: const BorderSide(
                                color: Color(0xFF7BC622),
                                width: 2,
                              ),
                            ),
                            disabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(13),
                              borderSide: BorderSide(
                                color: _verified
                                    ? const Color(0xFF16A34A)
                                    : const Color(0xFFE5E7EB),
                                width: 1.5,
                              ),
                            ),
                          ),
                          onChanged: (val) => _onBoxChanged(idx, val),
                        ),
                      );
                    }),
                  ),
                ),

                const SizedBox(height: 10),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: (_locked || _verified) ? null : _pasteFromClipboard,
                    icon: const Icon(Icons.content_paste_rounded, size: 16),
                    label: const Text(
                      'لصق الكود',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),

                if (_verified) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDCFCE7),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF16A34A)),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.verified_rounded,
                          color: Color(0xFF15803D),
                          size: 20,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Identity verified',
                          style: TextStyle(
                            color: Color(0xFF15803D),
                            fontWeight: FontWeight.w800,
                            fontSize: 14.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else if (_locked) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF1F2),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE5484D)),
                    ),
                    child: Text(
                      'تم قفل المحاولات مؤقتًا — حاول بعد ${P1Formatters.toWesternDigits('$_lockedSecondsRemaining')} ثانية',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFBE123C),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ] else if (_hasError) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF1F2),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _statusMessage ??
                          'كود غير صحيح — المحاولات المتبقية: $_attemptsLeft',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFE5484D),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    key: const ValueKey<String>('otp_verify_btn'),
                    onPressed: (_isComplete && !_submitting) ? _submitVerify : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF9BE03F),
                      foregroundColor: const Color(0xFF172706),
                      disabledBackgroundColor: const Color(0xFFE5E9E2),
                      disabledForegroundColor: const Color(0xFF98A096),
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.4),
                          )
                        : const Text(
                            'تحقق الآن',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                ),
                if (widget.onRequestNewCode != null && !_verified) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _locked ? null : widget.onRequestNewCode,
                    child: const Text(
                      'إرسال كود تحقق جديد',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF4F8C12),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
