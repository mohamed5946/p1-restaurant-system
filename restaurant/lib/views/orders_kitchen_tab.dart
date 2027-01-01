import 'dart:async';
import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/restaurant_theme.dart';
import '../view_models/restaurant_view_model.dart';
import 'widgets/courier_code_section.dart';
import 'widgets/thermal_receipt_preview_dialog.dart';

/// Branch Operations (تشغيل الفرع — كاشير / مطبخ) aligned with Image 03 in Qadora Purple & Gold:
/// - Top 3 operational cards: Kitchen Load & Capacity, Printer Status / Honest Print Failure + Reprint,
///   and Operational Controls using iOS-style `P1AnimatedToggle` (zero Checkboxes!).
/// - Order cards for Pending Acceptance (with overdue SLA alert & countdown), Preparing, Ready,
///   and Returning Failed Delivery (with mandatory failure reason & Confirm Return button!).
/// - Quick branch menu availability toggles strip at the bottom.
class OrdersKitchenTab extends StatefulWidget {
  final RestaurantViewModel viewModel;

  const OrdersKitchenTab({
    super.key,
    required this.viewModel,
  });

  @override
  State<OrdersKitchenTab> createState() => _OrdersKitchenTabState();
}

class _OrdersKitchenTabState extends State<OrdersKitchenTab> {
  final FirstEntryRegistry _staggerRegistry = FirstEntryRegistry();
  Timer? _slaClockTimer;

  @override
  void initState() {
    super.initState();
    _slaClockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.viewModel.unacceptedOrders.isNotEmpty) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _slaClockTimer?.cancel();
    super.dispose();
  }

  String _formatSlaCountdown(OrderModel order) {
    // Clamped, realistic delay display (fixture orders can be days old).
    return QadoraLayout.formatAcceptDelayAr(
      acceptDeadlineAtMs: order.acceptDeadlineAt,
      isOverdue: order.isOverdue,
    );
  }

  Future<String?> _askReasonDialog(
    BuildContext context, {
    required String titleAr,
    required String hintAr,
    required String confirmLabelAr,
  }) async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Colors.white,
          title: Text(titleAr,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          content: TextField(
            key: const ValueKey<String>('reason_dialog_input'),
            controller: ctrl,
            maxLines: 3,
            decoration: InputDecoration(labelText: hintAr),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              key: const ValueKey<String>('reason_dialog_confirm_btn'),
              onPressed: () {
                if (ctrl.text.trim().length < 3) return;
                Navigator.pop(ctx, ctrl.text.trim());
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: RestaurantBrand.gold,
                foregroundColor: RestaurantBrand.goldInk,
                elevation: 0,
              ),
              child: Text(confirmLabelAr,
                  style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    return result;
  }

  Future<({String pin, String reason})?> _askPinAndReasonDialog(
    BuildContext context,
  ) async {
    final pinCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    final result = await showDialog<({String pin, String reason})>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Colors.white,
          title: const Text('إتمام التسليم رغم بُعد المندوب عن الدبوس',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey<String>('geofence_override_pin_input'),
                controller: pinCtrl,
                keyboardType: TextInputType.number,
                maxLength: 4,
                decoration: const InputDecoration(
                    labelText: 'كود التسليم من العميل (4 أرقام)'),
              ),
              TextField(
                key: const ValueKey<String>('geofence_override_reason_input'),
                controller: reasonCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                    labelText: 'سبب التجاوز (بيتسجل في التدقيق)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              key: const ValueKey<String>('geofence_override_confirm_btn'),
              onPressed: () {
                if (pinCtrl.text.trim().length != 4 ||
                    reasonCtrl.text.trim().length < 3) {
                  return;
                }
                Navigator.pop(ctx, (
                  pin: pinCtrl.text.trim(),
                  reason: reasonCtrl.text.trim(),
                ));
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: RestaurantBrand.gold,
                foregroundColor: RestaurantBrand.goldInk,
                elevation: 0,
              ),
              child: const Text('إتمام التسليم',
                  style: TextStyle(fontWeight: FontWeight.w900)),
            ),
          ],
        ),
      ),
    );
    pinCtrl.dispose();
    reasonCtrl.dispose();
    return result;
  }

  Future<void> _showTransferDialog(BuildContext context, OrderModel order) async {
    final vm = widget.viewModel;
    final candidates = vm.branches
        .where((b) => b.id != order.branchId && b.isOpen)
        .toList();
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('لا يوجد فرع آخر مفتوح حاليًا لتحويل الطلب إليه'),
        ),
      );
      return;
    }

    String chosenBranchId = candidates.first.id;
    final reasonCtrl = TextEditingController(
      text: 'ضغط تشغيل في الفرع الحالي — تحويل لأقرب فرع متاح لسرعة التحضير',
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            title: Text(
              P1Formatters.toWesternDigits(
                'تحويل الطلب ${order.orderNumber} للفرع التالي',
              ),
              style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'سيتم نقل الطلب فورًا وإرسال إشعار تلقائي للعميل باسم الفرع الجديد والزمن المتوقع المحدث.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: RestaurantBrand.mutedInk,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'الفرع المستهدف:',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  ...candidates.map((b) {
                    final selected = chosenBranchId == b.id;
                    return GestureDetector(
                      onTap: () => setDialogState(() => chosenBranchId = b.id),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: selected
                              ? RestaurantBrand.softPurpleBg
                              : Colors.white,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: selected
                                ? RestaurantBrand.royalPurple
                                : RestaurantBrand.cardBorder,
                            width: selected ? 1.8 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              selected
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_off,
                              color: selected
                                  ? RestaurantBrand.royalPurple
                                  : RestaurantBrand.mutedInk,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    b.nameAr,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    P1Formatters.toWesternDigits(
                                      'الحمل الحالي: ${b.activeOrdersCount}/${b.maxActiveOrders}',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: RestaurantBrand.mutedInk,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                  TextField(
                    controller: reasonCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'سبب التحويل (يسجل في التدقيق)',
                    ),
                  ),
                ],
              ),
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
                  'تأكيد التحويل وإشعار العميل',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final reason = reasonCtrl.text;
    reasonCtrl.dispose();
    if (confirmed == true) {
      await vm.transferOrderToBranch(
        orderId: order.id,
        targetBranchId: chosenBranchId,
        reason: reason,
      );
    }
  }

  void _openDetailSheetOnPhone(BuildContext context, OrderModel order) {
    widget.viewModel.selectOrderAndLoadDetail(order.id);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.85,
          maxChildSize: 0.94,
          minChildSize: 0.5,
          builder: (ctx, scrollCtrl) => AnimatedBuilder(
            animation: widget.viewModel,
            builder: (_, _) {
              final fresh = widget.viewModel.selectedOrder ?? order;
              return SingleChildScrollView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                child: _buildOrderDetailPane(ctx, fresh),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final list = vm.filteredOrders;
    final activeBranch = vm.activeManageBranch;
    final quickMenuItems = vm.menuBundle?.items ?? const <MenuItemModel>[];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isTablet = constraints.maxWidth >= 760;

        final masterColumn = RefreshIndicator(
          color: RestaurantBrand.royalPurple,
          onRefresh: () => vm.refreshAll(silent: false),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 115),
            children: [
              CourierCodeSection(viewModel: vm),
              const SizedBox(height: 12),
              if (vm.bannerErrorAr != null)
                _buildFeedbackBanner(
                  message: vm.bannerErrorAr!,
                  isError: true,
                  onClose: vm.dismissBannerMessages,
                ),
              if (vm.bannerSuccessAr != null)
                _buildFeedbackBanner(
                  message: vm.bannerSuccessAr!,
                  isError: false,
                  onClose: vm.dismissBannerMessages,
                  trailingAction: vm.latestAcceptedPrintBanner != null
                      ? TextButton(
                          onPressed: () {
                            final job = vm.latestAcceptedPrintBanner!;
                            ThermalReceiptPreviewDialog.show(
                              context,
                              receipt: job.receipt,
                              spooler: vm.spooler,
                              orderId: job.orderId,
                              existingJobId: job.id,
                            );
                          },
                          child: const Text(
                            'معاينة البون',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        )
                      : null,
                ),

              // Owner Branch Filter Bar
              if (vm.isOwner && vm.branches.isNotEmpty) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        selected: vm.selectedOrderBranchScope == null,
                        label: const Text('كل الفروع'),
                        onSelected: (_) => vm.selectOrderBranchScope(null),
                      ),
                      const SizedBox(width: 8),
                      ...vm.branches.map(
                        (b) => Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: ChoiceChip(
                            selected: vm.selectedOrderBranchScope == b.id,
                            label: Text(
                              P1Formatters.toWesternDigits(
                                '${b.nameAr} (${b.activeOrdersCount})',
                              ),
                            ),
                            onSelected: (_) => vm.selectOrderBranchScope(b.id),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],

              // Top 3 Branch Operations Strip Cards (matching Image 03 with iOS Toggles!)
              if (activeBranch != null) ...[
                _buildBranchTopControlStrip(context, vm, activeBranch),
                const SizedBox(height: 12),
              ],

              // Status Filter Chips (including Returning Failed Deliveries!)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      selected: vm.statusFilter == null,
                      label: Text(
                        P1Formatters.toWesternDigits('الكل (${vm.orders.length})'),
                      ),
                      onSelected: (_) => vm.setStatusFilter(null),
                    ),
                    const SizedBox(width: 8),
                    ...[
                      OrderStatus.pendingAcceptance,
                      OrderStatus.returningToBranch,
                      OrderStatus.preparing,
                      OrderStatus.ready,
                      OrderStatus.outForDelivery,
                      OrderStatus.delivered,
                    ].map((st) {
                      final count = vm.orders.where((o) => o.status == st).length;
                      return Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: ChoiceChip(
                          selected: vm.statusFilter == st,
                          label: Text(
                            P1Formatters.toWesternDigits('${st.labelAr} ($count)'),
                          ),
                          onSelected: (_) => vm.setStatusFilter(
                            vm.statusFilter == st ? null : st,
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              if (list.isEmpty)
                GuidedEmptyState(
                  icon: Icons.soup_kitchen_outlined,
                  titleAr: vm.branches.isEmpty
                      ? 'لم تتم إضافة فروع قدورة بعد'
                      : 'لا توجد طلبات في هذا التبويب حاليًا',
                  subtitleAr: vm.branches.isEmpty
                      ? 'أضف فرع قدورة من لوحة المالك لتبدأ استقبال الطلبات الحية.'
                      : 'بمجرد إرسال العميل للطلب سيظهر هنا فورًا مع التنبيه الصوتي والطباعة التلقائية.',
                  actionLabelAr: 'تحديث قائمة الطلبات',
                  onAction: () => vm.refreshAll(silent: false),
                )
              else
                ...List<Widget>.generate(list.length, (index) {
                  final order = list[index];
                  final selected = isTablet && vm.selectedOrder?.id == order.id;
                  return FirstEntryStaggerItem(
                    itemKey: 'rest_ord_${order.id}',
                    index: index,
                    registry: _staggerRegistry,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _buildOrderQueueCard(
                        context,
                        order: order,
                        selectedOnTablet: selected,
                        onTap: () {
                          if (isTablet) {
                            vm.selectOrderAndLoadDetail(order.id);
                          } else {
                            _openDetailSheetOnPhone(context, order);
                          }
                        },
                      ),
                    ),
                  );
                }),

              // Quick Branch Item Availability Strip (matching Image 03 bottom strip, using P1AnimatedToggle!)
              if (quickMenuItems.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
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
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'التحكم الفوري في توفر أصناف المنيو بالفرع',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => vm.setTabIndex(1),
                            child: const Text(
                              'كل الأصناف والإضافات',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: quickMenuItems.take(6).map((item) {
                          final busy = vm.isMenuItemBusy(item.id);
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: item.isAvailable
                                  ? RestaurantBrand.surfaceBg
                                  : RestaurantBrand.softCrimsonBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: item.isAvailable
                                    ? RestaurantBrand.cardBorder
                                    : RestaurantBrand.crimson.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    item.isAvailable
                                        ? item.nameAr
                                        : '${item.nameAr} (غير متاح)',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: item.isAvailable
                                          ? RestaurantBrand.ink
                                          : RestaurantBrand.crimson,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                P1AnimatedToggle(
                                  value: item.isAvailable,
                                  semanticLabel: 'إتاحة ${item.nameAr}',
                                  onChanged: busy
                                      ? null
                                      : (next) => vm.toggleItemAvailability(
                                            item: item,
                                            isAvailable: next,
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
              ],
            ],
          ),
        );

        if (!isTablet) {
          return masterColumn;
        }

        // Tablet / Windows Split-Pane Layout (>= 760dp)
        final activeDetail = vm.selectedOrder;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 11, child: masterColumn),
            Container(width: 1, color: RestaurantBrand.cardBorder),
            Expanded(
              flex: 10,
              child: Container(
                color: Colors.white,
                child: activeDetail == null
                    ? GuidedEmptyState(
                        icon: Icons.receipt_long_outlined,
                        titleAr: 'اختر طلبًا لعرض التفاصيل وسجل التدقيق',
                        subtitleAr:
                            'تظهر هنا الأصناف الكاملة والإضافات وملاحظات العميل وبون 80mm وسجل التوجيه.',
                        actionLabelAr: 'تحديث الآن',
                        onAction: () => vm.refreshAll(silent: false),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 115),
                        child: _buildOrderDetailPane(context, activeDetail),
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBranchTopControlStrip(
    BuildContext context,
    RestaurantViewModel vm,
    BranchModel branch,
  ) {
    final failedJob = vm.latestFailedPrintJob;
    final printerConfigured =
        vm.spooler.configuredIp.isNotEmpty || branch.printerIp.isNotEmpty;
    final isFull = branch.activeOrdersCount >= branch.maxActiveOrders;
    final loadBadgeAr = isFull
        ? 'السعة القصوى'
        : (branch.activeOrdersCount >= (branch.maxActiveOrders * 0.8)
            ? 'مزدحم'
            : 'طبيعي');

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        // 1. Kitchen Load & Capacity Card
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 210, maxWidth: 340),
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: RestaurantBrand.cardBorder),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'حمل المطبخ والسعة',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: RestaurantBrand.mutedInk,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      P1Formatters.toWesternDigits(
                        '${branch.activeOrdersCount} / ${branch.maxActiveOrders} طلب نشط',
                      ),
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isFull
                        ? RestaurantBrand.softCrimsonBg
                        : RestaurantBrand.softEmeraldBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    loadBadgeAr,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: isFull
                          ? RestaurantBrand.crimson
                          : RestaurantBrand.emerald,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // 2. Honest Printer Status / Alert & Reprint Card
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 240, maxWidth: 380),
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: failedJob != null
                  ? RestaurantBrand.softCrimsonBg
                  : Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: failedJob != null
                    ? RestaurantBrand.crimson
                    : RestaurantBrand.cardBorder,
                width: failedJob != null ? 1.5 : 1.0,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  failedJob != null
                      ? Icons.print_disabled_rounded
                      : Icons.print_rounded,
                  color: failedJob != null
                      ? RestaurantBrand.crimson
                      : RestaurantBrand.royalPurple,
                  size: 21,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'طابعة بونات المطبخ',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        failedJob != null
                            ? 'فشل الطباعة (${failedJob.receipt.orderNumber}) — تحقق من الطابعة'
                            : (printerConfigured
                                ? 'جاهزة للطباعة التلقائية 80mm'
                                : 'غير مضبوطة — اضبط IP من تبويب الطابعة'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: failedJob != null
                              ? RestaurantBrand.crimson
                              : RestaurantBrand.mutedInk,
                        ),
                      ),
                    ],
                  ),
                ),
                if (failedJob != null)
                  FilledButton(
                    onPressed: vm.spooler.isBusy
                        ? null
                        : () => vm.spooler.reprintJob(failedJob.id),
                    style: FilledButton.styleFrom(
                      backgroundColor: RestaurantBrand.crimson,
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text(
                      'إعادة الطباعة',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ),
              ],
            ),
          ),
        ),

        // 3. Operational Controls Card using iOS-style P1AnimatedToggle (NO Checkboxes!)
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 230, maxWidth: 360),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: RestaurantBrand.cardBorder),
            ),
            child: Wrap(
              spacing: 14,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                const Text(
                  'الفرع مفتوح',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(width: 8),
                P1AnimatedToggle(
                  value: branch.isOpen,
                  semanticLabel: 'الفرع مفتوح',
                  onChanged: vm.isSavingBranchSettings
                      ? null
                      : (next) => vm.updateBranchSettings(
                            branchId: branch.id,
                            isOpen: next,
                          ),
                ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                const Text(
                  'طباعة تلقائية',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(width: 8),
                P1AnimatedToggle(
                  value: vm.spooler.autoPrintOnAccept,
                  semanticLabel: 'طباعة تلقائية',
                  onChanged: vm.spooler.setAutoPrintOnAccept,
                ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFeedbackBanner({
    required String message,
    required bool isError,
    required VoidCallback onClose,
    Widget? trailingAction,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isError
            ? RestaurantBrand.softCrimsonBg
            : RestaurantBrand.softEmeraldBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isError ? RestaurantBrand.crimson : RestaurantBrand.emerald,
        ),
      ),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.check_circle_rounded,
            color: isError ? RestaurantBrand.crimson : RestaurantBrand.emerald,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color:
                    isError ? RestaurantBrand.crimson : RestaurantBrand.emerald,
              ),
            ),
          ),
          if (trailingAction != null) trailingAction,
          IconButton(
            onPressed: onClose,
            icon: const Icon(Icons.close_rounded, size: 18),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  Widget _buildOrderQueueCard(
    BuildContext context, {
    required OrderModel order,
    required bool selectedOnTablet,
    required VoidCallback onTap,
  }) {
    final vm = widget.viewModel;
    final busy = vm.isOrderBusy(order.id);
    final stColor = RestaurantBrand.statusColor(order.status);
    final isPending = order.status == OrderStatus.pendingAcceptance;
    final isReturning = order.status == OrderStatus.returningToBranch;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selectedOnTablet
                ? RestaurantBrand.royalPurple
                : isReturning
                    ? RestaurantBrand.crimson
                    : isPending
                        ? RestaurantBrand.goldOrange
                        : RestaurantBrand.cardBorder,
            width: selectedOnTablet || isPending || isReturning ? 1.8 : 1.1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  P1Formatters.toWesternDigits('#${order.orderNumber}'),
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: stColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        RestaurantBrand.statusIcon(order.status),
                        size: 14,
                        color: stColor,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        order.status.labelAr,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: stColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // Overdue / SLA Countdown Alert Strip for Pending Orders (matching Image 03)
            if (isPending) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: order.isOverdue
                      ? RestaurantBrand.softCrimsonBg
                      : RestaurantBrand.softAmberBg,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.hourglass_top_rounded,
                      size: 15,
                      color: order.isOverdue
                          ? RestaurantBrand.crimson
                          : RestaurantBrand.amber,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _formatSlaCountdown(order),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: order.isOverdue
                              ? RestaurantBrand.crimson
                              : RestaurantBrand.amber,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Transfer / Automatic Fallback Routing Notice
            if (order.routingReason.contains('تحويل') ||
                order.routingReason.contains('التحويل')) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: RestaurantBrand.softPurpleBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  order.routingReason,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: RestaurantBrand.royalPurple,
                  ),
                ),
              ),
            ],

            // Returning Failed Delivery Alert Banner
            if (isReturning) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: RestaurantBrand.softCrimsonBg,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'سبب فشل التسليم: ${order.failureReason.isNotEmpty ? order.failureReason : "غير محدد"}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w900,
                        color: RestaurantBrand.crimson,
                      ),
                    ),
                    if (order.failureNote.trim().isNotEmpty)
                      Text(
                        'ملاحظة المندوب: ${order.failureNote}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: RestaurantBrand.ink,
                        ),
                      ),
                    if (order.courierName != null)
                      Text(
                        'المندوب العائد بالطلب: ${order.courierName} (مقفول لحين تأكيد الاستلام)',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: RestaurantBrand.mutedInk,
                        ),
                      ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: RestaurantBrand.surfaceBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          order.customerName,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${order.deliveryArea} — ${order.deliveryStreet}',
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: RestaurantBrand.mutedInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text(
                        'COD',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: RestaurantBrand.mutedInk,
                        ),
                      ),
                      Text(
                        P1Formatters.formatMoneyFullPiasters(order.totalPiasters),
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w900,
                          color: RestaurantBrand.royalPurple,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // Full Dish Names + Selected Add-ons + Item Notes!
            ...order.items.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      P1Formatters.toWesternDigits(
                        '• ${item.qty}x ${item.nameAr} (${P1Formatters.formatMoneyFullPiasters(item.lineTotalPiasters)})',
                      ),
                      softWrap: true,
                      style: const TextStyle(
                        fontSize: 12.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (item.modsSummaryAr.isNotEmpty &&
                        item.modsSummaryAr != 'عادي' &&
                        item.modsSummaryAr != 'بدون إضافات')
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: 14),
                        child: Text(
                          'الإضافات: ${item.modsSummaryAr}',
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: RestaurantBrand.royalPurple,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    if (item.itemNote.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: 14),
                        child: Text(
                          'ملاحظة الصنف: ${item.itemNote}',
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: RestaurantBrand.amber,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (order.customerNote.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'ملاحظة العميل: ${order.customerNote}',
                  softWrap: true,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: RestaurantBrand.amber,
                  ),
                ),
              ),

            const SizedBox(height: 10),
            if (isPending)
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      key: ValueKey<String>('card_accept_${order.id}'),
                      onPressed: busy ? null : () => vm.acceptAndPrintOrder(order.id),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: RestaurantBrand.gold,
                        foregroundColor: RestaurantBrand.goldInk,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                      icon: const Icon(Icons.print_rounded, size: 17),
                      label: const Text(
                        'قبول وبدء التحضير',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ),
                  if (vm.branches.length > 1) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      key: ValueKey<String>('card_transfer_${order.id}'),
                      onPressed:
                          busy ? null : () => _showTransferDialog(context, order),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                      child: const Text(
                        'تحويل للفرع التالي',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ],
              )
            else if (order.status == OrderStatus.preparing)
              ElevatedButton.icon(
                key: ValueKey<String>('card_ready_${order.id}'),
                onPressed: busy ? null : () => vm.markOrderReady(order.id),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RestaurantBrand.royalPurple,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                icon: const Icon(Icons.check_rounded, size: 17),
                label: const Text(
                  'تعيين جاهز لاستلام الدليفري',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
              )
            else if (order.status == OrderStatus.ready)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: RestaurantBrand.softEmeraldBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: const Text(
                  '✓ بانتظار استلام المندوب من الكاونتر',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: RestaurantBrand.emerald,
                  ),
                ),
              )
            else if (isReturning)
              ElevatedButton.icon(
                key: ValueKey<String>('card_confirm_return_${order.id}'),
                onPressed: busy ? null : () => vm.confirmReturnedOrder(order.id),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RestaurantBrand.crimson,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                icon: const Icon(Icons.assignment_turned_in_rounded, size: 17),
                label: const Text(
                  'تأكيد استلام المرتجع وتحرير المندوب',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrderDetailPane(BuildContext context, OrderModel order) {
    final vm = widget.viewModel;
    final busy = vm.isOrderBusy(order.id);
    final stColor = RestaurantBrand.statusColor(order.status);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    P1Formatters.toWesternDigits('طلب رقم ${order.orderNumber}'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    P1Formatters.formatArabicMonthDate(order.createdAt),
                    style: const TextStyle(
                      fontSize: 12,
                      color: RestaurantBrand.mutedInk,
                    ),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: () {
                final receipt = ThermalReceiptPreviewDialog.buildFromOrder(
                  order,
                  printerIp: vm.spooler.configuredIp,
                  printerPort: vm.spooler.configuredPort,
                );
                ThermalReceiptPreviewDialog.show(
                  context,
                  receipt: receipt,
                  spooler: vm.spooler,
                  orderId: order.id,
                );
              },
              icon: const Icon(Icons.receipt_long_rounded, size: 18),
              label: const Text(
                'بون 80mm',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: stColor.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: stColor.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'الحالة الحالية: ${order.status.labelAr}',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: stColor,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'الفرع المنفذ: ${order.branchNameAr}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
              Text(
                'التوجيه: ${order.routingReason}',
                style: const TextStyle(
                  fontSize: 12,
                  color: RestaurantBrand.mutedInk,
                ),
              ),
              if (order.acceptedBy != null && order.acceptedBy!.isNotEmpty)
                Text(
                  'قَبِل الطلب: ${order.acceptedBy}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              if (order.failureReason.isNotEmpty)
                Text(
                  'سبب فشل التسليم: ${order.failureReason}${order.failureNote.isNotEmpty ? " (${order.failureNote})" : ""}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                    color: RestaurantBrand.crimson,
                  ),
                ),
              if (order.returnedConfirmedBy != null)
                Text(
                  'أكد استلام المرتجع: ${order.returnedConfirmedBy}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: RestaurantBrand.emerald,
                  ),
                ),
            ],
          ),
        ),
        if (order.pendingLocationChange?.isPending == true &&
            vm.canManageOrderLocation) ...[
          const SizedBox(height: 12),
          Container(
            key: ValueKey<String>('pending_location_change_${order.id}'),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: RestaurantBrand.softGoldBg,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: RestaurantBrand.goldOrange),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.edit_location_alt_rounded,
                        color: RestaurantBrand.royalPurple),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'العميل طلب تعديل موقع التسليم — محتاج قرار الفرع',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  order.pendingLocationChange!.addressSummaryAr,
                  softWrap: true,
                  style: const TextStyle(fontSize: 12.5, height: 1.4),
                ),
                Text(
                  P1Formatters.toWesternDigits(
                    'الدبوس الجديد: ${formatGeoPointAr(order.pendingLocationChange!.point)}'
                    '${order.pendingLocationChange!.feeDifferencePiasters > 0 ? ' · فرق رسوم إضافي: ${P1Formatters.formatMoneyFullPiasters(order.pendingLocationChange!.feeDifferencePiasters)}' : ' · بدون فرق رسوم'}',
                  ),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      key: ValueKey<String>(
                          'approve_location_change_btn_${order.id}'),
                      onPressed: busy
                          ? null
                          : () => vm.decideOrderLocationChange(
                                orderId: order.id,
                                approve: true,
                              ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: RestaurantBrand.emerald,
                        foregroundColor: Colors.white,
                        elevation: 0,
                      ),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text('موافقة على الموقع الجديد',
                          style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                    OutlinedButton.icon(
                      key: ValueKey<String>(
                          'reject_location_change_btn_${order.id}'),
                      onPressed: busy
                          ? null
                          : () async {
                              final reason = await _askReasonDialog(
                                context,
                                titleAr: 'رفض تعديل موقع التسليم',
                                hintAr: 'سبب الرفض (هيوصل للعميل)',
                                confirmLabelAr: 'رفض التعديل',
                              );
                              if (reason == null || !context.mounted) return;
                              await vm.decideOrderLocationChange(
                                orderId: order.id,
                                approve: false,
                                reason: reason,
                              );
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: RestaurantBrand.crimson,
                        side: const BorderSide(
                            color: RestaurantBrand.crimson, width: 1.4),
                      ),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: const Text('رفض',
                          style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                    TextButton.icon(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (dialogCtx) => Directionality(
                          textDirection: TextDirection.rtl,
                          child: AlertDialog(
                            backgroundColor: Colors.white,
                            content: SizedBox(
                              width: 420,
                              child: QadoraLocationMapView(
                                point: order.pendingLocationChange!.point,
                                titleAr: 'موقع التسليم المطلوب',
                                subtitleAr: order
                                    .pendingLocationChange!.addressSummaryAr,
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dialogCtx),
                                child: const Text('إغلاق'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.map_rounded, size: 18),
                      label: const Text('عرض الدبوس على الخريطة'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),

        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (order.status == OrderStatus.outForDelivery &&
                vm.canManageOrderLocation)
              OutlinedButton.icon(
                key: ValueKey<String>('geofence_override_btn_${order.id}'),
                onPressed: busy
                    ? null
                    : () async {
                        final input = await _askPinAndReasonDialog(context);
                        if (input == null || !context.mounted) return;
                        await vm.overrideDeliveryGeofence(
                          orderId: order.id,
                          reason: input.reason,
                          pin: input.pin,
                        );
                      },
                style: OutlinedButton.styleFrom(
                  foregroundColor: RestaurantBrand.royalPurple,
                  side: const BorderSide(
                      color: RestaurantBrand.royalPurple, width: 1.4),
                ),
                icon: const Icon(Icons.verified_user_rounded, size: 18),
                label: const Text(
                  'إتمام التسليم بتجاوز حد المسافة',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            if (order.status == OrderStatus.pendingAcceptance)
              ElevatedButton.icon(
                onPressed: busy ? null : () => vm.acceptAndPrintOrder(order.id),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RestaurantBrand.gold,
                  foregroundColor: RestaurantBrand.goldInk,
                  elevation: 0,
                ),
                icon: const Icon(Icons.print_rounded),
                label: const Text(
                  'قبول الطلب وطباعة البون',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            if (order.status == OrderStatus.preparing)
              ElevatedButton.icon(
                onPressed: busy ? null : () => vm.markOrderReady(order.id),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RestaurantBrand.royalPurple,
                  foregroundColor: Colors.white,
                  elevation: 0,
                ),
                icon: const Icon(Icons.inventory_2_rounded),
                label: const Text(
                  'تعيين الطلب جاهزًا للدليفري',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            if (order.status == OrderStatus.returningToBranch)
              ElevatedButton.icon(
                onPressed: busy ? null : () => vm.confirmReturnedOrder(order.id),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RestaurantBrand.crimson,
                  foregroundColor: Colors.white,
                  elevation: 0,
                ),
                icon: const Icon(Icons.assignment_turned_in_rounded),
                label: const Text(
                  'تأكيد استلام المرتجع وتحرير المندوب',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            if ((order.status == OrderStatus.pendingAcceptance ||
                    order.status == OrderStatus.preparing) &&
                vm.branches.length > 1)
              OutlinedButton.icon(
                onPressed:
                    busy ? null : () => _showTransferDialog(context, order),
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text(
                  'تحويل لفرع آخر',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),

        const Text(
          'بيانات العميل والتوصيل',
          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: RestaurantBrand.surfaceBg,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                order.customerName,
                softWrap: true,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
              ),
              if (order.customerPhone != null && order.customerPhone!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Text(
                        P1Formatters.toWesternDigits(order.customerPhone!),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () =>
                            ExternalLauncher.dialPhone(order.customerPhone!),
                        icon: const Icon(Icons.call_rounded, size: 16),
                        label: const Text('اتصال'),
                      ),
                    ],
                  ),
                ),
              Text(
                '${order.deliveryLabel} — ${order.deliveryArea}، ${order.deliveryStreet}',
                softWrap: true,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: RestaurantBrand.mutedInk,
                ),
              ),
              if (order.deliveryLandmark.trim().isNotEmpty)
                Text(
                  'علامة مميزة: ${order.deliveryLandmark}',
                  softWrap: true,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: RestaurantBrand.royalPurple,
                  ),
                ),
              if (order.customerNote.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'ملاحظة العميل: ${order.customerNote}',
                  softWrap: true,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: RestaurantBrand.amber,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        const Text(
          'الأصناف والإضافات والأسعار المثبتة وقت الطلب',
          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        ...order.items.map(
          (item) => Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: RestaurantBrand.cardBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        P1Formatters.toWesternDigits(
                          '${item.qty} × ${item.nameAr}',
                        ),
                        softWrap: true,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                      if (item.modsSummaryAr.isNotEmpty)
                        Text(
                          item.modsSummaryAr,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 12,
                            color: RestaurantBrand.royalPurple,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      if (item.itemNote.trim().isNotEmpty)
                        Text(
                          'ملاحظة الصنف: ${item.itemNote}',
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 12,
                            color: RestaurantBrand.amber,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  P1Formatters.formatMoneyFullPiasters(item.lineTotalPiasters),
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        _moneyDetailRow('المجموع الفرعي', order.subtotalPiasters),
        if (order.discountPiasters > 0)
          _moneyDetailRow(
            'الخصم (${order.voucherCode ?? "كوبون"})',
            -order.discountPiasters,
          ),
        _moneyDetailRow('رسوم التوصيل', order.deliveryFeePiasters),
        const Divider(height: 16),
        _moneyDetailRow(
          'الإجمالي الكامل (نقدًا عند الاستلام COD)',
          order.totalPiasters,
          bold: true,
        ),

        if (order.auditLogs.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Text(
            'سجل التدقيق الكامل (Audit Trail)',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          ...order.auditLogs.map(
            (log) => Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: RestaurantBrand.surfaceBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${RestaurantBrand.auditActionLabelAr(log.action)} · ${RestaurantBrand.actorRoleLabelAr(log.actorRole)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Text(
                        P1Formatters.formatArabicMonthDate(log.createdAt),
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: RestaurantBrand.mutedInk,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    log.reason,
                    softWrap: true,
                    style: const TextStyle(
                      fontSize: 12,
                      color: RestaurantBrand.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _moneyDetailRow(String label, int piasters, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: bold ? 14 : 12.5,
                fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
                color: bold ? RestaurantBrand.ink : RestaurantBrand.mutedInk,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              P1Formatters.formatMoneyFullPiasters(
                piasters,
                alwaysShowCents: bold,
              ),
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: bold ? 15 : 13,
                fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
