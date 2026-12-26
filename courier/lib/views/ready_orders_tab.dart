import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/courier_palette.dart';
import '../view_models/courier_view_model.dart';

class ReadyOrdersTab extends StatefulWidget {
  final CourierViewModel viewModel;

  const ReadyOrdersTab({
    super.key,
    required this.viewModel,
  });

  @override
  State<ReadyOrdersTab> createState() => _ReadyOrdersTabState();
}

class _ReadyOrdersTabState extends State<ReadyOrdersTab> {
  final FirstEntryRegistry _staggerRegistry = FirstEntryRegistry();

  int _countTotalItems(OrderModel order) {
    if (order.items.isEmpty) return 1;
    var sum = 0;
    for (final line in order.items) {
      sum += line.qty > 0 ? line.qty : 1;
    }
    return sum;
  }

  Future<void> _handlePickup(BuildContext context, OrderModel order) async {
    final ok = await widget.viewModel.pickupOrder(order.id);
    if (!context.mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            P1Formatters.toWesternDigits(
              'تم استلام الطلب ${order.orderNumber} — توجه للعميل الآن',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final user = vm.currentUser;
    final activeOrder = vm.activeOrder;
    final orders = vm.readyOrders;

    return RefreshIndicator(
      color: CourierPalette.forestInk,
      backgroundColor: CourierPalette.limeVolt,
      onRefresh: () => vm.refreshOrdersOnly(silent: false),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top Duty Header Card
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
                          color: CourierPalette.forestInk.withValues(
                            alpha: 0.18,
                          ),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: CourierPalette.limeVolt,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(
                                Icons.sports_motorsports_rounded,
                                color: CourierPalette.limeInk,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'كابتن التوصيل',
                                    style: TextStyle(
                                      color: Color(0xFFC5D5B5),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  // Full courier name — never truncated!
                                  Text(
                                    user?.name ?? 'كابتن جولدن جريل',
                                    softWrap: true,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 17.5,
                                      fontWeight: FontWeight.w900,
                                      height: 1.25,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton.filledTonal(
                              key: const ValueKey<String>(
                                'courier_gps_refresh_btn',
                              ),
                              tooltip: 'تحديث الموقع عبر GPS',
                              onPressed: vm.isGpsBusy
                                  ? null
                                  : () => vm.refreshGpsAndOrders(),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.14,
                                ),
                                foregroundColor: CourierPalette.limeVolt,
                              ),
                              icon: vm.isGpsBusy
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.1,
                                        color: CourierPalette.limeVolt,
                                      ),
                                    )
                                  : const Icon(Icons.my_location_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // Duty Presence Bar with P1AnimatedToggle (zero ON/OFF or شغال/مقفول text!)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.sensors_rounded,
                                color: CourierPalette.limeVolt,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'استقبال الطلبات الجاهزة',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              P1AnimatedToggle(
                                key: const ValueKey<String>(
                                  'courier_online_toggle',
                                ),
                                value: vm.isOnline,
                                semanticLabel: 'استقبال الطلبات الجاهزة',
                                onChanged: vm.isPresenceBusy
                                    ? null
                                    : (next) => vm.toggleOnlinePresence(next),
                              ),
                            ],
                          ),
                        ),

                        if (vm.gpsStatusAr != null ||
                            (vm.currentLat != null &&
                                vm.currentLng != null)) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              const Icon(
                                Icons.place_outlined,
                                size: 15,
                                color: Color(0xFFC5D5B5),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  P1Formatters.toWesternDigits(
                                    vm.gpsStatusAr ??
                                        'الإحداثيات الحالية: ${vm.currentLat!.toStringAsFixed(4)}, ${vm.currentLng!.toStringAsFixed(4)}',
                                  ),
                                  style: const TextStyle(
                                    color: Color(0xFFD5E2C8),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Active Order Warning Banner (strict single-active-order enforcement)
                  if (activeOrder != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      key: const ValueKey<String>(
                        'active_order_blocking_banner',
                      ),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: CourierPalette.amberWash,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: CourierPalette.amberWarn,
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                color: CourierPalette.amberWarn,
                                size: 22,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  P1Formatters.toWesternDigits(
                                    'لديك طلب نشط حاليًا — سلّمه أولًا لاستلام طلب جديد (${activeOrder.orderNumber})',
                                  ),
                                  style: const TextStyle(
                                    color: CourierPalette.amberInk,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 40,
                            child: ElevatedButton.icon(
                              key: const ValueKey<String>(
                                'jump_to_active_delivery_btn',
                              ),
                              onPressed: () => vm.setTab(1),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: CourierPalette.forestInk,
                                foregroundColor: CourierPalette.limeVolt,
                                elevation: 0,
                                shape: const StadiumBorder(),
                              ),
                              icon: const Icon(
                                Icons.navigation_rounded,
                                size: 17,
                              ),
                              label: const Text(
                                'الانتقال للتوصيل الحالي',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  if (vm.operationErrorAr != null &&
                      vm.operationErrorAr!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: CourierPalette.dangerWash,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: CourierPalette.dangerRed.withValues(
                            alpha: 0.45,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: CourierPalette.dangerRed,
                            size: 20,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              P1Formatters.toWesternDigits(
                                vm.operationErrorAr!,
                              ),
                              style: const TextStyle(
                                color: CourierPalette.dangerInk,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: vm.clearOperationError,
                            icon: const Icon(Icons.close_rounded, size: 18),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Text(
                        P1Formatters.toWesternDigits(
                          'الطلبات الجاهزة للاستلام (${orders.length})',
                        ),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: CourierPalette.bodyInk,
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: vm.isLoadingOrders
                            ? null
                            : () => vm.refreshOrdersOnly(silent: false),
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: const Text(
                          'تحديث',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          if (vm.isLoadingOrders && orders.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: CircularProgressIndicator(
                  color: CourierPalette.forestInk,
                ),
              ),
            )
          else if (orders.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 96),
                child: GuidedEmptyState(
                  icon: Icons.inventory_2_outlined,
                  titleAr: 'لا توجد طلبات جاهزة على الكاونتر الآن',
                  subtitleAr:
                      'بمجرد أن يجهز أحد فروع جولدن جريل طلبًا جديدًا سيظهر هنا فورًا مرتبًا حسب قربك من الفرع.',
                  actionLabelAr: 'تحديث الطلبات الجاهزة',
                  onAction: () => vm.refreshOrdersOnly(silent: false),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 112),
              sliver: SliverList.separated(
                itemCount: orders.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final order = orders[index];
                  final distKm = order.pickupDistanceKm ?? order.distanceKm;
                  final itemCount = _countTotalItems(order);
                  final isPickingThis = vm.pickingUpOrderId == order.id;

                  return FirstEntryStaggerItem(
                    itemKey: 'ready_${order.id}',
                    index: index,
                    registry: _staggerRegistry,
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: CourierPalette.cardDecoration(radius: 22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Top row: Order Number + Pickup Distance + COD Compact Money
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: CourierPalette.forestInk,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  P1Formatters.toWesternDigits(
                                    order.orderNumber,
                                  ),
                                  style: const TextStyle(
                                    color: CourierPalette.limeVolt,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: CourierPalette.limeWash,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.near_me_rounded,
                                      size: 13.5,
                                      color: CourierPalette.forestInk,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      P1Formatters.toWesternDigits(
                                        '${distKm.toStringAsFixed(1)} كم',
                                      ),
                                      style: const TextStyle(
                                        color: CourierPalette.forestInk,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Spacer(),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  const Text(
                                    'تحصيل نقدي',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: CourierPalette.mutedInk,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    P1Formatters.formatMoneyCompactPiasters(
                                      order.totalPiasters,
                                    ),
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
                          const SizedBox(height: 14),

                          // Pickup Branch details
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.storefront_rounded,
                                size: 20,
                                color: CourierPalette.forestInk,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      order.branchNameAr,
                                      softWrap: true,
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w800,
                                        color: CourierPalette.bodyInk,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      order.branchAddressAr,
                                      softWrap: true,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: CourierPalette.mutedInk,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child: Divider(
                              height: 1,
                              color: CourierPalette.borderSubtle,
                            ),
                          ),

                          // Destination Area & Item Count
                          Row(
                            children: [
                              const Icon(
                                Icons.location_on_outlined,
                                size: 19,
                                color: CourierPalette.mossGreen,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  'الوجهة: ${order.deliveryArea}',
                                  softWrap: true,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: CourierPalette.secondaryInk,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: CourierPalette.surfaceMuted,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: CourierPalette.borderSubtle,
                                  ),
                                ),
                                child: Text(
                                  P1Formatters.toWesternDigits(
                                    '$itemCount أصناف',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: CourierPalette.secondaryInk,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),

                          // Large ergonomic Pickup Button
                          SizedBox(
                            height: 48,
                            child: ElevatedButton.icon(
                              key: ValueKey<String>(
                                'pickup_order_${order.id}',
                              ),
                              onPressed:
                                  (vm.hasActiveOrder ||
                                      !vm.isOnline ||
                                      vm.pickingUpOrderId != null)
                                  ? null
                                  : () => _handlePickup(context, order),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: CourierPalette.limeVolt,
                                foregroundColor: CourierPalette.limeInk,
                                disabledBackgroundColor: const Color(
                                  0xFFE4E8DF,
                                ),
                                disabledForegroundColor: const Color(
                                  0xFF8C9588,
                                ),
                                elevation: 0,
                                shape: const StadiumBorder(),
                              ),
                              icon: isPickingThis
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: CourierPalette.limeInk,
                                      ),
                                    )
                                  : const Icon(Icons.hail_rounded),
                              label: Text(
                                isPickingThis
                                    ? 'جارٍ تثبيت الاستلام...'
                                    : 'استلام الطلب',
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
                },
              ),
            ),
        ],
      ),
    );
  }
}
