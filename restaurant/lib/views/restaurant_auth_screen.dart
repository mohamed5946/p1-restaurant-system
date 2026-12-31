import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/restaurant_theme.dart';
import '../view_models/restaurant_view_model.dart';

/// Production Arabic RTL operational login screen for Qadora Branch Staff, Kitchen Tablets, and Owner.
/// - Clean Qadora Purple & Golden Yellow brand identity with QadoraBrandMark logo slot.
/// - Zero demo account presets, zero quick-fill buttons, and zero runtime server URL editing.
class RestaurantAuthScreen extends StatefulWidget {
  final RestaurantViewModel viewModel;

  const RestaurantAuthScreen({
    super.key,
    required this.viewModel,
  });

  @override
  State<RestaurantAuthScreen> createState() => _RestaurantAuthScreenState();
}

class _RestaurantAuthScreenState extends State<RestaurantAuthScreen> {
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitLogin() async {
    FocusScope.of(context).unfocus();
    await widget.viewModel.login(
      phone: _phoneCtrl.text,
      password: _passwordCtrl.text,
    );
  }

  Future<void> _showFirstOwnerBootstrapDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final secretCtrl = TextEditingController();
    String? localErr;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setSheetState) => Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              18,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'تهيئة حساب مالك قدورة لأول مرة',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'يُستخدم هذا النموذج مرة واحدة فقط عند تشغيل السيرفر لأول مرة قبل وجود أي حساب مالك، ويتطلب مفتاح التهيئة السري من مسؤول النظام.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: RestaurantBrand.mutedInk,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'الاسم الكامل لمالك المطعم',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      inputFormatters: const <TextInputFormatter>[
                        WesternDigitsTextInputFormatter(),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'رقم الموبايل المصري',
                        hintText: '010xxxxxxxx',
                        prefixIcon: Icon(Icons.phone_iphone_rounded),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(
                      controller: passCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'كلمة المرور (8 أحرف فأكثر)',
                        prefixIcon: Icon(Icons.lock_outline_rounded),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(
                      controller: secretCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'مفتاح تهيئة السيرفر (OWNER_BOOTSTRAP_SECRET)',
                        prefixIcon: Icon(Icons.vpn_key_outlined),
                      ),
                    ),
                  ),
                  if (localErr != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      localErr!,
                      style: const TextStyle(
                        color: RestaurantBrand.crimson,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  ElevatedButton(
                    onPressed: () async {
                      if (nameCtrl.text.trim().length < 3 ||
                          phoneCtrl.text.trim().length < 11 ||
                          passCtrl.text.length < 8 ||
                          secretCtrl.text.trim().isEmpty) {
                        setSheetState(() {
                          localErr = 'أكمل جميع الحقول ومفتاح التهيئة بشكل صحيح';
                        });
                        return;
                      }
                      final ok = await widget.viewModel.bootstrapFirstOwner(
                        name: nameCtrl.text,
                        phone: phoneCtrl.text,
                        password: passCtrl.text,
                        bootstrapSecret: secretCtrl.text,
                      );
                      if (ok && ctx.mounted) {
                        Navigator.pop(ctx);
                      } else if (ctx.mounted) {
                        setSheetState(() {
                          localErr = widget.viewModel.authErrorAr;
                        });
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RestaurantBrand.gold,
                      foregroundColor: RestaurantBrand.goldInk,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'تفعيل حساب المالك والدخول',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    passCtrl.dispose();
    secretCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: RestaurantBrand.surfaceBg,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: AnimatedBuilder(
                  animation: vm,
                  builder: (context, _) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Top bar: Diagnostics ONLY (zero server URL config button!)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => DiagnosticsViewerScreen.open(
                                context,
                                logger: vm.logger,
                                authGateway: vm.authGateway,
                                appTitleAr: 'قدورة — إدارة الفروع والمطبخ',
                              ),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: RestaurantBrand.royalPurple,
                                side: const BorderSide(
                                  color: RestaurantBrand.cardBorder,
                                ),
                                shape: const StadiumBorder(),
                              ),
                              icon: const Icon(Icons.fact_check_outlined, size: 18),
                              label: const Text(
                                'التشخيص وحالة الاتصال',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Qadora Brand Hero Card (Purple & Gold with designated logo slot)
                        Container(
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: <Color>[
                                RestaurantBrand.royalPurple,
                                RestaurantBrand.deepPurple,
                              ],
                              begin: Alignment.topRight,
                              end: Alignment.bottomLeft,
                            ),
                            borderRadius: BorderRadius.circular(26),
                            boxShadow: [
                              BoxShadow(
                                color: RestaurantBrand.plumDark.withValues(alpha: 0.24),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              QadoraBrandMark(
                                size: 54,
                                lightOnDark: true,
                                subtitleAr: 'كشري • طواجن • كريبات • بيتزا',
                              ),
                              SizedBox(height: 14),
                              Text(
                                'منصة تشغيل فروع قدورة ولوحة المالك',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              SizedBox(height: 6),
                              Text(
                                'استقبال الطلبات الفوري، طباعة بونات المطبخ الحرارية 80mm، إدارة المنتجات والإضافات، استلام المرتجعات، ومتابعة جميع الفروع.',
                                style: TextStyle(
                                  color: Color(0xFFE4DAF3),
                                  fontSize: 12.5,
                                  height: 1.45,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Login Credentials Form Card
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: RestaurantBrand.cardBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'تسجيل الدخول التشغيلي',
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w900,
                                  color: RestaurantBrand.ink,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Directionality(
                                textDirection: TextDirection.ltr,
                                child: TextField(
                                  key: const ValueKey<String>('login_phone_field'),
                                  controller: _phoneCtrl,
                                  keyboardType: TextInputType.phone,
                                  inputFormatters: const <TextInputFormatter>[
                                    WesternDigitsTextInputFormatter(),
                                  ],
                                  decoration: const InputDecoration(
                                    labelText: 'رقم الموبايل',
                                    hintText: '01xxxxxxxxx',
                                    prefixIcon: Icon(Icons.phone_iphone_rounded),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Directionality(
                                textDirection: TextDirection.ltr,
                                child: TextField(
                                  key: const ValueKey<String>('login_password_field'),
                                  controller: _passwordCtrl,
                                  obscureText: _obscurePassword,
                                  onSubmitted: (_) => _submitLogin(),
                                  decoration: InputDecoration(
                                    labelText: 'كلمة المرور',
                                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                                    suffixIcon: IconButton(
                                      onPressed: () => setState(
                                        () => _obscurePassword = !_obscurePassword,
                                      ),
                                      icon: Icon(
                                        _obscurePassword
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),

                              // Remember Me row with P1AnimatedToggle (zero ON/OFF text!)
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'تذكرني على هذا الجهاز',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: RestaurantBrand.ink,
                                      ),
                                    ),
                                  ),
                                  P1AnimatedToggle(
                                    key: const ValueKey<String>('remember_me_toggle'),
                                    value: vm.rememberMe,
                                    semanticLabel: 'تذكرني',
                                    onChanged: vm.setRememberMe,
                                  ),
                                ],
                              ),

                              if (vm.authErrorAr != null) ...[
                                const SizedBox(height: 14),
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: RestaurantBrand.softCrimsonBg,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: RestaurantBrand.crimson.withValues(
                                        alpha: 0.45,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Icon(
                                        Icons.error_outline_rounded,
                                        color: RestaurantBrand.crimson,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          P1Formatters.toWesternDigits(vm.authErrorAr!),
                                          style: const TextStyle(
                                            color: RestaurantBrand.crimson,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                            height: 1.4,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              const SizedBox(height: 16),
                              SizedBox(
                                height: 50,
                                child: ElevatedButton.icon(
                                  key: const ValueKey<String>('login_submit_btn'),
                                  onPressed: vm.isLoggingIn ? null : _submitLogin,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: RestaurantBrand.gold,
                                    foregroundColor: RestaurantBrand.goldInk,
                                    elevation: 0,
                                    shape: const StadiumBorder(),
                                  ),
                                  icon: vm.isLoggingIn
                                      ? const SizedBox(
                                          width: 19,
                                          height: 19,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.3,
                                          ),
                                        )
                                      : const Icon(Icons.login_rounded),
                                  label: Text(
                                    vm.isLoggingIn
                                        ? 'جارٍ التحقق وتسجيل الدخول...'
                                        : 'دخول لوحة قدورة والمطبخ',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Center(
                                child: TextButton(
                                  onPressed: () =>
                                      _showFirstOwnerBootstrapDialog(context),
                                  child: const Text(
                                    'تهيئة حساب المالك لأول مرة على السيرفر',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: RestaurantBrand.royalPurple,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
