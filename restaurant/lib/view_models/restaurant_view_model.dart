import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:p1_shared/p1_shared.dart';
import '../printer/receipt_printer_gateway.dart';

/// Central SOLID ViewModel for Branch Staff, Kitchen Tablet, and Restaurant Owner Admin.
/// Zero direct HTTP calls — communicates exclusively via injected Gateways and Spooler.
class RestaurantViewModel extends ChangeNotifier {
  final ServerConfigController serverConfig;
  final AuthGateway authGateway;
  final BranchOperationsGateway branchGateway;
  final OwnerAdminGateway ownerGateway;
  final ReceiptSpoolerController spooler;
  final DiagnosticsLogger logger;
  final bool enableAutoPolling;
  final Duration pollingInterval;

  Timer? _pollTimer;
  bool _pollInFlight = false;
  bool _disposed = false;

  bool _isLoggingIn = false;
  bool _rememberMe = true;
  String? _authErrorAr;

  int _currentTabIndex = 0;
  bool _isRefreshing = false;
  bool _isLoadingMenu = false;
  bool _isSavingBranchSettings = false;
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
  String? _selectedCategoryId;
  String _menuSearchQuery = '';
  final Set<String> _busyMenuItemIds = <String>{};

  OwnerDashboardModel? _ownerDashboard;
  bool _ownerIdentityVerified = false;
  String? _otpDemoCodeHint;

  RestaurantViewModel({
    required this.serverConfig,
    required this.authGateway,
    required this.branchGateway,
    required this.ownerGateway,
    required this.spooler,
    required this.logger,
    this.enableAutoPolling = true,
    this.pollingInterval = const Duration(seconds: 7),
  }) {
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
  bool get isSavingBranchSettings => _isSavingBranchSettings;
  String? get bannerErrorAr => _bannerErrorAr;
  String? get bannerSuccessAr => _bannerSuccessAr;
  PrintJobRecord? get latestAcceptedPrintBanner => _latestAcceptedPrintBanner;

  List<BranchModel> get branches => _branches;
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
  bool get ownerIdentityVerified =>
      _ownerIdentityVerified || (currentUser?.verifiedIdentity == true);
  String? get otpDemoCodeHint => _otpDemoCodeHint;

  int get ownerAlertBadgeCount {
    final dash = _ownerDashboard;
    if (dash == null) {
      return 0;
    }
    return dash.pendingPriceOverrides.length + dash.overdueOrders.length;
  }

  bool isOrderBusy(String orderId) => _busyOrderIds.contains(orderId);
  bool isMenuItemBusy(String itemId) => _busyMenuItemIds.contains(itemId);

  Future<void> bootstrap() async {
    if (!isLoggedIn) {
      _notify();
      return;
    }
    _syncBranchDefaultsFromUser();
    await refreshAll(silent: false);
    _startPollingIfEnabled();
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
            'هذا التطبيق مخصص لإدارة الفروع ومالك المطعم فقط (${session.user.role.labelAr} غير مسموح)';
        _notify();
        return false;
      }

      await serverConfig.saveSession(session, persist: _rememberMe);
      _ownerIdentityVerified = session.user.verifiedIdentity;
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

  Future<void> logout() async {
    _stopPolling();
    _orders = const <OrderModel>[];
    _menuBundle = null;
    _ownerDashboard = null;
    _selectedOrderId = null;
    _latestAcceptedPrintBanner = null;
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _ownerIdentityVerified = false;
    _otpDemoCodeHint = null;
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
      final fetchedBranches = await branchGateway.listBranches();
      _branches = fetchedBranches;
      if (_selectedManageBranchId == null && _branches.isNotEmpty) {
        _selectedManageBranchId = currentUser?.branchId ?? _branches.first.id;
      }
      final manageBranch = activeManageBranch;
      if (manageBranch != null) {
        spooler.syncFromBranch(manageBranch);
      }

      final fetchedOrders = await branchGateway.listBranchOrders(
        branchId: selectedOrderBranchScope,
      );
      _mergeOrdersPreservingDetail(fetchedOrders);

      if (effectiveManageBranchId != null) {
        final bundle = await branchGateway.fetchBranchFullMenu(
          effectiveManageBranchId!,
        );
        _menuBundle = bundle;
      }

      if (isOwner) {
        _ownerDashboard = await ownerGateway.fetchDashboard();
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

  /// Accepts a pendingAcceptance order -> transitions to preparing -> automatically spools/prints 80mm receipt.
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
      final orderWithReceipt = OrderModel(
        id: result.order.id,
        orderNumber: result.order.orderNumber,
        customerId: result.order.customerId,
        customerName: result.order.customerName,
        customerPhone: result.order.customerPhone,
        customerPhoneRedacted: result.order.customerPhoneRedacted,
        branchId: result.order.branchId,
        branchNameAr: result.order.branchNameAr,
        branchAddressAr: result.order.branchAddressAr,
        branchLat: result.order.branchLat,
        branchLng: result.order.branchLng,
        routedAutomatically: result.order.routedAutomatically,
        routingReason: result.order.routingReason,
        distanceKm: result.order.distanceKm,
        pickupDistanceKm: result.order.pickupDistanceKm,
        etaMinutes: result.order.etaMinutes,
        deliveryLabel: result.order.deliveryLabel,
        deliveryStreet: result.order.deliveryStreet,
        deliveryArea: result.order.deliveryArea,
        deliveryLat: result.order.deliveryLat,
        deliveryLng: result.order.deliveryLng,
        status: result.order.status,
        subtotalPiasters: result.order.subtotalPiasters,
        discountPiasters: result.order.discountPiasters,
        deliveryFeePiasters: result.order.deliveryFeePiasters,
        totalPiasters: result.order.totalPiasters,
        voucherCode: result.order.voucherCode,
        customerNote: result.order.customerNote,
        deliveryPin: result.order.deliveryPin,
        courierId: result.order.courierId,
        courierName: result.order.courierName,
        courierPhone: result.order.courierPhone,
        acceptedBy: result.order.acceptedBy,
        acceptDeadlineAt: result.order.acceptDeadlineAt,
        isOverdue: result.order.isOverdue,
        createdAt: result.order.createdAt,
        deliveredAt: result.order.deliveredAt,
        items: result.order.items,
        auditLogs: result.order.auditLogs,
        receipt: result.receipt,
      );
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
      _bannerSuccessAr = P1Formatters.toWesternDigits(
        'تم قبول الطلب ${result.order.orderNumber} وبدء التحضير · ${printJob.status.labelAr}',
      );

      unawaited(_refreshQuietBranchesAndDashboard());
      return result;
    } on ApiException catch (e) {
      _bannerErrorAr = e.messageAr;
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
        'الطلب ${updated.orderNumber} أصبح جاهزًا لاستلام الدليفري الآن',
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
        'تم تحويل الطلب ${transferred.orderNumber} إلى «${transferred.branchNameAr}» وإشعار العميل بالوقت الجديد (${transferred.etaMinutes} دقيقة)',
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
      _bannerErrorAr = e.messageAr;
      return false;
    } catch (e) {
      _bannerErrorAr = 'تعذر تحديث حالة إتاحة الصنف: $e';
      return false;
    } finally {
      _busyMenuItemIds.remove(item.id);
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
      _bannerErrorAr = e.messageAr;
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
      _bannerErrorAr = e.messageAr;
      return null;
    } catch (e) {
      _bannerErrorAr = 'تعذر استعادة السعر الأساسي: $e';
      return null;
    } finally {
      _busyMenuItemIds.remove(itemId);
      _notify();
    }
  }

  Future<bool> createNewMenuItem({
    required String categoryId,
    required String nameAr,
    required String descriptionAr,
    required int basePricePiasters,
    String? branchOnlyId,
    String? imageUrl,
  }) async {
    if (!isOwner) {
      return false;
    }
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _notify();

    try {
      await ownerGateway.createMenuItem(
        categoryId: categoryId,
        nameAr: nameAr.trim(),
        descriptionAr: descriptionAr.trim(),
        basePricePiasters: basePricePiasters,
        branchOnlyId: branchOnlyId,
        imageUrl: imageUrl,
      );
      await _refreshMenuForActiveBranch();
      _bannerSuccessAr = 'تمت إضافة الصنف «${nameAr.trim()}» إلى المنيو بنجاح';
      _notify();
      return true;
    } on ApiException catch (e) {
      _bannerErrorAr = e.messageAr;
      _notify();
      return false;
    } catch (e) {
      _bannerErrorAr = 'تعذر إنشاء الصنف الجديد: $e';
      _notify();
      return false;
    }
  }

  Future<BranchModel?> updateBranchSettings({
    required String branchId,
    bool? isOpen,
    int? maxActiveOrders,
    String? printerIp,
    int? printerPort,
  }) async {
    _isSavingBranchSettings = true;
    _bannerErrorAr = null;
    _bannerSuccessAr = null;
    _notify();

    try {
      final updated = await branchGateway.updateBranchStatus(
        branchId: branchId,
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
      _bannerErrorAr = e.messageAr;
      return null;
    } catch (e) {
      _bannerErrorAr = 'تعذر تحديث إعدادات الفرع: $e';
      return null;
    } finally {
      _isSavingBranchSettings = false;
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
      _otpDemoCodeHint = challenge.demoCode;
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
      _bannerErrorAr = e.messageAr;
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
      );
      await refreshAll(silent: false);
      _bannerSuccessAr = P1Formatters.toWesternDigits(
        'تم افتتاح وإضافة «${created.nameAr}» بنجاح لمنظومة التوجيه التلقائي (إجمالي الفروع: ${_branches.length})',
      );
      _notify();
      return created;
    } on ApiException catch (e) {
      _bannerErrorAr = e.messageAr;
      _notify();
      return null;
    } catch (e) {
      _bannerErrorAr = 'تعذر إنشاء الفرع الجديد: $e';
      _notify();
      return null;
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
      _menuBundle = await branchGateway.fetchBranchFullMenu(targetBranchId);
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
      _branches = await branchGateway.listBranches();
      if (isOwner) {
        _ownerDashboard = await ownerGateway.fetchDashboard();
      }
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

  void _mergeOrdersPreservingDetail(List<OrderModel> incoming) {
    final prevById = <String, OrderModel>{
      for (final o in _orders) o.id: o,
    };
    _orders = incoming.map((fresh) {
      final prev = prevById[fresh.id];
      if (prev == null) {
        return fresh;
      }
      final keepAudits = fresh.auditLogs.isEmpty && prev.auditLogs.isNotEmpty
          ? prev.auditLogs
          : fresh.auditLogs;
      final keepReceipt = fresh.receipt ?? prev.receipt;
      if (identical(keepAudits, fresh.auditLogs) && keepReceipt == fresh.receipt) {
        return fresh;
      }
      return OrderModel(
        id: fresh.id,
        orderNumber: fresh.orderNumber,
        customerId: fresh.customerId,
        customerName: fresh.customerName,
        customerPhone: fresh.customerPhone,
        customerPhoneRedacted: fresh.customerPhoneRedacted,
        branchId: fresh.branchId,
        branchNameAr: fresh.branchNameAr,
        branchAddressAr: fresh.branchAddressAr,
        branchLat: fresh.branchLat,
        branchLng: fresh.branchLng,
        routedAutomatically: fresh.routedAutomatically,
        routingReason: fresh.routingReason,
        distanceKm: fresh.distanceKm,
        pickupDistanceKm: fresh.pickupDistanceKm,
        etaMinutes: fresh.etaMinutes,
        deliveryLabel: fresh.deliveryLabel,
        deliveryStreet: fresh.deliveryStreet,
        deliveryArea: fresh.deliveryArea,
        deliveryLat: fresh.deliveryLat,
        deliveryLng: fresh.deliveryLng,
        status: fresh.status,
        subtotalPiasters: fresh.subtotalPiasters,
        discountPiasters: fresh.discountPiasters,
        deliveryFeePiasters: fresh.deliveryFeePiasters,
        totalPiasters: fresh.totalPiasters,
        voucherCode: fresh.voucherCode,
        customerNote: fresh.customerNote,
        deliveryPin: fresh.deliveryPin,
        courierId: fresh.courierId,
        courierName: fresh.courierName,
        courierPhone: fresh.courierPhone,
        acceptedBy: fresh.acceptedBy,
        acceptDeadlineAt: fresh.acceptDeadlineAt,
        isOverdue: fresh.isOverdue,
        createdAt: fresh.createdAt,
        deliveredAt: fresh.deliveredAt,
        items: fresh.items,
        auditLogs: keepAudits,
        receipt: keepReceipt,
      );
    }).toList();

    if (_selectedOrderId != null &&
        !_orders.any((o) => o.id == _selectedOrderId)) {
      _selectedOrderId = _orders.isNotEmpty ? _orders.first.id : null;
    }
  }

  void _upsertOrder(OrderModel updated) {
    final idx = _orders.indexWhere((o) => o.id == updated.id);
    if (idx >= 0) {
      final copy = List<OrderModel>.from(_orders);
      final prevReceipt = copy[idx].receipt;
      copy[idx] = updated.receipt == null && prevReceipt != null
          ? OrderModel(
              id: updated.id,
              orderNumber: updated.orderNumber,
              customerId: updated.customerId,
              customerName: updated.customerName,
              customerPhone: updated.customerPhone,
              customerPhoneRedacted: updated.customerPhoneRedacted,
              branchId: updated.branchId,
              branchNameAr: updated.branchNameAr,
              branchAddressAr: updated.branchAddressAr,
              branchLat: updated.branchLat,
              branchLng: updated.branchLng,
              routedAutomatically: updated.routedAutomatically,
              routingReason: updated.routingReason,
              distanceKm: updated.distanceKm,
              pickupDistanceKm: updated.pickupDistanceKm,
              etaMinutes: updated.etaMinutes,
              deliveryLabel: updated.deliveryLabel,
              deliveryStreet: updated.deliveryStreet,
              deliveryArea: updated.deliveryArea,
              deliveryLat: updated.deliveryLat,
              deliveryLng: updated.deliveryLng,
              status: updated.status,
              subtotalPiasters: updated.subtotalPiasters,
              discountPiasters: updated.discountPiasters,
              deliveryFeePiasters: updated.deliveryFeePiasters,
              totalPiasters: updated.totalPiasters,
              voucherCode: updated.voucherCode,
              customerNote: updated.customerNote,
              deliveryPin: updated.deliveryPin,
              courierId: updated.courierId,
              courierName: updated.courierName,
              courierPhone: updated.courierPhone,
              acceptedBy: updated.acceptedBy,
              acceptDeadlineAt: updated.acceptDeadlineAt,
              isOverdue: updated.isOverdue,
              createdAt: updated.createdAt,
              deliveredAt: updated.deliveredAt,
              items: updated.items,
              auditLogs: updated.auditLogs,
              receipt: prevReceipt,
            )
          : updated;
      _orders = copy;
    } else {
      _orders = <OrderModel>[updated, ..._orders];
    }
  }

  void _replaceMenuItem(MenuItemModel updated) {
    final current = _menuBundle;
    if (current == null) {
      return;
    }
    _menuBundle = BranchMenuBundle(
      branch: current.branch,
      categories: current.categories,
      items: current.items
          .map((i) => i.id == updated.id ? updated : i)
          .toList(),
      vouchers: current.vouchers,
    );
  }

  void _startPollingIfEnabled() {
    _stopPolling();
    if (!enableAutoPolling || !isLoggedIn) {
      return;
    }
    _pollTimer = Timer.periodic(pollingInterval, (_) async {
      if (_disposed || !isLoggedIn || _pollInFlight) {
        return;
      }
      _pollInFlight = true;
      try {
        await refreshAll(silent: true);
      } finally {
        _pollInFlight = false;
      }
    });
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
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
    _stopPolling();
    serverConfig.removeListener(_onServerConfigChanged);
    super.dispose();
  }
}
