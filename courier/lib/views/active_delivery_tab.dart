import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/courier_palette.dart';
import '../view_models/courier_view_model.dart';
import '../widgets/delivery_pin_pad.dart';

class ActiveDeliveryTab extends StatelessWidget {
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
          content: Text('تم نسخ رابط موقع الخريطة للحافظة لفتحه مباشرة'),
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
              titleAr: 'لا يوجد طلب قيد التوصيل حاليًا',
              subtitleAr:
                  'اختر طلبًا جاهزًا من تبويب «طلبات جاهزة» لبدء رحلة التوصيل وعرض موقع العميل المثبت.',
              actionLabelAr: 'استعراض الطلبات الجاهزة',
              onAction: () => viewModel.setTab(0),
            ),
          ],
        ),
      );
    }

    final showCustomerPhone =
        active.status == OrderStatus.outForDelivery &&
        !active.customerPhoneRedacted &&
        active.customerPhone != null &&
        active.customerPhone!.trim().isNotEmpty;

    final exactCodText = P1Formatters.formatMoneyFullPiasters(
      active.totalPiasters,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 116),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Hero Active Delivery & COD Banner
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[
                  CourierPalette.forestInk,
                  CourierPalette.forestMid,
                ],
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: CourierPalette.forestInk.withValues(alpha: 0.20),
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
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: CourierPalette.limeVolt,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        P1Formatters.toWesternDigits(active.orderNumber),
                        style: const TextStyle(
                          color: CourierPalette.limeInk,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        active.status.labelAr,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        P1Formatters.toWesternDigits(
                          '${active.etaMinutes} دقيقة',
                        ),
                        style: const TextStyle(
                          color: CourierPalette.limeVolt,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: CourierPalette.limeVolt.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.payments_rounded,
                        color: CourierPalette.limeVolt,
                        size: 24,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'المبلغ النقدي المطلوب تحصيله (COD)',
                          style: TextStyle(
                            color: Color(0xFFD5E2C8),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        exactCodText,
                        style: const TextStyle(
                          color: CourierPalette.limeVolt,
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 2. Branch Pickup Card with 1-tap Google Maps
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
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: CourierPalette.limeWash,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.storefront_rounded,
                        color: CourierPalette.forestInk,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'فرع الاستلام',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: CourierPalette.mutedInk,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            active.branchNameAr,
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                              color: CourierPalette.bodyInk,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            active.branchAddressAr,
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: CourierPalette.secondaryInk,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const ValueKey<String>('open_branch_map_btn'),
                  onPressed: () => _openMaps(
                    context,
                    lat: active.branchLat,
                    lng: active.branchLng,
                    fallbackQuery:
                        '${active.branchNameAr} ${active.branchAddressAr}',
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: CourierPalette.forestInk,
                    side: const BorderSide(
                      color: CourierPalette.borderSubtle,
                      width: 1.4,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.map_outlined, size: 18),
                  label: const Text(
                    'موقع الفرع على الخريطة',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 3. Customer Destination & Contact Card (full name & address never truncated!)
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
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: CourierPalette.limeWash,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.person_pin_circle_rounded,
                        color: CourierPalette.forestInk,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'بيانات العميل وعنوان التسليم الكامل',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: CourierPalette.mutedInk,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          // Full customer name — never truncated!
                          Text(
                            active.customerName,
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w900,
                              color: CourierPalette.bodyInk,
                              height: 1.3,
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
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: CourierPalette.forestInk,
                        ),
                      ),
                      const SizedBox(height: 4),
                      // Full street & building details — never truncated!
                      Text(
                        active.deliveryStreet,
                        softWrap: true,
                        style: const TextStyle(
                          fontSize: 13.5,
                          color: CourierPalette.bodyInk,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),

                if (active.customerNote.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: CourierPalette.amberWash,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: CourierPalette.amberWarn.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.sticky_note_2_outlined,
                          size: 18,
                          color: CourierPalette.amberWarn,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'ملاحظة العميل: ${active.customerNote}',
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: CourierPalette.amberInk,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 14),

                // 1-tap Navigate to Customer's Pinned Map Location
                SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    key: const ValueKey<String>('navigate_customer_map_btn'),
                    onPressed: () => _openMaps(
                      context,
                      lat: active.deliveryLat,
                      lng: active.deliveryLng,
                      fallbackQuery:
                          '${active.deliveryStreet}, ${active.deliveryArea}',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: CourierPalette.forestInk,
                      foregroundColor: CourierPalette.limeVolt,
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.assistant_navigation, size: 19),
                    label: const Text(
                      'التنقل لموقع العميل المثبت على الخريطة',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // 1-tap Call Customer ONLY while outForDelivery; otherwise masked!
                if (showCustomerPhone)
                  SizedBox(
                    height: 46,
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('call_customer_btn'),
                      onPressed: () =>
                          _callCustomer(context, active.customerPhone!),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: CourierPalette.mossGreen,
                        side: const BorderSide(
                          color: CourierPalette.mossGreen,
                          width: 1.6,
                        ),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.phone_in_talk_rounded, size: 18),
                      label: Text(
                        P1Formatters.toWesternDigits(
                          'اتصال بالعميل (${active.customerPhone})',
                        ),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  )
                else
                  const _RedactedPhonePrivacyBadge(),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 4. Order Items Summary Checklist
          Container(
            padding: const EdgeInsets.all(16),
            decoration: CourierPalette.cardDecoration(radius: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'محتويات الطلب وتفاصيل الفاتورة',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: CourierPalette.bodyInk,
                  ),
                ),
                const SizedBox(height: 10),
                ...active.items.map((line) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: CourierPalette.limeWash,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            P1Formatters.toWesternDigits('${line.qty}x'),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: CourierPalette.forestInk,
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
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: CourierPalette.bodyInk,
                                ),
                              ),
                              if (line.modsSummaryAr.trim().isNotEmpty)
                                Text(
                                  line.modsSummaryAr,
                                  softWrap: true,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: CourierPalette.mutedInk,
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
                    const Text(
                      'إجمالي النقدية المطلوب تحصيلها',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        color: CourierPalette.bodyInk,
                      ),
                    ),
                    Text(
                      exactCodText,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                        color: CourierPalette.mossGreen,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 5. 4-Digit Delivery Confirmation Section
          DeliveryPinConfirmationCard(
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
                        'تم تسليم الطلب $orderNo بنجاح وتحصيل $exactCodText · تم إخفاء رقم العميل',
                      ),
                    ),
                  ),
                );
              }
              return ok;
            },
          ),
        ],
      ),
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
                    'تم تسليم الطلب ${order.orderNumber} بنجاح',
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
  const _RedactedPhonePrivacyBadge();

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
      child: const Row(
        children: [
          Icon(
            Icons.privacy_tip_outlined,
            size: 17,
            color: CourierPalette.mossGreen,
          ),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'مخفي بعد التسليم لحماية خصوصية العميل',
              style: TextStyle(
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
