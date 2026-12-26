import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:p1_shared/p1_shared.dart';
import '../../printer/receipt_printer_gateway.dart';
import '../../theme/restaurant_theme.dart';

/// Realistic 80mm thermal paper slip preview modal with direct TCP 9100 print/re-print & copy.
class ThermalReceiptPreviewDialog extends StatelessWidget {
  final ThermalReceiptModel receipt;
  final ReceiptSpoolerController spooler;
  final String? orderId;
  final String? existingJobId;

  const ThermalReceiptPreviewDialog({
    super.key,
    required this.receipt,
    required this.spooler,
    this.orderId,
    this.existingJobId,
  });

  static Future<void> show(
    BuildContext context, {
    required ThermalReceiptModel receipt,
    required ReceiptSpoolerController spooler,
    String? orderId,
    String? existingJobId,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => ThermalReceiptPreviewDialog(
        receipt: receipt,
        spooler: spooler,
        orderId: orderId,
        existingJobId: existingJobId,
      ),
    );
  }

  static ThermalReceiptModel buildFromOrder(OrderModel order, {String printerIp = '', int printerPort = 9100}) {
    if (order.receipt != null) {
      return order.receipt!;
    }
    const divider = '----------------------------------------';
    final lines = <String>[
      '        جولدن جريل - GOLDEN GRILL',
      '  ${order.branchNameAr}',
      '  ${order.branchAddressAr}',
      divider,
      'طلب رقم: ${order.orderNumber}',
      'العميل: ${order.customerName}',
      if (order.customerPhone != null && order.customerPhone!.isNotEmpty)
        'موبايل: ${order.customerPhone}',
      'العنوان: ${order.deliveryLabel} — ${order.deliveryArea}، ${order.deliveryStreet}',
      divider,
    ];
    for (final item in order.items) {
      final lineMoney = P1Formatters.formatMoneyFullPiasters(item.lineTotalPiasters);
      lines.add('${item.qty}x ${item.nameAr}  [$lineMoney]');
      if (item.modsSummaryAr.trim().isNotEmpty && item.modsSummaryAr.trim() != 'عادي') {
        lines.add('   + ${item.modsSummaryAr}');
      }
    }
    if (order.customerNote.trim().isNotEmpty) {
      lines.add(divider);
      lines.add('ملاحظة: ${order.customerNote}');
    }
    lines.add(divider);
    lines.add('المجموع الفرعي: ${P1Formatters.formatMoneyFullPiasters(order.subtotalPiasters)}');
    if (order.discountPiasters > 0) {
      lines.add('الخصم: -${P1Formatters.formatMoneyFullPiasters(order.discountPiasters)}');
    }
    lines.add(
      'التوصيل: ${order.deliveryFeePiasters == 0 ? "مجاني" : P1Formatters.formatMoneyFullPiasters(order.deliveryFeePiasters)}',
    );
    final totalText = P1Formatters.formatMoneyFullPiasters(order.totalPiasters);
    lines.add('الإجمالي المطلوب (نقدي): $totalText');
    lines.add(divider);
    lines.add('  شكرًا لطلبكم من جولدن جريل');

    return ThermalReceiptModel(
      orderNumber: order.orderNumber,
      branchNameAr: order.branchNameAr,
      branchAddressAr: order.branchAddressAr,
      customerName: order.customerName,
      customerPhone: order.customerPhone ?? '',
      deliveryAddressAr: '${order.deliveryLabel} — ${order.deliveryArea}، ${order.deliveryStreet}',
      customerNote: order.customerNote,
      printerIp: printerIp,
      printerPort: printerPort,
      totalEgpText: totalText,
      escPosTextPreview: P1Formatters.toWesternDigits(lines.join('\n')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final previewText = P1Formatters.toWesternDigits(receipt.escPosTextPreview);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 410, maxHeight: 660),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFFFAF9F2),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFDAD6C8), width: 1.4),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.22),
                  blurRadius: 28,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top thermal roll header
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
                  decoration: const BoxDecoration(
                    color: RestaurantBrand.deepOlive,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.receipt_long_rounded,
                        color: RestaurantBrand.lime,
                        size: 21,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              P1Formatters.toWesternDigits(
                                'معاينة إيصال حراري 80mm · ${receipt.orderNumber}',
                              ),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            AnimatedBuilder(
                              animation: spooler,
                              builder: (_, _) {
                                final ip = spooler.configuredIp.isNotEmpty
                                    ? '${spooler.configuredIp}:${spooler.configuredPort}'
                                    : (receipt.printerIp.isNotEmpty
                                        ? '${receipt.printerIp}:${receipt.printerPort}'
                                        : 'لم يُضبط IP الطابعة بعد');
                                return Text(
                                  P1Formatters.toWesternDigits('ESC/POS TCP · $ip'),
                                  style: const TextStyle(
                                    color: Color(0xFFC5D6A7),
                                    fontSize: 11.5,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, color: Colors.white),
                      ),
                    ],
                  ),
                ),

                // Realistic 80mm paper body
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(18),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE5E2D7)),
                      ),
                      child: SelectableText(
                        previewText,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12.8,
                          height: 1.55,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1A1D18),
                        ),
                      ),
                    ),
                  ),
                ),

                // Action footer
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(16)),
                    border: Border(top: BorderSide(color: Color(0xFFE5E2D7))),
                  ),
                  child: AnimatedBuilder(
                    animation: spooler,
                    builder: (ctx, _) {
                      return Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(ctx);
                              await Clipboard.setData(
                                ClipboardData(text: previewText),
                              );
                              messenger.showSnackBar(
                                const SnackBar(
                                  content: Text('تم نسخ نص الإيصال الحراري للحافظة'),
                                ),
                              );
                            },
                            icon: const Icon(Icons.copy_rounded, size: 17),
                            label: const Text(
                              'نسخ',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: spooler.isBusy
                                  ? null
                                  : () async {
                                      final messenger = ScaffoldMessenger.of(ctx);
                                      final PrintJobRecord? job;
                                      if (existingJobId != null) {
                                        job = await spooler.reprintJob(existingJobId!);
                                      } else {
                                        job = await spooler.printReceiptManual(
                                          orderId: orderId,
                                          receipt: receipt,
                                        );
                                      }
                                      if (job != null) {
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(job.statusMessageAr),
                                          ),
                                        );
                                      }
                                    },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: RestaurantBrand.lime,
                                foregroundColor: RestaurantBrand.deepOlive,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: const StadiumBorder(),
                              ),
                              icon: spooler.isBusy
                                  ? const SizedBox(
                                      width: 17,
                                      height: 17,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.print_rounded, size: 19),
                              label: Text(
                                spooler.isBusy
                                    ? 'جارٍ الإرسال للطابعة...'
                                    : 'طباعة على 80mm الآن',
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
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
      ),
    );
  }
}
