import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';
import 'customer_notifications_sheet.dart';
import 'order_location_edit_sheet.dart';

class _TrackingStageMeta {
  final int number;
  final String titleAr;
  final String subtitleAr;

  const _TrackingStageMeta({
    required this.number,
    required this.titleAr,
    required this.subtitleAr,
  });
}

const List<_TrackingStageMeta> _fiveStages = <_TrackingStageMeta>[
  _TrackingStageMeta(
    number: 1,
    titleAr: 'في انتظار قبول الفرع',
    subtitleAr: 'تم استلام طلبك على السيرفر وبانتظار تأكيد المطبخ',
  ),
  _TrackingStageMeta(
    number: 2,
    titleAr: 'جارٍ التحضير',
    subtitleAr: 'الفرع قبل الطلب وطبع الإيصال ويجهز الأصناف الآن',
  ),
  _TrackingStageMeta(
    number: 3,
    titleAr: 'جاهز لاستلام الدليفري',
    subtitleAr: 'اكتمل التحضير وبانتظار استلام أقرب مندوب مستعد',
  ),
  _TrackingStageMeta(
    number: 4,
    titleAr: 'خرج للتوصيل',
    subtitleAr: 'المندوب استلم الطلب وفي طريقه إلى عنوانك',
  ),
  _TrackingStageMeta(
    number: 5,
    titleAr: 'تم التسليم',
    subtitleAr: 'تم التحقق من كود الـ 4 أرقام وتسليم الطلب بنجاح',
  ),
];

/// Qadora Customer Order Tracking screen structured after `04-customer-tracking.png`
/// in Royal Purple & Gold:
/// - 5 named stages with green `✓` checkmarks on completed stages, numbered active stage
///   with `الحالة الآن` pill, calm upcoming stages, and non-success display for cancelled/failed
/// - Cancel Order button visible ONLY while `pending_acceptance`
/// - Dark-purple 4-box Delivery PIN & COD card (customer-only)
/// - Courier name & call button visible ONLY during `out_for_delivery`
/// - Immutable Snapshot Invoice card (`لا تتأثر بتعديل المنيو`) with all items, add-ons, and notes
class OrdersTab extends StatelessWidget {
  final VoidCallback onBrowseMenu;

  const OrdersTab({
    super.key,
    required this.onBrowseMenu,
  });

  /// Returns active stage index `0..4` (`5` when `delivered` so all 5 get green checkmarks),
  /// `-1` for `cancelled`, and `-2` for failed delivery (`returningToBranch` / `returnedToBranch`).
  int _timelineStageState(OrderStatus status) {
    switch (status) {
      case OrderStatus.pendingAcceptance:
        return 0;
      case OrderStatus.preparing:
        return 1;
      case OrderStatus.ready:
        return 2;
      case OrderStatus.outForDelivery:
        return 3;
      case OrderStatus.delivered:
        return 5;
      case OrderStatus.cancelled:
        return -1;
      case OrderStatus.returningToBranch:
      case OrderStatus.returnedToBranch:
        return -2;
    }
  }

  Future<void> _confirmCancelOrder(
    BuildContext context,
    CustomerViewModel vm,
    OrderModel ord,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: const Text(
            'تأكيد إلغاء الطلب قبل القبول',
            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
          ),
          content: Text(
            P1Formatters.toWesternDigits(
              'هل تريد إلغاء الطلب #${ord.orderNumber}؟\nالإلغاء متاح فقط طالما لم يقبل الفرع الطلب بعد، وسيُسترجع الكوبون تلقائيًا إن وجد.',
            ),
            style: const TextStyle(
              fontSize: 13,
              color: FoodieColors.textSecondary,
              height: 1.45,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('تراجع'),
            ),
            ElevatedButton(
              key: const ValueKey<String>('confirm_cancel_dialog_btn'),
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: FoodieColors.danger,
                foregroundColor: Colors.white,
                elevation: 0,
              ),
              child: const Text(
                'نعم، إلغاء الطلب',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !context.mounted) return;

    try {
      await vm.cancelOrderBeforeAccept(ord.id);
      if (context.mounted) {
        showFoodieToast(
          context,
          title: 'تم إلغاء الطلب #${ord.orderNumber}',
          subtitle: ord.voucherCode != null && ord.voucherCode!.isNotEmpty
              ? 'تم استرجاع الكوبون ${ord.voucherCode} لحسابك'
              : 'تم إخفاء الطلب من قائمة الفرع',
          icon: Icons.cancel_outlined,
        );
      }
    } on ApiException catch (e) {
      if (context.mounted) {
        showFoodieToast(
          context,
          title: 'تعذر إلغاء الطلب',
          subtitle: e.messageAr,
          icon: Icons.error_outline_rounded,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = CustomerViewModelScope.of(context);
    final orders = vm.orders;

    return Scaffold(
      backgroundColor: FoodieColors.bg,
      body: Column(
        children: [
          // Qadora Purple Header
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
            child: Row(
              children: [
                const QadoraBrandMark(size: 36),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'متابعة طلبك',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        'قدورة · مراحل التنفيذ الخمسة وكود التسليم',
                        style: TextStyle(
                          color: Color(0xFFDCD3EE),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey<String>('orders_notifications_bell_btn'),
                  tooltip: 'الإشعارات',
                  onPressed: () => showCustomerNotificationsSheet(context, vm),
                  icon: Badge(
                    backgroundColor: FoodieColors.gold,
                    textColor: FoodieColors.goldInk,
                    isLabelVisible: vm.unreadNotificationsCount > 0,
                    label: Text(
                      P1Formatters.toWesternDigits(
                        '${vm.unreadNotificationsCount}',
                      ),
                    ),
                    child: const Icon(
                      Icons.notifications_outlined,
                      color: Colors.white,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'تحديث',
                  onPressed: vm.loadingOrders
                      ? null
                      : () => vm.refreshOrdersAndNotifications(silent: false),
                  icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                ),
              ],
            ),
          ),

          Expanded(
            child: orders.isEmpty
                ? GuidedEmptyState(
                    icon: Icons.receipt_long_outlined,
                    titleAr: 'لا توجد طلبات مسجلة بعد',
                    subtitleAr:
                        'اطلب من منيو قدورة الآن وتابع مراحل التحضير الخمسة واسم المندوب وكود التسليم من هنا.',
                    actionLabelAr: 'ابدأ طلبك الأول',
                    onAction: onBrowseMenu,
                  )
                : RefreshIndicator(
                    color: FoodieColors.royalPurple,
                    onRefresh: () =>
                        vm.refreshOrdersAndNotifications(silent: false),
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 118),
                      itemCount: orders.length,
                      itemBuilder: (context, idx) {
                        final ord = orders[idx];
                        return FirstEntryStaggerItem(
                          itemKey: 'cust_ord_${ord.id}',
                          index: idx,
                          registry: vm.ordersStaggerRegistry,
                          child: _OrderTrackingCard(
                            order: ord,
                            stageState: _timelineStageState(ord.status),
                            cancelling: vm.cancellingOrder,
                            onCancelTap: () =>
                                _confirmCancelOrder(context, vm, ord),
                            onEditLocationTap: () =>
                                showOrderLocationEditSheet(context, vm, ord),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _OrderTrackingCard extends StatelessWidget {
  final OrderModel order;
  final int stageState;
  final bool cancelling;
  final VoidCallback onCancelTap;
  final VoidCallback onEditLocationTap;

  const _OrderTrackingCard({
    required this.order,
    required this.stageState,
    required this.cancelling,
    required this.onCancelTap,
    required this.onEditLocationTap,
  });

  @override
  Widget build(BuildContext context) {
    final isCancelled = order.status == OrderStatus.cancelled;
    final isFailedReturn =
        order.status == OrderStatus.returningToBranch ||
        order.status == OrderStatus.returnedToBranch;
    final isDelivered = order.status == OrderStatus.delivered;
    final showPinCard =
        !isCancelled &&
        !isFailedReturn &&
        !isDelivered &&
        order.deliveryPin != null &&
        order.deliveryPin!.trim().isNotEmpty;

    final pinDigits = P1Formatters.toWesternDigits(
      order.deliveryPin ?? '',
    ).trim().split('');

    final Color statusBg;
    final Color statusFg;
    if (isCancelled || isFailedReturn) {
      statusBg = FoodieColors.dangerSoft;
      statusFg = FoodieColors.danger;
    } else if (isDelivered) {
      statusBg = FoodieColors.emeraldSoft;
      statusFg = FoodieColors.emerald;
    } else {
      statusBg = FoodieColors.goldSoft;
      statusFg = FoodieColors.goldInk;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: (!isCancelled && !isDelivered && !isFailedReturn)
              ? FoodieColors.royalPurple.withValues(alpha: 0.45)
              : FoodieColors.border,
          width: (!isCancelled && !isDelivered && !isFailedReturn) ? 1.6 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: FoodieColors.royalPurple.withValues(alpha: 0.04),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Order Number + Status Badge
          Row(
            children: [
              Text(
                P1Formatters.toWesternDigits('#${order.orderNumber}'),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: FoodieColors.royalPurple,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  order.status.labelAr,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    color: statusFg,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            'الفرع المنفذ: ${order.branchNameAr}',
            softWrap: true,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            P1Formatters.toWesternDigits(
              '${P1Formatters.formatArabicMonthDate(order.createdAt)} · الزمن المقدر ${QadoraLayout.formatEtaAr(order.etaMinutes)}',
            ),
            style: const TextStyle(
              fontSize: 11.5,
              color: FoodieColors.textSecondary,
            ),
          ),

          // Alert banner if Cancelled or Delivery Failed (NEVER shown as completed success!)
          if (isCancelled) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: FoodieColors.dangerSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: FoodieColors.danger.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.cancel_rounded,
                    color: FoodieColors.danger,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      order.cancelReason.isNotEmpty
                          ? 'تم إلغاء الطلب: ${order.cancelReason}'
                          : 'تم إلغاء الطلب قبل قبول الفرع.',
                      style: const TextStyle(
                        color: FoodieColors.danger,
                        fontSize: 12.2,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (isFailedReturn) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: FoodieColors.dangerSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: FoodieColors.danger.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.assignment_return_rounded,
                    color: FoodieColors.danger,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      order.failureReason.isNotEmpty
                          ? 'تعذر التسليم وإرجاع الطلب للفرع — السبب: ${order.failureReason}'
                          : 'تعذر التسليم والطلب في إجراءات المرتجع للفرع.',
                      style: const TextStyle(
                        color: FoodieColors.danger,
                        fontSize: 12.2,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 2. 5-Stage Named Vertical Timeline
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: FoodieColors.bg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: FoodieColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'مراحل تنفيذ الطلب',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    color: FoodieColors.text,
                  ),
                ),
                const SizedBox(height: 10),
                ...List<Widget>.generate(_fiveStages.length, (i) {
                  final stage = _fiveStages[i];
                  final isLast = i == _fiveStages.length - 1;

                  // Determine visual state of each of the 5 stages:
                  // - completed: green circle + checkmark ✓
                  // - current: gold circle + Western digit 1..5 + "الحالة الآن" pill
                  // - halted (cancelled at stage 0, or failed delivery at stage 3): danger circle + icon
                  // - upcoming: calm gray circle + Western digit 1..5
                  bool isCompleted = false;
                  bool isCurrent = false;
                  bool isHaltedHere = false;

                  if (stageState >= 0) {
                    isCompleted = i < stageState;
                    isCurrent = i == stageState;
                  } else if (stageState == -1) {
                    // Cancelled before branch acceptance -> halted at Stage 1, ZERO checkmarks
                    isHaltedHere = i == 0;
                  } else if (stageState == -2) {
                    // Failed delivery during stage 4 -> stages 0..2 happened prior to return, stage 3 halted, stage 4 NOT completed
                    isCompleted = i < 3;
                    isHaltedHere = i == 3;
                  }

                  final Color circleBg;
                  final Color circleBorder;
                  final Widget circleChild;

                  if (isCompleted) {
                    circleBg = FoodieColors.emerald;
                    circleBorder = FoodieColors.emerald;
                    circleChild = const Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: Colors.white,
                    );
                  } else if (isCurrent) {
                    circleBg = FoodieColors.gold;
                    circleBorder = FoodieColors.goldOrange;
                    circleChild = Text(
                      P1Formatters.toWesternDigits('${stage.number}'),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w900,
                        color: FoodieColors.goldInk,
                      ),
                    );
                  } else if (isHaltedHere) {
                    circleBg = FoodieColors.dangerSoft;
                    circleBorder = FoodieColors.danger;
                    circleChild = const Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: FoodieColors.danger,
                    );
                  } else {
                    circleBg = Colors.white;
                    circleBorder = const Color(0xFFD2CCE0);
                    circleChild = Text(
                      P1Formatters.toWesternDigits('${stage.number}'),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: FoodieColors.textMuted,
                      ),
                    );
                  }

                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Column(
                          children: [
                            Container(
                              key: ValueKey<String>(
                                'order_${order.id}_stage_${stage.number}_${isCompleted ? "done" : (isCurrent ? "active" : (isHaltedHere ? "halted" : "pending"))}',
                              ),
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: circleBg,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: circleBorder,
                                  width: 1.8,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: circleChild,
                            ),
                            if (!isLast)
                              Expanded(
                                child: Container(
                                  width: 2,
                                  margin: const EdgeInsets.symmetric(
                                    vertical: 3,
                                  ),
                                  color: isCompleted
                                      ? FoodieColors.emerald
                                      : FoodieColors.border,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(bottom: isLast ? 0 : 11),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        stage.titleAr,
                                        style: TextStyle(
                                          fontSize: 13.2,
                                          fontWeight: (isCompleted || isCurrent)
                                              ? FontWeight.w900
                                              : FontWeight.w600,
                                          color: (isCompleted || isCurrent)
                                              ? FoodieColors.text
                                              : (isHaltedHere
                                                    ? FoodieColors.danger
                                                    : FoodieColors.textMuted),
                                        ),
                                      ),
                                    ),
                                    if (isCurrent)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: FoodieColors.gold,
                                          borderRadius: BorderRadius.circular(
                                            99,
                                          ),
                                        ),
                                        child: const Text(
                                          'الحالة الآن',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                            color: FoodieColors.goldInk,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                if (isCurrent || isHaltedHere)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      isHaltedHere
                                          ? (isCancelled
                                                ? 'توقف الطلب عند هذه المرحلة بسبب الإلغاء'
                                                : 'تعذر تسليم الطلب وعاد للفرع')
                                          : stage.subtitleAr,
                                      style: TextStyle(
                                        fontSize: 11.2,
                                        color: isHaltedHere
                                            ? FoodieColors.danger
                                            : FoodieColors.textSecondary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),

          // 3. Cancel Order Button — ONLY BEFORE BRANCH ACCEPTANCE!
          if (order.status == OrderStatus.pendingAcceptance) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: ValueKey<String>('cancel_order_btn_${order.id}'),
              onPressed: cancelling ? null : onCancelTap,
              style: OutlinedButton.styleFrom(
                foregroundColor: FoodieColors.danger,
                backgroundColor: FoodieColors.dangerSoft,
                side: const BorderSide(color: FoodieColors.danger, width: 1.4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(vertical: 11),
              ),
              icon: const Icon(Icons.cancel_outlined, size: 18),
              label: const Text(
                'إلغاء الطلب (متاح قبل قبول الفرع فقط)',
                style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900),
              ),
            ),
          ],

          // 3b. Delivery-pin edit (active orders) + approval state
          if (order.pendingLocationChange != null) ...[
            const SizedBox(height: 12),
            Container(
              key: ValueKey<String>('location_change_state_${order.id}'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: order.pendingLocationChange!.isPending
                    ? FoodieColors.warnSoft
                    : (order.pendingLocationChange!.status ==
                            LocationChangeStatus.rejected
                        ? FoodieColors.dangerSoft
                        : FoodieColors.emeraldSoft),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(
                    order.pendingLocationChange!.isPending
                        ? Icons.hourglass_top_rounded
                        : (order.pendingLocationChange!.status ==
                                LocationChangeStatus.rejected
                            ? Icons.location_off_rounded
                            : Icons.location_on_rounded),
                    size: 19,
                    color: FoodieColors.royalPurple,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      order.pendingLocationChange!.isPending
                          ? 'تعديل موقع التسليم بانتظار موافقة الفرع — الموقع الحالي لسه هو المعتمد لحد ما يوافقوا'
                          : (order.pendingLocationChange!.status ==
                                  LocationChangeStatus.rejected
                              ? 'الفرع رفض تعديل موقع التسليم${order.pendingLocationChange!.rejectReason.isNotEmpty ? ' — ${order.pendingLocationChange!.rejectReason}' : ''}، والتسليم هيكون على الموقع الأصلي'
                              : 'تم اعتماد موقع التسليم الجديد'),
                      style: const TextStyle(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w800,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (canEditOrderLocation(order.status)) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: ValueKey<String>('edit_order_location_btn_${order.id}'),
              onPressed: onEditLocationTap,
              style: OutlinedButton.styleFrom(
                foregroundColor: FoodieColors.royalPurple,
                backgroundColor: FoodieColors.softPurple,
                side: const BorderSide(
                    color: FoodieColors.royalPurple, width: 1.4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(vertical: 11),
              ),
              icon: const Icon(Icons.edit_location_alt_rounded, size: 18),
              label: const Text(
                'تعديل موقع التسليم على الخريطة',
                style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w900),
              ),
            ),
          ],

          // 4. Customer-Only 4-Digit Delivery PIN & COD Card
          if (showPinCard) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    FoodieColors.nightPurple,
                    FoodieColors.deepPurple,
                  ],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: FoodieColors.gold.withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'كود التسليم السري (4 أرقام)',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.8,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: FoodieColors.gold,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                            'COD: ${P1Formatters.formatMoneyFullPiasters(order.totalPiasters)}',
                            style: const TextStyle(
                              color: FoodieColors.goldInk,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (pinDigits.length == 4)
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: pinDigits
                            .map(
                              (d) => Container(
                                width: 42,
                                height: 46,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: FoodieColors.gold,
                                    width: 1.5,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  d,
                                  style: const TextStyle(
                                    color: FoodieColors.gold,
                                    fontSize: 21,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    )
                  else
                    Text(
                      P1Formatters.toWesternDigits(order.deliveryPin!),
                      style: const TextStyle(
                        color: FoodieColors.gold,
                        fontSize: 22,
                        letterSpacing: 5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    'أعطِ الكود للمندوب عند استلام الطلب فقط',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 11.2,
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 5. Courier Details & Call Button — ONLY AFTER PICKUP (`out_for_delivery`)!
          if (order.status == OrderStatus.outForDelivery &&
              order.courierName != null &&
              order.courierName!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: FoodieColors.softPurple,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: FoodieColors.royalPurple.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: FoodieColors.royalPurple,
                    child: Icon(
                      Icons.two_wheeler_rounded,
                      color: FoodieColors.gold,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'مندوب قدورة: ${order.courierName!}',
                          softWrap: true,
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13.5,
                          ),
                        ),
                        if (order.courierPhone != null &&
                            order.courierPhone!.isNotEmpty)
                          Text(
                            P1Formatters.toWesternDigits(
                              'في الطريق إليك · ${order.courierPhone!}',
                            ),
                            style: const TextStyle(
                              fontSize: 12,
                              color: FoodieColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (order.courierPhone != null &&
                      order.courierPhone!.isNotEmpty)
                    ElevatedButton.icon(
                      key: ValueKey<String>('call_courier_btn_${order.id}'),
                      onPressed: () =>
                          ExternalLauncher.dialPhone(order.courierPhone!),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: FoodieColors.gold,
                        foregroundColor: FoodieColors.goldInk,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.call_rounded, size: 16),
                      label: const Text(
                        'اتصال',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],

          // 6. Immutable Snapshot Invoice Card
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: FoodieColors.fieldBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: FoodieColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.receipt_long_rounded,
                      size: 16,
                      color: FoodieColors.royalPurple,
                    ),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'فاتورة الأسعار المثبتة وقت الطلب',
                        style: TextStyle(
                          fontSize: 12.8,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: FoodieColors.softPurple,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const Text(
                        'لقطة ثابتة',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: FoodieColors.royalPurple,
                        ),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 16),
                ...order.items.map((line) {
                  final optsSummary = line.modsSummaryAr.trim();
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                P1Formatters.toWesternDigits(
                                  '${line.qty} × ${line.nameAr}',
                                ),
                                softWrap: true,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Text(
                              P1Formatters.formatMoneyFullPiasters(
                                line.lineTotalPiasters,
                              ),
                              style: const TextStyle(
                                fontSize: 12.8,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        if (optsSummary.isNotEmpty)
                          Text(
                            'الإضافات: $optsSummary',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: FoodieColors.textSecondary,
                            ),
                          ),
                        if (line.itemNote.isNotEmpty)
                          Text(
                            'ملاحظة الصنف: ${line.itemNote}',
                            style: const TextStyle(
                              fontSize: 11.2,
                              fontWeight: FontWeight.w700,
                              color: FoodieColors.royalPurple,
                            ),
                          ),
                      ],
                    ),
                  );
                }),
                const Divider(height: 14),
                _invoiceRow('المجموع الفرعي', order.subtotalPiasters),
                if (order.discountPiasters > 0)
                  _invoiceRow(
                    'الخصم${order.voucherCode != null ? " (${order.voucherCode})" : ""}',
                    -order.discountPiasters,
                    highlight: true,
                  ),
                _invoiceRow('رسوم التوصيل', order.deliveryFeePiasters),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'الإجمالي النقدي (COD)',
                        style: TextStyle(
                          fontSize: 13.2,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Text(
                        P1Formatters.formatMoneyFullPiasters(
                          order.totalPiasters,
                          alwaysShowCents: true,
                        ),
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          fontSize: 15.2,
                          fontWeight: FontWeight.w900,
                          color: FoodieColors.royalPurple,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _invoiceRow(String label, int piasters, {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              P1Formatters.toWesternDigits(label),
              style: const TextStyle(
                fontSize: 12,
                color: FoodieColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              P1Formatters.formatMoneyFullPiasters(piasters),
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 12.2,
                fontWeight: FontWeight.w700,
                color: highlight ? FoodieColors.emerald : FoodieColors.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
