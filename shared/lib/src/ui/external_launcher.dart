import 'package:flutter/services.dart';

/// Launches native Android Google Maps navigation and Phone Dialer via MainActivity MethodChannel
/// with graceful fallback so no third-party URL plugin can break Gradle or freeze UI.
class ExternalLauncher {
  static const MethodChannel _channel = MethodChannel('com.mohamed.p1/external');

  const ExternalLauncher._();

  static Future<bool> openGoogleMaps({
    required double? lat,
    required double? lng,
    required String fallbackAddressQuery,
  }) async {
    final String url;
    if (lat != null && lng != null) {
      url = 'https://www.google.com/maps/dir/?api=1&destination=$lat,$lng';
    } else {
      final q = Uri.encodeQueryComponent(fallbackAddressQuery);
      url = 'https://www.google.com/maps/search/?api=1&query=$q';
    }
    try {
      final res = await _channel.invokeMethod<bool>('openUrl', <String, dynamic>{
        'url': url,
      });
      return res == true;
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: url));
      return false;
    }
  }

  static Future<bool> openUrl(String url) async {
    final clean = url.trim();
    if (clean.isEmpty) return false;
    try {
      final res = await _channel.invokeMethod<bool>('openUrl', <String, dynamic>{
        'url': clean,
      });
      return res == true;
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: clean));
      return false;
    }
  }

  /// Reverse-WhatsApp OTP: opens WhatsApp with the challenge prefilled so
  /// the user sends it from their own number to the restaurant number.
  static Future<bool> openWhatsApp({
    required String number,
    required String message,
  }) async {
    final digits = number.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return false;
    final url =
        'https://wa.me/$digits?text=${Uri.encodeQueryComponent(message)}';
    return openUrl(url);
  }

  static Future<bool> dialPhone(String phone) async {
    final clean = phone.trim();
    if (clean.isEmpty) return false;
    try {
      final res = await _channel.invokeMethod<bool>('dialPhone', <String, dynamic>{
        'phone': clean,
      });
      return res == true;
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: clean));
      return false;
    }
  }
}
