import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../diagnostics/diagnostics_logger.dart';
import '../models/domain_models.dart';

/// Full production Cloudflare Worker endpoint compiled into all 3 apps at build time.
/// `--dart-define=P1_API_URL=...` is strictly reserved for future white-label build-time overrides.
const String kDefaultCloudflareApiUrl = String.fromEnvironment(
  'P1_API_URL',
  defaultValue: 'https://p1-restaurant-api.ma4670156.workers.dev',
);

/// Validates that a compiled server URL is non-empty, HTTPS, and has a complete domain host.
String validateCompiledServerUrl(String raw) {
  var trimmed = raw.trim();
  while (trimmed.endsWith('/')) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  final uri = Uri.tryParse(trimmed);
  if (trimmed.isEmpty ||
      uri == null ||
      uri.scheme.toLowerCase() != 'https' ||
      uri.host.trim().isEmpty ||
      !uri.host.contains('.')) {
    throw StateError(
      'Invalid build-time P1_API_URL: must be a complete https:// domain URL.',
    );
  }
  return trimmed;
}

/// Manages build-time pinned Server Base URL, persisted AuthSession, and local JSON cache.
/// - Runtime server URL editing is completely disabled and removed from production UI.
/// - Any legacy `${storagePrefix}_base_url` stored by older app versions is ignored and purged on load.
class ServerConfigController extends ChangeNotifier {
  final String storagePrefix;
  final DiagnosticsLogger logger;
  final String _compiledBaseUrl;

  AuthSession? _session;
  bool _initialized = false;

  ServerConfigController({
    required this.storagePrefix,
    required this.logger,
    String? buildTimeUrlOverride,
  }) : _compiledBaseUrl = validateCompiledServerUrl(
          buildTimeUrlOverride ?? kDefaultCloudflareApiUrl,
        );

  String get baseUrl => _compiledBaseUrl;
  AuthSession? get session => _session;
  String? get authToken => _session?.token;
  UserModel? get currentUser => _session?.user;
  bool get isLoggedIn => _session != null && _session!.token.isNotEmpty;
  bool get initialized => _initialized;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Migration: unconditionally ignore and purge any stale saved URL from older builds!
      final legacyKey = '${storagePrefix}_base_url';
      if (prefs.containsKey(legacyKey)) {
        await prefs.remove(legacyKey);
        logger.info(
          DiagCategory.cache,
          'ترقية إعدادات الاتصال',
          'تم مسح إعداد قديم محفوظ واعتماد الاتصال السحابي المضمّن وقت البناء',
        );
      }

      final rawSession = prefs.getString('${storagePrefix}_auth_session');
      if (rawSession != null && rawSession.isNotEmpty) {
        final decoded = jsonDecode(rawSession) as Map<String, dynamic>;
        final loaded = AuthSession.fromJson(decoded);
        if (loaded.token.isNotEmpty && loaded.user.id.isNotEmpty) {
          _session = loaded;
        }
      }
      logger.info(
        DiagCategory.cache,
        'تهيئة الجلسة المحلية',
        'حالة الجلسة الحالية: ${isLoggedIn ? "مسجل الدخول" : "غير مسجل"}',
      );
    } catch (e) {
      logger.warn(
        DiagCategory.cache,
        'تعذر قراءة الجلسة المحفوظة',
        'السبب: $e',
      );
    } finally {
      _initialized = true;
      notifyListeners();
    }
  }

  Future<void> saveSession(AuthSession session, {bool persist = true}) async {
    _session = session;
    final prefs = await SharedPreferences.getInstance();
    if (persist) {
      await prefs.setString(
        '${storagePrefix}_auth_session',
        jsonEncode(session.toJson()),
      );
    } else {
      await prefs.remove('${storagePrefix}_auth_session');
    }
    logger.info(
      DiagCategory.auth,
      'تسجيل جلسة دخول',
      'المستخدم: ${session.user.name} (${session.user.role.labelAr})',
    );
    notifyListeners();
  }

  Future<void> updateUser(UserModel updatedUser) async {
    final current = _session;
    if (current == null) return;
    await saveSession(AuthSession(token: current.token, user: updatedUser));
  }

  Future<void> clearSession() async {
    _session = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('${storagePrefix}_auth_session');
    logger.info(DiagCategory.auth, 'تسجيل الخروج', 'تم مسح الجلسة المحلية');
    notifyListeners();
  }

  Future<void> writeJsonCache(String key, Map<String, dynamic> data) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('${storagePrefix}_cache_$key', jsonEncode(data));
    } catch (e) {
      logger.warn(DiagCategory.cache, 'تعذر حفظ الكاش ($key)', '$e');
    }
  }

  Future<void> removeJsonCache(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('${storagePrefix}_cache_$key');
      await prefs.remove('${storagePrefix}_cache_${key}_saved_at');
    } catch (_) {}
  }

  /// Stale-while-revalidate cache write: payload + save timestamp so the UI
  /// can open instantly from the last snapshot and refresh behind it.
  Future<void> writeTimestampedJsonCache(
    String key,
    Map<String, dynamic> data,
  ) async {
    await writeJsonCache(key, data);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        '${storagePrefix}_cache_${key}_saved_at',
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {}
  }

  Future<({Map<String, dynamic> data, int savedAtMs})?> readTimestampedJsonCache(
    String key,
  ) async {
    final data = await readJsonCache(key);
    if (data == null) return null;
    var savedAtMs = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      savedAtMs = prefs.getInt('${storagePrefix}_cache_${key}_saved_at') ?? 0;
    } catch (_) {}
    return (data: data, savedAtMs: savedAtMs);
  }

  Future<Map<String, dynamic>?> readJsonCache(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('${storagePrefix}_cache_$key');
      if (raw == null || raw.isEmpty) return null;
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }
}
