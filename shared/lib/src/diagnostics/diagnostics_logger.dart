import 'package:flutter/foundation.dart';
import '../formatting/p1_formatters.dart';

enum DiagCategory {
  network,
  auth,
  routing,
  order,
  printer,
  security,
  cache,
  ui,
}

extension DiagCategoryLabel on DiagCategory {
  String get labelAr {
    switch (this) {
      case DiagCategory.network:
        return 'الشبكة';
      case DiagCategory.auth:
        return 'المصادقة';
      case DiagCategory.routing:
        return 'توجيه الفروع';
      case DiagCategory.order:
        return 'الطلبات';
      case DiagCategory.printer:
        return 'الطابعة';
      case DiagCategory.security:
        return 'الأمان';
      case DiagCategory.cache:
        return 'الكاش';
      case DiagCategory.ui:
        return 'الواجهة';
    }
  }
}

enum DiagLevel { info, warn, error }

class DiagEntry {
  final String id;
  final int timestampMs;
  final DiagCategory category;
  final DiagLevel level;
  final String action;
  final String details;

  const DiagEntry({
    required this.id,
    required this.timestampMs,
    required this.category,
    required this.level,
    required this.action,
    required this.details,
  });
}

/// Scrubs JWTs, Bearer tokens, passwords, PINs, OTPs, API keys, and server host URLs
/// before any entry enters memory or is exported from Diagnostics.
class SecretRedactor {
  const SecretRedactor._();

  static final RegExp _bearerRegex = RegExp(
    r'Bearer\s+[A-Za-z0-9\-._~+/]+=*',
    caseSensitive: false,
  );
  static final RegExp _jwtRegex = RegExp(
    r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+',
  );
  static final RegExp _sensitiveJsonFieldRegex = RegExp(
    r'"(password|token|jwt|secret|bootstrapSecret|authorization|delivery_pin|deliveryPin|pin|code|demoCode)"\s*:\s*"[^"]*"',
    caseSensitive: false,
  );
  static final RegExp _sensitiveKeyValRegex = RegExp(
    r'(password|token|secret|api_key|apikey|pin|otp)=([^&\s]+)',
    caseSensitive: false,
  );
  static final RegExp _urlHostRegex = RegExp(
    r'https?://[^\s"<>]+',
    caseSensitive: false,
  );

  static String redact(String raw) {
    var clean = raw;
    clean = clean.replaceAll(_bearerRegex, 'Bearer [REDACTED]');
    clean = clean.replaceAll(_jwtRegex, '[REDACTED_JWT]');
    clean = clean.replaceAllMapped(
      _sensitiveJsonFieldRegex,
      (m) => '"${m.group(1)}":"[REDACTED]"',
    );
    clean = clean.replaceAllMapped(
      _sensitiveKeyValRegex,
      (m) => '${m.group(1)}=[REDACTED]',
    );
    clean = clean.replaceAll(_urlHostRegex, '[CLOUD_ENDPOINT]');
    return P1Formatters.toWesternDigits(clean);
  }
}

/// Categorized in-app diagnostics ring-buffer with strict secret & URL redaction.
class DiagnosticsLogger extends ChangeNotifier {
  final int maxEntries;
  final List<DiagEntry> _entries = <DiagEntry>[];
  int _seq = 0;

  DiagnosticsLogger({this.maxEntries = 250});

  List<DiagEntry> get entries => List<DiagEntry>.unmodifiable(_entries);

  int get errorCount =>
      _entries.where((e) => e.level == DiagLevel.error).length;

  void log({
    required DiagCategory category,
    required DiagLevel level,
    required String action,
    required String details,
  }) {
    _seq++;
    final entry = DiagEntry(
      id: 'dg_${DateTime.now().millisecondsSinceEpoch}_$_seq',
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      category: category,
      level: level,
      action: SecretRedactor.redact(action),
      details: SecretRedactor.redact(details),
    );
    _entries.insert(0, entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
    notifyListeners();
  }

  void info(DiagCategory category, String action, String details) =>
      log(category: category, level: DiagLevel.info, action: action, details: details);

  void warn(DiagCategory category, String action, String details) =>
      log(category: category, level: DiagLevel.warn, action: action, details: details);

  void error(DiagCategory category, String action, String details) =>
      log(category: category, level: DiagLevel.error, action: action, details: details);

  void clear() {
    _entries.clear();
    notifyListeners();
  }

  String exportRedactedReport() {
    final buf = StringBuffer();
    for (final e in _entries) {
      final ts = P1Formatters.formatArabicMonthDate(e.timestampMs);
      buf.writeln(
        '[${e.level.name.toUpperCase()}][${e.category.labelAr}] $ts — ${e.action}: ${e.details}',
      );
    }
    return buf.toString();
  }
}
