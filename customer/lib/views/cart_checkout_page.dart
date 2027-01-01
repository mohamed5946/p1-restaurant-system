import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';
import 'address_editor_sheet.dart';

/// Qadora Cart & Checkout screen structured after `05-cart-checkout.png` in Royal Purple & Gold:
/// - Server branch eligibility & routing card
/// - Customer delivery address + landmark
/// - Selected items with photos, quantities, add-ons, notes, and snapshot prices
/// - Real server vouchers only (zero invented 40 EGP discounts)
/// - COD-only + 4-digit delivery PIN notice
/// - Server-aligned subtotal, discount, delivery fee, and total with Idempotency-Key submission
class CartCheckoutPage extends StatefulWidget {
  final bool isEmbeddedTab;
  final VoidCallback? onBrowseMenu;
  final VoidCallback? onOpenOrdersTab;

  const CartCheckoutPage({
    super.key,
    this.isEmbeddedTab = true,
    this.onBrowseMenu,
    this.onOpenOrdersTab,
  });

  @override
  State<CartCheckoutPage> createState() => _CartCheckoutPageState();
}

class _CartCheckoutPageState extends State<CartCheckoutPage> {
  final Set<String> _removingLineIds = <String>{};
  final TextEditingController _noteCtrl = TextEditingController();
  final TextEditingController _voucherInputCtrl = TextEditingController();
  final TextEditingController _inlineAreaCtrl = TextEditingController();
  final TextEditingController _inlineStreetCtrl = TextEditingController();
  final TextEditingController _inlineLandmarkCtrl = TextEditingController();

  @override
  void dispose() {
    _noteCtrl.dispose();
    _voucherInputCtrl.dispose();
    _inlineAreaCtrl.dispose();
    _inlineStreetCtrl.dispose();
    _inlineLandmarkCtrl.dispose();
    super.dispose();
  }

  void _decrementOrSlideRemove(CustomerViewModel vm, CartLineItem line) {
    if (line.qty > 1) {
      vm.decrementCartLine(line.cartLineId);
      return;
    }
    setState(() => _removingLineIds.add(line.cartLineId));
    Future<void>.delayed(const Duration(milliseconds: 260), () {
      if (!mounted) return;
      vm.removeCartLine(line.cartLineId);
      setState(() => _removingLineIds.remove(line.cartLineId));
    });
  }

  Future<void> _confirmAndSubmitOrder(
    BuildContext context,
    CustomerViewModel vm,
  ) async {
    vm.setCustomerOrderNote(_noteCtrl.text);
    try {
      final created = await vm.submitOrder(
        inlineLabel: 'البيت',
        inlineArea: _inlineAreaCtrl.text,
        inlineStreet: _inlineStreetCtrl.text,
        inlineLandmark: _inlineLandmarkCtrl.text,
      );
      if (!context.mounted) return;

      final pinDigits = P1Formatters.toWesternDigits(
        created.deliveryPin ?? '',
      ).split('');

      await showModalBottomSheet<void>(
        context: context,
        isDismissible: false,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: const BoxDecoration(
                    color: FoodieColors.emeraldSoft,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    size: 32,
                    color: FoodieColors.emerald,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  P1Formatters.toWesternDigits(
                    'تم استلام طلبك #${created.orderNumber}',
                  ),
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    color: FoodieColors.text,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  P1Formatters.toWesternDigits(
                    'الفرع المنفذ من السيرفر: ${created.branchNameAr}\nالزمن المتوقع: ${created.etaMinutes} دقيقة · المطلوب نقدًا: ${P1Formatters.formatMoneyFullPiasters(created.totalPiasters)}',
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    color: FoodieColors.textSecondary,
                    height: 1.5,
                  ),
                ),
                if (pinDigits.length == 4) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: FoodieColors.nightPurple,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: FoodieColors.gold.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'كود تأكيد التسليم للمندوب (4 أرقام)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: pinDigits
                                .map(
                                  (d) => Container(
                                    width: 44,
                                    height: 48,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: FoodieColors.deepPurple,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: FoodieColors.gold,
                                        width: 1.6,
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      d,
                                      style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w900,
                                        color: FoodieColors.gold,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'سلّم هذا الكود للمندوب عند استلام الطلب فقط',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.white.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    key: const ValueKey<String>('track_placed_order_btn'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      if (!widget.isEmbeddedTab) {
                        Navigator.of(context).popUntil((r) => r.isFirst);
                      }
                      widget.onOpenOrdersTab?.call();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: FoodieColors.gold,
                      foregroundColor: FoodieColors.goldInk,
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'متابعة مراحل الطلب الخمسة',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } on ApiException catch (e) {
      if (context.mounted) {
        showFoodieToast(
          context,
          title: 'تعذر تأكيد الطلب',
          subtitle: e.messageAr,
          icon: Icons.error_outline_rounded,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = CustomerViewModelScope.of(context);
    final preview = vm.pricingPreview;
    final branch = vm.selectedBranch;
    final addr = vm.currentAddress;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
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
                  if (!widget.isEmbeddedTab) ...[
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.arrow_back_rounded,
                          color: Colors.white,
                          size: 19,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  const QadoraBrandMark(size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'مراجعة السلة وإتمام الطلب',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          P1Formatters.toWesternDigits(
                            'قدورة · ${vm.totalCartQty} صنف مختار',
                          ),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.8),
                            fontSize: 11.8,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: FoodieColors.gold,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'COD نقدي فقط',
                      style: TextStyle(
                        color: FoodieColors.goldInk,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: vm.cart.isEmpty
                  ? GuidedEmptyState(
                      icon: Icons.shopping_bag_outlined,
                      titleAr: 'سلتك فاضية حاليًا',
                      subtitleAr:
                          'اختر أصنافك المفضلة من منيو قدورة في الفرع الأقرب إليك وتابع تحضيرها في 5 مراحل واضحة.',
                      actionLabelAr: 'تصفح منيو قدورة',
                      onAction: () {
                        if (!widget.isEmbeddedTab) {
                          Navigator.of(context).popUntil((r) => r.isFirst);
                        }
                        widget.onBrowseMenu?.call();
                      },
                    )
                  : ListView(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        14,
                        16,
                        24,
                      ),
                      children: [
                        // 1. Server Branch Eligibility & Routing Card
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: FoodieColors.softPurple,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: FoodieColors.royalPurple.withValues(
                                alpha: 0.35,
                              ),
                              width: 1.4,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.verified_outlined,
                                    color: FoodieColors.royalPurple,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      branch != null
                                          ? 'مراجعة أهلية الفرع: ${branch.nameAr}'
                                          : 'السيرفر يحدد أقرب فرع مؤهل عند الإرسال',
                                      softWrap: true,
                                      style: const TextStyle(
                                        fontSize: 13.8,
                                        fontWeight: FontWeight.w900,
                                        color: FoodieColors.text,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () =>
                                        showManualBranchPickerSheet(
                                          context,
                                          vm,
                                        ),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(0, 30),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                    ),
                                    child: const Text(
                                      'تغيير',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        color: FoodieColors.royalPurple,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                P1Formatters.toWesternDigits(
                                  'زمن التوصيل المقدر: ~${vm.currentEtaMinutes} دقيقة · ${vm.routing?.routingReasonAr ?? "يتحقق السيرفر من توافر كل الإضافات والأسعار"}',
                                ),
                                softWrap: true,
                                style: const TextStyle(
                                  fontSize: 11.8,
                                  color: FoodieColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        // 2. Delivery Address + Landmark Card
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: FoodieColors.border),
                          ),
                          child: addr != null
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: FoodieColors.softPurple,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(
                                        Icons.location_on_rounded,
                                        color: FoodieColors.royalPurple,
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${addr.label}${addr.area.isNotEmpty ? " · ${addr.area}" : ""}',
                                            softWrap: true,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 13.8,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            addr.street,
                                            softWrap: true,
                                            style: const TextStyle(
                                              fontSize: 12.2,
                                              color: FoodieColors.textSecondary,
                                            ),
                                          ),
                                          if (addr.landmark.isNotEmpty) ...[
                                            const SizedBox(height: 3),
                                            Text(
                                              'علامة مميزة: ${addr.landmark}',
                                              softWrap: true,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: FoodieColors.royalPurple,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          showCustomerAddressEditorSheet(
                                            context,
                                            vm,
                                            existing: addr,
                                          ),
                                      child: const Text('تعديل'),
                                    ),
                                  ],
                                )
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Text(
                                          'عنوان التوصيل',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                        TextButton.icon(
                                          onPressed: () =>
                                              showCustomerAddressEditorSheet(
                                                context,
                                                vm,
                                              ),
                                          icon: const Icon(
                                            Icons.my_location_rounded,
                                            size: 16,
                                          ),
                                          label: const Text('تحديد بالـ GPS'),
                                        ),
                                      ],
                                    ),
                                    TextField(
                                      key: const ValueKey<String>(
                                        'inline_area_field',
                                      ),
                                      controller: _inlineAreaCtrl,
                                      decoration: InputDecoration(
                                        labelText: 'المنطقة / الحي',
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            13,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    TextField(
                                      key: const ValueKey<String>(
                                        'inline_street_field',
                                      ),
                                      controller: _inlineStreetCtrl,
                                      decoration: InputDecoration(
                                        labelText:
                                            'الشارع ورقم العمارة والدور والشقة',
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            13,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    TextField(
                                      key: const ValueKey<String>(
                                        'inline_landmark_field',
                                      ),
                                      controller: _inlineLandmarkCtrl,
                                      decoration: InputDecoration(
                                        labelText: 'علامة مميزة (اختياري)',
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            13,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                        const SizedBox(height: 14),

                        // 3. Selected Items with Photos, Modifiers, Notes & Prices
                        const Text(
                          'الأصناف المختارة في السلة',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...vm.cart.map((line) {
                          final removing = _removingLineIds.contains(
                            line.cartLineId,
                          );
                          return AnimatedSize(
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeInOutCubic,
                            child: removing
                                ? const SizedBox(
                                    width: double.infinity,
                                    height: 0,
                                  )
                                : Container(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: FoodieColors.border,
                                      ),
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            13,
                                          ),
                                          child: SizedBox(
                                            width: 62,
                                            height: 62,
                                            child: FoodImage(
                                              url: line.imageUrl,
                                              fallbackIcon:
                                                  FoodieColors.categoryIconFor(
                                                    line.categoryId,
                                                  ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                line.nameAr,
                                                softWrap: true,
                                                style: const TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                line.modsSummaryAr,
                                                softWrap: true,
                                                style: const TextStyle(
                                                  fontSize: 11.8,
                                                  color: FoodieColors
                                                      .textSecondary,
                                                ),
                                              ),
                                              if (line.itemNote.isNotEmpty) ...[
                                                const SizedBox(height: 3),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 3,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        FoodieColors.goldSoft,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          8,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    'ملاحظة: ${line.itemNote}',
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color:
                                                          FoodieColors.goldInk,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                              const SizedBox(height: 5),
                                              Text(
                                                P1Formatters
                                                    .formatMoneyFullPiasters(
                                                      line.lineTotalPiasters,
                                                    ),
                                                style: const TextStyle(
                                                  fontSize: 14.2,
                                                  fontWeight: FontWeight.w900,
                                                  color:
                                                      FoodieColors.royalPurple,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: FoodieColors.softPurple,
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              GestureDetector(
                                                onTap: () =>
                                                    _decrementOrSlideRemove(
                                                      vm,
                                                      line,
                                                    ),
                                                child: Container(
                                                  width: 28,
                                                  height: 28,
                                                  decoration:
                                                      const BoxDecoration(
                                                        color: Colors.white,
                                                        shape: BoxShape.circle,
                                                      ),
                                                  child: Icon(
                                                    line.qty == 1
                                                        ? Icons
                                                              .delete_outline_rounded
                                                        : Icons.remove_rounded,
                                                    size: 16,
                                                    color: line.qty == 1
                                                        ? FoodieColors.danger
                                                        : FoodieColors
                                                              .royalPurple,
                                                  ),
                                                ),
                                              ),
                                              SizedBox(
                                                width: 24,
                                                child: Text(
                                                  P1Formatters.toWesternDigits(
                                                    '${line.qty}',
                                                  ),
                                                  textAlign: TextAlign.center,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                ),
                                              ),
                                              GestureDetector(
                                                onTap: () =>
                                                    vm.incrementCartLine(
                                                      line.cartLineId,
                                                    ),
                                                child: Container(
                                                  width: 28,
                                                  height: 28,
                                                  decoration:
                                                      const BoxDecoration(
                                                        color: Colors.white,
                                                        shape: BoxShape.circle,
                                                      ),
                                                  child: const Icon(
                                                    Icons.add_rounded,
                                                    size: 16,
                                                    color: FoodieColors
                                                        .royalPurple,
                                                  ),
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

                        // 4. Real Server Vouchers & Manual Promo Input (NO invented discounts)
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: FoodieColors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'كوبونات الخصم المعتمدة من السيرفر',
                                style: TextStyle(
                                  fontSize: 13.8,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _voucherInputCtrl,
                                      textDirection: TextDirection.ltr,
                                      decoration: InputDecoration(
                                        hintText: 'أدخل كود الكوبون إن وجد',
                                        isDense: true,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 11,
                                            ),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  ElevatedButton(
                                    onPressed: () {
                                      final raw = _voucherInputCtrl.text.trim();
                                      if (raw.isEmpty) return;
                                      vm.claimAndApplyVoucher(raw);
                                    },
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: FoodieColors.royalPurple,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    child: const Text(
                                      'تطبيق',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (vm.availableVouchers.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: vm.availableVouchers.map((v) {
                                    final active =
                                        vm.activeVoucherCode == v.code;
                                    final used = vm.isVoucherUsed(v.code);
                                    return ChoiceChip(
                                      selected: active,
                                      selectedColor: FoodieColors.goldSoft,
                                      label: Text(
                                        P1Formatters.toWesternDigits(
                                          '${v.code} · ${v.badgeAr}',
                                        ),
                                      ),
                                      onSelected: used
                                          ? null
                                          : (sel) {
                                              if (sel) {
                                                vm.claimAndApplyVoucher(v.code);
                                              } else {
                                                vm.clearActiveVoucher();
                                              }
                                            },
                                    );
                                  }).toList(),
                                ),
                              ],
                              if (preview.voucherNoticeAr != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    P1Formatters.toWesternDigits(
                                      preview.voucherNoticeAr!,
                                    ),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: FoodieColors.warn,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),

                        // 5. General Order Note
                        const SizedBox(height: 12),
                        TextField(
                          controller: _noteCtrl,
                          maxLines: 2,
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: Colors.white,
                            labelText: 'ملاحظة عامة للطلب أو المندوب (اختياري)',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),

                        // 6. COD-Only & 4-Digit Delivery PIN Notice
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: FoodieColors.goldSoft,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: FoodieColors.gold.withValues(alpha: 0.65),
                            ),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                Icons.pin_outlined,
                                color: FoodieColors.goldInk,
                                size: 22,
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'الدفع نقدًا عند الاستلام (COD) فقط · سيصدر لك السيرفر كود تسليم سري من 4 أرقام يظهر لك وحدك لتأكيد الاستلام.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: FoodieColors.goldInk,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // 7. Exact Server Piaster Financial Summary
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: FoodieColors.border),
                          ),
                          child: Column(
                            children: [
                              _summaryRow(
                                'المجموع الفرعي للأصناف',
                                preview.subtotalPiasters,
                              ),
                              if (preview.discountPiasters > 0)
                                _summaryRow(
                                  'خصم الكوبون (${preview.appliedVoucherCode ?? ""})',
                                  -preview.discountPiasters,
                                  highlight: true,
                                ),
                              _summaryRow(
                                'رسوم التوصيل من الفرع',
                                preview.deliveryFeePiasters,
                                freeLabel: preview.deliveryFeePiasters == 0,
                              ),
                              const Divider(height: 18),
                              _summaryRow(
                                'الإجمالي المطلوب نقدًا (COD)',
                                preview.totalPiasters,
                                bold: true,
                              ),
                            ],
                          ),
                        ),
                        if (vm.checkoutErrorAr != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            P1Formatters.toWesternDigits(vm.checkoutErrorAr!),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: FoodieColors.danger,
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
            if (vm.cart.isNotEmpty)
              QadoraStickyActionBar(
                aboveFloatingNav: widget.isEmbeddedTab,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'الإجمالي نقدًا (COD)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: FoodieColors.textSecondary,
                          ),
                        ),
                        Text(
                          P1Formatters.formatMoneyFullPiasters(
                            preview.totalPiasters,
                            alwaysShowCents: true,
                          ),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: FoodieColors.royalPurple,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
        const SizedBox(height: 14),
        SizedBox(
          height: 52,
          child: ElevatedButton.icon(
            key: const ValueKey<String>('submit_order_cta_btn'),
            onPressed: vm.submittingOrder
                ? null
                : () => _confirmAndSubmitOrder(context, vm),
            style: ElevatedButton.styleFrom(
              backgroundColor: FoodieColors.gold,
              foregroundColor: FoodieColors.goldInk,
              elevation: 0,
              shape: const StadiumBorder(),
            ),
            icon: vm.submittingOrder
                ? const SizedBox(
                    width: 19,
                    height: 19,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: FoodieColors.goldInk,
                    ),
                  )
                : const Icon(Icons.lock_outline_rounded),
            label: Text(
              vm.submittingOrder
                  ? 'جارٍ اعتماد الطلب على السيرفر...'
                  : 'تأكيد الطلب بأمان · ${P1Formatters.formatMoneyFullPiasters(preview.totalPiasters)}',
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _summaryRow(
    String label,
    int piasters, {
    bool bold = false,
    bool highlight = false,
    bool freeLabel = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              P1Formatters.toWesternDigits(label),
              style: TextStyle(
                fontSize: bold ? 14 : 12.5,
                fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
                color: bold ? FoodieColors.text : FoodieColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              freeLabel
                  ? 'مجاني'
                  : P1Formatters.formatMoneyFullPiasters(
                      piasters,
                      alwaysShowCents: bold,
                    ),
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: bold ? 15.8 : 13,
                fontWeight: bold ? FontWeight.w900 : FontWeight.w800,
                color: highlight || freeLabel
                    ? FoodieColors.emerald
                    : (bold ? FoodieColors.royalPurple : FoodieColors.text),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
