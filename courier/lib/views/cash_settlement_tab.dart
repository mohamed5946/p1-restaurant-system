import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/courier_palette.dart';
import '../view_models/courier_view_model.dart';

class CashSettlementTab extends StatefulWidget {
  final CourierViewModel viewModel;

  const CashSettlementTab({
    super.key,
    required this.viewModel,
  });

  @override
  State<CashSettlementTab> createState() => _CashSettlementTabState();
}

class _CashSettlementTabState extends State<CashSettlementTab> {
  final TextEditingController _notesCtrl = TextEditingController();
  final FirstEntryRegistry _unsettledRegistry = FirstEntryRegistry();
  final FirstEntryRegistry _historyRegistry = FirstEntryRegistry();

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitSettlement() async {
    FocusScope.of(context).unfocus();
    final ok = await widget.viewModel.submitEndOfDaySettlement(
      notes: _notesCtrl.text,
    );
    if (!mounted) return;
    if (ok) {
      _notesCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: CourierPalette.successGreen,
          content: Text('تم تسجيل تسوية نهاية اليوم وتصفير النقدية المعلقة'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final summary = vm.cashSummary;
    final unsettledCash = summary?.unsettledCashPiasters ?? 0;
    final unsettledCount = summary?.unsettledOrdersCount ?? 0;
    final unsettledOrders =
        summary?.unsettledOrders ?? const <Map<String, dynamic>>[];
    final settlements =
        summary?.settlements ?? const <CourierSettlementModel>[];

    return RefreshIndicator(
      color: CourierPalette.forestInk,
      backgroundColor: CourierPalette.limeVolt,
      onRefresh: vm.refreshCashSummary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 116),
        children: [
          // 1. Big Hero Unsettled COD Ledger Card
          Container(
            padding: const EdgeInsets.all(20),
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
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: CourierPalette.limeVolt,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.account_balance_wallet_rounded,
                        color: CourierPalette.limeInk,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'عهدة النقدية المحصّلة (غير المسوّاة)',
                            style: TextStyle(
                              color: Color(0xFFC5D5B5),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'دفتر تحصيل الدفع عند الاستلام',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'تحديث دفتر النقدية',
                      onPressed: vm.isCashBusy ? null : vm.refreshCashSummary,
                      icon: const Icon(
                        Icons.refresh_rounded,
                        color: CourierPalette.limeVolt,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  key: const ValueKey<String>('unsettled_cash_amount_text'),
                  P1Formatters.formatMoneyFullPiasters(unsettledCash),
                  style: const TextStyle(
                    color: CourierPalette.limeVolt,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  P1Formatters.toWesternDigits(
                    'عدد الطلبات المسلّمة بانتظار التسوية: $unsettledCount طلبات',
                  ),
                  style: const TextStyle(
                    color: Color(0xFFD5E2C8),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 2. End-of-Day Settlement Submission Card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: CourierPalette.cardDecoration(radius: 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'تسوية نهاية الوردية',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w900,
                    color: CourierPalette.bodyInk,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'عند تسليم النقدية المحصّلة لخزنة الفرع، سجّل التسوية لتصفير العهدة وحفظ الإيصال في السجل.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: CourierPalette.mutedInk,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey<String>('settlement_notes_input'),
                  controller: _notesCtrl,
                  enabled: !vm.isSettling,
                  maxLines: 2,
                  minLines: 1,
                  decoration: const InputDecoration(
                    hintText:
                        'ملاحظات الوردية (اختياري — مثال: تسليم لخزنة فرع مدينة نصر)',
                    prefixIcon: Icon(Icons.edit_note_rounded),
                  ),
                ),
                if (vm.settlementErrorAr != null &&
                    vm.settlementErrorAr!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: CourierPalette.dangerWash,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Text(
                      P1Formatters.toWesternDigits(vm.settlementErrorAr!),
                      style: const TextStyle(
                        color: CourierPalette.dangerInk,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
                if (vm.settlementSuccessAr != null &&
                    vm.settlementSuccessAr!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: CourierPalette.successWash,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: CourierPalette.successBorder),
                    ),
                    child: Text(
                      vm.settlementSuccessAr!,
                      style: const TextStyle(
                        color: CourierPalette.successGreen,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  height: 50,
                  child: ElevatedButton.icon(
                    key: const ValueKey<String>('submit_settlement_btn'),
                    onPressed: (unsettledCount <= 0 || vm.isSettling)
                        ? null
                        : _submitSettlement,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: CourierPalette.limeVolt,
                      foregroundColor: CourierPalette.limeInk,
                      disabledBackgroundColor: const Color(0xFFE4E8DF),
                      disabledForegroundColor: const Color(0xFF8C9588),
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    icon: vm.isSettling
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: CourierPalette.limeInk,
                            ),
                          )
                        : const Icon(Icons.task_alt_rounded),
                    label: Text(
                      vm.isSettling
                          ? 'جارٍ تسجيل التسوية...'
                          : 'تسجيل تسوية نهاية اليوم',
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
          const SizedBox(height: 18),

          // 3. Unsettled Delivered Orders List (verifying customer phone is redacted!)
          Text(
            P1Formatters.toWesternDigits(
              'الطلبات المسلّمة غير المسوّاة (${unsettledOrders.length})',
            ),
            style: const TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w900,
              color: CourierPalette.bodyInk,
            ),
          ),
          const SizedBox(height: 10),
          if (unsettledOrders.isEmpty)
            Container(
              padding: const EdgeInsets.all(18),
              decoration: CourierPalette.cardDecoration(radius: 18),
              child: const Row(
                children: [
                  Icon(
                    Icons.check_circle_outline_rounded,
                    color: CourierPalette.mossGreen,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'لا توجد مبالغ نقدية معلقة حاليًا — جميع الطلبات المسلّمة تمت تسويتها.',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: CourierPalette.secondaryInk,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            ...List<Widget>.generate(unsettledOrders.length, (idx) {
              final row = unsettledOrders[idx];
              final id = (row['id'] ?? 'unsettled_$idx').toString();
              final orderNo =
                  (row['order_number'] ?? row['orderNumber'] ?? '').toString();
              final customerName =
                  (row['customer_name'] ?? row['customerName'] ?? '')
                      .toString();
              final area =
                  (row['delivery_area'] ?? row['deliveryArea'] ?? '')
                      .toString();
              final totalPiasters =
                  ((row['total_piasters'] ?? row['totalPiasters'] ?? 0) as num)
                      .toInt();
              final deliveredAt =
                  ((row['delivered_at'] ?? row['deliveredAt'] ?? 0) as num)
                      .toInt();
              final rawPhone = row['customer_phone'] ?? row['customerPhone'];
              final phoneHidden =
                  row['customerPhoneRedacted'] == true ||
                  rawPhone == null ||
                  rawPhone.toString().trim().isEmpty;

              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: FirstEntryStaggerItem(
                  itemKey: 'unsettled_$id',
                  index: idx,
                  registry: _unsettledRegistry,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: CourierPalette.cardDecoration(radius: 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: CourierPalette.forestInk,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                P1Formatters.toWesternDigits(orderNo),
                                style: const TextStyle(
                                  color: CourierPalette.limeVolt,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                customerName,
                                softWrap: true,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: CourierPalette.bodyInk,
                                ),
                              ),
                            ),
                            Text(
                              P1Formatters.formatMoneyFullPiasters(
                                totalPiasters,
                              ),
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w900,
                                color: CourierPalette.mossGreen,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '$area · ${P1Formatters.formatArabicMonthDate(deliveredAt)}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: CourierPalette.mutedInk,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(
                              phoneHidden
                                  ? Icons.privacy_tip_outlined
                                  : Icons.shield_outlined,
                              size: 15,
                              color: CourierPalette.mossGreen,
                            ),
                            const SizedBox(width: 6),
                            const Expanded(
                              child: Text(
                                'مخفي بعد التسليم لحماية خصوصية العميل',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: CourierPalette.secondaryInk,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),

          const SizedBox(height: 18),

          // 4. Past Settlements History List with Arabic Month Dates
          Text(
            P1Formatters.toWesternDigits(
              'سجل التسويات السابقة (${settlements.length})',
            ),
            style: const TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w900,
              color: CourierPalette.bodyInk,
            ),
          ),
          const SizedBox(height: 10),
          if (settlements.isEmpty)
            Container(
              padding: const EdgeInsets.all(18),
              decoration: CourierPalette.cardDecoration(radius: 18),
              child: const Text(
                'لم يتم تسجيل تسويات سابقة بعد في هذا الحساب.',
                style: TextStyle(
                  fontSize: 13,
                  color: CourierPalette.mutedInk,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          else
            ...List<Widget>.generate(settlements.length, (idx) {
              final s = settlements[idx];
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: FirstEntryStaggerItem(
                  itemKey: 'settlement_${s.id}',
                  index: idx,
                  registry: _historyRegistry,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: CourierPalette.cardDecoration(radius: 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.receipt_long_rounded,
                              size: 19,
                              color: CourierPalette.forestInk,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                P1Formatters.formatArabicMonthDate(s.createdAt),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: CourierPalette.bodyInk,
                                ),
                              ),
                            ),
                            Text(
                              P1Formatters.formatMoneyFullPiasters(
                                s.collectedCashPiasters,
                              ),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: CourierPalette.forestInk,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          P1Formatters.toWesternDigits(
                            'عدد الطلبات المسوّاة: ${s.ordersCount} طلبات',
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: CourierPalette.mutedInk,
                          ),
                        ),
                        if (s.notes.trim().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'ملاحظة: ${s.notes}',
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 12,
                              color: CourierPalette.secondaryInk,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
