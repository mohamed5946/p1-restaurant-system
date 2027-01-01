import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';

/// Edit an active order's delivery pin: move the pin on the map (GPS first
/// or manual anywhere), get the server quote, accept any extra COD fee
/// difference, then confirm. Outside-zone moves may need branch approval.
Future<void> showOrderLocationEditSheet(
  BuildContext context,
  CustomerViewModel vm,
  OrderModel order,
) async {
  vm.clearLocationChangeQuote();
  final labelCtrl = TextEditingController(text: order.deliveryLabel);
  final areaCtrl = TextEditingController(text: order.deliveryArea);
  final streetCtrl = TextEditingController(text: order.deliveryStreet);
  final landmarkCtrl = TextEditingController(text: order.deliveryLandmark);
  GeoPoint pin = (order.deliveryLat != null && order.deliveryLng != null)
      ? GeoPoint(lat: order.deliveryLat!, lng: order.deliveryLng!)
      : kQadoraDefaultMapCenter;
  bool acceptExtraFee = false;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AnimatedBuilder(
        animation: vm,
        builder: (_, _) => StatefulBuilder(
          builder: (ctx, setSheet) {
            final quote = vm.locationChangeQuoteOrderId == order.id
                ? vm.locationChangeQuote
                : null;
            final busy =
                vm.quotingLocationChange || vm.confirmingLocationChange;
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                14,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: FoodieColors.border,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      P1Formatters.toWesternDigits(
                          'تعديل موقع تسليم الطلب #${order.orderNumber}'),
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'حرّك الدبوس على العمارة الصحيحة. لو الموقع الجديد أبعد ممكن يزيد فرق رسوم توصيل يتدفع كاش عند الاستلام، ولو خارج منطقة الفرع هيحتاج موافقة الفرع الأول.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: FoodieColors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 12),
                    QadoraMapPinPicker(
                      initialPoint: pin,
                      onLocateMe: () => QadoraGps.locate(),
                      onPinChanged: (point) {
                        pin = point;
                        // A moved pin invalidates the previous quote.
                        if (vm.locationChangeQuote != null) {
                          vm.clearLocationChangeQuote();
                        }
                        setSheet(() => acceptExtraFee = false);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: labelCtrl,
                      decoration: const InputDecoration(
                          labelText: 'اسم العنوان (البيت / الشغل)'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: areaCtrl,
                      decoration:
                          const InputDecoration(labelText: 'المنطقة / الحي'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: streetCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                          labelText: 'الشارع ورقم العمارة والدور والشقة'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: landmarkCtrl,
                      decoration: const InputDecoration(
                          labelText: 'علامة مميزة قريبة (اختياري)'),
                    ),
                    if (vm.locationChangeErrorAr != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: FoodieColors.dangerSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          vm.locationChangeErrorAr!,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: FoodieColors.danger,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                    if (quote != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        key: const ValueKey<String>(
                            'location_change_quote_box'),
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: FoodieColors.softPurple,
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(color: FoodieColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              P1Formatters.toWesternDigits(
                                'المسافة من الفرع: ${quote.distanceKm.toStringAsFixed(1)} كم · رسوم التوصيل الجديدة: ${P1Formatters.formatMoneyFullPiasters(quote.deliveryFeePiasters)}',
                              ),
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              quote.hasExtraFee
                                  ? P1Formatters.toWesternDigits(
                                      'فرق إضافي يتدفع كاش عند الاستلام: ${P1Formatters.formatMoneyFullPiasters(quote.feeDifferencePiasters)}')
                                  : 'مفيش فرق رسوم إضافي على الموقع الجديد',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: quote.hasExtraFee
                                    ? FoodieColors.danger
                                    : FoodieColors.emerald,
                              ),
                            ),
                            if (!quote.insideZone ||
                                quote.requiresBranchApproval) ...[
                              const SizedBox(height: 4),
                              const Text(
                                'الموقع الجديد خارج منطقة التوصيل المعتادة — التغيير هيتبعت للفرع يوافق عليه الأول قبل ما يتنفذ.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  height: 1.4,
                                ),
                              ),
                            ],
                            if (quote.hasExtraFee) ...[
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      P1Formatters.toWesternDigits(
                                          'موافق على دفع الفرق الإضافي ${P1Formatters.formatMoneyFullPiasters(quote.feeDifferencePiasters)} كاش عند الاستلام'),
                                      style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  P1AnimatedToggle(
                                    key: const ValueKey<String>(
                                        'accept_extra_fee_toggle'),
                                    value: acceptExtraFee,
                                    semanticLabel: 'الموافقة على الفرق الإضافي',
                                    onChanged: busy
                                        ? null
                                        : (next) => setSheet(
                                            () => acceptExtraFee = next),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    if (quote == null)
                      SizedBox(
                        height: 50,
                        child: ElevatedButton.icon(
                          key: const ValueKey<String>(
                              'quote_location_change_btn'),
                          onPressed: busy
                              ? null
                              : () async {
                                  if (streetCtrl.text.trim().length < 3) {
                                    showFoodieToast(
                                      context,
                                      title:
                                          'أدخل اسم الشارع والعنوان بالتفصيل',
                                      icon: Icons.error_outline_rounded,
                                    );
                                    return;
                                  }
                                  await vm.quoteOrderLocationChange(
                                    orderId: order.id,
                                    point: pin,
                                    label: labelCtrl.text,
                                    area: areaCtrl.text,
                                    street: streetCtrl.text,
                                    landmark: landmarkCtrl.text,
                                  );
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: FoodieColors.royalPurple,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: const StadiumBorder(),
                          ),
                          icon: vm.quotingLocationChange
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2.2, color: Colors.white),
                                )
                              : const Icon(Icons.calculate_rounded),
                          label: const Text(
                            'احسب فرق الرسوم للموقع الجديد',
                            style: TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 14.5),
                          ),
                        ),
                      )
                    else
                      SizedBox(
                        height: 50,
                        child: ElevatedButton.icon(
                          key: const ValueKey<String>(
                              'confirm_location_change_btn'),
                          onPressed: busy ||
                                  (quote.hasExtraFee && !acceptExtraFee)
                              ? null
                              : () async {
                                  final nav = Navigator.of(ctx);
                                  final updated =
                                      await vm.confirmOrderLocationChange(
                                    orderId: order.id,
                                    point: pin,
                                    label: labelCtrl.text,
                                    area: areaCtrl.text,
                                    street: streetCtrl.text,
                                    landmark: landmarkCtrl.text,
                                    acceptExtraFee: acceptExtraFee,
                                  );
                                  if (updated == null || !ctx.mounted) return;
                                  nav.pop();
                                  if (context.mounted) {
                                    final pending =
                                        updated.pendingLocationChange
                                                ?.isPending ==
                                            true;
                                    showFoodieToast(
                                      context,
                                      title: pending
                                          ? 'تم إرسال تعديل الموقع للفرع للموافقة'
                                          : 'تم تحديث موقع التسليم بنجاح',
                                      subtitle: pending
                                          ? 'هنبلغك أول ما الفرع يوافق أو يرفض'
                                          : 'المندوب هيشوف الدبوس والعنوان الجديد',
                                      icon: Icons.location_on_rounded,
                                    );
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: FoodieColors.gold,
                            foregroundColor: FoodieColors.goldInk,
                            elevation: 0,
                            shape: const StadiumBorder(),
                          ),
                          icon: vm.confirmingLocationChange
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: FoodieColors.goldInk),
                                )
                              : const Icon(Icons.check_circle_rounded),
                          label: Text(
                            quote.requiresBranchApproval
                                ? 'إرسال التعديل لموافقة الفرع'
                                : 'تأكيد موقع التسليم الجديد',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900, fontSize: 14.5),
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
    ),
  );
  labelCtrl.dispose();
  areaCtrl.dispose();
  streetCtrl.dispose();
  landmarkCtrl.dispose();
}
