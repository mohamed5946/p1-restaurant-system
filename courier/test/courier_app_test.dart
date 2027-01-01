import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p1_courier/main.dart';
import 'package:p1_courier/services/courier_location_service.dart';
import 'package:p1_courier/view_models/courier_view_model.dart';
import 'package:p1_shared/p1_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _orderJson({
  required String id,
  required String number,
  required String status,
  String? phone = '01123456789',
  String? courierId,
  int total = 18500,
}) {
  return <String, dynamic>{
    'id': id,
    'order_number': number,
    'customer_id': 'usr_c1',
    'customer_name': 'ياسين طارق عبد العزيز',
    'customer_phone': phone,
    'branch_id': 'br_qd1',
    'branch_name_ar': 'قدورة — الفرع الرئيسي',
    'branch_address_ar': 'الشارع العمومي',
    'branch_lat': 30.0626,
    'branch_lng': 31.3357,
    'routed_automatically': 1,
    'routing_reason': 'أقرب فرع مؤهل',
    'distance_km': 0.4,
    'eta_minutes': 20,
    'delivery_label': 'البيت',
    'delivery_street': 'عمارة 14 شقة 5',
    'delivery_area': 'المنطقة الأولى',
    'delivery_landmark': 'أمام الصيدلية',
    'delivery_lat': 30.0628,
    'delivery_lng': 31.3359,
    'status': status,
    'subtotal_piasters': 16000,
    'discount_piasters': 0,
    'delivery_fee_piasters': 2500,
    'total_piasters': total,
    'customer_note': 'اتصل عند الوصول للبوابة',
    'courier_id': courierId,
    'accept_deadline_at': 0,
    'created_at': 1766710000000,
    'items': <Map<String, dynamic>>[
      <String, dynamic>{
        'item_id': 'qd-koshary',
        'name_ar': 'كشري قدورة سوبر',
        'qty': 2,
        'unit_price_piasters': 8000,
        'line_total_piasters': 16000,
        'item_note': 'شطة خارجية',
        'mods_summary_ar': 'كبير',
      },
    ],
  };
}

class _FakeLocation implements CourierLocationProvider {
  CourierGpsResult result =
      const CourierGpsResult(acquired: false, statusAr: 'بدون GPS في الاختبار');

  @override
  Future<CourierGpsResult> resolveCurrentLocation() async => result;
}

class _FakeAuth implements AuthGateway {
  String? lastBranchId;
  String? lastCourierCode;
  ApiException? registerError;
  @override
  Future<ServerHealthStatus> checkServerHealth() async =>
      const ServerHealthStatus(
        ok: true,
        service: 'qadora-api',
        branchesCount: 1,
        latencyMs: 2,
      );

  @override
  Future<AuthSession> login({
    required String phone,
    required String password,
    List<UserRole>? expectedRoles,
  }) async {
    return const AuthSession(
      token: 'fake-token',
      user: UserModel(
        id: 'usr_courier_1',
        name: 'كابتن محمود سعيد',
        phone: '01098765432',
        role: UserRole.courier,
      ),
    );
  }

  @override
  Future<AuthSession> register({
    required String name,
    required String phone,
    required String password,
    required UserRole role,
    String? branchId,
    String? courierRegistrationCode,
  }) async {
    lastBranchId = branchId;
    lastCourierCode = courierRegistrationCode;
    final err = registerError;
    if (err != null) throw err;
    return AuthSession(
      token: 'fake-token',
      user: UserModel(id: 'usr_new', name: name, phone: phone, role: role),
    );
  }

  @override
  Future<List<BranchModel>> listRegistrationBranches() async =>
      <BranchModel>[
        const BranchModel(
          id: 'br_qd1',
          nameAr: 'قدورة — الفرع الرئيسي',
          nameEn: 'Main',
          addressAr: 'الشارع العمومي',
          lat: 30.06,
          lng: 31.33,
          deliveryRadiusKm: 5,
          zones: <String>[],
          isOpen: true,
          maxActiveOrders: 25,
          activeOrdersCount: 0,
          prepBaseMinutes: 12,
          deliveryFeePiasters: 2500,
          printerIp: '',
          printerPort: 9100,
        ),
      ];

  @override
  Future<AuthSession> bootstrapFirstOwner({
    required String name,
    required String phone,
    required String password,
    required String bootstrapSecret,
  }) =>
      throw UnimplementedError();

  @override
  Future<UserModel> fetchMe() async => const UserModel(
        id: 'usr_courier_1',
        name: 'كابتن محمود سعيد',
        phone: '01098765432',
        role: UserRole.courier,
      );

  @override
  Future<OtpChallengeResponse> requestOtp({
    required String phone,
    String purpose = 'identity_verify',
  }) async =>
      const OtpChallengeResponse(sent: true, expiresAt: 0);

  @override
  Future<OtpVerifyResult> verifyOtp({
    required String phone,
    required String code,
    String purpose = 'identity_verify',
  }) async =>
      OtpVerifyResult(
        verified: code == '123456',
        message: code == '123456' ? 'Identity verified' : 'كود غير صحيح',
        attemptsLeft: 3,
        lockedUntil: 0,
      );
}

class _FakeCourierGateway implements CourierOperationsGateway {
  final String correctPin = '4829';
  double? lastDeliverLat;
  double? lastDeliverLng;
  double? lastDeliverAccuracy;
  ApiException? deliverError;
  bool courierOnline = true;
  final List<Map<String, dynamic>> ready = <Map<String, dynamic>>[
    _orderJson(id: 'o1', number: 'QD-1001', status: 'ready'),
    _orderJson(id: 'o2', number: 'QD-1002', status: 'ready', total: 22000),
  ];
  final List<Map<String, dynamic>> mine = <Map<String, dynamic>>[];
  int unsettledPiasters = 0;
  int unsettledCount = 0;

  @override
  Future<UserModel> updatePresence({
    required bool isOnline,
    double? lat,
    double? lng,
  }) async {
    courierOnline = isOnline;
    return UserModel(
      id: 'usr_courier_1',
      name: 'كابتن محمود سعيد',
      phone: '01098765432',
      role: UserRole.courier,
      isOnline: isOnline,
    );
  }

  @override
  Future<List<OrderModel>> listReadyOrders({double? lat, double? lng}) async =>
      courierOnline
          ? ready.map(OrderModel.fromJson).toList()
          : const <OrderModel>[];

  @override
  Future<List<OrderModel>> listMyCourierOrders() async =>
      mine.map(OrderModel.fromJson).toList();

  @override
  Future<OrderModel> pickupOrder(String orderId) async {
    if (mine.any(
      (o) =>
          o['status'] == 'out_for_delivery' ||
          o['status'] == 'returning_to_branch',
    )) {
      throw const ApiException(
        statusCode: 409,
        code: 'ORDER_STATE_ERROR',
        messageAr: 'لديك طلب نشط بالفعل',
      );
    }
    final idx = ready.indexWhere((o) => o['id'] == orderId);
    final picked = Map<String, dynamic>.from(ready.removeAt(idx))
      ..['status'] = 'out_for_delivery'
      ..['courier_id'] = 'usr_courier_1';
    mine.add(picked);
    return OrderModel.fromJson(picked);
  }

  @override
  Future<OrderModel> deliverOrderWithPin({
    required String orderId,
    required String pin,
    double? lat,
    double? lng,
    double? accuracyMeters,
  }) async {
    final err = deliverError;
    if (err != null) throw err;
    lastDeliverLat = lat;
    lastDeliverLng = lng;
    lastDeliverAccuracy = accuracyMeters;
    if (pin != correctPin) {
      throw const ApiException(
        statusCode: 400,
        code: 'ORDER_STATE_ERROR',
        messageAr: 'كود تأكيد الاستلام (4 أرقام) غير صحيح',
      );
    }
    final idx = mine.indexWhere((o) => o['id'] == orderId);
    final delivered = Map<String, dynamic>.from(mine[idx])
      ..['status'] = 'delivered'
      ..['customer_phone'] = null
      ..['customerPhoneRedacted'] = true;
    mine[idx] = delivered;
    unsettledCount += 1;
    unsettledPiasters += (delivered['total_piasters'] as int);
    return OrderModel.fromJson(delivered);
  }

  @override
  Future<OrderModel> reportDeliveryFailed({
    required String orderId,
    required String reason,
    String note = '',
  }) async {
    final idx = mine.indexWhere((o) => o['id'] == orderId);
    final returning = Map<String, dynamic>.from(mine[idx])
      ..['status'] = 'returning_to_branch'
      ..['failure_reason'] = reason
      ..['failure_note'] = note
      ..['customer_phone'] = null
      ..['customerPhoneRedacted'] = true;
    mine[idx] = returning;
    // Failed delivery NEVER adds to unsettledCount or unsettledPiasters!
    return OrderModel.fromJson(returning);
  }

  void simulateBranchConfirmedReturn(String orderId) {
    final idx = mine.indexWhere((o) => o['id'] == orderId);
    if (idx != -1) {
      mine[idx] = Map<String, dynamic>.from(mine[idx])
        ..['status'] = 'returned_to_branch';
    }
  }

  @override
  Future<CourierCashSummaryModel> fetchCashSummary() async =>
      CourierCashSummaryModel(
        unsettledOrdersCount: unsettledCount,
        unsettledCashPiasters: unsettledPiasters,
        unsettledOrders: const <Map<String, dynamic>>[],
        settlements: const <CourierSettlementModel>[],
      );

  @override
  Future<CourierCashSummaryModel> submitSettlement({String notes = ''}) async {
    final settled = CourierSettlementModel(
      id: 'stl_1',
      courierName: 'كابتن محمود سعيد',
      ordersCount: unsettledCount,
      collectedCashPiasters: unsettledPiasters,
      notes: notes,
      createdAt: 1766720000000,
    );
    unsettledCount = 0;
    unsettledPiasters = 0;
    return CourierCashSummaryModel(
      unsettledOrdersCount: 0,
      unsettledCashPiasters: 0,
      unsettledOrders: const <Map<String, dynamic>>[],
      settlements: <CourierSettlementModel>[settled],
    );
  }
}

Future<(CourierViewModel, _FakeCourierGateway)> _loggedInVm() async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    't_courier_base_url': 'https://old-wrong-url.workers.dev',
  });
  final logger = DiagnosticsLogger();
  final config = ServerConfigController(
    storagePrefix: 't_courier',
    logger: logger,
  );
  await config.load();
  expect(config.baseUrl, 'https://p1-restaurant-api.ma4670156.workers.dev');

  final gateway = _FakeCourierGateway();
  final vm = CourierViewModel(
    config: config,
    authGateway: _FakeAuth(),
    courierGateway: gateway,
    logger: logger,
    locationProvider: _FakeLocation(),
  );
  final ok = await vm.login(
    phone: '01098765432',
    password: 'StrongPassword1',
    rememberMe: false,
  );
  expect(ok, isTrue);
  return (vm, gateway);
}

void main() {
  test(
    'customerPhone is hidden BEFORE pickup (ready), visible ONLY during out_for_delivery, and hidden AFTER delivery',
    () async {
      final (vm, gateway) = await _loggedInVm();
      await vm.refreshWorkspace();

      expect(vm.readyOrders.length, 2);
      expect(vm.readyOrders.first.deliveryPin, isNull);
      // Before pickup: customer phone MUST be redacted!
      expect(vm.readyOrders.first.customerPhone, isNull);
      expect(vm.readyOrders.first.customerPhoneRedacted, isTrue);

      final first = await vm.pickupOrder('o1');
      expect(first, isTrue);
      expect(vm.hasActiveOrder, isTrue);
      expect(vm.activeOrder!.orderNumber, 'QD-1001');
      expect(vm.activeOrder!.customerPhone, '01123456789');

      // Single-active-order blocks second pickup
      final second = await vm.pickupOrder('o2');
      expect(second, isFalse);

      // Wrong PIN rejected; correct PIN delivers and hides phone
      expect(await vm.confirmDeliveryWithPin('0000'), isFalse);
      expect(await vm.confirmDeliveryWithPin(gateway.correctPin), isTrue);
      expect(vm.hasActiveOrder, isFalse);
      expect(vm.lastDeliveredOrder!.customerPhone, isNull);
      expect(vm.cashSummary!.unsettledCashPiasters, 18500);
      vm.dispose();
    },
  );

  test(
    'failed delivery requires mandatory reason, hides customer phone, adds ZERO cash, and locks courier until branch confirms return',
    () async {
      final (vm, gateway) = await _loggedInVm();
      await vm.refreshWorkspace();
      await vm.pickupOrder('o1');

      // Empty reason is rejected
      final emptyAttempt = await vm.reportFailedDelivery(reason: ' ');
      expect(emptyAttempt, isFalse);
      expect(vm.activeOrder!.status, OrderStatus.outForDelivery);

      // Valid reason transitions to returningToBranch, hides phone, adds 0 cash, keeps courier locked
      final reported = await vm.reportFailedDelivery(
        reason: 'العميل لا يرد على الهاتف',
        note: 'تم الاتصال 3 مرات',
      );
      expect(reported, isTrue);
      expect(vm.hasActiveOrder, isTrue);
      expect(vm.activeOrder!.status, OrderStatus.returningToBranch);
      expect(vm.activeOrder!.customerPhone, isNull);
      expect(vm.cashSummary!.unsettledCashPiasters, 0);

      // Cannot pick up another order while returningToBranch!
      expect(await vm.pickupOrder('o2'), isFalse);

      // Once branch confirms receipt of returned order -> courier is freed!
      gateway.simulateBranchConfirmedReturn('o1');
      await vm.refreshWorkspace();
      expect(vm.hasActiveOrder, isFalse);
      expect(vm.cashSummary!.unsettledCashPiasters, 0);
      expect(await vm.pickupOrder('o2'), isTrue);
      vm.dispose();
    },
  );

  testWidgets(
    'Courier UI shows Qadora branding, zero server URL / demo chips, empty PIN boxes, and failed delivery button',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final logger = DiagnosticsLogger();
      final config = ServerConfigController(
        storagePrefix: 't_courier_ui',
        logger: logger,
      );
      await config.load();
      final gateway = _FakeCourierGateway();
      final vm = CourierViewModel(
        config: config,
        authGateway: _FakeAuth(),
        courierGateway: gateway,
        logger: logger,
        locationProvider: _FakeLocation(),
      );

      await tester.pumpWidget(CourierApp(viewModel: vm));
      await tester.pumpAndSettle();

      expect(find.textContaining('قدورة'), findsWidgets);
      expect(find.textContaining('جولدن جريل'), findsNothing);
      expect(find.text('السيرفر السحابي'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('demo_courier_fill_chip')),
        findsNothing,
      );
      expect(
        find.textContaining('https://p1-restaurant-api'),
        findsNothing,
      );

      await vm.login(
        phone: '01098765432',
        password: 'StrongPassword1',
        rememberMe: false,
      );
      await vm.refreshWorkspace();
      await vm.pickupOrder('o1');
      await tester.pumpAndSettle();

      // Active delivery tab displays empty PIN boxes and failed delivery button
      for (int i = 0; i < 4; i++) {
        final field = tester.widget<TextField>(
          find.byKey(ValueKey<String>('delivery_pin_box_$i')),
        );
        expect(field.controller?.text ?? '', isEmpty);
      }
      expect(
        find.byKey(const ValueKey<String>('report_failed_delivery_btn')),
        findsOneWidget,
      );
      vm.dispose();
    },
  );

  test(
    'courier registration requires branch + 4-digit code and passes both to server',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final logger = DiagnosticsLogger();
      final config =
          ServerConfigController(storagePrefix: 't_courier_reg', logger: logger);
      await config.load();
      final auth = _FakeAuth();
      final vm = CourierViewModel(
        config: config,
        authGateway: auth,
        courierGateway: _FakeCourierGateway(),
        logger: logger,
        locationProvider: _FakeLocation(),
      );

      // No branch selected.
      expect(
        await vm.registerCourier(
          name: 'كابتن جديد',
          phone: '01012345678',
          password: 'secret1',
          rememberMe: false,
          branchId: null,
          courierRegistrationCode: '0427',
        ),
        isFalse,
      );
      expect(vm.authErrorAr, contains('اختر الفرع'));

      // Code not 4 digits: rejected locally, server never called.
      expect(
        await vm.registerCourier(
          name: 'كابتن جديد',
          phone: '01012345678',
          password: 'secret1',
          rememberMe: false,
          branchId: 'br_qd1',
          courierRegistrationCode: '427',
        ),
        isFalse,
      );
      expect(vm.authErrorAr, contains('4 أرقام'));
      expect(auth.lastCourierCode, isNull);

      // Expired code: clear Arabic error from the server code.
      auth.registerError = const ApiException(
        statusCode: 400,
        code: 'COURIER_CODE_EXPIRED',
        messageAr: 'expired',
      );
      expect(
        await vm.registerCourier(
          name: 'كابتن جديد',
          phone: '01012345678',
          password: 'secret1',
          rememberMe: false,
          branchId: 'br_qd1',
          courierRegistrationCode: '0427',
        ),
        isFalse,
      );
      expect(vm.authErrorAr, contains('انتهت صلاحيته'));
      expect(auth.lastBranchId, 'br_qd1');
      expect(auth.lastCourierCode, '0427');

      // Fresh code succeeds.
      auth.registerError = null;
      expect(
        await vm.registerCourier(
          name: 'كابتن جديد',
          phone: '01012345678',
          password: 'secret1',
          rememberMe: false,
          branchId: 'br_qd1',
          courierRegistrationCode: '9876',
        ),
        isTrue,
      );
      expect(vm.isLoggedIn, isTrue);
      vm.dispose();
    },
  );

  testWidgets(
    'registration form shows branch + code field with explanation, profile has no identity OTP',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final logger = DiagnosticsLogger();
      final config =
          ServerConfigController(storagePrefix: 't_courier_reg_ui', logger: logger);
      await config.load();
      final vm = CourierViewModel(
        config: config,
        authGateway: _FakeAuth(),
        courierGateway: _FakeCourierGateway(),
        logger: logger,
        locationProvider: _FakeLocation(),
      );
      await tester.pumpWidget(CourierApp(viewModel: vm));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('auth_mode_register')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('courier_branch_dropdown')),
        findsOneWidget,
      );
      expect(
        find.byKey(
            const ValueKey<String>('courier_registration_code_input')),
        findsOneWidget,
      );
      expect(
        find.textContaining('اطلب الكود الحالي من مسؤول الفرع في المطعم'),
        findsOneWidget,
      );
      expect(find.textContaining('بيتجدد كل دقيقتين'), findsOneWidget);

      await vm.login(
        phone: '01098765432',
        password: 'secret1',
        rememberMe: false,
      );
      await tester.pumpAndSettle();
      vm.setTab(3);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('open_identity_otp_modal_btn')),
        findsNothing,
      );
      expect(find.textContaining('توثيق الهوية'), findsNothing);
      expect(find.textContaining('6 أرقام'), findsNothing);
      vm.dispose();
    },
  );
}
