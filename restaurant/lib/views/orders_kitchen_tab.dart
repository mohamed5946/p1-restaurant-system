import 'dart:async';
import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/restaurant_theme.dart';
import '../view_models/restaurant_view_model.dart';
import 'widgets/thermal_receipt_preview_dialog.dart';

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
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final diffSec = ((order.acceptDeadlineAt - nowMs) / 1000).floor();
    if (order.isOverdue || diffSec <= 0) {
      final lateSec = diffSec.abs();
      final mins = lateSec ~/ 60;
      final secs = (lateSec % 60).toString().padLeft(2, '0');
      return P1Formatters.toWesternDigits('متأخر منذ $mins:$secs');
    }
    final mins = diffSec ~/ 60;
    final secs = (diffSec % 60).toString().padLeft(2, '0');
    return P1Formatters.toWesternDigits('متبقي $mins:$secs للقبول');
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
              P1Formatters.toWesternDigits('تحويل الطلب ${order.orderNumber} لفرع آخر'),
              style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'سيتم نقل الطلب فورًا وإرسال إشعار تلقائي للعميل باسم الفرع الجديد والزمن المتوقع المحدث.',
                    style: TextStyle(fontSize: 12.5, color: RestaurantBrand.mutedInk, height: 1.4),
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
                          color: selected ? RestaurantBrand.softLimeBg : Colors.white,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: selected ? RestaurantBrand.forest : RestaurantBrand.cardBorder,
                            width: selected ? 1.8 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              selected ? Icons.radio_button_checked : Icons.radio_button_off,
                              color: selected ? RestaurantBrand.forest : RestaurantBrand.mutedInk,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    b.nameAr,
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                  ),
                                  Text(
                                    P1Formatters.toWesternDigits(
                                      'الحمل الحالي: ${b.activeOrdersCount}/${b.maxActiveOrders}',
                                    ),
                                    style: const TextStyle(fontSize: 11.5, color: RestaurantBrand.mutedInk),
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
                  backgroundColor: RestaurantBrand.lime,
                  foregroundColor: RestaurantBrand.deepOlive,
                  elevation: 0,
                ),
                child: const Text(
                  'تأكيد التحويل وإشعار العميل',
                  style: TextStyle(fontWeight: FontWeight.w800),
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
          initialChildSize: 0.84,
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
    final pendingList = vm.unacceptedOrders;
    final list = vm.filteredOrders;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isTablet = constraints.maxWidth >= 720;

        final masterColumn = RefreshIndicator(
          color: RestaurantBrand.forest,
          onRefresh: () => vm.refreshAll(silent: false),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 110),
            children: [
              // Status Feedback Banners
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
                            'معاينة الإيصال',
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
                      ...vm.branches.map((b) => Padding(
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
                          )),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],

              // Instant Unaccepted Orders Alert Panel
              if (pendingList.isNotEmpty) ...[
                _buildUnacceptedAlertPanel(context, pendingList),
                const SizedBox(height: 12),
              ],

              // Status Filter Chips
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
                  titleAr: 'لا توجد طلبات في هذا التبويب حاليًا',
                  subtitleAr:
                      'بمجرد إرسال العميل للطلب سيظهر هنا فورًا مع جرس التنبيه والطباعة الحرارية التلقائية.',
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
            ],
          ),
        );

        if (!isTablet) {
          return masterColumn;
        }

        // Tablet Split-Pane Layout (>= 720dp)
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
                            'تظهر هنا الأصناف الكاملة وملاحظات العميل وإيصال 80mm وسجل توجيه الفرع.',
                        actionLabelAr: 'تحديث الآن',
                        onAction: () => vm.refreshAll(silent: false),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 110),
                        child: _buildOrderDetailPane(context, activeDetail),
                      ),
              ),
            ),
          ],
        );
      },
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
        color: isError ? RestaurantBrand.softCrimsonBg : RestaurantBrand.softEmeraldBg,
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
                fontWeight: FontWeight.w700,
                color: isError ? RestaurantBrand.crimson : RestaurantBrand.emerald,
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

  Widget _buildUnacceptedAlertPanel(BuildContext context, List<OrderModel> pending) {
    final anyOverdue = pending.any((o) => o.isOverdue);
    final borderColor = anyOverdue ? RestaurantBrand.crimson : RestaurantBrand.amber;
    final bgColor = anyOverdue ? RestaurantBrand.softCrimsonBg : RestaurantBrand.softAmberBg;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: borderColor, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  P1Formatters.toWesternDigits(
                    anyOverdue
                        ? 'تنبيه فوري: طلبات غير مقبولة تجاوزت المهلة (${pending.length})'
                        : 'طلبات جديدة بانتظار قبول الفرع الآن (${pending.length})',
                  ),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: borderColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...pending.take(3).map((ord) {
            final busy = widget.viewModel.isOrderBusy(ord.id);
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        ord.orderNumber,
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ord.customerName,
                          softWrap: true,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                      Text(
                        _formatSlaCountdown(ord),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: borderColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${ord.branchNameAr} · ${P1Formatters.formatMoneyCompactPiasters(ord.totalPiasters)}',
                    style: const TextStyle(fontSize: 12, color: RestaurantBrand.mutedInk),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          key: ValueKey<String>('alert_accept_${ord.id}'),
                          onPressed: busy
                              ? null
                              : () => widget.viewModel.acceptAndPrintOrder(ord.id),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: RestaurantBrand.lime,
                            foregroundColor: RestaurantBrand.deepOlive,
                            elevation: 0,
                            shape: const StadiumBorder(),
                          ),
                          icon: const Icon(Icons.print_rounded, size: 17),
                          label: const Text(
                            'قبول وطباعة',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        key: ValueKey<String>('alert_transfer_${ord.id}'),
                        onPressed: busy ? null : () => _showTransferDialog(context, ord),
                        icon: const Icon(Icons.swap_horiz_rounded, size: 17),
                        label: const Text(
                          'تحويل لفرع',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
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

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selectedOnTablet
                ? RestaurantBrand.forest
                : (order.isOverdue ? RestaurantBrand.crimson : RestaurantBrand.cardBorder),
            width: selectedOnTablet || order.isOverdue ? 1.8 : 1.1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: stColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(RestaurantBrand.statusIcon(order.status), size: 14, color: stColor),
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
                const Spacer(),
                Text(
                  order.orderNumber,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Full customer name NEVER truncated
            Text(
              order.customerName,
              softWrap: true,
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 3),
            Text(
              '${order.branchNameAr} · ${order.deliveryArea}، ${order.deliveryStreet}',
              softWrap: true,
              style: const TextStyle(fontSize: 12, color: RestaurantBrand.mutedInk),
            ),
            const SizedBox(height: 8),
            // Dish summary — dish names NEVER truncated
            ...order.items.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  P1Formatters.toWesternDigits('${item.qty} × ${item.nameAr}'),
                  softWrap: true,
                  style: const TextStyle(fontSize: 12.8, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const Divider(height: 18),
            Row(
              children: [
                Text(
                  P1Formatters.formatMoneyCompactPiasters(order.totalPiasters),
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w900,
                    color: RestaurantBrand.olive,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  P1Formatters.formatArabicMonthDate(order.createdAt),
                  style: const TextStyle(fontSize: 11, color: RestaurantBrand.mutedInk),
                ),
                const Spacer(),
                if (order.status == OrderStatus.pendingAcceptance)
                  ElevatedButton.icon(
                    key: ValueKey<String>('card_accept_${order.id}'),
                    onPressed: busy ? null : () => vm.acceptAndPrintOrder(order.id),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RestaurantBrand.lime,
                      foregroundColor: RestaurantBrand.deepOlive,
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.print_rounded, size: 16),
                    label: const Text(
                      'قبول وطباعة',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                    ),
                  )
                else if (order.status == OrderStatus.preparing)
                  ElevatedButton.icon(
                    key: ValueKey<String>('card_ready_${order.id}'),
                    onPressed: busy ? null : () => vm.markOrderReady(order.id),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RestaurantBrand.forest,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.check_rounded, size: 16),
                    label: const Text(
                      'جاهز للدليفري',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                    ),
                  ),
              ],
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
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                  Text(
                    P1Formatters.formatArabicMonthDate(order.createdAt),
                    style: const TextStyle(fontSize: 12, color: RestaurantBrand.mutedInk),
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
                'إيصال 80mm',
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
                style: TextStyle(fontWeight: FontWeight.w800, color: stColor, fontSize: 13.5),
              ),
              const SizedBox(height: 4),
              Text(
                'الفرع المنفذ: ${order.branchNameAr}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              ),
              Text(
                'سبب التوجيه من السيرفر: ${order.routingReason}',
                style: const TextStyle(fontSize: 12, color: RestaurantBrand.mutedInk),
              ),
              if (order.acceptedBy != null && order.acceptedBy!.isNotEmpty)
                Text(
                  'قَبِل الطلب: ${order.acceptedBy}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Action Bar
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (order.status == OrderStatus.pendingAcceptance)
              ElevatedButton.icon(
                onPressed: busy ? null : () => vm.acceptAndPrintOrder(order.id),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RestaurantBrand.lime,
                  foregroundColor: RestaurantBrand.deepOlive,
                  elevation: 0,
                ),
                icon: const Icon(Icons.print_rounded),
                label: const Text(
                  'قبول الطلب وطباعة الإيصال',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            if (order.status == OrderStatus.preparing)
              ElevatedButton.icon(
                onPressed: busy ? null : () => vm.markOrderReady(order.id),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RestaurantBrand.forest,
                  foregroundColor: Colors.white,
                  elevation: 0,
                ),
                icon: const Icon(Icons.inventory_2_rounded),
                label: const Text(
                  'تعيين الطلب جاهزًا للدليفري',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            if (order.status == OrderStatus.pendingAcceptance ||
                order.status == OrderStatus.preparing)
              OutlinedButton.icon(
                onPressed: busy ? null : () => _showTransferDialog(context, order),
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text(
                  'تحويل لفرع آخر',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),

        // Customer & Delivery Info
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
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => ExternalLauncher.dialPhone(order.customerPhone!),
                        icon: const Icon(Icons.call_rounded, size: 16),
                        label: const Text('اتصال'),
                      ),
                    ],
                  ),
                ),
              Text(
                '${order.deliveryLabel} — ${order.deliveryArea}، ${order.deliveryStreet}',
                softWrap: true,
                style: const TextStyle(fontSize: 12.5, color: RestaurantBrand.mutedInk),
              ),
              if (order.customerNote.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'ملاحظة للمطبخ: ${order.customerNote}',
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

        // Exact Order Items & Full Money Breakdown
        const Text(
          'الأصناف والتفاصيل المالية الدقيقة',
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
                        P1Formatters.toWesternDigits('${item.qty} × ${item.nameAr}'),
                        softWrap: true,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                      ),
                      if (item.modsSummaryAr.isNotEmpty)
                        Text(
                          item.modsSummaryAr,
                          softWrap: true,
                          style: const TextStyle(fontSize: 12, color: RestaurantBrand.mutedInk),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  P1Formatters.formatMoneyFullPiasters(item.lineTotalPiasters),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        _moneyDetailRow('المجموع الفرعي', order.subtotalPiasters),
        if (order.discountPiasters > 0)
          _moneyDetailRow('الخصم (${order.voucherCode ?? "كوبون"})', -order.discountPiasters),
        _moneyDetailRow('رسوم التوصيل', order.deliveryFeePiasters),
        const Divider(height: 16),
        _moneyDetailRow('الإجمالي الكامل (نقدي عند الاستلام)', order.totalPiasters, bold: true),

        // Audit Trail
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
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                        ),
                      ),
                      Text(
                        P1Formatters.formatArabicMonthDate(log.createdAt),
                        style: const TextStyle(fontSize: 10.5, color: RestaurantBrand.mutedInk),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    log.reason,
                    softWrap: true,
                    style: const TextStyle(fontSize: 12, color: RestaurantBrand.ink),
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
          Text(
            label,
            style: TextStyle(
              fontSize: bold ? 14 : 12.5,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
              color: bold ? RestaurantBrand.ink : RestaurantBrand.mutedInk,
            ),
          ),
          Text(
            P1Formatters.formatMoneyFullPiasters(piasters, alwaysShowCents: bold),
            style: TextStyle(
              fontSize: bold ? 15 : 13,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
