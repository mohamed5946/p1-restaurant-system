import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/restaurant_theme.dart';
import '../view_models/restaurant_view_model.dart';
import 'widgets/branch_location_editor_sheet.dart';
import 'widgets/courier_code_section.dart';

/// Owner Dashboard & Multi-Branch Overview (لوحة المالك والفروع) aligned with Image 02 in Qadora Purple & Gold:
/// - All KPI numbers come 100% from the live server (`todayOrders`, `% of daily capacity`,
///   `deliveredSalesPiasters`, `activeBranchesCount/totalBranchesCount`, `avgAcceptMinutes`).
/// - Branch Performance Table: status toggle, active load/capacity, today's orders, COD revenue, printer status.
/// - Central Menu Pricing section with explicit snapshot protection notice.
/// - Failed & Returned Deliveries report with mandatory courier failure reasons.
/// - Branch creation & operational staff account creation (requires server-enforced 6-digit OTP).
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
        child: IdentityVerificationCard(
          titleAr: 'توثيق هوية مالك قدورة (6 أرقام)',
          subtitleAr:
              'يشترط السيرفر كود التحقق المكون من 6 أرقام لتفعيل جلسة العمليات الإدارية الحساسة',
          onVerifyCode: viewModel.verifyOwnerOtp,
          challenge: viewModel.lastOtpChallenge,
          onRequestChallenge: viewModel.requestOwnerVerificationOtp,
          onVerifiedSuccess: () {
            Future<void>.delayed(const Duration(milliseconds: 700), () {
              if (ctx.mounted) Navigator.of(ctx).pop();
            });
          },
        ),
      ),
    );
  }

  Future<void> _showAddBranchSheet(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    final latCtrl = TextEditingController();
    final lngCtrl = TextEditingController();
    final zonesCtrl = TextEditingController();
    final feeCtrl = TextEditingController(text: '25');
    final capCtrl = TextEditingController(text: '25');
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
                    'إضافة فرع قدورة جديد لمنظومة التوجيه',
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'اسم الفرع الحقيقي',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addrCtrl,
                    decoration: const InputDecoration(
                      labelText: 'العنوان التفصيلي للفرع',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: TextField(
                            controller: latCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: const [
                              WesternDigitsTextInputFormatter(),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Latitude',
                              hintText: '30.0444',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: TextField(
                            controller: lngCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: const [
                              WesternDigitsTextInputFormatter(),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Longitude',
                              hintText: '31.2357',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: zonesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'مناطق تغطية التوصيل (مفصولة بفاصلة)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: feeCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: const [
                            WesternDigitsTextInputFormatter(),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'رسوم التوصيل (ج.م)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: capCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: const [
                            WesternDigitsTextInputFormatter(),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'سعة الطلبات المتزامنة',
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      err!,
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
                      final lat = double.tryParse(latCtrl.text.trim());
                      final lng = double.tryParse(lngCtrl.text.trim());
                      final feePiasters = RestaurantBrand.parseEgpToPiasters(
                            feeCtrl.text,
                            allowZero: true,
                          ) ??
                          2500;
                      final maxCap = int.tryParse(capCtrl.text.trim()) ?? 25;
                      if (nameCtrl.text.trim().length < 3 ||
                          addrCtrl.text.trim().length < 3 ||
                          lat == null ||
                          lng == null) {
                        setSheetState(
                          () => err =
                              'أدخل اسم الفرع والعنوان والإحداثيات الجغرافية الصحيحة',
                        );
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
                        addressAr: addrCtrl.text,
                        lat: lat,
                        lng: lng,
                        zones: zones,
                        deliveryFeePiasters: feePiasters,
                        maxActiveOrders: maxCap,
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RestaurantBrand.gold,
                      foregroundColor: RestaurantBrand.goldInk,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'حفظ وتفعيل الفرع الجديد',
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
    addrCtrl.dispose();
    latCtrl.dispose();
    lngCtrl.dispose();
    zonesCtrl.dispose();
    feeCtrl.dispose();
    capCtrl.dispose();
  }

  Future<void> _showCreateStaffSheet(BuildContext context) async {
    if (viewModel.branches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أضف فرعًا واحدًا على الأقل أولًا')),
      );
      return;
    }
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String selectedBranchId = viewModel.branches.first.id;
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
                    'إنشاء حساب مسؤول / كاشير فرع',
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedBranchId,
                    decoration: const InputDecoration(labelText: 'الفرع المسند'),
                    items: viewModel.branches
                        .map(
                          (b) => DropdownMenuItem<String>(
                            value: b.id,
                            child: Text(b.nameAr),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setSheetState(() => selectedBranchId = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'اسم الموظف'),
                  ),
                  const SizedBox(height: 10),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: TextField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      inputFormatters: const [
                        WesternDigitsTextInputFormatter(),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'رقم الموبايل المصري',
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
                        labelText: 'كلمة المرور (6 أحرف فأكثر)',
                      ),
                    ),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      err!,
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
                          passCtrl.text.length < 6) {
                        setSheetState(
                          () => err = 'أكمل اسم الموظف ورقم الموبايل وكلمة المرور',
                        );
                        return;
                      }
                      Navigator.pop(ctx);
                      await viewModel.createStaffMember(
                        name: nameCtrl.text,
                        phone: phoneCtrl.text,
                        password: passCtrl.text,
                        role: UserRole.branchStaff,
                        branchId: selectedBranchId,
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RestaurantBrand.gold,
                      foregroundColor: RestaurantBrand.goldInk,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'إنشاء حساب الفرع',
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
  }

  Future<void> _showCentralBasePriceDialog(
    BuildContext context,
    MenuItemModel item,
  ) async {
    final priceCtrl = TextEditingController(
      text: RestaurantBrand.formatPiastersInputEgp(item.basePricePiasters),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          title: Text(
            'تعديل السعر المركزي: ${item.nameAr}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'يطبق السعر الجديد على الطلبات القادمة فقط، بينما الطلبات السابقة تحتفظ بسعرها المثبت وقت الإرسال.',
                style: TextStyle(
                  fontSize: 12,
                  color: RestaurantBrand.mutedInk,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: priceCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: const [WesternDigitsTextInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'السعر الأساسي الجديد (ج.م)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: RestaurantBrand.gold,
                foregroundColor: RestaurantBrand.goldInk,
                elevation: 0,
              ),
              child: const Text(
                'اعتماد السعر',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
      ),
    );
    final piasters = RestaurantBrand.parseEgpToPiasters(priceCtrl.text);
    priceCtrl.dispose();
    if (ok == true && piasters != null) {
      await viewModel.updateCentralProductBasePrice(
        itemId: item.id,
        newBasePricePiasters: piasters,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!viewModel.isOwner) {
      final branch = viewModel.activeManageBranch;
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 115),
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
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'الفرع المسند: ${branch?.nameAr ?? "غير محدد"}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: RestaurantBrand.mutedInk,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'لوحة المبيعات المجمعة وإدارة الفروع والمنيو المركزي مخصصة لحساب مالك مطاعم قدورة.',
                  style: TextStyle(fontSize: 12.5, height: 1.45),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          CourierCodeSection(viewModel: viewModel),
          if (branch != null) ...[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              key: const ValueKey<String>('edit_own_branch_location_btn'),
              onPressed: () =>
                  showBranchLocationEditorSheet(context, viewModel, branch),
              icon: const Icon(Icons.edit_location_alt_rounded),
              label: const Text(
                'تعديل اسم الفرع وموقعه على الخريطة',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ],
      );
    }

    final dash = viewModel.ownerDashboard;
    if (dash == null) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 115),
        children: [
          CourierCodeSection(viewModel: viewModel),
          const SizedBox(height: 14),
          GuidedEmptyState(
            icon: Icons.analytics_outlined,
            titleAr: 'جارٍ تجهيز لوحة مالك قدورة',
            subtitleAr:
                'اضغط تحديث لتحميل مؤشرات الطلبات والفروع والمبيعات النقدية وسجل التدقيق.',
            actionLabelAr: 'تحديث لوحة المالك',
            onAction: () => viewModel.refreshAll(silent: false),
          ),
        ],
      );
    }

    final capacityPct = dash.dailyCapacityTarget > 0
        ? ((dash.todayOrders * 100) / dash.dailyCapacityTarget).round()
        : 0;

    return RefreshIndicator(
      color: RestaurantBrand.royalPurple,
      onRefresh: () => viewModel.refreshAll(silent: false),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 115),
        children: [
          // Owner 6-Digit OTP Security Session Banner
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
                      : RestaurantBrand.royalPurple,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'تأمين العمليات الإدارية — ${viewModel.currentUser?.name ?? ""}',
                        softWrap: true,
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        viewModel.ownerIdentityVerified
                            ? 'جلسة العمليات الحساسة موثقة على السيرفر ✓'
                            : 'وثّق الجلسة بكود الـ 6 أرقام لتعديل الفروع أو الأسعار أو المنتجات',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: RestaurantBrand.mutedInk,
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton(
                  onPressed: () => _showIdentityOtpSheet(context),
                  child: Text(
                    viewModel.ownerIdentityVerified
                        ? 'تجديد التوثيق'
                        : 'توثيق 6 أرقام',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          CourierCodeSection(viewModel: viewModel),
          const SizedBox(height: 12),

          // 4 Real KPI Cards aligned with Image 02 (responsive grid)
          LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 720;
              final cards = <Widget>[
                _kpiTile(
                  label: P1Formatters.toWesternDigits(
                    dash.dailyCapacityTarget > 0
                        ? 'طلبات اليوم (السعة حتى ${dash.dailyCapacityTarget})'
                        : 'طلبات اليوم',
                  ),
                  mainValue: P1Formatters.toWesternDigits('${dash.todayOrders}'),
                  subtitle: P1Formatters.toWesternDigits(
                    dash.dailyCapacityTarget > 0
                        ? '$capacityPct% من السعة اليومية · الإجمالي ${dash.totalOrders}'
                        : 'إجمالي الطلبات المسجلة: ${dash.totalOrders}',
                  ),
                  accent: RestaurantBrand.royalPurple,
                ),
                _kpiTile(
                  label: 'إجمالي المبيعات النقدية (COD)',
                  mainValue: P1Formatters.formatMoneyFullPiasters(
                    dash.deliveredSalesPiasters,
                  ),
                  subtitle: 'نقدًا عند الاستلام فقط (المسلّم فعليًا)',
                  accent: RestaurantBrand.emerald,
                ),
                _kpiTile(
                  label: 'الفروع النشطة',
                  mainValue: P1Formatters.toWesternDigits(
                    '${dash.activeBranchesCount} / ${dash.totalBranchesCount}',
                  ),
                  subtitle: 'قابل للتوسع إلى 10+ فروع',
                  accent: RestaurantBrand.goldOrange,
                ),
                _kpiTile(
                  label: 'متوسط زمن قبول الفرع',
                  mainValue: dash.avgAcceptMinutes != null
                      ? P1Formatters.toWesternDigits(
                          '${dash.avgAcceptMinutes!.toStringAsFixed(1)} دقيقة',
                        )
                      : '—',
                  subtitle: dash.avgAcceptMinutes != null
                      ? (dash.avgAcceptMinutes! <= 3.0
                          ? 'ضمن الحد المستهدف'
                          : 'يحتاج متابعة سرعة القبول')
                      : 'لا توجد طلبات مقبولة بعد',
                  accent: dash.avgAcceptMinutes != null &&
                          dash.avgAcceptMinutes! > 3.0
                      ? RestaurantBrand.amber
                      : RestaurantBrand.emerald,
                ),
              ];

              if (wide) {
                return Row(
                  children: [
                    for (int i = 0; i < cards.length; i++) ...[
                      Expanded(child: cards[i]),
                      if (i < cards.length - 1) const SizedBox(width: 10),
                    ],
                  ],
                );
              }
              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(child: cards[0]),
                      const SizedBox(width: 10),
                      Expanded(child: cards[1]),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: cards[2]),
                      const SizedBox(width: 10),
                      Expanded(child: cards[3]),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),

          // Branch Performance Table / Cards (matching Image 02)
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: RestaurantBrand.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    const Text(
                      'أداء الفروع وحالة التشغيل اللحظية',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _showCreateStaffSheet(context),
                          icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                          label: const Text(
                            'موظف فرع',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: () => _showAddBranchSheet(context),
                          style: FilledButton.styleFrom(
                            backgroundColor: RestaurantBrand.gold,
                            foregroundColor: RestaurantBrand.goldInk,
                          ),
                          icon: const Icon(Icons.add_business_rounded, size: 17),
                          label: const Text(
                            'إضافة فرع',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (dash.branches.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'لم يتم تسجيل أي فرع بعد — اضغط «إضافة فرع» لإدخال بيانات فرع قدورة الحقيقية.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: RestaurantBrand.mutedInk,
                      ),
                    ),
                  )
                else
                  ...dash.branches.map(
                    (b) => Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: RestaurantBrand.surfaceBg,
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(color: RestaurantBrand.cardBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      b.nameAr,
                                      softWrap: true,
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    Text(
                                      b.addressAr,
                                      softWrap: true,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: RestaurantBrand.mutedInk,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: b.isOpen
                                      ? RestaurantBrand.softEmeraldBg
                                      : RestaurantBrand.softCrimsonBg,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  b.isOpen ? 'مفتوح' : 'مغلق',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: b.isOpen
                                        ? RestaurantBrand.emerald
                                        : RestaurantBrand.crimson,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              P1AnimatedToggle(
                                value: b.isOpen,
                                onChanged: (next) =>
                                    viewModel.updateBranchSettings(
                                  branchId: b.id,
                                  isOpen: next,
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 16),
                          Wrap(
                            spacing: 18,
                            runSpacing: 6,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              _branchMetric(
                                'الحمل الحالي',
                                P1Formatters.toWesternDigits(
                                  '${b.activeOrdersCount} / ${b.maxActiveOrders}',
                                ),
                              ),
                              _branchMetric(
                                'طلبات اليوم',
                                P1Formatters.toWesternDigits(
                                  '${b.todayOrdersCount}',
                                ),
                              ),
                              _branchMetric(
                                'مبيعات COD',
                                P1Formatters.formatMoneyFullPiasters(
                                  b.deliveredRevenuePiasters,
                                ),
                              ),
                              _branchMetric(
                                'الطابعة',
                                b.printerConfigured ? 'مضبوطة' : 'غير مضبوطة',
                                valueColor: b.printerConfigured
                                    ? RestaurantBrand.emerald
                                    : RestaurantBrand.amber,
                              ),
                              TextButton.icon(
                                key: ValueKey<String>(
                                    'edit_branch_location_btn_${b.id}'),
                                onPressed: () =>
                                    showBranchLocationEditorSheet(
                                        context, viewModel, b),
                                icon: const Icon(
                                    Icons.edit_location_alt_rounded,
                                    size: 16),
                                label: const Text(
                                  'موقع الفرع',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    viewModel.jumpToBranchOrders(b.id),
                                child: const Text(
                                  'طلبات الفرع ←',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Central Menu Pricing & Snapshot Protection Card (matching Image 02)
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: RestaurantBrand.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'تعديل أسعار المنيو المركزي (حماية لقطة الطلبات السابقة)',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'أي تعديل سعر هنا يطبق على الطلبات الجديدة فقط، بينما الطلبات السابقة تحتفظ بسعرها المثبت وقت الإرسال.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: RestaurantBrand.mutedInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => viewModel.setTabIndex(2),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text(
                        'إدارة المنتجات كاملة',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (viewModel.adminItems.isEmpty)
                  OutlinedButton.icon(
                    onPressed: () => viewModel.setTabIndex(2),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text(
                      'إضافة منتجات وأسعار قدورة من صفحة إدارة المنتجات',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  )
                else
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: viewModel.adminItems.take(6).map((item) {
                      return Container(
                        width: 250,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: RestaurantBrand.surfaceBg,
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
                                    item.nameAr,
                                    softWrap: true,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    P1Formatters.formatMoneyFullPiasters(
                                      item.basePricePiasters,
                                    ),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w900,
                                      color: RestaurantBrand.royalPurple,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ElevatedButton(
                              onPressed: () =>
                                  _showCentralBasePriceDialog(context, item),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: RestaurantBrand.gold,
                                foregroundColor: RestaurantBrand.goldInk,
                                elevation: 0,
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text(
                                'تعديل السعر',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
              ],
            ),
          ),

          // Pending Price Override Approvals from Branches
          if (dash.pendingPriceOverrides.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text(
              'طلبات تجاوز الأسعار المعلقة من الفروع',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            ...dash.pendingPriceOverrides.map((req) {
              final branchId = (req['branch_id'] ?? '').toString();
              final itemId = (req['item_id'] ?? '').toString();
              final branchName = (req['branch_name_ar'] ?? '').toString();
              final itemName = (req['item_name_ar'] ?? '').toString();
              final baseP = ((req['base_price_piasters'] ?? 0) as num).toInt();
              final pendingP =
                  ((req['pending_price_piasters'] ?? 0) as num).toInt();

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
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                      ),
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
                            key: ValueKey<String>(
                              'approve_override_${branchId}_$itemId',
                            ),
                            onPressed: () => viewModel.decidePriceOverride(
                              branchId: branchId,
                              itemId: itemId,
                              approve: true,
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: RestaurantBrand.gold,
                              foregroundColor: RestaurantBrand.goldInk,
                              elevation: 0,
                            ),
                            child: const Text(
                              'موافقة واعتماد',
                              style: TextStyle(fontWeight: FontWeight.w900),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          key: ValueKey<String>(
                            'reject_override_${branchId}_$itemId',
                          ),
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
          ],

          // Failed Deliveries & Branch Returns Report
          if (dash.failedAndReturnedOrders.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text(
              'سجل فشل التوصيل والمرتجعات (لا تُحتسب في مبيعات COD)',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            ...dash.failedAndReturnedOrders.map((row) {
              final ordNo = (row['order_number'] ?? '').toString();
              final branchName = (row['branch_name_ar'] ?? '').toString();
              final courierName = (row['courier_name'] ?? '').toString();
              final status = (row['status'] ?? '').toString();
              final reason = (row['failure_reason'] ?? '').toString();
              final confirmed = status == 'returned_to_branch';

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: confirmed
                        ? RestaurantBrand.cardBorder
                        : RestaurantBrand.crimson,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          P1Formatters.toWesternDigits('#$ordNo · $branchName'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13.5,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          confirmed
                              ? 'مرتجع مؤكد بالفرع ✓'
                              : 'في الطريق للفرع (المندوب مقفول)',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: confirmed
                                ? RestaurantBrand.emerald
                                : RestaurantBrand.crimson,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'السبب: $reason · المندوب: $courierName',
                      style: const TextStyle(
                        fontSize: 12,
                        color: RestaurantBrand.mutedInk,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],

          // Courier Cash Settlements History
          if (dash.recentSettlements.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text(
              'تسويات نقدية مناديب الدليفري',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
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
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            P1Formatters.toWesternDigits(
                              '${s.ordersCount} طلب · ${P1Formatters.formatArabicMonthDate(s.createdAt)}',
                            ),
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: RestaurantBrand.mutedInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      P1Formatters.formatMoneyFullPiasters(
                        s.collectedCashPiasters,
                      ),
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
    required String mainValue,
    required String subtitle,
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
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: RestaurantBrand.mutedInk,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            mainValue,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: accent,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: RestaurantBrand.mutedInk,
            ),
          ),
        ],
      ),
    );
  }

  Widget _branchMetric(String label, String value, {Color? valueColor}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10.5,
            color: RestaurantBrand.mutedInk,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w900,
            color: valueColor ?? RestaurantBrand.ink,
          ),
        ),
      ],
    );
  }
}
