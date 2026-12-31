import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';

/// Single-responsibility Notifications Sheet opened directly from the bell icon
/// in [HomeTab] and [OrdersTab].
Future<void> showCustomerNotificationsSheet(
  BuildContext context,
  CustomerViewModel vm,
) {
  vm.markAllNotificationsRead();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: FoodieColors.border,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: FoodieColors.softPurple,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(
                    Icons.notifications_active_rounded,
                    color: FoodieColors.royalPurple,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'إشعارات الطلبات وتحديثات قدورة',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w900,
                      color: FoodieColors.text,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (vm.notifications.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  vertical: 22,
                  horizontal: 16,
                ),
                decoration: BoxDecoration(
                  color: FoodieColors.bg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: FoodieColors.border),
                ),
                child: const Text(
                  'لا توجد إشعارات بعد — ستصلك هنا تنبيهات قبول الفرع وتجهيز الطلب واستلام الدليفري فور حدوثها.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: FoodieColors.textSecondary,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.55,
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: vm.notifications.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 16, color: FoodieColors.border),
                  itemBuilder: (_, idx) {
                    final n = vm.notifications[idx];
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: 3),
                          width: 9,
                          height: 9,
                          decoration: const BoxDecoration(
                            color: FoodieColors.gold,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                P1Formatters.toWesternDigits(n.titleAr),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                  color: FoodieColors.text,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                P1Formatters.toWesternDigits(n.bodyAr),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: FoodieColors.textSecondary,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                P1Formatters.formatArabicMonthDate(n.createdAt),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: FoodieColors.textMuted,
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
          ],
        ),
      ),
    ),
  );
}
