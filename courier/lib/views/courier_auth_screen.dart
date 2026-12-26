import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/courier_palette.dart';
import '../view_models/courier_view_model.dart';

class CourierAuthScreen extends StatefulWidget {
  final CourierViewModel viewModel;

  const CourierAuthScreen({
    super.key,
    required this.viewModel,
  });

  @override
  State<CourierAuthScreen> createState() => _CourierAuthScreenState();
}

class _CourierAuthScreenState extends State<CourierAuthScreen> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();

  bool _isRegisterMode = false;
  bool _obscurePassword = true;
  bool _rememberMe = true;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  void _fillDemoCourier() {
    widget.viewModel.clearAuthError();
    setState(() {
      _isRegisterMode = false;
      _phoneCtrl.text = '01000000004';
      _passwordCtrl.text = 'Golden@Courier1';
    });
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (_isRegisterMode) {
      await widget.viewModel.registerCourier(
        name: _nameCtrl.text,
        phone: _phoneCtrl.text,
        password: _passwordCtrl.text,
        rememberMe: _rememberMe,
      );
    } else {
      await widget.viewModel.login(
        phone: _phoneCtrl.text,
        password: _passwordCtrl.text,
        rememberMe: _rememberMe,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        widget.viewModel,
        widget.viewModel.config,
      ]),
      builder: (context, _) {
        final vm = widget.viewModel;
        final busy = vm.isAuthBusy;
        final err = vm.authErrorAr;

        return Scaffold(
          backgroundColor: CourierPalette.canvasBg,
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top Server Cloud URL Bar for Selena
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: CourierPalette.forestInk,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.delivery_dining_rounded,
                              color: CourierPalette.limeVolt,
                              size: 17,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'جولدن جريل · كابتن الدليفري',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      Material(
                        color: Colors.white,
                        shape: const StadiumBorder(
                          side: BorderSide(color: CourierPalette.borderSubtle),
                        ),
                        child: InkWell(
                          key: const ValueKey<String>('auth_server_config_btn'),
                          customBorder: const StadiumBorder(),
                          onTap: () {
                            ServerConnectionSheet.show(
                              context,
                              config: vm.config,
                              authGateway: vm.authGateway,
                              logger: vm.logger,
                              appTitleAr: 'كابتن الدليفري - جولدن جريل',
                            );
                          },
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.cloud_sync_rounded,
                                  size: 18,
                                  color: CourierPalette.forestInk,
                                ),
                                SizedBox(width: 6),
                                Text(
                                  'السيرفر السحابي',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: CourierPalette.forestInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Deep Forest Hero Banner
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: <Color>[
                          CourierPalette.forestInk,
                          CourierPalette.forestMid,
                        ],
                        begin: AlignmentDirectional.topStart,
                        end: AlignmentDirectional.bottomEnd,
                      ),
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: [
                        BoxShadow(
                          color: CourierPalette.forestInk.withValues(
                            alpha: 0.22,
                          ),
                          blurRadius: 22,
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
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: CourierPalette.limeVolt,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: const Icon(
                                Icons.two_wheeler_rounded,
                                size: 30,
                                color: CourierPalette.limeInk,
                              ),
                            ),
                            const SizedBox(width: 14),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'بوابة مناديب التوصيل',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  SizedBox(height: 3),
                                  Text(
                                    'استلام فوري من الفروع، خريطة العميل المثبتة، وتأكيد التسليم بكود 4 أرقام',
                                    style: TextStyle(
                                      color: Color(0xFFD5E2C8),
                                      fontSize: 12.5,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            vm.config.baseUrl,
                            style: const TextStyle(
                              color: CourierPalette.limeVolt,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Crisp White Auth Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: CourierPalette.cardDecoration(radius: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Login / Self-Registration Mode Switcher
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: CourierPalette.canvasBg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _ModeSegmentButton(
                                  key: const ValueKey<String>(
                                    'auth_mode_login',
                                  ),
                                  label: 'تسجيل الدخول',
                                  selected: !_isRegisterMode,
                                  onTap: busy
                                      ? null
                                      : () {
                                          vm.clearAuthError();
                                          setState(
                                            () => _isRegisterMode = false,
                                          );
                                        },
                                ),
                              ),
                              Expanded(
                                child: _ModeSegmentButton(
                                  key: const ValueKey<String>(
                                    'auth_mode_register',
                                  ),
                                  label: 'حساب مندوب جديد',
                                  selected: _isRegisterMode,
                                  onTap: busy
                                      ? null
                                      : () {
                                          vm.clearAuthError();
                                          setState(
                                            () => _isRegisterMode = true,
                                          );
                                        },
                                ),
                              ),
                            ],
                          ),
                        ),

                        if (!_isRegisterMode) ...[
                          const SizedBox(height: 14),
                          InkWell(
                            key: const ValueKey<String>(
                              'demo_courier_fill_chip',
                            ),
                            borderRadius: BorderRadius.circular(14),
                            onTap: busy ? null : _fillDemoCourier,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: CourierPalette.limeWash,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: CourierPalette.limeVolt,
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.bolt_rounded,
                                    size: 19,
                                    color: CourierPalette.forestInk,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      P1Formatters.toWesternDigits(
                                        'تعبئة سريعة لحساب الكابتن: محمود سعيد (01000000004)',
                                      ),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: CourierPalette.forestInk,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],

                        const SizedBox(height: 16),

                        if (_isRegisterMode) ...[
                          const Text(
                            'الاسم الكامل للمندوب',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: CourierPalette.secondaryInk,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            key: const ValueKey<String>('courier_name_input'),
                            controller: _nameCtrl,
                            enabled: !busy,
                            textInputAction: TextInputAction.next,
                            onChanged: (_) => vm.clearAuthError(),
                            decoration: const InputDecoration(
                              hintText: 'مثال: محمود سعيد عبد الله',
                              prefixIcon: Icon(Icons.badge_outlined),
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        const Text(
                          'رقم الموبايل',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: CourierPalette.secondaryInk,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: TextField(
                            key: const ValueKey<String>('courier_phone_input'),
                            controller: _phoneCtrl,
                            enabled: !busy,
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.next,
                            inputFormatters: const <TextInputFormatter>[
                              WesternDigitsTextInputFormatter(),
                            ],
                            onChanged: (_) => vm.clearAuthError(),
                            decoration: const InputDecoration(
                              hintText: '01000000004',
                              prefixIcon: Icon(Icons.phone_android_rounded),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        const Text(
                          'كلمة المرور',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: CourierPalette.secondaryInk,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: TextField(
                            key: const ValueKey<String>(
                              'courier_password_input',
                            ),
                            controller: _passwordCtrl,
                            enabled: !busy,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.done,
                            onChanged: (_) => vm.clearAuthError(),
                            onSubmitted: (_) => _submit(),
                            decoration: InputDecoration(
                              hintText: '••••••••',
                              prefixIcon: const Icon(
                                Icons.lock_outline_rounded,
                              ),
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

                        // Remember me row with P1AnimatedToggle (zero ON/OFF text!)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: CourierPalette.surfaceMuted,
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(
                              color: CourierPalette.borderSubtle,
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.verified_user_outlined,
                                size: 19,
                                color: CourierPalette.forestInk,
                              ),
                              const SizedBox(width: 9),
                              const Expanded(
                                child: Text(
                                  'تذكرني',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    color: CourierPalette.bodyInk,
                                  ),
                                ),
                              ),
                              P1AnimatedToggle(
                                key: const ValueKey<String>(
                                  'remember_me_toggle',
                                ),
                                value: _rememberMe,
                                semanticLabel: 'تذكرني',
                                onChanged: busy
                                    ? null
                                    : (next) =>
                                          setState(() => _rememberMe = next),
                              ),
                            ],
                          ),
                        ),

                        if (err != null && err.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: CourierPalette.dangerWash,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: CourierPalette.dangerRed.withValues(
                                  alpha: 0.45,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  color: CourierPalette.dangerRed,
                                  size: 20,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    P1Formatters.toWesternDigits(err),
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

                        const SizedBox(height: 18),
                        SizedBox(
                          height: 52,
                          child: ElevatedButton.icon(
                            key: const ValueKey<String>('courier_auth_submit'),
                            onPressed: busy ? null : _submit,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: CourierPalette.limeVolt,
                              foregroundColor: CourierPalette.limeInk,
                              elevation: 0,
                              shape: const StadiumBorder(),
                            ),
                            icon: busy
                                ? const SizedBox(
                                    width: 19,
                                    height: 19,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.3,
                                      color: CourierPalette.limeInk,
                                    ),
                                  )
                                : Icon(
                                    _isRegisterMode
                                        ? Icons.person_add_alt_1_rounded
                                        : Icons.login_rounded,
                                  ),
                            label: Text(
                              busy
                                  ? 'جارٍ الاتصال بالسيرفر...'
                                  : (_isRegisterMode
                                        ? 'إنشاء حساب المندوب والبدء'
                                        : 'دخول لحساب الكابتن'),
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
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ModeSegmentButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const _ModeSegmentButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: selected ? CourierPalette.forestInk : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: selected ? CourierPalette.limeVolt : CourierPalette.mutedInk,
          ),
        ),
      ),
    );
  }
}
