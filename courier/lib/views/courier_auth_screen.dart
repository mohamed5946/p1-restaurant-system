import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/courier_palette.dart';
import '../view_models/courier_view_model.dart';

/// Qadora Courier Authentication Screen:
/// Royal Purple & Gold identity with [QadoraBrandMark], [P1AnimatedToggle] for "تذكرني",
/// zero manual server URL button/display, and zero demo account quick-fill chips.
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
  final TextEditingController _codeCtrl = TextEditingController();
  String? _selectedBranchId;

  bool _isRegisterMode = false;
  bool _obscurePassword = true;
  bool _rememberMe = true;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (_isRegisterMode) {
      await widget.viewModel.registerCourier(
        name: _nameCtrl.text,
        phone: _phoneCtrl.text,
        password: _passwordCtrl.text,
        rememberMe: _rememberMe,
        branchId: _selectedBranchId,
        courierRegistrationCode: _codeCtrl.text,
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
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: CourierPalette.royalPurple,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.delivery_dining_rounded,
                              color: CourierPalette.gold,
                              size: 17,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'قدورة · برنامج مندوب الدليفري',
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
                      IconButton(
                        tooltip: 'تشخيص الاتصال',
                        onPressed: () => DiagnosticsViewerScreen.open(
                          context,
                          logger: vm.logger,
                          authGateway: vm.authGateway,
                          appTitleAr: 'قدورة — برنامج المندوب',
                        ),
                        icon: const Icon(
                          Icons.monitor_heart_outlined,
                          color: CourierPalette.royalPurple,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Qadora Royal Purple Hero Banner with Clean Logo Slot
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: <Color>[
                          CourierPalette.nightPurple,
                          CourierPalette.deepPurple,
                          CourierPalette.royalPurple,
                        ],
                        begin: AlignmentDirectional.topStart,
                        end: AlignmentDirectional.bottomEnd,
                      ),
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: [
                        BoxShadow(
                          color: CourierPalette.royalPurple.withValues(
                            alpha: 0.24,
                          ),
                          blurRadius: 22,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: const Row(
                      children: [
                        QadoraBrandMark(size: 56),
                        SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'بوابة مناديب قدورة',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'استلام طلب واحد نشط، خرائط العميل المثبتة، تسليم بكود 4 أرقام، وتسوية نقدية دقيقة',
                                style: TextStyle(
                                  color: Color(0xFFE0D7F2),
                                  fontSize: 12.2,
                                  height: 1.4,
                                ),
                              ),
                            ],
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
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: CourierPalette.purpleWash,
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
                                          if (vm
                                              .registrationBranches
                                              .isEmpty) {
                                            vm.loadRegistrationBranches();
                                          }
                                        },
                                ),
                              ),
                            ],
                          ),
                        ),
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
                              hintText: 'اكتب الاسم الثلاثي للمندوب',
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
                              hintText: '01xxxxxxxxx',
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
                        if (_isRegisterMode) ...[
                          const SizedBox(height: 14),
                          const Text(
                            'الفرع اللي هتشتغل معاه',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: CourierPalette.secondaryInk,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (vm.isLoadingRegistrationBranches)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 10),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 17,
                                    height: 17,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: CourierPalette.royalPurple,
                                    ),
                                  ),
                                  SizedBox(width: 9),
                                  Text(
                                    'جارٍ تحميل الفروع…',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: CourierPalette.secondaryInk,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else if (vm.registrationBranches.isEmpty)
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'تعذر تحميل الفروع حاليًا',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: CourierPalette.dangerRed,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  key: const ValueKey<String>(
                                    'courier_branches_retry_btn',
                                  ),
                                  onPressed: busy
                                      ? null
                                      : vm.loadRegistrationBranches,
                                  icon: const Icon(Icons.refresh_rounded,
                                      size: 17),
                                  label: const Text('حاول تاني'),
                                ),
                              ],
                            )
                          else
                            DropdownButtonFormField<String>(
                              key: const ValueKey<String>(
                                'courier_branch_dropdown',
                              ),
                              initialValue: vm.registrationBranches.any(
                                      (b) => b.id == _selectedBranchId)
                                  ? _selectedBranchId
                                  : null,
                              hint: const Text('اختر الفرع'),
                              decoration: const InputDecoration(
                                prefixIcon:
                                    Icon(Icons.storefront_rounded),
                              ),
                              items: vm.registrationBranches
                                  .map(
                                    (b) => DropdownMenuItem<String>(
                                      value: b.id,
                                      child: Text(b.nameAr),
                                    ),
                                  )
                                  .toList(),
                              onChanged: busy
                                  ? null
                                  : (v) {
                                      vm.clearAuthError();
                                      setState(
                                          () => _selectedBranchId = v);
                                    },
                            ),
                          const SizedBox(height: 14),
                          const Text(
                            'كود تسجيل الدليفري (4 أرقام)',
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
                                'courier_registration_code_input',
                              ),
                              controller: _codeCtrl,
                              enabled: !busy,
                              keyboardType: TextInputType.number,
                              textInputAction: TextInputAction.done,
                              maxLength: 4,
                              inputFormatters: <TextInputFormatter>[
                                const WesternDigitsTextInputFormatter(),
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(4),
                              ],
                              onChanged: (_) => vm.clearAuthError(),
                              onSubmitted: (_) => _submit(),
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 6,
                              ),
                              decoration: const InputDecoration(
                                hintText: '0000',
                                counterText: '',
                                prefixIcon: Icon(Icons.pin_rounded),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: CourierPalette.goldWash,
                              borderRadius: BorderRadius.circular(13),
                            ),
                            child: const Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  size: 18,
                                  color: CourierPalette.goldInk,
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'اطلب الكود الحالي من مسؤول الفرع في المطعم، الكود بيتجدد كل دقيقتين وبيستخدم مرة واحدة',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: CourierPalette.goldInk,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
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
                                color: CourierPalette.royalPurple,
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
                              backgroundColor: CourierPalette.gold,
                              foregroundColor: CourierPalette.goldInk,
                              elevation: 0,
                              shape: const StadiumBorder(),
                            ),
                            icon: busy
                                ? const SizedBox(
                                    width: 19,
                                    height: 19,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.3,
                                      color: CourierPalette.goldInk,
                                    ),
                                  )
                                : Icon(
                                    _isRegisterMode
                                        ? Icons.person_add_alt_1_rounded
                                        : Icons.login_rounded,
                                  ),
                            label: Text(
                              busy
                                  ? 'جارٍ التحقق والدخول...'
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
          color: selected ? CourierPalette.royalPurple : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: selected ? CourierPalette.gold : CourierPalette.mutedInk,
          ),
        ),
      ),
    );
  }
}
