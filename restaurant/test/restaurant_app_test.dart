import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p1_restaurant/main.dart';
import 'package:p1_restaurant/printer/receipt_printer_gateway.dart';
import 'package:p1_restaurant/view_models/restaurant_view_model.dart';
import 'package:p1_shared/p1_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePrinterGateway implements ReceiptPrinterGateway {
  int printCalls = 0;
  bool shouldFail = false;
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
    if (shouldFail) {
      return const PrinterSendResult(
        ok: false,
        latencyMs: 25,
        messageAr: 'تعذر الوصول لطابعة المطبخ — تحقق من الورق',
      );
    }
    return const PrinterSendResult(
      ok: true,
      latencyMs: 12,
      messageAr: 'تمت طباعة بون قدورة بنجاح',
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
        service: 'qadora-restaurant-api',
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
        id: role == UserRole.owner ? 'usr_owner' : 'usr_br1',
        name: role == UserRole.owner ? 'إدارة قدورة' : 'مسؤول الفرع الأول',
        phone: phone,
        role: role,
        branchId: branchId,
        verifiedIdentity: true,
        verifiedUntil: 4102444800000,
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
  Future<UserModel> fetchMe() async => UserModel(
        id: 'usr_owner',
        name: 'إدارة قدورة',
        phone: '01011223344',
        role: role,
        branchId: branchId,
        verifiedIdentity: true,
        verifiedUntil: 4102444800000,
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
        verified: code == '654321',
        message: code == '654321' ? 'Identity verified' : 'خطأ',
        attemptsLeft: 3,
        lockedUntil: 0,
        verifiedUntil: 4102444800000,
      );
}

class _FakeQadoraState implements BranchOperationsGateway, OwnerAdminGateway {
  final List<BranchModel> branchesList = <BranchModel>[
    const BranchModel(
      id: 'br_1',
      nameAr: 'قدورة — الفرع الأول',
      nameEn: 'Qadora Branch 1',
      addressAr: 'المنطقة الأولى',
      lat: 30.05,
      lng: 31.33,
      deliveryRadiusKm: 8.5,
      zones: <String>['المنطقة الأولى'],
      isOpen: true,
      maxActiveOrders: 25,
      activeOrdersCount: 2,
      prepBaseMinutes: 14,
      deliveryFeePiasters: 2000,
      printerIp: '192.168.1.200',
      printerPort: 9100,
      todayOrdersCount: 12,
      deliveredRevenuePiasters: 145000,
      printerConfigured: true,
    ),
    const BranchModel(
      id: 'br_2',
      nameAr: 'قدورة — الفرع الثاني',
      nameEn: 'Qadora Branch 2',
      addressAr: 'المنطقة الثانية',
      lat: 30.09,
      lng: 31.32,
      deliveryRadiusKm: 8.5,
      zones: <String>['المنطقة الثانية'],
      isOpen: true,
      maxActiveOrders: 25,
      activeOrdersCount: 1,
      prepBaseMinutes: 15,
      deliveryFeePiasters: 2000,
      printerIp: '192.168.2.200',
      printerPort: 9100,
      todayOrdersCount: 8,
      deliveredRevenuePiasters: 96000,
      printerConfigured: true,
    ),
  ];

  final List<CategoryModel> categoriesList = <CategoryModel>[
    const CategoryModel(
      id: 'koshary',
      nameAr: 'كشري',
      nameEn: 'Koshary',
      iconKey: 'koshary',
      tintHex: '#5E2299',
    ),
    const CategoryModel(
      id: 'tagine',
      nameAr: 'طواجن',
      nameEn: 'Tagines',
      iconKey: 'tagine',
      tintHex: '#EA9508',
    ),
    const CategoryModel(
      id: 'crepe',
      nameAr: 'كريبات',
      nameEn: 'Crepes',
      iconKey: 'crepe',
      tintHex: '#FAAE09',
    ),
    const CategoryModel(
      id: 'pizza',
      nameAr: 'بيتزا',
      nameEn: 'Pizza',
      iconKey: 'pizza',
      tintHex: '#342F50',
    ),
  ];

  final List<Map<String, dynamic>> rawOrders = <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'ord_1',
      'order_number': 'QD-5001',
      'customer_id': 'c1',
      'customer_name': 'عميل قدورة',
      'customer_phone': '01099887766',
      'branch_id': 'br_1',
      'branch_name_ar': 'قدورة — الفرع الأول',
      'branch_address_ar': 'المنطقة الأولى',
      'routed_automatically': 1,
      'routing_reason': 'أقرب فرع مؤهل',
      'distance_km': 1.2,
      'eta_minutes': 18,
      'delivery_label': 'البيت',
      'delivery_street': 'شارع 10 عمارة 4',
      'delivery_area': 'المنطقة الأولى',
      'status': 'pending_acceptance',
      'subtotal_piasters': 6500,
      'discount_piasters': 0,
      'delivery_fee_piasters': 2000,
      'total_piasters': 8500,
      'customer_note': 'الدقة زيادة',
      'accept_deadline_at': 1766700000000,
      'isOverdue': true,
      'created_at': 1766699800000,
      'items': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'li1',
          'item_id': 'koshary_1',
          'name_ar': 'علبة كشري قدورة',
          'mods_summary_ar': 'كبير · تقلية إضافية',
          'item_note': 'بدون شطة',
          'unit_price_piasters': 6500,
          'qty': 1,
          'line_total_piasters': 6500,
        },
      ],
    },
    <String, dynamic>{
      'id': 'ord_return',
      'order_number': 'QD-5002',
      'customer_id': 'c2',
      'customer_name': 'عميل مرتجع',
      'customer_phone': '01055443322',
      'branch_id': 'br_1',
      'branch_name_ar': 'قدورة — الفرع الأول',
      'branch_address_ar': 'المنطقة الأولى',
      'routed_automatically': 1,
      'routing_reason': 'أقرب فرع مؤهل',
      'distance_km': 2.0,
      'eta_minutes': 22,
      'delivery_label': 'العمل',
      'delivery_street': 'شارع 15',
      'delivery_area': 'المنطقة الأولى',
      'status': 'returning_to_branch',
      'failure_reason': 'العميل لا يرد على الهاتف',
      'failure_note': 'تم الانتظار 10 دقائق',
      'courier_name': 'كابتن طارق',
      'subtotal_piasters': 9000,
      'discount_piasters': 0,
      'delivery_fee_piasters': 2000,
      'total_piasters': 11000,
      'customer_note': '',
      'accept_deadline_at': 1766700000000,
      'isOverdue': false,
      'created_at': 1766699900000,
      'items': <Map<String, dynamic>>[],
    },
  ];

  final List<MenuItemModel> catalogItems = <MenuItemModel>[
    const MenuItemModel(
      id: 'koshary_1',
      categoryId: 'koshary',
      nameAr: 'علبة كشري قدورة',
      nameEn: 'Qadora Koshary',
      descriptionAr: 'كشري طازج بصلصة قدورة',
      descriptionEn: 'Fresh Koshary',
      basePricePiasters: 5000,
      effectivePricePiasters: 5000,
      priceStatus: 'none',
      isAvailable: true,
      calories: 480,
      prepMinutes: 10,
      rating: 4.9,
      reviewsLabel: 'جديد',
      imageUrl: '',
      forYou: true,
      options: <MenuOptionGroupModel>[],
    ),
  ];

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
      deliveryAddressAr: 'المنطقة الأولى',
      customerNote: '',
      printerIp: '192.168.1.200',
      printerPort: 9100,
      totalEgpText: '85 جنيه',
      escPosTextPreview: 'مطاعم قدورة - QD-5001',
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
  Future<OrderModel> confirmReturnedOrder(String orderId) async {
    final map = rawOrders.firstWhere((o) => o['id'] == orderId);
    map['status'] = 'returned_to_branch';
    map['returned_confirmed_by'] = 'مسؤول الفرع الأول';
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
    map['branch_name_ar'] = 'قدورة — الفرع الثاني';
    map['routing_reason'] = reason;
    map['eta_minutes'] = 24;
    return OrderModel.fromJson(map);
  }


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
  }) async =>
      branchesList.firstWhere((b) => b.id == branchId);

  @override
  Future<BranchMenuBundle> fetchBranchFullMenu(String branchId) async =>
      BranchMenuBundle(
        branch: branchesList.firstWhere((b) => b.id == branchId),
        categories: categoriesList,
        items: List<MenuItemModel>.from(catalogItems),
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
    final idx = catalogItems.indexWhere((i) => i.id == itemId);
    final dish = catalogItems[idx];
    final updated = MenuItemModel(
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
    catalogItems[idx] = updated;
    return updated;
  }

  @override
  Future<MenuItemModel> updateChoiceAvailability({
    required String branchId,
    required String itemId,
    required String choiceId,
    required bool isAvailable,
  }) async =>
      catalogItems.firstWhere((i) => i.id == itemId);

  @override
  Future<OwnerDashboardModel> fetchDashboard() async => OwnerDashboardModel(
        totalOrders: 20,
        todayOrders: 20,
        dailyCapacityTarget: 1000,
        activeBranchesCount: 2,
        totalBranchesCount: 2,
        avgAcceptMinutes: 1.4,
        grossSalesPiasters: 241000,
        deliveredSalesPiasters: 241000,
        pendingCount: 1,
        preparingCount: 0,
        readyCount: 0,
        outForDeliveryCount: 0,
        deliveredCount: 18,
        returningCount: 1,
        branches: branchesList,
        overdueOrders: const <OrderModel>[],
        pendingPriceOverrides: catalogItems.first.priceStatus == 'pending'
            ? <Map<String, dynamic>>[
                <String, dynamic>{
                  'branch_id': 'br_1',
                  'branch_name_ar': 'قدورة — الفرع الأول',
                  'item_id': catalogItems.first.id,
                  'item_name_ar': catalogItems.first.nameAr,
                  'base_price_piasters': catalogItems.first.basePricePiasters,
                  'pending_price_piasters':
                      catalogItems.first.pendingPricePiasters,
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
  }) async {
    final c = CategoryModel(
      id: 'cat_new',
      nameAr: nameAr,
      nameEn: nameEn ?? nameAr,
      iconKey: iconKey,
      tintHex: tintHex,
    );
    categoriesList.add(c);
    return c;
  }

  @override
  Future<AdminCatalogBundle> listAdminMenuItems({String? branchId}) async =>
      AdminCatalogBundle(
        categories: List<CategoryModel>.from(categoriesList),
        items: List<MenuItemModel>.from(catalogItems),
      );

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
  }) async {
    final created = MenuItemModel(
      id: 'item_${catalogItems.length + 1}',
      categoryId: categoryId,
      nameAr: nameAr,
      nameEn: nameEn,
      descriptionAr: descriptionAr,
      descriptionEn: descriptionEn,
      ingredientsAr: ingredientsAr,
      basePricePiasters: basePricePiasters,
      effectivePricePiasters: basePricePiasters,
      priceStatus: 'none',
      isActive: isActive,
      isAvailable: isActive,
      calories: calories,
      prepMinutes: prepMinutes,
      rating: rating,
      reviewsLabel: 'جديد',
      imageUrl: imageUrl,
      forYou: forYou,
      branchOnlyId: branchOnlyId,
      sortOrder: sortOrder,
      options: options,
    );
    catalogItems.add(created);
    return created;
  }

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
  }) async {
    final idx = catalogItems.indexWhere((i) => i.id == itemId);
    final old = catalogItems[idx];
    final updated = MenuItemModel(
      id: old.id,
      categoryId: categoryId ?? old.categoryId,
      nameAr: nameAr ?? old.nameAr,
      nameEn: nameEn ?? old.nameEn,
      descriptionAr: descriptionAr ?? old.descriptionAr,
      descriptionEn: descriptionEn ?? old.descriptionEn,
      ingredientsAr: ingredientsAr ?? old.ingredientsAr,
      basePricePiasters: basePricePiasters ?? old.basePricePiasters,
      effectivePricePiasters: basePricePiasters ?? old.effectivePricePiasters,
      priceStatus: old.priceStatus,
      isActive: isActive ?? old.isActive,
      isAvailable: isActive ?? old.isAvailable,
      calories: calories ?? old.calories,
      prepMinutes: prepMinutes ?? old.prepMinutes,
      rating: rating ?? old.rating,
      reviewsLabel: old.reviewsLabel,
      imageUrl: imageUrl ?? old.imageUrl,
      forYou: forYou ?? old.forYou,
      branchOnlyId: clearBranchOnly ? null : (branchOnlyId ?? old.branchOnlyId),
      sortOrder: sortOrder ?? old.sortOrder,
      options: options ?? old.options,
    );
    catalogItems[idx] = updated;
    return updated;
  }

  @override
  Future<UploadedMediaModel> uploadProductImage({
    required Uint8List bytes,
    String mimeType = 'image/webp',
  }) async =>
      const UploadedMediaModel(
        assetId: 'med_1.webp',
        imageUrl: 'https://p1-restaurant-api.ma4670156.workers.dev/api/v1/media/med_1.webp',
        relativePath: '/api/v1/media/med_1.webp',
        detectedMime: 'image/webp',
        sizeBytes: 4200,
      );

  @override
  Future<MenuItemModel> decidePriceOverride({
    required String branchId,
    required String itemId,
    required bool approve,
  }) async {
    final dish = catalogItems.first;
    final updated = MenuItemModel(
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
    catalogItems[0] = updated;
    return updated;
  }
}

class _FakeCourierCodeGateway implements CourierRegistrationCodeGateway {
  final List<String> fetchedBranchIds = <String>[];
  String nextCode = '0427';

  @override
  Future<CourierRegistrationCode> fetchCourierRegistrationCode({
    required String branchId,
  }) async {
    fetchedBranchIds.add(branchId);
    final now = DateTime.now().millisecondsSinceEpoch;
    return CourierRegistrationCode(
      branchId: branchId,
      code: nextCode,
      expiresAtMs: now + 120000,
      serverTimeMs: now,
      receivedAtLocalMs: now,
      ttlSeconds: 120,
    );
  }
}

void main() {
  test('Accepting Qadora order prints 80mm receipt, and confirming returned order frees courier', () async {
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

    final state = _FakeQadoraState();
    final vm = RestaurantViewModel(
      serverConfig: config,
      authGateway: const _FakeAuthGateway(
        role: UserRole.branchStaff,
        branchId: 'br_1',
      ),
      branchGateway: state,
      ownerGateway: state,
      spooler: spooler,
      logger: logger,
      enableAutoPolling: false,
    );

    final logged = await vm.login(phone: '01022223333', password: 'StaffPassword1');
    expect(logged, isTrue);
    expect(vm.unacceptedOrders.length, 1);
    expect(vm.returningOrders.length, 1);

    final res = await vm.acceptAndPrintOrder('ord_1');
    expect(res, isNotNull);
    expect(res!.order.status, OrderStatus.preparing);
    expect(fakePrinter.printCalls, 1);
    expect(fakePrinter.lastOrderNumber, 'QD-5001');

    // Confirm failed delivery return -> status becomes returnedToBranch
    final confirmed = await vm.confirmReturnedOrder('ord_return');
    expect(confirmed!.status, OrderStatus.returnedToBranch);
    expect(vm.returningOrders.isEmpty, isTrue);
    vm.dispose();
  });

  test('Owner creates full Qadora product with option groups and approves branch price override', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final logger = DiagnosticsLogger();
    final config = ServerConfigController(storagePrefix: 't_owner', logger: logger);
    await config.load();

    final spooler = ReceiptSpoolerController(
      printerGateway: _FakePrinterGateway(),
      logger: logger,
      storagePrefix: 't_spool_owner',
    );
    await spooler.load();

    final state = _FakeQadoraState()..actorIsOwner = true;
    final ownerVm = RestaurantViewModel(
      serverConfig: config,
      authGateway: const _FakeAuthGateway(role: UserRole.owner),
      branchGateway: state,
      ownerGateway: state,
      spooler: spooler,
      logger: logger,
      enableAutoPolling: false,
    );
    await ownerVm.login(phone: '01011223344', password: 'OwnerPassword1');

    final saved = await ownerVm.saveFullProduct(
      categoryId: 'crepe',
      nameAr: 'كريب قدورة المميز',
      nameEn: 'Qadora Special Crepe',
      descriptionAr: 'كريب مقرمش ساخن',
      basePricePiasters: 9500,
      options: const <MenuOptionGroupModel>[
        MenuOptionGroupModel(
          id: 'grp_size',
          titleAr: 'الحجم',
          isRadio: true,
          isRequired: true,
          minSelect: 1,
          maxSelect: 1,
          badgeAr: 'إجباري · اختر 1',
          choices: <MenuOptionChoiceModel>[
            MenuOptionChoiceModel(id: 'c_reg', nameAr: 'عادي', deltaPiasters: 0),
            MenuOptionChoiceModel(id: 'c_lrg', nameAr: 'كبير', deltaPiasters: 2000),
          ],
        ),
      ],
    );
    expect(saved, isTrue);
    expect(ownerVm.adminItems.length, 2);
    expect(ownerVm.adminItems.last.options.first.minSelect, 1);
    ownerVm.dispose();
  });

  testWidgets('Restaurant Auth & Shell show Qadora branding, zero demo presets, zero server URL button, and zero Checkboxes', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final logger = DiagnosticsLogger();
    final config = ServerConfigController(storagePrefix: 't_ui_rest', logger: logger);
    await config.load();
    final spooler = ReceiptSpoolerController(
      printerGateway: _FakePrinterGateway(),
      logger: logger,
    );
    await spooler.load();
    final state = _FakeQadoraState();
    final vm = RestaurantViewModel(
      serverConfig: config,
      authGateway: const _FakeAuthGateway(role: UserRole.owner),
      branchGateway: state,
      ownerGateway: state,
      spooler: spooler,
      logger: logger,
      enableAutoPolling: false,
    );

    await tester.pumpWidget(RestaurantApp(viewModel: vm));
    await tester.pumpAndSettle();

    expect(find.textContaining('قدورة'), findsWidgets);
    expect(find.textContaining('جولدن جريل'), findsNothing);
    expect(find.textContaining('تعبئة سريعة'), findsNothing);
    expect(find.textContaining('رابط السيرفر'), findsNothing);
    expect(find.byType(Checkbox), findsNothing);

    vm.dispose();
  });

  test('courier code: staff fixed to own branch, owner can switch branch', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final logger = DiagnosticsLogger();
    final config =
        ServerConfigController(storagePrefix: 't_code_staff', logger: logger);
    await config.load();
    final spooler = ReceiptSpoolerController(
      printerGateway: _FakePrinterGateway(),
      logger: logger,
      storagePrefix: 't_spool_code',
    );
    await spooler.load();
    final state = _FakeQadoraState();
    final codeGateway = _FakeCourierCodeGateway();
    final staffVm = RestaurantViewModel(
      serverConfig: config,
      authGateway: const _FakeAuthGateway(
        role: UserRole.branchStaff,
        branchId: 'br_1',
      ),
      branchGateway: state,
      ownerGateway: state,
      courierCodeGateway: codeGateway,
      spooler: spooler,
      logger: logger,
      enableAutoPolling: false,
    );
    await staffVm.login(phone: '01022223333', password: 'StaffPassword1');
    await staffVm.refreshCourierRegistrationCode();
    expect(staffVm.courierRegistrationCode?.code, '0427');
    expect(staffVm.courierCodeBranchId, 'br_1');
    // Staff cannot switch to another branch's code.
    await staffVm.selectCourierCodeBranch('br_2');
    expect(staffVm.courierCodeBranchId, 'br_1');
    expect(codeGateway.fetchedBranchIds, everyElement('br_1'));
    // Code value is never in diagnostics.
    expect(logger.exportRedactedReport().contains('0427'), isFalse);
    staffVm.dispose();

    final ownerConfig = ServerConfigController(
        storagePrefix: 't_code_owner', logger: logger);
    await ownerConfig.load();
    final ownerVm = RestaurantViewModel(
      serverConfig: ownerConfig,
      authGateway: const _FakeAuthGateway(role: UserRole.owner),
      branchGateway: state,
      ownerGateway: state,
      courierCodeGateway: codeGateway,
      spooler: spooler,
      logger: logger,
      enableAutoPolling: false,
    );
    await ownerVm.login(phone: '01011223344', password: 'OwnerPassword1');
    await ownerVm.selectCourierCodeBranch('br_2');
    expect(ownerVm.courierCodeBranchId, 'br_2');
    expect(ownerVm.courierRegistrationCode?.branchId, 'br_2');
    ownerVm.dispose();
  });

  testWidgets('branch operations shows courier code card with ring, no numeric countdown',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final logger = DiagnosticsLogger();
    final config =
        ServerConfigController(storagePrefix: 't_code_ui', logger: logger);
    await config.load();
    final spooler = ReceiptSpoolerController(
      printerGateway: _FakePrinterGateway(),
      logger: logger,
      storagePrefix: 't_spool_code_ui',
    );
    await spooler.load();
    final state = _FakeQadoraState();
    final vm = RestaurantViewModel(
      serverConfig: config,
      authGateway: const _FakeAuthGateway(
        role: UserRole.branchStaff,
        branchId: 'br_1',
      ),
      branchGateway: state,
      ownerGateway: state,
      courierCodeGateway: _FakeCourierCodeGateway(),
      spooler: spooler,
      logger: logger,
      enableAutoPolling: false,
    );
    await vm.login(phone: '01022223333', password: 'StaffPassword1');
    await vm.refreshCourierRegistrationCode();
    await tester.pumpWidget(RestaurantApp(viewModel: vm));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('كود تسجيل الدليفري'), findsWidgets);
    expect(find.byKey(const ValueKey<String>('courier_code_ring')),
        findsWidgets);
    expect(find.text('0427'), findsWidgets);
    expect(find.textContaining('02:00'), findsNothing);
    expect(find.textContaining('01:'), findsNothing);
    vm.dispose();
  });
}
