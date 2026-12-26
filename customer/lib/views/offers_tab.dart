import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';

class OffersTab extends StatelessWidget {
  final VoidCallback onBrowseMenu;

  const OffersTab({
    super.key,
    required this.onBrowseMenu,
  });

  @override
  Widget build(BuildContext context) {
    final vm = CustomerViewModelScope.of(context);
    final vouchers = vm.availableVouchers;

    return Scaffold(
      backgroundColor: FoodieColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        title: const Text(
          'العروض وكوبونات جولدن جريل',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ),
      body: vouchers.isEmpty
          ? GuidedEmptyState(
              icon: Icons.local_offer_outlined,
              titleAr: 'لا توجد كوبونات متاحة حاليًا',
              subtitleAr: 'حدّث المنيو من السيرفر لعرض أحدث عروض الفروع.',
              actionLabelAr: 'تصفح المنيو',
              onAction: onBrowseMenu,
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 115),
              itemCount: vouchers.length,
              itemBuilder: (context, idx) {
                final v = vouchers[idx];
                final active = vm.activeVoucherCode == v.code;
                final used = vm.isVoucherUsed(v.code);

                return FirstEntryStaggerItem(
                  itemKey: 'cust_voucher_${v.code}',
                  index: idx,
                  registry: vm.offersStaggerRegistry,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: active ? FoodieColors.lime : FoodieColors.border,
                        width: active ? 1.8 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: FoodieColors.limeSoft,
                            borderRadius: BorderRadius.circular(13),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            P1Formatters.toWesternDigits(v.badgeAr),
                            style: const TextStyle(
                              color: FoodieColors.limeText,
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${v.titleAr} · ${v.code}',
                                softWrap: true,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                P1Formatters.toWesternDigits(v.subtitleAr),
                                softWrap: true,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: FoodieColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          onPressed: used
                              ? null
                              : () async {
                                  if (active) {
                                    await vm.clearActiveVoucher();
                                  } else {
                                    await vm.claimAndApplyVoucher(v.code);
                                    if (context.mounted) {
                                      showFoodieToast(
                                        context,
                                        title: 'تم تفعيل الكوبون ${v.code}',
                                        subtitle: 'سيُخصم تلقائيًا في سلة الطلب',
                                        icon: Icons.local_offer_rounded,
                                      );
                                    }
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: active
                                ? FoodieColors.limeSoft
                                : FoodieColors.lime,
                            foregroundColor: active
                                ? FoodieColors.limeText
                                : FoodieColors.limeInk,
                            elevation: 0,
                            shape: const StadiumBorder(),
                          ),
                          child: Text(
                            used
                                ? 'مستخدم'
                                : (active ? 'مفعّل ✓' : 'تطبيق'),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
