import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../contracts/gateways.dart';
import '../diagnostics/diagnostics_logger.dart';
import '../models/domain_models.dart';
import '../network/server_config_controller.dart';

/// Connection lifecycle surfaced to the UI (badge / diagnostics), never a
/// silent spinner: the user can always tell live vs reconnecting vs fallback.
enum RealtimeConnectionState {
  disconnected,
  connecting,
  connected,
  reconnecting,
  fallbackPolling,
}

extension RealtimeConnectionStateLabel on RealtimeConnectionState {
  String get labelAr {
    switch (this) {
      case RealtimeConnectionState.disconnected:
        return 'غير متصل';
      case RealtimeConnectionState.connecting:
        return 'جارٍ الاتصال المباشر';
      case RealtimeConnectionState.connected:
        return 'متصل مباشرة';
      case RealtimeConnectionState.reconnecting:
        return 'إعادة اتصال مباشر';
      case RealtimeConnectionState.fallbackPolling:
        return 'وضع احتياطي هادئ';
    }
  }
}

/// Exponential backoff with full jitter: 1s, 2s, 4s … capped, each delay
/// randomised in [0, cap] so many clients never reconnect in a storm.
class RealtimeBackoffPolicy {
  final Duration base;
  final Duration maxDelay;
  final math.Random _random;

  RealtimeBackoffPolicy({
    this.base = const Duration(seconds: 1),
    this.maxDelay = const Duration(seconds: 60),
    math.Random? random,
  }) : _random = random ?? math.Random();

  Duration delayForAttempt(int attempt) {
    final exponent = attempt < 0 ? 0 : (attempt > 10 ? 10 : attempt);
    final capMs = math.min(
      maxDelay.inMilliseconds,
      base.inMilliseconds * (1 << exponent),
    );
    if (capMs <= 0) return Duration.zero;
    // Full jitter, but keep a small floor so a dead server is not hammered.
    final jittered = (_random.nextDouble() * capMs).round();
    return Duration(milliseconds: math.max(250, jittered));
  }
}

/// De-duplicates realtime events across WebSocket delivery, events/feed
/// catch-up, and reconnect replays. Identity is the server sequence when
/// present, otherwise event type + order + creation time.
class RealtimeEventDeduper {
  final int capacity;
  final Set<String> _seenKeys = <String>{};
  final List<String> _order = <String>[];
  int _highestSeq = 0;

  RealtimeEventDeduper({this.capacity = 512});

  int get highestSeq => _highestSeq;

  static String keyFor(RealtimeEventModel event) {
    if (event.seq > 0) return 'seq:${event.seq}';
    return 'evt:${event.eventType}:${event.orderId ?? ''}:${event.createdAt}';
  }

  /// Returns only the events never seen before, in ascending seq order.
  List<RealtimeEventModel> filterNew(Iterable<RealtimeEventModel> events) {
    final sorted = events.toList()
      ..sort((a, b) => a.seq.compareTo(b.seq));
    final fresh = <RealtimeEventModel>[];
    for (final event in sorted) {
      if (event.seq > 0 && event.seq <= _highestSeq && _seenKeys.contains(keyFor(event))) {
        continue;
      }
      if (!_seenKeys.add(keyFor(event))) continue;
      _order.add(keyFor(event));
      if (event.seq > _highestSeq) _highestSeq = event.seq;
      fresh.add(event);
    }
    while (_order.length > capacity) {
      _seenKeys.remove(_order.removeAt(0));
    }
    return fresh;
  }

  /// Marks everything up to [seq] as already known (initial cursor sync)
  /// without alerting for historical events.
  void primeThrough(int seq) {
    if (seq > _highestSeq) _highestSeq = seq;
  }

  void reset() {
    _seenKeys.clear();
    _order.clear();
    _highestSeq = 0;
  }
}

/// Parses one WebSocket frame from the server. Accepted shapes (the server
/// contract is `GET /api/v1/realtime/ws?since=<seq>`):
///  - `{"type":"event","event":{...}}`
///  - `{"type":"events","events":[...],"latestSeq":n}` (catch-up batch)
///  - `{"events":[...],"latestSeq":n}` / a bare event object
///  - `{"type":"ping"|"hello"|"pong", ...}` → no events, latestSeq honoured
({List<RealtimeEventModel> events, int latestSeq}) parseRealtimeFrame(
  Object? frame,
) {
  Map<String, dynamic>? map;
  if (frame is String) {
    if (frame.trim().isEmpty) return (events: const [], latestSeq: 0);
    final decoded = jsonDecode(frame);
    if (decoded is Map) map = Map<String, dynamic>.from(decoded);
  } else if (frame is List<int>) {
    return parseRealtimeFrame(utf8.decode(frame));
  } else if (frame is Map) {
    map = Map<String, dynamic>.from(frame);
  }
  if (map == null) return (events: const [], latestSeq: 0);

  var latestSeq = ((map['latestSeq'] ?? map['seq'] ?? 0) as num).toInt();
  final events = <RealtimeEventModel>[];

  void addEvent(Object? raw) {
    if (raw is Map) {
      final event = RealtimeEventModel.fromJson(
        Map<String, dynamic>.from(raw),
      );
      events.add(event);
      if (event.seq > latestSeq) latestSeq = event.seq;
    }
  }

  final type = (map['type'] ?? '').toString();
  if (type == 'ping' || type == 'pong' || type == 'hello') {
    return (events: const [], latestSeq: latestSeq);
  }
  if (map['event'] != null) addEvent(map['event']);
  final rawList = map['events'];
  if (rawList is List) {
    for (final raw in rawList) {
      addEvent(raw);
    }
  }
  if (events.isEmpty && map['eventType'] != null) addEvent(map);
  return (events: events, latestSeq: latestSeq);
}

/// Minimal socket seam so tests inject a fake; production uses dart:io
/// WebSocket (Android + Windows). Auth travels in the Authorization header —
/// the JWT never appears in the URL/query string.
abstract class RealtimeSocket {
  Stream<Object?> get messages;
  Future<void> close();
}

typedef RealtimeSocketFactory = Future<RealtimeSocket> Function(
  Uri uri,
  Map<String, String> headers,
);

class _DartIoRealtimeSocket implements RealtimeSocket {
  final WebSocket _socket;
  _DartIoRealtimeSocket(this._socket);

  @override
  Stream<Object?> get messages => _socket;

  @override
  Future<void> close() async {
    try {
      await _socket.close(WebSocketStatus.normalClosure);
    } catch (_) {}
  }
}

Future<RealtimeSocket> dartIoRealtimeSocketFactory(
  Uri uri,
  Map<String, String> headers,
) async {
  final socket = await WebSocket.connect(uri.toString(), headers: headers)
      .timeout(const Duration(seconds: 12));
  socket.pingInterval = const Duration(seconds: 30);
  return _DartIoRealtimeSocket(socket);
}

/// Builds the realtime URI from the pinned HTTPS base URL. Only the cursor
/// is in the query; credentials stay in the Authorization header.
Uri buildRealtimeUri(String baseUrl, int sinceSeq) {
  final base = Uri.parse(baseUrl);
  return base.replace(
    scheme: base.scheme == 'https' ? 'wss' : 'ws',
    path: '/api/v1/realtime/ws',
    queryParameters: <String, String>{'since': '$sinceSeq'},
  );
}

typedef RealtimeEventsCallback = Future<void> Function(
  List<RealtimeEventModel> events, {
  required bool isCatchUp,
});

/// Owns the live connection for one app session:
///  - events/feed catch-up on open, on reconnect, and on manual refresh only
///  - WebSocket push for everything after that (no routine polling)
///  - exponential backoff + jitter reconnects
///  - a bounded, long-interval feed fallback ONLY while the socket is down
///    after repeated failures, stopping the moment the socket recovers
class RealtimeSyncController extends ChangeNotifier {
  final ServerConfigController config;
  final RealtimeEventsGateway? eventsGateway;
  final DiagnosticsLogger logger;
  final RealtimeEventsCallback onEvents;
  final RealtimeSocketFactory socketFactory;
  final RealtimeBackoffPolicy backoff;
  final Duration fallbackInterval;
  final int fallbackAfterFailures;

  RealtimeSyncController({
    required this.config,
    required this.eventsGateway,
    required this.logger,
    required this.onEvents,
    RealtimeSocketFactory? socketFactory,
    RealtimeBackoffPolicy? backoff,
    this.fallbackInterval = const Duration(minutes: 5),
    this.fallbackAfterFailures = 3,
  })  : socketFactory = socketFactory ?? dartIoRealtimeSocketFactory,
        backoff = backoff ?? RealtimeBackoffPolicy();

  final RealtimeEventDeduper _deduper = RealtimeEventDeduper();
  RealtimeConnectionState _state = RealtimeConnectionState.disconnected;
  RealtimeSocket? _socket;
  StreamSubscription<Object?>? _subscription;
  Timer? _reconnectTimer;
  Timer? _fallbackTimer;
  int _cursor = 0;
  int _failedAttempts = 0;
  bool _running = false;
  bool _disposed = false;
  bool _catchUpInFlight = false;

  RealtimeConnectionState get state => _state;
  bool get isConnected => _state == RealtimeConnectionState.connected;
  int get cursor => _cursor;

  void _setState(RealtimeConnectionState next) {
    if (_state == next) return;
    _state = next;
    if (!_disposed) notifyListeners();
  }

  Future<void> start() async {
    if (_running || !config.isLoggedIn) return;
    _running = true;
    _failedAttempts = 0;
    await _restoreCursor();
    await catchUp(reason: 'open');
    if (_running) await _connect();
  }

  Future<void> stop({bool resetCursor = false}) async {
    _running = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _stopFallback();
    await _subscription?.cancel();
    _subscription = null;
    await _socket?.close();
    _socket = null;
    if (resetCursor) {
      _cursor = 0;
      _deduper.reset();
      await config.removeJsonCache('realtime_cursor');
    }
    _setState(RealtimeConnectionState.disconnected);
  }

  /// Manual refresh / app-resume hook: one bounded catch-up, then make sure
  /// the socket is (re)connecting. Never starts a polling loop.
  Future<void> refreshNow() async {
    if (!config.isLoggedIn) return;
    if (!_running) {
      await start();
      return;
    }
    await catchUp(reason: 'manual');
    if (!isConnected && _reconnectTimer == null) {
      _reconnectTimer?.cancel();
      await _connect();
    }
  }

  Future<void> catchUp({required String reason}) async {
    final gateway = eventsGateway;
    if (gateway == null || !config.isLoggedIn || _catchUpInFlight) return;
    _catchUpInFlight = true;
    try {
      final feed = await gateway.fetchEventsFeed(sinceSeq: _cursor);
      final isInitial = _cursor == 0 && reason == 'open';
      if (isInitial) {
        // Historical events on first open: advance the cursor silently;
        // the app already loads fresh data itself during bootstrap.
        _deduper.filterNew(feed.events);
        _advanceCursor(feed.latestSeq);
        return;
      }
      final fresh = _deduper.filterNew(feed.events);
      _advanceCursor(feed.latestSeq);
      if (fresh.isNotEmpty) {
        await onEvents(fresh, isCatchUp: true);
      }
    } catch (e) {
      // Quiet: the diagnostics logger de-duplicates repeats with a count.
      logger.warn(
        DiagCategory.network,
        'استكمال أحداث مباشرة ($reason)',
        'تعذر الاستكمال الآن وسيعاد عند عودة الاتصال: $e',
      );
    } finally {
      _catchUpInFlight = false;
    }
  }

  Future<void> _connect() async {
    if (!_running || !config.isLoggedIn) return;
    _setState(
      _failedAttempts == 0
          ? RealtimeConnectionState.connecting
          : RealtimeConnectionState.reconnecting,
    );
    try {
      final token = config.authToken ?? '';
      final socket = await socketFactory(
        buildRealtimeUri(config.baseUrl, _cursor),
        <String, String>{
          'Authorization': 'Bearer $token',
          'X-Client-App': 'qadora-realtime',
        },
      );
      if (!_running) {
        await socket.close();
        return;
      }
      _socket = socket;
      _failedAttempts = 0;
      _stopFallback();
      _setState(RealtimeConnectionState.connected);
      logger.info(
        DiagCategory.network,
        'اتصال مباشر',
        'قناة التحديثات الفورية متصلة',
      );
      _subscription = socket.messages.listen(
        _onFrame,
        onError: (Object e) => _onSocketGone('خطأ قناة: $e'),
        onDone: () => _onSocketGone('أغلق الخادم القناة'),
        cancelOnError: true,
      );
    } catch (e) {
      _onSocketGone('تعذر فتح القناة: $e');
    }
  }

  void _onFrame(Object? frame) {
    try {
      final parsed = parseRealtimeFrame(frame);
      final fresh = _deduper.filterNew(parsed.events);
      _advanceCursor(parsed.latestSeq);
      if (fresh.isNotEmpty) {
        unawaited(onEvents(fresh, isCatchUp: false));
      }
    } catch (e) {
      logger.warn(
        DiagCategory.network,
        'إطار تحديث غير صالح',
        'تم تجاهل إطار لا يمكن قراءته: $e',
      );
    }
  }

  void _onSocketGone(String reason) {
    if (!_running) return;
    final sub = _subscription;
    if (sub != null) unawaited(sub.cancel());
    _subscription = null;
    _socket = null;
    _failedAttempts++;
    logger.warn(
      DiagCategory.network,
      'انقطع الاتصال المباشر',
      '$reason — محاولة إعادة الاتصال رقم $_failedAttempts بتراجع متزايد',
    );
    if (_failedAttempts >= fallbackAfterFailures) {
      _startFallback();
    } else {
      _setState(RealtimeConnectionState.reconnecting);
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(backoff.delayForAttempt(_failedAttempts), () {
      if (!_running) return;
      unawaited(() async {
        await catchUp(reason: 'reconnect');
        await _connect();
      }());
    });
  }

  void _startFallback() {
    _setState(RealtimeConnectionState.fallbackPolling);
    if (_fallbackTimer != null) return;
    // Bounded fallback: one feed catch-up every [fallbackInterval] and
    // only while the WebSocket is unavailable. Cancelled on reconnect.
    _fallbackTimer = Timer.periodic(fallbackInterval, (_) {
      if (_running && !isConnected) {
        unawaited(catchUp(reason: 'fallback'));
      }
    });
  }

  void _stopFallback() {
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
  }

  void _advanceCursor(int latestSeq) {
    if (latestSeq <= _cursor) return;
    _cursor = latestSeq;
    _deduper.primeThrough(latestSeq);
    unawaited(
      config.writeJsonCache('realtime_cursor', <String, dynamic>{
        'seq': _cursor,
        'userId': config.currentUser?.id ?? '',
      }),
    );
  }

  Future<void> _restoreCursor() async {
    final cached = await config.readJsonCache('realtime_cursor');
    if (cached == null) return;
    // Never replay another account's cursor on a shared device.
    if ((cached['userId'] ?? '').toString() != (config.currentUser?.id ?? '')) {
      _cursor = 0;
      return;
    }
    _cursor = ((cached['seq'] ?? 0) as num).toInt();
    _deduper.primeThrough(_cursor);
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(stop());
    super.dispose();
  }
}
