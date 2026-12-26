import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';

enum _CustomerAuthMode { login, signup }

enum _CtaStage { idle, loading, success }

bool _isTestBindingActive() =>
    WidgetsBinding.instance.runtimeType.toString().contains('Test');

/// Foodie visual authentication screen wired to live [AuthGateway.login] and
/// [AuthGateway.register] (`UserRole.customer`), with [P1AnimatedToggle] for "تذكرني",
/// quick-fill demo customer credentials, and top cloud button for [ServerConnectionSheet].
class CustomerAuthScreen extends StatefulWidget {
  const CustomerAuthScreen({super.key});

  @override
  State<CustomerAuthScreen> createState() => _CustomerAuthScreenState();
}

class _CustomerAuthScreenState extends State<CustomerAuthScreen>
    with TickerProviderStateMixin {
  _CustomerAuthMode _mode = _CustomerAuthMode.login;
  _CtaStage _ctaStage = _CtaStage.idle;
  bool _rememberMe = true;
  bool _showPassword = false;
  bool _showConfirmPassword = false;

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();

  String? _nameErr;
  String? _phoneErr;
  String? _passErr;
  String? _confirmErr;
  String? _serverErr;

  int _nameShake = 0;
  int _phoneShake = 0;
  int _passShake = 0;
  int _confirmShake = 0;

  late final AnimationController _ambientCtrl;
  late final AnimationController _scooterKickCtrl;
  late final AnimationController _sheenCtrl;
  late final AnimationController _burstCtrl;

  @override
  void initState() {
    super.initState();
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3400),
    );
    _scooterKickCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 540),
    );
    _sheenCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    );
    _burstCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    );

    if (_isTestBindingActive()) {
      _ambientCtrl.value = 0.25;
    } else {
      _ambientCtrl.repeat();
      _sheenCtrl.repeat();
    }
  }

  @override
  void dispose() {
    _ambientCtrl.dispose();
    _scooterKickCtrl.dispose();
    _sheenCtrl.dispose();
    _burstCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _kickScooter() {
    if (MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    _scooterKickCtrl.forward(from: 0);
  }

  void _switchMode(_CustomerAuthMode next) {
    if (_mode == next) {
      return;
    }
    _kickScooter();
    setState(() {
      _mode = next;
      _ctaStage = _CtaStage.idle;
      _nameErr = null;
      _phoneErr = null;
      _passErr = null;
      _confirmErr = null;
      _serverErr = null;
    });
  }

  void _fillDemoCustomer() {
    _kickScooter();
    setState(() {
      _mode = _CustomerAuthMode.login;
      _phoneCtrl.text = '01000000005';
      _passCtrl.text = 'Golden@Customer1';
      _phoneErr = null;
      _passErr = null;
      _serverErr = null;
    });
    showFoodieToast(
      context,
      title: 'تم ملء بيانات العميل التجريبي',
      subtitle: 'اضغط تسجيل الدخول للاتصال المباشر بالسيرفر',
      icon: Icons.bolt_rounded,
    );
  }

  bool _validEgyptianPhone(String raw) {
    final normalized = P1Formatters.toWesternDigits(raw.trim());
    return RegExp(r'^01[0125]\d{8}$').hasMatch(normalized);
  }

  int _passwordStrengthScore(String val) {
    int score = 0;
    if (val.length >= 6) {
      score++;
    }
    if (val.length >= 8) {
      score++;
    }
    if (RegExp(r'[A-Z0-9]').hasMatch(val)) {
      score++;
    }
    if (RegExp(r'[^A-Za-z0-9]').hasMatch(val) || val.length >= 11) {
      score++;
    }
    return score;
  }

  Future<void> _openServerSheet(CustomerViewModel vm) async {
    await ServerConnectionSheet.show(
      context,
      config: vm.config,
      authGateway: vm.authGateway,
      logger: vm.logger,
      appTitleAr: 'جولدن جريل — تطبيق العميل',
    );
  }

  Future<void> _openOtpVerificationModal(CustomerViewModel vm) async {
    final phone = P1Formatters.toWesternDigits(_phoneCtrl.text.trim());
    if (!_validEgyptianPhone(phone)) {
      setState(() {
        _phoneErr = 'أدخل رقم موبايل مصري صحيح (11 رقم يبدأ بـ 01) لإرسال كود التحقق';
        _phoneShake++;
      });
      return;
    }

    String? demoCode;
    try {
      final challenge = await vm.requestIdentityOtp(phoneOverride: phone);
      demoCode = challenge.demoCode;
    } on ApiException catch (e) {
      if (!mounted) {
        return;
      }
      showFoodieToast(
        context,
        title: 'تعذر إرسال كود التحقق',
        subtitle: e.messageAr,
        icon: Icons.error_outline_rounded,
      );
      return;
    }

    if (!mounted) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          24,
          16,
          MediaQuery.of(sheetCtx).viewInsets.bottom + 24,
        ),
        child: IdentityVerificationCard(
          titleAr: 'تحقق من الهوية الرقمية',
          subtitleAr: 'أدخل الكود المكون من 6 أرقام المرسل للرقم $phone',
          demoCodeHint: demoCode,
          onVerifyCode: (code) =>
              vm.verifyIdentityOtp(code, phoneOverride: phone),
          onRequestNewCode: () async {
            await vm.requestIdentityOtp(phoneOverride: phone);
            if (mounted) {
              showFoodieToast(
                context,
                title: 'تم إرسال كود تحقق جديد',
                icon: Icons.mark_email_read_rounded,
              );
            }
          },
          onVerifiedSuccess: () {
            showFoodieToast(
              context,
              title: 'تم توثيق الرقم بنجاح',
              icon: Icons.verified_rounded,
            );
          },
        ),
      ),
    );
  }

  Future<void> _handleSubmit(CustomerViewModel vm) async {
    FocusScope.of(context).unfocus();
    if (_ctaStage != _CtaStage.idle) {
      return;
    }

    final phone = P1Formatters.toWesternDigits(_phoneCtrl.text.trim());
    final pass = _passCtrl.text;

    if (_mode == _CustomerAuthMode.login) {
      String? pErr;
      String? pwErr;
      if (!_validEgyptianPhone(phone)) {
        pErr = 'اكتب رقم موبايل مصري صحيح (11 رقم يبدأ بـ 01)';
      }
      if (pass.isEmpty) {
        pwErr = 'من فضلك أدخل كلمة المرور';
      }
      setState(() {
        _phoneErr = pErr;
        _passErr = pwErr;
        _serverErr = null;
        if (pErr != null) {
          _phoneShake++;
        }
        if (pwErr != null) {
          _passShake++;
        }
      });
      if (pErr != null || pwErr != null) {
        return;
      }

      _kickScooter();
      setState(() => _ctaStage = _CtaStage.loading);
      try {
        if (!MediaQuery.disableAnimationsOf(context)) {
          _burstCtrl.forward(from: 0);
        }
        await vm.login(
          phone: phone,
          password: pass,
          rememberMe: _rememberMe,
        );
        if (!mounted) {
          return;
        }
        setState(() => _ctaStage = _CtaStage.success);
      } on ApiException catch (e) {
        if (!mounted) {
          return;
        }
        setState(() {
          _ctaStage = _CtaStage.idle;
          _serverErr = e.messageAr;
          _passShake++;
        });
      } catch (e) {
        if (!mounted) {
          return;
        }
        setState(() {
          _ctaStage = _CtaStage.idle;
          _serverErr = 'تعذر الاتصال بالسيرفر: $e';
        });
      }
      return;
    }

    // Signup mode
    final name = _nameCtrl.text.trim();
    final confirm = _confirmCtrl.text;
    String? nErr;
    String? pErr;
    String? pwErr;
    String? cErr;

    if (name.length < 3) {
      nErr = 'من فضلك أدخل الاسم الكامل (3 أحرف على الأقل)';
    }
    if (!_validEgyptianPhone(phone)) {
      pErr = 'اكتب رقم موبايل مصري صحيح (11 رقم يبدأ بـ 01)';
    }
    if (pass.length < 6) {
      pwErr = 'كلمة المرور يجب أن تكون 6 أحرف على الأقل';
    }
    if (confirm != pass) {
      cErr = 'كلمتا المرور غير متطابقتين';
    }

    setState(() {
      _nameErr = nErr;
      _phoneErr = pErr;
      _passErr = pwErr;
      _confirmErr = cErr;
      _serverErr = null;
      if (nErr != null) {
        _nameShake++;
      }
      if (pErr != null) {
        _phoneShake++;
      }
      if (pwErr != null) {
        _passShake++;
      }
      if (cErr != null) {
        _confirmShake++;
      }
    });

    if (nErr != null || pErr != null || pwErr != null || cErr != null) {
      return;
    }

    _kickScooter();
    setState(() => _ctaStage = _CtaStage.loading);
    try {
      if (!MediaQuery.disableAnimationsOf(context)) {
        _burstCtrl.forward(from: 0);
      }
      await vm.register(
        name: name,
        phone: phone,
        password: pass,
        rememberMe: _rememberMe,
      );
      if (!mounted) {
        return;
      }
      setState(() => _ctaStage = _CtaStage.success);
    } on ApiException catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _ctaStage = _CtaStage.idle;
        _serverErr = e.messageAr;
        _phoneShake++;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _ctaStage = _CtaStage.idle;
        _serverErr = 'تعذر إنشاء الحساب: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = CustomerViewModelScope.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final isSignup = _mode == _CustomerAuthMode.signup;
    final topPad = MediaQuery.of(context).padding.top;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: FoodieColors.oliveDeep,
        body: Column(
          children: [
            // Olive Gradient Header + Cloud Server Button + Floating Scooter Ring
            AnimatedContainer(
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(
                20,
                topPad + (isSignup ? 12 : 18),
                20,
                isSignup ? 22 : 28,
              ),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: <Color>[
                    FoodieColors.oliveDeep,
                    FoodieColors.oliveMid,
                    FoodieColors.oliveLight,
                  ],
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    top: -70,
                    right: -50,
                    child: Container(
                      width: 210,
                      height: 210,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: <Color>[
                            FoodieColors.lime.withValues(alpha: 0.22),
                            FoodieColors.lime.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Top Cloud Server Config Bar
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.verified_user_outlined,
                                  size: 14,
                                  color: FoodieColors.lime,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  'تطبيق العميل',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.92),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Material(
                            color: Colors.transparent,
                            child: InkWell(
                              key: const ValueKey<String>('auth_server_config_btn'),
                              onTap: () => _openServerSheet(vm),
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: FoodieColors.lime.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.cloud_sync_rounded,
                                      size: 17,
                                      color: FoodieColors.lime,
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      'رابط السيرفر',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: isSignup ? 8 : 14),
                      AnimatedBuilder(
                        animation: Listenable.merge(<Listenable>[
                          _ambientCtrl,
                          _scooterKickCtrl,
                        ]),
                        builder: (_, child) {
                          final floatY = (reduceMotion || _isTestBindingActive())
                              ? 0.0
                              : math.sin(_ambientCtrl.value * math.pi * 2) * 4.5;
                          final kick = _scooterKickCtrl.value;
                          final kickDx =
                              math.sin(kick * math.pi * 2) * 7.0 * (1 - kick);
                          final kickRot = -math.sin(kick * math.pi) * 0.10;
                          final ring1 = _ambientCtrl.value;
                          final ring2 = (_ambientCtrl.value + 0.5) % 1.0;
                          return SizedBox(
                            width: isSignup ? 74 : 86,
                            height: isSignup ? 74 : 86,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                if (!reduceMotion) ...[
                                  _PulseRing(progress: ring1),
                                  _PulseRing(progress: ring2),
                                ],
                                Transform.translate(
                                  offset: Offset(kickDx, floatY),
                                  child: Transform.rotate(
                                    angle: kickRot,
                                    child: child,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 360),
                          width: isSignup ? 66 : 76,
                          height: isSignup ? 66 : 76,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: <Color>[
                                FoodieColors.limeBright,
                                Color(0xFF8BD32C),
                              ],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.28),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.delivery_dining_rounded,
                            size: isSignup ? 34 : 40,
                            color: FoodieColors.oliveDeep,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'جولدن جريل · Foodie',
                        style: TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 3),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        child: Text(
                          isSignup
                              ? 'أنشئ حسابك واستمتع بأقرب فرع وتوصيل سريع'
                              : 'أكلك المفضل يوصلك سخن من أقرب فرع ليك',
                          key: ValueKey<_CustomerAuthMode>(_mode),
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.white.withValues(alpha: 0.86),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Rounded White Auth Form Surface
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: FoodieColors.surface,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
                ),
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(36),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SlidingModeSwitcher(
                          isSignup: isSignup,
                          onSelectLogin: () =>
                              _switchMode(_CustomerAuthMode.login),
                          onSelectSignup: () =>
                              _switchMode(_CustomerAuthMode.signup),
                        ),
                        const SizedBox(height: 16),
                        if (_serverErr != null) ...[
                          Container(
                            padding: const EdgeInsets.all(12),
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: FoodieColors.dangerSoft,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: FoodieColors.danger),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  color: FoodieColors.danger,
                                  size: 20,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    P1Formatters.toWesternDigits(_serverErr!),
                                    style: const TextStyle(
                                      color: FoodieColors.danger,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 300),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          child: isSignup
                              ? _buildSignupForm(vm)
                              : _buildLoginForm(vm),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoginForm(CustomerViewModel vm) {
    return Column(
      key: const ValueKey<String>('customer_login_form'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _StaggerIn(
          delayMs: 0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'أهلاً بيك من تاني!',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 3),
              Text(
                'سجّل دخولك لمتابعة طلباتك الحية والطلب من أقرب فرع',
                style: TextStyle(
                  fontSize: 13,
                  color: FoodieColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 15),
        _StaggerIn(
          delayMs: 40,
          child: _LuxuryPillField(
            fieldKey: const ValueKey<String>('auth_phone_field'),
            controller: _phoneCtrl,
            label: 'رقم الموبايل',
            icon: Icons.phone_outlined,
            keyboardType: TextInputType.phone,
            ltrInput: true,
            useWesternDigits: true,
            errorText: _phoneErr,
            shakeTrigger: _phoneShake,
            onChanged: (_) => setState(() {
              _phoneErr = null;
              _serverErr = null;
            }),
          ),
        ),
        const SizedBox(height: 12),
        _StaggerIn(
          delayMs: 80,
          child: _LuxuryPillField(
            fieldKey: const ValueKey<String>('auth_password_field'),
            controller: _passCtrl,
            label: 'كلمة المرور',
            icon: Icons.lock_outline_rounded,
            obscureText: !_showPassword,
            ltrInput: true,
            errorText: _passErr,
            shakeTrigger: _passShake,
            onChanged: (_) => setState(() {
              _passErr = null;
              _serverErr = null;
            }),
            trailing: IconButton(
              onPressed: () => setState(() => _showPassword = !_showPassword),
              icon: Icon(
                _showPassword
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 20,
                color: FoodieColors.textMuted,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Remember Me using P1AnimatedToggle WITHOUT ON/OFF text beside it
        _StaggerIn(
          delayMs: 120,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: FoodieColors.fieldBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: FoodieColors.fieldBorder),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.shield_outlined,
                  size: 19,
                  color: FoodieColors.oliveTop,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'تذكرني',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: FoodieColors.text,
                    ),
                  ),
                ),
                P1AnimatedToggle(
                  key: const ValueKey<String>('remember_me_toggle'),
                  value: _rememberMe,
                  semanticLabel: 'تذكرني',
                  onChanged: (next) => setState(() => _rememberMe = next),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        _StaggerIn(
          delayMs: 160,
          child: _buildMorphingCta(
            label: 'تسجيل الدخول',
            onTap: () => _handleSubmit(vm),
          ),
        ),
        const SizedBox(height: 12),
        // Quick-fill Demo Customer Button
        _StaggerIn(
          delayMs: 190,
          child: OutlinedButton.icon(
            key: const ValueKey<String>('quick_fill_demo_customer_btn'),
            onPressed: _fillDemoCustomer,
            style: OutlinedButton.styleFrom(
              foregroundColor: FoodieColors.oliveTop,
              backgroundColor: FoodieColors.limeSoft.withValues(alpha: 0.55),
              side: const BorderSide(color: FoodieColors.lime, width: 1.4),
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
            ),
            icon: const Icon(Icons.bolt_rounded, size: 19),
            label: const Text(
              'ملء عميل تجريبي سريع (01000000005)',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton.icon(
            onPressed: () => _openOtpVerificationModal(vm),
            icon: const Icon(
              Icons.verified_user_outlined,
              size: 17,
              color: FoodieColors.limeText,
            ),
            label: const Text(
              'توثيق رقم الموبايل بكود التحقق (6 أرقام)',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: FoodieColors.limeText,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSignupForm(CustomerViewModel vm) {
    final score = _passwordStrengthScore(_passCtrl.text);
    const strengthLabels = <String>[
      'ضعيفة جداً',
      'ضعيفة',
      'متوسطة',
      'قوية',
      'ممتازة',
    ];
    const strengthColors = <Color>[
      FoodieColors.danger,
      FoodieColors.danger,
      FoodieColors.warn,
      Color(0xFF7BC622),
      FoodieColors.oliveMid,
    ];

    return Column(
      key: const ValueKey<String>('customer_signup_form'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _StaggerIn(
          delayMs: 0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'إنشاء حساب عميل جديد',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 3),
              Text(
                'انضم لجولدن جريل واستفد بكوبونات الخصم والتوصيل المجاني',
                style: TextStyle(
                  fontSize: 13,
                  color: FoodieColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _StaggerIn(
          delayMs: 40,
          child: _LuxuryPillField(
            fieldKey: const ValueKey<String>('signup_name_field'),
            controller: _nameCtrl,
            label: 'الاسم الكامل',
            icon: Icons.person_outline_rounded,
            errorText: _nameErr,
            shakeTrigger: _nameShake,
            onChanged: (_) => setState(() => _nameErr = null),
          ),
        ),
        const SizedBox(height: 11),
        _StaggerIn(
          delayMs: 80,
          child: _LuxuryPillField(
            fieldKey: const ValueKey<String>('signup_phone_field'),
            controller: _phoneCtrl,
            label: 'رقم الموبايل',
            icon: Icons.phone_outlined,
            keyboardType: TextInputType.phone,
            ltrInput: true,
            useWesternDigits: true,
            errorText: _phoneErr,
            shakeTrigger: _phoneShake,
            onChanged: (_) => setState(() => _phoneErr = null),
          ),
        ),
        const SizedBox(height: 11),
        _StaggerIn(
          delayMs: 120,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _LuxuryPillField(
                fieldKey: const ValueKey<String>('signup_password_field'),
                controller: _passCtrl,
                label: 'كلمة المرور',
                icon: Icons.lock_outline_rounded,
                obscureText: !_showPassword,
                ltrInput: true,
                errorText: _passErr,
                shakeTrigger: _passShake,
                onChanged: (_) => setState(() => _passErr = null),
                trailing: IconButton(
                  onPressed: () =>
                      setState(() => _showPassword = !_showPassword),
                  icon: Icon(
                    _showPassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 20,
                    color: FoodieColors.textMuted,
                  ),
                ),
              ),
              if (_passCtrl.text.isNotEmpty) ...[
                const SizedBox(height: 7),
                Row(
                  children: List<Widget>.generate(4, (idx) {
                    return Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 240),
                        height: 4,
                        margin: EdgeInsetsDirectional.only(
                          end: idx < 3 ? 5 : 0,
                        ),
                        decoration: BoxDecoration(
                          color: idx < score
                              ? strengthColors[score]
                              : const Color(0xFFE6EAE2),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 4),
                Text(
                  'قوة كلمة المرور: ${strengthLabels[score]}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: strengthColors[score],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 11),
        _StaggerIn(
          delayMs: 160,
          child: _LuxuryPillField(
            fieldKey: const ValueKey<String>('signup_confirm_field'),
            controller: _confirmCtrl,
            label: 'تأكيد كلمة المرور',
            icon: Icons.lock_outline_rounded,
            obscureText: !_showConfirmPassword,
            ltrInput: true,
            errorText: _confirmErr,
            shakeTrigger: _confirmShake,
            onChanged: (_) => setState(() => _confirmErr = null),
            trailing: IconButton(
              onPressed: () => setState(
                () => _showConfirmPassword = !_showConfirmPassword,
              ),
              icon: Icon(
                _showConfirmPassword
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 20,
                color: FoodieColors.textMuted,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _StaggerIn(
          delayMs: 200,
          child: _buildMorphingCta(
            label: 'إنشاء الحساب',
            onTap: () => _handleSubmit(vm),
          ),
        ),
      ],
    );
  }

  Widget _buildMorphingCta({
    required String label,
    required VoidCallback onTap,
  }) {
    final isMorphing = _ctaStage != _CtaStage.idle;
    final isSuccess = _ctaStage == _CtaStage.success;
    return LayoutBuilder(
      builder: (context, constraints) {
        return Center(
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _burstCtrl,
                    builder: (_, _) => _burstCtrl.isAnimating
                        ? CustomPaint(
                            painter: _ParticleBurstPainter(_burstCtrl.value),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
              GestureDetector(
                key: const ValueKey<String>('auth_submit_cta'),
                onTap: onTap,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 360),
                  curve: Curves.easeOutBack,
                  width: isMorphing ? 54 : constraints.maxWidth,
                  height: 54,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isSuccess
                          ? const <Color>[
                              FoodieColors.oliveMid,
                              FoodieColors.oliveDeep,
                            ]
                          : const <Color>[Color(0xFFA7EC48), Color(0xFF8ED92D)],
                    ),
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: [
                      BoxShadow(
                        color: (isSuccess
                                ? FoodieColors.oliveDeep
                                : const Color(0xFF8ED92D))
                            .withValues(alpha: 0.36),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (!isMorphing &&
                          !_isTestBindingActive() &&
                          !MediaQuery.disableAnimationsOf(context))
                        AnimatedBuilder(
                          animation: _sheenCtrl,
                          builder: (_, _) {
                            final v = _sheenCtrl.value;
                            if (v < 0.55) {
                              return const SizedBox.shrink();
                            }
                            final p = (v - 0.55) / 0.45;
                            final x = -1.2 + p * 2.4;
                            return FractionalTranslation(
                              translation: Offset(x, 0),
                              child: Container(
                                width: 90,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: <Color>[
                                      Colors.white.withValues(alpha: 0),
                                      Colors.white.withValues(alpha: 0.42),
                                      Colors.white.withValues(alpha: 0),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      if (_ctaStage == _CtaStage.idle)
                        Text(
                          label,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: FoodieColors.limeInk,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        )
                      else if (_ctaStage == _CtaStage.loading)
                        const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.8,
                            color: FoodieColors.limeInk,
                          ),
                        )
                      else
                        const Icon(
                          Icons.check_rounded,
                          color: FoodieColors.lime,
                          size: 28,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PulseRing extends StatelessWidget {
  final double progress;

  const _PulseRing({required this.progress});

  @override
  Widget build(BuildContext context) {
    final scale = 0.86 + (progress * 0.56);
    final opacity = (1.0 - progress) * 0.55;
    return Transform.scale(
      scale: scale,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: FoodieColors.lime.withValues(
              alpha: opacity.clamp(0.0, 1.0),
            ),
            width: 1.5,
          ),
        ),
      ),
    );
  }
}

class _SlidingModeSwitcher extends StatelessWidget {
  final bool isSignup;
  final VoidCallback onSelectLogin;
  final VoidCallback onSelectSignup;

  const _SlidingModeSwitcher({
    required this.isSignup,
    required this.onSelectLogin,
    required this.onSelectSignup,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F4EE),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFE6EBE1)),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 340),
            curve: Curves.easeOutBack,
            alignment: isSignup
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onSelectLogin,
                  child: Center(
                    child: Text(
                      'تسجيل الدخول',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: !isSignup
                            ? FoodieColors.text
                            : FoodieColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onSelectSignup,
                  child: Center(
                    child: Text(
                      'إنشاء حساب',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: isSignup
                            ? FoodieColors.text
                            : FoodieColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StaggerIn extends StatefulWidget {
  final int delayMs;
  final Widget child;

  const _StaggerIn({required this.delayMs, required this.child});

  @override
  State<_StaggerIn> createState() => _StaggerInState();
}

class _StaggerInState extends State<_StaggerIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.12),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));

    if (widget.delayMs <= 0 || _isTestBindingActive()) {
      _ctrl.value = 1.0;
    } else {
      _delayTimer = Timer(Duration(milliseconds: widget.delayMs), () {
        if (mounted) {
          _ctrl.forward();
        }
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

class _LuxuryPillField extends StatefulWidget {
  final Key? fieldKey;
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool obscureText;
  final bool ltrInput;
  final bool useWesternDigits;
  final TextInputType? keyboardType;
  final String? errorText;
  final int shakeTrigger;
  final Widget? trailing;
  final ValueChanged<String>? onChanged;

  const _LuxuryPillField({
    this.fieldKey,
    required this.controller,
    required this.label,
    required this.icon,
    this.obscureText = false,
    this.ltrInput = false,
    this.useWesternDigits = false,
    this.keyboardType,
    this.errorText,
    this.shakeTrigger = 0,
    this.trailing,
    this.onChanged,
  });

  @override
  State<_LuxuryPillField> createState() => _LuxuryPillFieldState();
}

class _LuxuryPillFieldState extends State<_LuxuryPillField>
    with SingleTickerProviderStateMixin {
  final FocusNode _focusNode = FocusNode();
  late final AnimationController _shakeCtrl;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
  }

  void _onFocusChange() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant _LuxuryPillField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shakeTrigger != oldWidget.shakeTrigger &&
        widget.shakeTrigger > 0) {
      _shakeCtrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _shakeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasError = widget.errorText != null && widget.errorText!.isNotEmpty;
    final focused = _focusNode.hasFocus;

    return AnimatedBuilder(
      animation: _shakeCtrl,
      builder: (_, child) {
        final dx =
            math.sin(_shakeCtrl.value * math.pi * 4) * 7.0 * (1 - _shakeCtrl.value);
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: hasError
                  ? FoodieColors.dangerSoft
                  : focused
                      ? Colors.white
                      : FoodieColors.fieldBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: hasError
                    ? FoodieColors.danger
                    : focused
                        ? FoodieColors.lime
                        : FoodieColors.fieldBorder,
                width: focused || hasError ? 1.8 : 1.4,
              ),
              boxShadow: focused
                  ? [
                      BoxShadow(
                        color: FoodieColors.lime.withValues(alpha: 0.22),
                        blurRadius: 12,
                        spreadRadius: 1,
                      ),
                    ]
                  : null,
            ),
            child: Row(
              children: [
                Icon(
                  widget.icon,
                  size: 20,
                  color: hasError
                      ? FoodieColors.danger
                      : focused
                          ? FoodieColors.limeText
                          : FoodieColors.textMuted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: widget.fieldKey,
                    controller: widget.controller,
                    focusNode: _focusNode,
                    obscureText: widget.obscureText,
                    keyboardType: widget.keyboardType,
                    inputFormatters: widget.useWesternDigits
                        ? const <TextInputFormatter>[
                            WesternDigitsTextInputFormatter(),
                          ]
                        : null,
                    textDirection:
                        widget.ltrInput ? TextDirection.ltr : TextDirection.rtl,
                    textAlign: TextAlign.right,
                    onChanged: widget.onChanged,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      labelText: widget.label,
                      labelStyle: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: hasError
                            ? FoodieColors.danger
                            : FoodieColors.textSecondary,
                      ),
                      floatingLabelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: hasError
                            ? FoodieColors.danger
                            : FoodieColors.limeText,
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                  ),
                ),
                if (widget.trailing != null) widget.trailing!,
              ],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            child: hasError
                ? Padding(
                    padding: const EdgeInsets.only(top: 5, right: 6, left: 6),
                    child: Text(
                      P1Formatters.toWesternDigits(widget.errorText!),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: FoodieColors.danger,
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _ParticleBurstPainter extends CustomPainter {
  final double progress;

  const _ParticleBurstPainter(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final eased = Curves.easeOutCubic.transform(progress);
    final opacity = (1.0 - progress).clamp(0.0, 1.0);
    const colors = <Color>[
      FoodieColors.lime,
      FoodieColors.oliveMid,
      FoodieColors.limeBright,
      Color(0xFFFFD54F),
    ];
    for (int i = 0; i < 14; i++) {
      final angle = (math.pi * 2 * i) / 14;
      final dist = 24 + eased * 54;
      final pos =
          center + Offset(math.cos(angle) * dist, math.sin(angle) * dist);
      final paint = Paint()
        ..color = colors[i % colors.length].withValues(alpha: opacity);
      canvas.drawCircle(pos, 4.2 * (1 - eased * 0.6), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ParticleBurstPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
