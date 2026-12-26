import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../diagnostics/diagnostics_logger.dart';
import 'server_config_controller.dart';

class ApiException implements Exception {
  final int statusCode;
  final String code;
  final String messageAr;

  const ApiException({
    required this.statusCode,
    required this.code,
    required this.messageAr,
  });

  @override
  String toString() => messageAr;
}

class RawHttpResponse {
  final int statusCode;
  final String bodyText;

  const RawHttpResponse({
    required this.statusCode,
    required this.bodyText,
  });
}

/// SOLID Dependency Inversion Principle (DIP):
/// Tests inject FakeApiTransport without touching real sockets; apps inject DartIoApiTransport.
abstract class ApiTransport {
  Future<RawHttpResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? bodyText,
    Duration timeout = const Duration(seconds: 8),
  });
}

class DartIoApiTransport implements ApiTransport {
  final HttpClient _client;

  DartIoApiTransport()
      : _client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 6)
          ..idleTimeout = const Duration(seconds: 12);

  @override
  Future<RawHttpResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? bodyText,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final request = await _client.openUrl(method, uri).timeout(timeout);
    headers.forEach((k, v) {
      request.headers.set(k, v);
    });
    if (bodyText != null && bodyText.isNotEmpty) {
      final bytes = utf8.encode(bodyText);
      request.contentLength = bytes.length;
      request.add(bytes);
    }
    final response = await request.close().timeout(timeout);
    final body = await utf8.decoder.bind(response).join().timeout(timeout);
    return RawHttpResponse(statusCode: response.statusCode, bodyText: body);
  }
}

class P1HttpClient {
  final ServerConfigController config;
  final DiagnosticsLogger logger;
  final ApiTransport transport;
  final String clientAppName;

  P1HttpClient({
    required this.config,
    required this.logger,
    required this.clientAppName,
    ApiTransport? transport,
  }) : transport = transport ?? DartIoApiTransport();

  Future<Map<String, dynamic>> requestJson({
    required String method,
    required String path,
    Map<String, dynamic>? body,
    Map<String, String>? extraHeaders,
    bool authenticated = true,
    DiagCategory category = DiagCategory.network,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final base = config.baseUrl;
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$base$cleanPath');
    final sw = Stopwatch()..start();

    final headers = <String, String>{
      'Accept': 'application/json',
      'X-Client-App': clientAppName,
      if (body != null) 'Content-Type': 'application/json; charset=utf-8',
      if (authenticated && config.authToken != null && config.authToken!.isNotEmpty)
        'Authorization': 'Bearer ${config.authToken}',
      ...?extraHeaders,
    };

    try {
      final raw = await transport.send(
        method: method,
        uri: uri,
        headers: headers,
        bodyText: body != null ? jsonEncode(body) : null,
        timeout: timeout,
      );
      sw.stop();

      Map<String, dynamic> decoded = <String, dynamic>{};
      if (raw.bodyText.trim().isNotEmpty) {
        final parsed = jsonDecode(raw.bodyText);
        if (parsed is Map) {
          decoded = Map<String, dynamic>.from(parsed);
        }
      }

      if (raw.statusCode >= 200 && raw.statusCode < 300) {
        logger.info(
          category,
          '$method $cleanPath (${raw.statusCode})',
          'اكتمل في ${sw.elapsedMilliseconds} مللي ثانية',
        );
        return decoded;
      }

      final errMsg = (decoded['error'] ?? 'فشل الطلب برمز ${raw.statusCode}').toString();
      final errCode = (decoded['code'] ?? 'HTTP_${raw.statusCode}').toString();
      logger.error(
        category,
        '$method $cleanPath (${raw.statusCode})',
        'السبب الدقيق: $errMsg [$errCode]',
      );

      if (raw.statusCode == 401 && authenticated && config.isLoggedIn) {
        await config.clearSession();
      }

      throw ApiException(
        statusCode: raw.statusCode,
        code: errCode,
        messageAr: errMsg,
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      sw.stop();
      const msg =
          'انتهت مهلة الاتصال بالسيرفر — تأكد من الإنترنت أو راجع رابط السيرفر من الإعدادات';
      logger.error(
        category,
        'انتهاء مهلة $method $cleanPath',
        'استغرق ${sw.elapsedMilliseconds} مللي ثانية على العنوان $base',
      );
      throw const ApiException(
        statusCode: 408,
        code: 'TIMEOUT',
        messageAr: msg,
      );
    } on SocketException catch (e) {
      sw.stop();
      const msg =
          'تعذر الوصول للسيرفر السحابي — تأكد من ضبط رابط Cloudflare Worker الصحيح من زر إعدادات السيرفر';
      logger.error(
        category,
        'فشل اتصال الشبكة $method $cleanPath',
        'العنوان: $base | التفاصيل: ${e.message}',
      );
      throw const ApiException(
        statusCode: 503,
        code: 'NETWORK_UNREACHABLE',
        messageAr: msg,
      );
    } on FormatException catch (e) {
      logger.error(
        category,
        'استجابة غير صالحة $method $cleanPath',
        'فشل فك JSON: ${e.message}',
      );
      throw const ApiException(
        statusCode: 502,
        code: 'INVALID_JSON',
        messageAr: 'استجابة غير متوقعة من السيرفر — تأكد من صحة رابط الـ Worker',
      );
    } catch (e) {
      logger.error(category, 'خطأ غير متوقع $method $cleanPath', '$e');
      throw ApiException(
        statusCode: 500,
        code: 'UNEXPECTED_CLIENT_ERROR',
        messageAr: 'تعذر إتمام الاتصال: $e',
      );
    }
  }
}
