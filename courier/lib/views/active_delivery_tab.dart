import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/courier_palette.dart';
import '../view_models/courier_view_model.dart';
import '../widgets/delivery_pin_pad.dart';

const List<String> _failureReasonPresets = <String>[
  'العميل لا يرد على الهاتف أو الجرس',
  'العنوان غير صحيح أو تعذر الوصول للموقع',
  'العميل رفض استلام الطلب عند الباب',
  'سبب تشغيلي آخر',
];

/// Qadora Courier Active Delivery Screen structured after `01-courier-active-delivery.png`
/// in Royal Purple & Gold:
/// - Purple header + `خرج للتوصيل` (or `راجع للفرع`) status badge
/// - Dark purple COD amount & `#QD-...` order number card
/// - Customer details, address, landmark, customer note, Call button (ONLY during `out_for_delivery`),
///   Open Customer Location in Google Maps button, and full order items/add-ons/notes snapshot
/// - 4 empty PIN boxes (never prefilled, zero test-fill button) + golden confirm delivery & COD button
/// - Soft rose-red Failed Delivery & Return to Branch button with mandatory reason modal
/// - Locked Return-to-Branch screen when `status == returningToBranch` until branch confirms receipt
class ActiveDeliveryTab extends StatelessWidget {
  static final GlobalKey _pinCardKey = GlobalKey();
  final CourierViewModel viewModel;

  const ActiveDeliveryTab({
    super.key,
    required this.viewModel,
  });

  Future<void> _openMaps(
    BuildContext context, {
    required double? lat,
    required double? lng,
    required String fallbackQuery,
  }) async {
    final opened = await ExternalLauncher.openGoogleMaps(
      lat: lat,
      lng: lng,
      fallbackAddressQuery: fallbackQuery,
    );
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم نسخ موقع الخريطة للحافظة لفتحه مباشرة'),
        ),
      );
    }
  }

  Future<void> _callCustomer(BuildContext context, String phone) async {
    final launched = await ExternalLauncher.dialPhone(phone);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            P1Formatters.toWesternDigits(
              'تم نسخ رقم العميل ($phone) للحافظة',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _openFailedDeliverySheet(
    BuildContext context,
    OrderModel active,
  ) async {
    String selectedReason = _failureReasonPresets.first;
    final noteCtrl = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setSheet) => Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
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
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: CourierPalette.borderSubtle,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: CourierPalette.dangerWash,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.assignment_return_rounded,
                          color: CourierPalette.dangerRed,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          P1Formatters.toWesternDigits(
                            'فشل توصيل الطلب #${active.orderNumber} وإرجاعه للفرع',
                          ),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: CourierPalette.bodyInk,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'اختر سبب فشل التوصيل (إلزامي). سيتحول الطلب إلى «راجع للفرع»، ويظل حسابك مرتبطًا به حتى يؤكد موظف الفرع استلام المرتجع، ولن يُضاف مبلغه لعهدتك.',
                    style: TextStyle(
                      fontSize: 12.2,
                      color: CourierPalette.mutedInk,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ..._failureReasonPresets.map((reason) {
                    final isSelected = selectedReason == reason;
                    return GestureDetector(
                      onTap: () => setSheet(() => selectedReason = reason),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? CourierPalette.dangerWash
                              : CourierPalette.surfaceMuted,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSelected
                                ? CourierPalette.dangerRed
                                : CourierPalette.borderSubtle,
                            width: isSelected ? 1.6 : 1.1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isSelected
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_off_rounded,
                              size: 19,
                              color: isSelected
                                  ? CourierPalette.dangerRed
                                  : CourierPalette.mutedInk,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                reason,
                                style: TextStyle(
                                  fontSize: 13.2,
                                  fontWeight: isSelected
                                      ? FontWeight.w900
                                      : FontWeight.w600,
                                  color: CourierPalette.bodyInk,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 6),
                  TextField(
                    key: const ValueKey<String>('failed_delivery_note_field'),
                    controller: noteCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'ملاحظة إضافية للفرع والإدارة (اختياري)',
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      key: const ValueKey<String>(
                        'confirm_failed_delivery_submit_btn',
                      ),
                      onPressed: viewModel.isReportingFailure
                          ? null
                          : () async {
                              final nav = Navigator.of(ctx);
                              final ok = await viewModel.reportFailedDelivery(
                                reason: selectedReason,
                                note: noteCtrl.text,
                              );
                              if (ok && ctx.mounted) {
                                nav.pop();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      backgroundColor:
                                          CourierPalette.nightPurple,
                                      content: Text(
                                        P1Formatters.toWesternDigits(
                                          'تم تسجيل إرجاع الطلب #${active.orderNumber} — توجه لـ ${active.branchNameAr} لتسليم المرتجع',
                                        ),
                                      ),
                                    ),
                                  );
                                }
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: CourierPalette.dangerRed,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.undo_rounded),
                      label: const Text(
                        'تأكيد بدء إرجاع الطلب للفرع',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    noteCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = viewModel.activeOrder;
    final recentDelivered = viewModel.lastDeliveredOrder;

    if (active == null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 112),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (recentDelivered != null) ...[
              _RecentlyDeliveredSummaryCard(order: recentDelivered),
              const SizedBox(height: 18),
            ],
            GuidedEmptyState(
              icon: Icons.two_wheeler_rounded,
              titleAr: 'لا توجد توصيلة نشطة حاليًا',
              subtitleAr:
                  'اختر طلبًا جاهزًا من تبويب «طلبات جاهزة» لبدء رحلة التوصيل وعرض موقع العميل المثبت.',
              actionLabelAr: 'استعراض الطلبات الجاهزة',
              onAction: () => viewModel.setTab(0),
            ),
          ],
        ),
      );
    }

    final isReturning = active.status == OrderStatus.returningToBranch;
    final showCustomerPhone =
        active.status == OrderStatus.outForDelivery &&
        !active.customerPhoneRedacted &&
        active.customerPhone != null &&
        active.customerPhone!.trim().isNotEmpty;

    final exactCodText = P1Formatters.formatMoneyFullPiasters(
      active.totalPiasters,
    );

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Qadora Royal Purple Header + Active Status Pill + Dark COD Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[
                  CourierPalette.royalPurple,
                  CourierPalette.deepPurple,
                ],
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: CourierPalette.royalPurple.withValues(alpha: 0.22),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const QadoraBrandMark(size: 38),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'برنامج مندوب الدليفري · ${viewModel.currentUser?.name ?? "قدورة"}',
                            style: const TextStyle(
                              color: Color(0xFFDCD3EE),
                              fontSize: 11.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Text(
                            'التوصيلة الحالية',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 17.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isReturning
                            ? CourierPalette.dangerRed
                            : CourierPalette.gold,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        active.status.labelAr,
                        style: TextStyle(
                          color: isReturning
                              ? Colors.white
                              : CourierPalette.goldInk,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Dark Night-Purple COD & Order Number Card
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: CourierPalette.nightPurple,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: CourierPalette.gold.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isReturning
                                  ? 'حالة التحصيل النقدي للمرتجع'
                                  : 'المبلغ المطلوب تحصيله نقدًا (COD)',
                              style: const TextStyle(
                                color: Color(0xFFDCD3EE),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              isReturning ? '0.00 ج.م (مرتجع للفرع)' : exactCodText,
                              style: TextStyle(
                                color: isReturning
                                    ? Colors.white
                                    : CourierPalette.gold,
                                fontSize: 21,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          P1Formatters.toWesternDigits('#${active.orderNumber}'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // If Order is Returning to Branch -> Show Locked Return Screen!
          if (isReturning) ...[
            Container(
              key: const ValueKey<String>('returning_to_branch_locked_card'),
              padding: const EdgeInsets.all(18),
              decoration: CourierPalette.cardDecoration(
                borderColor: CourierPalette.dangerRed,
                borderWidth: 1.7,
                radius: 22,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: CourierPalette.dangerWash,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.assignment_return_rounded,
                          color: CourierPalette.dangerRed,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'الطلب راجع للفرع — بانتظار تأكيد الاستلام',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: CourierPalette.dangerInk,
                              ),
                            ),
                            Text(
                              'فرع الإرجاع: ${active.branchNameAr}',
                              style: const TextStyle(
                                fontSize: 12.8,
                                fontWeight: FontWeight.w800,
                                color: CourierPalette.bodyInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: CourierPalette.dangerWash,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'سبب الفشل المسجل: ${active.failureReason.isNotEmpty ? active.failureReason : "تعذر التسليم"}',
                          style: const TextStyle(
                            fontSize: 12.8,
                            fontWeight: FontWeight.w900,
                            color: CourierPalette.dangerInk,
                          ),
                        ),
                        if (active.failureNote.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'ملاحظة: ${active.failureNote}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: CourierPalette.secondaryInk,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'سلّم الطلب المرتجع لموظف الفرع ليضغط «تأكيد استلام المرتجع» من شاشة الفرع. بعد تأكيد الفرع فقط يتحرر حسابك لاستلام طلب جديد، ولن يُحتسب أي كاش في عهدتك.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: CourierPalette.secondaryInk,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const _RedactedPhonePrivacyBadge(
                    labelAr: 'تم إخفاء رقم العميل فور تسجيل فشل التوصيل',
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 46,
                    child: ElevatedButton.icon(
                      onPressed: () => _openMaps(
                        context,
                        lat: active.branchLat,
                        lng: active.branchLng,
                        fallbackQuery:
                            '${active.branchNameAr} ${active.branchAddressAr}',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: CourierPalette.royalPurple,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.storefront_rounded, size: 18),
                      label: const Text(
                        'فتح موقع الفرع على الخرائط لتسليم المرتجع',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 46,
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>(
                        'refresh_return_confirmation_btn',
                      ),
                      onPressed: viewModel.isLoadingOrders
                          ? null
                          : () => viewModel.refreshWorkspace(silent: false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: CourierPalette.royalPurple,
                        side: const BorderSide(
                          color: CourierPalette.royalPurple,
                          width: 1.5,
                        ),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text(
                        'تحديث حالة تأكيد الفرع للمرتجع',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            // 2. Customer Destination, Landmark, Note, Call & Google Maps Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: CourierPalette.cardDecoration(radius: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: CourierPalette.purpleWash,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: const Icon(
                          Icons.person_pin_circle_rounded,
                          color: CourierPalette.royalPurple,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'بيانات العميل وعنوان التسليم',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: CourierPalette.mutedInk,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              active.customerName,
                              softWrap: true,
                              style: const TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w900,
                                color: CourierPalette.bodyInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (showCustomerPhone)
                        ElevatedButton.icon(
                          key: const ValueKey<String>('call_customer_btn'),
                          onPressed: () =>
                              _callCustomer(context, active.customerPhone!),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: CourierPalette.purpleWash,
                            foregroundColor: CourierPalette.royalPurple,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            shape: const StadiumBorder(),
                          ),
                          icon: const Icon(Icons.call_rounded, size: 17),
                          label: const Text(
                            'اتصال',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Address & Landmark Box
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: CourierPalette.surfaceMuted,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: CourierPalette.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${active.deliveryLabel.isNotEmpty ? "${active.deliveryLabel} · " : ""}${active.deliveryArea}',
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 13.2,
                            fontWeight: FontWeight.w900,
                            color: CourierPalette.royalPurple,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          active.deliveryStreet,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: CourierPalette.bodyInk,
                            height: 1.45,
                          ),
                        ),
                        if (active.deliveryLandmark.trim().isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.flag_outlined,
                                size: 15,
                                color: CourierPalette.royalPurple,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  'علامة مميزة: ${active.deliveryLandmark}',
                                  softWrap: true,
                                  style: const TextStyle(
                                    fontSize: 12.2,
                                    fontWeight: FontWeight.w800,
                                    color: CourierPalette.royalPurple,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Customer Order Note Box
                  if (active.customerNote.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: CourierPalette.goldWash,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: CourierPalette.gold.withValues(alpha: 0.6),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.sticky_note_2_outlined,
                            size: 18,
                            color: CourierPalette.goldInk,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'ملاحظة العميل: ${active.customerNote}',
                              softWrap: true,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: CourierPalette.goldInk,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 44,
                          child: ElevatedButton.icon(
                            key: const ValueKey<String>(
                              'navigate_customer_map_btn',
                            ),
                            onPressed: () => _openMaps(
                              context,
                              lat: active.deliveryLat,
                              lng: active.deliveryLng,
                              fallbackQuery:
                                  '${active.deliveryStreet}, ${active.deliveryArea}',
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: CourierPalette.royalPurple,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: const StadiumBorder(),
                            ),
                            icon: const Icon(
                              Icons.location_searching_rounded,
                              size: 18,
                            ),
                            label: const Text(
                              'موقع العميل في الخرائط',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 44,
                        child: OutlinedButton.icon(
                          key: const ValueKey<String>('open_branch_map_btn'),
                          onPressed: () => _openMaps(
                            context,
                            lat: active.branchLat,
                            lng: active.branchLng,
                            fallbackQuery:
                                '${active.branchNameAr} ${active.branchAddressAr}',
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: CourierPalette.royalPurple,
                            side: const BorderSide(
                              color: CourierPalette.borderSubtle,
                              width: 1.4,
                            ),
                            shape: const StadiumBorder(),
                          ),
                          icon: const Icon(Icons.storefront_rounded, size: 17),
                          label: const Text(
                            'الفرع',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!showCustomerPhone) ...[
                    const SizedBox(height: 10),
                    const _RedactedPhonePrivacyBadge(),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 3. Full Order Items, Selected Add-ons & Notes Snapshot
            Container(
              padding: const EdgeInsets.all(16),
              decoration: CourierPalette.cardDecoration(radius: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'محتويات الطلب من ${active.branchNameAr}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      color: CourierPalette.bodyInk,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...active.items.map((line) {
                    final mods = line.modsSummaryAr.trim();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: CourierPalette.purpleWash,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              P1Formatters.toWesternDigits('${line.qty}×'),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: CourierPalette.royalPurple,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  line.nameAr,
                                  softWrap: true,
                                  style: const TextStyle(
                                    fontSize: 13.2,
                                    fontWeight: FontWeight.w800,
                                    color: CourierPalette.bodyInk,
                                  ),
                                ),
                                if (mods.isNotEmpty)
                                  Text(
                                    'الإضافات: $mods',
                                    softWrap: true,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: CourierPalette.mutedInk,
                                    ),
                                  ),
                                if (line.itemNote.isNotEmpty)
                                  Text(
                                    'ملاحظة: ${line.itemNote}',
                                    softWrap: true,
                                    style: const TextStyle(
                                      fontSize: 11.3,
                                      fontWeight: FontWeight.w700,
                                      color: CourierPalette.royalPurple,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Text(
                            P1Formatters.formatMoneyFullPiasters(
                              line.lineTotalPiasters,
                            ),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: CourierPalette.secondaryInk,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  const Divider(height: 16, color: CourierPalette.borderSubtle),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'الإجمالي المطلوب تحصيله نقدًا',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                            color: CourierPalette.bodyInk,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          exactCodText,
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w900,
                            color: CourierPalette.royalPurple,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 4. 4-Digit Delivery Confirmation Section (Always starts empty, zero prefill!)
            DeliveryPinConfirmationCard(
              key: _pinCardKey,
              cashToCollectPiasters: active.totalPiasters,
              isSubmitting: viewModel.isDeliveringPin,
              errorMessageAr: viewModel.pinErrorAr,
              onPinEdited: viewModel.clearPinError,
              onSubmitPin: (pin) async {
                final orderNo = active.orderNumber;
                final ok = await viewModel.confirmDeliveryWithPin(pin);
                if (ok && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: CourierPalette.successGreen,
                      content: Text(
                        P1Formatters.toWesternDigits(
                          'تم تسليم الطلب #$orderNo وتحصيل $exactCodText · تم إخفاء رقم العميل',
                        ),
                      ),
                    ),
                  );
                }
                return ok;
              },
            ),
            if (viewModel.geofenceRejection != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const ValueKey<String>('geofence_guidance_banner'),
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: CourierPalette.dangerWash,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: CourierPalette.dangerRed.withValues(alpha: 0.45)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.social_distance_rounded,
                            color: CourierPalette.dangerRed, size: 20),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'لسه بعيد عن دبوس التسليم',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              color: CourierPalette.dangerInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      viewModel.geofenceRejection!.guidanceAr,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: CourierPalette.dangerInk,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'لو العميل استلم فعلًا والدبوس غلط، كلّم مسؤول الفرع يقدر يتمم التسليم من عنده بسبب مسجل. ولو التسليم فشل، زر إرجاع الطلب للفرع تحت متاح.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),

            // 5. Failed Delivery & Return Order to Branch Action
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                key: const ValueKey<String>('report_failed_delivery_btn'),
                onPressed:
                    (viewModel.isDeliveringPin || viewModel.isReportingFailure)
                        ? null
                        : () => _openFailedDeliverySheet(context, active),
                style: OutlinedButton.styleFrom(
                  foregroundColor: CourierPalette.dangerRed,
                  backgroundColor: CourierPalette.dangerWash,
                  side: const BorderSide(
                    color: CourierPalette.dangerRed,
                    width: 1.4,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                icon: const Icon(Icons.undo_rounded, size: 19),
                label: const Text(
                  'فشل التوصيل وإرجاع الطلب للفرع',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
          ],
        ],
            ),
          ),
        ),
        if (!isReturning)
          QadoraStickyActionBar(
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: ElevatedButton.icon(
                      key: const ValueKey<String>('sticky_finish_delivery_btn'),
                      onPressed: viewModel.isDeliveringPin
                          ? null
                          : () {
                              final pinContext = _pinCardKey.currentContext;
                              if (pinContext != null) {
                                Scrollable.ensureVisible(
                                  pinContext,
                                  duration: const Duration(milliseconds: 420),
                                  curve: Curves.easeOutCubic,
                                  alignment: 0.15,
                                );
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: CourierPalette.gold,
                        foregroundColor: CourierPalette.goldInk,
                        elevation: 0,
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.pin_outlined, size: 19),
                      label: const Text(
                        'إنهاء التوصيل بالكود',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 50,
                  child: OutlinedButton.icon(
                    key: const ValueKey<String>('sticky_failed_delivery_btn'),
                    onPressed:
                        (viewModel.isDeliveringPin ||
                                viewModel.isReportingFailure)
                            ? null
                            : () => _openFailedDeliverySheet(context, active),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: CourierPalette.dangerRed,
                      backgroundColor: CourierPalette.dangerWash,
                      side: const BorderSide(
                        color: CourierPalette.dangerRed,
                        width: 1.4,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.undo_rounded, size: 18),
                    label: const Text(
                      'فشل التوصيل',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _RecentlyDeliveredSummaryCard extends StatelessWidget {
  final OrderModel order;

  const _RecentlyDeliveredSummaryCard({required this.order});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('recently_delivered_summary_card'),
      padding: const EdgeInsets.all(16),
      decoration: CourierPalette.cardDecoration(
        borderColor: CourierPalette.successBorder,
        borderWidth: 1.5,
        radius: 20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: CourierPalette.successWash,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: CourierPalette.successGreen,
                  size: 21,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  P1Formatters.toWesternDigits(
                    'تم تسليم الطلب #${order.orderNumber} بنجاح',
                  ),
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w900,
                    color: CourierPalette.successGreen,
                  ),
                ),
              ),
              Text(
                P1Formatters.formatMoneyFullPiasters(order.totalPiasters),
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w900,
                  color: CourierPalette.bodyInk,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'العميل: ${order.customerName} · ${order.deliveryArea}',
            softWrap: true,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: CourierPalette.secondaryInk,
            ),
          ),
          const SizedBox(height: 10),
          const _RedactedPhonePrivacyBadge(),
        ],
      ),
    );
  }
}

class _RedactedPhonePrivacyBadge extends StatelessWidget {
  final String labelAr;

  const _RedactedPhonePrivacyBadge({
    this.labelAr = 'رقم العميل مخفي بعد انتهاء التوصيل لحماية الخصوصية',
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('customer_phone_redacted_badge'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: CourierPalette.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: CourierPalette.borderSubtle),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.privacy_tip_outlined,
            size: 17,
            color: CourierPalette.royalPurple,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              labelAr,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: CourierPalette.secondaryInk,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
