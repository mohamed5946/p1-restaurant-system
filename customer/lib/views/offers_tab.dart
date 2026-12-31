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
                        'عروض وكوبونات قدورة',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        'كوبونات معتمدة من السيرفر تطبق تلقائيًا في السلة',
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
            child: vouchers.isEmpty
                ? GuidedEmptyState(
                    icon: Icons.local_offer_outlined,
                    titleAr: 'لا توجد كوبونات نشطة حاليًا',
                    subtitleAr:
                        'تظهر هنا العروض والكوبونات الفعلية المعتمدة من إدارة قدورة فور نشرها.',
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
                              color: active
                                  ? FoodieColors.royalPurple
                                  : FoodieColors.border,
                              width: active ? 1.8 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 50,
                                height: 50,
                                decoration: BoxDecoration(
                                  color: FoodieColors.goldSoft,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: FoodieColors.gold.withValues(
                                      alpha: 0.55,
                                    ),
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  P1Formatters.toWesternDigits(v.badgeAr),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: FoodieColors.goldInk,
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
                                        fontWeight: FontWeight.w900,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      P1Formatters.toWesternDigits(
                                        v.subtitleAr,
                                      ),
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
                                              title:
                                                  'تم تفعيل الكوبون ${v.code}',
                                              subtitle:
                                                  'سيُراجع ويُخصم على السيرفر في سلة الطلب',
                                              icon: Icons.local_offer_rounded,
                                            );
                                          }
                                        }
                                      },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: active
                                      ? FoodieColors.softPurple
                                      : FoodieColors.gold,
                                  foregroundColor: active
                                      ? FoodieColors.royalPurple
                                      : FoodieColors.goldInk,
                                  elevation: 0,
                                  shape: const StadiumBorder(),
                                ),
                                child: Text(
                                  used
                                      ? 'مستخدم'
                                      : (active ? 'مفعّل ✓' : 'تطبيق'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
