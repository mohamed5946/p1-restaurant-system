import 'dart:typed_data';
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

/// Build-time test-mode guard. Trial builds pass
/// `--dart-define=QADORA_TEST_MODE=true` (or QADORA_ENV=test); production
/// builds never do, so a demo OTP code can never render in real mode even
/// if a server response mistakenly includes one.
const bool kQadoraTestModeBuild =
    bool.fromEnvironment('QADORA_TEST_MODE') ||
        String.fromEnvironment('QADORA_ENV') == 'test';

class OtpChallengeResponse {
  final bool sent;
  final int expiresAt;
  final String? demoCode;

  /// Server-declared delivery channel: 'test' | 'whatsapp_reverse' |
  /// 'whatsapp' | 'sms' | 'none' (provider-ready, may be absent).
  final String? channel;
  final bool testMode;

  /// Reverse-WhatsApp: restaurant number + challenge text the user sends
  /// from their own number to prove ownership (no outbound SMS cost).
  final String? whatsappNumber;
  final String? whatsappMessage;

  const OtpChallengeResponse({
    required this.sent,
    required this.expiresAt,
    this.demoCode,
    this.channel,
    this.testMode = false,
    this.whatsappNumber,
    this.whatsappMessage,
  });

  factory OtpChallengeResponse.fromJson(Map<String, dynamic> res) {
    String? str(List<String> keys) {
      for (final k in keys) {
        final v = res[k]?.toString().trim();
        if (v != null && v.isNotEmpty) return v;
      }
      return null;
    }

    final mode = str(const ['mode', 'environment', 'env'])?.toLowerCase();
    return OtpChallengeResponse(
      sent: res['sent'] == true,
      expiresAt: ((res['expiresAt'] ?? 0) as num).toInt(),
      demoCode: str(const ['demoCode', 'testCode', 'otpHint']),
      channel: str(const ['channel', 'deliveryChannel', 'otpChannel']),
      testMode: res['testMode'] == true ||
          res['demo'] == true ||
          mode == 'test' ||
          mode == 'demo',
      whatsappNumber: str(const [
        'whatsappNumber',
        'waNumber',
        'reverseWhatsappNumber',
        'restaurantWhatsapp',
      ]),
      whatsappMessage: str(const [
        'whatsappMessage',
        'challengeText',
        'reverseWhatsappMessage',
      ]),
    );
  }

  bool get hasReverseWhatsapp =>
      (whatsappNumber ?? '').trim().isNotEmpty;

  /// The only code the UI may display: server test mode AND a test build.
  String? visibleDemoCode({bool allowTestMode = kQadoraTestModeBuild}) {
    if (!allowTestMode) return null;
    if (!testMode && channel != 'test' && channel != 'demo') {
      // A demoCode field alone still means the server is in hint/test
      // mode; a production server never sends the field at all.
      if (demoCode == null) return null;
    }
    final code = demoCode?.trim() ?? '';
    return code.isEmpty ? null : code;
  }
}

class OtpVerifyResult {
  final bool verified;
  final String message;
  final int attemptsLeft;
  final int lockedUntil;
  final int verifiedUntil;

  const OtpVerifyResult({
    required this.verified,
    required this.message,
    required this.attemptsLeft,
    required this.lockedUntil,
    this.verifiedUntil = 0,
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

  Future<AuthSession> bootstrapFirstOwner({
    required String name,
    required String phone,
    required String password,
    required String bootstrapSecret,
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

abstract class RealtimeEventsGateway {
  Future<RealtimeFeedModel> fetchEventsFeed({required int sinceSeq});

  Future<void> registerPushDeviceToken({
    required String token,
    String platform = 'android',
  });

  /// Delete this device's push token (logout) so order alerts never reach
  /// the previous account on a shared device.
  Future<void> unregisterPushDeviceToken({
    required String token,
    String platform = 'android',
  });
}

class CartOrderItemInput {
  final String itemId;
  final int qty;
  final List<String> selectedOptions;
  final String itemNote;

  const CartOrderItemInput({
    required this.itemId,
    required this.qty,
    this.selectedOptions = const <String>[],
    this.itemNote = '',
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'itemId': itemId,
        'qty': qty,
        'selectedOptions': selectedOptions,
        if (itemNote.trim().isNotEmpty) 'itemNote': itemNote.trim(),
      };
}

abstract class CustomerCatalogAndOrderGateway {
  Future<List<BranchModel>> listBranches();

  Future<List<CategoryModel>> listCategories();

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
    String landmark = '',
    String? manualBranchId,
    String? voucherCode,
    String customerNote = '',
    required List<CartOrderItemInput> items,
  });

  Future<OrderModel> cancelOrder({
    required String orderId,
    String? reason,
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

  Future<OrderModel> confirmReturnedOrder(String orderId);

  Future<OrderModel> transferOrder({
    required String orderId,
    required String targetBranchId,
    required String reason,
  });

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
  });

  Future<BranchMenuBundle> fetchBranchFullMenu(String branchId);

  Future<MenuItemModel> updateItemControl({
    required String branchId,
    required String itemId,
    bool? isAvailable,
    int? requestOverridePricePiasters,
    bool clearOverridePrice = false,
  });

  Future<MenuItemModel> updateChoiceAvailability({
    required String branchId,
    required String itemId,
    required String choiceId,
    required bool isAvailable,
  });
}

class AdminCatalogBundle {
  final List<CategoryModel> categories;
  final List<MenuItemModel> items;

  const AdminCatalogBundle({required this.categories, required this.items});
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
    String printerIp = '',
    int printerPort = 9100,
  });

  Future<List<UserModel>> listStaffAccounts();

  Future<UserModel> createStaffAccount({
    required String name,
    required String phone,
    required String password,
    required UserRole role,
    String? branchId,
  });

  Future<CategoryModel> createCategory({
    required String nameAr,
    String? nameEn,
    String iconKey = 'tagine',
    String tintHex = '#5E2299',
    int? sortOrder,
  });

  Future<AdminCatalogBundle> listAdminMenuItems({String? branchId});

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
  });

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
  });

  Future<UploadedMediaModel> uploadProductImage({
    required Uint8List bytes,
    String mimeType = 'image/webp',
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

  Future<OrderModel> reportDeliveryFailed({
    required String orderId,
    required String reason,
    String note = '',
  });

  Future<CourierCashSummaryModel> fetchCashSummary();

  Future<CourierCashSummaryModel> submitSettlement({String notes = ''});
}
