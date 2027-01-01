@Tags(<String>['golden-capture'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p1_courier/main.dart';
import 'package:p1_courier/services/courier_location_service.dart';
import 'package:p1_courier/view_models/courier_view_model.dart';
import 'package:p1_shared/p1_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _VisualLocation implements CourierLocationProvider {
  @override
  Future<CourierGpsResult> resolveCurrentLocation() async =>
      const CourierGpsResult(acquired: true, lat: 30.06, lng: 31.33, statusAr: 'GPS جاهز');
}

class _VisualAuth implements AuthGateway {
  @override
  Future<ServerHealthStatus> checkServerHealth() async =>
      const ServerHealthStatus(ok: true, service: 'qadora', branchesCount: 2, latencyMs: 4);

  @override
  Future<AuthSession> login({
    required String phone,
    required String password,
    List<UserRole>? expectedRoles,
  }) async =>
      const AuthSession(
        token: 'tok',
        user: UserModel(
          id: 'c1',
          name: 'كابتن كريم عادل',
          phone: '01098765432',
          role: UserRole.courier,
        ),
      );

  @override
  Future<AuthSession> register({
    required String name,
    required String phone,
    required String password,
    required UserRole role,
    String? branchId,
    String? courierRegistrationCode,
  }) =>
      throw UnimplementedError();

  @override
  Future<List<BranchModel>> listRegistrationBranches() async =>
      const <BranchModel>[];

  @override
  Future<AuthSession> bootstrapFirstOwner({
    required String name,
    required String phone,
    required String password,
    required String bootstrapSecret,
  }) =>
      throw UnimplementedError();

  @override
  Future<UserModel> fetchMe() => throw UnimplementedError();

  @override
  Future<OtpChallengeResponse> requestOtp({
    required String phone,
    String purpose = 'identity_verify',
  }) =>
      throw UnimplementedError();

  @override
  Future<OtpVerifyResult> verifyOtp({
    required String phone,
    required String code,
    String purpose = 'identity_verify',
  }) =>
      throw UnimplementedError();
}

class _VisualCourierGateway implements CourierOperationsGateway {
  @override
  Future<UserModel> updatePresence({required bool isOnline, double? lat, double? lng}) async =>
      UserModel(id: 'c1', name: 'كابتن كريم عادل', phone: '01098765432', role: UserRole.courier, isOnline: isOnline);

  @override
  Future<List<OrderModel>> listReadyOrders({double? lat, double? lng}) async => const <OrderModel>[];

  @override
  Future<List<OrderModel>> listMyCourierOrders() async => <OrderModel>[
        OrderModel.fromJson(<String, dynamic>{
          'id': 'o_act',
          'order_number': 'QD-2041',
          'customer_id': 'u1',
          'customer_name': 'أحمد سامي',
          'customer_phone': '01012345678',
          'branch_id': 'b1',
          'branch_name_ar': 'قدورة — الفرع الرئيسي',
          'branch_address_ar': 'شارع المحطة الرئيسي',
          'status': 'out_for_delivery',
          'delivery_label': 'المنزل',
          'delivery_area': 'الحي الأول',
          'delivery_street': 'شارع 12 عمارة 8 الدور الثالث شقة 6',
          'delivery_landmark': 'بجوار الصيدلية الكبرى',
          'customer_note': 'برجاء الرن على الجرس مرة واحدة',
          'subtotal_piasters': 15500,
          'discount_piasters': 0,
          'delivery_fee_piasters': 2500,
          'total_piasters': 18000,
          'eta_minutes': 16,
          'created_at': 1766710000000,
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'l1',
              'item_id': 'i1',
              'name_ar': 'كشري قدورة سوبر',
              'mods_summary_ar': 'حجم كبير · حمص إضافي',
              'item_note': 'دقة خارجية',
              'qty': 2,
              'unit_price_piasters': 7750,
              'line_total_piasters': 15500,
            },
          ],
        }),
      ];

  @override
  Future<OrderModel> pickupOrder(String orderId) => throw UnimplementedError();

  @override
  Future<OrderModel> deliverOrderWithPin({required String orderId, required String pin, double? lat, double? lng, double? accuracyMeters}) =>
      throw UnimplementedError();

  @override
  Future<OrderModel> reportDeliveryFailed({required String orderId, required String reason, String note = ''}) =>
      throw UnimplementedError();

  @override
  Future<CourierCashSummaryModel> fetchCashSummary() async => const CourierCashSummaryModel(
        unsettledOrdersCount: 0,
        unsettledCashPiasters: 0,
        unsettledOrders: <Map<String, dynamic>>[],
        settlements: <CourierSettlementModel>[],
      );

  @override
  Future<CourierCashSummaryModel> submitSettlement({String notes = ''}) => throw UnimplementedError();
}


Future<void> _loadQadoraGoldenFonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<void> loadFamily(String family, String? path) async {
    if (path == null || path.isEmpty) return;
    final file = File(path);
    if (!file.existsSync()) return;
    final bytes = await file.readAsBytes();
    final loader = FontLoader(family)
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }

  final arabicFont = Platform.environment['QADORA_TEST_FONT'];
  for (final family in <String>['Roboto', 'sans-serif', 'Noto Sans Arabic', 'Ahem']) {
    await loadFamily(family, arabicFont);
  }
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  await loadFamily(
    'MaterialIcons',
    flutterRoot == null
        ? null
        : '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
}

void main() {
  setUpAll(_loadQadoraGoldenFonts);
  testWidgets('Capture 01 Courier Active Delivery screen', (tester) async {
    tester.view.physicalSize = const Size(430, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final logger = DiagnosticsLogger();
    final config = ServerConfigController(storagePrefix: 'v_cour', logger: logger);
    await config.load();
    final vm = CourierViewModel(
      config: config,
      authGateway: _VisualAuth(),
      courierGateway: _VisualCourierGateway(),
      logger: logger,
      locationProvider: _VisualLocation(),
    );
    await vm.login(phone: '01098765432', password: 'Password1', rememberMe: false);
    vm.setTab(1);

    await tester.pumpWidget(CourierApp(viewModel: vm));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(CourierApp),
      matchesGoldenFile('goldens/01_qadora_courier_active_delivery.png'),
    );
    vm.dispose();
  });
}
