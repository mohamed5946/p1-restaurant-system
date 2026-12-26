import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:p1_shared/p1_shared.dart';
import '../services/courier_location_service.dart';

/// SOLID Single Responsibility & Dependency Inversion:
/// Coordinates Courier state via injected AuthGateway, CourierOperationsGateway,
/// ServerConfigController, DiagnosticsLogger, and CourierLocationProvider — zero direct HTTP.
class CourierViewModel extends ChangeNotifier {
  final ServerConfigController config;
  final AuthGateway authGateway;
  final CourierOperationsGateway courierGateway;
  final DiagnosticsLogger logger;
  final CourierLocationProvider locationProvider;
  final Duration? autoPollInterval;

  int _currentTabIndex = 0;
  bool _workspaceBootstrapped = false;

  // Auth state
  bool _isAuthBusy = false;
  String? _authErrorAr;

  // Presence & GPS state
  bool _isPresenceBusy = false;
  bool _isGpsBusy = false;
  double? _currentLat;
  double? _currentLng;
  String? _gpsStatusAr;

  // Orders state
  bool _isLoadingOrders = false;
  String? _pickingUpOrderId;
  String? _operationErrorAr;
  List<OrderModel> _readyOrders = const <OrderModel>[];
  List<OrderModel> _myOrders = const <OrderModel>[];
  OrderModel? _lastDeliveredOrder;

  // 4-digit PIN confirmation state
  bool _isDeliveringPin = false;
  String? _pinErrorAr;

  // Cash summary & settlement state
  bool _isCashBusy = false;
  bool _isSettling = false;
  String? _settlementErrorAr;
  String? _settlementSuccessAr;
  CourierCashSummaryModel? _cashSummary;

  // Identity OTP verification state
  String? _otpDemoHint;

  Timer? _pollTimer;
  bool _disposed = false;

  CourierViewModel({
    required this.config,
    required this.authGateway,
    required this.courierGateway,
    required this.logger,
    CourierLocationProvider? locationProvider,
    this.autoPollInterval,
  }) : locationProvider =
           locationProvider ?? const GeolocatorCourierLocationProvider() {
    _syncCoordinatesFromUser();
    config.addListener(_handleConfigChanged);
    if (config.isLoggedIn) {
      _configurePolling();
    }
  }

  int get currentTabIndex => _currentTabIndex;
  UserModel? get currentUser => config.currentUser;
  bool get isLoggedIn => config.isLoggedIn;
  bool get isOnline => config.currentUser?.isOnline ?? true;

  bool get isAuthBusy => _isAuthBusy;
  String? get authErrorAr => _authErrorAr;

  bool get isPresenceBusy => _isPresenceBusy;
  bool get isGpsBusy => _isGpsBusy;
  double? get currentLat => _currentLat;
  double? get currentLng => _currentLng;
  String? get gpsStatusAr => _gpsStatusAr;

  bool get isLoadingOrders => _isLoadingOrders;
  String? get pickingUpOrderId => _pickingUpOrderId;
  String? get operationErrorAr => _operationErrorAr;
  List<OrderModel> get readyOrders => _readyOrders;
  List<OrderModel> get myOrders => _myOrders;

  /// Returns the courier's single active `outForDelivery` order, if any.
  OrderModel? get activeOrder {
    for (final order in _myOrders) {
      if (order.status == OrderStatus.outForDelivery) {
        return order;
      }
    }
    return null;
  }

  /// Strict single-active-order check: blocks picking up any additional order while true.
  bool get hasActiveOrder => activeOrder != null;

  /// Most recently delivered order (guaranteed to have customerPhone redacted).
  OrderModel? get lastDeliveredOrder {
    if (_lastDeliveredOrder != null) {
      return _lastDeliveredOrder;
    }
    for (final order in _myOrders) {
      if (order.status == OrderStatus.delivered) {
        return _sanitizeCourierOrder(order);
      }
    }
    return null;
  }

  bool get isDeliveringPin => _isDeliveringPin;
  String? get pinErrorAr => _pinErrorAr;

  bool get isCashBusy => _isCashBusy;
  bool get isSettling => _isSettling;
  String? get settlementErrorAr => _settlementErrorAr;
  String? get settlementSuccessAr => _settlementSuccessAr;
  CourierCashSummaryModel? get cashSummary => _cashSummary;

  String? get otpDemoHint => _otpDemoHint;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _syncCoordinatesFromUser() {
    final user = config.currentUser;
    if (user != null) {
      _currentLat ??= user.lat;
      _currentLng ??= user.lng;
    }
  }

  void _handleConfigChanged() {
    if (!config.isLoggedIn) {
      _pollTimer?.cancel();
      _pollTimer = null;
      _workspaceBootstrapped = false;
    } else {
      _syncCoordinatesFromUser();
      _configurePolling();
    }
    _safeNotify();
  }

  void _configurePolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    final interval = autoPollInterval;
    if (interval == null || !config.isLoggedIn) return;
    _pollTimer = Timer.periodic(interval, (_) {
      if (config.isLoggedIn && !_isLoadingOrders && !_isDeliveringPin) {
        unawaited(refreshWorkspace(silent: true));
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _pollTimer?.cancel();
    config.removeListener(_handleConfigChanged);
    super.dispose();
  }

  void setTab(int index) {
    if (index < 0 || index > 3) return;
    if (_currentTabIndex == index) return;
    _currentTabIndex = index;
    _operationErrorAr = null;
    _pinErrorAr = null;
    _settlementErrorAr = null;
    _safeNotify();
  }

  void clearAuthError() {
    if (_authErrorAr != null) {
      _authErrorAr = null;
      _safeNotify();
    }
  }

  void clearOperationError() {
    if (_operationErrorAr != null) {
      _operationErrorAr = null;
      _safeNotify();
    }
  }

  void clearPinError() {
    if (_pinErrorAr != null) {
      _pinErrorAr = null;
      _safeNotify();
    }
  }

  /// Ensures workspace data is loaded once when entering the authenticated shell.
  Future<void> ensureWorkspaceLoaded() async {
    if (_workspaceBootstrapped || !config.isLoggedIn) return;
    _workspaceBootstrapped = true;
    await refreshWorkspace(silent: false);
  }

  /// Enforces privacy guarantee: once an order is `delivered` or `cancelled`,
  /// customerPhone is ALWAYS wiped to null and `customerPhoneRedacted` is true.
  OrderModel _sanitizeCourierOrder(OrderModel raw) {
    final shouldRedact =
        raw.status == OrderStatus.delivered ||
        raw.status == OrderStatus.cancelled ||
        raw.customerPhoneRedacted;
    if (!shouldRedact && raw.deliveryPin == null) {
      return raw;
    }
    return OrderModel(
      id: raw.id,
      orderNumber: raw.orderNumber,
      customerId: raw.customerId,
      customerName: raw.customerName,
      customerPhone: shouldRedact ? null : raw.customerPhone,
      customerPhoneRedacted: shouldRedact ? true : raw.customerPhoneRedacted,
      branchId: raw.branchId,
      branchNameAr: raw.branchNameAr,
      branchAddressAr: raw.branchAddressAr,
      branchLat: raw.branchLat,
      branchLng: raw.branchLng,
      routedAutomatically: raw.routedAutomatically,
      routingReason: raw.routingReason,
      distanceKm: raw.distanceKm,
      pickupDistanceKm: raw.pickupDistanceKm,
      etaMinutes: raw.etaMinutes,
      deliveryLabel: raw.deliveryLabel,
      deliveryStreet: raw.deliveryStreet,
      deliveryArea: raw.deliveryArea,
      deliveryLat: raw.deliveryLat,
      deliveryLng: raw.deliveryLng,
      status: raw.status,
      subtotalPiasters: raw.subtotalPiasters,
      discountPiasters: raw.discountPiasters,
      deliveryFeePiasters: raw.deliveryFeePiasters,
      totalPiasters: raw.totalPiasters,
      voucherCode: raw.voucherCode,
      customerNote: raw.customerNote,
      deliveryPin: null,
      courierId: raw.courierId,
      courierName: raw.courierName,
      courierPhone: raw.courierPhone,
      acceptedBy: raw.acceptedBy,
      acceptDeadlineAt: raw.acceptDeadlineAt,
      isOverdue: raw.isOverdue,
      createdAt: raw.createdAt,
      deliveredAt: raw.deliveredAt,
      items: raw.items,
      auditLogs: raw.auditLogs,
      receipt: raw.receipt,
    );
  }

  // ---------------------------------------------------------------------------
  // 1. Auth: Courier Login & Self-Registration
  // ---------------------------------------------------------------------------

  Future<bool> login({
    required String phone,
    required String password,
    required bool rememberMe,
  }) async {
    final cleanPhone = P1Formatters.toWesternDigits(phone).trim();
    if (cleanPhone.isEmpty || password.isEmpty) {
      _authErrorAr = 'أدخل رقم الموبايل وكلمة المرور أولًا';
      _safeNotify();
      return false;
    }

    _isAuthBusy = true;
    _authErrorAr = null;
    _safeNotify();

    try {
      final session = await authGateway.login(
        phone: cleanPhone,
        password: password,
        expectedRoles: const <UserRole>[UserRole.courier],
      );
      if (session.user.role != UserRole.courier) {
        _isAuthBusy = false;
        _authErrorAr =
            'هذا الحساب مسجل بدور (${session.user.role.labelAr}) وليس مندوب دليفري';
        _safeNotify();
        return false;
      }

      await config.saveSession(session, persist: rememberMe);
      _currentLat = session.user.lat;
      _currentLng = session.user.lng;
      _currentTabIndex = 0;
      _workspaceBootstrapped = true;
      _isAuthBusy = false;
      _configurePolling();
      _safeNotify();

      await refreshWorkspace(silent: true);
      return true;
    } on ApiException catch (e) {
      _isAuthBusy = false;
      _authErrorAr = e.messageAr;
      _safeNotify();
      return false;
    } catch (e) {
      _isAuthBusy = false;
      _authErrorAr = 'تعذر تسجيل الدخول: $e';
      _safeNotify();
      return false;
    }
  }

  Future<bool> registerCourier({
    required String name,
    required String phone,
    required String password,
    required bool rememberMe,
  }) async {
    final cleanName = name.trim();
    final cleanPhone = P1Formatters.toWesternDigits(phone).trim();

    if (cleanName.length < 3) {
      _authErrorAr = 'أدخل الاسم الكامل للمندوب (3 أحرف على الأقل)';
      _safeNotify();
      return false;
    }
    if (!RegExp(r'^01[0125]\d{8}$').hasMatch(cleanPhone)) {
      _authErrorAr =
          'أدخل رقم موبايل مصري صحيح مكون من 11 رقمًا (مثال: 01012345678)';
      _safeNotify();
      return false;
    }
    if (password.length < 6) {
      _authErrorAr = 'كلمة المرور يجب ألا تقل عن 6 أحرف أو أرقام';
      _safeNotify();
      return false;
    }

    _isAuthBusy = true;
    _authErrorAr = null;
    _safeNotify();

    try {
      final session = await authGateway.register(
        name: cleanName,
        phone: cleanPhone,
        password: password,
        role: UserRole.courier,
      );
      await config.saveSession(session, persist: rememberMe);
      _currentLat = session.user.lat;
      _currentLng = session.user.lng;
      _currentTabIndex = 0;
      _workspaceBootstrapped = true;
      _isAuthBusy = false;
      _configurePolling();
      _safeNotify();

      await refreshWorkspace(silent: true);
      return true;
    } on ApiException catch (e) {
      _isAuthBusy = false;
      _authErrorAr = e.messageAr;
      _safeNotify();
      return false;
    } catch (e) {
      _isAuthBusy = false;
      _authErrorAr = 'تعذر إنشاء حساب المندوب: $e';
      _safeNotify();
      return false;
    }
  }

  Future<void> logout() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    _workspaceBootstrapped = false;
    _currentTabIndex = 0;
    _readyOrders = const <OrderModel>[];
    _myOrders = const <OrderModel>[];
    _lastDeliveredOrder = null;
    _cashSummary = null;
    _operationErrorAr = null;
    _pinErrorAr = null;
    _settlementErrorAr = null;
    _settlementSuccessAr = null;
    _otpDemoHint = null;
    await config.clearSession();
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // 2. Duty Presence (Online/Offline) & Optional GPS Lookup
  // ---------------------------------------------------------------------------

  Future<void> toggleOnlinePresence(bool nextOnline) async {
    if (_isPresenceBusy) return;
    _isPresenceBusy = true;
    _operationErrorAr = null;
    _safeNotify();

    try {
      final updatedUser = await courierGateway.updatePresence(
        isOnline: nextOnline,
        lat: _currentLat,
        lng: _currentLng,
      );
      await config.updateUser(updatedUser);
      logger.info(
        DiagCategory.order,
        'تحديث حالة استعداد المندوب',
        nextOnline ? 'جاهز لاستقبال الطلبات' : 'متوقف مؤقتًا',
      );
      if (nextOnline) {
        final ready = await courierGateway.listReadyOrders(
          lat: _currentLat,
          lng: _currentLng,
        );
        _readyOrders = ready.map(_sanitizeCourierOrder).toList();
      }
    } on ApiException catch (e) {
      _operationErrorAr = e.messageAr;
    } catch (e) {
      _operationErrorAr = 'تعذر تحديث حالة الاستعداد: $e';
    } finally {
      _isPresenceBusy = false;
      _safeNotify();
    }
  }

  Future<void> refreshGpsAndOrders() async {
    if (_isGpsBusy) return;
    _isGpsBusy = true;
    _operationErrorAr = null;
    _safeNotify();

    try {
      final gps = await locationProvider.resolveCurrentLocation();
      _gpsStatusAr = gps.statusAr;
      if (gps.acquired && gps.lat != null && gps.lng != null) {
        _currentLat = gps.lat;
        _currentLng = gps.lng;
        logger.info(
          DiagCategory.routing,
          'تحديث إحداثيات GPS للمندوب',
          gps.statusAr,
        );
        try {
          final updatedUser = await courierGateway.updatePresence(
            isOnline: isOnline,
            lat: _currentLat,
            lng: _currentLng,
          );
          await config.updateUser(updatedUser);
        } catch (_) {
          // Non-fatal if presence update fails while refreshing ready list
        }
      } else {
        logger.info(
          DiagCategory.routing,
          'تشغيل بدون GPS حي',
          gps.statusAr,
        );
      }

      await refreshOrdersOnly(silent: true);
    } finally {
      _isGpsBusy = false;
      _safeNotify();
    }
  }

  // ---------------------------------------------------------------------------
  // 3. Orders Workspace, Single-Active-Order Pickup & 4-Digit PIN Delivery
  // ---------------------------------------------------------------------------

  Future<void> refreshWorkspace({bool silent = false}) async {
    if (!config.isLoggedIn) return;
    if (!silent) {
      _isLoadingOrders = true;
      _operationErrorAr = null;
      _safeNotify();
    }

    try {
      final results = await Future.wait<Object>(<Future<Object>>[
        courierGateway.listReadyOrders(lat: _currentLat, lng: _currentLng),
        courierGateway.listMyCourierOrders(),
        courierGateway.fetchCashSummary(),
      ]);

      final ready = results[0] as List<OrderModel>;
      final mine = results[1] as List<OrderModel>;
      final cash = results[2] as CourierCashSummaryModel;

      _readyOrders = ready.map(_sanitizeCourierOrder).toList();
      _myOrders = mine.map(_sanitizeCourierOrder).toList();
      _cashSummary = cash;
    } on ApiException catch (e) {
      if (!silent) {
        _operationErrorAr = e.messageAr;
      }
    } catch (e) {
      if (!silent) {
        _operationErrorAr = 'تعذر تحديث بيانات الطلبات: $e';
      }
    } finally {
      _isLoadingOrders = false;
      _safeNotify();
    }
  }

  Future<void> refreshOrdersOnly({bool silent = false}) async {
    if (!config.isLoggedIn) return;
    if (!silent) {
      _isLoadingOrders = true;
      _operationErrorAr = null;
      _safeNotify();
    }
    try {
      final results = await Future.wait<List<OrderModel>>(<Future<List<OrderModel>>>[
        courierGateway.listReadyOrders(lat: _currentLat, lng: _currentLng),
        courierGateway.listMyCourierOrders(),
      ]);
      _readyOrders = results[0].map(_sanitizeCourierOrder).toList();
      _myOrders = results[1].map(_sanitizeCourierOrder).toList();
    } on ApiException catch (e) {
      if (!silent) {
        _operationErrorAr = e.messageAr;
      }
    } catch (e) {
      if (!silent) {
        _operationErrorAr = 'تعذر تحديث الطلبات الجاهزة: $e';
      }
    } finally {
      _isLoadingOrders = false;
      _safeNotify();
    }
  }

  /// Picks up a ready order with STRICT single-active-order enforcement.
  Future<bool> pickupOrder(
    String orderId, {
    bool jumpToActiveTab = true,
  }) async {
    _operationErrorAr = null;

    if (hasActiveOrder) {
      final currentNo = activeOrder!.orderNumber;
      _operationErrorAr = P1Formatters.toWesternDigits(
        'لديك طلب نشط حاليًا ($currentNo) — سلّمه أولًا لاستلام طلب جديد',
      );
      logger.warn(
        DiagCategory.order,
        'رفض استلام طلب ثانٍ',
        _operationErrorAr!,
      );
      _safeNotify();
      return false;
    }

    if (!isOnline) {
      _operationErrorAr = 'فعّل استقبال الطلبات أولًا لاستلام هذا الطلب';
      _safeNotify();
      return false;
    }

    if (_pickingUpOrderId != null) return false;
    _pickingUpOrderId = orderId;
    _safeNotify();

    try {
      final pickedRaw = await courierGateway.pickupOrder(orderId);
      final picked = _sanitizeCourierOrder(pickedRaw);

      _readyOrders = _readyOrders.where((o) => o.id != orderId).toList();
      final otherMine = _myOrders.where((o) => o.id != picked.id).toList();
      _myOrders = <OrderModel>[picked, ...otherMine];

      if (jumpToActiveTab) {
        _currentTabIndex = 1;
      }
      _pickingUpOrderId = null;
      logger.info(
        DiagCategory.order,
        'استلام طلب للتوصيل',
        'الطلب ${picked.orderNumber} من ${picked.branchNameAr}',
      );
      _safeNotify();
      return true;
    } on ApiException catch (e) {
      _pickingUpOrderId = null;
      _operationErrorAr = e.messageAr;
      _safeNotify();
      return false;
    } catch (e) {
      _pickingUpOrderId = null;
      _operationErrorAr = 'تعذر استلام الطلب: $e';
      _safeNotify();
      return false;
    }
  }

  /// Confirms customer delivery using the 4-digit PIN given verbally at the door.
  /// Immediately marks the order `delivered` and masks/redacts the customer's phone number.
  Future<bool> confirmDeliveryWithPin(String rawPin) async {
    final pin = P1Formatters.toWesternDigits(rawPin).trim();
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      _pinErrorAr = 'أدخل كود التأكيد المكون من 4 أرقام صحيحة';
      _safeNotify();
      return false;
    }

    final current = activeOrder;
    if (current == null) {
      _pinErrorAr = 'لا يوجد طلب نشط حاليًا لتأكيد تسليمه';
      _safeNotify();
      return false;
    }

    if (_isDeliveringPin) return false;
    _isDeliveringPin = true;
    _pinErrorAr = null;
    _safeNotify();

    try {
      final deliveredRaw = await courierGateway.deliverOrderWithPin(
        orderId: current.id,
        pin: pin,
      );
      final delivered = _sanitizeCourierOrder(deliveredRaw);

      _myOrders = _myOrders
          .map((o) => o.id == current.id ? delivered : o)
          .toList();
      if (!_myOrders.any((o) => o.id == delivered.id)) {
        _myOrders = <OrderModel>[delivered, ..._myOrders];
      }
      _lastDeliveredOrder = delivered;
      _isDeliveringPin = false;

      logger.info(
        DiagCategory.security,
        'تأكيد تسليم الطلب وإخفاء هاتف العميل',
        'تم تسليم ${delivered.orderNumber} وتحصيل ${P1Formatters.formatMoneyFullPiasters(delivered.totalPiasters)}',
      );
      _safeNotify();

      // Refresh cash ledger and ready orders right after delivery
      try {
        final results = await Future.wait<Object>(<Future<Object>>[
          courierGateway.fetchCashSummary(),
          courierGateway.listReadyOrders(lat: _currentLat, lng: _currentLng),
        ]);
        _cashSummary = results[0] as CourierCashSummaryModel;
        _readyOrders = (results[1] as List<OrderModel>)
            .map(_sanitizeCourierOrder)
            .toList();
        _safeNotify();
      } catch (_) {
        // Primary delivery state is already updated cleanly
      }
      return true;
    } on ApiException catch (e) {
      _isDeliveringPin = false;
      _pinErrorAr = e.messageAr;
      logger.warn(
        DiagCategory.security,
        'فشل التحقق من كود التسليم (${current.orderNumber})',
        e.messageAr,
      );
      _safeNotify();
      return false;
    } catch (e) {
      _isDeliveringPin = false;
      _pinErrorAr = 'تعذر تأكيد التسليم: $e';
      _safeNotify();
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // 4. Daily Cash Summary & End-of-Day Settlement
  // ---------------------------------------------------------------------------

  Future<void> refreshCashSummary() async {
    if (!config.isLoggedIn || _isCashBusy) return;
    _isCashBusy = true;
    _settlementErrorAr = null;
    _safeNotify();

    try {
      _cashSummary = await courierGateway.fetchCashSummary();
    } on ApiException catch (e) {
      _settlementErrorAr = e.messageAr;
    } catch (e) {
      _settlementErrorAr = 'تعذر تحميل ملخص النقدية: $e';
    } finally {
      _isCashBusy = false;
      _safeNotify();
    }
  }

  Future<bool> submitEndOfDaySettlement({String notes = ''}) async {
    final unsettledCount = _cashSummary?.unsettledOrdersCount ?? 0;
    if (unsettledCount <= 0) {
      _settlementErrorAr = 'لا توجد مبالغ نقدية معلقة للتسوية حاليًا';
      _settlementSuccessAr = null;
      _safeNotify();
      return false;
    }

    if (_isSettling) return false;
    _isSettling = true;
    _settlementErrorAr = null;
    _settlementSuccessAr = null;
    _safeNotify();

    try {
      final updated = await courierGateway.submitSettlement(
        notes: notes.trim(),
      );
      _cashSummary = updated;
      _isSettling = false;
      _settlementSuccessAr =
          'تم تسجيل تسوية نهاية اليوم وتصفير النقدية المعلقة بنجاح';
      logger.info(
        DiagCategory.order,
        'تسجيل تسوية نقدية للمندوب',
        'تمت تسوية العهدة النقدية بنجاح',
      );
      _safeNotify();
      return true;
    } on ApiException catch (e) {
      _isSettling = false;
      _settlementErrorAr = e.messageAr;
      _safeNotify();
      return false;
    } catch (e) {
      _isSettling = false;
      _settlementErrorAr = 'تعذر تسجيل التسوية: $e';
      _safeNotify();
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // 5. 6-Digit Identity OTP Verification
  // ---------------------------------------------------------------------------

  Future<OtpChallengeResponse?> requestIdentityOtp() async {
    final user = currentUser;
    if (user == null) return null;
    try {
      final res = await authGateway.requestOtp(
        phone: user.phone,
        purpose: 'identity_verify',
      );
      _otpDemoHint = res.demoCode;
      _safeNotify();
      return res;
    } on ApiException catch (e) {
      _operationErrorAr = e.messageAr;
      _safeNotify();
      return null;
    }
  }

  Future<OtpVerifyResult> verifyIdentityOtp(String code) async {
    final user = currentUser;
    if (user == null) {
      return const OtpVerifyResult(
        verified: false,
        message: 'يرجى تسجيل الدخول أولًا',
        attemptsLeft: 0,
        lockedUntil: 0,
      );
    }

    final cleanCode = P1Formatters.toWesternDigits(code).trim();
    final result = await authGateway.verifyOtp(
      phone: user.phone,
      code: cleanCode,
      purpose: 'identity_verify',
    );

    if (result.verified) {
      try {
        final refreshed = await authGateway.fetchMe();
        await config.updateUser(
          refreshed.verifiedIdentity
              ? refreshed
              : UserModel(
                  id: refreshed.id,
                  name: refreshed.name,
                  phone: refreshed.phone,
                  role: refreshed.role,
                  branchId: refreshed.branchId,
                  isOnline: refreshed.isOnline,
                  lat: refreshed.lat,
                  lng: refreshed.lng,
                  verifiedIdentity: true,
                ),
        );
      } catch (_) {
        await config.updateUser(
          UserModel(
            id: user.id,
            name: user.name,
            phone: user.phone,
            role: user.role,
            branchId: user.branchId,
            isOnline: user.isOnline,
            lat: user.lat,
            lng: user.lng,
            verifiedIdentity: true,
          ),
        );
      }
      _safeNotify();
    }
    return result;
  }
}
