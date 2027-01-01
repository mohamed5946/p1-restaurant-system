import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import '../diagnostics/diagnostics_logger.dart';
import 'server_config_controller.dart';

class ApiException implements Exception {
  final int statusCode;
  final String code;
  final String messageAr;

  /// Full decoded error payload (e.g. geofence distance/accuracy details).
  final Map<String, dynamic> details;

  const ApiException({
    required this.statusCode,
    required this.code,
    required this.messageAr,
    this.details = const <String, dynamic>{},
  });

  bool get requiresOtpVerification => code == 'OTP_VERIFICATION_REQUIRED';

  @override
  String toString() => messageAr;
}

class RawHttpResponse {
  final int statusCode;
  final String bodyText;
  final Map<String, String> headers;

  const RawHttpResponse({
    required this.statusCode,
    required this.bodyText,
    this.headers = const <String, String>{},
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
    Uint8List? bodyBytes,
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
    Uint8List? bodyBytes,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final request = await _client.openUrl(method, uri).timeout(timeout);
    headers.forEach((k, v) {
      request.headers.set(k, v);
    });
    if (bodyBytes != null && bodyBytes.isNotEmpty) {
      request.contentLength = bodyBytes.length;
      request.add(bodyBytes);
    } else if (bodyText != null && bodyText.isNotEmpty) {
      final bytes = utf8.encode(bodyText);
      request.contentLength = bytes.length;
      request.add(bytes);
    }
    final response = await request.close().timeout(timeout);
    final respHeaders = <String, String>{};
    response.headers.forEach((name, values) {
      if (values.isNotEmpty) {
        respHeaders[name.toLowerCase()] = values.first;
      }
    });
    final body = await utf8.decoder.bind(response).join().timeout(timeout);
    return RawHttpResponse(
      statusCode: response.statusCode,
      bodyText: body,
      headers: respHeaders,
    );
  }
}

class _CachedEtagEntry {
  final String etag;
  final Map<String, dynamic> decoded;

  const _CachedEtagEntry({required this.etag, required this.decoded});
}

class P1HttpClient {
  final ServerConfigController config;
  final DiagnosticsLogger logger;
  final ApiTransport transport;
  final String clientAppName;
  final Map<String, _CachedEtagEntry> _etagCache = <String, _CachedEtagEntry>{};

  /// In-flight GET de-duplication: parallel callers asking for the same
  /// resource share one network request instead of racing duplicates.
  final Map<String, Future<Map<String, dynamic>>> _inFlightGets =
      <String, Future<Map<String, dynamic>>>{};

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
    Uint8List? rawBytes,
    String? contentTypeOverride,
    Map<String, String>? extraHeaders,
    bool authenticated = true,
    bool useEtagCache = false,
    DiagCategory category = DiagCategory.network,
    Duration timeout = const Duration(seconds: 8),
  }) {
    if (method.toUpperCase() == 'GET' && rawBytes == null) {
      final key = '$method $path auth=$authenticated user=${config.currentUser?.id ?? ''}';
      final existing = _inFlightGets[key];
      if (existing != null) return existing;
      final future = _requestJsonInternal(
        method: method,
        path: path,
        body: body,
        rawBytes: rawBytes,
        contentTypeOverride: contentTypeOverride,
        extraHeaders: extraHeaders,
        authenticated: authenticated,
        useEtagCache: useEtagCache,
        category: category,
        timeout: timeout,
      );
      _inFlightGets[key] = future;
      return future.whenComplete(() {
        _inFlightGets.remove(key);
      });
    }
    return _requestJsonInternal(
      method: method,
      path: path,
      body: body,
      rawBytes: rawBytes,
      contentTypeOverride: contentTypeOverride,
      extraHeaders: extraHeaders,
      authenticated: authenticated,
      useEtagCache: useEtagCache,
      category: category,
      timeout: timeout,
    );
  }

  Future<Map<String, dynamic>> _requestJsonInternal({
    required String method,
    required String path,
    Map<String, dynamic>? body,
    Uint8List? rawBytes,
    String? contentTypeOverride,
    Map<String, String>? extraHeaders,
    bool authenticated = true,
    bool useEtagCache = false,
    DiagCategory category = DiagCategory.network,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final base = config.baseUrl;
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$base$cleanPath');
    final sw = Stopwatch()..start();

    final cached = (method.toUpperCase() == 'GET' && useEtagCache)
        ? _etagCache[cleanPath]
        : null;

    final headers = <String, String>{
      'Accept': 'application/json',
      'X-Client-App': clientAppName,
      if (contentTypeOverride != null)
        'Content-Type': contentTypeOverride
      else if (body != null)
        'Content-Type': 'application/json; charset=utf-8',
      if (authenticated && config.authToken != null && config.authToken!.isNotEmpty)
        'Authorization': 'Bearer ${config.authToken}',
      if (cached != null) 'If-None-Match': cached.etag,
      ...?extraHeaders,
    };

    try {
      final raw = await transport.send(
        method: method,
        uri: uri,
        headers: headers,
        bodyText: body != null ? jsonEncode(body) : null,
        bodyBytes: rawBytes,
        timeout: timeout,
      );
      sw.stop();

      if (raw.statusCode == 304 && cached != null) {
        return Map<String, dynamic>.from(cached.decoded);
      }

      Map<String, dynamic> decoded = <String, dynamic>{};
      if (raw.bodyText.trim().isNotEmpty) {
        final parsed = jsonDecode(raw.bodyText);
        if (parsed is Map) {
          decoded = Map<String, dynamic>.from(parsed);
        }
      }

      if (raw.statusCode >= 200 && raw.statusCode < 300) {
        final etag = raw.headers['etag'];
        if (useEtagCache && method.toUpperCase() == 'GET' && etag != null && etag.isNotEmpty) {
          _etagCache[cleanPath] = _CachedEtagEntry(etag: etag, decoded: decoded);
        }
        // Quiet diagnostics: only slow successes are logged; failures
        // always are (and identical repeats merge with a count).
        if (sw.elapsedMilliseconds >= 1000) {
          logger.warn(
            category,
            '$method $cleanPath (${raw.statusCode}) بطيء',
            'اكتمل في ${sw.elapsedMilliseconds} مللي ثانية',
          );
        }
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
        details: decoded,
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      sw.stop();
      const msg =
          'انتهت مهلة الاتصال بالخادم — تحقق من جودة الإنترنت وحاول مرة أخرى';
      logger.error(
        category,
        'انتهاء مهلة $method $cleanPath',
        'استغرق ${sw.elapsedMilliseconds} مللي ثانية قبل انتهاء المهلة',
      );
      throw const ApiException(
        statusCode: 408,
        code: 'TIMEOUT',
        messageAr: msg,
      );
    } on SocketException catch (e) {
      sw.stop();
      const msg =
          'تعذر الوصول للخدمة السحابية — تحقق من اتصال الإنترنت وحاول مرة أخرى';
      logger.error(
        category,
        'فشل اتصال الشبكة $method $cleanPath',
        'تعذر فتح اتصال الشبكة (${e.osError?.errorCode ?? "offline"})',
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
        'فشل قراءة صيغة الاستجابة: ${e.message}',
      );
      throw const ApiException(
        statusCode: 502,
        code: 'INVALID_JSON',
        messageAr: 'استجابة غير متوقعة من الخدمة السحابية — حاول مرة أخرى',
      );
    } catch (e) {
      logger.error(category, 'خطأ غير متوقع $method $cleanPath', '$e');
      throw ApiException(
        statusCode: 500,
        code: 'UNEXPECTED_CLIENT_ERROR',
        messageAr: 'تعذر إتمام العملية: $e',
      );
    }
  }
}
