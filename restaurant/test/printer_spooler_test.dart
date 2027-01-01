import 'package:flutter_test/flutter_test.dart';
import 'package:p1_restaurant/printer/receipt_printer_gateway.dart';
import 'package:p1_shared/p1_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FlakyPrinter implements ReceiptPrinterGateway {
  int calls = 0;
  bool succeedOnRetry = false;

  @override
  Future<PrinterSendResult> sendEscPosReceipt({
    required String host,
    required int port,
    required ThermalReceiptModel receipt,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    calls++;
    final ok = succeedOnRetry && calls > 1;
    return PrinterSendResult(
      ok: ok,
      latencyMs: 5,
      messageAr: ok ? 'تمت الطباعة' : 'تعذر الاتصال بالطابعة',
    );
  }
}

ThermalReceiptModel _receipt() {
  return const ThermalReceiptModel(
    orderNumber: 'QD-100',
    branchNameAr: 'فرع تجربة قدورة',
    branchAddressAr: 'عنوان تجريبي',
    customerName: 'عميل تجريبي',
    customerPhone: '',
    deliveryAddressAr: 'عنوان تجريبي',
    customerNote: '',
    printerIp: '192.168.1.50',
    printerPort: 9100,
    totalEgpText: '10 جنيه',
    escPosTextPreview: 'QADORA QD-100',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Printer failure is honest, reprint succeeds and counts attempts',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final printer = _FlakyPrinter()..succeedOnRetry = true;
    final spooler = ReceiptSpoolerController(
      printerGateway: printer,
      logger: DiagnosticsLogger(),
      storagePrefix: 'test_printer',
    );
    await spooler.load();
    await spooler.updateEndpoint(ip: '192.168.1.50', port: 9100);

    final failed = await spooler.enqueueOnOrderAccepted(
      orderId: 'ord_1',
      receipt: _receipt(),
    );
    expect(failed.status, PrintJobStatus.failed);
    expect(failed.attempts, 1);

    final reprinted = await spooler.reprintJob(failed.id);
    expect(reprinted, isNotNull);
    expect(reprinted!.status, PrintJobStatus.printed);
    expect(reprinted.attempts, 2);
    expect(printer.calls, 2);
  });

  test('No printer IP spools honestly instead of claiming printed',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final printer = _FlakyPrinter();
    final spooler = ReceiptSpoolerController(
      printerGateway: printer,
      logger: DiagnosticsLogger(),
      storagePrefix: 'test_printer_no_ip',
    );
    await spooler.load();
    const receiptNoIp = ThermalReceiptModel(
      orderNumber: 'QD-101',
      branchNameAr: 'فرع تجربة قدورة',
      branchAddressAr: 'عنوان تجريبي',
      customerName: 'عميل تجريبي',
      customerPhone: '',
      deliveryAddressAr: 'عنوان تجريبي',
      customerNote: '',
      printerIp: '',
      printerPort: 9100,
      totalEgpText: '10 جنيه',
      escPosTextPreview: 'QADORA QD-101',
    );
    final job = await spooler.enqueueOnOrderAccepted(
      orderId: 'ord_2',
      receipt: receiptNoIp,
    );
    expect(job.status, PrintJobStatus.spooledOnly);
    expect(printer.calls, 0);
  });
}
