import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../diagnostics/diagnostics_logger.dart';
import '../models/domain_models.dart';

const String kDefaultCloudflareApiUrl = String.fromEnvironment(
  'P1_API_URL',
  defaultValue: 'https://p1-restaurant-api.ma4670156.workers.dev',
);

/// Manages editable Cloudflare Server Base URL, persisted AuthSession, and local JSON cache.
/// Allows Selena to set the live Cloudflare Worker URL directly inside any app without rebuilding.
class ServerConfigController extends ChangeNotifier {
  final String storagePrefix;
  final DiagnosticsLogger logger;

  String _baseUrl = kDefaultCloudflareApiUrl;
  AuthSession? _session;
  bool _initialized = false;

  ServerConfigController({
    required this.storagePrefix,
    required this.logger,
  });

  String get baseUrl => _baseUrl;
  AuthSession? get session => _session;
  String? get authToken => _session?.token;
  UserModel? get currentUser => _session?.user;
  bool get isLoggedIn => _session != null && _session!.token.isNotEmpty;
  bool get initialized => _initialized;

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.isEmpty) return kDefaultCloudflareApiUrl;
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'https://$trimmed';
    }
    return trimmed;
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedUrl = prefs.getString('${storagePrefix}_base_url');
      if (savedUrl != null && savedUrl.trim().isNotEmpty) {
        _baseUrl = normalizeBaseUrl(savedUrl);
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
        'تهيئة الإعدادات المحلية',
        'تم تحميل رابط السيرفر ($_baseUrl) وحالة الجلسة (${isLoggedIn ? "مسجل" : "زائر"})',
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

  Future<void> updateBaseUrl(String nextUrl) async {
    final normalized = normalizeBaseUrl(nextUrl);
    _baseUrl = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('${storagePrefix}_base_url', normalized);
    logger.info(
      DiagCategory.network,
      'تحديث عنوان السيرفر',
      'العنوان الجديد: $normalized',
    );
    notifyListeners();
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
