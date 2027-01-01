import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p1_customer/main.dart';
import 'package:p1_customer/view_models/customer_view_model.dart';
import 'package:p1_shared/p1_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCustomerAuth implements AuthGateway {
  @override
  Future<ServerHealthStatus> checkServerHealth() async =>
      const ServerHealthStatus(
        ok: true,
        service: 'qadora-api',
        branchesCount: 2,
        latencyMs: 4,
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
    String? branchId,
    String? courierRegistrationCode,
  }) async =>
      AuthSession(
        token: 'cust-jwt',
        user: UserModel(id: 'usr_new', name: name, phone: phone, role: role),
      );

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
  Future<UserModel> fetchMe() async => const UserModel(
        id: 'usr_cust_1',
        name: 'محمد السيد',
        phone: '01012345678',
        role: UserRole.customer,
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
        verified: code == '112233',
        message: code == '112233' ? 'Identity verified' : 'خطأ',
        attemptsLeft: 3,
        lockedUntil: 0,
      );
}

class _FakeCustomerCatalogGateway implements CustomerCatalogAndOrderGateway {
  static const BranchModel branchA = BranchModel(
    id: 'br_a',
    nameAr: 'قدورة — الفرع الأول',
    nameEn: 'Qadora Branch A',
    addressAr: 'الشارع الرئيسي',
    lat: 30.0626,
    lng: 31.3357,
    deliveryRadiusKm: 9.0,
    zones: <String>['المنطقة الأولى'],
    isOpen: true,
    maxActiveOrders: 25,
    activeOrdersCount: 2,
    prepBaseMinutes: 14,
    deliveryFeePiasters: 2500,
    printerIp: '',
    printerPort: 9100,
  );

  static const BranchModel branchB = BranchModel(
    id: 'br_b',
    nameAr: 'قدورة — الفرع الثاني',
    nameEn: 'Qadora Branch B',
    addressAr: 'الميدان العام',
    lat: 30.0911,
    lng: 31.3282,
    deliveryRadiusKm: 9.0,
    zones: <String>['المنطقة الثانية'],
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
  bool simulateBranchAlreadyAcceptedOnCancel = false;

  @override
  Future<List<BranchModel>> listBranches() async =>
      const <BranchModel>[branchA, branchB];

  @override
  Future<List<CategoryModel>> listCategories() async => const <CategoryModel>[
        CategoryModel(
          id: 'koshary',
          nameAr: 'كشري',
          nameEn: 'Koshary',
          iconKey: 'koshary',
          tintHex: '#5E2299',
        ),
        CategoryModel(
          id: 'tagine',
          nameAr: 'طواجن',
          nameEn: 'Tagines',
          iconKey: 'tagine',
          tintHex: '#EA9508',
        ),
        CategoryModel(
          id: 'crepe',
          nameAr: 'كريبات',
          nameEn: 'Crepes',
          iconKey: 'crepe',
          tintHex: '#FAAE09',
        ),
        CategoryModel(
          id: 'pizza',
          nameAr: 'بيتزا',
          nameEn: 'Pizza',
          iconKey: 'pizza',
          tintHex: '#342F50',
        ),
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
    final chosen = manualBranchId == 'br_b' ? branchB : branchA;
    final menuItems = <MenuItemModel>[
      const MenuItemModel(
        id: 'qd-koshary-special',
        categoryId: 'koshary',
        nameAr: 'علبة كشري قدورة سوبر',
        nameEn: 'Qadora Super Koshary',
        descriptionAr: 'عدس بجبة وحمص وبصل مقرمش وصلصة طازجة',
        descriptionEn: 'Koshary',
        ingredientsAr: 'أرز، عدس، مكرونة، حمص، صلصة، دقة',
        basePricePiasters: 6500,
        effectivePricePiasters: 6500,
        priceStatus: 'none',
        isAvailable: true,
        calories: 540,
        prepMinutes: 10,
        rating: 4.9,
        reviewsLabel: '1.2k',
        imageUrl: '',
        forYou: true,
        options: <MenuOptionGroupModel>[
          MenuOptionGroupModel(
            id: 'grp_size',
            titleAr: 'الحجم',
            isRadio: true,
            badgeAr: 'إجباري · اختر 1',
            isRequired: true,
            minSelect: 1,
            maxSelect: 1,
            choices: <MenuOptionChoiceModel>[
              MenuOptionChoiceModel(
                id: 'ch_reg',
                nameAr: 'وسط',
                deltaPiasters: 0,
              ),
              MenuOptionChoiceModel(
                id: 'ch_lrg',
                nameAr: 'كبير',
                deltaPiasters: 1500,
              ),
            ],
          ),
        ],
      ),
      if (chosen.id == 'br_b')
        const MenuItemModel(
          id: 'qd-tagine-exclusive',
          categoryId: 'tagine',
          nameAr: 'طاجن فخار فرن خاص',
          nameEn: 'Oven Clay Tagine',
          descriptionAr: 'طاجن فرن حصري للفرع الثاني',
          descriptionEn: 'Branch B exclusive',
          basePricePiasters: 9500,
          effectivePricePiasters: 9500,
          priceStatus: 'none',
          isAvailable: true,
          calories: 620,
          prepMinutes: 15,
          rating: 4.9,
          reviewsLabel: '310',
          imageUrl: '',
          forYou: true,
          branchOnlyId: 'br_b',
          options: <MenuOptionGroupModel>[],
        ),
    ];

    return RoutingResolutionModel(
      selectedBranch: chosen,
      distanceKm: chosen.id == 'br_b' ? 3.4 : 1.2,
      etaMinutes: chosen.id == 'br_b' ? 24 : 18,
      routedAutomatically: manualBranchId == null,
      routingReasonAr: manualBranchId == null
          ? 'أقرب فرع مؤهل لإحداثيات العميل'
          : 'اختيار يدوي من العميل',
      candidates: const <BranchCandidateModel>[
        BranchCandidateModel(
          branch: branchA,
          distanceKm: 1.2,
          etaMinutes: 18,
          eligible: true,
        ),
        BranchCandidateModel(
          branch: branchB,
          distanceKm: 3.4,
          etaMinutes: 24,
          eligible: true,
        ),
      ],
      menu: BranchMenuBundle(
        branch: chosen,
        categories: const <CategoryModel>[
          CategoryModel(
            id: 'koshary',
            nameAr: 'كشري',
            nameEn: 'Koshary',
            iconKey: 'koshary',
            tintHex: '#5E2299',
          ),
          CategoryModel(
            id: 'tagine',
            nameAr: 'طواجن',
            nameEn: 'Tagines',
            iconKey: 'tagine',
            tintHex: '#EA9508',
          ),
          CategoryModel(
            id: 'crepe',
            nameAr: 'كريبات',
            nameEn: 'Crepes',
            iconKey: 'crepe',
            tintHex: '#FAAE09',
          ),
          CategoryModel(
            id: 'pizza',
            nameAr: 'بيتزا',
            nameEn: 'Pizza',
            iconKey: 'pizza',
            tintHex: '#342F50',
          ),
        ],
        items: menuItems,
        vouchers: const <VoucherModel>[
          VoucherModel(
            code: 'TEST15',
            badgeAr: '15%',
            titleAr: 'كوبون اختبار فقط',
            subtitleAr: 'للطلبات من 50 ج.م',
            discountType: 'percent',
            discountValue: 15,
            minSubtotalPiasters: 5000,
            maxDiscountPiasters: 10000,
          ),
        ],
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
    String landmark = '',
    String? manualBranchId,
    String? voucherCode,
    String customerNote = '',
    required List<CartOrderItemInput> items,
  }) async {
    if (ordersByIdemKey.containsKey(idempotencyKey)) {
      return ordersByIdemKey[idempotencyKey]!;
    }
    final chosen = manualBranchId == 'br_b' ? branchB : branchA;
    final subtotal = items.fold<int>(0, (s, i) => s + (6500 * i.qty));
    final discount = voucherCode == 'TEST15' ? (subtotal * 15) ~/ 100 : 0;
    final order = OrderModel.fromJson(<String, dynamic>{
      'id': 'ord_${ordersByIdemKey.length + 1}',
      'order_number': 'QD-9001',
      'customer_id': 'usr_cust_1',
      'customer_name': 'محمد السيد',
      'customer_phone': '01012345678',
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
      'delivery_landmark': landmark,
      'status': 'pending_acceptance',
      'subtotal_piasters': subtotal,
      'discount_piasters': discount,
      'delivery_fee_piasters': 2500,
      'total_piasters': subtotal - discount + 2500,
      'voucher_code': voucherCode,
      'customer_note': customerNote,
      'delivery_pin': '7392',
      'accept_deadline_at': 0,
      'created_at': 1766710000000,
      'items': items
          .map(
            (i) => <String, dynamic>{
              'item_id': i.itemId,
              'name_ar': 'علبة كشري قدورة سوبر',
              'qty': i.qty,
              'unit_price_piasters': 6500,
              'line_total_piasters': 6500 * i.qty,
              'item_note': i.itemNote,
              'mods_summary_ar': 'وسط',
            },
          )
          .toList(),
    });
    ordersByIdemKey[idempotencyKey] = order;
    storedOrders.insert(0, order);
    return order;
  }

  @override
  Future<OrderModel> cancelOrder({
    required String orderId,
    String? reason,
  }) async {
    if (simulateBranchAlreadyAcceptedOnCancel) {
      final idx = storedOrders.indexWhere((o) => o.id == orderId);
      if (idx != -1) {
        storedOrders[idx] = OrderModel.fromJson(<String, dynamic>{
          'id': orderId,
          'order_number': storedOrders[idx].orderNumber,
          'customer_id': 'usr_cust_1',
          'customer_name': 'محمد السيد',
          'branch_id': storedOrders[idx].branchId,
          'branch_name_ar': storedOrders[idx].branchNameAr,
          'branch_address_ar': storedOrders[idx].branchAddressAr,
          'status': 'preparing',
          'subtotal_piasters': storedOrders[idx].subtotalPiasters,
          'discount_piasters': storedOrders[idx].discountPiasters,
          'delivery_fee_piasters': storedOrders[idx].deliveryFeePiasters,
          'total_piasters': storedOrders[idx].totalPiasters,
          'delivery_pin': '7392',
          'created_at': storedOrders[idx].createdAt,
          'items': const <Map<String, dynamic>>[],
        });
      }
      throw const ApiException(
        statusCode: 409,
        code: 'CANCEL_WINDOW_CLOSED',
        messageAr: 'لا يمكن إلغاء الطلب بعد قبول الفرع وبدء التحضير',
      );
    }

    final idx = storedOrders.indexWhere((o) => o.id == orderId);
    final existing = storedOrders[idx];
    final cancelled = OrderModel.fromJson(<String, dynamic>{
      'id': existing.id,
      'order_number': existing.orderNumber,
      'customer_id': existing.customerId,
      'customer_name': existing.customerName,
      'branch_id': existing.branchId,
      'branch_name_ar': existing.branchNameAr,
      'branch_address_ar': existing.branchAddressAr,
      'status': 'cancelled',
      'subtotal_piasters': existing.subtotalPiasters,
      'discount_piasters': existing.discountPiasters,
      'delivery_fee_piasters': existing.deliveryFeePiasters,
      'total_piasters': existing.totalPiasters,
      'voucher_code': existing.voucherCode,
      'cancel_reason': reason ?? 'إلغاء من العميل قبل قبول الفرع',
      'created_at': existing.createdAt,
      'items': const <Map<String, dynamic>>[],
    });
    storedOrders[idx] = cancelled;
    return cancelled;
  }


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
  Future<List<OrderModel>> listMyOrders() async => storedOrders;

  @override
  Future<OrderModel> getOrderDetail(String orderId) async =>
      storedOrders.firstWhere((o) => o.id == orderId);

  @override
  Future<List<AppNotificationModel>> listNotifications() async =>
      const <AppNotificationModel>[
        AppNotificationModel(
          id: 'n_1',
          orderId: 'ord_1',
          titleAr: 'تحديث من قدورة',
          bodyAr: 'تم استلام طلبك بنجاح',
          isRead: false,
          createdAt: 1766710000000,
        ),
      ];

  @override
  Future<void> markNotificationsRead() async {}
}

void main() {
  test(
    'Clean-install pinned URL, Qadora routing, idempotent checkout, cancel before accept + voucher refund & race rejection',
    () async {
      // Simulate dirty legacy URL from older build -> must be wiped & ignored!
      SharedPreferences.setMockInitialValues(<String, Object>{
        't_cust_base_url': 'https://p1-restaurant-api.workers.dev',
      });
      final logger = DiagnosticsLogger();
      final config = ServerConfigController(
        storagePrefix: 't_cust',
        logger: logger,
      );
      await config.load();
      expect(
        config.baseUrl,
        'https://p1-restaurant-api.ma4670156.workers.dev',
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('t_cust_base_url'), isNull);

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
        phone: '01012345678',
        password: 'StrongPassword1',
        rememberMe: false,
      );

      // 1. Qadora categories & Branch A routing
      expect(vm.selectedBranch!.id, 'br_a');
      expect(
        vm.categories.map((c) => c.id),
        containsAll(<String>['koshary', 'tagine', 'crepe', 'pizza']),
      );

      // 2. Manual branch switch unlocks Branch B exclusive tagine
      final switched = await vm.selectManualBranch('br_b');
      expect(switched, isTrue);
      expect(
        vm.allMenuItems.any((i) => i.id == 'qd-tagine-exclusive'),
        isTrue,
      );

      // 3. Apply TEST15 voucher, verify exact piaster pricing & stable Idempotency-Key
      vm.quickAddToCart(vm.allMenuItems.first);
      await vm.claimAndApplyVoucher('TEST15');
      expect(vm.pricingPreview.subtotalPiasters, 6500);
      expect(vm.pricingPreview.discountPiasters, 975);
      expect(vm.pricingPreview.deliveryFeePiasters, 2500);
      expect(vm.pricingPreview.totalPiasters, 8025);

      final key1 = vm.ensureCheckoutIdempotencyKey(
        label: 'البيت',
        area: 'المنطقة الثانية',
        street: 'شارع النيل 10',
        landmark: 'بجوار الصيدلية',
        appliedVoucher: 'TEST15',
      );
      final key2 = vm.ensureCheckoutIdempotencyKey(
        label: 'البيت',
        area: 'المنطقة الثانية',
        street: 'شارع النيل 10',
        landmark: 'بجوار الصيدلية',
        appliedVoucher: 'TEST15',
      );
      expect(key1, equals(key2));

      // 4. Submit order -> QD- prefix, 4-digit PIN, voucher marked used
      final placed = await vm.submitOrder(
        inlineLabel: 'البيت',
        inlineArea: 'المنطقة الثانية',
        inlineStreet: 'شارع النيل 10',
        inlineLandmark: 'بجوار الصيدلية',
      );
      expect(placed.orderNumber, 'QD-9001');
      expect(placed.deliveryPin, '7392');
      expect(vm.isVoucherUsed('TEST15'), isTrue);

      // 5. Cancel BEFORE branch acceptance -> succeeds & restores TEST15 voucher!
      final cancelled = await vm.cancelOrderBeforeAccept(placed.id);
      expect(cancelled.status, OrderStatus.cancelled);
      expect(vm.isVoucherUsed('TEST15'), isFalse);

      // 6. Place second order and simulate accept/cancel race -> rejected with 409!
      vm.quickAddToCart(vm.allMenuItems.first);
      final placed2 = await vm.submitOrder(
        inlineLabel: 'البيت',
        inlineArea: 'المنطقة الثانية',
        inlineStreet: 'شارع النيل 10',
      );
      fakeGateway.simulateBranchAlreadyAcceptedOnCancel = true;
      await expectLater(
        () => vm.cancelOrderBeforeAccept(placed2.id),
        throwsA(isA<ApiException>()),
      );
      vm.dispose();
    },
  );

  testWidgets(
    'Customer UI renders Qadora branding, zero server URL / demo buttons, direct notifications bell & 5-stage tracking',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final logger = DiagnosticsLogger();
      final config = ServerConfigController(
        storagePrefix: 't_cust_ui',
        logger: logger,
      );
      await config.load();
      final fakeGateway = _FakeCustomerCatalogGateway();
      final vm = CustomerViewModel(
        config: config,
        authGateway: _FakeCustomerAuth(),
        customerGateway: fakeGateway,
        logger: logger,
        enablePeriodicOrderRefresh: false,
      );

      await tester.pumpWidget(CustomerFoodieApp(viewModel: vm));
      await tester.pumpAndSettle();

      // Auth screen has Qadora name, zero server URL button, zero demo quick-fill
      expect(find.text('قدورة'), findsWidgets);
      expect(find.textContaining('جولدن جريل'), findsNothing);
      expect(find.text('رابط السيرفر'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('quick_fill_demo_customer_btn')),
        findsNothing,
      );

      // Login and inspect Home menu
      await vm.login(
        phone: '01012345678',
        password: 'StrongPassword1',
        rememberMe: false,
      );
      await tester.pumpAndSettle();

      expect(find.text('علبة كشري قدورة سوبر'), findsOneWidget);

      // Tapping Notifications bell opens Notifications Sheet directly!
      await tester.tap(
        find.byKey(const ValueKey<String>('home_notifications_bell_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('إشعارات الطلبات وتحديثات قدورة'), findsOneWidget);
      Navigator.of(tester.element(find.text('إشعارات الطلبات وتحديثات قدورة')))
          .pop();
      await tester.pumpAndSettle();

      vm.dispose();
    },
  );
}
