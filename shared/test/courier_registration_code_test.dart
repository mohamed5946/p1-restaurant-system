import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p1_shared/p1_shared.dart';

BranchModel _branch(String id, String name) => BranchModel(
      id: id,
      nameAr: name,
      nameEn: id,
      addressAr: 'العنوان',
      lat: 30,
      lng: 31,
      deliveryRadiusKm: 5,
      zones: const <String>[],
      isOpen: true,
      maxActiveOrders: 25,
      activeOrdersCount: 0,
      prepBaseMinutes: 12,
      deliveryFeePiasters: 2500,
      printerIp: '',
      printerPort: 9100,
    );

class _FakeTransport implements ApiTransport {
  String? lastMethod;
  Uri? lastUri;
  String? lastBody;
  Map<String, dynamic> reply = <String, dynamic>{};

  @override
  Future<RawHttpResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? bodyText,
    Uint8List? bodyBytes,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    lastMethod = method;
    lastUri = uri;
    lastBody = bodyText;
    return RawHttpResponse(statusCode: 200, bodyText: jsonEncode(reply));
  }
}

void main() {
  group('courier registration code model', () {
    test('parses server contract, keeps leading zeros', () {
      final code = CourierRegistrationCode.fromJson(
        <String, dynamic>{
          'ok': true,
          'branchId': 'br_1',
          'code': '0427',
          'expiresAt': 1120000,
          'serverTimeMs': 1000000,
          'ttlSeconds': 120,
        },
        receivedAtLocalMs: 900000,
      );
      expect(code.branchId, 'br_1');
      expect(code.code, '0427');
      expect(code.ttlSeconds, 120);
      expect(code.serverOffsetMs, 100000);
    });

    test('remaining/fraction follow the server clock, not device clock', () {
      // Device clock is 100s behind the server.
      final code = CourierRegistrationCode.fromJson(
        <String, dynamic>{
          'branchId': 'br_1',
          'code': '1234',
          'expiresAt': 1120000,
          'serverTimeMs': 1000000,
          'ttlSeconds': 120,
        },
        receivedAtLocalMs: 900000,
      );
      // At receipt: full 120s left.
      expect(code.remainingMsAt(900000), 120000);
      expect(code.remainingFractionAt(900000), 1.0);
      // 60 local seconds later: half the ring left.
      expect(code.remainingMsAt(960000), 60000);
      expect(code.remainingFractionAt(960000), 0.5);
      expect(code.remainingLabelAt(960000), '01:00');
      // Expiry judged on server time.
      expect(code.isExpiredAt(1019999), isFalse);
      expect(code.isExpiredAt(1020000), isTrue);
      expect(code.remainingFractionAt(2000000), 0.0);
      expect(code.remainingLabelAt(2000000), '00:00');
    });

    test('format mm:ss', () {
      expect(formatCourierCodeRemaining(120000), '02:00');
      expect(formatCourierCodeRemaining(119500), '02:00');
      expect(formatCourierCodeRemaining(61000), '01:01');
      expect(formatCourierCodeRemaining(9000), '00:09');
      expect(formatCourierCodeRemaining(-5), '00:00');
    });

    test('validation: exactly 4 digits, Eastern digits normalised', () {
      expect(isValidCourierRegistrationCode('0427'), isTrue);
      expect(isValidCourierRegistrationCode(' 0427 '), isTrue);
      expect(isValidCourierRegistrationCode('٠٤٢٧'), isTrue);
      expect(isValidCourierRegistrationCode('427'), isFalse);
      expect(isValidCourierRegistrationCode('04271'), isFalse);
      expect(isValidCourierRegistrationCode('04a7'), isFalse);
      expect(isValidCourierRegistrationCode(''), isFalse);
    });

    test('error codes map to clear Arabic, fallback keeps server text', () {
      expect(courierRegistrationErrorAr('COURIER_CODE_EXPIRED', 'x'),
          contains('انتهت صلاحيته'));
      expect(courierRegistrationErrorAr('COURIER_CODE_INVALID', 'x'),
          contains('غلط'));
      expect(courierRegistrationErrorAr('COURIER_CODE_REQUIRED', 'x'),
          contains('4 أرقام'));
      expect(courierRegistrationErrorAr('OTHER', 'رسالة السيرفر'),
          'رسالة السيرفر');
    });
  });

  group('role visibility', () {
    test('only owner and branch staff may view the code', () {
      expect(canRoleViewCourierRegistrationCode(UserRole.owner), isTrue);
      expect(
          canRoleViewCourierRegistrationCode(UserRole.branchStaff), isTrue);
      expect(canRoleViewCourierRegistrationCode(UserRole.courier), isFalse);
      expect(canRoleViewCourierRegistrationCode(UserRole.customer), isFalse);
      expect(canRoleViewCourierRegistrationCode(null), isFalse);
    });

    test('owner selects any branch; staff fixed to own; others none', () {
      expect(
        resolveCourierCodeBranchId(
          role: UserRole.owner,
          userBranchId: null,
          selectedBranchId: 'br_2',
          branchIds: const <String>['br_1', 'br_2'],
        ),
        'br_2',
      );
      expect(
        resolveCourierCodeBranchId(
          role: UserRole.owner,
          userBranchId: null,
          selectedBranchId: null,
          branchIds: const <String>['br_1', 'br_2'],
        ),
        'br_1',
      );
      // Staff selection is ignored even if it names another branch.
      expect(
        resolveCourierCodeBranchId(
          role: UserRole.branchStaff,
          userBranchId: 'br_1',
          selectedBranchId: 'br_2',
          branchIds: const <String>['br_1', 'br_2'],
        ),
        'br_1',
      );
      expect(
        resolveCourierCodeBranchId(
          role: UserRole.branchStaff,
          userBranchId: null,
          selectedBranchId: 'br_2',
          branchIds: const <String>['br_1'],
        ),
        isNull,
      );
      expect(
        resolveCourierCodeBranchId(
          role: UserRole.courier,
          userBranchId: 'br_1',
          selectedBranchId: 'br_1',
          branchIds: const <String>['br_1'],
        ),
        isNull,
      );
    });
  });

  group('gateway parsing', () {
    test('fetch hits admin endpoint with branchId and parses reply',
        () async {
      final transport = _FakeTransport()
        ..reply = <String, dynamic>{
          'ok': true,
          'branchId': 'br_9',
          'code': '9876',
          'expiresAt': 2000000,
          'serverTimeMs': 1880000,
          'ttlSeconds': 120,
        };
      final logger = DiagnosticsLogger();
      final client = P1HttpClient(
        config: ServerConfigController(
            storagePrefix: 'test', logger: logger),
        logger: logger,
        clientAppName: 'test',
        transport: transport,
      );
      final gateway = RemoteCourierRegistrationCodeGateway(client);
      final code = await gateway.fetchCourierRegistrationCode(branchId: 'br_9');
      expect(transport.lastMethod, 'GET');
      expect(transport.lastUri!.path,
          '/api/v1/admin/courier-registration-code');
      expect(transport.lastUri!.queryParameters['branchId'], 'br_9');
      expect(code.code, '9876');
      expect(code.branchId, 'br_9');
      // The live code never lands in diagnostics.
      expect(logger.exportRedactedReport().contains('9876'), isFalse);
    });

    test('courier register sends branchId + courierRegistrationCode',
        () async {
      final transport = _FakeTransport()
        ..reply = <String, dynamic>{
          'token': 'jwt-test',
          'user': <String, dynamic>{
            'id': 'usr_1',
            'name': 'كابتن',
            'phone': '01012345678',
            'role': 'courier',
            'branchId': 'br_9',
          },
        };
      final logger = DiagnosticsLogger();
      final client = P1HttpClient(
        config: ServerConfigController(
            storagePrefix: 'test', logger: logger),
        logger: logger,
        clientAppName: 'test',
        transport: transport,
      );
      final auth = RemoteAuthGateway(client);
      await auth.register(
        name: 'كابتن',
        phone: '01012345678',
        password: 'secret1',
        role: UserRole.courier,
        branchId: 'br_9',
        courierRegistrationCode: '0427',
      );
      final body = jsonDecode(transport.lastBody!) as Map<String, dynamic>;
      expect(body['branchId'], 'br_9');
      expect(body['courierRegistrationCode'], '0427');
      expect(body['role'], 'courier');
      expect(logger.exportRedactedReport().contains('0427'), isFalse);
    });

    test('redactor scrubs courierRegistrationCode values', () {
      final clean = SecretRedactor.redact(
          '{"courierRegistrationCode":"0427"} courierRegistrationCode=0427');
      expect(clean.contains('0427'), isFalse);
    });
  });

  group('card widget + ring', () {
    CourierRegistrationCode codeAt(int nowMs, {int remainingMs = 120000}) {
      return CourierRegistrationCode(
        branchId: 'br_1',
        code: '0427',
        expiresAtMs: nowMs + remainingMs,
        serverTimeMs: nowMs,
        receivedAtLocalMs: nowMs,
        ttlSeconds: 120,
      );
    }

    Widget wrap(Widget child) => MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        );

    testWidgets('shows big code + ring, no numeric countdown text',
        (tester) async {
      var now = 1000000;
      await tester.pumpWidget(wrap(CourierRegistrationCodeCard(
        role: UserRole.branchStaff,
        branches: <BranchModel>[_branch('br_1', 'فرع الرئيسي')],
        selectedBranchId: null,
        userBranchId: 'br_1',
        code: codeAt(now),
        isLoading: false,
        errorAr: null,
        onBranchSelected: (_) {},
        onRefresh: () {},
        nowMsProvider: () => now,
      )));
      await tester.pump();
      expect(find.text('كود تسجيل الدليفري'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('courier_code_value')),
          findsOneWidget);
      expect(find.text('0427'), findsOneWidget);
      final ring = tester.widget<CourierCodeRing>(
          find.byKey(const ValueKey<String>('courier_code_ring')));
      expect(ring.fraction, 1.0);
      expect(ring.urgent, isFalse);
      // No mm:ss counter rendered as text.
      expect(find.textContaining('02:00'), findsNothing);
      expect(find.textContaining('01:'), findsNothing);

      // Half the lifetime passes: ring halves, still no numeric counter.
      now += 60000;
      await tester.pump(const Duration(milliseconds: 150));
      final ring2 = tester.widget<CourierCodeRing>(
          find.byKey(const ValueKey<String>('courier_code_ring')));
      expect(ring2.fraction, closeTo(0.5, 0.01));

      // Near expiry the ring turns urgent.
      now += 50000;
      await tester.pump(const Duration(milliseconds: 150));
      final ring3 = tester.widget<CourierCodeRing>(
          find.byKey(const ValueKey<String>('courier_code_ring')));
      expect(ring3.urgent, isTrue);
      expect(ring3.fraction, lessThan(0.1));
    });

    testWidgets('expiry fires onExpired once; rotated code resets ring',
        (tester) async {
      var now = 1000000;
      var expiredCalls = 0;
      CourierRegistrationCode? current = codeAt(now, remainingMs: 30000);
      await tester.pumpWidget(wrap(StatefulBuilder(
        builder: (context, setState) => CourierRegistrationCodeCard(
          role: UserRole.owner,
          branches: <BranchModel>[_branch('br_1', 'فرع الرئيسي')],
          selectedBranchId: 'br_1',
          userBranchId: null,
          code: current,
          isLoading: false,
          errorAr: null,
          onBranchSelected: (_) {},
          onRefresh: () {},
          onExpired: () {
            expiredCalls++;
            // Simulate the refetch returning the rotated fresh code.
            setState(() => current = codeAt(now));
          },
          nowMsProvider: () => now,
        ),
      )));
      await tester.pump();
      now += 31000;
      await tester.pump(const Duration(milliseconds: 250));
      expect(expiredCalls, 1);
      final ring = tester.widget<CourierCodeRing>(
          find.byKey(const ValueKey<String>('courier_code_ring')));
      expect(ring.fraction, closeTo(1.0, 0.01));
    });

    testWidgets('hidden for courier/customer; owner gets branch dropdown',
        (tester) async {
      var now = 1000000;
      for (final role in <UserRole>[UserRole.courier, UserRole.customer]) {
        await tester.pumpWidget(wrap(CourierRegistrationCodeCard(
          role: role,
          branches: <BranchModel>[_branch('br_1', 'فرع الرئيسي')],
          selectedBranchId: 'br_1',
          userBranchId: 'br_1',
          code: codeAt(now),
          isLoading: false,
          errorAr: null,
          onBranchSelected: (_) {},
          onRefresh: () {},
          nowMsProvider: () => now,
        )));
        await tester.pump();
        expect(find.text('كود تسجيل الدليفري'), findsNothing);
        expect(find.text('0427'), findsNothing);
      }
      await tester.pumpWidget(wrap(CourierRegistrationCodeCard(
        role: UserRole.owner,
        branches: <BranchModel>[
          _branch('br_1', 'فرع الرئيسي'),
          _branch('br_2', 'فرع تاني'),
        ],
        selectedBranchId: 'br_1',
        userBranchId: null,
        code: codeAt(now),
        isLoading: false,
        errorAr: null,
        onBranchSelected: (_) {},
        onRefresh: () {},
        nowMsProvider: () => now,
      )));
      await tester.pump();
      expect(
          find.byKey(
              const ValueKey<String>('courier_code_branch_dropdown')),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey<String>('courier_code_refresh_btn')),
          findsOneWidget);
    });
  });
}
