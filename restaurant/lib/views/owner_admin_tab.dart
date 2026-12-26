import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/restaurant_theme.dart';
import '../view_models/restaurant_view_model.dart';

class OwnerAdminTab extends StatelessWidget {
  final RestaurantViewModel viewModel;

  const OwnerAdminTab({
    super.key,
    required this.viewModel,
  });

  Future<void> _showIdentityOtpSheet(BuildContext context) async {
    await viewModel.requestOwnerVerificationOtp();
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
        child: AnimatedBuilder(
          animation: viewModel,
          builder: (_, _) => IdentityVerificationCard(
            titleAr: 'تأكيد هوية مالك المطعم',
            subtitleAr: 'أدخل كود التحقق المكون من 6 أرقام لاعتماد العمليات الإدارية الحساسة',
            demoCodeHint: viewModel.otpDemoCodeHint,
            onVerifyCode: viewModel.verifyOwnerOtp,
            onRequestNewCode: () => viewModel.requestOwnerVerificationOtp(),
            onVerifiedSuccess: () {
              Future<void>.delayed(const Duration(milliseconds: 800), () {
                if (ctx.mounted) Navigator.of(ctx).pop();
              });
            },
          ),
        ),
      ),
    );
  }

  Future<void> _showAddBranchSheet(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    final latCtrl = TextEditingController(text: '29.9602');
    final lngCtrl = TextEditingController(text: '31.2569');
    final zonesCtrl = TextEditingController(text: 'المعادي، شارع 9، دجلة');
    final feeCtrl = TextEditingController(text: '25');
    String? err;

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
              16,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'إضافة فرع جديد لمنظومة التوجيه (قابل للتوسع لـ 10+ فروع)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم الفرع (مثال: جولدن جريل — فرع المعادي)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addrCtrl,
                    decoration: const InputDecoration(labelText: 'العنوان التفصيلي'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: TextField(
                            controller: latCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: const [WesternDigitsTextInputFormatter()],
                            decoration: const InputDecoration(labelText: 'Latitude'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: TextField(
                            controller: lngCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: const [WesternDigitsTextInputFormatter()],
                            decoration: const InputDecoration(labelText: 'Longitude'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: zonesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'مناطق التغطية (مفصولة بفاصلة)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: feeCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [WesternDigitsTextInputFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'رسوم التوصيل بالجنيه',
                    ),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      err!,
                      style: const TextStyle(color: RestaurantBrand.crimson, fontSize: 12.5),
                    ),
                  ],
                  const SizedBox(height: 14),
                  ElevatedButton(
                    onPressed: () async {
                      final lat = double.tryParse(latCtrl.text.trim());
                      final lng = double.tryParse(lngCtrl.text.trim());
                      final feePiasters = RestaurantBrand.parseEgpToPiasters(feeCtrl.text) ?? 2500;
                      if (nameCtrl.text.trim().length < 4 || lat == null || lng == null) {
                        setSheetState(() => err = 'تأكد من اسم الفرع والإحداثيات الصحيحة');
                        return;
                      }
                      final zones = zonesCtrl.text
                          .split(RegExp(r'[,،]'))
                          .map((z) => z.trim())
                          .where((z) => z.isNotEmpty)
                          .toList();
                      Navigator.pop(ctx);
                      await viewModel.createNewBranch(
                        nameAr: nameCtrl.text,
                        addressAr: addrCtrl.text.trim().isEmpty
                            ? 'القاهرة'
                            : addrCtrl.text,
                        lat: lat,
                        lng: lng,
                        zones: zones,
                        deliveryFeePiasters: feePiasters,
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RestaurantBrand.lime,
                      foregroundColor: RestaurantBrand.deepOlive,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'حفظ وتفعيل الفرع الجديد',
                      style: TextStyle(fontWeight: FontWeight.w800),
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
    addrCtrl.dispose();
    latCtrl.dispose();
    lngCtrl.dispose();
    zonesCtrl.dispose();
    feeCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!viewModel.isOwner) {
      final branch = viewModel.activeManageBranch;
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: RestaurantBrand.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'حساب الفرع: ${viewModel.currentUser?.name ?? ""}',
                  softWrap: true,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'الفرع المسند: ${branch?.nameAr ?? "غير محدد"}',
                  style: const TextStyle(fontSize: 13.5, color: RestaurantBrand.mutedInk),
                ),
                const SizedBox(height: 12),
                const Text(
                  'لوحة المبيعات المجمعة واعتماد تجاوزات الأسعار مخصصة لحساب مالك المطعم (Admin). يمكنك التبديل لحساب المالك للتجربة من زر تسجيل الخروج بالأعلى.',
                  style: TextStyle(fontSize: 12.5, height: 1.45),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final dash = viewModel.ownerDashboard;
    if (dash == null) {
      return GuidedEmptyState(
        icon: Icons.analytics_outlined,
        titleAr: 'جارٍ تجهيز لوحة المالك الشاملة',
        subtitleAr: 'اضغط تحديث لتحميل مؤشرات المبيعات والفروع وطلبات التسعير المعلقة.',
        actionLabelAr: 'تحديث لوحة المالك',
        onAction: () => viewModel.refreshAll(silent: false),
      );
    }

    return RefreshIndicator(
      color: RestaurantBrand.forest,
      onRefresh: () => viewModel.refreshAll(silent: false),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 110),
        children: [
          // Owner Identity Security Banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: RestaurantBrand.cardBorder),
            ),
            child: Row(
              children: [
                Icon(
                  viewModel.ownerIdentityVerified
                      ? Icons.verified_user_rounded
                      : Icons.shield_outlined,
                  color: viewModel.ownerIdentityVerified
                      ? RestaurantBrand.emerald
                      : RestaurantBrand.olive,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'لوحة المالك — ${viewModel.currentUser?.name ?? ""}',
                        softWrap: true,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                      ),
                      Text(
                        viewModel.ownerIdentityVerified
                            ? 'الهوية موثقة بكود الـ 6 أرقام (Identity verified)'
                            : 'يمكنك توثيق الجلسة بكود التحقق المكون من 6 أرقام',
                        style: const TextStyle(fontSize: 11.5, color: RestaurantBrand.mutedInk),
                      ),
                    ],
                  ),
                ),
                OutlinedButton(
                  onPressed: () => _showIdentityOtpSheet(context),
                  child: Text(
                    viewModel.ownerIdentityVerified ? 'إعادة التحقق' : 'تحقق 6 خانات',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Consolidated Sales KPIs (Compact in summary cards, Full exact in detail subtitle!)
          Row(
            children: [
              Expanded(
                child: _kpiTile(
                  label: 'إجمالي المبيعات',
                  compactValue: P1Formatters.formatMoneyCompactPiasters(
                    dash.grossSalesPiasters,
                  ),
                  fullDetail: P1Formatters.formatMoneyFullPiasters(
                    dash.grossSalesPiasters,
                    alwaysShowCents: true,
                  ),
                  icon: Icons.payments_rounded,
                  accent: RestaurantBrand.forest,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _kpiTile(
                  label: 'المسلّم فعليًا',
                  compactValue: P1Formatters.formatMoneyCompactPiasters(
                    dash.deliveredSalesPiasters,
                  ),
                  fullDetail: P1Formatters.toWesternDigits(
                    '${dash.deliveredCount} طلب مكتمل من ${dash.totalOrders}',
                  ),
                  icon: Icons.check_circle_outline_rounded,
                  accent: RestaurantBrand.emerald,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Pending Price Override Approvals
          if (dash.pendingPriceOverrides.isNotEmpty) ...[
            const Text(
              'طلبات تجاوز الأسعار المعلقة من الفروع',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            ...dash.pendingPriceOverrides.map((req) {
              final branchId = (req['branch_id'] ?? '').toString();
              final itemId = (req['item_id'] ?? '').toString();
              final branchName = (req['branch_name_ar'] ?? '').toString();
              final itemName = (req['item_name_ar'] ?? '').toString();
              final baseP = ((req['base_price_piasters'] ?? 0) as num).toInt();
              final pendingP = ((req['pending_price_piasters'] ?? 0) as num).toInt();

              return Container(
                margin: const EdgeInsets.only(bottom: 9),
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: RestaurantBrand.softAmberBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: RestaurantBrand.amber),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      itemName,
                      softWrap: true,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                    Text(
                      '$branchName · الأساسي ${P1Formatters.formatMoneyFullPiasters(baseP)} ← المقترح ${P1Formatters.formatMoneyFullPiasters(pendingP)}',
                      softWrap: true,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton(
                            key: ValueKey<String>('approve_override_${branchId}_$itemId'),
                            onPressed: () => viewModel.decidePriceOverride(
                              branchId: branchId,
                              itemId: itemId,
                              approve: true,
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: RestaurantBrand.lime,
                              foregroundColor: RestaurantBrand.deepOlive,
                              elevation: 0,
                            ),
                            child: const Text(
                              'موافقة واعتماد',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          key: ValueKey<String>('reject_override_${branchId}_$itemId'),
                          onPressed: () => viewModel.decidePriceOverride(
                            branchId: branchId,
                            itemId: itemId,
                            approve: false,
                          ),
                          child: const Text('رفض'),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 12),
          ],

          // All Branches Overview + Add Branch
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                P1Formatters.toWesternDigits('الفروع المسجلة (${dash.branches.length})'),
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              FilledButton.icon(
                onPressed: () => _showAddBranchSheet(context),
                style: FilledButton.styleFrom(
                  backgroundColor: RestaurantBrand.olive,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.add_business_rounded, size: 17),
                label: const Text(
                  'إضافة فرع جديد',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...dash.branches.map(
            (b) => Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: RestaurantBrand.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          b.nameAr,
                          softWrap: true,
                          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                      P1AnimatedToggle(
                        value: b.isOpen,
                        onChanged: (next) => viewModel.updateBranchSettings(
                          branchId: b.id,
                          isOpen: next,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    b.addressAr,
                    softWrap: true,
                    style: const TextStyle(fontSize: 12, color: RestaurantBrand.mutedInk),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        P1Formatters.toWesternDigits(
                          'النشط: ${b.activeOrdersCount}/${b.maxActiveOrders} · الإجمالي: ${b.totalOrdersCount} طلب',
                        ),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        P1Formatters.formatMoneyFullPiasters(b.revenuePiasters),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                          color: RestaurantBrand.forest,
                        ),
                      ),
                    ],
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: () => viewModel.jumpToBranchOrders(b.id),
                      child: const Text('عرض طلبات هذا الفرع'),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Courier Cash Settlements History
          if (dash.recentSettlements.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              'تسويات نقدية مناديب الدليفري',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            ...dash.recentSettlements.map(
              (s) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: RestaurantBrand.cardBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.courierName,
                            softWrap: true,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                          ),
                          Text(
                            P1Formatters.toWesternDigits(
                              '${s.ordersCount} طلب · ${P1Formatters.formatArabicMonthDate(s.createdAt)}',
                            ),
                            style: const TextStyle(fontSize: 11.5, color: RestaurantBrand.mutedInk),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      P1Formatters.formatMoneyFullPiasters(s.collectedCashPiasters),
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        color: RestaurantBrand.emerald,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kpiTile({
    required String label,
    required String compactValue,
    required String fullDetail,
    required IconData icon,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: RestaurantBrand.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent, size: 22),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: RestaurantBrand.mutedInk),
          ),
          const SizedBox(height: 2),
          Text(
            compactValue,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 2),
          Text(
            fullDetail,
            style: const TextStyle(fontSize: 11, color: RestaurantBrand.mutedInk),
          ),
        ],
      ),
    );
  }
}
