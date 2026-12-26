import '../models/domain_models.dart';

class ServerHealthStatus {
  final bool ok;
  final String service;
  final int branchesCount;
  final int latencyMs;
  final String? errorAr;

  const ServerHealthStatus({
    required this.ok,
    required this.service,
    required this.branchesCount,
    required this.latencyMs,
    this.errorAr,
  });
}

class OtpChallengeResponse {
  final bool sent;
  final int expiresAt;
  final String? demoCode;

  const OtpChallengeResponse({
    required this.sent,
    required this.expiresAt,
    this.demoCode,
  });
}

class OtpVerifyResult {
  final bool verified;
  final String message;
  final int attemptsLeft;
  final int lockedUntil;

  const OtpVerifyResult({
    required this.verified,
    required this.message,
    required this.attemptsLeft,
    required this.lockedUntil,
  });
}

/// SOLID Interface Segregation Principle (ISP):
/// Separate role-specific contracts so each app depends ONLY on its own capabilities.
abstract class AuthGateway {
  Future<ServerHealthStatus> checkServerHealth();

  Future<AuthSession> login({
    required String phone,
    required String password,
    List<UserRole>? expectedRoles,
  });

  Future<AuthSession> register({
    required String name,
    required String phone,
    required String password,
    required UserRole role,
  });

  Future<UserModel> fetchMe();

  Future<OtpChallengeResponse> requestOtp({
    required String phone,
    String purpose = 'identity_verify',
  });

  Future<OtpVerifyResult> verifyOtp({
    required String phone,
    required String code,
    String purpose = 'identity_verify',
  });
}

class CartOrderItemInput {
  final String itemId;
  final int qty;
  final List<String> selectedOptions;

  const CartOrderItemInput({
    required this.itemId,
    required this.qty,
    this.selectedOptions = const <String>[],
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'itemId': itemId,
        'qty': qty,
        'selectedOptions': selectedOptions,
      };
}

abstract class CustomerCatalogAndOrderGateway {
  Future<List<BranchModel>> listBranches();

  Future<RoutingResolutionModel> resolveRoutingAndMenu({
    double? lat,
    double? lng,
    String? area,
    String? street,
    String? manualBranchId,
    List<CartOrderItemInput> items = const <CartOrderItemInput>[],
  });

  Future<BranchMenuBundle> fetchBranchMenu(String branchId);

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
  });

  Future<List<OrderModel>> listMyOrders();

  Future<OrderModel> getOrderDetail(String orderId);

  Future<List<AppNotificationModel>> listNotifications();

  Future<void> markNotificationsRead();
}

class BranchAcceptResult {
  final OrderModel order;
  final ThermalReceiptModel receipt;

  const BranchAcceptResult({required this.order, required this.receipt});
}

abstract class BranchOperationsGateway {
  Future<List<BranchModel>> listBranches();

  Future<List<OrderModel>> listBranchOrders({String? branchId, String? status});

  Future<OrderModel> getOrderDetail(String orderId);

  Future<BranchAcceptResult> acceptOrder(String orderId);

  Future<OrderModel> markOrderReady(String orderId);

  Future<OrderModel> transferOrder({
    required String orderId,
    required String targetBranchId,
    required String reason,
  });

  Future<BranchModel> updateBranchStatus({
    required String branchId,
    bool? isOpen,
    int? maxActiveOrders,
    String? printerIp,
    int? printerPort,
  });

  Future<BranchMenuBundle> fetchBranchFullMenu(String branchId);

  Future<MenuItemModel> updateItemControl({
    required String branchId,
    required String itemId,
    bool? isAvailable,
    int? requestOverridePricePiasters,
    bool clearOverridePrice = false,
  });
}

abstract class OwnerAdminGateway {
  Future<OwnerDashboardModel> fetchDashboard();

  Future<BranchModel> createBranch({
    required String nameAr,
    required String addressAr,
    required double lat,
    required double lng,
    required List<String> zones,
    required int deliveryFeePiasters,
    int maxActiveOrders = 25,
  });

  Future<String> createMenuItem({
    required String categoryId,
    required String nameAr,
    required String descriptionAr,
    required int basePricePiasters,
    String? branchOnlyId,
    String? imageUrl,
  });

  Future<MenuItemModel> decidePriceOverride({
    required String branchId,
    required String itemId,
    required bool approve,
  });
}

abstract class CourierOperationsGateway {
  Future<UserModel> updatePresence({
    required bool isOnline,
    double? lat,
    double? lng,
  });

  Future<List<OrderModel>> listReadyOrders({double? lat, double? lng});

  Future<List<OrderModel>> listMyCourierOrders();

  Future<OrderModel> pickupOrder(String orderId);

  Future<OrderModel> deliverOrderWithPin({
    required String orderId,
    required String pin,
  });

  Future<CourierCashSummaryModel> fetchCashSummary();

  Future<CourierCashSummaryModel> submitSettlement({String notes = ''});
}
