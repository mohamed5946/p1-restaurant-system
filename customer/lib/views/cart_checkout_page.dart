import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';
import 'address_editor_sheet.dart';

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
  final TextEditingController _inlineAreaCtrl =
      TextEditingController(text: 'مدينة نصر');
  final TextEditingController _inlineStreetCtrl = TextEditingController();

  @override
  void dispose() {
    _noteCtrl.dispose();
    _inlineAreaCtrl.dispose();
    _inlineStreetCtrl.dispose();
    super.dispose();
  }

  void _decrementOrSlideRemove(CustomerViewModel vm, CartLineItem line) {
    if (line.qty > 1) {
      vm.decrementCartLine(line.cartLineId);
      return;
    }
    setState(() => _removingLineIds.add(line.cartLineId));
    Future<void>.delayed(const Duration(milliseconds: 280), () {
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
      );
      if (!context.mounted) return;

      // Display ONLY server-returned orderNumber, branchNameAr, etaMinutes, and 4-digit deliveryPin!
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
                    color: FoodieColors.limeSoft,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    size: 32,
                    color: FoodieColors.limeText,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  P1Formatters.toWesternDigits('تم استلام طلبك ${created.orderNumber}'),
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 6),
                Text(
                  P1Formatters.toWesternDigits(
                    'الفرع المنفذ من السيرفر: ${created.branchNameAr}\nالزمن المتوقع: ${created.etaMinutes} دقيقة · الإجمالي: ${P1Formatters.formatMoneyFullPiasters(created.totalPiasters)}',
                  ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    color: FoodieColors.textSecondary,
                    height: 1.5,
                  ),
                ),
                if (created.deliveryPin != null &&
                    created.deliveryPin!.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: FoodieColors.limeSoft,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: FoodieColors.lime, width: 1.6),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'كود تأكيد الاستلام للدليفري (4 أرقام)',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: FoodieColors.oliveBottom,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          P1Formatters.toWesternDigits(created.deliveryPin!),
                          style: const TextStyle(
                            fontSize: 28,
                            letterSpacing: 6,
                            fontWeight: FontWeight.w900,
                            color: FoodieColors.limeInk,
                          ),
                        ),
                        const Text(
                          'سلّم هذا الكود للمندوب عند استلام الطلب فقط',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: FoodieColors.textSecondary,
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
                      backgroundColor: FoodieColors.lime,
                      foregroundColor: FoodieColors.limeInk,
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'متابعة حالة الطلب الآن',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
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
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          elevation: 0,
          automaticallyImplyLeading: false,
          leading: widget.isEmbeddedTab
              ? null
              : Padding(
                  padding: const EdgeInsets.all(8),
                  child: FoodieFloatCircleButton(
                    icon: Icons.arrow_back_rounded,
                    onTap: () => Navigator.pop(context),
                  ),
                ),
          centerTitle: true,
          title: Column(
            children: [
              const Text(
                'سلة الطلب والدفع',
                style: TextStyle(
                  color: FoodieColors.text,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                P1Formatters.toWesternDigits('${vm.totalCartQty} صنف في السلة'),
                style: const TextStyle(
                  color: FoodieColors.textSecondary,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
        body: vm.cart.isEmpty
            ? GuidedEmptyState(
                icon: Icons.shopping_bag_outlined,
                titleAr: 'سلتك فاضية حاليًا',
                subtitleAr:
                    'اختر وجباتك الساخنة من منيو الفرع الأقرب إليك وتابع تحضيرها لحظة بلحظة.',
                actionLabelAr: 'تصفح المنيو الآن',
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
                  widget.isEmbeddedTab ? 180 : 120,
                ),
                children: [
                  // 1. Pre-Checkout Server Branch & ETA Transparency Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: FoodieColors.limeSoft,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: FoodieColors.lime, width: 1.5),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.storefront_rounded,
                              color: FoodieColors.oliveBottom,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                branch != null
                                    ? 'سيحضّر طلبك: ${branch.nameAr}'
                                    : 'سيحدد السيرفر أقرب فرع مؤهل عند الإرسال',
                                softWrap: true,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                  color: FoodieColors.limeInk,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () =>
                                  showManualBranchPickerSheet(context, vm),
                              child: const Text(
                                'تغيير',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          P1Formatters.toWesternDigits(
                            'الزمن المتوقع للتوصيل: ${vm.currentEtaMinutes} دقيقة · ${vm.routing?.routingReasonAr ?? ""}',
                          ),
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 12,
                            color: FoodieColors.oliveBottom,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 2. Delivery Address Card (Saved or Inline Manual Fallback)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: FoodieColors.border),
                    ),
                    child: addr != null
                        ? Row(
                            children: [
                              const Icon(
                                Icons.location_on_rounded,
                                color: FoodieColors.limeText,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${addr.label} · ${addr.area}',
                                      softWrap: true,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13.8,
                                      ),
                                    ),
                                    Text(
                                      addr.street,
                                      softWrap: true,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: FoodieColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              TextButton(
                                onPressed: () => showCustomerAddressEditorSheet(
                                  context,
                                  vm,
                                  existing: addr,
                                ),
                                child: const Text('تعديل'),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'عنوان التوصيل',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: () =>
                                        showCustomerAddressEditorSheet(context, vm),
                                    icon: const Icon(Icons.my_location_rounded, size: 16),
                                    label: const Text('تحديد بالـ GPS'),
                                  ),
                                ],
                              ),
                              TextField(
                                key: const ValueKey<String>('inline_area_field'),
                                controller: _inlineAreaCtrl,
                                decoration: InputDecoration(
                                  labelText: 'المنطقة (مثال: مدينة نصر أو الكوربة)',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                key: const ValueKey<String>('inline_street_field'),
                                controller: _inlineStreetCtrl,
                                decoration: InputDecoration(
                                  labelText: 'الشارع ورقم العمارة والشقة',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 12),

                  // 3. Cart Lines with Slide-and-Collapse Removal
                  ...vm.cart.map((line) {
                    final removing = _removingLineIds.contains(line.cartLineId);
                    return AnimatedSize(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeInOutCubic,
                      child: removing
                          ? const SizedBox(width: double.infinity, height: 0)
                          : Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: FoodieColors.border),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(13),
                                    child: SizedBox(
                                      width: 58,
                                      height: 58,
                                      child: FoodImage(
                                        url: line.imageUrl,
                                        fallbackIcon: FoodieColors.categoryIconFor(
                                          line.categoryId,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        // Full dish name NEVER truncated!
                                        Text(
                                          line.nameAr,
                                          softWrap: true,
                                          style: const TextStyle(
                                            fontSize: 13.8,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text(
                                          line.modsSummaryAr,
                                          softWrap: true,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: FoodieColors.textSecondary,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          P1Formatters.formatMoneyFullPiasters(
                                            line.lineTotalPiasters,
                                          ),
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w900,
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
                                      color: const Color(0xFFF4F6F4),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      children: [
                                        GestureDetector(
                                          onTap: () => _decrementOrSlideRemove(vm, line),
                                          child: Container(
                                            width: 28,
                                            height: 28,
                                            decoration: const BoxDecoration(
                                              color: Colors.white,
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(Icons.remove_rounded, size: 16),
                                          ),
                                        ),
                                        SizedBox(
                                          width: 24,
                                          child: Text(
                                            P1Formatters.toWesternDigits('${line.qty}'),
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        GestureDetector(
                                          onTap: () => vm.incrementCartLine(line.cartLineId),
                                          child: Container(
                                            width: 28,
                                            height: 28,
                                            decoration: const BoxDecoration(
                                              color: Colors.white,
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(Icons.add_rounded, size: 16),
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

                  // 4. Voucher Chips
                  const SizedBox(height: 6),
                  const Text(
                    'كوبونات الخصم المتاحة',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: vm.availableVouchers.map((v) {
                      final active = vm.activeVoucherCode == v.code;
                      final used = vm.isVoucherUsed(v.code);
                      return ChoiceChip(
                        selected: active,
                        label: Text('${v.code} · ${v.badgeAr}'),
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
                  if (preview.voucherNoticeAr != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        preview.voucherNoticeAr!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: FoodieColors.warn,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),

                  // 5. Note to kitchen
                  const SizedBox(height: 12),
                  TextField(
                    controller: _noteCtrl,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'ملاحظة للمطعم أو الدليفري (اختياري)',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),

                  // 6. Full Exact Piaster Financial Summary
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: FoodieColors.border),
                    ),
                    child: Column(
                      children: [
                        _summaryRow('المجموع الفرعي', preview.subtotalPiasters),
                        if (preview.discountPiasters > 0)
                          _summaryRow(
                            'الخصم (${preview.appliedVoucherCode ?? ""})',
                            -preview.discountPiasters,
                            highlight: true,
                          ),
                        _summaryRow(
                          'رسوم التوصيل',
                          preview.deliveryFeePiasters,
                          freeLabel: preview.deliveryFeePiasters == 0,
                        ),
                        const Divider(height: 18),
                        _summaryRow(
                          'الإجمالي النهائي (نقدي عند الاستلام)',
                          preview.totalPiasters,
                          bold: true,
                        ),
                      ],
                    ),
                  ),
                  if (vm.checkoutErrorAr != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      vm.checkoutErrorAr!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: FoodieColors.danger,
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 52,
                    child: ElevatedButton.icon(
                      key: const ValueKey<String>('submit_order_cta_btn'),
                      onPressed: vm.submittingOrder
                          ? null
                          : () => _confirmAndSubmitOrder(context, vm),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: FoodieColors.lime,
                        foregroundColor: FoodieColors.limeInk,
                        elevation: 0,
                        shape: const StadiumBorder(),
                      ),
                      icon: vm.submittingOrder
                          ? const SizedBox(
                              width: 19,
                              height: 19,
                              child: CircularProgressIndicator(strokeWidth: 2.4),
                            )
                          : const Icon(Icons.check_circle_outline_rounded),
                      label: Text(
                        vm.submittingOrder
                            ? 'جارٍ تسجيل الطلب على السيرفر...'
                            : 'تأكيد وإرسال الطلب • ${P1Formatters.formatMoneyFullPiasters(preview.totalPiasters)}',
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
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: bold ? 14 : 12.5,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
              color: bold ? FoodieColors.text : FoodieColors.textSecondary,
            ),
          ),
          Text(
            freeLabel
                ? 'مجاني'
                : P1Formatters.formatMoneyFullPiasters(
                    piasters,
                    alwaysShowCents: bold,
                  ),
            style: TextStyle(
              fontSize: bold ? 15.5 : 13,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w800,
              color: highlight || freeLabel
                  ? FoodieColors.limeText
                  : FoodieColors.text,
            ),
          ),
        ],
      ),
    );
  }
}
