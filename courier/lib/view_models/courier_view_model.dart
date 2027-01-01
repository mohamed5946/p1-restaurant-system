import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:p1_shared/p1_shared.dart';
import '../services/courier_location_service.dart';

/// SOLID Single Responsibility & Dependency Inversion:
/// Coordinates Courier state via injected [AuthGateway], [CourierOperationsGateway],
/// optional [RealtimeEventsGateway], [ServerConfigController], [DiagnosticsLogger],
/// and [CourierLocationProvider] — zero direct HTTP.
class CourierViewModel extends ChangeNotifier with WidgetsBindingObserver {
  final ServerConfigController config;
  final AuthGateway authGateway;
  final CourierOperationsGateway courierGateway;
  final RealtimeEventsGateway? eventsGateway;
  final DiagnosticsLogger logger;
  final CourierLocationProvider locationProvider;
  final Duration? autoPollInterval;

  /// Continuous loud ringer while an eligible order is ready for pickup.
  final OrderAlertRinger orderAlertRinger;

  int _currentTabIndex = 0;
  bool _workspaceBootstrapped = false;
  bool _appInForeground = true;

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

  // 4-digit PIN confirmation & failed-delivery state
  bool _isDeliveringPin = false;
  bool _isReportingFailure = false;
  String? _pinErrorAr;
  GeofenceRejection? _geofenceRejection;

  // Cash summary & settlement state
  bool _isCashBusy = false;
  bool _isSettling = false;
  String? _settlementErrorAr;
  String? _settlementSuccessAr;
  CourierCashSummaryModel? _cashSummary;

  bool _disposed = false;

  /// Live WebSocket sync replacing the old polling timer.
  /// [autoPollInterval] is retained only as an enable/disable switch for
  /// call-site compatibility (null = realtime off, used by tests).
  RealtimeSyncController? _realtime;
  late final PushTokenRegistrar pushRegistrar = PushTokenRegistrar(
    gateway: eventsGateway,
    logger: logger,
  );
  // Registration branches (loaded before login for the sign-up form).
  List<BranchModel> _registrationBranches = const <BranchModel>[];
  bool _isLoadingRegistrationBranches = false;
  String? _registrationBranchesErrorAr;

  RealtimeConnectionState get realtimeState =>
      _realtime?.state ?? RealtimeConnectionState.disconnected;
  List<BranchModel> get registrationBranches => _registrationBranches;
  bool get isLoadingRegistrationBranches =>
      _isLoadingRegistrationBranches;
  String? get registrationBranchesErrorAr => _registrationBranchesErrorAr;

  CourierViewModel({
    required this.config,
    required this.authGateway,
    required this.courierGateway,
    this.eventsGateway,
    required this.logger,
    CourierLocationProvider? locationProvider,
    OrderAlertRinger? orderAlertRinger,
    this.autoPollInterval,
  })  : locationProvider =
            locationProvider ?? const GeolocatorCourierLocationProvider(),
        orderAlertRinger =
            orderAlertRinger ?? OrderAlertRinger(NativeOrderAlertPlayer()) {
    _syncCoordinatesFromUser();
    config.addListener(_handleConfigChanged);
    WidgetsBinding.instance.addObserver(this);
    if (config.isLoggedIn) {
      _configureRealtimeSync();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_appInForeground == active) return;
    _appInForeground = active;
    if (active && config.isLoggedIn) {
      unawaited(_realtime?.refreshNow() ?? Future<void>.value());
      unawaited(refreshWorkspace(silent: true));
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

  /// Returns the courier's single active order:
  /// EITHER `outForDelivery` OR `returningToBranch` (courier remains locked on the
  /// order until the branch confirms receipt of the returned order!).
  OrderModel? get activeOrder {
    for (final order in _myOrders) {
      if (order.status == OrderStatus.outForDelivery ||
          order.status == OrderStatus.returningToBranch) {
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
  bool get isReportingFailure => _isReportingFailure;
  String? get pinErrorAr => _pinErrorAr;
  GeofenceRejection? get geofenceRejection => _geofenceRejection;

  bool get isCashBusy => _isCashBusy;
  bool get isSettling => _isSettling;
  String? get settlementErrorAr => _settlementErrorAr;
  String? get settlementSuccessAr => _settlementSuccessAr;
  CourierCashSummaryModel? get cashSummary => _cashSummary;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
    _syncReadyAlert();
  }

  bool get isOrderAlertRinging => orderAlertRinger.isRinging;

  /// Rings while an eligible ready order exists; stops immediately on
  /// claim (by anyone), cancel/return, going offline, becoming busy,
  /// logout, or dispose. Deduped by [OrderAlertRinger] — one stream.
  void _syncReadyAlert() {
    final ids = config.isLoggedIn
        ? eligibleReadyOrderIds(
            readyOrders: _readyOrders,
            isOnline: isOnline,
            hasActiveOrder: hasActiveOrder,
            courierId: currentUser?.id,
            courierBranchId: currentUser?.branchId,
          )
        : const <String>{};
    unawaited(orderAlertRinger.sync(
      activeIds: ids,
      titleAr: ids.length > 1
          ? 'قدورة — ${ids.length} طلبات جاهزة للاستلام'
          : 'قدورة — طلب جاهز للاستلام',
      bodyAr: 'افتح التطبيق واستلم الطلب من الفرع',
    ));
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
      unawaited(_realtime?.stop() ?? Future<void>.value());
      _workspaceBootstrapped = false;
    } else {
      _syncCoordinatesFromUser();
      _configureRealtimeSync();
    }
    _safeNotify();
  }

  void _configureRealtimeSync() {
    if (autoPollInterval == null || !config.isLoggedIn || eventsGateway == null) {
      return;
    }
    _realtime ??= RealtimeSyncController(
      config: config,
      eventsGateway: eventsGateway,
      logger: logger,
      onEvents: _onRealtimeEvents,
    )..addListener(_safeNotify);
    unawaited(_realtime!.start());
    unawaited(QadoraLocalAlerts.requestPermission());
  }

  Future<void> _onRealtimeEvents(
    List<RealtimeEventModel> events, {
    required bool isCatchUp,
  }) async {
    await refreshWorkspace(silent: true);
    if (!_appInForeground) return;
    final isReadyOrAssigned = events.any(
      (e) =>
          e.eventType == 'order.ready' ||
          e.eventType.contains('assigned') ||
          e.eventType.contains('ready'),
    );
    final locationUpdated = events.any(
      (e) =>
          e.eventType.contains('location') &&
          (e.eventType.contains('updated') ||
              e.eventType.contains('approved') ||
              e.eventType.contains('changed')),
    );
    final latest = events.last;
    await QadoraLocalAlerts.showUrgent(
      titleAr: locationUpdated
          ? 'قدورة — تم تحديث موقع التسليم، راجع الدبوس والعنوان الجديد'
          : (latest.titleAr.isEmpty
              ? (isReadyOrAssigned
                  ? 'قدورة — طلب جاهز للاستلام'
                  : 'قدورة — تحديث طلب')
              : latest.titleAr),
      bodyAr: latest.bodyAr,
      soundKey: isReadyOrAssigned ? 'urgent_order' : latest.soundKey,
      orderId: latest.orderId,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(orderAlertRinger.stop());
    unawaited(_realtime?.stop() ?? Future<void>.value());
    WidgetsBinding.instance.removeObserver(this);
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
    if (_pinErrorAr != null || _geofenceRejection != null) {
      _pinErrorAr = null;
      _geofenceRejection = null;
      _safeNotify();
    }
  }

  /// Ensures workspace data is loaded once when entering the authenticated shell.
  Future<void> ensureWorkspaceLoaded() async {
    if (_workspaceBootstrapped || !config.isLoggedIn) return;
    _workspaceBootstrapped = true;
    await _loadCachedWorkspace();
    _safeNotify();
    await refreshWorkspace(silent: false);
    _configureRealtimeSync();
  }

  Future<void> _loadCachedWorkspace() async {
    final gw = courierGateway;
    if (gw is! RemoteCourierGateway) return;
    try {
      final results = await Future.wait<Object?>(<Future<Object?>>[
        gw.loadCachedReadyOrders(),
        gw.loadCachedMyOrders(),
        gw.loadCachedCashSummary(),
      ]);
      final ready = results[0] as List<OrderModel>?;
      final mine = results[1] as List<OrderModel>?;
      final cash = results[2] as CourierCashSummaryModel?;
      if (isOnline && ready != null && ready.isNotEmpty) {
        _readyOrders = ready.map(_sanitizeCourierOrder).toList();
      }
      if (mine != null && mine.isNotEmpty) {
        _myOrders = mine.map(_sanitizeCourierOrder).toList();
      }
      if (cash != null) _cashSummary = cash;
    } catch (_) {}
  }

  /// Enforces strict privacy guarantee:
  /// - `deliveryPin` is ALWAYS null for couriers
  /// - `customerPhone` is ONLY visible during `outForDelivery` (redacted before pickup on `ready`
  ///   AND after `delivered`, `returningToBranch`, `returnedToBranch`, or `cancelled`).
  OrderModel _sanitizeCourierOrder(OrderModel raw) {
    final shouldRedact =
        raw.status != OrderStatus.outForDelivery || raw.customerPhoneRedacted;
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
      deliveryLandmark: raw.deliveryLandmark,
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
      cancelledAt: raw.cancelledAt,
      cancelReason: raw.cancelReason,
      failedAt: raw.failedAt,
      failureReason: raw.failureReason,
      failureNote: raw.failureNote,
      returnedConfirmedAt: raw.returnedConfirmedAt,
      returnedConfirmedBy: raw.returnedConfirmedBy,
      items: raw.items,
      auditLogs: raw.auditLogs,
      receipt: raw.receipt,
      pendingLocationChange: raw.pendingLocationChange,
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
      _configureRealtimeSync();
      _safeNotify();

      await refreshWorkspace(silent: true);
      return true;
    } on ApiException catch (e) {
      _isAuthBusy = false;
      _authErrorAr = e.messageAr;
      _safeNotify();
      return false;
    } catch (_) {
      _isAuthBusy = false;
      _authErrorAr = 'تعذر الاتصال بالخدمة حاليًا، حاول مرة أخرى';
      _safeNotify();
      return false;
    }
  }

  /// Branches the courier can register under. Loaded from the public
  /// branches list; the chosen branch must match the branch whose manager
  /// gave the courier the current 4-digit registration code.
  Future<void> loadRegistrationBranches() async {
    if (_isLoadingRegistrationBranches) return;
    _isLoadingRegistrationBranches = true;
    _registrationBranchesErrorAr = null;
    _safeNotify();
    try {
      _registrationBranches = await authGateway.listRegistrationBranches();
    } on ApiException catch (e) {
      _registrationBranchesErrorAr = e.messageAr;
    } catch (_) {
      _registrationBranchesErrorAr =
          'تعذر تحميل قائمة الفروع حاليًا — تحقق من الاتصال وحاول تاني';
    } finally {
      _isLoadingRegistrationBranches = false;
      _safeNotify();
    }
  }

  Future<bool> registerCourier({
    required String name,
    required String phone,
    required String password,
    required bool rememberMe,
    required String? branchId,
    required String courierRegistrationCode,
  }) async {
    final cleanName = name.trim();
    final cleanPhone = P1Formatters.toWesternDigits(phone).trim();
    final cleanCode =
        normalizeCourierRegistrationCode(courierRegistrationCode);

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
    if (branchId == null || branchId.trim().isEmpty) {
      _authErrorAr = 'اختر الفرع اللي هتشتغل معاه الأول';
      _safeNotify();
      return false;
    }
    if (!isValidCourierRegistrationCode(cleanCode)) {
      _authErrorAr =
          'كود تسجيل الدليفري لازم يكون 4 أرقام — اطلب الكود الحالي من مسؤول الفرع في المطعم';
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
        branchId: branchId.trim(),
        courierRegistrationCode: cleanCode,
      );
      await config.saveSession(session, persist: rememberMe);
      _currentLat = session.user.lat;
      _currentLng = session.user.lng;
      _currentTabIndex = 0;
      _workspaceBootstrapped = true;
      _isAuthBusy = false;
      _configureRealtimeSync();
      _safeNotify();

      await refreshWorkspace(silent: true);
      return true;
    } on ApiException catch (e) {
      _isAuthBusy = false;
      // Wrong/expired code: clear Arabic message, form data stays put so
      // the courier only retypes the fresh code from the branch manager.
      _authErrorAr = courierRegistrationErrorAr(e.code, e.messageAr);
      _safeNotify();
      return false;
    } catch (_) {
      _isAuthBusy = false;
      _authErrorAr = 'تعذر إنشاء حساب المندوب حاليًا، حاول مرة أخرى';
      _safeNotify();
      return false;
    }
  }

  Future<void> logout() async {
    await orderAlertRinger.stop();
    await pushRegistrar.unregisterOnLogout();
    await _realtime?.stop(resetCursor: true);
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
      } else {
        // Offline couriers do NOT receive ready orders
        _readyOrders = const <OrderModel>[];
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
        } catch (_) {}
      } else {
        logger.info(DiagCategory.routing, 'تشغيل بدون GPS حي', gps.statusAr);
      }

      await refreshOrdersOnly(silent: true);
    } finally {
      _isGpsBusy = false;
      _safeNotify();
    }
  }

  // ---------------------------------------------------------------------------
  // 3. Orders Workspace, Single-Active-Order Pickup, 4-Digit PIN & Failed Return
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
        isOnline
            ? courierGateway.listReadyOrders(
                lat: _currentLat,
                lng: _currentLng,
              )
            : Future<List<OrderModel>>.value(const <OrderModel>[]),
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
      final results = await Future.wait<List<OrderModel>>(
        <Future<List<OrderModel>>>[
          isOnline
              ? courierGateway.listReadyOrders(
                  lat: _currentLat,
                  lng: _currentLng,
                )
              : Future<List<OrderModel>>.value(const <OrderModel>[]),
          courierGateway.listMyCourierOrders(),
        ],
      );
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

  /// Picks up a ready order with STRICT single-active-order enforcement
  /// across both `out_for_delivery` and `returning_to_branch`.
  Future<bool> pickupOrder(
    String orderId, {
    bool jumpToActiveTab = true,
  }) async {
    _operationErrorAr = null;

    if (hasActiveOrder) {
      final active = activeOrder!;
      _operationErrorAr = active.status == OrderStatus.returningToBranch
          ? P1Formatters.toWesternDigits(
              'لديك طلب مرتجع (${active.orderNumber}) — سلّم المرتجع للفرع ويؤكد استلامه أولًا لتحرير حسابك',
            )
          : P1Formatters.toWesternDigits(
              'لديك طلب نشط حاليًا (${active.orderNumber}) — سلّمه أولًا لاستلام طلب جديد',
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
  /// Immediately marks the order `delivered` and redacts the customer's phone number.
  Future<bool> confirmDeliveryWithPin(String rawPin) async {
    final pin = P1Formatters.toWesternDigits(rawPin).trim();
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      _pinErrorAr = 'أدخل كود التأكيد المكون من 4 أرقام صحيحة';
      _safeNotify();
      return false;
    }

    final current = activeOrder;
    if (current == null || current.status != OrderStatus.outForDelivery) {
      _pinErrorAr = 'لا يوجد طلب قيد التوصيل حاليًا لتأكيد تسليمه';
      _safeNotify();
      return false;
    }

    if (_isDeliveringPin) return false;
    _isDeliveringPin = true;
    _pinErrorAr = null;
    _geofenceRejection = null;
    _safeNotify();

    try {
      // Fresh GPS fix for the server geofence check; fall back to the last
      // known coordinates when a fix is unavailable right now.
      final gps = await locationProvider.resolveCurrentLocation();
      final lat = gps.acquired ? gps.lat : _currentLat;
      final lng = gps.acquired ? gps.lng : _currentLng;
      if (lat != null) _currentLat = lat;
      if (lng != null) _currentLng = lng;
      final deliveredRaw = await courierGateway.deliverOrderWithPin(
        orderId: current.id,
        pin: pin,
        lat: lat,
        lng: lng,
        accuracyMeters: gps.acquired ? gps.accuracyMeters : null,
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

      try {
        final results = await Future.wait<Object>(<Future<Object>>[
          courierGateway.fetchCashSummary(),
          isOnline
              ? courierGateway.listReadyOrders(
                  lat: _currentLat,
                  lng: _currentLng,
                )
              : Future<List<OrderModel>>.value(const <OrderModel>[]),
        ]);
        _cashSummary = results[0] as CourierCashSummaryModel;
        _readyOrders = (results[1] as List<OrderModel>)
            .map(_sanitizeCourierOrder)
            .toList();
        _safeNotify();
      } catch (_) {}
      return true;
    } on ApiException catch (e) {
      _isDeliveringPin = false;
      if (isGeofenceErrorCode(e.code)) {
        _geofenceRejection = GeofenceRejection.fromDetails(
          e.details,
          serverMessageAr: e.messageAr,
        );
        _pinErrorAr = _geofenceRejection!.guidanceAr;
      } else {
        _pinErrorAr = e.messageAr;
      }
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

  /// Reports a failed delivery with a mandatory reason:
  /// - Transitions order to `returning_to_branch`
  /// - Immediately redacts `customerPhone`
  /// - Keeps courier LOCKED on this order (`hasActiveOrder == true`) until branch confirms receipt
  /// - Adds ZERO cash to courier COD custody!
  Future<bool> reportFailedDelivery({
    required String reason,
    String note = '',
  }) async {
    final cleanReason = reason.trim();
    if (cleanReason.length < 3) {
      _operationErrorAr = 'اختر سبب فشل التسليم بشكل إلزامي قبل إرجاع الطلب';
      _safeNotify();
      return false;
    }

    final current = activeOrder;
    if (current == null || current.status != OrderStatus.outForDelivery) {
      _operationErrorAr = 'لا يوجد طلب خارج للتوصيل حاليًا';
      _safeNotify();
      return false;
    }

    if (_isReportingFailure) return false;
    _isReportingFailure = true;
    _operationErrorAr = null;
    _pinErrorAr = null;
    _safeNotify();

    try {
      final returningRaw = await courierGateway.reportDeliveryFailed(
        orderId: current.id,
        reason: cleanReason,
        note: note.trim(),
      );
      final returningOrder = _sanitizeCourierOrder(returningRaw);

      _myOrders = _myOrders
          .map((o) => o.id == current.id ? returningOrder : o)
          .toList();
      _isReportingFailure = false;

      logger.warn(
        DiagCategory.order,
        'تسجيل فشل توصيل وإرجاع للفرع (${returningOrder.orderNumber})',
        'السبب: $cleanReason — المندوب مقفول على الطلب حتى تأكيد الفرع',
      );
      _safeNotify();
      return true;
    } on ApiException catch (e) {
      _isReportingFailure = false;
      _operationErrorAr = e.messageAr;
      _safeNotify();
      return false;
    } catch (e) {
      _isReportingFailure = false;
      _operationErrorAr = 'تعذر تسجيل إرجاع الطلب: $e';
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
}
