import 'package:flutter_test/flutter_test.dart';
import 'package:p1_restaurant/printer/receipt_printer_gateway.dart';
import 'package:p1_restaurant/view_models/restaurant_view_model.dart';
import 'package:p1_shared/p1_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePrinterGateway implements ReceiptPrinterGateway {
  int printCalls = 0;
  String? lastOrderNumber;

  @override
  Future<PrinterSendResult> sendEscPosReceipt({
    required String host,
    required int port,
    required ThermalReceiptModel receipt,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    printCalls++;
    lastOrderNumber = receipt.orderNumber;
    return const PrinterSendResult(
      ok: true,
      latencyMs: 12,
      messageAr: 'تمت طباعة الإيصال بنجاح',
    );
  }
}

class _FakeAuthGateway implements AuthGateway {
  final UserRole role;
  final String? branchId;

  const _FakeAuthGateway({required this.role, this.branchId});

  @override
  Future<ServerHealthStatus> checkServerHealth() async =>
      const ServerHealthStatus(
        ok: true,
        service: 'fake',
        branchesCount: 2,
        latencyMs: 5,
      );

  @override
  Future<AuthSession> login({
    required String phone,
    required String password,
    List<UserRole>? expectedRoles,
  }) async {
    return AuthSession(
      token: 'fake-jwt',
      user: UserModel(
        id: role == UserRole.owner ? 'usr_owner' : 'usr_nasr',
        name: role == UserRole.owner ? 'أحمد المنشاوي' : 'مصطفى عبد الرحمن',
        phone: phone,
        role: role,
        branchId: branchId,
      ),
    );
  }

  @override
  Future<AuthSession> register({
    required String name,
    required String phone,
    required String password,
    required UserRole role,
  }) =>
      throw UnimplementedError();

  @override
  Future<UserModel> fetchMe() async => UserModel(
        id: 'usr_owner',
        name: 'أحمد المنشاوي',
        phone: '01000000001',
        role: role,
        branchId: branchId,
      );

  @override
  Future<OtpChallengeResponse> requestOtp({
    required String phone,
    String purpose = 'identity_verify',
  }) async =>
      const OtpChallengeResponse(sent: true, expiresAt: 0, demoCode: '654321');

  @override
  Future<OtpVerifyResult> verifyOtp({
    required String phone,
    required String code,
    String purpose = 'identity_verify',
  }) async =>
      OtpVerifyResult(
        verified: code == '654321',
        message: code == '654321' ? 'Identity verified' : 'خطأ',
        attemptsLeft: 3,
        lockedUntil: 0,
      );
}

class _FakeBranchAndOwnerState
    implements BranchOperationsGateway, OwnerAdminGateway {
  final List<BranchModel> branchesList = <BranchModel>[
    const BranchModel(
      id: 'br_nasr',
      nameAr: 'جولدن جريل — فرع مدينة نصر',
      nameEn: 'Nasr City',
      addressAr: 'عباس العقاد',
      lat: 30.0626,
      lng: 31.3357,
      deliveryRadiusKm: 8.5,
      zones: <String>['مدينة نصر'],
      isOpen: true,
      maxActiveOrders: 25,
      activeOrdersCount: 1,
      prepBaseMinutes: 14,
      deliveryFeePiasters: 2500,
      printerIp: '192.168.1.200',
      printerPort: 9100,
    ),
    const BranchModel(
      id: 'br_helio',
      nameAr: 'جولدن جريل — فرع مصر الجديدة',
      nameEn: 'Heliopolis',
      addressAr: 'الكوربة',
      lat: 30.0911,
      lng: 31.3282,
      deliveryRadiusKm: 8.5,
      zones: <String>['مصر الجديدة'],
      isOpen: true,
      maxActiveOrders: 25,
      activeOrdersCount: 0,
      prepBaseMinutes: 15,
      deliveryFeePiasters: 2500,
      printerIp: '192.168.2.200',
      printerPort: 9100,
    ),
  ];

  final List<Map<String, dynamic>> rawOrders = <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'ord_1',
      'order_number': 'GG-5001',
      'customer_id': 'c1',
      'customer_name': 'محمد السيد',
      'customer_phone': '01000000005',
      'branch_id': 'br_nasr',
      'branch_name_ar': 'جولدن جريل — فرع مدينة نصر',
      'branch_address_ar': 'عباس العقاد',
      'routed_automatically': 1,
      'routing_reason': 'أقرب فرع مؤهل',
      'distance_km': 1.1,
      'eta_minutes': 18,
      'delivery_label': 'البيت',
      'delivery_street': 'عباس العقاد',
      'delivery_area': 'مدينة نصر',
      'status': 'pending_acceptance',
      'subtotal_piasters': 16500,
      'discount_piasters': 0,
      'delivery_fee_piasters': 2500,
      'total_piasters': 19000,
      'customer_note': '',
      'accept_deadline_at': 1766700000000,
      'isOverdue': true,
      'created_at': 1766699800000,
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'li1',
          'item_id': 'double-classic',
          'name_ar': 'دبل كلاسيك برجر',
          'mods_summary_ar': 'عادي',
          'unit_price_piasters': 16500,
          'qty': 1,
          'line_total_piasters': 16500,
        },
      ],
    },
  ];

  MenuItemModel dish = const MenuItemModel(
    id: 'double-classic',
    categoryId: 'burger',
    nameAr: 'دبل كلاسيك برجر',
    nameEn: 'Double Classic',
    descriptionAr: 'لحم مشوي على اللهب',
    descriptionEn: 'Flame burger',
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
  );

  bool actorIsOwner = false;

  @override
  Future<List<BranchModel>> listBranches() async => branchesList;

  @override
  Future<List<OrderModel>> listBranchOrders({
    String? branchId,
    String? status,
  }) async {
    return rawOrders
        .where((o) => branchId == null || o['branch_id'] == branchId)
        .map(OrderModel.fromJson)
        .toList();
  }

  @override
  Future<OrderModel> getOrderDetail(String orderId) async =>
      OrderModel.fromJson(rawOrders.firstWhere((o) => o['id'] == orderId));

  @override
  Future<BranchAcceptResult> acceptOrder(String orderId) async {
    final map = rawOrders.firstWhere((o) => o['id'] == orderId);
    map['status'] = 'preparing';
    map['isOverdue'] = false;
    final receipt = ThermalReceiptModel(
      orderNumber: map['order_number'] as String,
      branchNameAr: map['branch_name_ar'] as String,
      branchAddressAr: map['branch_address_ar'] as String,
      customerName: map['customer_name'] as String,
      customerPhone: map['customer_phone'] as String,
      deliveryAddressAr: 'مدينة نصر',
      customerNote: '',
      printerIp: '192.168.1.200',
      printerPort: 9100,
      totalEgpText: '190 جنيه',
      escPosTextPreview: 'جولدن جريل - GG-5001',
    );
    return BranchAcceptResult(order: OrderModel.fromJson(map), receipt: receipt);
  }

  @override
  Future<OrderModel> markOrderReady(String orderId) async {
    final map = rawOrders.firstWhere((o) => o['id'] == orderId);
    map['status'] = 'ready';
    return OrderModel.fromJson(map);
  }

  @override
  Future<OrderModel> transferOrder({
    required String orderId,
    required String targetBranchId,
    required String reason,
  }) async {
    final map = rawOrders.firstWhere((o) => o['id'] == orderId);
    map['branch_id'] = targetBranchId;
    map['branch_name_ar'] = 'جولدن جريل — فرع مصر الجديدة';
    map['routing_reason'] = reason;
    map['eta_minutes'] = 24;
    return OrderModel.fromJson(map);
  }

  @override
  Future<BranchModel> updateBranchStatus({
    required String branchId,
    bool? isOpen,
    int? maxActiveOrders,
    String? printerIp,
    int? printerPort,
  }) async =>
      branchesList.firstWhere((b) => b.id == branchId);

  @override
  Future<BranchMenuBundle> fetchBranchFullMenu(String branchId) async =>
      BranchMenuBundle(
        branch: branchesList.firstWhere((b) => b.id == branchId),
        categories: const <CategoryModel>[
          CategoryModel(
            id: 'burger',
            nameAr: 'برجر مشوي',
            nameEn: 'Burgers',
            iconKey: 'burger',
            tintHex: '#D97706',
          ),
        ],
        items: <MenuItemModel>[dish],
        vouchers: const <VoucherModel>[],
      );

  @override
  Future<MenuItemModel> updateItemControl({
    required String branchId,
    required String itemId,
    bool? isAvailable,
    int? requestOverridePricePiasters,
    bool clearOverridePrice = false,
  }) async {
    dish = MenuItemModel(
      id: dish.id,
      categoryId: dish.categoryId,
      nameAr: dish.nameAr,
      nameEn: dish.nameEn,
      descriptionAr: dish.descriptionAr,
      descriptionEn: dish.descriptionEn,
      basePricePiasters: dish.basePricePiasters,
      effectivePricePiasters:
          actorIsOwner && requestOverridePricePiasters != null
              ? requestOverridePricePiasters
              : dish.effectivePricePiasters,
      pendingPricePiasters:
          !actorIsOwner ? requestOverridePricePiasters : null,
      priceStatus: requestOverridePricePiasters != null
          ? (actorIsOwner ? 'approved' : 'pending')
          : dish.priceStatus,
      isAvailable: isAvailable ?? dish.isAvailable,
      calories: dish.calories,
      prepMinutes: dish.prepMinutes,
      rating: dish.rating,
      reviewsLabel: dish.reviewsLabel,
      imageUrl: dish.imageUrl,
      forYou: dish.forYou,
      options: dish.options,
    );
    return dish;
  }

  @override
  Future<OwnerDashboardModel> fetchDashboard() async => OwnerDashboardModel(
        totalOrders: 1,
        grossSalesPiasters: 19000,
        deliveredSalesPiasters: 0,
        pendingCount: 1,
        preparingCount: 0,
        readyCount: 0,
        outForDeliveryCount: 0,
        deliveredCount: 0,
        branches: branchesList,
        overdueOrders: const <OrderModel>[],
        pendingPriceOverrides: dish.priceStatus == 'pending'
            ? <Map<String, dynamic>>[
                <String, dynamic>{
                  'branch_id': 'br_nasr',
                  'branch_name_ar': 'فرع مدينة نصر',
                  'item_id': dish.id,
                  'item_name_ar': dish.nameAr,
                  'base_price_piasters': dish.basePricePiasters,
                  'pending_price_piasters': dish.pendingPricePiasters,
                },
              ]
            : const <Map<String, dynamic>>[],
        recentAudits: const <Map<String, dynamic>>[],
        recentSettlements: const <CourierSettlementModel>[],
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
  }) =>
      throw UnimplementedError();

  @override
  Future<String> createMenuItem({
    required String categoryId,
    required String nameAr,
    required String descriptionAr,
    required int basePricePiasters,
    String? branchOnlyId,
    String? imageUrl,
  }) async =>
      'item_new';

  @override
  Future<MenuItemModel> decidePriceOverride({
    required String branchId,
    required String itemId,
    required bool approve,
  }) async {
    dish = MenuItemModel(
      id: dish.id,
      categoryId: dish.categoryId,
      nameAr: dish.nameAr,
      nameEn: dish.nameEn,
      descriptionAr: dish.descriptionAr,
      descriptionEn: dish.descriptionEn,
      basePricePiasters: dish.basePricePiasters,
      effectivePricePiasters: approve
          ? (dish.pendingPricePiasters ?? dish.basePricePiasters)
          : dish.basePricePiasters,
      pendingPricePiasters: null,
      priceStatus: approve ? 'approved' : 'rejected',
      isAvailable: dish.isAvailable,
      calories: dish.calories,
      prepMinutes: dish.prepMinutes,
      rating: dish.rating,
      reviewsLabel: dish.reviewsLabel,
      imageUrl: dish.imageUrl,
      forYou: dish.forYou,
      options: dish.options,
    );
    return dish;
  }
}

void main() {
  test('Accepting pending order transitions to preparing and automatically prints 80mm receipt', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final logger = DiagnosticsLogger();
    final config = ServerConfigController(storagePrefix: 't_rest1', logger: logger);
    await config.load();

    final fakePrinter = _FakePrinterGateway();
    final spooler = ReceiptSpoolerController(
      printerGateway: fakePrinter,
      logger: logger,
      storagePrefix: 't_spool1',
    );
    await spooler.load();
    await spooler.updateEndpoint(ip: '192.168.1.200', port: 9100);

    final state = _FakeBranchAndOwnerState();
    final vm = RestaurantViewModel(
      serverConfig: config,
      authGateway: const _FakeAuthGateway(
        role: UserRole.branchStaff,
        branchId: 'br_nasr',
      ),
      branchGateway: state,
      ownerGateway: state,
      spooler: spooler,
      logger: logger,
      enableAutoPolling: false,
    );

    final logged = await vm.login(phone: '01000000002', password: 'Golden@Branch1');
    expect(logged, isTrue);
    expect(vm.unacceptedOrders.length, 1);
    expect(vm.unacceptedOrders.first.isOverdue, isTrue);

    final res = await vm.acceptAndPrintOrder('ord_1');
    expect(res, isNotNull);
    expect(res!.order.status, OrderStatus.preparing);
    expect(fakePrinter.printCalls, 1);
    expect(fakePrinter.lastOrderNumber, 'GG-5001');
    expect(spooler.jobs.first.status, PrintJobStatus.printed);

    final ready = await vm.markOrderReady('ord_1');
    expect(ready!.status, OrderStatus.ready);
    vm.dispose();
  });

  test('Overdue order transfer and Branch->Owner price override approval workflow', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final logger = DiagnosticsLogger();
    final config = ServerConfigController(storagePrefix: 't_rest2', logger: logger);
    await config.load();

    final spooler = ReceiptSpoolerController(
      printerGateway: _FakePrinterGateway(),
      logger: logger,
      storagePrefix: 't_spool2',
    );
    await spooler.load();

    final state = _FakeBranchAndOwnerState();
    final branchVm = RestaurantViewModel(
      serverConfig: config,
      authGateway: const _FakeAuthGateway(
        role: UserRole.branchStaff,
        branchId: 'br_nasr',
      ),
      branchGateway: state,
      ownerGateway: state,
      spooler: spooler,
      logger: logger,
      enableAutoPolling: false,
    );
    await branchVm.login(phone: '01000000002', password: 'Golden@Branch1');

    // 1. Branch transfers overdue order to Heliopolis
    final transferred = await branchVm.transferOrderToBranch(
      orderId: 'ord_1',
      targetBranchId: 'br_helio',
      reason: 'ضغط تشغيل في مدينة نصر',
    );
    expect(transferred!.branchId, 'br_helio');
    expect(branchVm.orders.isEmpty, isTrue); // Moved out of br_nasr queue!

    // 2. Branch staff submits price override -> stays 'pending' (effectivePrice still 16500)
    final pendingItem = await branchVm.submitPriceOverride(
      itemId: 'double-classic',
      proposedPricePiasters: 18000,
    );
    expect(pendingItem!.priceStatus, 'pending');
    expect(pendingItem.effectivePricePiasters, 16500);
    branchVm.dispose();

    // 3. Owner logs in and approves -> effectivePrice becomes 18000
    state.actorIsOwner = true;
    final ownerConfig = ServerConfigController(storagePrefix: 't_owner', logger: logger);
    await ownerConfig.load();
    final ownerVm = RestaurantViewModel(
      serverConfig: ownerConfig,
      authGateway: const _FakeAuthGateway(role: UserRole.owner),
      branchGateway: state,
      ownerGateway: state,
      spooler: spooler,
      logger: logger,
      enableAutoPolling: false,
    );
    await ownerVm.login(phone: '01000000001', password: 'Golden@Owner1');
    expect(ownerVm.ownerDashboard!.pendingPriceOverrides.length, 1);

    final approved = await ownerVm.decidePriceOverride(
      branchId: 'br_nasr',
      itemId: 'double-classic',
      approve: true,
    );
    expect(approved!.priceStatus, 'approved');
    expect(approved.effectivePricePiasters, 18000);
    ownerVm.dispose();
  });
}
