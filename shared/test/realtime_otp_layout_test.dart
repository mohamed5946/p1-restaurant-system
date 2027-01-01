import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p1_shared/p1_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

RealtimeEventModel _event(int seq, {String type = 'order.created'}) {
  return RealtimeEventModel(
    seq: seq,
    eventType: type,
    orderId: 'ord_$seq',
    titleAr: 'طلب جديد',
    bodyAr: 'تفاصيل',
    soundKey: 'urgent_order',
    createdAt: 1700000000000 + seq,
  );
}

class _FakeEventsGateway implements RealtimeEventsGateway {
  int feedCalls = 0;
  String? unregisteredToken;

  @override
  Future<RealtimeFeedModel> fetchEventsFeed({required int sinceSeq}) async {
    feedCalls++;
    return RealtimeFeedModel(
      latestSeq: 2,
      events: <RealtimeEventModel>[_event(1), _event(2)],
    );
  }

  @override
  Future<void> registerPushDeviceToken({
    required String token,
    String platform = 'android',
  }) async {}

  @override
  Future<void> unregisterPushDeviceToken({
    required String token,
    String platform = 'android',
  }) async {
    unregisteredToken = token;
  }
}

class _FakeSocket implements RealtimeSocket {
  final StreamController<Object?> controller =
      StreamController<Object?>.broadcast();

  @override
  Stream<Object?> get messages => controller.stream;

  @override
  Future<void> close() async {
    await controller.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Realtime backoff grows exponentially, caps, and jitters', () {
    final policy = RealtimeBackoffPolicy(
      base: const Duration(seconds: 1),
      maxDelay: const Duration(seconds: 60),
      random: math.Random(42),
    );
    for (var attempt = 0; attempt < 12; attempt++) {
      final delay = policy.delayForAttempt(attempt);
      final capMs = math.min(60000, 1000 * (1 << math.min(attempt, 10)));
      expect(delay.inMilliseconds, greaterThanOrEqualTo(250));
      expect(delay.inMilliseconds, lessThanOrEqualTo(capMs));
    }
    // Jitter: repeated draws for the same attempt are not all identical.
    final draws = <int>{
      for (var i = 0; i < 20; i++) policy.delayForAttempt(4).inMilliseconds,
    };
    expect(draws.length, greaterThan(5));
  });

  test('Realtime dedupe drops replays across catch-up and socket', () {
    final deduper = RealtimeEventDeduper();
    expect(deduper.filterNew(<RealtimeEventModel>[_event(1), _event(2)]).length, 2);
    // Reconnect replay of 2 plus a genuinely new 3.
    final fresh = deduper.filterNew(<RealtimeEventModel>[_event(2), _event(3)]);
    expect(fresh.map((e) => e.seq), <int>[3]);
    expect(deduper.highestSeq, 3);
  });

  test('Realtime frame parser handles batch, single, and ping frames', () {
    final batch = parseRealtimeFrame(
      '{"type":"events","latestSeq":5,"events":[{"seq":5,"eventType":"order.ready","orderId":"o1","titleAr":"جاهز","bodyAr":"","soundKey":"urgent_order","createdAt":1}]}',
    );
    expect(batch.events.single.eventType, 'order.ready');
    expect(batch.latestSeq, 5);

    final single = parseRealtimeFrame(
      '{"type":"event","event":{"seq":6,"eventType":"order.created","titleAr":"جديد","bodyAr":"","soundKey":"urgent_order","createdAt":2}}',
    );
    expect(single.events.single.seq, 6);

    final ping = parseRealtimeFrame('{"type":"ping","latestSeq":6}');
    expect(ping.events, isEmpty);
    expect(ping.latestSeq, 6);
  });

  test('Realtime URI carries only the cursor, never the JWT', () {
    final uri = buildRealtimeUri(
      'https://p1-restaurant-api.ma4670156.workers.dev',
      17,
    );
    expect(uri.scheme, 'wss');
    expect(uri.path, '/api/v1/realtime/ws');
    expect(uri.queryParameters, <String, String>{'since': '17'});
    expect(uri.toString().contains('token'), isFalse);
  });

  test('Realtime controller: catch-up on open, socket events, dedupe',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final logger = DiagnosticsLogger();
    final config = ServerConfigController(
      storagePrefix: 'test_rt',
      logger: logger,
    );
    await config.load();
    await config.saveSession(
      const AuthSession(
        token: 'test-token',
        user: UserModel(
          id: 'u1',
          name: 'مالك',
          phone: '01000000001',
          role: UserRole.owner,
        ),
      ),
    );
    final gateway = _FakeEventsGateway();
    final socket = _FakeSocket();
    Uri? connectedUri;
    Map<String, String>? connectedHeaders;
    final received = <int>[];

    final controller = RealtimeSyncController(
      config: config,
      eventsGateway: gateway,
      logger: logger,
      onEvents: (events, {required isCatchUp}) async {
        received.addAll(events.map((e) => e.seq));
      },
      socketFactory: (uri, headers) async {
        connectedUri = uri;
        connectedHeaders = headers;
        return socket;
      },
    );
    await controller.start();
    expect(gateway.feedCalls, 1, reason: 'one catch-up on open');
    expect(controller.state, RealtimeConnectionState.connected);
    expect(connectedUri!.queryParameters['since'], '2');
    expect(connectedHeaders!['Authorization'], 'Bearer test-token');
    expect(received, isEmpty, reason: 'historical events do not alert');

    socket.controller.add(
      '{"type":"event","event":{"seq":3,"eventType":"order.created","orderId":"o3","titleAr":"جديد","bodyAr":"","soundKey":"urgent_order","createdAt":3}}',
    );
    socket.controller.add(
      '{"type":"event","event":{"seq":3,"eventType":"order.created","orderId":"o3","titleAr":"جديد","bodyAr":"","soundKey":"urgent_order","createdAt":3}}',
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(received, <int>[3], reason: 'duplicate frame de-duplicated');

    await controller.stop();
    controller.dispose();
  });

  test('Diagnostics merges identical repeats with count and last time', () {
    final logger = DiagnosticsLogger();
    for (var i = 0; i < 11; i++) {
      logger.error(
        DiagCategory.network,
        'فشل اتصال الشبكة GET /api/v1/events/feed',
        'تعذر فتح اتصال الشبكة (offline)',
      );
    }
    expect(logger.entries.length, 1);
    expect(logger.entries.single.occurrenceCount, 11);
    expect(logger.exportRedactedReport().contains('×11'), isTrue);
  });

  test('OTP demo code only visible in server test mode + test build', () {
    final challenge = OtpChallengeResponse.fromJson(<String, dynamic>{
      'sent': true,
      'expiresAt': 123,
      'demoCode': '654321',
      'testMode': true,
      'channel': 'test',
    });
    expect(challenge.visibleDemoCode(allowTestMode: true), '654321');
    expect(
      challenge.visibleDemoCode(allowTestMode: false),
      isNull,
      reason: 'production build must never render the demo code',
    );

    final production = OtpChallengeResponse.fromJson(<String, dynamic>{
      'sent': true,
      'expiresAt': 123,
      'channel': 'sms',
    });
    expect(production.visibleDemoCode(allowTestMode: true), isNull);
  });

  test('OTP reverse-WhatsApp fields parse from server contract', () {
    final challenge = OtpChallengeResponse.fromJson(<String, dynamic>{
      'sent': true,
      'expiresAt': 123,
      'channel': 'whatsapp_reverse',
      'whatsappNumber': '201000000001',
      'whatsappMessage': 'تحقق قدورة 123456',
    });
    expect(challenge.hasReverseWhatsapp, isTrue);
    expect(challenge.whatsappNumber, '201000000001');
  });

  test('ETA and accept-delay displays are clamped to realistic values', () {
    expect(QadoraLayout.clampEtaMinutes(534295), 120);
    expect(QadoraLayout.clampEtaMinutes(1), 5);
    expect(QadoraLayout.clampEtaMinutes(35), 35);
    final old = QadoraLayout.formatAcceptDelayAr(
      acceptDeadlineAtMs:
          DateTime.now().millisecondsSinceEpoch - 3 * 24 * 3600 * 1000,
      isOverdue: true,
    );
    expect(old.contains('أكثر من ساعتين'), isTrue);
    expect(old.contains('534'), isFalse);
  });

  test('Timestamped cache round-trips for stale-while-revalidate', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final config = ServerConfigController(
      storagePrefix: 'test_cache',
      logger: DiagnosticsLogger(),
    );
    await config.load();
    await config.writeTimestampedJsonCache('dashboard', <String, dynamic>{
      'todayOrders': 7,
    });
    final cached = await config.readTimestampedJsonCache('dashboard');
    expect(cached, isNotNull);
    expect(cached!.data['todayOrders'], 7);
    expect(cached.savedAtMs, greaterThan(0));
    await config.removeJsonCache('dashboard');
    expect(await config.readTimestampedJsonCache('dashboard'), isNull);
  });

  test('Push registrar deletes token on logout, guards Windows', () async {
    final gateway = _FakeEventsGateway();
    final registrar = PushTokenRegistrar(
      gateway: gateway,
      logger: DiagnosticsLogger(),
      platform: 'android',
    );
    await registrar.registerToken('fcm-token-1');
    expect(registrar.lastToken, 'fcm-token-1');
    await registrar.unregisterOnLogout();
    expect(gateway.unregisteredToken, 'fcm-token-1');
    expect(registrar.lastToken, isNull);

    final windows = PushTokenRegistrar(
      gateway: gateway,
      logger: DiagnosticsLogger(),
      platform: 'windows',
    );
    expect(windows.pushSupported, isFalse);
    await windows.registerToken('should-not-register');
    expect(windows.lastToken, isNull);
  });

  testWidgets('QadoraBrandMark loads the bundled logo asset', (tester) async {
    final data = await rootBundle.load(
      'packages/p1_shared/assets/brand/qadora_logo_512.png',
    );
    expect(data.lengthInBytes, greaterThan(10000));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: QadoraBrandMark(size: 64, subtitleAr: 'كشري وبيتزا')),
      ),
    );
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('قدورة'), findsOneWidget);
  });

  testWidgets('Sticky action bar clears the floating pill', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          extendBody: true,
          body: SizedBox.expand(),
          bottomNavigationBar: FloatingPillNav(
            currentIndex: 0,
            onTap: _noop,
            items: <FloatingPillNavItem>[
              FloatingPillNavItem(icon: Icons.home, label: 'الرئيسية'),
            ],
          ),
        ),
      ),
    );
    expect(QadoraLayout.bottomClearance,
        greaterThan(FloatingPillNav.barHeight + FloatingPillNav.bottomMargin));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              Expanded(child: SizedBox()),
              QadoraStickyActionBar(child: Text('تأكيد الطلب')),
            ],
          ),
        ),
      ),
    );
    final bar = tester.widget<Container>(
      find.ancestor(
        of: find.text('تأكيد الطلب'),
        matching: find.byType(Container),
      ).first,
    );
    final padding = bar.padding! as EdgeInsets;
    expect(
      padding.bottom,
      greaterThanOrEqualTo(
        FloatingPillNav.barHeight + FloatingPillNav.bottomMargin,
      ),
    );
  });

  testWidgets('Identity card shows WhatsApp action, hides code in prod guard',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: IdentityVerificationCard(
              onVerifyCode: (code) async => const OtpVerifyResult(
                verified: false,
                message: 'x',
                attemptsLeft: 3,
                lockedUntil: 0,
              ),
              challenge: const OtpChallengeResponse(
                sent: true,
                expiresAt: 1,
                channel: 'whatsapp_reverse',
                whatsappNumber: '201000000001',
                whatsappMessage: 'تحقق',
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey<String>('otp_whatsapp_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('otp_demo_code_box')), findsNothing);
  });
}

void _noop(int _) {}
