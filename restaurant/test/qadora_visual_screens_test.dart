@Tags(<String>['golden-capture'])
library;

import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p1_restaurant/main.dart';
import 'package:p1_restaurant/printer/receipt_printer_gateway.dart';
import 'package:p1_restaurant/view_models/restaurant_view_model.dart';
import 'package:p1_shared/p1_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _VisualPrinter implements ReceiptPrinterGateway {
  @override
  Future<PrinterSendResult> sendEscPosReceipt({
    required String host,
    required int port,
    required ThermalReceiptModel receipt,
    Duration timeout = const Duration(seconds: 4),
  }) async =>
      const PrinterSendResult(ok: true, latencyMs: 10, messageAr: 'تمت الطباعة');
}

class _VisualRestAuth implements AuthGateway {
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
          id: 'own1',
          name: 'إدارة قدورة',
          phone: '01011223344',
          role: UserRole.owner,
          verifiedIdentity: true,
          verifiedUntil: 4102444800000,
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
  Future<OtpChallengeResponse> requestOtp({required String phone, String purpose = 'identity_verify'}) =>
      throw UnimplementedError();

  @override
  Future<OtpVerifyResult> verifyOtp({required String phone, required String code, String purpose = 'identity_verify'}) =>
      throw UnimplementedError();
}

class _VisualCourierCodeGateway implements CourierRegistrationCodeGateway {
  @override
  Future<CourierRegistrationCode> fetchCourierRegistrationCode({
    required String branchId,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // ~90s left so the ring is visibly part-way through its 2 minutes.
    return CourierRegistrationCode(
      branchId: branchId,
      code: '0427',
      expiresAtMs: now + 90000,
      serverTimeMs: now - 30000,
      receivedAtLocalMs: now - 30000,
      ttlSeconds: 120,
    );
  }
}

class _VisualRestGateway implements BranchOperationsGateway, OwnerAdminGateway {
  static const List<BranchModel> branches = <BranchModel>[
    BranchModel(
      id: 'b1',
      nameAr: 'قدورة — الفرع الأول',
      nameEn: 'Branch 1',
      addressAr: 'الشارع الرئيسي',
      lat: 30.05,
      lng: 31.33,
      deliveryRadiusKm: 8.5,
      zones: <String>['الحي الأول'],
      isOpen: true,
      maxActiveOrders: 25,
      activeOrdersCount: 4,
      prepBaseMinutes: 14,
      deliveryFeePiasters: 2500,
      printerIp: '192.168.1.200',
      printerPort: 9100,
      todayOrdersCount: 18,
      deliveredRevenuePiasters: 245000,
      printerConfigured: true,
    ),
    BranchModel(
      id: 'b2',
      nameAr: 'قدورة — الفرع الثاني',
      nameEn: 'Branch 2',
      addressAr: 'الميدان العام',
      lat: 30.08,
      lng: 31.31,
      deliveryRadiusKm: 8.5,
      zones: <String>['الحي الثاني'],
      isOpen: true,
      maxActiveOrders: 25,
      activeOrdersCount: 2,
      prepBaseMinutes: 15,
      deliveryFeePiasters: 2500,
      printerIp: '192.168.2.200',
      printerPort: 9100,
      todayOrdersCount: 14,
      deliveredRevenuePiasters: 192000,
      printerConfigured: true,
    ),
  ];

  @override
  Future<List<BranchModel>> listBranches() async => branches;

  @override
  Future<List<OrderModel>> listBranchOrders({String? branchId, String? status}) async => <OrderModel>[
        OrderModel.fromJson(<String, dynamic>{
          'id': 'o1',
          'order_number': 'QD-3011',
          'customer_id': 'c1',
          'customer_name': 'عميل قدورة',
          'branch_id': 'b1',
          'branch_name_ar': 'قدورة — الفرع الأول',
          'branch_address_ar': 'الشارع الرئيسي',
          'status': 'pending_acceptance',
          'isOverdue': true,
          'accept_deadline_at': 1766700000000,
          'created_at': 1766699800000,
          'subtotal_piasters': 15000,
          'discount_piasters': 0,
          'delivery_fee_piasters': 2500,
          'total_piasters': 17500,
          'customer_note': 'دقة خارجية',
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'li1',
              'item_id': 'm1',
              'name_ar': 'علبة كشري قدورة سوبر',
              'mods_summary_ar': 'حجم كبير · تقلية إضافية',
              'qty': 2,
              'unit_price_piasters': 7500,
              'line_total_piasters': 15000,
            },
          ],
        }),
        OrderModel.fromJson(<String, dynamic>{
          'id': 'o2',
          'order_number': 'QD-3012',
          'customer_id': 'c2',
          'customer_name': 'عميل استلام',
          'branch_id': 'b1',
          'branch_name_ar': 'قدورة — الفرع الأول',
          'branch_address_ar': 'الشارع الرئيسي',
          'status': 'ready',
          'created_at': 1766699900000,
          'subtotal_piasters': 8500,
          'discount_piasters': 0,
          'delivery_fee_piasters': 2500,
          'total_piasters': 11000,
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'li2',
              'item_id': 'm2',
              'name_ar': 'طاجن مكرونة فرن قدورة',
              'mods_summary_ar': 'عادي',
              'qty': 1,
              'unit_price_piasters': 8500,
              'line_total_piasters': 8500,
            },
          ],
        }),
      ];

  @override
  Future<OrderModel> getOrderDetail(String orderId) async => (await listBranchOrders()).first;

  @override
  Future<BranchAcceptResult> acceptOrder(String orderId) => throw UnimplementedError();

  @override
  Future<OrderModel> markOrderReady(String orderId) => throw UnimplementedError();

  @override
  Future<OrderModel> confirmReturnedOrder(String orderId) => throw UnimplementedError();

  @override
  Future<OrderModel> transferOrder({required String orderId, required String targetBranchId, required String reason}) =>
      throw UnimplementedError();


  @override
  Future<OrderModel> decideOrderLocationChange({
    required String orderId,
    required bool approve,
    String reason = '',
  }) =>
      throw UnimplementedError();

  @override
  Future<OrderModel> overrideDeliveryGeofence({
    required String orderId,
    required String reason,
    required String pin,
  }) =>
      throw UnimplementedError();

  @override
  Future<BranchModel> updateBranchStatus({
    required String branchId,
    String? nameAr,
    String? addressAr,
    double? lat,
    double? lng,
    List<String>? zones,
    int? deliveryFeePiasters,
    bool? isOpen,
    int? maxActiveOrders,
    String? printerIp,
    int? printerPort,
  }) =>
      throw UnimplementedError();

  @override
  Future<BranchMenuBundle> fetchBranchFullMenu(String branchId) async => BranchMenuBundle(
        branch: branches.first,
        categories: const <CategoryModel>[
          CategoryModel(id: 'koshary', nameAr: 'كشري', nameEn: 'Koshary', iconKey: 'koshary', tintHex: '#5E2299'),
          CategoryModel(id: 'tagine', nameAr: 'طواجن', nameEn: 'Tagines', iconKey: 'tagine', tintHex: '#EA9508'),
        ],
        items: const <MenuItemModel>[
          MenuItemModel(
            id: 'm1',
            categoryId: 'koshary',
            nameAr: 'علبة كشري قدورة سوبر',
            nameEn: 'Super Koshary',
            descriptionAr: 'عدس وحمص وبصل مقرمش',
            descriptionEn: '',
            basePricePiasters: 6500,
            effectivePricePiasters: 6500,
            priceStatus: 'none',
            isAvailable: true,
            calories: 540,
            prepMinutes: 10,
            rating: 4.9,
            reviewsLabel: '1k',
            imageUrl: '',
            forYou: true,
            options: <MenuOptionGroupModel>[],
          ),
        ],
        vouchers: const <VoucherModel>[],
      );

  @override
  Future<MenuItemModel> updateItemControl({
    required String branchId,
    required String itemId,
    bool? isAvailable,
    int? requestOverridePricePiasters,
    bool clearOverridePrice = false,
  }) =>
      throw UnimplementedError();

  @override
  Future<MenuItemModel> updateChoiceAvailability({
    required String branchId,
    required String itemId,
    required String choiceId,
    required bool isAvailable,
  }) =>
      throw UnimplementedError();

  @override
  Future<OwnerDashboardModel> fetchDashboard() async => const OwnerDashboardModel(
        totalOrders: 32,
        todayOrders: 32,
        dailyCapacityTarget: 100,
        activeBranchesCount: 2,
        totalBranchesCount: 2,
        avgAcceptMinutes: 1.4,
        grossSalesPiasters: 437000,
        deliveredSalesPiasters: 437000,
        todayDeliveredSalesPiasters: 437000,
        pendingCount: 1,
        preparingCount: 3,
        readyCount: 2,
        outForDeliveryCount: 2,
        deliveredCount: 24,
        branches: branches,
        overdueOrders: <OrderModel>[],
        pendingPriceOverrides: <Map<String, dynamic>>[],
        recentAudits: <Map<String, dynamic>>[],
        recentSettlements: <CourierSettlementModel>[],
      );

  @override
  Future<BranchModel> createBranch({
    required String nameAr,
    required String addressAr,
    required double lat,
    required double lng,
    required List<String> zones,
    required int deliveryFeePiasters,
    int maxActiveOrders = 25,
    String printerIp = '',
    int printerPort = 9100,
  }) =>
      throw UnimplementedError();

  @override
  Future<List<UserModel>> listStaffAccounts() async => const <UserModel>[];

  @override
  Future<UserModel> createStaffAccount({
    required String name,
    required String phone,
    required String password,
    required UserRole role,
    String? branchId,
  }) =>
      throw UnimplementedError();

  @override
  Future<CategoryModel> createCategory({
    required String nameAr,
    String? nameEn,
    String iconKey = 'tagine',
    String tintHex = '#5E2299',
    int? sortOrder,
  }) =>
      throw UnimplementedError();

  @override
  Future<AdminCatalogBundle> listAdminMenuItems({String? branchId}) async {
    final menu = await fetchBranchFullMenu('b1');
    return AdminCatalogBundle(categories: menu.categories, items: menu.items);
  }

  @override
  Future<MenuItemModel> createFullMenuItem({
    required String categoryId,
    required String nameAr,
    String nameEn = '',
    required String descriptionAr,
    String descriptionEn = '',
    String ingredientsAr = '',
    required int basePricePiasters,
    int calories = 0,
    int prepMinutes = 12,
    double rating = 4.8,
    String imageUrl = '',
    bool forYou = true,
    String? branchOnlyId,
    int sortOrder = 0,
    bool isActive = true,
    List<MenuOptionGroupModel> options = const <MenuOptionGroupModel>[],
  }) =>
      throw UnimplementedError();

  @override
  Future<MenuItemModel> updateFullMenuItem({
    required String itemId,
    String? categoryId,
    String? nameAr,
    String? nameEn,
    String? descriptionAr,
    String? descriptionEn,
    String? ingredientsAr,
    int? basePricePiasters,
    int? calories,
    int? prepMinutes,
    double? rating,
    String? imageUrl,
    bool? forYou,
    String? branchOnlyId,
    bool clearBranchOnly = false,
    int? sortOrder,
    bool? isActive,
    List<MenuOptionGroupModel>? options,
  }) =>
      throw UnimplementedError();

  @override
  Future<UploadedMediaModel> uploadProductImage({required Uint8List bytes, String mimeType = 'image/webp'}) =>
      throw UnimplementedError();

  @override
  Future<MenuItemModel> decidePriceOverride({required String branchId, required String itemId, required bool approve}) =>
      throw UnimplementedError();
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
  testWidgets('Capture 03 Branch Operations and 02 Owner Dashboard screens', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final logger = DiagnosticsLogger();
    final config = ServerConfigController(storagePrefix: 'v_rest', logger: logger);
    await config.load();
    final spooler = ReceiptSpoolerController(printerGateway: _VisualPrinter(), logger: logger);
    await spooler.load();
    final gw = _VisualRestGateway();

    final vm = RestaurantViewModel(
      serverConfig: config,
      authGateway: _VisualRestAuth(),
      branchGateway: gw,
      ownerGateway: gw,
      courierCodeGateway: _VisualCourierCodeGateway(),
      spooler: spooler,
      logger: logger,
      enableAutoPolling: false,
    );

    await tester.pumpWidget(RestaurantApp(viewModel: vm));
    await tester.pumpAndSettle();

    await vm.login(phone: '01011223344', password: 'Password1');
    await vm.refreshCourierRegistrationCode();
    // The code ring ticks every 100ms, so pump fixed frames instead of
    // pumpAndSettle (which would never settle while the ring animates).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // 03 Branch Operations
    await expectLater(
      find.byType(RestaurantApp),
      matchesGoldenFile('goldens/03_qadora_branch_operations.png'),
    );

    // 02 Owner Dashboard
    await tester.tap(find.text('لوحة المالك'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await expectLater(
      find.byType(RestaurantApp),
      matchesGoldenFile('goldens/02_qadora_owner_dashboard.png'),
    );

    vm.dispose();
  });
}
