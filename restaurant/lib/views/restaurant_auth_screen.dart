import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/restaurant_theme.dart';
import '../view_models/restaurant_view_model.dart';

class _DemoStaffPreset {
  final String titleAr;
  final String subtitleAr;
  final String phone;
  final String password;
  final IconData icon;

  const _DemoStaffPreset({
    required this.titleAr,
    required this.subtitleAr,
    required this.phone,
    required this.password,
    required this.icon,
  });
}

/// Arabic RTL operational login screen for Branch Managers, Kitchen Tablets, and Restaurant Owner.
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
  static const List<_DemoStaffPreset> _demoPresets = <_DemoStaffPreset>[
    _DemoStaffPreset(
      titleAr: 'مالك المطعم (Admin)',
      subtitleAr: 'كل الفروع · التسعير · التقارير',
      phone: '01000000001',
      password: 'Golden@Owner1',
      icon: Icons.workspace_premium_rounded,
    ),
    _DemoStaffPreset(
      titleAr: 'مدير فرع مدينة نصر',
      subtitleAr: 'مطبخ الفرع · الطباعة · الإتاحة',
      phone: '01000000002',
      password: 'Golden@Branch1',
      icon: Icons.storefront_rounded,
    ),
    _DemoStaffPreset(
      titleAr: 'مدير فرع مصر الجديدة',
      subtitleAr: 'مطبخ الفرع · الطباعة · الإتاحة',
      phone: '01000000003',
      password: 'Golden@Branch2',
      icon: Icons.store_mall_directory_rounded,
    ),
  ];

  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _applyPreset(_DemoStaffPreset preset) {
    setState(() {
      _phoneCtrl.text = preset.phone;
      _passwordCtrl.text = preset.password;
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _submitLogin() async {
    FocusScope.of(context).unfocus();
    await widget.viewModel.login(
      phone: _phoneCtrl.text,
      password: _passwordCtrl.text,
    );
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
                constraints: const BoxConstraints(maxWidth: 480),
                child: AnimatedBuilder(
                  animation: vm,
                  builder: (context, _) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Top bar: Server URL configuration & Diagnostics
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const ValueKey<String>('auth_server_config_btn'),
                                onPressed: () => ServerConnectionSheet.show(
                                  context,
                                  config: vm.serverConfig,
                                  authGateway: vm.authGateway,
                                  logger: vm.logger,
                                  appTitleAr: 'إدارة فروع ومطبخ جولدن جريل',
                                ),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: RestaurantBrand.olive,
                                  side: const BorderSide(
                                    color: RestaurantBrand.cardBorder,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  shape: const StadiumBorder(),
                                ),
                                icon: const Icon(Icons.cloud_sync_rounded, size: 18),
                                label: const Text(
                                  'إعداد رابط السيرفر السحابي',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              tooltip: 'سجل التشخيص',
                              onPressed: () => DiagnosticsViewerScreen.open(
                                context,
                                logger: vm.logger,
                                appTitleAr: 'إدارة فروع ومطبخ جولدن جريل',
                              ),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: RestaurantBrand.olive,
                              ),
                              icon: const Icon(Icons.fact_check_outlined, size: 20),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),

                        // Brand Hero Card
                        Container(
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: <Color>[
                                RestaurantBrand.olive,
                                RestaurantBrand.deepOlive,
                              ],
                              begin: Alignment.topRight,
                              end: Alignment.bottomLeft,
                            ),
                            borderRadius: BorderRadius.circular(26),
                            boxShadow: [
                              BoxShadow(
                                color: RestaurantBrand.deepOlive.withValues(alpha: 0.22),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: RestaurantBrand.lime,
                                      borderRadius: BorderRadius.circular(15),
                                    ),
                                    child: const Icon(
                                      Icons.soup_kitchen_rounded,
                                      color: RestaurantBrand.deepOlive,
                                      size: 27,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  const Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'جولدن جريل · GOLDEN GRILL',
                                          style: TextStyle(
                                            color: RestaurantBrand.lime,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.4,
                                          ),
                                        ),
                                        SizedBox(height: 2),
                                        Text(
                                          'منصة تشغيل الفروع ولوحة المالك',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 18,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'استقبال الطلبات الفوري، الطباعة الحرارية التلقائية 80mm ESC/POS، التحكم في إتاحة الأصناف، وإدارة كل الفروع من مكان واحد.',
                                style: TextStyle(
                                  color: Color(0xFFD9E6C3),
                                  fontSize: 12.5,
                                  height: 1.45,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Quick-fill Demo Chips Card
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(color: RestaurantBrand.cardBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(
                                    Icons.bolt_rounded,
                                    size: 18,
                                    color: RestaurantBrand.forest,
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    'تعبئة سريعة لحسابات التجربة',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: RestaurantBrand.ink,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              ..._demoPresets.map((preset) {
                                final selected = _phoneCtrl.text.trim() == preset.phone;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: InkWell(
                                    key: ValueKey<String>('demo_chip_${preset.phone}'),
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () => _applyPreset(preset),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? RestaurantBrand.softLimeBg
                                            : const Color(0xFFF8FAF6),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: selected
                                              ? RestaurantBrand.forest
                                              : RestaurantBrand.cardBorder,
                                          width: selected ? 1.5 : 1.0,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            preset.icon,
                                            size: 20,
                                            color: RestaurantBrand.olive,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  preset.titleAr,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w800,
                                                    color: RestaurantBrand.ink,
                                                  ),
                                                ),
                                                Text(
                                                  '${preset.subtitleAr} · ${preset.phone}',
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    color: RestaurantBrand.mutedInk,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const Icon(
                                            Icons.touch_app_rounded,
                                            size: 17,
                                            color: RestaurantBrand.forest,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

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
                                  fontSize: 16,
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
                                    labelText: 'رقم الموبايل (0-9)',
                                    hintText: '01000000001',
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
                                            color: Color(0xFFBE123C),
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w700,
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
                                    backgroundColor: RestaurantBrand.lime,
                                    foregroundColor: RestaurantBrand.deepOlive,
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
                                        : 'دخول لوحة الفرع والمطبخ',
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
