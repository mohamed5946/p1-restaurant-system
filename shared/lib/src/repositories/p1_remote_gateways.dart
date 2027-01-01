import 'dart:typed_data';
import '../contracts/courier_registration_code.dart';
import '../contracts/location_models.dart';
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
        service: (res['service'] ?? 'qadora-restaurant-api').toString(),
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
    String? branchId,
    String? courierRegistrationCode,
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
        if (branchId != null && branchId.trim().isNotEmpty)
          'branchId': branchId.trim(),
        if (courierRegistrationCode != null &&
            courierRegistrationCode.trim().isNotEmpty)
          'courierRegistrationCode': courierRegistrationCode.trim(),
      },
    );
    return AuthSession.fromJson(res);
  }

  @override
  Future<List<BranchModel>> listRegistrationBranches() async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/branches',
      authenticated: false,
      useEtagCache: true,
      category: DiagCategory.routing,
    );
    final raw = res['branches'];
    if (raw is! List) return const <BranchModel>[];
    return raw
        .map((e) => BranchModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<AuthSession> bootstrapFirstOwner({
    required String name,
    required String phone,
    required String password,
    required String bootstrapSecret,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/auth/bootstrap-owner',
      authenticated: false,
      category: DiagCategory.security,
      body: <String, dynamic>{
        'name': name.trim(),
        'phone': phone.trim(),
        'password': password,
        'bootstrapSecret': bootstrapSecret.trim(),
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
    return OtpChallengeResponse.fromJson(res);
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
        verifiedUntil: ((res['verifiedUntil'] ?? 0) as num).toInt(),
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

class RemoteCourierRegistrationCodeGateway
    implements CourierRegistrationCodeGateway {
  final P1HttpClient client;

  const RemoteCourierRegistrationCodeGateway(this.client);

  @override
  Future<CourierRegistrationCode> fetchCourierRegistrationCode({
    required String branchId,
  }) async {
    // The reply carries the live code: never cached, never logged (the
    // HTTP client logs only method/path/status, and the redactor scrubs
    // courierRegistrationCode/code fields as a second line of defence).
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/admin/courier-registration-code'
          '?branchId=${Uri.encodeQueryComponent(branchId)}',
      category: DiagCategory.security,
    );
    return CourierRegistrationCode.fromJson(res);
  }
}

class RemoteRealtimeEventsGateway implements RealtimeEventsGateway {
  final P1HttpClient client;

  const RemoteRealtimeEventsGateway(this.client);

  @override
  Future<RealtimeFeedModel> fetchEventsFeed({required int sinceSeq}) async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/events/feed?since=$sinceSeq',
      category: DiagCategory.network,
    );
    return RealtimeFeedModel.fromJson(res);
  }

  @override
  Future<void> registerPushDeviceToken({
    required String token,
    String platform = 'android',
  }) async {
    await client.requestJson(
      method: 'POST',
      path: '/api/v1/push/register-token',
      body: <String, dynamic>{
        'token': token.trim(),
        'platform': platform,
      },
    );
  }

  @override
  Future<void> unregisterPushDeviceToken({
    required String token,
    String platform = 'android',
  }) async {
    await client.requestJson(
      method: 'DELETE',
      path: '/api/v1/push/register-token',
      body: <String, dynamic>{
        'token': token.trim(),
        'platform': platform,
      },
    );
  }
}

/// Cache keys for authenticated payloads are scoped to the account so a
/// shared device never shows the previous user's orders/dashboard.
String _userScopedKey(P1HttpClient client, String base) =>
    '${base}_${client.config.currentUser?.id ?? 'anon'}';

List<OrderModel> _parseOrders(Map<String, dynamic> res) {
  final raw = res['orders'];
  if (raw is! List) return const <OrderModel>[];
  return raw
      .map((e) => OrderModel.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();
}

OrderModel _parseOrder(Map<String, dynamic> res) {
  final nested = res['order'];
  return OrderModel.fromJson(
    nested is Map ? Map<String, dynamic>.from(nested) : res,
  );
}

Map<String, dynamic> _locationChangeBody({
  required GeoPoint point,
  required String label,
  required String area,
  required String street,
  required String landmark,
}) =>
    <String, dynamic>{
      'lat': point.lat,
      'lng': point.lng,
      if (point.accuracyMeters != null)
        'accuracyMeters': point.accuracyMeters,
      'label': label.trim(),
      'area': area.trim(),
      'street': street.trim(),
      'landmark': landmark.trim(),
      // Address snapshot aliases the server may store verbatim.
      'address': <String, dynamic>{
        'label': label.trim(),
        'area': area.trim(),
        'street': street.trim(),
        'landmark': landmark.trim(),
        'lat': point.lat,
        'lng': point.lng,
      },
    };

List<BranchModel> _parseBranches(Map<String, dynamic> res) {
  final raw = res['branches'];
  if (raw is! List) return const <BranchModel>[];
  return raw
      .map((e) => BranchModel.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();
}

BranchMenuBundle _parseMenuBundle(Map<String, dynamic> res) {
  return BranchMenuBundle(
    branch: BranchModel.fromJson(
      Map<String, dynamic>.from((res['branch'] as Map?) ?? const {}),
    ),
    categories: (res['categories'] as List? ?? const [])
        .map((c) => CategoryModel.fromJson(Map<String, dynamic>.from(c as Map)))
        .toList(),
    items: (res['items'] as List? ?? const [])
        .map((i) => MenuItemModel.fromJson(Map<String, dynamic>.from(i as Map)))
        .toList(),
    vouchers: (res['vouchers'] as List? ?? const [])
        .map((v) => VoucherModel.fromJson(Map<String, dynamic>.from(v as Map)))
        .toList(),
  );
}

class RemoteCustomerGateway implements CustomerCatalogAndOrderGateway {
  final P1HttpClient client;
  String _lastLocationQuoteId = '';

  RemoteCustomerGateway(this.client);

  @override
  Future<List<BranchModel>> listBranches() async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/branches',
      authenticated: false,
      useEtagCache: true,
      category: DiagCategory.routing,
    );
    await client.config.writeTimestampedJsonCache('branches', res);
    final raw = res['branches'];
    if (raw is! List) return const <BranchModel>[];
    return raw
        .map((e) => BranchModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<List<CategoryModel>> listCategories() async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/categories',
      authenticated: false,
      useEtagCache: true,
    );
    await client.config.writeTimestampedJsonCache('categories', res);
    final raw = res['categories'];
    if (raw is! List) return const <CategoryModel>[];
    return raw
        .map((e) => CategoryModel.fromJson(Map<String, dynamic>.from(e as Map)))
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
    await client.config.writeTimestampedJsonCache('last_routing_menu', res);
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
      useEtagCache: true,
    );
    await client.config.writeTimestampedJsonCache('menu_$branchId', res);
    return _parseMenuBundle(res);
  }

  /// Stale-while-revalidate snapshots: render instantly, refresh behind.
  Future<List<BranchModel>?> loadCachedBranches() async {
    final cached = await client.config.readJsonCache('branches');
    return cached == null ? null : _parseBranches(cached);
  }

  Future<List<CategoryModel>?> loadCachedCategories() async {
    final cached = await client.config.readJsonCache('categories');
    if (cached == null) return null;
    final raw = cached['categories'];
    if (raw is! List) return null;
    return raw
        .map((e) => CategoryModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<BranchMenuBundle?> loadCachedBranchMenu(String branchId) async {
    final cached = await client.config.readJsonCache('menu_$branchId');
    return cached == null ? null : _parseMenuBundle(cached);
  }

  Future<List<OrderModel>?> loadCachedMyOrders() async {
    final cached = await client.config
        .readJsonCache(_userScopedKey(client, 'customer_orders'));
    return cached == null ? null : _parseOrders(cached);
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
        if (landmark.trim().isNotEmpty) 'landmark': landmark.trim(),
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
  Future<OrderModel> cancelOrder({
    required String orderId,
    String? reason,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/orders/$orderId/cancel',
      category: DiagCategory.order,
      body: <String, dynamic>{
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    return OrderModel.fromJson(
      Map<String, dynamic>.from((res['order'] as Map?) ?? const {}),
    );
  }

  @override
  Future<OrderLocationQuote> quoteOrderLocationChange({
    required String orderId,
    required GeoPoint point,
    required String label,
    required String area,
    required String street,
    String landmark = '',
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/orders/$orderId/location/quote',
      category: DiagCategory.order,
      body: _locationChangeBody(
        point: point,
        label: label,
        area: area,
        street: street,
        landmark: landmark,
      ),
    );
    final quote = OrderLocationQuote.fromJson(res);
    _lastLocationQuoteId = quote.quoteId;
    return quote;
  }

  @override
  Future<OrderModel> confirmOrderLocationChange({
    required String orderId,
    required GeoPoint point,
    required String label,
    required String area,
    required String street,
    String landmark = '',
    required bool acceptExtraFee,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/orders/$orderId/location/confirm',
      category: DiagCategory.order,
      body: <String, dynamic>{
        ..._locationChangeBody(
          point: point,
          label: label,
          area: area,
          street: street,
          landmark: landmark,
        ),
        'acceptExtraFee': acceptExtraFee,
        if (_lastLocationQuoteId.isNotEmpty) 'quoteId': _lastLocationQuoteId,
      },
    );
    return _parseOrder(res);
  }

  @override
  Future<List<OrderModel>> listMyOrders() async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/orders',
      category: DiagCategory.order,
    );
    await client.config.writeTimestampedJsonCache(
      _userScopedKey(client, 'customer_orders'),
      res,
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
      useEtagCache: true,
    );
    await client.config.writeTimestampedJsonCache('branches', res);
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
    await client.config.writeTimestampedJsonCache(
      _userScopedKey(client, 'branch_orders_${branchId ?? 'all'}'),
      res,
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
  Future<OrderModel> confirmReturnedOrder(String orderId) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/orders/$orderId/confirm-return',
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
  Future<OrderModel> decideOrderLocationChange({
    required String orderId,
    required bool approve,
    String reason = '',
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/admin/orders/$orderId/location-change/'
          '${approve ? 'approve' : 'reject'}',
      category: DiagCategory.order,
      body: <String, dynamic>{
        if (reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    return _parseOrder(res);
  }

  @override
  Future<OrderModel> overrideDeliveryGeofence({
    required String orderId,
    required String reason,
    required String pin,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/admin/orders/$orderId/deliver-override',
      category: DiagCategory.security,
      body: <String, dynamic>{'reason': reason.trim(), 'pin': pin.trim()},
    );
    return _parseOrder(res);
  }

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
  }) async {
    final res = await client.requestJson(
      method: 'PATCH',
      path: '/api/v1/branches/$branchId/status',
      body: <String, dynamic>{
        if (nameAr != null) 'nameAr': nameAr,
        if (addressAr != null) 'addressAr': addressAr,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        if (zones != null) 'zones': zones,
        if (deliveryFeePiasters != null) 'deliveryFeePiasters': deliveryFeePiasters,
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
      useEtagCache: true,
    );
    await client.config
        .writeTimestampedJsonCache('branch_menu_$branchId', res);
    return _parseMenuBundle(res);
  }

  Future<List<OrderModel>?> loadCachedBranchOrders({String? branchId}) async {
    final cached = await client.config.readJsonCache(
      _userScopedKey(client, 'branch_orders_${branchId ?? 'all'}'),
    );
    return cached == null ? null : _parseOrders(cached);
  }

  Future<BranchMenuBundle?> loadCachedBranchFullMenu(String branchId) async {
    final cached =
        await client.config.readJsonCache('branch_menu_$branchId');
    return cached == null ? null : _parseMenuBundle(cached);
  }

  Future<List<BranchModel>?> loadCachedBranches() async {
    final cached = await client.config.readJsonCache('branches');
    return cached == null ? null : _parseBranches(cached);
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

  @override
  Future<MenuItemModel> updateChoiceAvailability({
    required String branchId,
    required String itemId,
    required String choiceId,
    required bool isAvailable,
  }) async {
    final res = await client.requestJson(
      method: 'PATCH',
      path: '/api/v1/branches/$branchId/items/$itemId/choices/$choiceId',
      body: <String, dynamic>{'isAvailable': isAvailable},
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
    await client.config.writeTimestampedJsonCache(
      _userScopedKey(client, 'owner_dashboard'),
      res,
    );
    return OwnerDashboardModel.fromJson(res);
  }

  Future<OwnerDashboardModel?> loadCachedDashboard() async {
    final cached = await client.config
        .readJsonCache(_userScopedKey(client, 'owner_dashboard'));
    return cached == null ? null : OwnerDashboardModel.fromJson(cached);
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
    String printerIp = '',
    int printerPort = 9100,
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
        'printerIp': printerIp,
        'printerPort': printerPort,
      },
    );
    return BranchModel.fromJson(
      Map<String, dynamic>.from((res['branch'] as Map?) ?? const {}),
    );
  }

  @override
  Future<List<UserModel>> listStaffAccounts() async {
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/admin/staff',
    );
    await client.config.writeTimestampedJsonCache(
      _userScopedKey(client, 'admin_staff'),
      res,
    );
    final raw = res['staff'];
    if (raw is! List) return const <UserModel>[];
    return raw
        .map((e) => UserModel.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<UserModel> createStaffAccount({
    required String name,
    required String phone,
    required String password,
    required UserRole role,
    String? branchId,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/admin/staff',
      body: <String, dynamic>{
        'name': name,
        'phone': phone,
        'password': password,
        'role': role.wireValue,
        if (branchId != null && branchId.isNotEmpty) 'branchId': branchId,
      },
    );
    return UserModel.fromJson(
      Map<String, dynamic>.from((res['user'] as Map?) ?? const {}),
    );
  }

  @override
  Future<CategoryModel> createCategory({
    required String nameAr,
    String? nameEn,
    String iconKey = 'tagine',
    String tintHex = '#5E2299',
    int? sortOrder,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/admin/categories',
      body: <String, dynamic>{
        'nameAr': nameAr,
        if (nameEn != null && nameEn.trim().isNotEmpty) 'nameEn': nameEn.trim(),
        'iconKey': iconKey,
        'tintHex': tintHex,
        if (sortOrder != null) 'sortOrder': sortOrder,
      },
    );
    return CategoryModel.fromJson(
      Map<String, dynamic>.from((res['category'] as Map?) ?? const {}),
    );
  }

  @override
  Future<AdminCatalogBundle> listAdminMenuItems({String? branchId}) async {
    final qs = (branchId != null && branchId.isNotEmpty)
        ? '?branchId=${Uri.encodeQueryComponent(branchId)}'
        : '';
    final res = await client.requestJson(
      method: 'GET',
      path: '/api/v1/admin/menu-items$qs',
    );
    await client.config.writeTimestampedJsonCache(
      _userScopedKey(client, 'admin_menu_${branchId ?? 'all'}'),
      res,
    );
    final cats = (res['categories'] as List? ?? const [])
        .map((c) => CategoryModel.fromJson(Map<String, dynamic>.from(c as Map)))
        .toList();
    final items = (res['items'] as List? ?? const [])
        .map((i) => MenuItemModel.fromJson(Map<String, dynamic>.from(i as Map)))
        .toList();
    return AdminCatalogBundle(categories: cats, items: items);
  }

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
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/admin/menu-items',
      body: <String, dynamic>{
        'categoryId': categoryId,
        'nameAr': nameAr,
        if (nameEn.trim().isNotEmpty) 'nameEn': nameEn.trim(),
        'descriptionAr': descriptionAr,
        if (descriptionEn.trim().isNotEmpty) 'descriptionEn': descriptionEn.trim(),
        'ingredientsAr': ingredientsAr,
        'basePricePiasters': basePricePiasters,
        'calories': calories,
        'prepMinutes': prepMinutes,
        'rating': rating,
        'imageUrl': imageUrl,
        'forYou': forYou,
        'branchOnlyId':
            (branchOnlyId != null && branchOnlyId.isNotEmpty) ? branchOnlyId : null,
        'sortOrder': sortOrder,
        'isActive': isActive,
        'options': options.map((g) => g.toJson()).toList(),
      },
    );
    return MenuItemModel.fromJson(
      Map<String, dynamic>.from((res['item'] as Map?) ?? const {}),
    );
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
    final res = await client.requestJson(
      method: 'PATCH',
      path: '/api/v1/admin/menu-items/$itemId',
      body: <String, dynamic>{
        if (categoryId != null) 'categoryId': categoryId,
        if (nameAr != null) 'nameAr': nameAr,
        if (nameEn != null) 'nameEn': nameEn,
        if (descriptionAr != null) 'descriptionAr': descriptionAr,
        if (descriptionEn != null) 'descriptionEn': descriptionEn,
        if (ingredientsAr != null) 'ingredientsAr': ingredientsAr,
        if (basePricePiasters != null) 'basePricePiasters': basePricePiasters,
        if (calories != null) 'calories': calories,
        if (prepMinutes != null) 'prepMinutes': prepMinutes,
        if (rating != null) 'rating': rating,
        if (imageUrl != null) 'imageUrl': imageUrl,
        if (forYou != null) 'forYou': forYou,
        if (clearBranchOnly)
          'branchOnlyId': null
        else if (branchOnlyId != null)
          'branchOnlyId': branchOnlyId,
        if (sortOrder != null) 'sortOrder': sortOrder,
        if (isActive != null) 'isActive': isActive,
        if (options != null) 'options': options.map((g) => g.toJson()).toList(),
      },
    );
    return MenuItemModel.fromJson(
      Map<String, dynamic>.from((res['item'] as Map?) ?? const {}),
    );
  }

  @override
  Future<UploadedMediaModel> uploadProductImage({
    required Uint8List bytes,
    String mimeType = 'image/webp',
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/media/upload',
      rawBytes: bytes,
      contentTypeOverride: mimeType,
      timeout: const Duration(seconds: 20),
    );
    return UploadedMediaModel.fromJson(res);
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
    await client.config.writeTimestampedJsonCache(
      _userScopedKey(client, 'courier_ready_orders'),
      res,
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
    await client.config.writeTimestampedJsonCache(
      _userScopedKey(client, 'courier_my_orders'),
      res,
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
    double? lat,
    double? lng,
    double? accuracyMeters,
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/courier/orders/$orderId/deliver',
      category: DiagCategory.security,
      body: <String, dynamic>{
        'pin': pin.trim(),
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        if (accuracyMeters != null) 'accuracyMeters': accuracyMeters,
        if (lat != null && lng != null)
          'courierLocation': <String, dynamic>{
            'lat': lat,
            'lng': lng,
            if (accuracyMeters != null) 'accuracyMeters': accuracyMeters,
          },
      },
    );
    return OrderModel.fromJson(
      Map<String, dynamic>.from((res['order'] as Map?) ?? const {}),
    );
  }

  @override
  Future<OrderModel> reportDeliveryFailed({
    required String orderId,
    required String reason,
    String note = '',
  }) async {
    final res = await client.requestJson(
      method: 'POST',
      path: '/api/v1/courier/orders/$orderId/fail-delivery',
      category: DiagCategory.order,
      body: <String, dynamic>{
        'reason': reason.trim(),
        'note': note.trim(),
      },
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
    await client.config.writeTimestampedJsonCache(
      _userScopedKey(client, 'courier_cash_summary'),
      res,
    );
    return CourierCashSummaryModel.fromJson(res);
  }

  Future<List<OrderModel>?> loadCachedReadyOrders() async {
    final cached = await client.config
        .readJsonCache(_userScopedKey(client, 'courier_ready_orders'));
    return cached == null ? null : _parseOrders(cached);
  }

  Future<List<OrderModel>?> loadCachedMyOrders() async {
    final cached = await client.config
        .readJsonCache(_userScopedKey(client, 'courier_my_orders'));
    return cached == null ? null : _parseOrders(cached);
  }

  Future<CourierCashSummaryModel?> loadCachedCashSummary() async {
    final cached = await client.config
        .readJsonCache(_userScopedKey(client, 'courier_cash_summary'));
    return cached == null ? null : CourierCashSummaryModel.fromJson(cached);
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
