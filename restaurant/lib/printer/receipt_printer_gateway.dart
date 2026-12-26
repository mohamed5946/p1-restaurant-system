import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:p1_shared/p1_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum PrintJobStatus {
  printed,
  spooledOnly,
  failed,
  printing;

  String get labelAr {
    switch (this) {
      case PrintJobStatus.printed:
        return 'تمت الطباعة الحرارية';
      case PrintJobStatus.spooledOnly:
        return 'محفوظ في السجل';
      case PrintJobStatus.failed:
        return 'تعذر الاتصال بالطابعة';
      case PrintJobStatus.printing:
        return 'جارٍ الإرسال...';
    }
  }

  static PrintJobStatus fromWire(String raw) {
    switch (raw) {
      case 'printed':
        return PrintJobStatus.printed;
      case 'failed':
        return PrintJobStatus.failed;
      case 'printing':
        return PrintJobStatus.printing;
      default:
        return PrintJobStatus.spooledOnly;
    }
  }
}

class PrinterSendResult {
  final bool ok;
  final int latencyMs;
  final String messageAr;

  const PrinterSendResult({
    required this.ok,
    required this.latencyMs,
    required this.messageAr,
  });
}

class PrintJobRecord {
  final String id;
  final String? orderId;
  final ThermalReceiptModel receipt;
  final String targetIp;
  final int targetPort;
  final PrintJobStatus status;
  final String statusMessageAr;
  final int createdAtMs;
  final int attempts;
  final bool isTestPrint;

  const PrintJobRecord({
    required this.id,
    this.orderId,
    required this.receipt,
    required this.targetIp,
    required this.targetPort,
    required this.status,
    required this.statusMessageAr,
    required this.createdAtMs,
    this.attempts = 1,
    this.isTestPrint = false,
  });

  PrintJobRecord copyWith({
    String? targetIp,
    int? targetPort,
    PrintJobStatus? status,
    String? statusMessageAr,
    int? attempts,
  }) {
    return PrintJobRecord(
      id: id,
      orderId: orderId,
      receipt: receipt,
      targetIp: targetIp ?? this.targetIp,
      targetPort: targetPort ?? this.targetPort,
      status: status ?? this.status,
      statusMessageAr: statusMessageAr ?? this.statusMessageAr,
      createdAtMs: createdAtMs,
      attempts: attempts ?? this.attempts,
      isTestPrint: isTestPrint,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'orderId': orderId,
        'targetIp': targetIp,
        'targetPort': targetPort,
        'status': status.name,
        'statusMessageAr': statusMessageAr,
        'createdAtMs': createdAtMs,
        'attempts': attempts,
        'isTestPrint': isTestPrint,
        'receipt': <String, dynamic>{
          'orderNumber': receipt.orderNumber,
          'branchNameAr': receipt.branchNameAr,
          'branchAddressAr': receipt.branchAddressAr,
          'customerName': receipt.customerName,
          'customerPhone': receipt.customerPhone,
          'deliveryAddressAr': receipt.deliveryAddressAr,
          'customerNote': receipt.customerNote,
          'printerIp': receipt.printerIp,
          'printerPort': receipt.printerPort,
          'totalEgpText': receipt.totalEgpText,
          'escPosTextPreview': receipt.escPosTextPreview,
        },
      };

  factory PrintJobRecord.fromJson(Map<String, dynamic> j) {
    return PrintJobRecord(
      id: (j['id'] ?? '').toString(),
      orderId: j['orderId']?.toString(),
      targetIp: (j['targetIp'] ?? '').toString(),
      targetPort: ((j['targetPort'] ?? 9100) as num).toInt(),
      status: PrintJobStatus.fromWire((j['status'] ?? 'spooledOnly').toString()),
      statusMessageAr: (j['statusMessageAr'] ?? '').toString(),
      createdAtMs: ((j['createdAtMs'] ?? 0) as num).toInt(),
      attempts: ((j['attempts'] ?? 1) as num).toInt(),
      isTestPrint: j['isTestPrint'] == true,
      receipt: ThermalReceiptModel.fromJson(
        Map<String, dynamic>.from((j['receipt'] as Map?) ?? const {}),
      ),
    );
  }
}

/// SOLID Dependency Inversion & Open-Closed Principle (DIP + OCP):
/// Abstract thermal printer transport contract so LAN TCP 9100 ESC/POS, USB/Bluetooth bridges,
/// or deterministic test doubles plug in without changing ReceiptSpoolerController or UI.
abstract class ReceiptPrinterGateway {
  Future<PrinterSendResult> sendEscPosReceipt({
    required String host,
    required int port,
    required ThermalReceiptModel receipt,
    Duration timeout = const Duration(seconds: 4),
  });
}

/// Real raw TCP socket implementation for 80mm ESC/POS network thermal printers (port 9100).
class TcpEscPosPrinterService implements ReceiptPrinterGateway {
  final DiagnosticsLogger logger;

  const TcpEscPosPrinterService({required this.logger});

  /// Builds raw ESC/POS byte stream:
  /// - Initialize printer: 0x1B 0x40 (ESC @)
  /// - Right alignment for Arabic RTL receipt lines: 0x1B 0x61 0x02
  /// - UTF-8 encoded Western-digit receipt lines + feed lines
  /// - Paper feed & full cut: 0x1D 0x56 0x41 0x10 (GS V A 16)
  static Uint8List buildEscPosPayload(ThermalReceiptModel receipt) {
    final builder = BytesBuilder(copy: false);
    // ESC @ (Initialize printer)
    builder.add(const <int>[0x1B, 0x40]);
    // ESC a 2 (Right-align text for Arabic kitchen receipt)
    builder.add(const <int>[0x1B, 0x61, 0x02]);

    final cleanPreview = P1Formatters.toWesternDigits(
      receipt.escPosTextPreview.trim().isNotEmpty
          ? receipt.escPosTextPreview
          : _buildFallbackReceiptText(receipt),
    );
    final normalizedLines = cleanPreview.replaceAll('\r\n', '\n');
    builder.add(utf8.encode('$normalizedLines\n\n\n\n'));

    // GS V A 0x10 (Feed & full cut on 80mm thermal cutter)
    builder.add(const <int>[0x1D, 0x56, 0x41, 0x10]);
    return builder.toBytes();
  }

  static String _buildFallbackReceiptText(ThermalReceiptModel r) {
    const divider = '----------------------------------------';
    return <String>[
      '        جولدن جريل - GOLDEN GRILL',
      r.branchNameAr,
      r.branchAddressAr,
      divider,
      'طلب رقم: ${r.orderNumber}',
      'العميل: ${r.customerName}',
      if (r.customerPhone.isNotEmpty) 'موبايل: ${r.customerPhone}',
      'العنوان: ${r.deliveryAddressAr}',
      if (r.customerNote.trim().isNotEmpty) 'ملاحظة: ${r.customerNote}',
      divider,
      'الإجمالي النقدي: ${r.totalEgpText}',
      divider,
    ].join('\n');
  }

  @override
  Future<PrinterSendResult> sendEscPosReceipt({
    required String host,
    required int port,
    required ThermalReceiptModel receipt,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final cleanHost = P1Formatters.toWesternDigits(host).trim();
    if (cleanHost.isEmpty) {
      const msg = 'لم يتم إدخال عنوان IP لطابعة الفرع بعد';
      logger.warn(
        DiagCategory.printer,
        'تخطي الطباعة المباشرة (${receipt.orderNumber})',
        msg,
      );
      return const PrinterSendResult(ok: false, latencyMs: 0, messageAr: msg);
    }
    if (port < 1 || port > 65535) {
      final msg = P1Formatters.toWesternDigits('رقم المنفذ غير صالح ($port) — الافتراضي 9100');
      logger.error(DiagCategory.printer, 'منفذ طابعة غير صالح', msg);
      return PrinterSendResult(ok: false, latencyMs: 0, messageAr: msg);
    }

    final sw = Stopwatch()..start();
    Socket? socket;
    try {
      final payload = buildEscPosPayload(receipt);
      socket = await Socket.connect(cleanHost, port, timeout: timeout);
      socket.add(payload);
      await socket.flush().timeout(timeout);
      await socket.close().timeout(timeout);
      sw.stop();

      final msg = P1Formatters.toWesternDigits(
        'تمت طباعة الإيصال ${receipt.orderNumber} على $cleanHost:$port في ${sw.elapsedMilliseconds}ms',
      );
      logger.info(
        DiagCategory.printer,
        'طباعة ESC/POS ناجحة (${receipt.orderNumber})',
        msg,
      );
      return PrinterSendResult(
        ok: true,
        latencyMs: sw.elapsedMilliseconds,
        messageAr: msg,
      );
    } on SocketException catch (e) {
      sw.stop();
      socket?.destroy();
      final msg = P1Formatters.toWesternDigits(
        'تعذر الوصول للطابعة $cleanHost:$port على شبكة الفرع (${e.message})',
      );
      logger.error(
        DiagCategory.printer,
        'خطأ Socket طابعة (${receipt.orderNumber})',
        msg,
      );
      return PrinterSendResult(
        ok: false,
        latencyMs: sw.elapsedMilliseconds,
        messageAr: msg,
      );
    } on TimeoutException {
      sw.stop();
      socket?.destroy();
      final msg = P1Formatters.toWesternDigits(
        'انتهت مهلة الاتصال بالطابعة $cleanHost:$port بعد ${timeout.inSeconds} ثوانٍ — تأكد من تشغيل الطابعة على نفس الـ Wi-Fi/LAN',
      );
      logger.error(
        DiagCategory.printer,
        'مهلة طابعة منتهية (${receipt.orderNumber})',
        msg,
      );
      return PrinterSendResult(
        ok: false,
        latencyMs: sw.elapsedMilliseconds,
        messageAr: msg,
      );
    } catch (e) {
      sw.stop();
      socket?.destroy();
      final msg = P1Formatters.toWesternDigits(
        'خطأ أثناء إرسال أمر ESC/POS إلى $cleanHost:$port: $e',
      );
      logger.error(
        DiagCategory.printer,
        'فشل طباعة غير متوقع (${receipt.orderNumber})',
        msg,
      );
      return PrinterSendResult(
        ok: false,
        latencyMs: sw.elapsedMilliseconds,
        messageAr: msg,
      );
    }
  }
}

/// Manages automatic receipt spooling upon order acceptance, printer IP/Port preferences,
/// 80mm thermal slip history, manual re-printing, and hardware test prints.
class ReceiptSpoolerController extends ChangeNotifier {
  static const int maxStoredJobs = 50;

  static const List<String> hardwareRequirementsAr = <String>[
    'طابعة إيصالات حرارية مقاس 80mm تدعم أوامر ESC/POS القياسية (مثل Epson TM-T20III أو Xprinter XP-N160II).',
    'اتصال الطابعة والتابلت/الموبايل على نفس راوتر الفرع المحلي (LAN Ethernet أو Wi-Fi) مع تثبيت Static IP للطابعة.',
    'فتح منفذ الطباعة المباشر Raw TCP Port 9100 (الافتراضي في كل طابعات الشبكة الحرارية).',
    'عند الضغط على «قبول وطباعة» يتم حفظ الإيصال فورًا في السجل وإرساله عبر TCP مع أمر القص التلقائي بدون تجميد الشاشة.',
  ];

  final ReceiptPrinterGateway printerGateway;
  final DiagnosticsLogger logger;
  final String storagePrefix;

  bool _autoPrintOnAccept = true;
  String _configuredIp = '';
  int _configuredPort = 9100;
  bool _isBusy = false;
  int _seq = 0;
  final List<PrintJobRecord> _jobs = <PrintJobRecord>[];

  ReceiptSpoolerController({
    required this.printerGateway,
    required this.logger,
    this.storagePrefix = 'p1_rest_printer',
  });

  bool get autoPrintOnAccept => _autoPrintOnAccept;
  String get configuredIp => _configuredIp;
  int get configuredPort => _configuredPort;
  bool get isBusy => _isBusy;
  List<PrintJobRecord> get jobs => List<PrintJobRecord>.unmodifiable(_jobs);
  PrintJobRecord? get lastJob => _jobs.isEmpty ? null : _jobs.first;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _autoPrintOnAccept =
          prefs.getBool('${storagePrefix}_auto_print') ?? true;
      _configuredIp =
          P1Formatters.toWesternDigits(prefs.getString('${storagePrefix}_ip') ?? '').trim();
      _configuredPort = prefs.getInt('${storagePrefix}_port') ?? 9100;

      final rawJobs = prefs.getString('${storagePrefix}_jobs');
      if (rawJobs != null && rawJobs.isNotEmpty) {
        final decoded = jsonDecode(rawJobs);
        if (decoded is List) {
          _jobs
            ..clear()
            ..addAll(
              decoded.map(
                (e) => PrintJobRecord.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ),
              ),
            );
        }
      }
    } catch (e) {
      logger.warn(DiagCategory.printer, 'تعذر تحميل سجل الطابعة', '$e');
    }
    notifyListeners();
  }

  /// Syncs branch-configured printer IP/Port from server if local IP is empty or matches branch update.
  void syncFromBranch(BranchModel branch, {bool overwriteExisting = false}) {
    final branchIp = P1Formatters.toWesternDigits(branch.printerIp).trim();
    final branchPort = branch.printerPort > 0 ? branch.printerPort : 9100;
    var changed = false;

    if (branchIp.isNotEmpty && (_configuredIp.isEmpty || overwriteExisting)) {
      if (_configuredIp != branchIp) {
        _configuredIp = branchIp;
        changed = true;
      }
    }
    if (overwriteExisting || _configuredPort <= 0) {
      if (_configuredPort != branchPort) {
        _configuredPort = branchPort;
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  Future<void> setAutoPrintOnAccept(bool enabled) async {
    _autoPrintOnAccept = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('${storagePrefix}_auto_print', enabled);
    } catch (_) {}
  }

  Future<void> updateEndpoint({
    required String ip,
    required int port,
  }) async {
    _configuredIp = P1Formatters.toWesternDigits(ip).trim();
    _configuredPort = (port >= 1 && port <= 65535) ? port : 9100;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('${storagePrefix}_ip', _configuredIp);
      await prefs.setInt('${storagePrefix}_port', _configuredPort);
      logger.info(
        DiagCategory.printer,
        'حفظ إعدادات الطابعة الحرارية',
        'العنوان: ${_configuredIp.isEmpty ? "غير محدد" : _configuredIp}:$_configuredPort',
      );
    } catch (e) {
      logger.warn(DiagCategory.printer, 'تعذر حفظ عنوان الطابعة', '$e');
    }
  }

  /// Automatically triggered whenever a branch accepts an order!
  Future<PrintJobRecord> enqueueOnOrderAccepted({
    required String orderId,
    required ThermalReceiptModel receipt,
    String? fallbackBranchIp,
    int? fallbackBranchPort,
  }) async {
    final targetIp = _resolveTargetIp(receipt, fallbackBranchIp);
    final targetPort = _resolveTargetPort(receipt, fallbackBranchPort);
    _seq++;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final jobId = 'prt_${nowMs}_$_seq';

    if (!_autoPrintOnAccept || targetIp.isEmpty) {
      final msg = !_autoPrintOnAccept
          ? 'تم حفظ الإيصال في السجل (الطباعة التلقائية متوقفة — يمكنك الطباعة يدويًا)'
          : 'تم حفظ الإيصال في السجل — أضف عنوان IP للطابعة (منفذ 9100) للطباعة المباشرة';
      final record = PrintJobRecord(
        id: jobId,
        orderId: orderId,
        receipt: receipt,
        targetIp: targetIp,
        targetPort: targetPort,
        status: PrintJobStatus.spooledOnly,
        statusMessageAr: msg,
        createdAtMs: nowMs,
      );
      _insertJob(record);
      logger.info(
        DiagCategory.printer,
        'حفظ إيصال طلب مقبول (${receipt.orderNumber})',
        msg,
      );
      await _persistJobs();
      return record;
    }

    final pendingRecord = PrintJobRecord(
      id: jobId,
      orderId: orderId,
      receipt: receipt,
      targetIp: targetIp,
      targetPort: targetPort,
      status: PrintJobStatus.printing,
      statusMessageAr: P1Formatters.toWesternDigits(
        'جارٍ الإرسال إلى $targetIp:$targetPort...',
      ),
      createdAtMs: nowMs,
    );
    _isBusy = true;
    _insertJob(pendingRecord);
    notifyListeners();

    final sendRes = await printerGateway.sendEscPosReceipt(
      host: targetIp,
      port: targetPort,
      receipt: receipt,
    );

    final completed = pendingRecord.copyWith(
      status: sendRes.ok ? PrintJobStatus.printed : PrintJobStatus.failed,
      statusMessageAr: sendRes.messageAr,
    );
    _replaceJob(completed);
    _isBusy = false;
    notifyListeners();
    await _persistJobs();
    return completed;
  }

  Future<PrintJobRecord> printReceiptManual({
    String? orderId,
    required ThermalReceiptModel receipt,
    bool isTestPrint = false,
  }) async {
    final targetIp = _resolveTargetIp(receipt, null);
    final targetPort = _resolveTargetPort(receipt, null);
    _seq++;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final jobId = 'prt_${nowMs}_$_seq';

    final initial = PrintJobRecord(
      id: jobId,
      orderId: orderId,
      receipt: receipt,
      targetIp: targetIp,
      targetPort: targetPort,
      status: PrintJobStatus.printing,
      statusMessageAr: 'جارٍ إرسال أمر الطباعة الحرارية...',
      createdAtMs: nowMs,
      isTestPrint: isTestPrint,
    );
    _isBusy = true;
    _insertJob(initial);
    notifyListeners();

    final sendRes = await printerGateway.sendEscPosReceipt(
      host: targetIp,
      port: targetPort,
      receipt: receipt,
    );

    final updated = initial.copyWith(
      status: sendRes.ok
          ? PrintJobStatus.printed
          : (targetIp.isEmpty ? PrintJobStatus.spooledOnly : PrintJobStatus.failed),
      statusMessageAr: sendRes.messageAr,
    );
    _replaceJob(updated);
    _isBusy = false;
    notifyListeners();
    await _persistJobs();
    return updated;
  }

  Future<PrintJobRecord?> reprintJob(String jobId) async {
    final idx = _jobs.indexWhere((j) => j.id == jobId);
    if (idx < 0) {
      return null;
    }
    final existing = _jobs[idx];
    final targetIp = _configuredIp.isNotEmpty
        ? _configuredIp
        : existing.targetIp;
    final targetPort = _configuredPort > 0
        ? _configuredPort
        : existing.targetPort;

    _isBusy = true;
    _jobs[idx] = existing.copyWith(
      targetIp: targetIp,
      targetPort: targetPort,
      status: PrintJobStatus.printing,
      statusMessageAr: 'جارٍ إعادة إرسال الإيصال للطابعة...',
      attempts: existing.attempts + 1,
    );
    notifyListeners();

    final sendRes = await printerGateway.sendEscPosReceipt(
      host: targetIp,
      port: targetPort,
      receipt: existing.receipt,
    );

    final finished = _jobs[idx].copyWith(
      status: sendRes.ok
          ? PrintJobStatus.printed
          : (targetIp.isEmpty ? PrintJobStatus.spooledOnly : PrintJobStatus.failed),
      statusMessageAr: sendRes.messageAr,
    );
    _jobs[idx] = finished;
    _isBusy = false;
    notifyListeners();
    await _persistJobs();
    return finished;
  }

  Future<PrintJobRecord> runTestPrint({
    required String branchNameAr,
    required String branchAddressAr,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final formattedNow = P1Formatters.formatArabicMonthDate(nowMs);
    final endpointText = _configuredIp.isEmpty
        ? 'معاينة محلية (لم يُحدد IP)'
        : '$_configuredIp:$_configuredPort';
    const divider = '----------------------------------------';
    final preview = P1Formatters.toWesternDigits(
      <String>[
        '        جولدن جريل - GOLDEN GRILL',
        '  $branchNameAr',
        '  $branchAddressAr',
        divider,
        '*** إيصال اختبار طابعة المطبخ 80mm ***',
        'التوقيت: $formattedNow',
        'نقطة الاتصال: $endpointText',
        'البروتوكول: Raw TCP Socket ESC/POS',
        divider,
        '1x ساندوتش جولدن سموك برجر  [165 جنيه]',
        '   + صوص شيدر مدخن إضافي',
        '1x بطاطس كريسبي بالتوابل    [45 جنيه]',
        divider,
        'الإجمالي التجريبي: 210 جنيه',
        divider,
        '  الطابعة جاهزة لاستقبال طلبات المطبخ',
      ].join('\n'),
    );

    final testReceipt = ThermalReceiptModel(
      orderNumber: 'TEST-9100',
      branchNameAr: branchNameAr,
      branchAddressAr: branchAddressAr,
      customerName: 'اختبار تشغيل المطبخ',
      customerPhone: '01000000000',
      deliveryAddressAr: branchAddressAr,
      customerNote: 'فحص اتصال الطابعة الحرارية وقص الورق التلقائي',
      printerIp: _configuredIp,
      printerPort: _configuredPort,
      totalEgpText: '210 جنيه',
      escPosTextPreview: preview,
    );

    return printReceiptManual(
      receipt: testReceipt,
      isTestPrint: true,
    );
  }

  Future<void> clearHistory() async {
    _jobs.clear();
    notifyListeners();
    await _persistJobs();
  }

  String _resolveTargetIp(ThermalReceiptModel receipt, String? fallbackIp) {
    if (_configuredIp.trim().isNotEmpty) {
      return _configuredIp.trim();
    }
    if (receipt.printerIp.trim().isNotEmpty) {
      return P1Formatters.toWesternDigits(receipt.printerIp).trim();
    }
    return P1Formatters.toWesternDigits(fallbackIp ?? '').trim();
  }

  int _resolveTargetPort(ThermalReceiptModel receipt, int? fallbackPort) {
    if (_configuredPort > 0) {
      return _configuredPort;
    }
    if (receipt.printerPort > 0) {
      return receipt.printerPort;
    }
    return (fallbackPort != null && fallbackPort > 0) ? fallbackPort : 9100;
  }

  void _insertJob(PrintJobRecord record) {
    _jobs.insert(0, record);
    if (_jobs.length > maxStoredJobs) {
      _jobs.removeRange(maxStoredJobs, _jobs.length);
    }
    notifyListeners();
  }

  void _replaceJob(PrintJobRecord updated) {
    final idx = _jobs.indexWhere((j) => j.id == updated.id);
    if (idx >= 0) {
      _jobs[idx] = updated;
    } else {
      _insertJob(updated);
    }
  }

  Future<void> _persistJobs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(_jobs.map((j) => j.toJson()).toList());
      await prefs.setString('${storagePrefix}_jobs', encoded);
    } catch (_) {}
  }
}
