import 'package:flutter_test/flutter_test.dart';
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
  int total = 47550,
}) {
  return <String, dynamic>{
    'id': id,
    'order_number': number,
    'customer_id': 'usr_c1',
    'customer_name': 'ياسين طارق عبد العزيز',
    'customer_phone': phone,
    'branch_id': 'br_nasr',
    'branch_name_ar': 'جولدن جريل — فرع مدينة نصر',
    'branch_address_ar': '42 شارع عباس العقاد، مدينة نصر',
    'branch_lat': 30.0626,
    'branch_lng': 31.3357,
    'routed_automatically': 1,
    'routing_reason': 'أقرب فرع مؤهل',
    'distance_km': 0.4,
    'eta_minutes': 22,
    'delivery_label': 'البيت',
    'delivery_street': 'شارع عباس العقاد عمارة 14',
    'delivery_area': 'مدينة نصر',
    'delivery_lat': 30.0628,
    'delivery_lng': 31.3359,
    'status': status,
    'subtotal_piasters': 53000,
    'discount_piasters': 7950,
    'delivery_fee_piasters': 2500,
    'total_piasters': total,
    'customer_note': '',
    'courier_id': courierId,
    'accept_deadline_at': 0,
    'created_at': 1766710000000,
    'items': <Map<String, dynamic>>[],
  };
}

class _FakeLocation implements CourierLocationProvider {
  @override
  Future<CourierGpsResult> resolveCurrentLocation() async =>
      const CourierGpsResult(acquired: false, statusAr: 'بدون GPS في الاختبار');
}

class _FakeAuth implements AuthGateway {
  @override
  Future<ServerHealthStatus> checkServerHealth() async => const ServerHealthStatus(
        ok: true,
        service: 'fake',
        branchesCount: 2,
        latencyMs: 1,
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
        name: 'محمود سعيد',
        phone: '01000000004',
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
  }) async {
    return AuthSession(
      token: 'fake-token',
      user: UserModel(id: 'usr_new', name: name, phone: phone, role: role),
    );
  }

  @override
  Future<UserModel> fetchMe() async => const UserModel(
        id: 'usr_courier_1',
        name: 'محمود سعيد',
        phone: '01000000004',
        role: UserRole.courier,
      );

  @override
  Future<OtpChallengeResponse> requestOtp({
    required String phone,
    String purpose = 'identity_verify',
  }) async =>
      const OtpChallengeResponse(sent: true, expiresAt: 0, demoCode: '123456');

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
  final List<Map<String, dynamic>> ready = <Map<String, dynamic>>[
    _orderJson(id: 'o1', number: 'GG-1001', status: 'ready'),
    _orderJson(id: 'o2', number: 'GG-1002', status: 'ready', total: 28000),
  ];
  final List<Map<String, dynamic>> mine = <Map<String, dynamic>>[];
  int unsettledPiasters = 0;
  int unsettledCount = 0;

  @override
  Future<UserModel> updatePresence({
    required bool isOnline,
    double? lat,
    double? lng,
  }) async =>
      UserModel(
        id: 'usr_courier_1',
        name: 'محمود سعيد',
        phone: '01000000004',
        role: UserRole.courier,
        isOnline: isOnline,
      );

  @override
  Future<List<OrderModel>> listReadyOrders({double? lat, double? lng}) async =>
      ready.map(OrderModel.fromJson).toList();

  @override
  Future<List<OrderModel>> listMyCourierOrders() async =>
      mine.map(OrderModel.fromJson).toList();

  @override
  Future<OrderModel> pickupOrder(String orderId) async {
    if (mine.any((o) => o['status'] == 'out_for_delivery')) {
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
  }) async {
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
      courierName: 'محمود سعيد',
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
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final logger = DiagnosticsLogger();
  final config = ServerConfigController(storagePrefix: 't_courier', logger: logger);
  await config.load();
  final gateway = _FakeCourierGateway();
  final vm = CourierViewModel(
    config: config,
    authGateway: _FakeAuth(),
    courierGateway: gateway,
    logger: logger,
    locationProvider: _FakeLocation(),
  );
  final ok = await vm.login(
    phone: '01000000004',
    password: 'Golden@Courier1',
    rememberMe: false,
  );
  expect(ok, isTrue);
  return (vm, gateway);
}

void main() {
  test('courier sees ready orders, picks one, and is blocked from a second', () async {
    final (vm, _) = await _loggedInVm();
    await vm.refreshWorkspace();

    expect(vm.readyOrders.length, 2);
    expect(vm.readyOrders.first.deliveryPin, isNull);

    final first = await vm.pickupOrder('o1');
    expect(first, isTrue);
    expect(vm.hasActiveOrder, isTrue);
    expect(vm.activeOrder!.orderNumber, 'GG-1001');
    expect(vm.activeOrder!.customerPhone, '01123456789');

    final second = await vm.pickupOrder('o2');
    expect(second, isFalse);
    expect(vm.operationErrorAr, contains('GG-1001'));
    vm.dispose();
  });

  test('wrong PIN is rejected; correct PIN delivers and hides customer phone', () async {
    final (vm, gateway) = await _loggedInVm();
    await vm.refreshWorkspace();
    await vm.pickupOrder('o1');

    final bad = await vm.confirmDeliveryWithPin('0000');
    expect(bad, isFalse);
    expect(vm.pinErrorAr, isNotNull);
    expect(vm.hasActiveOrder, isTrue);

    final good = await vm.confirmDeliveryWithPin(gateway.correctPin);
    expect(good, isTrue);
    expect(vm.hasActiveOrder, isFalse);
    final delivered = vm.lastDeliveredOrder!;
    expect(delivered.status, OrderStatus.delivered);
    expect(delivered.customerPhone, isNull);
    expect(delivered.customerPhoneRedacted, isTrue);
    vm.dispose();
  });

  test('cash summary shows collected COD and settlement zeroes it', () async {
    final (vm, gateway) = await _loggedInVm();
    await vm.refreshWorkspace();
    await vm.pickupOrder('o1');
    await vm.confirmDeliveryWithPin(gateway.correctPin);

    expect(vm.cashSummary!.unsettledCashPiasters, 47550);
    expect(vm.cashSummary!.unsettledOrdersCount, 1);
    expect(
      P1Formatters.formatMoneyFullPiasters(vm.cashSummary!.unsettledCashPiasters),
      '475.50 جنيه',
    );

    final settled = await vm.submitEndOfDaySettlement(notes: 'وردية المساء');
    expect(settled, isTrue);
    expect(vm.cashSummary!.unsettledCashPiasters, 0);
    expect(vm.cashSummary!.settlements.length, 1);
    vm.dispose();
  });
}
