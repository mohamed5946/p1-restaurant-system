import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../contracts/gateways.dart';
import '../diagnostics/diagnostics_logger.dart';
import '../models/domain_models.dart';
import '../ui/qadora_brand.dart';

/// Urgent in-app / local-notification presenter.
///
/// Uses the native Android notification channel implemented in each app's
/// MainActivity (no third-party plugin, so no core-library desugaring and
/// no Windows breakage). On Windows / unsupported platforms it degrades to
/// the audible + haptic cue only. Payloads never carry the delivery PIN or
/// the customer phone number.
class QadoraLocalAlerts {
  static const MethodChannel _channel =
      MethodChannel('com.mohamed.p1/notifications');

  const QadoraLocalAlerts._();

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Requests POST_NOTIFICATIONS on Android 13+ (no-op elsewhere).
  static Future<bool> requestPermission() async {
    if (!_isAndroid) return false;
    try {
      final granted =
          await _channel.invokeMethod<bool>('requestNotificationPermission');
      return granted == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> showUrgent({
    required String titleAr,
    required String bodyAr,
    String soundKey = 'urgent_order',
    String? orderId,
  }) async {
    await QadoraAlertCue.play(soundKey);
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('showUrgentNotification', <String, dynamic>{
        'title': titleAr,
        'body': bodyAr,
        // Only the order id travels in the payload — never PIN/phone.
        'orderId': orderId ?? '',
      });
    } catch (_) {
      // Notification permission denied / channel unavailable: the audible
      // cue above already fired; never crash the order flow for this.
    }
  }

  /// Convenience for a realtime event: title/body come from the server
  /// event (already free of PIN/phone by contract).
  static Future<void> showForEvent(RealtimeEventModel event) {
    return showUrgent(
      titleAr: event.titleAr.isEmpty ? 'قدورة — تحديث طلب' : event.titleAr,
      bodyAr: event.bodyAr,
      soundKey: event.soundKey,
      orderId: event.orderId,
    );
  }
}

/// FCM-ready push-token registration seam.
///
/// The Firebase packages are intentionally NOT bundled yet: there is no
/// google-services.json / GoogleService-Info.plist in the repo, and
/// firebase_messaging has no Windows implementation, so initialising it
/// unguarded would break the restaurant Windows build. When Firebase is
/// configured, wire `FirebaseMessaging.instance.getToken()` +
/// `onTokenRefresh` into [attachTokenSource] behind a platform guard
/// (Android/iOS only) — registration, refresh, and logout deletion below
/// already handle the rest.
class PushTokenRegistrar {
  final RealtimeEventsGateway? gateway;
  final DiagnosticsLogger logger;
  final String platform;

  PushTokenRegistrar({
    required this.gateway,
    required this.logger,
    String? platform,
  }) : platform = platform ?? _defaultPlatform();

  static String _defaultPlatform() {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.windows:
        return 'windows';
      case TargetPlatform.macOS:
        return 'macos';
      case TargetPlatform.linux:
        return 'linux';
      case TargetPlatform.fuchsia:
        return 'fuchsia';
    }
  }

  /// Firebase Cloud Messaging only exists on Android/iOS (and web with a
  /// service worker). Windows must never attempt Firebase init.
  bool get pushSupported =>
      platform == 'android' || platform == 'ios';

  String? _lastToken;
  StreamSubscription<String>? _refreshSubscription;

  String? get lastToken => _lastToken;

  Future<void> registerToken(String? token) async {
    final clean = token?.trim() ?? '';
    if (clean.isEmpty || gateway == null || !pushSupported) return;
    if (clean == _lastToken) return;
    try {
      await gateway!.registerPushDeviceToken(token: clean, platform: platform);
      _lastToken = clean;
      logger.info(
        DiagCategory.network,
        'تسجيل جهاز للإشعارات',
        'تم تسجيل رمز جهاز الإشعارات لهذا الحساب',
      );
    } catch (e) {
      logger.warn(
        DiagCategory.network,
        'تسجيل جهاز للإشعارات',
        'تعذر تسجيل رمز الإشعارات الآن: $e',
      );
    }
  }

  /// Attach the FCM token stream once Firebase is configured.
  void attachTokenSource(Stream<String> tokenRefreshStream) {
    if (!pushSupported) return;
    _refreshSubscription?.cancel();
    _refreshSubscription = tokenRefreshStream.listen(
      (token) => unawaited(registerToken(token)),
      onError: (_) {},
    );
  }

  /// Logout: delete the device token server-side so the next account on
  /// this device never receives the previous account's order alerts.
  Future<void> unregisterOnLogout() async {
    await _refreshSubscription?.cancel();
    _refreshSubscription = null;
    final token = _lastToken;
    _lastToken = null;
    if (token == null || token.isEmpty || gateway == null) return;
    try {
      await gateway!.unregisterPushDeviceToken(
        token: token,
        platform: platform,
      );
    } catch (_) {
      // Best-effort: local session is cleared regardless.
    }
  }
}
