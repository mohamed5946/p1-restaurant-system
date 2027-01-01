import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:p1_shared/p1_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CustomerDeliveryAddress {
  final String id;
  final String label;
  final String area;
  final String street;
  final String landmark;
  final double? lat;
  final double? lng;

  const CustomerDeliveryAddress({
    required this.id,
    required this.label,
    required this.area,
    required this.street,
    this.landmark = '',
    this.lat,
    this.lng,
  });

  factory CustomerDeliveryAddress.fromJson(Map<String, dynamic> json) {
    return CustomerDeliveryAddress(
      id: (json['id'] ?? '').toString(),
      label: (json['label'] ?? 'عنواني').toString(),
      area: (json['area'] ?? '').toString(),
      street: (json['street'] ?? '').toString(),
      landmark: (json['landmark'] ?? '').toString(),
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'label': label,
        'area': area,
        'street': street,
        'landmark': landmark,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
      };
}

class CartLineItem {
  final String cartLineId;
  final String itemId;
  final String categoryId;
  final String nameAr;
  final String modsSummaryAr;
  final List<String> selectedOptionIds;
  final int unitPricePiasters;
  int qty;
  final String imageUrl;
  final String itemNote;

  CartLineItem({
    required this.cartLineId,
    required this.itemId,
    required this.categoryId,
    required this.nameAr,
    required this.modsSummaryAr,
    required this.selectedOptionIds,
    required this.unitPricePiasters,
    required this.qty,
    required this.imageUrl,
    this.itemNote = '',
  });

  int get lineTotalPiasters => unitPricePiasters * qty;

  CartOrderItemInput toOrderInput() => CartOrderItemInput(
        itemId: itemId,
        qty: qty,
        selectedOptions: selectedOptionIds,
        itemNote: itemNote,
      );
}

class CartPricingPreview {
  final int subtotalPiasters;
  final int discountPiasters;
  final int deliveryFeePiasters;
  final int totalPiasters;
  final String? appliedVoucherCode;
  final String? voucherNoticeAr;

  const CartPricingPreview({
    required this.subtotalPiasters,
    required this.discountPiasters,
    required this.deliveryFeePiasters,
    required this.totalPiasters,
    this.appliedVoucherCode,
    this.voucherNoticeAr,
  });
}

/// SOLID Customer ViewModel:
/// Depends strictly on injected [ServerConfigController], [AuthGateway],
/// [CustomerCatalogAndOrderGateway], optional [RealtimeEventsGateway],
/// and [DiagnosticsLogger] — zero direct HTTP calls.
class CustomerViewModel extends ChangeNotifier with WidgetsBindingObserver {
  static const List<CategoryModel> _baseQadoraCategories = <CategoryModel>[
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

  final ServerConfigController config;
  final AuthGateway authGateway;
  final CustomerCatalogAndOrderGateway customerGateway;
  final RealtimeEventsGateway? eventsGateway;
  final DiagnosticsLogger logger;
  final bool enablePeriodicOrderRefresh;

  bool _bootstrapped = false;
  bool _loadingCatalog = false;
  bool _loadingOrders = false;
  bool _submittingOrder = false;
  bool _cancellingOrder = false;
  bool _quotingLocationChange = false;
  bool _confirmingLocationChange = false;
  OrderLocationQuote? _locationChangeQuote;
  String? _locationChangeQuoteOrderId;
  String? _locationChangeErrorAr;
  bool _autoRefreshOrders = true;
  bool _appInForeground = true;

  String _selectedCategoryId = 'all';
  String _searchQuery = '';
  String? _manualBranchId;
  String? _activeVoucherCode;
  String _customerOrderNote = '';

  String? _catalogErrorAr;
  String? _ordersErrorAr;
  String? _checkoutErrorAr;

  RoutingResolutionModel? _routing;
  List<OrderModel> _orders = <OrderModel>[];
  List<AppNotificationModel> _notifications = <AppNotificationModel>[];
  OrderModel? _lastPlacedOrder;

  List<CustomerDeliveryAddress> _addresses = <CustomerDeliveryAddress>[];
  String? _activeAddressId;
  final Set<String> _claimedVoucherCodes = <String>{};
  final Set<String> _usedVoucherCodes = <String>{};
  final List<CartLineItem> _cart = <CartLineItem>[];

  // Stable Idempotency-Key tracking per unique checkout attempt
  String? _pendingCheckoutIdempotencyKey;
  String? _pendingCheckoutFingerprint;
  int _idempotencySeq = 0;
  int _cartSeq = 0;
  int _addressSeq = 0;
  bool _disposed = false;

  /// Live WebSocket sync (no routine polling). Created lazily so tests
  /// without an events gateway never open a socket.
  RealtimeSyncController? _realtime;
  late final PushTokenRegistrar pushRegistrar = PushTokenRegistrar(
    gateway: eventsGateway,
    logger: logger,
  );

  OtpChallengeResponse? _lastOtpChallenge;
  OtpChallengeResponse? get lastOtpChallenge => _lastOtpChallenge;

  RealtimeConnectionState get realtimeState =>
      _realtime?.state ?? RealtimeConnectionState.disconnected;

  // Per-tab first-entry stagger registries so scrolling never re-hides items
  final FirstEntryRegistry homeMenuStaggerRegistry = FirstEntryRegistry();
  final FirstEntryRegistry ordersStaggerRegistry = FirstEntryRegistry();
  final FirstEntryRegistry offersStaggerRegistry = FirstEntryRegistry();

  CustomerViewModel({
    required this.config,
    required this.authGateway,
    required this.customerGateway,
    this.eventsGateway,
    required this.logger,
    this.enablePeriodicOrderRefresh = true,
  }) {
    config.addListener(_onConfigChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_appInForeground == active) return;
    _appInForeground = active;
    if (active && isLoggedIn) {
      // Resume: one catch-up + socket reconnect, not a polling loop.
      unawaited(_realtime?.refreshNow() ?? Future<void>.value());
      unawaited(refreshOrdersAndNotifications(silent: true));
    }
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  void _onConfigChanged() {
    if (_disposed) {
      return;
    }
    if (!config.isLoggedIn) {
      unawaited(_stopRealtimeFeed());
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopRealtimeFeed();
    WidgetsBinding.instance.removeObserver(this);
    config.removeListener(_onConfigChanged);
    super.dispose();
  }

  // ==========================================================================
  // GETTERS
  // ==========================================================================

  bool get bootstrapped => _bootstrapped;
  bool get isLoggedIn => config.isLoggedIn;
  UserModel? get currentUser => config.currentUser;

  bool get loadingCatalog => _loadingCatalog;
  bool get loadingOrders => _loadingOrders;
  bool get submittingOrder => _submittingOrder;
  bool get cancellingOrder => _cancellingOrder;
  bool get quotingLocationChange => _quotingLocationChange;
  bool get confirmingLocationChange => _confirmingLocationChange;
  OrderLocationQuote? get locationChangeQuote => _locationChangeQuote;
  String? get locationChangeQuoteOrderId => _locationChangeQuoteOrderId;
  String? get locationChangeErrorAr => _locationChangeErrorAr;
  bool get autoRefreshOrders => _autoRefreshOrders;

  String get selectedCategoryId => _selectedCategoryId;
  String get searchQuery => _searchQuery;
  String? get manualBranchId => _manualBranchId;
  String? get activeVoucherCode => _activeVoucherCode;
  String get customerOrderNote => _customerOrderNote;

  String? get catalogErrorAr => _catalogErrorAr;
  String? get ordersErrorAr => _ordersErrorAr;
  String? get checkoutErrorAr => _checkoutErrorAr;

  RoutingResolutionModel? get routing => _routing;
  BranchModel? get selectedBranch => _routing?.selectedBranch;
  int get currentEtaMinutes =>
      QadoraLayout.clampEtaMinutes(_routing?.etaMinutes ?? 20);
  double get currentDistanceKm => _routing?.distanceKm ?? 0.0;
  List<BranchCandidateModel> get branchCandidates =>
      _routing?.candidates ?? const <BranchCandidateModel>[];

  List<CategoryModel> get categories {
    final serverCats = _routing?.menu.categories ?? const <CategoryModel>[];
    return serverCats.isNotEmpty ? serverCats : _baseQadoraCategories;
  }

  List<MenuItemModel> get allMenuItems =>
      _routing?.menu.items ?? const <MenuItemModel>[];

  /// Returns ONLY real server vouchers (zero invented automatic discounts).
  List<VoucherModel> get availableVouchers =>
      _routing?.menu.vouchers ?? const <VoucherModel>[];

  List<OrderModel> get orders => List<OrderModel>.unmodifiable(_orders);
  List<AppNotificationModel> get notifications =>
      List<AppNotificationModel>.unmodifiable(_notifications);
  OrderModel? get lastPlacedOrder => _lastPlacedOrder;

  int get unreadNotificationsCount =>
      _notifications.where((n) => !n.isRead).length;

  int get activeOrdersCount => _orders
      .where(
        (o) =>
            o.status != OrderStatus.delivered &&
            o.status != OrderStatus.cancelled &&
            o.status != OrderStatus.returnedToBranch,
      )
      .length;

  List<CustomerDeliveryAddress> get addresses =>
      List<CustomerDeliveryAddress>.unmodifiable(_addresses);

  CustomerDeliveryAddress? get currentAddress {
    for (final a in _addresses) {
      if (a.id == _activeAddressId) {
        return a;
      }
    }
    return _addresses.isEmpty ? null : _addresses.first;
  }

  List<CartLineItem> get cart => List<CartLineItem>.unmodifiable(_cart);

  int get totalCartQty => _cart.fold<int>(0, (sum, line) => sum + line.qty);

  String? get pendingCheckoutIdempotencyKey => _pendingCheckoutIdempotencyKey;

  bool isVoucherClaimed(String code) =>
      _claimedVoucherCodes.contains(code.toUpperCase());
  bool isVoucherUsed(String code) =>
      _usedVoucherCodes.contains(code.toUpperCase());

  List<MenuItemModel> get filteredMenuItems {
    final query = _searchQuery.trim().toLowerCase();
    return allMenuItems.where((item) {
      if (!item.isAvailable) {
        return false;
      }
      final catOk =
          _selectedCategoryId == 'all' || item.categoryId == _selectedCategoryId;
      if (!catOk) {
        return false;
      }
      if (query.isEmpty) {
        return true;
      }
      return item.nameAr.toLowerCase().contains(query) ||
          item.nameEn.toLowerCase().contains(query) ||
          item.descriptionAr.toLowerCase().contains(query);
    }).toList();
  }

  List<MenuItemModel> get forYouMenuItems =>
      filteredMenuItems.where((i) => i.forYou).toList();

  /// Deterministic integer-piaster pricing preview matching server [OrderPricingCalculator].
  CartPricingPreview get pricingPreview {
    final subtotal = _cart.fold<int>(
      0,
      (sum, item) => sum + item.lineTotalPiasters,
    );
    final baseDeliveryFee = selectedBranch?.deliveryFeePiasters ?? 2500;

    if (_cart.isEmpty) {
      return const CartPricingPreview(
        subtotalPiasters: 0,
        discountPiasters: 0,
        deliveryFeePiasters: 0,
        totalPiasters: 0,
      );
    }

    final code = _activeVoucherCode?.trim().toUpperCase();
    if (code == null || code.isEmpty) {
      return CartPricingPreview(
        subtotalPiasters: subtotal,
        discountPiasters: 0,
        deliveryFeePiasters: baseDeliveryFee,
        totalPiasters: subtotal + baseDeliveryFee,
      );
    }

    if (_usedVoucherCodes.contains(code)) {
      return CartPricingPreview(
        subtotalPiasters: subtotal,
        discountPiasters: 0,
        deliveryFeePiasters: baseDeliveryFee,
        totalPiasters: subtotal + baseDeliveryFee,
        voucherNoticeAr: 'الكوبون $code تم استخدامه من قبل على هذا الحساب',
      );
    }

    VoucherModel? voucher;
    for (final v in availableVouchers) {
      if (v.code.toUpperCase() == code) {
        voucher = v;
        break;
      }
    }

    if (voucher == null) {
      return CartPricingPreview(
        subtotalPiasters: subtotal,
        discountPiasters: 0,
        deliveryFeePiasters: baseDeliveryFee,
        totalPiasters: subtotal + baseDeliveryFee,
        voucherNoticeAr: 'كود الخصم $code غير متاح حاليًا',
      );
    }

    if (subtotal < voucher.minSubtotalPiasters) {
      final minText = P1Formatters.formatMoneyCompactPiasters(
        voucher.minSubtotalPiasters,
      );
      return CartPricingPreview(
        subtotalPiasters: subtotal,
        discountPiasters: 0,
        deliveryFeePiasters: baseDeliveryFee,
        totalPiasters: subtotal + baseDeliveryFee,
        voucherNoticeAr: 'الحد الأدنى لتفعيل الكود ${voucher.code} هو $minText',
      );
    }

    int discount = 0;
    int finalDeliveryFee = baseDeliveryFee;

    if (voucher.discountType == 'free_delivery') {
      discount = 0;
      finalDeliveryFee = 0;
    } else if (voucher.discountType == 'fixed_piasters') {
      discount = math.min(
        voucher.discountValue,
        math.min(voucher.maxDiscountPiasters, subtotal),
      );
    } else {
      final rawDiscount = (subtotal * voucher.discountValue) ~/ 100;
      discount = math.min(
        rawDiscount,
        math.min(voucher.maxDiscountPiasters, subtotal),
      );
    }

    final total = math.max(0, subtotal - discount + finalDeliveryFee);
    return CartPricingPreview(
      subtotalPiasters: subtotal,
      discountPiasters: discount,
      deliveryFeePiasters: finalDeliveryFee,
      totalPiasters: total,
      appliedVoucherCode: voucher.code,
    );
  }

  // ==========================================================================
  // LIFECYCLE & PERSISTENCE
  // ==========================================================================

  Future<void> bootstrap() async {
    if (!config.initialized) {
      await config.load();
    }
    await _loadLocalState();
    _bootstrapped = true;
    notifyListeners();

    if (config.isLoggedIn) {
      await Future.wait<void>(<Future<void>>[
        refreshRoutingAndMenu(silent: true),
        refreshOrdersAndNotifications(silent: true),
      ]);
      _syncRealtimeFeed();
    }
  }

  Future<void> _loadLocalState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawAddr = prefs.getString('p1_customer_addresses');
      if (rawAddr != null && rawAddr.isNotEmpty) {
        final list = jsonDecode(rawAddr) as List<dynamic>;
        _addresses = list
            .map(
              (e) => CustomerDeliveryAddress.fromJson(
                Map<String, dynamic>.from(e as Map),
              ),
            )
            .toList();
      }
      _activeAddressId = prefs.getString('p1_customer_active_addr');
      _manualBranchId = prefs.getString('p1_customer_manual_branch');
      _autoRefreshOrders = prefs.getBool('p1_customer_auto_refresh') ?? true;
      _claimedVoucherCodes
        ..clear()
        ..addAll(
          prefs.getStringList('p1_customer_claimed_vouchers') ??
              const <String>[],
        );
      _usedVoucherCodes
        ..clear()
        ..addAll(
          prefs.getStringList('p1_customer_used_vouchers') ?? const <String>[],
        );
      final savedVoucher = prefs.getString('p1_customer_active_voucher');
      if (savedVoucher != null &&
          savedVoucher.isNotEmpty &&
          !_usedVoucherCodes.contains(savedVoucher)) {
        _activeVoucherCode = savedVoucher;
      }

      final cachedRouting = await config.readJsonCache('last_routing_menu');
      if (cachedRouting != null && _routing == null) {
        _routing = RoutingResolutionModel.fromJson(cachedRouting);
      }
      // Instant orders from cache, refreshed in the background (SWR).
      final gw = customerGateway;
      if (gw is RemoteCustomerGateway && _orders.isEmpty) {
        final cachedOrders = await gw.loadCachedMyOrders();
        if (cachedOrders != null && cachedOrders.isNotEmpty) {
          _orders = cachedOrders;
        }
      }
    } catch (e) {
      logger.warn(DiagCategory.cache, 'قراءة بيانات العميل المحلية', '$e');
    }
  }

  Future<void> _persistLocalState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'p1_customer_addresses',
        jsonEncode(_addresses.map((a) => a.toJson()).toList()),
      );
      if (_activeAddressId != null) {
        await prefs.setString('p1_customer_active_addr', _activeAddressId!);
      } else {
        await prefs.remove('p1_customer_active_addr');
      }
      if (_manualBranchId != null && _manualBranchId!.isNotEmpty) {
        await prefs.setString('p1_customer_manual_branch', _manualBranchId!);
      } else {
        await prefs.remove('p1_customer_manual_branch');
      }
      await prefs.setBool('p1_customer_auto_refresh', _autoRefreshOrders);
      await prefs.setStringList(
        'p1_customer_claimed_vouchers',
        _claimedVoucherCodes.toList(),
      );
      await prefs.setStringList(
        'p1_customer_used_vouchers',
        _usedVoucherCodes.toList(),
      );
      if (_activeVoucherCode != null && _activeVoucherCode!.isNotEmpty) {
        await prefs.setString('p1_customer_active_voucher', _activeVoucherCode!);
      } else {
        await prefs.remove('p1_customer_active_voucher');
      }
    } catch (e) {
      logger.warn(DiagCategory.cache, 'حفظ بيانات العميل المحلية', '$e');
    }
  }

  void _syncRealtimeFeed() {
    if (!enablePeriodicOrderRefresh ||
        !isLoggedIn ||
        !_autoRefreshOrders ||
        eventsGateway == null) {
      unawaited(_stopRealtimeFeed());
      return;
    }
    _realtime ??= RealtimeSyncController(
      config: config,
      eventsGateway: eventsGateway,
      logger: logger,
      onEvents: _onRealtimeEvents,
    )..addListener(notifyListeners);
    unawaited(_realtime!.start());
    unawaited(QadoraLocalAlerts.requestPermission());
  }

  Future<void> _onRealtimeEvents(
    List<RealtimeEventModel> events, {
    required bool isCatchUp,
  }) async {
    await refreshOrdersAndNotifications(silent: true);
    if (!_appInForeground) return;
    final urgent = events.any(
      (e) =>
          e.eventType.contains('failed') || e.eventType.contains('cancelled'),
    );
    final latest = events.last;
    await QadoraLocalAlerts.showUrgent(
      titleAr: latest.titleAr.isEmpty ? 'قدورة — تحديث طلبك' : latest.titleAr,
      bodyAr: latest.bodyAr,
      soundKey: urgent ? 'alert_warning' : latest.soundKey,
      orderId: latest.orderId,
    );
  }

  Future<void> _stopRealtimeFeed() async {
    await _realtime?.stop();
  }

  Future<void> setAutoRefreshOrders(bool enabled) async {
    _autoRefreshOrders = enabled;
    await _persistLocalState();
    _syncRealtimeFeed();
    notifyListeners();
  }

  // ==========================================================================
  // AUTHENTICATION & IDENTITY OTP
  // ==========================================================================

  Future<void> login({
    required String phone,
    required String password,
    required bool rememberMe,
  }) async {
    final cleanPhone = P1Formatters.toWesternDigits(phone.trim());
    final session = await authGateway.login(
      phone: cleanPhone,
      password: password,
      expectedRoles: const <UserRole>[UserRole.customer],
    );
    await config.saveSession(session, persist: rememberMe);
    await Future.wait<void>(<Future<void>>[
      refreshRoutingAndMenu(silent: true),
      refreshOrdersAndNotifications(silent: true),
    ]);
    _syncRealtimeFeed();
    notifyListeners();
  }

  Future<void> register({
    required String name,
    required String phone,
    required String password,
    bool rememberMe = true,
  }) async {
    final cleanPhone = P1Formatters.toWesternDigits(phone.trim());
    final session = await authGateway.register(
      name: name.trim(),
      phone: cleanPhone,
      password: password,
      role: UserRole.customer,
    );
    await config.saveSession(session, persist: rememberMe);
    await Future.wait<void>(<Future<void>>[
      refreshRoutingAndMenu(silent: true),
      refreshOrdersAndNotifications(silent: true),
    ]);
    _syncRealtimeFeed();
    notifyListeners();
  }

  Future<OtpChallengeResponse> requestIdentityOtp({
    String? phoneOverride,
  }) async {
    final phone = P1Formatters.toWesternDigits(
      (phoneOverride ?? currentUser?.phone ?? '').trim(),
    );
    final challenge = await authGateway.requestOtp(
      phone: phone,
      purpose: 'identity_verify',
    );
    _lastOtpChallenge = challenge;
    notifyListeners();
    return challenge;
  }

  Future<OtpVerifyResult> verifyIdentityOtp(
    String code, {
    String? phoneOverride,
  }) async {
    final phone = P1Formatters.toWesternDigits(
      (phoneOverride ?? currentUser?.phone ?? '').trim(),
    );
    final result = await authGateway.verifyOtp(
      phone: phone,
      code: P1Formatters.toWesternDigits(code.trim()),
      purpose: 'identity_verify',
    );
    if (result.verified && isLoggedIn) {
      try {
        final refreshed = await authGateway.fetchMe();
        await config.updateUser(refreshed);
      } catch (_) {
        final existing = currentUser;
        if (existing != null) {
          await config.updateUser(
            UserModel(
              id: existing.id,
              name: existing.name,
              phone: existing.phone,
              role: existing.role,
              branchId: existing.branchId,
              isOnline: existing.isOnline,
              lat: existing.lat,
              lng: existing.lng,
              verifiedIdentity: true,
            ),
          );
        }
      }
    }
    return result;
  }

  Future<void> logout() async {
    await pushRegistrar.unregisterOnLogout();
    await _realtime?.stop(resetCursor: true);
    _cart.clear();
    _orders = <OrderModel>[];
    _notifications = <AppNotificationModel>[];
    _lastPlacedOrder = null;
    _pendingCheckoutIdempotencyKey = null;
    _pendingCheckoutFingerprint = null;
    await config.clearSession();
    notifyListeners();
  }

  // ==========================================================================
  // ROUTING, MANUAL BRANCH SWITCHING & CATALOG
  // ==========================================================================

  void setCategory(String categoryId) {
    if (_selectedCategoryId == categoryId) {
      return;
    }
    _selectedCategoryId = categoryId;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  Future<void> refreshRoutingAndMenu({bool silent = false}) async {
    if (!silent) {
      _loadingCatalog = true;
      _catalogErrorAr = null;
      notifyListeners();
    }
    final addr = currentAddress;
    try {
      final resolved = await customerGateway.resolveRoutingAndMenu(
        lat: addr?.lat,
        lng: addr?.lng,
        area: addr?.area,
        street: addr?.street,
        manualBranchId: _manualBranchId,
        items: _cart.map((c) => c.toOrderInput()).toList(),
      );
      _routing = resolved;
      _catalogErrorAr = null;
      if (_selectedCategoryId != 'all' &&
          !categories.any((c) => c.id == _selectedCategoryId)) {
        _selectedCategoryId = 'all';
      }
    } on ApiException catch (e) {
      if (_manualBranchId != null) {
        logger.warn(
          DiagCategory.routing,
          'تعذر التوجيه اليدوي للفرع $_manualBranchId',
          e.messageAr,
        );
        _manualBranchId = null;
        await _persistLocalState();
        try {
          final autoResolved = await customerGateway.resolveRoutingAndMenu(
            lat: addr?.lat,
            lng: addr?.lng,
            area: addr?.area,
            street: addr?.street,
            items: _cart.map((c) => c.toOrderInput()).toList(),
          );
          _routing = autoResolved;
          _catalogErrorAr = null;
        } on ApiException catch (inner) {
          _catalogErrorAr = inner.messageAr;
        }
      } else {
        _catalogErrorAr = e.messageAr;
      }
    } catch (e) {
      _catalogErrorAr = 'تعذر تحميل منيو الفرع: $e';
    } finally {
      _loadingCatalog = false;
      notifyListeners();
    }
  }

  /// Switches to a specific branch manually (or back to automatic routing when [branchId] is null)
  /// and reloads the branch-specific menu, ETA, and candidates from the server.
  Future<bool> selectManualBranch(String? branchId) async {
    final prevBranchId = _manualBranchId;
    _manualBranchId = (branchId != null && branchId.trim().isNotEmpty)
        ? branchId.trim()
        : null;
    _loadingCatalog = true;
    _catalogErrorAr = null;
    notifyListeners();

    final addr = currentAddress;
    try {
      var resolved = await customerGateway.resolveRoutingAndMenu(
        lat: addr?.lat,
        lng: addr?.lng,
        area: addr?.area,
        street: addr?.street,
        manualBranchId: _manualBranchId,
        items: _cart.map((c) => c.toOrderInput()).toList(),
      );
      if (_manualBranchId != null && resolved.menu.items.isEmpty) {
        final bundle = await customerGateway.fetchBranchMenu(_manualBranchId!);
        resolved = RoutingResolutionModel(
          selectedBranch: bundle.branch.id.isNotEmpty
              ? bundle.branch
              : resolved.selectedBranch,
          distanceKm: resolved.distanceKm,
          etaMinutes: resolved.etaMinutes,
          routedAutomatically: false,
          routingReasonAr: resolved.routingReasonAr,
          candidates: resolved.candidates,
          menu: bundle,
        );
      }
      _routing = resolved;
      _invalidateCheckoutIdempotencyIfChanged();
      await _persistLocalState();
      _loadingCatalog = false;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _manualBranchId = prevBranchId;
      _catalogErrorAr = e.messageAr;
      _loadingCatalog = false;
      notifyListeners();
      return false;
    } catch (e) {
      _manualBranchId = prevBranchId;
      _catalogErrorAr = '$e';
      _loadingCatalog = false;
      notifyListeners();
      return false;
    }
  }

  // ==========================================================================
  // DELIVERY ADDRESSES
  // ==========================================================================

  Future<CustomerDeliveryAddress> saveAddress({
    String? existingId,
    required String label,
    required String area,
    required String street,
    String landmark = '',
    double? lat,
    double? lng,
  }) async {
    final cleanLabel = label.trim().isEmpty ? 'عنواني' : label.trim();
    final cleanArea = area.trim();
    final cleanStreet = street.trim();
    final cleanLandmark = landmark.trim();

    CustomerDeliveryAddress saved;
    if (existingId != null) {
      final idx = _addresses.indexWhere((a) => a.id == existingId);
      saved = CustomerDeliveryAddress(
        id: existingId,
        label: cleanLabel,
        area: cleanArea,
        street: cleanStreet,
        landmark: cleanLandmark,
        lat: lat,
        lng: lng,
      );
      if (idx != -1) {
        _addresses[idx] = saved;
      } else {
        _addresses.add(saved);
      }
    } else {
      _addressSeq++;
      saved = CustomerDeliveryAddress(
        id: 'addr_${DateTime.now().millisecondsSinceEpoch}_$_addressSeq',
        label: cleanLabel,
        area: cleanArea,
        street: cleanStreet,
        landmark: cleanLandmark,
        lat: lat,
        lng: lng,
      );
      _addresses.add(saved);
    }

    _activeAddressId = saved.id;
    _invalidateCheckoutIdempotencyIfChanged();
    await _persistLocalState();
    notifyListeners();
    await refreshRoutingAndMenu(silent: true);
    return saved;
  }

  Future<void> selectActiveAddress(String addressId) async {
    if (_activeAddressId == addressId) {
      return;
    }
    _activeAddressId = addressId;
    _invalidateCheckoutIdempotencyIfChanged();
    await _persistLocalState();
    notifyListeners();
    await refreshRoutingAndMenu(silent: true);
  }

  Future<void> deleteAddress(String addressId) async {
    _addresses.removeWhere((a) => a.id == addressId);
    if (_activeAddressId == addressId) {
      _activeAddressId = _addresses.isEmpty ? null : _addresses.first.id;
    }
    _invalidateCheckoutIdempotencyIfChanged();
    await _persistLocalState();
    notifyListeners();
    await refreshRoutingAndMenu(silent: true);
  }

  // ==========================================================================
  // CART, VOUCHERS & STABLE IDEMPOTENCY CHECKOUT
  // ==========================================================================

  void addToCart({
    required MenuItemModel item,
    required List<String> selectedOptionIds,
    required String modsSummaryAr,
    required int unitPricePiasters,
    required int qty,
    String itemNote = '',
  }) {
    final sortedOpts = List<String>.from(selectedOptionIds)..sort();
    final cleanNote = itemNote.trim();
    final existingIdx = _cart.indexWhere(
      (line) =>
          line.itemId == item.id &&
          line.unitPricePiasters == unitPricePiasters &&
          line.itemNote == cleanNote &&
          _sameList(line.selectedOptionIds, sortedOpts),
    );

    if (existingIdx != -1) {
      _cart[existingIdx].qty += qty;
    } else {
      _cartSeq++;
      _cart.add(
        CartLineItem(
          cartLineId: 'cl_${DateTime.now().millisecondsSinceEpoch}_$_cartSeq',
          itemId: item.id,
          categoryId: item.categoryId,
          nameAr: item.nameAr,
          modsSummaryAr:
              modsSummaryAr.trim().isEmpty ? 'عادي' : modsSummaryAr.trim(),
          selectedOptionIds: sortedOpts,
          unitPricePiasters: unitPricePiasters,
          qty: qty,
          imageUrl: item.imageUrl,
          itemNote: cleanNote,
        ),
      );
    }
    _checkoutErrorAr = null;
    _invalidateCheckoutIdempotencyIfChanged();
    notifyListeners();
  }

  void quickAddToCart(MenuItemModel item) {
    final selectedIds = <String>[];
    final labels = <String>[];
    var deltaPiasters = 0;

    for (final grp in item.options) {
      final needed = grp.minSelect;
      if (needed > 0) {
        final avail = grp.choices.where((c) => c.isAvailable).take(needed);
        for (final choice in avail) {
          selectedIds.add(choice.id);
          labels.add(choice.nameAr);
          deltaPiasters += choice.deltaPiasters;
        }
      }
    }

    addToCart(
      item: item,
      selectedOptionIds: selectedIds,
      modsSummaryAr: labels.isEmpty ? 'عادي' : labels.join(' · '),
      unitPricePiasters: item.effectivePricePiasters + deltaPiasters,
      qty: 1,
    );
  }

  void incrementCartLine(String cartLineId) {
    final idx = _cart.indexWhere((c) => c.cartLineId == cartLineId);
    if (idx == -1) {
      return;
    }
    _cart[idx].qty++;
    _invalidateCheckoutIdempotencyIfChanged();
    notifyListeners();
  }

  void decrementCartLine(String cartLineId) {
    final idx = _cart.indexWhere((c) => c.cartLineId == cartLineId);
    if (idx == -1) {
      return;
    }
    if (_cart[idx].qty > 1) {
      _cart[idx].qty--;
      _invalidateCheckoutIdempotencyIfChanged();
      notifyListeners();
    }
  }

  void removeCartLine(String cartLineId) {
    _cart.removeWhere((c) => c.cartLineId == cartLineId);
    _invalidateCheckoutIdempotencyIfChanged();
    notifyListeners();
  }

  Future<bool> claimAndApplyVoucher(String rawCode) async {
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty || _usedVoucherCodes.contains(code)) {
      return false;
    }
    _claimedVoucherCodes.add(code);
    _activeVoucherCode = code;
    _invalidateCheckoutIdempotencyIfChanged();
    await _persistLocalState();
    notifyListeners();
    return true;
  }

  Future<void> clearActiveVoucher() async {
    _activeVoucherCode = null;
    _invalidateCheckoutIdempotencyIfChanged();
    await _persistLocalState();
    notifyListeners();
  }

  void setCustomerOrderNote(String note) {
    _customerOrderNote = note;
    _invalidateCheckoutIdempotencyIfChanged();
  }

  String _computeCheckoutFingerprint({
    required String label,
    required String area,
    required String street,
    required String landmark,
    required double? lat,
    required double? lng,
    required String? appliedVoucher,
    required String orderNote,
  }) {
    final itemsPart = _cart
        .map(
          (c) =>
              '${c.itemId}:${c.qty}:${c.selectedOptionIds.join(",")}:${c.itemNote}',
        )
        .join('|');
    return '$itemsPart::${_manualBranchId ?? "auto"}::${appliedVoucher ?? "none"}::$label::$area::$street::$landmark::${lat ?? ""}::${lng ?? ""}::$orderNote';
  }

  void _invalidateCheckoutIdempotencyIfChanged() {
    _pendingCheckoutIdempotencyKey = null;
    _pendingCheckoutFingerprint = null;
  }

  /// Generates or reuses a stable `Idempotency-Key` for the current checkout payload
  /// so network retries on weak mobile connections NEVER create duplicate orders.
  String ensureCheckoutIdempotencyKey({
    required String label,
    required String area,
    required String street,
    String landmark = '',
    double? lat,
    double? lng,
    String? appliedVoucher,
    String combinedNote = '',
  }) {
    final fingerprint = _computeCheckoutFingerprint(
      label: label,
      area: area,
      street: street,
      landmark: landmark,
      lat: lat,
      lng: lng,
      appliedVoucher: appliedVoucher,
      orderNote: combinedNote,
    );
    if (_pendingCheckoutIdempotencyKey != null &&
        _pendingCheckoutFingerprint == fingerprint) {
      return _pendingCheckoutIdempotencyKey!;
    }
    _idempotencySeq++;
    final nextKey =
        'idem_qd_${DateTime.now().millisecondsSinceEpoch}_$_idempotencySeq';
    _pendingCheckoutIdempotencyKey = nextKey;
    _pendingCheckoutFingerprint = fingerprint;
    return nextKey;
  }

  Future<OrderModel> submitOrder({
    String? inlineLabel,
    String? inlineArea,
    String? inlineStreet,
    String? inlineLandmark,
  }) async {
    if (_cart.isEmpty) {
      throw const ApiException(
        statusCode: 400,
        code: 'EMPTY_CART',
        messageAr: 'السلة فارغة — أضف صنفًا واحدًا على الأقل لإتمام الطلب',
      );
    }

    final addr = currentAddress;
    final label = (addr?.label ?? inlineLabel ?? 'البيت').trim();
    final area = (addr?.area ?? inlineArea ?? '').trim();
    final street = (addr?.street ?? inlineStreet ?? '').trim();
    final landmark = (addr?.landmark ?? inlineLandmark ?? '').trim();

    if (street.isEmpty) {
      throw const ApiException(
        statusCode: 400,
        code: 'MISSING_ADDRESS',
        messageAr: 'من فضلك أدخل عنوان التوصيل بالتفصيل قبل تأكيد الطلب',
      );
    }

    final preview = pricingPreview;
    final orderNote = _customerOrderNote.trim();

    final idempotencyKey = ensureCheckoutIdempotencyKey(
      label: label.isEmpty ? 'البيت' : label,
      area: area,
      street: street,
      landmark: landmark,
      lat: addr?.lat,
      lng: addr?.lng,
      appliedVoucher: preview.appliedVoucherCode,
      combinedNote: orderNote,
    );

    _submittingOrder = true;
    _checkoutErrorAr = null;
    notifyListeners();

    try {
      final createdOrder = await customerGateway.createOrder(
        idempotencyKey: idempotencyKey,
        lat: addr?.lat,
        lng: addr?.lng,
        label: label.isEmpty ? 'البيت' : label,
        area: area,
        street: street,
        landmark: landmark,
        manualBranchId: _manualBranchId,
        voucherCode: preview.appliedVoucherCode,
        customerNote: orderNote,
        items: _cart.map((c) => c.toOrderInput()).toList(),
      );

      if (addr == null && street.isNotEmpty) {
        _addressSeq++;
        final autoSaved = CustomerDeliveryAddress(
          id: 'addr_${DateTime.now().millisecondsSinceEpoch}_$_addressSeq',
          label: label.isEmpty ? 'البيت' : label,
          area: area,
          street: street,
          landmark: landmark,
        );
        _addresses.add(autoSaved);
        _activeAddressId = autoSaved.id;
      }

      if (createdOrder.voucherCode != null &&
          createdOrder.voucherCode!.isNotEmpty) {
        _usedVoucherCodes.add(createdOrder.voucherCode!.toUpperCase());
        _activeVoucherCode = null;
      }

      _cart.clear();
      _customerOrderNote = '';
      _pendingCheckoutIdempotencyKey = null;
      _pendingCheckoutFingerprint = null;
      _lastPlacedOrder = createdOrder;

      _orders = <OrderModel>[
        createdOrder,
        ..._orders.where((o) => o.id != createdOrder.id),
      ];

      await _persistLocalState();
      _submittingOrder = false;
      _syncRealtimeFeed();
      notifyListeners();

      unawaited(refreshOrdersAndNotifications(silent: true));
      return createdOrder;
    } on ApiException catch (e) {
      _checkoutErrorAr = e.messageAr;
      _submittingOrder = false;
      notifyListeners();
      rethrow;
    } catch (e) {
      _checkoutErrorAr = 'تعذر إرسال الطلب: $e';
      _submittingOrder = false;
      notifyListeners();
      rethrow;
    }
  }

  void clearLocationChangeQuote() {
    _locationChangeQuote = null;
    _locationChangeQuoteOrderId = null;
    _locationChangeErrorAr = null;
    notifyListeners();
  }

  /// Step 1 of moving an active order's pin: server quote (extra COD fee,
  /// zone, branch approval). Returns null + [locationChangeErrorAr] on failure.
  Future<OrderLocationQuote?> quoteOrderLocationChange({
    required String orderId,
    required GeoPoint point,
    required String label,
    required String area,
    required String street,
    String landmark = '',
  }) async {
    if (!point.isValid) {
      _locationChangeErrorAr = 'حط الدبوس على العمارة بالظبط الأول';
      notifyListeners();
      return null;
    }
    _quotingLocationChange = true;
    _locationChangeErrorAr = null;
    notifyListeners();
    try {
      final quote = await customerGateway.quoteOrderLocationChange(
        orderId: orderId,
        point: point,
        label: label,
        area: area,
        street: street,
        landmark: landmark,
      );
      _locationChangeQuote = quote;
      _locationChangeQuoteOrderId = orderId;
      return quote;
    } on ApiException catch (e) {
      _locationChangeErrorAr = e.messageAr;
      return null;
    } catch (_) {
      _locationChangeErrorAr = 'تعذر حساب تكلفة تغيير الموقع حاليًا — حاول تاني';
      return null;
    } finally {
      _quotingLocationChange = false;
      notifyListeners();
    }
  }

  /// Step 2: confirm. Extra fee must be explicitly accepted when the
  /// quote says so; the order may come back pending branch approval.
  Future<OrderModel?> confirmOrderLocationChange({
    required String orderId,
    required GeoPoint point,
    required String label,
    required String area,
    required String street,
    String landmark = '',
    required bool acceptExtraFee,
  }) async {
    final quote = _locationChangeQuoteOrderId == orderId
        ? _locationChangeQuote
        : null;
    if (quote != null && quote.hasExtraFee && !acceptExtraFee) {
      _locationChangeErrorAr =
          'لازم توافق على فرق رسوم التوصيل الإضافي الأول';
      notifyListeners();
      return null;
    }
    _confirmingLocationChange = true;
    _locationChangeErrorAr = null;
    notifyListeners();
    try {
      final updated = await customerGateway.confirmOrderLocationChange(
        orderId: orderId,
        point: point,
        label: label,
        area: area,
        street: street,
        landmark: landmark,
        acceptExtraFee: acceptExtraFee,
      );
      final idx = _orders.indexWhere((o) => o.id == orderId);
      if (idx != -1) {
        final copy = List<OrderModel>.from(_orders);
        copy[idx] = updated;
        _orders = copy;
      } else {
        _orders = <OrderModel>[updated, ..._orders];
      }
      _locationChangeQuote = null;
      _locationChangeQuoteOrderId = null;
      return updated;
    } on ApiException catch (e) {
      _locationChangeErrorAr = e.messageAr;
      return null;
    } catch (_) {
      _locationChangeErrorAr = 'تعذر تأكيد تغيير موقع التسليم حاليًا — حاول تاني';
      return null;
    } finally {
      _confirmingLocationChange = false;
      notifyListeners();
    }
  }

  /// Atomic customer cancellation allowed ONLY while order is `pending_acceptance`.
  /// Restores any voucher used on that order so the customer can reuse it.
  Future<OrderModel> cancelOrderBeforeAccept(
    String orderId, {
    String reason = 'إلغاء من العميل قبل قبول الفرع',
  }) async {
    _cancellingOrder = true;
    _ordersErrorAr = null;
    notifyListeners();

    try {
      final cancelled = await customerGateway.cancelOrder(
        orderId: orderId,
        reason: reason,
      );

      if (cancelled.voucherCode != null && cancelled.voucherCode!.isNotEmpty) {
        _usedVoucherCodes.remove(cancelled.voucherCode!.toUpperCase());
        await _persistLocalState();
      }

      final idx = _orders.indexWhere((o) => o.id == orderId);
      if (idx != -1) {
        final copy = List<OrderModel>.from(_orders);
        copy[idx] = cancelled;
        _orders = copy;
      } else {
        _orders = <OrderModel>[cancelled, ..._orders];
      }

      _cancellingOrder = false;
      _syncRealtimeFeed();
      notifyListeners();
      unawaited(refreshOrdersAndNotifications(silent: true));
      return cancelled;
    } on ApiException catch (e) {
      _ordersErrorAr = e.messageAr;
      _cancellingOrder = false;
      // Refresh order detail so UI reflects if branch already accepted in the race
      unawaited(refreshOrderDetail(orderId));
      notifyListeners();
      rethrow;
    } catch (e) {
      _ordersErrorAr = 'تعذر إلغاء الطلب: $e';
      _cancellingOrder = false;
      notifyListeners();
      rethrow;
    }
  }

  // ==========================================================================
  // LIVE ORDERS & NOTIFICATIONS
  // ==========================================================================

  Future<void> refreshOrdersAndNotifications({bool silent = false}) async {
    if (!isLoggedIn) {
      return;
    }
    if (!silent) {
      _loadingOrders = true;
      _ordersErrorAr = null;
      notifyListeners();
    }

    try {
      final results = await Future.wait<Object>(<Future<Object>>[
        customerGateway.listMyOrders(),
        customerGateway.listNotifications(),
      ]);
      _orders = results[0] as List<OrderModel>;
      _notifications = results[1] as List<AppNotificationModel>;
      _ordersErrorAr = null;
    } on ApiException catch (e) {
      _ordersErrorAr = e.messageAr;
    } catch (e) {
      _ordersErrorAr = 'تعذر تحديث الطلبات: $e';
    } finally {
      _loadingOrders = false;
      notifyListeners();
    }
  }

  Future<void> refreshOrderDetail(String orderId) async {
    try {
      final detail = await customerGateway.getOrderDetail(orderId);
      final idx = _orders.indexWhere((o) => o.id == orderId);
      if (idx != -1) {
        final copy = List<OrderModel>.from(_orders);
        copy[idx] = detail;
        _orders = copy;
      } else {
        _orders = <OrderModel>[detail, ..._orders];
      }
      notifyListeners();
    } catch (e) {
      logger.warn(DiagCategory.order, 'تحديث تفاصيل الطلب $orderId', '$e');
    }
  }

  Future<void> markAllNotificationsRead() async {
    try {
      await customerGateway.markNotificationsRead();
      _notifications = _notifications
          .map(
            (n) => AppNotificationModel(
              id: n.id,
              orderId: n.orderId,
              titleAr: n.titleAr,
              bodyAr: n.bodyAr,
              isRead: true,
              createdAt: n.createdAt,
            ),
          )
          .toList();
      notifyListeners();
    } catch (e) {
      logger.warn(DiagCategory.network, 'تحديد الإشعارات كمقروءة', '$e');
    }
  }

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) {
      return false;
    }
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }
}

class CustomerViewModelScope extends InheritedNotifier<CustomerViewModel> {
  const CustomerViewModelScope({
    super.key,
    required CustomerViewModel viewModel,
    required super.child,
  }) : super(notifier: viewModel);

  static CustomerViewModel of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<CustomerViewModelScope>();
    assert(scope != null, 'CustomerViewModelScope not found in widget tree');
    return scope!.notifier!;
  }
}
