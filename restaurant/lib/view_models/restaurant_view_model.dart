import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:p1_shared/p1_shared.dart';
import '../printer/receipt_printer_gateway.dart';
import '../services/product_image_service.dart';

/// Central SOLID ViewModel for Qadora Branch Staff, Kitchen Tablet, and Owner Admin.
/// Zero direct HTTP calls — communicates exclusively via injected Gateways, Spooler, and Image Service.
class RestaurantViewModel extends ChangeNotifier {
  final ServerConfigController serverConfig;
  final AuthGateway authGateway;
  final BranchOperationsGateway branchGateway;
  final OwnerAdminGateway ownerGateway;
  final CourierRegistrationCodeGateway? courierCodeGateway;
  final RealtimeEventsGateway? eventsGateway;
  final ReceiptSpoolerController spooler;
  final ProductImageService imageService;
  final DiagnosticsLogger logger;
  final bool enableAutoPolling;
  final Duration pollingInterval;

  /// Continuous loud ringer while >=1 order awaits branch acceptance
  /// (10-minute approval window). Injectable for tests.
  final OrderAlertRinger orderAlertRinger;
  Timer? _approvalExpiryTimer;

  bool _disposed = false;

  /// Live WebSocket sync replacing the old 6-second polling timer.
  RealtimeSyncController? _realtime;
  late final PushTokenRegistrar pushRegistrar = PushTokenRegistrar(
    gateway: eventsGateway,
    logger: logger,
  );
  OtpChallengeResponse? _lastOtpChallenge;

  RealtimeConnectionState get realtimeState =>
      _realtime?.state ?? RealtimeConnectionState.disconnected;
  OtpChallengeResponse? get lastOtpChallenge => _lastOtpChallenge;

  bool _isLoggingIn = false;
  bool _rememberMe = true;
  String? _authErrorAr;

  int _currentTabIndex = 0;
  bool _isRefreshing = false;
  bool _isLoadingMenu = false;
  bool _isUploadingImage = false;
  bool _isSavingProduct = false;
  bool _isSavingBranchSettings = false;
  bool _requiresOtpPrompt = false;
  String? _bannerErrorAr;
  String? _bannerSuccessAr;
  PrintJobRecord? _latestAcceptedPrintBanner;

  List<BranchModel> _branches = const <BranchModel>[];
  String? _selectedOrderBranchScope;
  String? _selectedManageBranchId;

  List<OrderModel> _orders = const <OrderModel>[];
  OrderStatus? _statusFilter;
  String? _selectedOrderId;
  final Set<String> _busyOrderIds = <String>{};

  BranchMenuBundle? _menuBundle;
  List<CategoryModel> _adminCategories = const <CategoryModel>[];
  List<MenuItemModel> _adminItems = const <MenuItemModel>[];
  List<UserModel> _staffAccounts = const <UserModel>[];
  String? _selectedCategoryId;
  String _menuSearchQuery = '';
  final Set<String> _busyMenuItemIds = <String>{};

  OwnerDashboardModel? _ownerDashboard;
  bool _ownerIdentityVerified = false;

  // Courier registration code (branch manager's rotating 4-digit code).
  // The value lives only in memory for display — never logged/cached.
  CourierRegistrationCode? _courierRegistrationCode;
  String? _courierCodeBranchId;
  bool _isLoadingCourierCode = false;
  String? _courierCodeErrorAr;
  Timer? _courierCodeExpiryTimer;

  RestaurantViewModel({
    required this.serverConfig,
    required this.authGateway,
    required this.branchGateway,
    required this.ownerGateway,
    this.courierCodeGateway,
    required this.spooler,
    required this.logger,
    this.eventsGateway,
    ProductImageService? imageService,
    OrderAlertRinger? orderAlertRinger,
    this.enableAutoPolling = true,
    this.pollingInterval = const Duration(seconds: 6),
  })  : imageService = imageService ?? DefaultProductImageService(),
        orderAlertRinger = orderAlertRinger ??
            OrderAlertRinger(NativeOrderAlertPlayer(
              windowsWavAssetPath: 'assets/audio/qadora_order_alert.wav',
            )) {
    serverConfig.addListener(_onServerConfigChanged);
  }

  bool get isLoggedIn => serverConfig.isLoggedIn;
  UserModel? get currentUser => serverConfig.currentUser;
  bool get isOwner => currentUser?.role == UserRole.owner;
  bool get isBranchStaff => currentUser?.role == UserRole.branchStaff;

  bool get isLoggingIn => _isLoggingIn;
  bool get rememberMe => _rememberMe;
  String? get authErrorAr => _authErrorAr;

  int get currentTabIndex => _currentTabIndex;
  bool get isRefreshing => _isRefreshing;
  bool get isLoadingMenu => _isLoadingMenu;
  bool get isUploadingImage => _isUploadingImage;
  bool get isSavingProduct => _isSavingProduct;
  bool get isSavingBranchSettings => _isSavingBranchSettings;
  bool get requiresOtpPrompt => _requiresOtpPrompt;
  String? get bannerErrorAr => _bannerErrorAr;
  String? get bannerSuccessAr => _bannerSuccessAr;
  PrintJobRecord? get latestAcceptedPrintBanner => _latestAcceptedPrintBanner;

  List<BranchModel> get branches => _branches;
  List<CategoryModel> get adminCategories =>
      _adminCategories.isNotEmpty
          ? _adminCategories
          : (_menuBundle?.categories ?? const <CategoryModel>[]);
  List<MenuItemModel> get adminItems => _adminItems;
  List<UserModel> get staffAccounts => _staffAccounts;

  String? get selectedOrderBranchScope =>
      isOwner ? _selectedOrderBranchScope : currentUser?.branchId;

  String? get effectiveManageBranchId {
    if (isBranchStaff) {
      final assigned = currentUser?.branchId;
      if (assigned != null && assigned.isNotEmpty) {
        return assigned;
      }
    }
    if (_selectedManageBranchId != null && _selectedManageBranchId!.isNotEmpty) {
      return _selectedManageBranchId;
    }
    if (_branches.isNotEmpty) {
      return _branches.first.id;
    }
    return currentUser?.branchId;
  }

  BranchModel? get activeManageBranch {
    final targetId = effectiveManageBranchId;
    if (targetId == null) {
      return _branches.isNotEmpty ? _branches.first : null;
    }
    for (final b in _branches) {
      if (b.id == targetId) {
        return b;
      }
    }
    return _branches.isNotEmpty ? _branches.first : null;
  }

  List<OrderModel> get orders => _orders;
  OrderStatus? get statusFilter => _statusFilter;
  String? get selectedOrderId => _selectedOrderId;

  List<OrderModel> get unacceptedOrders {
    final pending = _orders
        .where((o) => o.status == OrderStatus.pendingAcceptance)
        .toList();
    pending.sort((a, b) {
      if (a.isOverdue != b.isOverdue) {
        return a.isOverdue ? -1 : 1;
      }
      return a.acceptDeadlineAt.compareTo(b.acceptDeadlineAt);
    });
    return pending;
  }

  List<OrderModel> get returningOrders => _orders
      .where((o) => o.status == OrderStatus.returningToBranch)
      .toList();

  List<OrderModel> get filteredOrders {
    if (_statusFilter == null) {
      return _orders;
    }
    return _orders.where((o) => o.status == _statusFilter).toList();
  }

  OrderModel? get selectedOrder {
    if (_orders.isEmpty) {
      return null;
    }
    if (_selectedOrderId != null) {
      for (final o in _orders) {
        if (o.id == _selectedOrderId) {
          return o;
        }
      }
    }
    final returning = returningOrders;
    if (returning.isNotEmpty) {
      return returning.first;
    }
    final pending = unacceptedOrders;
    if (pending.isNotEmpty) {
      return pending.first;
    }
    return _orders.first;
  }

  BranchMenuBundle? get menuBundle => _menuBundle;
  String? get selectedCategoryId => _selectedCategoryId;
  String get menuSearchQuery => _menuSearchQuery;

  List<MenuItemModel> get filteredMenuItems {
    final bundle = _menuBundle;
    if (bundle == null) {
      return const <MenuItemModel>[];
    }
    final q = _menuSearchQuery.trim().toLowerCase();
    return bundle.items.where((item) {
      if (_selectedCategoryId != null && item.categoryId != _selectedCategoryId) {
        return false;
      }
      if (q.isEmpty) {
        return true;
      }
      return item.nameAr.toLowerCase().contains(q) ||
          item.nameEn.toLowerCase().contains(q) ||
          item.descriptionAr.toLowerCase().contains(q);
    }).toList();
  }

  OwnerDashboardModel? get ownerDashboard => _ownerDashboard;

  bool get canViewCourierRegistrationCode =>
      canRoleViewCourierRegistrationCode(currentUser?.role);
  CourierRegistrationCode? get courierRegistrationCode =>
      _courierRegistrationCode;
  bool get isLoadingCourierCode => _isLoadingCourierCode;
  String? get courierCodeErrorAr => _courierCodeErrorAr;

  /// Branch whose code is shown: owner selection (defaulting to the
  /// managed/first branch); branch staff strictly their own branch.
  String? get courierCodeBranchId => resolveCourierCodeBranchId(
        role: currentUser?.role,
        userBranchId: currentUser?.branchId,
        selectedBranchId: _courierCodeBranchId ?? effectiveManageBranchId,
        branchIds: _branches.map((b) => b.id).toList(),
      );
  bool get ownerIdentityVerified =>
      _ownerIdentityVerified || (currentUser?.isSensitiveSessionActive() == true);

  int get kitchenAlertBadgeCount =>
      unacceptedOrders.length + returningOrders.length;

  int get ownerAlertBadgeCount {
    final dash = _ownerDashboard;
    if (dash == null) {
      return 0;
    }
    return dash.pendingPriceOverrides.length +
        dash.overdueOrders.length +
        dash.returningCount;
  }

  PrintJobRecord? get latestFailedPrintJob {
    for (final j in spooler.jobs) {
      if (j.status == PrintJobStatus.failed) {
        return j;
      }
    }
    return null;
  }

  bool isOrderBusy(String orderId) => _busyOrderIds.contains(orderId);
  bool isMenuItemBusy(String itemId) => _busyMenuItemIds.contains(itemId);


  bool get isOrderAlertRinging => orderAlertRinger.isRinging;

  /// Rings loudly/continuously while any order is pending acceptance;
  /// stops immediately when the last one is accepted/rejected/expired/
  /// cancelled (orders list no longer contains it) or on logout.
  void _syncOrderAlert() {
    final pending = isLoggedIn && (isOwner || isBranchStaff)
        ? unacceptedOrders
        : const <OrderModel>[];
    _approvalExpiryTimer?.cancel();
    _approvalExpiryTimer = null;
    if (pending.isNotEmpty) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final deadlines = pending
          .map((o) => o.acceptDeadlineAt)
          .where((d) => d > nowMs)
          .toList()
        ..sort();
      if (deadlines.isNotEmpty) {
        // At the 10-minute expiry, refresh so an expired order stops
        // the ring even if no realtime event arrived.
        _approvalExpiryTimer = Timer(
          Duration(milliseconds: deadlines.first - nowMs + 500),
          () => unawaited(refreshAll(silent: true)),
        );
      }
    }
    unawaited(orderAlertRinger.sync(
      activeIds: pending.map((o) => o.id).toSet(),
      titleAr: pending.length > 1
          ? 'قدورة — ${pending.length} طلبات بانتظار القبول'
          : 'قدورة — طلب جديد بانتظار القبول',
      bodyAr:
          'اقبل أو ارفض الطلب من التطبيق — مهلة الاعتماد $kBranchApprovalWindowMinutes دقائق من وصول الطلب',
    ));
  }

  Future<void> bootstrap() async {
    // Instant paint from cache (branches/dashboard/orders/menu), then the
    // network refresh replaces it — dashboard never waits on the server.
    await _loadCachedSnapshots();
    _notify();
    if (!isLoggedIn) {
      try {
        _branches = await branchGateway.listBranches();
      } catch (_) {}
      _notify();
      return;
    }
    _syncBranchDefaultsFromUser();
    await refreshAll(silent: false);
    _startPollingIfEnabled();
  }

  Future<void> _loadCachedSnapshots() async {
    try {
      final branchGw = branchGateway;
      if (branchGw is RemoteBranchGateway) {
        final cachedBranches = await branchGw.loadCachedBranches();
        if (cachedBranches != null && cachedBranches.isNotEmpty) {
          _branches = cachedBranches;
        }
        _syncBranchDefaultsFromUser();
        final cachedOrders = await branchGw.loadCachedBranchOrders(
          branchId: selectedOrderBranchScope,
        );
        if (cachedOrders != null && cachedOrders.isNotEmpty) {
          _mergeOrdersPreservingDetail(cachedOrders);
        }
        final manageId = effectiveManageBranchId;
        if (manageId != null) {
          final cachedMenu = await branchGw.loadCachedBranchFullMenu(manageId);
          if (cachedMenu != null) _menuBundle = cachedMenu;
        }
      }
      final ownerGw = ownerGateway;
      if (isOwner && ownerGw is RemoteOwnerAdminGateway) {
        final cachedDashboard = await ownerGw.loadCachedDashboard();
        if (cachedDashboard != null) _ownerDashboard = cachedDashboard;
      }
    } catch (_) {
      // Cache is an optimisation only; network refresh follows regardless.
    }
  }

  void clearOtpRequirementFlag() {
    if (_requiresOtpPrompt) {
      _requiresOtpPrompt = false;
      _notify();
    }
  }

  void setRememberMe(bool value) {
    _rememberMe = value;
    _notify();
  }

  void setTabIndex(int index) {
    if (_currentTabIndex == index) {
      return;
    }
    _currentTabIndex = index;
    _notify();
  }

  void dismissBannerMessages() {
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _notify();
  }

  void dismissPrintBanner() {
    _latestAcceptedPrintBanner = null;
    _notify();
  }

  void setStatusFilter(OrderStatus? status) {
    _statusFilter = status;
    _notify();
  }

  void setSelectedCategoryId(String? categoryId) {
    _selectedCategoryId = categoryId;
    _notify();
  }

  void setMenuSearchQuery(String query) {
    _menuSearchQuery = query;
    _notify();
  }

  Future<bool> login({
    required String phone,
    required String password,
  }) async {
    final cleanPhone = P1Formatters.toWesternDigits(phone).trim();
    if (cleanPhone.isEmpty || password.isEmpty) {
      _authErrorAr = 'يرجى إدخال رقم الموبايل وكلمة المرور';
      _notify();
      return false;
    }

    _isLoggingIn = true;
    _authErrorAr = null;
    _bannerErrorAr = null;
    _notify();

    try {
      final session = await authGateway.login(
        phone: cleanPhone,
        password: password,
        expectedRoles: const <UserRole>[UserRole.owner, UserRole.branchStaff],
      );
      if (session.user.role != UserRole.owner &&
          session.user.role != UserRole.branchStaff) {
        _isLoggingIn = false;
        _authErrorAr =
            'هذا التطبيق مخصص لإدارة فروع قدورة والمالك فقط (${session.user.role.labelAr} غير مسموح)';
        _notify();
        return false;
      }

      await serverConfig.saveSession(session, persist: _rememberMe);
      _ownerIdentityVerified = session.user.isSensitiveSessionActive();
      _currentTabIndex = 0;
      _syncBranchDefaultsFromUser();
      _isLoggingIn = false;
      _notify();

      await refreshAll(silent: false);
      _startPollingIfEnabled();
      return true;
    } on ApiException catch (e) {
      _isLoggingIn = false;
      _authErrorAr = e.messageAr;
      _notify();
      return false;
    } catch (e) {
      _isLoggingIn = false;
      _authErrorAr = 'تعذر تسجيل الدخول: $e';
      _notify();
      return false;
    }
  }

  Future<bool> bootstrapFirstOwner({
    required String name,
    required String phone,
    required String password,
    required String bootstrapSecret,
  }) async {
    final cleanPhone = P1Formatters.toWesternDigits(phone).trim();
    _isLoggingIn = true;
    _authErrorAr = null;
    _notify();

    try {
      final session = await authGateway.bootstrapFirstOwner(
        name: name.trim(),
        phone: cleanPhone,
        password: password,
        bootstrapSecret: bootstrapSecret.trim(),
      );
      await serverConfig.saveSession(session, persist: true);
      _ownerIdentityVerified = true;
      _currentTabIndex = 3;
      _isLoggingIn = false;
      _notify();

      await refreshAll(silent: false);
      _startPollingIfEnabled();
      return true;
    } on ApiException catch (e) {
      _isLoggingIn = false;
      _authErrorAr = e.messageAr;
      _notify();
      return false;
    } catch (e) {
      _isLoggingIn = false;
      _authErrorAr = 'تعذر تهيئة حساب المالك: $e';
      _notify();
      return false;
    }
  }

  Future<void> logout() async {
    _approvalExpiryTimer?.cancel();
    await orderAlertRinger.stop();
    await pushRegistrar.unregisterOnLogout();
    await _realtime?.stop(resetCursor: true);
    _orders = const <OrderModel>[];
    _menuBundle = null;
    _adminItems = const <MenuItemModel>[];
    _staffAccounts = const <UserModel>[];
    _ownerDashboard = null;
    _selectedOrderId = null;
    _latestAcceptedPrintBanner = null;
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _ownerIdentityVerified = false;
    _requiresOtpPrompt = false;
    _courierCodeExpiryTimer?.cancel();
    _courierRegistrationCode = null;
    _courierCodeBranchId = null;
    _courierCodeErrorAr = null;
    await serverConfig.clearSession();
    _notify();
  }

  Future<void> selectOrderBranchScope(String? branchId) async {
    if (!isOwner) {
      return;
    }
    _selectedOrderBranchScope = branchId;
    if (branchId != null && branchId.isNotEmpty) {
      _selectedManageBranchId = branchId;
    }
    _notify();
    await refreshAll(silent: false);
  }

  Future<void> selectManageBranch(String branchId) async {
    if (!isOwner || branchId.isEmpty) {
      return;
    }
    if (_selectedManageBranchId == branchId) {
      return;
    }
    _selectedManageBranchId = branchId;
    _selectedCategoryId = null;
    _notify();
    await _refreshMenuForActiveBranch();
  }

  void jumpToBranchOrders(String branchId) {
    if (isOwner) {
      _selectedOrderBranchScope = branchId;
      _selectedManageBranchId = branchId;
    }
    _currentTabIndex = 0;
    _notify();
    unawaited(refreshAll(silent: false));
  }

  Future<void> refreshAll({bool silent = false}) async {
    if (!isLoggedIn) {
      return;
    }
    if (!silent) {
      _isRefreshing = true;
      _bannerErrorAr = null;
      _notify();
    }

    try {
      // Independent requests in parallel: branches + orders first (menu
      // needs the manage-branch id, owner bundle needs it too).
      final firstWave = await Future.wait<Object>(<Future<Object>>[
        branchGateway.listBranches(),
        branchGateway.listBranchOrders(branchId: selectedOrderBranchScope),
      ]);
      _branches = firstWave[0] as List<BranchModel>;
      _mergeOrdersPreservingDetail(firstWave[1] as List<OrderModel>);
      if (_selectedManageBranchId == null && _branches.isNotEmpty) {
        _selectedManageBranchId = currentUser?.branchId ?? _branches.first.id;
      }
      final manageBranch = activeManageBranch;
      if (manageBranch != null) {
        spooler.syncFromBranch(manageBranch);
      }
      _notify(); // orders visible before menu/dashboard finish
      if (canViewCourierRegistrationCode &&
          _courierRegistrationCode == null &&
          !_isLoadingCourierCode) {
        unawaited(refreshCourierRegistrationCode());
      }

      final manageId = effectiveManageBranchId;
      final secondWave = await Future.wait<Object?>(<Future<Object?>>[
        if (manageId != null)
          branchGateway.fetchBranchFullMenu(manageId)
        else
          Future<Object?>.value(null),
        if (isOwner) ownerGateway.fetchDashboard(),
        if (isOwner) ownerGateway.listAdminMenuItems(branchId: manageId),
        if (isOwner) ownerGateway.listStaffAccounts(),
      ]);
      final menu = secondWave[0];
      if (menu is BranchMenuBundle) _menuBundle = menu;
      if (isOwner) {
        _ownerDashboard = secondWave[1] as OwnerDashboardModel;
        final catalogBundle = secondWave[2] as AdminCatalogBundle;
        _adminCategories = catalogBundle.categories;
        _adminItems = catalogBundle.items;
        _staffAccounts = secondWave[3] as List<UserModel>;
      }
    } on ApiException catch (e) {
      if (!silent) {
        _bannerErrorAr = e.messageAr;
      }
    } catch (e) {
      if (!silent) {
        _bannerErrorAr = 'حدث خطأ أثناء تحديث بيانات الفرع: $e';
      }
    } finally {
      if (!silent) {
        _isRefreshing = false;
      }
      _notify();
    }
  }

  Future<void> selectOrderAndLoadDetail(String orderId) async {
    _selectedOrderId = orderId;
    _notify();
    try {
      final detailed = await branchGateway.getOrderDetail(orderId);
      _upsertOrder(detailed);
      _notify();
    } on ApiException catch (e) {
      logger.warn(DiagCategory.order, 'تعذر تحميل تفاصيل الطلب', e.messageAr);
    } catch (_) {}
  }

  Future<BranchAcceptResult?> acceptAndPrintOrder(String orderId) async {
    if (_busyOrderIds.contains(orderId)) {
      return null;
    }
    _busyOrderIds.add(orderId);
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _notify();

    try {
      final result = await branchGateway.acceptOrder(orderId);
      final orderWithReceipt = _copyOrderWithReceipt(result.order, result.receipt);
      _upsertOrder(orderWithReceipt);
      _selectedOrderId = orderWithReceipt.id;

      BranchModel? orderBranch;
      for (final b in _branches) {
        if (b.id == result.order.branchId) {
          orderBranch = b;
          break;
        }
      }

      final printJob = await spooler.enqueueOnOrderAccepted(
        orderId: result.order.id,
        receipt: result.receipt,
        fallbackBranchIp: orderBranch?.printerIp,
        fallbackBranchPort: orderBranch?.printerPort,
      );
      _latestAcceptedPrintBanner = printJob;

      if (printJob.status == PrintJobStatus.failed) {
        unawaited(QadoraAlertCue.play('alert_warning'));
        _bannerErrorAr = P1Formatters.toWesternDigits(
          'تم قبول الطلب ${result.order.orderNumber} لكن فشلت الطباعة الحرارية — تحقق من الطابعة واضغط إعادة الطباعة',
        );
      } else {
        _bannerSuccessAr = P1Formatters.toWesternDigits(
          'تم قبول الطلب ${result.order.orderNumber} وبدء التحضير · ${printJob.status.labelAr}',
        );
      }

      unawaited(_refreshQuietBranchesAndDashboard());
      return result;
    } on ApiException catch (e) {
      _bannerErrorAr = e.messageAr;
      unawaited(refreshAll(silent: true));
      return null;
    } catch (e) {
      _bannerErrorAr = 'تعذر قبول الطلب: $e';
      return null;
    } finally {
      _busyOrderIds.remove(orderId);
      _notify();
    }
  }

  Future<OrderModel?> markOrderReady(String orderId) async {
    if (_busyOrderIds.contains(orderId)) {
      return null;
    }
    _busyOrderIds.add(orderId);
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _notify();

    try {
      final updated = await branchGateway.markOrderReady(orderId);
      _upsertOrder(updated);
      _selectedOrderId = updated.id;
      _bannerSuccessAr = P1Formatters.toWesternDigits(
        'الطلب ${updated.orderNumber} جاهز الآن بانتظار استلام المندوب من الكاونتر',
      );
      unawaited(_refreshQuietBranchesAndDashboard());
      return updated;
    } on ApiException catch (e) {
      _bannerErrorAr = e.messageAr;
      return null;
    } catch (e) {
      _bannerErrorAr = 'تعذر تحديث حالة الطلب: $e';
      return null;
    } finally {
      _busyOrderIds.remove(orderId);
      _notify();
    }
  }

  /// Branch confirms physical receipt of a failed-delivery returned order, freeing the courier!
  Future<OrderModel?> confirmReturnedOrder(String orderId) async {
    if (_busyOrderIds.contains(orderId)) {
      return null;
    }
    _busyOrderIds.add(orderId);
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _notify();

    try {
      final updated = await branchGateway.confirmReturnedOrder(orderId);
      _upsertOrder(updated);
      _selectedOrderId = updated.id;
      _bannerSuccessAr = P1Formatters.toWesternDigits(
        'تم تأكيد استلام المرتجع ${updated.orderNumber} وتحرير المندوب بدون احتساب أي مبالغ نقدية',
      );
      unawaited(_refreshQuietBranchesAndDashboard());
      return updated;
    } on ApiException catch (e) {
      _bannerErrorAr = e.messageAr;
      return null;
    } catch (e) {
      _bannerErrorAr = 'تعذر تأكيد استلام المرتجع: $e';
      return null;
    } finally {
      _busyOrderIds.remove(orderId);
      _notify();
    }
  }

  Future<OrderModel?> transferOrderToBranch({
    required String orderId,
    required String targetBranchId,
    required String reason,
  }) async {
    if (_busyOrderIds.contains(orderId)) {
      return null;
    }
    _busyOrderIds.add(orderId);
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _notify();

    try {
      final transferred = await branchGateway.transferOrder(
        orderId: orderId,
        targetBranchId: targetBranchId,
        reason: reason.trim(),
      );

      final scope = selectedOrderBranchScope;
      if (scope != null && scope.isNotEmpty && transferred.branchId != scope) {
        _orders = _orders.where((o) => o.id != orderId).toList();
        if (_selectedOrderId == orderId) {
          _selectedOrderId = _orders.isNotEmpty ? _orders.first.id : null;
        }
      } else {
        _upsertOrder(transferred);
        _selectedOrderId = transferred.id;
      }

      _bannerSuccessAr = P1Formatters.toWesternDigits(
        'تم تحويل الطلب ${transferred.orderNumber} إلى «${transferred.branchNameAr}» وإشعار العميل بالزمن الجديد (${transferred.etaMinutes} دقيقة)',
      );
      unawaited(_refreshQuietBranchesAndDashboard());
      return transferred;
    } on ApiException catch (e) {
      _bannerErrorAr = e.messageAr;
      return null;
    } catch (e) {
      _bannerErrorAr = 'تعذر تحويل الطلب للفرع الآخر: $e';
      return null;
    } finally {
      _busyOrderIds.remove(orderId);
      _notify();
    }
  }

  Future<bool> toggleItemAvailability({
    required MenuItemModel item,
    required bool isAvailable,
  }) async {
    final branchId = effectiveManageBranchId;
    if (branchId == null || _busyMenuItemIds.contains(item.id)) {
      return false;
    }
    _busyMenuItemIds.add(item.id);
    _bannerErrorAr = null;
    _notify();

    try {
      final updated = await branchGateway.updateItemControl(
        branchId: branchId,
        itemId: item.id,
        isAvailable: isAvailable,
      );
      _replaceMenuItem(updated);
      return true;
    } on ApiException catch (e) {
      _handleSensitiveApiException(e);
      return false;
    } catch (e) {
      _bannerErrorAr = 'تعذر تحديث حالة إتاحة الصنف: $e';
      return false;
    } finally {
      _busyMenuItemIds.remove(item.id);
      _notify();
    }
  }

  Future<bool> toggleChoiceAvailability({
    required String itemId,
    required String choiceId,
    required bool isAvailable,
  }) async {
    final branchId = effectiveManageBranchId;
    if (branchId == null || _busyMenuItemIds.contains(itemId)) {
      return false;
    }
    _busyMenuItemIds.add(itemId);
    _bannerErrorAr = null;
    _notify();

    try {
      final updated = await branchGateway.updateChoiceAvailability(
        branchId: branchId,
        itemId: itemId,
        choiceId: choiceId,
        isAvailable: isAvailable,
      );
      _replaceMenuItem(updated);
      return true;
    } on ApiException catch (e) {
      _handleSensitiveApiException(e);
      return false;
    } catch (e) {
      _bannerErrorAr = 'تعذر تحديث إتاحة الإضافة: $e';
      return false;
    } finally {
      _busyMenuItemIds.remove(itemId);
      _notify();
    }
  }

  Future<MenuItemModel?> submitPriceOverride({
    required String itemId,
    required int proposedPricePiasters,
    String? branchId,
  }) async {
    final targetBranchId = branchId ?? effectiveManageBranchId;
    if (targetBranchId == null) {
      return null;
    }
    _busyMenuItemIds.add(itemId);
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _notify();

    try {
      final updated = await branchGateway.updateItemControl(
        branchId: targetBranchId,
        itemId: itemId,
        requestOverridePricePiasters: proposedPricePiasters,
      );
      if (targetBranchId == effectiveManageBranchId) {
        _replaceMenuItem(updated);
      }
      if (updated.priceStatus == 'pending') {
        _bannerSuccessAr = P1Formatters.toWesternDigits(
          'تم إرسال طلب تعديل سعر «${updated.nameAr}» (${P1Formatters.formatMoneyFullPiasters(proposedPricePiasters)}) — بانتظار موافقة المالك',
        );
      } else {
        _bannerSuccessAr = P1Formatters.toWesternDigits(
          'تم اعتماد السعر الجديد لـ «${updated.nameAr}»: ${P1Formatters.formatMoneyFullPiasters(updated.effectivePricePiasters)}',
        );
      }
      if (isOwner) {
        _ownerDashboard = await ownerGateway.fetchDashboard();
      }
      return updated;
    } on ApiException catch (e) {
      _handleSensitiveApiException(e);
      return null;
    } catch (e) {
      _bannerErrorAr = 'تعذر إرسال طلب تعديل السعر: $e';
      return null;
    } finally {
      _busyMenuItemIds.remove(itemId);
      _notify();
    }
  }

  Future<MenuItemModel?> resetItemPriceToBase({
    required String itemId,
    String? branchId,
  }) async {
    final targetBranchId = branchId ?? effectiveManageBranchId;
    if (targetBranchId == null) {
      return null;
    }
    _busyMenuItemIds.add(itemId);
    _bannerErrorAr = null;
    _notify();

    try {
      final updated = await branchGateway.updateItemControl(
        branchId: targetBranchId,
        itemId: itemId,
        clearOverridePrice: true,
      );
      if (targetBranchId == effectiveManageBranchId) {
        _replaceMenuItem(updated);
      }
      _bannerSuccessAr = 'تمت استعادة السعر الأساسي الموحد للصنف «${updated.nameAr}»';
      if (isOwner) {
        _ownerDashboard = await ownerGateway.fetchDashboard();
      }
      return updated;
    } on ApiException catch (e) {
      _handleSensitiveApiException(e);
      return null;
    } catch (e) {
      _bannerErrorAr = 'تعذر استعادة السعر الأساسي: $e';
      return null;
    } finally {
      _busyMenuItemIds.remove(itemId);
      _notify();
    }
  }

  // ==========================================================================
  // FULL PRODUCT, CATEGORY, STAFF & IMAGE UPLOAD MANAGEMENT (OWNER)
  // ==========================================================================

  Future<String?> pickCompressAndUploadProductImage() async {
    if (!isOwner || _isUploadingImage) return null;
    _isUploadingImage = true;
    _bannerErrorAr = null;
    _notify();

    try {
      final compressed = await imageService.pickAndCompressFromGallery();
      if (compressed == null) {
        _isUploadingImage = false;
        _notify();
        return null;
      }
      final uploaded = await ownerGateway.uploadProductImage(
        bytes: compressed.bytes,
        mimeType: compressed.mimeType,
      );
      _isUploadingImage = false;
      _bannerSuccessAr = P1Formatters.toWesternDigits(
        'تم ضغط ورفع صورة المنتج بنجاح (${(uploaded.sizeBytes / 1024).toStringAsFixed(0)} KB)',
      );
      _notify();
      return uploaded.imageUrl;
    } on ApiException catch (e) {
      _isUploadingImage = false;
      _handleSensitiveApiException(e);
      _notify();
      return null;
    } catch (e) {
      _isUploadingImage = false;
      _bannerErrorAr = 'تعذر رفع صورة المنتج: $e';
      _notify();
      return null;
    }
  }

  Future<bool> createNewCategory({
    required String nameAr,
    String? nameEn,
  }) async {
    if (!isOwner) return false;
    _bannerErrorAr = null;
    _notify();
    try {
      await ownerGateway.createCategory(nameAr: nameAr.trim(), nameEn: nameEn);
      await _reloadAdminCatalogAndMenu();
      _bannerSuccessAr = 'تمت إضافة تصنيف «${nameAr.trim()}» بنجاح';
      _notify();
      return true;
    } on ApiException catch (e) {
      _handleSensitiveApiException(e);
      _notify();
      return false;
    } catch (e) {
      _bannerErrorAr = 'تعذر إنشاء التصنيف: $e';
      _notify();
      return false;
    }
  }

  Future<bool> saveFullProduct({
    String? existingItemId,
    required String categoryId,
    required String nameAr,
    String nameEn = '',
    required String descriptionAr,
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
    if (!isOwner || _isSavingProduct) return false;
    _isSavingProduct = true;
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _notify();

    try {
      if (existingItemId != null && existingItemId.isNotEmpty) {
        await ownerGateway.updateFullMenuItem(
          itemId: existingItemId,
          categoryId: categoryId,
          nameAr: nameAr.trim(),
          nameEn: nameEn.trim(),
          descriptionAr: descriptionAr.trim(),
          ingredientsAr: ingredientsAr.trim(),
          basePricePiasters: basePricePiasters,
          calories: calories,
          prepMinutes: prepMinutes,
          rating: rating,
          imageUrl: imageUrl.trim(),
          forYou: forYou,
          branchOnlyId: branchOnlyId,
          clearBranchOnly: branchOnlyId == null || branchOnlyId.isEmpty,
          sortOrder: sortOrder,
          isActive: isActive,
          options: options,
        );
        _bannerSuccessAr =
            'تم تحديث المنتج «${nameAr.trim()}» (الطلبات السابقة محتفظة بأسعارها المثبتة)';
      } else {
        await ownerGateway.createFullMenuItem(
          categoryId: categoryId,
          nameAr: nameAr.trim(),
          nameEn: nameEn.trim(),
          descriptionAr: descriptionAr.trim(),
          ingredientsAr: ingredientsAr.trim(),
          basePricePiasters: basePricePiasters,
          calories: calories,
          prepMinutes: prepMinutes,
          rating: rating,
          imageUrl: imageUrl.trim(),
          forYou: forYou,
          branchOnlyId: branchOnlyId,
          sortOrder: sortOrder,
          isActive: isActive,
          options: options,
        );
        _bannerSuccessAr = 'تمت إضافة المنتج «${nameAr.trim()}» لمنيو قدورة بنجاح';
      }
      await _reloadAdminCatalogAndMenu();
      _isSavingProduct = false;
      _notify();
      return true;
    } on ApiException catch (e) {
      _isSavingProduct = false;
      _handleSensitiveApiException(e);
      _notify();
      return false;
    } catch (e) {
      _isSavingProduct = false;
      _bannerErrorAr = 'تعذر حفظ بيانات المنتج: $e';
      _notify();
      return false;
    }
  }

  Future<bool> toggleProductPublished({
    required MenuItemModel item,
    required bool isActive,
  }) async {
    if (!isOwner || _busyMenuItemIds.contains(item.id)) return false;
    _busyMenuItemIds.add(item.id);
    _bannerErrorAr = null;
    _notify();
    try {
      await ownerGateway.updateFullMenuItem(itemId: item.id, isActive: isActive);
      await _reloadAdminCatalogAndMenu();
      return true;
    } on ApiException catch (e) {
      _handleSensitiveApiException(e);
      return false;
    } finally {
      _busyMenuItemIds.remove(item.id);
      _notify();
    }
  }

  Future<bool> updateCentralProductBasePrice({
    required String itemId,
    required int newBasePricePiasters,
  }) async {
    if (!isOwner || _busyMenuItemIds.contains(itemId)) return false;
    _busyMenuItemIds.add(itemId);
    _bannerErrorAr = null;
    _notify();
    try {
      final updated = await ownerGateway.updateFullMenuItem(
        itemId: itemId,
        basePricePiasters: newBasePricePiasters,
      );
      await _reloadAdminCatalogAndMenu();
      _bannerSuccessAr = P1Formatters.toWesternDigits(
        'تم تحديث السعر الأساسي لـ «${updated.nameAr}» إلى ${P1Formatters.formatMoneyFullPiasters(newBasePricePiasters)} للطلبات الجديدة فقط',
      );
      return true;
    } on ApiException catch (e) {
      _handleSensitiveApiException(e);
      return false;
    } finally {
      _busyMenuItemIds.remove(itemId);
      _notify();
    }
  }

  Future<bool> createStaffMember({
    required String name,
    required String phone,
    required String password,
    required UserRole role,
    String? branchId,
  }) async {
    if (!isOwner) return false;
    _bannerErrorAr = null;
    _notify();
    try {
      await ownerGateway.createStaffAccount(
        name: name.trim(),
        phone: P1Formatters.toWesternDigits(phone).trim(),
        password: password,
        role: role,
        branchId: branchId,
      );
      _staffAccounts = await ownerGateway.listStaffAccounts();
      _bannerSuccessAr = 'تم إنشاء حساب التشغيل «${name.trim()}» بنجاح';
      _notify();
      return true;
    } on ApiException catch (e) {
      _handleSensitiveApiException(e);
      _notify();
      return false;
    } catch (e) {
      _bannerErrorAr = 'تعذر إنشاء حساب التشغيل: $e';
      _notify();
      return false;
    }
  }

  Future<BranchModel?> updateBranchSettings({
    required String branchId,
    String? nameAr,
    String? addressAr,
    double? lat,
    double? lng,
    bool? isOpen,
    int? maxActiveOrders,
    String? printerIp,
    int? printerPort,
  }) async {
    // Branch staff may only edit their own branch; owner any branch.
    if (isBranchStaff && currentUser?.branchId != branchId) {
      _bannerErrorAr = 'تقدر تعدّل بيانات فرعك المسند بس';
      _notify();
      return null;
    }
    if ((lat == null) != (lng == null) ||
        (lat != null && !isValidLatLng(lat, lng))) {
      _bannerErrorAr = 'حط دبوس الفرع على الخريطة في مكان صحيح الأول';
      _notify();
      return null;
    }
    _isSavingBranchSettings = true;
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _notify();

    try {
      final updated = await branchGateway.updateBranchStatus(
        branchId: branchId,
        nameAr: nameAr,
        addressAr: addressAr,
        lat: lat,
        lng: lng,
        isOpen: isOpen,
        maxActiveOrders: maxActiveOrders,
        printerIp: printerIp,
        printerPort: printerPort,
      );
      _branches = _branches
          .map((b) => b.id == updated.id ? updated : b)
          .toList();

      if (printerIp != null || printerPort != null) {
        await spooler.updateEndpoint(
          ip: printerIp ?? updated.printerIp,
          port: printerPort ?? updated.printerPort,
        );
      }

      if (isOwner) {
        _ownerDashboard = await ownerGateway.fetchDashboard();
      }
      _bannerSuccessAr = 'تم حفظ إعدادات «${updated.nameAr}» بنجاح';
      return updated;
    } on ApiException catch (e) {
      _handleSensitiveApiException(e);
      return null;
    } catch (e) {
      _bannerErrorAr = 'تعذر تحديث إعدادات الفرع: $e';
      return null;
    } finally {
      _isSavingBranchSettings = false;
      _notify();
    }
  }

  /// Owner picks which branch's courier code to view; branch staff are
  /// fixed to their own branch and this is a no-op for them.
  Future<void> selectCourierCodeBranch(String branchId) async {
    if (!isOwner || branchId.isEmpty) return;
    if (_courierCodeBranchId == branchId &&
        _courierRegistrationCode?.branchId == branchId) {
      return;
    }
    _courierCodeBranchId = branchId;
    _courierRegistrationCode = null;
    _courierCodeErrorAr = null;
    _notify();
    await refreshCourierRegistrationCode();
  }

  Future<void> refreshCourierRegistrationCode() async {
    if (!canViewCourierRegistrationCode || _isLoadingCourierCode) return;
    final gateway = courierCodeGateway;
    final branchId = courierCodeBranchId;
    if (gateway == null || branchId == null || branchId.isEmpty) {
      if (branchId == null || branchId.isEmpty) {
        _courierCodeErrorAr = 'لا يوجد فرع مسند لعرض كود تسجيل الدليفري';
        _notify();
      }
      return;
    }
    _isLoadingCourierCode = true;
    _courierCodeErrorAr = null;
    _notify();
    try {
      final fetched =
          await gateway.fetchCourierRegistrationCode(branchId: branchId);
      // Ignore a late reply for a branch the owner already switched away from.
      if (courierCodeBranchId != branchId) return;
      _courierRegistrationCode = fetched;
      _scheduleCourierCodeExpiryRefetch(fetched);
    } on ApiException catch (e) {
      _courierCodeErrorAr = e.messageAr;
    } catch (_) {
      _courierCodeErrorAr = 'تعذر جلب كود تسجيل الدليفري حاليًا — حاول تاني';
    } finally {
      _isLoadingCourierCode = false;
      _notify();
    }
  }

  /// Card ring reached zero (or the VM timer fired): refetch the fresh code.
  Future<void> refreshCourierRegistrationCodeIfExpired() async {
    final code = _courierRegistrationCode;
    if (code != null &&
        !code.isExpiredAt(DateTime.now().millisecondsSinceEpoch)) {
      return;
    }
    await refreshCourierRegistrationCode();
  }

  void _scheduleCourierCodeExpiryRefetch(CourierRegistrationCode code) {
    _courierCodeExpiryTimer?.cancel();
    final remainingMs =
        code.remainingMsAt(DateTime.now().millisecondsSinceEpoch);
    _courierCodeExpiryTimer = Timer(
      Duration(milliseconds: remainingMs < 0 ? 0 : remainingMs + 250),
      () => unawaited(refreshCourierRegistrationCodeIfExpired()),
    );
  }

  bool get canManageOrderLocation =>
      canRoleManageOrderLocation(currentUser?.role);

  /// Approve/reject a customer's delivery-pin move (owner/branch manager).
  Future<bool> decideOrderLocationChange({
    required String orderId,
    required bool approve,
    String reason = '',
  }) async {
    if (!canManageOrderLocation) return false;
    if (!approve && reason.trim().length < 3) {
      _bannerErrorAr = 'اكتب سبب رفض تعديل موقع التسليم';
      _notify();
      return false;
    }
    _busyOrderIds.add(orderId);
    _bannerErrorAr = null;
    _notify();
    try {
      final updated = await branchGateway.decideOrderLocationChange(
        orderId: orderId,
        approve: approve,
        reason: reason.trim(),
      );
      _upsertOrder(updated);
      _bannerSuccessAr = approve
          ? 'تمت الموافقة على موقع التسليم الجديد وإبلاغ العميل والمندوب'
          : 'تم رفض تعديل موقع التسليم وإبلاغ العميل';
      return true;
    } on ApiException catch (e) {
      _handleSensitiveApiException(e);
      return false;
    } catch (_) {
      _bannerErrorAr = 'تعذر تنفيذ قرار تعديل الموقع حاليًا — حاول تاني';
      return false;
    } finally {
      _busyOrderIds.remove(orderId);
      _notify();
    }
  }

  /// Complete a delivery despite geofence distance (owner/branch manager
  /// only, mandatory reason recorded by the server).
  Future<bool> overrideDeliveryGeofence({
    required String orderId,
    required String reason,
    required String pin,
  }) async {
    if (!canManageOrderLocation) return false;
    if (reason.trim().length < 3) {
      _bannerErrorAr = 'اكتب سبب تجاوز حد المسافة لإتمام التسليم';
      _notify();
      return false;
    }
    _busyOrderIds.add(orderId);
    _bannerErrorAr = null;
    _notify();
    try {
      final updated = await branchGateway.overrideDeliveryGeofence(
        orderId: orderId,
        reason: reason.trim(),
        pin: pin.trim(),
      );
      _upsertOrder(updated);
      _bannerSuccessAr = 'تم إتمام التسليم بتجاوز حد المسافة وتسجيل السبب';
      return true;
    } on ApiException catch (e) {
      _handleSensitiveApiException(e);
      return false;
    } catch (_) {
      _bannerErrorAr = 'تعذر تنفيذ تجاوز حد المسافة حاليًا — حاول تاني';
      return false;
    } finally {
      _busyOrderIds.remove(orderId);
      _notify();
    }
  }

  Future<OtpChallengeResponse?> requestOwnerVerificationOtp() async {
    final user = currentUser;
    if (user == null) {
      return null;
    }
    try {
      final challenge = await authGateway.requestOtp(
        phone: user.phone,
        purpose: 'owner_admin_approval',
      );
      _lastOtpChallenge = challenge;
      _notify();
      return challenge;
    } on ApiException catch (e) {
      _bannerErrorAr = e.messageAr;
      _notify();
      return null;
    }
  }

  Future<OtpVerifyResult> verifyOwnerOtp(String code) async {
    final user = currentUser;
    if (user == null) {
      return const OtpVerifyResult(
        verified: false,
        message: 'يرجى تسجيل الدخول أولًا',
        attemptsLeft: 0,
        lockedUntil: 0,
      );
    }
    final result = await authGateway.verifyOtp(
      phone: user.phone,
      code: code,
      purpose: 'owner_admin_approval',
    );
    if (result.verified) {
      _ownerIdentityVerified = true;
      _requiresOtpPrompt = false;
      final refreshedUntil = result.verifiedUntil > 0
          ? result.verifiedUntil
          : DateTime.now().millisecondsSinceEpoch + 30 * 60 * 1000;
      await serverConfig.updateUser(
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
          verifiedUntil: refreshedUntil,
        ),
      );
      _notify();
    }
    return result;
  }

  Future<MenuItemModel?> decidePriceOverride({
    required String branchId,
    required String itemId,
    required bool approve,
  }) async {
    if (!isOwner) {
      return null;
    }
    _busyMenuItemIds.add(itemId);
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _notify();

    try {
      final decided = await ownerGateway.decidePriceOverride(
        branchId: branchId,
        itemId: itemId,
        approve: approve,
      );
      if (branchId == effectiveManageBranchId) {
        _replaceMenuItem(decided);
      }
      _ownerDashboard = await ownerGateway.fetchDashboard();
      _bannerSuccessAr = approve
          ? P1Formatters.toWesternDigits(
              'تمت الموافقة على سعر «${decided.nameAr}»: ${P1Formatters.formatMoneyFullPiasters(decided.effectivePricePiasters)}',
            )
          : 'تم رفض طلب تعديل سعر «${decided.nameAr}» والإبقاء على السعر المعتمد';
      return decided;
    } on ApiException catch (e) {
      _handleSensitiveApiException(e);
      return null;
    } catch (e) {
      _bannerErrorAr = 'تعذر حفظ قرار التسعير: $e';
      return null;
    } finally {
      _busyMenuItemIds.remove(itemId);
      _notify();
    }
  }

  Future<BranchModel?> createNewBranch({
    required String nameAr,
    required String addressAr,
    required double lat,
    required double lng,
    required List<String> zones,
    required int deliveryFeePiasters,
    int maxActiveOrders = 25,
    String printerIp = '',
    int printerPort = 9100,
  }) async {
    if (!isOwner) {
      return null;
    }
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _notify();

    try {
      final created = await ownerGateway.createBranch(
        nameAr: nameAr.trim(),
        addressAr: addressAr.trim(),
        lat: lat,
        lng: lng,
        zones: zones,
        deliveryFeePiasters: deliveryFeePiasters,
        maxActiveOrders: maxActiveOrders,
        printerIp: printerIp,
        printerPort: printerPort,
      );
      await refreshAll(silent: false);
      _bannerSuccessAr = P1Formatters.toWesternDigits(
        'تم افتتاح وإضافة «${created.nameAr}» بنجاح لمنظومة التوجيه التلقائي (إجمالي الفروع: ${_branches.length})',
      );
      _notify();
      return created;
    } on ApiException catch (e) {
      _handleSensitiveApiException(e);
      _notify();
      return null;
    } catch (e) {
      _bannerErrorAr = 'تعذر إنشاء الفرع الجديد: $e';
      _notify();
      return null;
    }
  }

  void _handleSensitiveApiException(ApiException e) {
    _bannerErrorAr = e.messageAr;
    if (e.requiresOtpVerification) {
      _ownerIdentityVerified = false;
      _requiresOtpPrompt = true;
    }
  }

  Future<void> _reloadAdminCatalogAndMenu() async {
    final manageId = effectiveManageBranchId;
    final results = await Future.wait<Object?>(<Future<Object?>>[
      if (manageId != null)
        branchGateway.fetchBranchFullMenu(manageId)
      else
        Future<Object?>.value(null),
      if (isOwner) ownerGateway.listAdminMenuItems(branchId: manageId),
    ]);
    final menu = results[0];
    if (menu is BranchMenuBundle) _menuBundle = menu;
    if (isOwner) {
      final bundle = results[1] as AdminCatalogBundle;
      _adminCategories = bundle.categories;
      _adminItems = bundle.items;
    }
  }

  Future<void> _refreshMenuForActiveBranch() async {
    final targetBranchId = effectiveManageBranchId;
    if (targetBranchId == null) {
      return;
    }
    _isLoadingMenu = true;
    _notify();
    try {
      await _reloadAdminCatalogAndMenu();
      final branch = activeManageBranch;
      if (branch != null) {
        spooler.syncFromBranch(branch);
      }
    } on ApiException catch (e) {
      _bannerErrorAr = e.messageAr;
    } finally {
      _isLoadingMenu = false;
      _notify();
    }
  }

  Future<void> _refreshQuietBranchesAndDashboard() async {
    try {
      final results = await Future.wait<Object?>(<Future<Object?>>[
        branchGateway.listBranches(),
        if (isOwner) ownerGateway.fetchDashboard(),
      ]);
      _branches = results[0] as List<BranchModel>;
      if (isOwner) _ownerDashboard = results[1] as OwnerDashboardModel;
      _notify();
    } catch (_) {}
  }

  void _syncBranchDefaultsFromUser() {
    final user = currentUser;
    if (user == null) {
      return;
    }
    if (user.role == UserRole.branchStaff) {
      _selectedOrderBranchScope = user.branchId;
      _selectedManageBranchId = user.branchId;
    } else if (user.role == UserRole.owner) {
      _selectedOrderBranchScope = null;
    }
  }

  OrderModel _copyOrderWithReceipt(OrderModel src, ThermalReceiptModel receipt) {
    return OrderModel(
      id: src.id,
      orderNumber: src.orderNumber,
      customerId: src.customerId,
      customerName: src.customerName,
      customerPhone: null,
      customerPhoneRedacted: true,
      branchId: src.branchId,
      branchNameAr: src.branchNameAr,
      branchAddressAr: src.branchAddressAr,
      branchLat: src.branchLat,
      branchLng: src.branchLng,
      routedAutomatically: src.routedAutomatically,
      routingReason: src.routingReason,
      distanceKm: src.distanceKm,
      pickupDistanceKm: src.pickupDistanceKm,
      etaMinutes: src.etaMinutes,
      deliveryLabel: src.deliveryLabel,
      deliveryStreet: src.deliveryStreet,
      deliveryArea: src.deliveryArea,
      deliveryLandmark: src.deliveryLandmark,
      deliveryLat: src.deliveryLat,
      deliveryLng: src.deliveryLng,
      status: src.status,
      subtotalPiasters: src.subtotalPiasters,
      discountPiasters: src.discountPiasters,
      deliveryFeePiasters: src.deliveryFeePiasters,
      totalPiasters: src.totalPiasters,
      voucherCode: src.voucherCode,
      customerNote: src.customerNote,
      deliveryPin: null,
      courierId: src.courierId,
      courierName: src.courierName,
      courierPhone: src.courierPhone,
      acceptedBy: src.acceptedBy,
      acceptDeadlineAt: src.acceptDeadlineAt,
      isOverdue: src.isOverdue,
      createdAt: src.createdAt,
      deliveredAt: src.deliveredAt,
      cancelledAt: src.cancelledAt,
      cancelReason: src.cancelReason,
      failureReason: src.failureReason,
      failureNote: src.failureNote,
      failedAt: src.failedAt,
      returnedConfirmedAt: src.returnedConfirmedAt,
      returnedConfirmedBy: src.returnedConfirmedBy,
      items: src.items,
      auditLogs: src.auditLogs,
      receipt: receipt,
      pendingLocationChange: src.pendingLocationChange,
    );
  }

  void _mergeOrdersPreservingDetail(List<OrderModel> incoming) {
    final prevById = <String, OrderModel>{
      for (final o in _orders) o.id: o,
    };
    _orders = incoming.map((fresh) {
      final prev = prevById[fresh.id];
      if (prev == null) {
        return fresh;
      }
      final keepReceipt = fresh.receipt ?? prev.receipt;
      if (keepReceipt == fresh.receipt) {
        return fresh;
      }
      return _copyOrderWithReceipt(fresh, keepReceipt!);
    }).toList();

    if (_selectedOrderId != null &&
        !_orders.any((o) => o.id == _selectedOrderId)) {
      _selectedOrderId = _orders.isNotEmpty ? _orders.first.id : null;
    }
    _syncOrderAlert();
  }

  void _upsertOrder(OrderModel updated) {
    final idx = _orders.indexWhere((o) => o.id == updated.id);
    if (idx >= 0) {
      final copy = List<OrderModel>.from(_orders);
      final prevReceipt = copy[idx].receipt;
      copy[idx] = updated.receipt == null && prevReceipt != null
          ? _copyOrderWithReceipt(updated, prevReceipt)
          : updated;
      _orders = copy;
    } else {
      _orders = <OrderModel>[updated, ..._orders];
    }
    _syncOrderAlert();
  }

  void _replaceMenuItem(MenuItemModel updated) {
    final current = _menuBundle;
    if (current != null) {
      _menuBundle = BranchMenuBundle(
        branch: current.branch,
        categories: current.categories,
        items: current.items
            .map((i) => i.id == updated.id ? updated : i)
            .toList(),
        vouchers: current.vouchers,
      );
    }
    _adminItems = _adminItems
        .map((i) => i.id == updated.id ? updated : i)
        .toList();
  }

  /// Name kept for call-site compatibility; this now starts the live
  /// WebSocket (events/feed only for catch-up), never a polling timer.
  void _startPollingIfEnabled() {
    if (!enableAutoPolling || !isLoggedIn || eventsGateway == null) {
      return;
    }
    _realtime ??= RealtimeSyncController(
      config: serverConfig,
      eventsGateway: eventsGateway,
      logger: logger,
      onEvents: _onRealtimeEvents,
    )..addListener(_notify);
    unawaited(_realtime!.start());
    unawaited(QadoraLocalAlerts.requestPermission());
  }

  Future<void> _onRealtimeEvents(
    List<RealtimeEventModel> events, {
    required bool isCatchUp,
  }) async {
    // Code rotated after a courier registered (payload carries no code):
    // refetch so the manager immediately sees the fresh code + full ring.
    final codeRotated = events.any(
      (e) =>
          isCourierRegistrationCodeRotatedEvent(e) &&
          (e.branchId == null || e.branchId == courierCodeBranchId),
    );
    if (codeRotated) {
      unawaited(refreshCourierRegistrationCode());
    }
    final orderEvents = events
        .where((e) => !isCourierRegistrationCodeRotatedEvent(e))
        .toList();
    if (orderEvents.isEmpty) return;
    events = orderEvents;
    final newOrder = events.any(
      (e) =>
          e.eventType.contains('created') ||
          e.eventType.contains('new_order') ||
          e.eventType == 'order.pending_acceptance',
    );
    await refreshAll(silent: true);
    final latest = events.last;
    await QadoraLocalAlerts.showUrgent(
      titleAr: latest.titleAr.isEmpty
          ? (newOrder ? 'قدورة — طلب جديد بانتظار القبول' : 'قدورة — تحديث طلب')
          : latest.titleAr,
      bodyAr: latest.bodyAr,
      soundKey: newOrder ? 'urgent_order' : latest.soundKey,
      orderId: latest.orderId,
    );
  }

  void _stopPolling() {
    unawaited(_realtime?.stop() ?? Future<void>.value());
  }

  void _onServerConfigChanged() {
    if (!serverConfig.isLoggedIn) {
      _stopPolling();
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _approvalExpiryTimer?.cancel();
    unawaited(orderAlertRinger.stop());
    _courierCodeExpiryTimer?.cancel();
    _stopPolling();
    serverConfig.removeListener(_onServerConfigChanged);
    super.dispose();
  }
}
