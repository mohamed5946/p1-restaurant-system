import '../contracts/gateways.dart';
import '../diagnostics/diagnostics_logger.dart';
import '../models/domain_models.dart';
import '../network/p1_http_client.dart';

class RemoteAuthGateway implements AuthGateway {
  final P1HttpClient client;

  const RemoteAuthGateway(this.client);

  @override
  Future<ServerHealthStatus> checkServerHealth() async {
    final sw = Stopwatch()..start();
    try {
      final res = await client.requestJson(
        method: 'GET',
        path: '/api/v1/health',
        authenticated: false,
        timeout: const Duration(seconds: 6),
      );
      sw.stop();
      return ServerHealthStatus(
        ok: res['ok'] == true,
        service: (res['service'] ?? 'p1-restaurant-api').toString(),
        branchesCount: ((res['branchesCount'] ?? 0) as num).toInt(),
        latencyMs: sw.elapsedMilliseconds,
      );
    } on ApiException catch (e) {
      sw.stop();
      return ServerHealthStatus(
        ok: false,
        service: 'unreachable',
        branchesCount: 0,
        latencyMs: sw.elapsedMilliseconds,
        errorAr: e.messageAr,
      );
    }
  }

  @override
  Future<AuthSession> login({
    required String phone,
    required String password,
    List<UserRole>? expectedRoles,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/auth/login',
      authenticated: false,
      category: DiagCategory.auth,
      body: <String, dynamic>{
        'phone': phone.trim(),
        'password': password,
        if (expectedRoles != null && expectedRoles.isNotEmpty)
          'expectedRoles': expectedRoles.map((r) => r.wireValue).toList(),
      },
    );
    return AuthSession.fromJson(res);
  }

  @override
  Future<AuthSession> register({
    required String name,
    required String phone,
    required String password,
    required UserRole role,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/auth/register',
      authenticated: false,
      category: DiagCategory.auth,
      body: <String, dynamic>{
        'name': name.trim(),
        'phone': phone.trim(),
        'password': password,
        'role': role.wireValue,
      },
    );
    return AuthSession.fromJson(res);
  }

  @override
  Future<UserModel> fetchMe() async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/auth/me',
      category: DiagCategory.auth,
    );
    return UserModel.fromJson(
      Map<String, dynamic>.from((res['user'] as Map?) ?? const {}),
    );
  }

  @override
  Future<OtpChallengeResponse> requestOtp({
    required String phone,
    String purpose = 'identity_verify',
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/auth/otp/request',
      authenticated: false,
      category: DiagCategory.security,
      body: <String, dynamic>{'phone': phone.trim(), 'purpose': purpose},
    );
    return OtpChallengeResponse(
      sent: res['sent'] == true,
      expiresAt: ((res['expiresAt'] ?? 0) as num).toInt(),
      demoCode: res['demoCode']?.toString(),
    );
  }

  @override
  Future<OtpVerifyResult> verifyOtp({
    required String phone,
    required String code,
    String purpose = 'identity_verify',
  }) async {
    try {
      final res = await client.requestJson(
        method: 'POST',
        path: '/api/v1/auth/otp/verify',
        authenticated: false,
        category: DiagCategory.security,
        body: <String, dynamic>{
          'phone': phone.trim(),
          'code': code.trim(),
          'purpose': purpose,
        },
      );
      return OtpVerifyResult(
        verified: res['verified'] == true,
        message: (res['message'] ?? 'Identity verified').toString(),
        attemptsLeft: ((res['attemptsLeft'] ?? 4) as num).toInt(),
        lockedUntil: ((res['lockedUntil'] ?? 0) as num).toInt(),
      );
    } on ApiException catch (e) {
      final locked = e.statusCode == 423
          ? DateTime.now().millisecondsSinceEpoch + 60000
          : 0;
      final match = RegExp(r'(\d+)').firstMatch(e.messageAr);
      final attempts = e.statusCode == 423
          ? 0
          : (match != null ? int.tryParse(match.group(1)!) ?? 1 : 1);
      return OtpVerifyResult(
        verified: false,
        message: e.messageAr,
        attemptsLeft: attempts,
        lockedUntil: locked,
      );
    }
  }
}

class RemoteCustomerGateway implements CustomerCatalogAndOrderGateway {
  final P1HttpClient client;

  const RemoteCustomerGateway(this.client);

  @override
  Future<List<BranchModel>> listBranches() async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/branches',
      authenticated: false,
      category: DiagCategory.routing,
    );
    await client.config.writeJsonCache('branches', res);
    final raw = res['branches'];
    if (raw is! List) return const <BranchModel>[];
    return raw
        .map((e) => BranchModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<RoutingResolutionModel> resolveRoutingAndMenu({
    double? lat,
    double? lng,
    String? area,
    String? street,
    String? manualBranchId,
    List<CartOrderItemInput> items = const <CartOrderItemInput>[],
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/routing/resolve',
      authenticated: false,
      category: DiagCategory.routing,
      body: <String, dynamic>{
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        if (area != null && area.trim().isNotEmpty) 'area': area.trim(),
        if (street != null && street.trim().isNotEmpty) 'street': street.trim(),
        if (manualBranchId != null && manualBranchId.isNotEmpty)
          'manualBranchId': manualBranchId,
        if (items.isNotEmpty) 'items': items.map((e) => e.toJson()).toList(),
      },
    );
    await client.config.writeJsonCache('last_routing_menu', res);
    return RoutingResolutionModel.fromJson(res);
  }

  Future<RoutingResolutionModel?> loadCachedRoutingAndMenu() async {
    final cached = await client.config.readJsonCache('last_routing_menu');
    if (cached == null) return null;
    return RoutingResolutionModel.fromJson(cached);
  }

  @override
  Future<BranchMenuBundle> fetchBranchMenu(String branchId) async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/menu?branchId=${Uri.encodeQueryComponent(branchId)}',
      authenticated: false,
    );
    final branch = BranchModel.fromJson(
      Map<String, dynamic>.from((res['branch'] as Map?) ?? const {}),
    );
    final cats = (res['categories'] as List? ?? const [])
        .map((c) => CategoryModel.fromJson(Map<String, dynamic>.from(c as Map)))
        .toList();
    final items = (res['items'] as List? ?? const [])
        .map((i) => MenuItemModel.fromJson(Map<String, dynamic>.from(i as Map)))
        .toList();
    final vouchers = (res['vouchers'] as List? ?? const [])
        .map((v) => VoucherModel.fromJson(Map<String, dynamic>.from(v as Map)))
        .toList();
    return BranchMenuBundle(
      branch: branch,
      categories: cats,
      items: items,
      vouchers: vouchers,
    );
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
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/orders',
      category: DiagCategory.order,
      extraHeaders: <String, String>{'Idempotency-Key': idempotencyKey},
      body: <String, dynamic>{
        'idempotencyKey': idempotencyKey,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        'label': label,
        'area': area,
        'street': street,
        if (manualBranchId != null && manualBranchId.isNotEmpty)
          'manualBranchId': manualBranchId,
        if (voucherCode != null && voucherCode.isNotEmpty)
          'voucherCode': voucherCode,
        'customerNote': customerNote,
        'items': items.map((e) => e.toJson()).toList(),
      },
    );
    return OrderModel.fromJson(
      Map<String, dynamic>.from((res['order'] as Map?) ?? const {}),
    );
  }

  @override
  Future<List<OrderModel>> listMyOrders() async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/orders',
      category: DiagCategory.order,
    );
    await client.config.writeJsonCache('customer_orders', res);
    final raw = res['orders'];
    if (raw is! List) return const <OrderModel>[];
    return raw
        .map((e) => OrderModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<OrderModel> getOrderDetail(String orderId) async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/orders/$orderId',
      category: DiagCategory.order,
    );
    return OrderModel.fromJson(
      Map<String, dynamic>.from((res['order'] as Map?) ?? const {}),
    );
  }

  @override
  Future<List<AppNotificationModel>> listNotifications() async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/notifications',
    );
    final raw = res['notifications'];
    if (raw is! List) return const <AppNotificationModel>[];
    return raw
        .map((e) => AppNotificationModel.fromJson(
              Map<String, dynamic>.from(e as Map),
            ))
        .toList();
  }

  @override
  Future<void> markNotificationsRead() async {
    await client.requestJson(
      method: 'POST',
      path: '/api/v1/notifications/read-all',
    );
  }
}

class RemoteBranchGateway implements BranchOperationsGateway {
  final P1HttpClient client;

  const RemoteBranchGateway(this.client);

  @override
  Future<List<BranchModel>> listBranches() async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/branches',
      authenticated: false,
    );
    final raw = res['branches'];
    if (raw is! List) return const <BranchModel>[];
    return raw
        .map((e) => BranchModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<List<OrderModel>> listBranchOrders({
    String? branchId,
    String? status,
  }) async {
    final params = <String>[
      if (branchId != null && branchId.isNotEmpty)
        'branchId=${Uri.encodeQueryComponent(branchId)}',
      if (status != null && status.isNotEmpty)
        'status=${Uri.encodeQueryComponent(status)}',
    ];
    final qs = params.isEmpty ? '' : '?${params.join('&')}';
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/orders$qs',
      category: DiagCategory.order,
    );
    final raw = res['orders'];
    if (raw is! List) return const <OrderModel>[];
    return raw
        .map((e) => OrderModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<OrderModel> getOrderDetail(String orderId) async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/orders/$orderId',
      category: DiagCategory.order,
    );
    return OrderModel.fromJson(
      Map<String, dynamic>.from((res['order'] as Map?) ?? const {}),
    );
  }

  @override
  Future<BranchAcceptResult> acceptOrder(String orderId) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/orders/$orderId/accept',
      category: DiagCategory.order,
    );
    return BranchAcceptResult(
      order: OrderModel.fromJson(
        Map<String, dynamic>.from((res['order'] as Map?) ?? const {}),
      ),
      receipt: ThermalReceiptModel.fromJson(
        Map<String, dynamic>.from((res['receipt'] as Map?) ?? const {}),
      ),
    );
  }

  @override
  Future<OrderModel> markOrderReady(String orderId) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/orders/$orderId/ready',
      category: DiagCategory.order,
    );
    return OrderModel.fromJson(
      Map<String, dynamic>.from((res['order'] as Map?) ?? const {}),
    );
  }

  @override
  Future<OrderModel> transferOrder({
    required String orderId,
    required String targetBranchId,
    required String reason,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/orders/$orderId/transfer',
      category: DiagCategory.routing,
      body: <String, dynamic>{
        'targetBranchId': targetBranchId,
        'reason': reason,
      },
    );
    return OrderModel.fromJson(
      Map<String, dynamic>.from((res['order'] as Map?) ?? const {}),
    );
  }

  @override
  Future<BranchModel> updateBranchStatus({
    required String branchId,
    bool? isOpen,
    int? maxActiveOrders,
    String? printerIp,
    int? printerPort,
  }) async {
    final res = await client.requestJson(
      method: 'PATCH',
      path: '/api/v1/branches/$branchId/status',
      body: <String, dynamic>{
        if (isOpen != null) 'isOpen': isOpen,
        if (maxActiveOrders != null) 'maxActiveOrders': maxActiveOrders,
        if (printerIp != null) 'printerIp': printerIp,
        if (printerPort != null) 'printerPort': printerPort,
      },
    );
    return BranchModel.fromJson(
      Map<String, dynamic>.from((res['branch'] as Map?) ?? const {}),
    );
  }

  @override
  Future<BranchMenuBundle> fetchBranchFullMenu(String branchId) async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/menu?branchId=${Uri.encodeQueryComponent(branchId)}&includeUnavailable=1',
      authenticated: false,
    );
    final branch = BranchModel.fromJson(
      Map<String, dynamic>.from((res['branch'] as Map?) ?? const {}),
    );
    final cats = (res['categories'] as List? ?? const [])
        .map((c) => CategoryModel.fromJson(Map<String, dynamic>.from(c as Map)))
        .toList();
    final items = (res['items'] as List? ?? const [])
        .map((i) => MenuItemModel.fromJson(Map<String, dynamic>.from(i as Map)))
        .toList();
    final vouchers = (res['vouchers'] as List? ?? const [])
        .map((v) => VoucherModel.fromJson(Map<String, dynamic>.from(v as Map)))
        .toList();
    return BranchMenuBundle(
      branch: branch,
      categories: cats,
      items: items,
      vouchers: vouchers,
    );
  }

  @override
  Future<MenuItemModel> updateItemControl({
    required String branchId,
    required String itemId,
    bool? isAvailable,
    int? requestOverridePricePiasters,
    bool clearOverridePrice = false,
  }) async {
    final body = <String, dynamic>{
      if (isAvailable != null) 'isAvailable': isAvailable,
      if (clearOverridePrice)
        'requestOverridePricePiasters': null
      else if (requestOverridePricePiasters != null)
        'requestOverridePricePiasters': requestOverridePricePiasters,
    };
    final res = await client.requestJson(
      method: 'PATCH',
      path: '/api/v1/branches/$branchId/items/$itemId',
      body: body,
    );
    return MenuItemModel.fromJson(
      Map<String, dynamic>.from((res['item'] as Map?) ?? const {}),
    );
  }
}

class RemoteOwnerAdminGateway implements OwnerAdminGateway {
  final P1HttpClient client;

  const RemoteOwnerAdminGateway(this.client);

  @override
  Future<OwnerDashboardModel> fetchDashboard() async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/admin/dashboard',
    );
    return OwnerDashboardModel.fromJson(res);
  }

  @override
  Future<BranchModel> createBranch({
    required String nameAr,
    required String addressAr,
    required double lat,
    required double lng,
    required List<String> zones,
    required int deliveryFeePiasters,
    int maxActiveOrders = 25,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/branches',
      body: <String, dynamic>{
        'nameAr': nameAr,
        'addressAr': addressAr,
        'lat': lat,
        'lng': lng,
        'zones': zones,
        'deliveryFeePiasters': deliveryFeePiasters,
        'maxActiveOrders': maxActiveOrders,
      },
    );
    return BranchModel.fromJson(
      Map<String, dynamic>.from((res['branch'] as Map?) ?? const {}),
    );
  }

  @override
  Future<String> createMenuItem({
    required String categoryId,
    required String nameAr,
    required String descriptionAr,
    required int basePricePiasters,
    String? branchOnlyId,
    String? imageUrl,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/admin/menu-items',
      body: <String, dynamic>{
        'categoryId': categoryId,
        'nameAr': nameAr,
        'descriptionAr': descriptionAr,
        'basePricePiasters': basePricePiasters,
        if (branchOnlyId != null && branchOnlyId.isNotEmpty)
          'branchOnlyId': branchOnlyId,
        if (imageUrl != null && imageUrl.isNotEmpty) 'imageUrl': imageUrl,
      },
    );
    return (res['itemId'] ?? '').toString();
  }

  @override
  Future<MenuItemModel> decidePriceOverride({
    required String branchId,
    required String itemId,
    required bool approve,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/admin/price-overrides/$branchId/$itemId/decision',
      body: <String, dynamic>{'approve': approve},
    );
    return MenuItemModel.fromJson(
      Map<String, dynamic>.from((res['item'] as Map?) ?? const {}),
    );
  }
}

class RemoteCourierGateway implements CourierOperationsGateway {
  final P1HttpClient client;

  const RemoteCourierGateway(this.client);

  @override
  Future<UserModel> updatePresence({
    required bool isOnline,
    double? lat,
    double? lng,
  }) async {
    final res = await client.requestJson(
      method: 'PATCH',
      path: '/api/v1/courier/status',
      body: <String, dynamic>{
        'isOnline': isOnline,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
      },
    );
    return UserModel.fromJson(
      Map<String, dynamic>.from((res['user'] as Map?) ?? const {}),
    );
  }

  @override
  Future<List<OrderModel>> listReadyOrders({double? lat, double? lng}) async {
    final qs = (lat != null && lng != null) ? '?lat=$lat&lng=$lng' : '';
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/courier/ready-orders$qs',
      category: DiagCategory.order,
    );
    final raw = res['orders'];
    if (raw is! List) return const <OrderModel>[];
    return raw
        .map((e) => OrderModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<List<OrderModel>> listMyCourierOrders() async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/orders',
      category: DiagCategory.order,
    );
    final raw = res['orders'];
    if (raw is! List) return const <OrderModel>[];
    return raw
        .map((e) => OrderModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<OrderModel> pickupOrder(String orderId) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/courier/orders/$orderId/pickup',
      category: DiagCategory.order,
    );
    return OrderModel.fromJson(
      Map<String, dynamic>.from((res['order'] as Map?) ?? const {}),
    );
  }

  @override
  Future<OrderModel> deliverOrderWithPin({
    required String orderId,
    required String pin,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/courier/orders/$orderId/deliver',
      category: DiagCategory.security,
      body: <String, dynamic>{'pin': pin.trim()},
    );
    return OrderModel.fromJson(
      Map<String, dynamic>.from((res['order'] as Map?) ?? const {}),
    );
  }

  @override
  Future<CourierCashSummaryModel> fetchCashSummary() async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/courier/cash-summary',
    );
    return CourierCashSummaryModel.fromJson(res);
  }

  @override
  Future<CourierCashSummaryModel> submitSettlement({String notes = ''}) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/courier/settlements',
      body: <String, dynamic>{'notes': notes},
    );
    return CourierCashSummaryModel.fromJson(res);
  }
}
