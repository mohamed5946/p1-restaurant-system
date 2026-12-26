import 'package:flutter_test/flutter_test.dart';
import 'package:p1_customer/view_models/customer_view_model.dart';
import 'package:p1_shared/p1_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCustomerAuth implements AuthGateway {
  @override
  Future<ServerHealthStatus> checkServerHealth() async =>
      const ServerHealthStatus(
        ok: true,
        service: 'fake',
        branchesCount: 2,
        latencyMs: 3,
      );

  @override
  Future<AuthSession> login({
    required String phone,
    required String password,
    List<UserRole>? expectedRoles,
  }) async =>
      AuthSession(
        token: 'cust-jwt',
        user: UserModel(
          id: 'usr_cust_1',
          name: 'محمد السيد',
          phone: phone,
          role: UserRole.customer,
        ),
      );

  @override
  Future<AuthSession> register({
    required String name,
    required String phone,
    required String password,
    required UserRole role,
  }) async =>
      AuthSession(
        token: 'cust-jwt',
        user: UserModel(id: 'usr_new', name: name, phone: phone, role: role),
      );

  @override
  Future<UserModel> fetchMe() async => const UserModel(
        id: 'usr_cust_1',
        name: 'محمد السيد',
        phone: '01000000005',
        role: UserRole.customer,
      );

  @override
  Future<OtpChallengeResponse> requestOtp({
    required String phone,
    String purpose = 'identity_verify',
  }) async =>
      const OtpChallengeResponse(sent: true, expiresAt: 0, demoCode: '112233');

  @override
  Future<OtpVerifyResult> verifyOtp({
    required String phone,
    required String code,
    String purpose = 'identity_verify',
  }) async =>
      OtpVerifyResult(
        verified: code == '112233',
        message: code == '112233' ? 'Identity verified' : 'خطأ',
        attemptsLeft: 3,
        lockedUntil: 0,
      );
}

class _FakeCustomerCatalogGateway implements CustomerCatalogAndOrderGateway {
  static const BranchModel nasrBranch = BranchModel(
    id: 'br_nasr',
    nameAr: 'جولدن جريل — فرع مدينة نصر',
    nameEn: 'Nasr City',
    addressAr: 'عباس العقاد',
    lat: 30.0626,
    lng: 31.3357,
    deliveryRadiusKm: 9.0,
    zones: <String>['مدينة نصر'],
    isOpen: true,
    maxActiveOrders: 25,
    activeOrdersCount: 2,
    prepBaseMinutes: 14,
    deliveryFeePiasters: 2500,
    printerIp: '',
    printerPort: 9100,
  );

  static const BranchModel helioBranch = BranchModel(
    id: 'br_helio',
    nameAr: 'جولدن جريل — فرع مصر الجديدة',
    nameEn: 'Heliopolis',
    addressAr: 'الكوربة',
    lat: 30.0911,
    lng: 31.3282,
    deliveryRadiusKm: 9.0,
    zones: <String>['مصر الجديدة'],
    isOpen: true,
    maxActiveOrders: 25,
    activeOrdersCount: 1,
    prepBaseMinutes: 15,
    deliveryFeePiasters: 2500,
    printerIp: '',
    printerPort: 9100,
  );

  final Map<String, OrderModel> ordersByIdemKey = <String, OrderModel>{};
  final List<OrderModel> storedOrders = <OrderModel>[];

  @override
  Future<List<BranchModel>> listBranches() async =>
      const <BranchModel>[nasrBranch, helioBranch];

  @override
  Future<RoutingResolutionModel> resolveRoutingAndMenu({
    double? lat,
    double? lng,
    String? area,
    String? street,
    String? manualBranchId,
    List<CartOrderItemInput> items = const <CartOrderItemInput>[],
  }) async {
    final chosen = manualBranchId == 'br_helio' ? helioBranch : nasrBranch;
    final menuItems = <MenuItemModel>[
      const MenuItemModel(
        id: 'double-classic',
        categoryId: 'burger',
        nameAr: 'دبل كلاسيك برجر',
        nameEn: 'Double Classic',
        descriptionAr: 'قطعتين لحم مشوي',
        descriptionEn: 'Burger',
        basePricePiasters: 16500,
        effectivePricePiasters: 16500,
        priceStatus: 'none',
        isAvailable: true,
        calories: 580,
        prepMinutes: 12,
        rating: 4.8,
        reviewsLabel: '2.1k',
        imageUrl: '',
        forYou: true,
        options: <MenuOptionGroupModel>[],
      ),
      if (chosen.id == 'br_helio')
        const MenuItemModel(
          id: 'korba-smoked-brisket',
          categoryId: 'burger',
          nameAr: 'ساندوتش بريسكت الكوربة المدخن',
          nameEn: 'Korba Brisket',
          descriptionAr: 'حصري لمصر الجديدة',
          descriptionEn: 'Helio exclusive',
          basePricePiasters: 23500,
          effectivePricePiasters: 23500,
          priceStatus: 'none',
          isAvailable: true,
          calories: 670,
          prepMinutes: 15,
          rating: 4.9,
          reviewsLabel: '510',
          imageUrl: '',
          forYou: true,
          branchOnlyId: 'br_helio',
          options: <MenuOptionGroupModel>[],
        ),
    ];

    return RoutingResolutionModel(
      selectedBranch: chosen,
      distanceKm: chosen.id == 'br_helio' ? 3.4 : 1.2,
      etaMinutes: chosen.id == 'br_helio' ? 24 : 18,
      routedAutomatically: manualBranchId == null,
      routingReasonAr: manualBranchId == null
          ? 'أقرب فرع مؤهل لإحداثيات العميل'
          : 'اختيار يدوي من العميل',
      candidates: const <BranchCandidateModel>[
        BranchCandidateModel(
          branch: nasrBranch,
          distanceKm: 1.2,
          etaMinutes: 18,
          eligible: true,
        ),
        BranchCandidateModel(
          branch: helioBranch,
          distanceKm: 3.4,
          etaMinutes: 24,
          eligible: true,
        ),
      ],
      menu: BranchMenuBundle(
        branch: chosen,
        categories: const <CategoryModel>[
          CategoryModel(
            id: 'burger',
            nameAr: 'برجر مشوي',
            nameEn: 'Burgers',
            iconKey: 'burger',
            tintHex: '#D97706',
          ),
        ],
        items: menuItems,
        vouchers: const <VoucherModel>[],
      ),
    );
  }

  @override
  Future<BranchMenuBundle> fetchBranchMenu(String branchId) async {
    final res = await resolveRoutingAndMenu(manualBranchId: branchId);
    return res.menu;
  }

  @override
  Future<OrderModel> createOrder({
    required String idempotencyKey,
    double? lat,
    double? lng,
    required String label,
    required String area,
    required String street,
    String? manualBranchId,
    String? voucherCode,
    String customerNote = '',
    required List<CartOrderItemInput> items,
  }) async {
    if (ordersByIdemKey.containsKey(idempotencyKey)) {
      return ordersByIdemKey[idempotencyKey]!;
    }
    final chosen = manualBranchId == 'br_helio' ? helioBranch : nasrBranch;
    final subtotal = items.fold<int>(0, (s, i) => s + (16500 * i.qty));
    final order = OrderModel.fromJson(<String, dynamic>{
      'id': 'ord_${ordersByIdemKey.length + 1}',
      'order_number': 'GG-9001',
      'customer_id': 'usr_cust_1',
      'customer_name': 'محمد السيد',
      'customer_phone': '01000000005',
      'branch_id': chosen.id,
      'branch_name_ar': chosen.nameAr,
      'branch_address_ar': chosen.addressAr,
      'routed_automatically': manualBranchId == null ? 1 : 0,
      'routing_reason': 'أقرب فرع مؤهل',
      'distance_km': 1.2,
      'eta_minutes': 18,
      'delivery_label': label,
      'delivery_street': street,
      'delivery_area': area,
      'status': 'out_for_delivery',
      'subtotal_piasters': subtotal,
      'discount_piasters': 0,
      'delivery_fee_piasters': 2500,
      'total_piasters': subtotal + 2500,
      'customer_note': customerNote,
      'delivery_pin': '7392',
      'courier_name': 'محمود سعيد',
      'courier_phone': '01000000004',
      'accept_deadline_at': 0,
      'created_at': 1766710000000,
      'items': <Map<String, dynamic>>[],
    });
    ordersByIdemKey[idempotencyKey] = order;
    storedOrders.insert(0, order);
    return order;
  }

  @override
  Future<List<OrderModel>> listMyOrders() async => storedOrders;

  @override
  Future<OrderModel> getOrderDetail(String orderId) async =>
      storedOrders.firstWhere((o) => o.id == orderId);

  @override
  Future<List<AppNotificationModel>> listNotifications() async =>
      const <AppNotificationModel>[];

  @override
  Future<void> markNotificationsRead() async {}
}

void main() {
  test('Server-authoritative branch routing, manual branch switch updating menu, idempotent checkout & 4-digit PIN', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final logger = DiagnosticsLogger();
    final config = ServerConfigController(storagePrefix: 't_cust', logger: logger);
    await config.load();

    final fakeGateway = _FakeCustomerCatalogGateway();
    final vm = CustomerViewModel(
      config: config,
      authGateway: _FakeCustomerAuth(),
      customerGateway: fakeGateway,
      logger: logger,
      enablePeriodicOrderRefresh: false,
    );
    await vm.bootstrap();
    await vm.login(
      phone: '01000000005',
      password: 'Golden@Customer1',
      rememberMe: false,
    );

    // 1. Automatic server routing selects Nasr City (18 min, 1 dish)
    expect(vm.selectedBranch!.id, 'br_nasr');
    expect(vm.currentEtaMinutes, 18);
    expect(vm.allMenuItems.length, 1);

    // 2. Manual branch switch to Heliopolis reloads menu & unlocks Heliopolis-exclusive dish!
    final switched = await vm.selectManualBranch('br_helio');
    expect(switched, isTrue);
    expect(vm.selectedBranch!.id, 'br_helio');
    expect(vm.currentEtaMinutes, 24);
    expect(
      vm.allMenuItems.any((i) => i.id == 'korba-smoked-brisket'),
      isTrue,
    );

    // 3. Stable Idempotency-Key for identical cart payload + exact piaster preview
    vm.quickAddToCart(vm.allMenuItems.first);
    expect(vm.pricingPreview.subtotalPiasters, 16500);
    expect(vm.pricingPreview.deliveryFeePiasters, 2500);
    expect(vm.pricingPreview.totalPiasters, 19000);

    final key1 = vm.ensureCheckoutIdempotencyKey(
      label: 'البيت',
      area: 'مصر الجديدة',
      street: 'شارع بغداد 10',
    );
    final key2 = vm.ensureCheckoutIdempotencyKey(
      label: 'البيت',
      area: 'مصر الجديدة',
      street: 'شارع بغداد 10',
    );
    expect(key1, equals(key2));

    // 4. Submit order -> displays server orderNumber, 4-digit deliveryPin, and courier name/phone!
    final placed = await vm.submitOrder(
      inlineLabel: 'البيت',
      inlineArea: 'مصر الجديدة',
      inlineStreet: 'شارع بغداد 10',
    );
    expect(placed.orderNumber, 'GG-9001');
    expect(placed.branchId, 'br_helio');
    expect(placed.deliveryPin, '7392');
    expect(placed.courierName, 'محمود سعيد');
    expect(placed.courierPhone, '01000000004');
    vm.dispose();
  });
}
