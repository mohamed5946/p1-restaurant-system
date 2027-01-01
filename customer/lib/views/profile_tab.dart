import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';
import 'address_editor_sheet.dart';

class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key});

  Future<void> _openIdentityVerification(
    BuildContext context,
    CustomerViewModel vm,
  ) async {
    try {
      await vm.requestIdentityOtp();
    } on ApiException catch (e) {
      if (context.mounted) {
        showFoodieToast(
          context,
          title: 'تعذر طلب كود التحقق',
          subtitle: e.messageAr,
          icon: Icons.error_outline_rounded,
        );
      }
      return;
    }
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          MediaQuery.of(ctx).viewInsets.bottom + 20,
        ),
        child: IdentityVerificationCard(
          titleAr: 'توثيق هوية حساب العميل — قدورة',
          subtitleAr: 'أدخل كود التحقق المكون من 6 أرقام لتوثيق رقم موبايلك',
          onVerifyCode: (code) => vm.verifyIdentityOtp(code),
          challenge: vm.lastOtpChallenge,
          onRequestChallenge: () => vm.requestIdentityOtp(),
          onVerifiedSuccess: () {
            Future<void>.delayed(const Duration(milliseconds: 800), () {
              if (ctx.mounted) Navigator.of(ctx).pop();
            });
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = CustomerViewModelScope.of(context);
    final user = vm.currentUser;
    final fullName = user?.name ?? 'عميل قدورة';
    final initials = fullName.trim().isEmpty
        ? 'قد'
        : fullName.trim().split(' ').take(2).map((w) => w[0]).join();

    return Scaffold(
      backgroundColor: FoodieColors.bg,
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(
              16,
              MediaQuery.of(context).padding.top + 10,
              16,
              16,
            ),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [
                  FoodieColors.royalPurple,
                  FoodieColors.deepPurple,
                ],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
            ),
            child: const Row(
              children: [
                QadoraBrandMark(size: 36),
                SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'حسابي والإعدادات',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        'قدورة · العناوين المحفوظة والتشخيص الآمن',
                        style: TextStyle(
                          color: Color(0xFFDCD3EE),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 115),
              children: [
                // 1. User Card (Full person name NEVER truncated!)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: FoodieColors.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: const BoxDecoration(
                          color: FoodieColors.royalPurple,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          initials,
                          style: const TextStyle(
                            color: FoodieColors.gold,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              fullName,
                              softWrap: true,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            Text(
                              P1Formatters.toWesternDigits(user?.phone ?? ''),
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: FoodieColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              user?.verifiedIdentity == true
                                  ? 'الهوية موثقة ✓'
                                  : 'الهوية غير موثقة بعد',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: user?.verifiedIdentity == true
                                    ? FoodieColors.emerald
                                    : FoodieColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () =>
                            _openIdentityVerification(context, vm),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: FoodieColors.royalPurple,
                          side: const BorderSide(
                            color: FoodieColors.royalPurple,
                          ),
                        ),
                        child: const Text(
                          'تحقق 6 أرقام',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 2. Saved Delivery Addresses
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: FoodieColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'عناوين التوصيل المحفوظة',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (vm.addresses.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 10),
                          child: Text(
                            'لم تضف عنوانًا بعد — أضف عنوانك بالـ GPS أو اكتب المنطقة والشارع والعلامة المميزة يدويًا.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: FoodieColors.textSecondary,
                            ),
                          ),
                        ),
                      ...vm.addresses.map((addr) {
                        final active = vm.currentAddress?.id == addr.id;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            children: [
                              GestureDetector(
                                onTap: () => vm.selectActiveAddress(addr.id),
                                child: FoodieOptionRadio(selected: active),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: GestureDetector(
                                  onTap: () => vm.selectActiveAddress(addr.id),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${addr.label}${addr.area.isNotEmpty ? " · ${addr.area}" : ""}',
                                        softWrap: true,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13.5,
                                        ),
                                      ),
                                      Text(
                                        addr.street,
                                        softWrap: true,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: FoodieColors.textSecondary,
                                        ),
                                      ),
                                      if (addr.landmark.isNotEmpty)
                                        Text(
                                          'علامة مميزة: ${addr.landmark}',
                                          softWrap: true,
                                          style: const TextStyle(
                                            fontSize: 11.2,
                                            fontWeight: FontWeight.w700,
                                            color: FoodieColors.royalPurple,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              IconButton(
                                onPressed: () => showCustomerAddressEditorSheet(
                                  context,
                                  vm,
                                  existing: addr,
                                ),
                                icon: const Icon(
                                  Icons.edit_outlined,
                                  size: 19,
                                  color: FoodieColors.royalPurple,
                                ),
                              ),
                              IconButton(
                                onPressed: () => vm.deleteAddress(addr.id),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 19,
                                  color: FoodieColors.danger,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                      OutlinedButton.icon(
                        onPressed: () =>
                            showCustomerAddressEditorSheet(context, vm),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: FoodieColors.royalPurple,
                          side: const BorderSide(
                            color: FoodieColors.royalPurple,
                            width: 1.5,
                          ),
                          shape: const StadiumBorder(),
                        ),
                        icon: const Icon(
                          Icons.add_location_alt_rounded,
                          size: 18,
                        ),
                        label: const Text(
                          'إضافة عنوان توصيل جديد',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 3. Preferences & Safe Diagnostics (NO Server URL UI or Raw URL Display!)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: FoodieColors.border),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'التحديث الفوري لحالة الطلبات النشطة',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                                Text(
                                  'يتابع إشعارات التحضير والدليفري تلقائيًا أثناء فتح التطبيق',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: FoodieColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          // iOS-style animated toggle WITHOUT ON/OFF text beside it!
                          P1AnimatedToggle(
                            value: vm.autoRefreshOrders,
                            onChanged: vm.setAutoRefreshOrders,
                          ),
                        ],
                      ),
                      const Divider(height: 22),
                      Material(
                        color: Colors.transparent,
                        child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.monitor_heart_outlined,
                          color: FoodieColors.royalPurple,
                        ),
                        title: const Text(
                          'فحص حالة الاتصال والتشخيص',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                          ),
                        ),
                        subtitle: const Text(
                          'عرض حالة الاتصال وعدد الفروع وزمن الاستجابة بدون أي روابط أو أسرار',
                          style: TextStyle(fontSize: 11.5),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => DiagnosticsViewerScreen.open(
                          context,
                          logger: vm.logger,
                          authGateway: vm.authGateway,
                          appTitleAr: 'قدورة — تطبيق العميل',
                        ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: vm.logout,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: FoodieColors.danger,
                      side: const BorderSide(
                        color: FoodieColors.danger,
                        width: 1.5,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.logout_rounded, size: 19),
                    label: const Text(
                      'تسجيل الخروج',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
