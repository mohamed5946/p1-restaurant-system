@Tags(<String>['golden-capture'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p1_customer/main.dart';
import 'package:p1_customer/view_models/customer_view_model.dart';
import 'package:p1_shared/p1_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _VisualCustAuth implements AuthGateway {
  @override
  Future<ServerHealthStatus> checkServerHealth() async =>
      const ServerHealthStatus(ok: true, service: 'qadora', branchesCount: 1, latencyMs: 3);

  @override
  Future<AuthSession> login({
    required String phone,
    required String password,
    List<UserRole>? expectedRoles,
  }) async =>
      const AuthSession(
        token: 'tok',
        user: UserModel(id: 'u1', name: 'عميل قدورة', phone: '01012345678', role: UserRole.customer),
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

class _VisualCustGateway implements CustomerCatalogAndOrderGateway {
  static const BranchModel branch = BranchModel(
    id: 'br_1',
    nameAr: 'قدورة — الفرع الرئيسي',
    nameEn: 'Qadora Main',
    addressAr: 'الشارع الرئيسي',
    lat: 30.05,
    lng: 31.33,
    deliveryRadiusKm: 8.5,
    zones: <String>['الحي الأول'],
    isOpen: true,
    maxActiveOrders: 25,
    activeOrdersCount: 3,
    prepBaseMinutes: 14,
    deliveryFeePiasters: 2500,
    printerIp: '',
    printerPort: 9100,
  );

  @override
  Future<List<BranchModel>> listBranches() async => const <BranchModel>[branch];

  @override
  Future<List<CategoryModel>> listCategories() async => const <CategoryModel>[
        CategoryModel(id: 'koshary', nameAr: 'كشري', nameEn: 'Koshary', iconKey: 'koshary', tintHex: '#5E2299'),
        CategoryModel(id: 'tagine', nameAr: 'طواجن', nameEn: 'Tagines', iconKey: 'tagine', tintHex: '#EA9508'),
        CategoryModel(id: 'crepe', nameAr: 'كريبات', nameEn: 'Crepes', iconKey: 'crepe', tintHex: '#FAAE09'),
        CategoryModel(id: 'pizza', nameAr: 'بيتزا', nameEn: 'Pizza', iconKey: 'pizza', tintHex: '#342F50'),
      ];

  @override
  Future<RoutingResolutionModel> resolveRoutingAndMenu({
    double? lat,
    double? lng,
    String? area,
    String? street,
    String? manualBranchId,
    List<CartOrderItemInput> items = const <CartOrderItemInput>[],
  }) async {
    final cats = await listCategories();
    const menuItems = <MenuItemModel>[
      MenuItemModel(
        id: 'm1',
        categoryId: 'koshary',
        nameAr: 'علبة كشري قدورة سوبر',
        nameEn: 'Super Koshary',
        descriptionAr: 'أرز وعدس بجبة وحمص وبصل مقرمش مع الصلصة والدقة',
        descriptionEn: '',
        basePricePiasters: 6500,
        effectivePricePiasters: 6500,
        priceStatus: 'none',
        isAvailable: true,
        calories: 540,
        prepMinutes: 10,
        rating: 4.9,
        reviewsLabel: '1.1k',
        imageUrl: '',
        forYou: true,
        options: <MenuOptionGroupModel>[],
      ),
      MenuItemModel(
        id: 'm2',
        categoryId: 'tagine',
        nameAr: 'طاجن مكرونة فرن قدورة',
        nameEn: 'Oven Pasta Tagine',
        descriptionAr: 'طاجن فخار ساخن من الفرن مع صلصة قدورة الخاصة',
        descriptionEn: '',
        basePricePiasters: 8500,
        effectivePricePiasters: 8500,
        priceStatus: 'none',
        isAvailable: true,
        calories: 620,
        prepMinutes: 14,
        rating: 4.8,
        reviewsLabel: '840',
        imageUrl: '',
        forYou: true,
        options: <MenuOptionGroupModel>[],
      ),
    ];

    return RoutingResolutionModel(
      selectedBranch: branch,
      distanceKm: 1.4,
      etaMinutes: 18,
      routedAutomatically: true,
      routingReasonAr: 'أقرب فرع مفتوح ومؤهل من السيرفر',
      candidates: const <BranchCandidateModel>[
        BranchCandidateModel(branch: branch, distanceKm: 1.4, etaMinutes: 18, eligible: true),
      ],
      menu: BranchMenuBundle(
        branch: branch,
        categories: cats,
        items: menuItems,
        vouchers: const <VoucherModel>[],
      ),
    );
  }

  @override
  Future<BranchMenuBundle> fetchBranchMenu(String branchId) async =>
      (await resolveRoutingAndMenu()).menu;

  @override
  Future<OrderModel> createOrder({
    required String idempotencyKey,
    double? lat,
    double? lng,
    required String label,
    required String area,
    required String street,
    String landmark = '',
    String? manualBranchId,
    String? voucherCode,
    String customerNote = '',
    required List<CartOrderItemInput> items,
  }) =>
      throw UnimplementedError();

  @override
  Future<OrderModel> cancelOrder({required String orderId, String? reason}) =>
      throw UnimplementedError();


  @override
  Future<OrderLocationQuote> quoteOrderLocationChange({
    required String orderId,
    required GeoPoint point,
    required String label,
    required String area,
    required String street,
    String landmark = '',
  }) async =>
      const OrderLocationQuote(
        distanceKm: 3,
        deliveryFeePiasters: 2500,
        feeDifferencePiasters: 0,
        insideZone: true,
        requiresBranchApproval: false,
      );

  @override
  Future<OrderModel> confirmOrderLocationChange({
    required String orderId,
    required GeoPoint point,
    required String label,
    required String area,
    required String street,
    String landmark = '',
    required bool acceptExtraFee,
  }) =>
      throw UnimplementedError();

  @override
  Future<List<OrderModel>> listMyOrders() async => <OrderModel>[
        OrderModel.fromJson(<String, dynamic>{
          'id': 'ord_track',
          'order_number': 'QD-2041',
          'customer_id': 'u1',
          'customer_name': 'عميل قدورة',
          'branch_id': 'br_1',
          'branch_name_ar': 'قدورة — الفرع الرئيسي',
          'branch_address_ar': 'الشارع الرئيسي',
          'status': 'out_for_delivery',
          'eta_minutes': 18,
          'delivery_pin': '4829',
          'courier_name': 'كابتن كريم عادل',
          'courier_phone': '01098765432',
          'subtotal_piasters': 15000,
          'discount_piasters': 0,
          'delivery_fee_piasters': 2500,
          'total_piasters': 17500,
          'created_at': 1766710000000,
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'l1',
              'item_id': 'm1',
              'name_ar': 'علبة كشري قدورة سوبر',
              'mods_summary_ar': 'حجم وسط · تقلية إضافية',
              'item_note': 'دقة خارجية',
              'qty': 1,
              'unit_price_piasters': 6500,
              'line_total_piasters': 6500,
            },
            <String, dynamic>{
              'id': 'l2',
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
  Future<OrderModel> getOrderDetail(String orderId) async => (await listMyOrders()).first;

  @override
  Future<List<AppNotificationModel>> listNotifications() async => const <AppNotificationModel>[];

  @override
  Future<void> markNotificationsRead() async {}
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
  testWidgets('Capture 06 Customer Menu, 05 Cart Checkout, and 04 Customer 5-Stage Tracking', (tester) async {
    tester.view.physicalSize = const Size(430, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final logger = DiagnosticsLogger();
    final config = ServerConfigController(storagePrefix: 'v_cust', logger: logger);
    await config.load();
    final vm = CustomerViewModel(
      config: config,
      authGateway: _VisualCustAuth(),
      customerGateway: _VisualCustGateway(),
      logger: logger,
      enablePeriodicOrderRefresh: false,
    );

    await tester.pumpWidget(CustomerFoodieApp(viewModel: vm));
    await tester.pumpAndSettle();

    await vm.login(phone: '01012345678', password: 'Password1', rememberMe: false);
    await vm.saveAddress(
      label: 'المنزل',
      area: 'الحي الأول',
      street: 'شارع 12 عمارة 8 شقة 6',
      landmark: 'بجوار الصيدلية',
    );
    vm.quickAddToCart(vm.allMenuItems.first);
    vm.quickAddToCart(vm.allMenuItems.last);
    await tester.pumpAndSettle();

    // 06 Customer Menu (with fast mini-cart bar)
    await expectLater(
      find.byType(CustomerFoodieApp),
      matchesGoldenFile('goldens/06_qadora_customer_menu.png'),
    );

    // 05 Cart & Checkout
    await tester.tap(find.text('السلة'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(CustomerFoodieApp),
      matchesGoldenFile('goldens/05_qadora_cart_checkout.png'),
    );

    // 04 Customer 5-Stage Tracking
    await tester.tap(find.text('طلباتي'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(CustomerFoodieApp),
      matchesGoldenFile('goldens/04_qadora_customer_tracking.png'),
    );

    vm.dispose();
  });
}
