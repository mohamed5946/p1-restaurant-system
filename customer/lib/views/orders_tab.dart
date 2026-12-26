import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';

class OrdersTab extends StatelessWidget {
  final VoidCallback onBrowseMenu;

  const OrdersTab({
    super.key,
    required this.onBrowseMenu,
  });

  int _stepIndexFor(OrderStatus status) {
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
        return 4;
      case OrderStatus.cancelled:
        return -1;
    }
  }

  void _showNotificationsSheet(BuildContext context, CustomerViewModel vm) {
    vm.markAllNotificationsRead();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'إشعارات الطلبات وتحديثات الفروع',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              if (vm.notifications.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'لا توجد إشعارات بعد — ستظهر هنا تحديثات التحضير وأي تحويل للفرع أو الزمن المتوقع.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: FoodieColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: vm.notifications.length,
                    separatorBuilder: (_, _) => const Divider(height: 14),
                    itemBuilder: (_, idx) {
                      final n = vm.notifications[idx];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            P1Formatters.toWesternDigits(n.titleAr),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            P1Formatters.toWesternDigits(n.bodyAr),
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: FoodieColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            P1Formatters.formatArabicMonthDate(n.createdAt),
                            style: const TextStyle(
                              fontSize: 11,
                              color: FoodieColors.textMuted,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = CustomerViewModelScope.of(context);
    final orders = vm.orders;

    return Scaffold(
      backgroundColor: FoodieColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        title: const Text(
          'طلباتي ومتابعة التوصيل',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: 'الإشعارات',
            onPressed: () => _showNotificationsSheet(context, vm),
            icon: Badge(
              isLabelVisible: vm.unreadNotificationsCount > 0,
              label: Text(
                P1Formatters.toWesternDigits('${vm.unreadNotificationsCount}'),
              ),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          IconButton(
            tooltip: 'تحديث',
            onPressed: vm.loadingOrders
                ? null
                : () => vm.refreshOrdersAndNotifications(silent: false),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: orders.isEmpty
          ? GuidedEmptyState(
              icon: Icons.receipt_long_outlined,
              titleAr: 'لا توجد طلبات مسجلة بعد',
              subtitleAr:
                  'اطلب وجبتك المفضلة الآن وتابع حالة التحضير واسم الدليفري وكود الاستلام من هنا.',
              actionLabelAr: 'ابدأ طلبك الأول',
              onAction: onBrowseMenu,
            )
          : RefreshIndicator(
              color: FoodieColors.limeText,
              onRefresh: () => vm.refreshOrdersAndNotifications(silent: false),
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 115),
                itemCount: orders.length,
                itemBuilder: (context, idx) {
                  final ord = orders[idx];
                  final step = _stepIndexFor(ord.status);
                  final isActive = ord.status != OrderStatus.delivered &&
                      ord.status != OrderStatus.cancelled;

                  return FirstEntryStaggerItem(
                    itemKey: 'cust_ord_${ord.id}',
                    index: idx,
                    registry: vm.ordersStaggerRegistry,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isActive ? FoodieColors.lime : FoodieColors.border,
                          width: isActive ? 1.7 : 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                ord.orderNumber,
                                style: const TextStyle(
                                  fontSize: 16,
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
                                  color: FoodieColors.limeSoft,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  ord.status.labelAr,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: FoodieColors.limeText,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'الفرع المنفذ: ${ord.branchNameAr}',
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            P1Formatters.toWesternDigits(
                              '${P1Formatters.formatArabicMonthDate(ord.createdAt)} · الزمن المتوقع ${ord.etaMinutes} دقيقة',
                            ),
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: FoodieColors.textSecondary,
                            ),
                          ),

                          // 5-Step Progress Bar
                          if (step >= 0) ...[
                            const SizedBox(height: 12),
                            Row(
                              children: List<Widget>.generate(5, (s) {
                                final done = s <= step;
                                return Expanded(
                                  child: Container(
                                    height: 5,
                                    margin: EdgeInsetsDirectional.only(
                                      end: s < 4 ? 5 : 0,
                                    ),
                                    decoration: BoxDecoration(
                                      color: done
                                          ? FoodieColors.lime
                                          : const Color(0xFFE6EAE2),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                  ),
                                );
                              }),
                            ),
                          ],

                          // Courier Info Card when Out For Delivery (No live GPS map per spec)
                          if (ord.status == OrderStatus.outForDelivery &&
                              ord.courierName != null &&
                              ord.courierName!.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF3F7EE),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: FoodieColors.lime),
                              ),
                              child: Row(
                                children: [
                                  const CircleAvatar(
                                    backgroundColor: FoodieColors.oliveTop,
                                    child: Icon(
                                      Icons.two_wheeler_rounded,
                                      color: FoodieColors.lime,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'المندوب: ${ord.courierName!}',
                                          softWrap: true,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                        if (ord.courierPhone != null)
                                          Text(
                                            P1Formatters.toWesternDigits(
                                              'الطلب معه في الطريق إليك · ${ord.courierPhone!}',
                                            ),
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: FoodieColors.textSecondary,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (ord.courierPhone != null &&
                                      ord.courierPhone!.isNotEmpty)
                                    IconButton(
                                      onPressed: () => ExternalLauncher.dialPhone(
                                        ord.courierPhone!,
                                      ),
                                      icon: const Icon(
                                        Icons.call_rounded,
                                        color: FoodieColors.limeText,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],

                          // 4-Digit Delivery Confirmation Code Card
                          if (isActive &&
                              ord.deliveryPin != null &&
                              ord.deliveryPin!.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: FoodieColors.oliveBottom,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'كود تأكيد الاستلام للدليفري (4 أرقام):',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    P1Formatters.toWesternDigits(ord.deliveryPin!),
                                    style: const TextStyle(
                                      color: FoodieColors.lime,
                                      fontSize: 21,
                                      letterSpacing: 4,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          const Divider(height: 20),
                          ...ord.items.map(
                            (line) => Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Row(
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
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    P1Formatters.formatMoneyFullPiasters(
                                      line.lineTotalPiasters,
                                    ),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'الإجمالي الكامل',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: FoodieColors.textSecondary,
                                ),
                              ),
                              Text(
                                P1Formatters.formatMoneyFullPiasters(
                                  ord.totalPiasters,
                                  alwaysShowCents: true,
                                ),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
