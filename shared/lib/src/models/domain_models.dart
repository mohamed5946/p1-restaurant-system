enum UserRole {
  customer,
  branchStaff,
  courier,
  owner;

  String get wireValue {
    switch (this) {
      case UserRole.customer:
        return 'customer';
      case UserRole.branchStaff:
        return 'branch_staff';
      case UserRole.courier:
        return 'courier';
      case UserRole.owner:
        return 'owner';
    }
  }

  String get labelAr {
    switch (this) {
      case UserRole.customer:
        return 'عميل';
      case UserRole.branchStaff:
        return 'مدير فرع';
      case UserRole.courier:
        return 'مندوب دليفري';
      case UserRole.owner:
        return 'مالك المطعم';
    }
  }

  static UserRole fromWire(String raw) {
    switch (raw) {
      case 'branch_staff':
        return UserRole.branchStaff;
      case 'courier':
        return UserRole.courier;
      case 'owner':
        return UserRole.owner;
      default:
        return UserRole.customer;
    }
  }
}

enum OrderStatus {
  pendingAcceptance,
  preparing,
  ready,
  outForDelivery,
  delivered,
  cancelled;

  String get wireValue {
    switch (this) {
      case OrderStatus.pendingAcceptance:
        return 'pending_acceptance';
      case OrderStatus.preparing:
        return 'preparing';
      case OrderStatus.ready:
        return 'ready';
      case OrderStatus.outForDelivery:
        return 'out_for_delivery';
      case OrderStatus.delivered:
        return 'delivered';
      case OrderStatus.cancelled:
        return 'cancelled';
    }
  }

  String get labelAr {
    switch (this) {
      case OrderStatus.pendingAcceptance:
        return 'بانتظار قبول الفرع';
      case OrderStatus.preparing:
        return 'جارٍ التحضير';
      case OrderStatus.ready:
        return 'جاهز للاستلام';
      case OrderStatus.outForDelivery:
        return 'مع الدليفري في الطريق';
      case OrderStatus.delivered:
        return 'تم التسليم';
      case OrderStatus.cancelled:
        return 'ملغي';
    }
  }

  static OrderStatus fromWire(String raw) {
    switch (raw) {
      case 'preparing':
        return OrderStatus.preparing;
      case 'ready':
        return OrderStatus.ready;
      case 'out_for_delivery':
        return OrderStatus.outForDelivery;
      case 'delivered':
        return OrderStatus.delivered;
      case 'cancelled':
        return OrderStatus.cancelled;
      default:
        return OrderStatus.pendingAcceptance;
    }
  }
}

class UserModel {
  final String id;
  final String name;
  final String phone;
  final UserRole role;
  final String? branchId;
  final bool isOnline;
  final double? lat;
  final double? lng;
  final bool verifiedIdentity;

  const UserModel({
    required this.id,
    required this.name,
    required this.phone,
    required this.role,
    this.branchId,
    this.isOnline = true,
    this.lat,
    this.lng,
    this.verifiedIdentity = false,
  });

  factory UserModel.fromJson(Map<String, dynamic> j) {
    return UserModel(
      id: (j['id'] ?? '').toString(),
      name: (j['name'] ?? '').toString(),
      phone: (j['phone'] ?? '').toString(),
      role: UserRole.fromWire((j['role'] ?? 'customer').toString()),
      branchId: j['branchId']?.toString(),
      isOnline: j['isOnline'] == true || j['is_online'] == 1,
      lat: (j['lat'] as num?)?.toDouble(),
      lng: (j['lng'] as num?)?.toDouble(),
      verifiedIdentity: j['verifiedIdentity'] == true || j['verified_identity'] == 1,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'phone': phone,
        'role': role.wireValue,
        'branchId': branchId,
        'isOnline': isOnline,
        'lat': lat,
        'lng': lng,
        'verifiedIdentity': verifiedIdentity,
      };
}

class AuthSession {
  final String token;
  final UserModel user;

  const AuthSession({required this.token, required this.user});

  factory AuthSession.fromJson(Map<String, dynamic> j) => AuthSession(
        token: (j['token'] ?? '').toString(),
        user: UserModel.fromJson(
          Map<String, dynamic>.from((j['user'] as Map?) ?? const {}),
        ),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'token': token,
        'user': user.toJson(),
      };
}

class BranchModel {
  final String id;
  final String nameAr;
  final String nameEn;
  final String addressAr;
  final double lat;
  final double lng;
  final double deliveryRadiusKm;
  final List<String> zones;
  final bool isOpen;
  final int maxActiveOrders;
  final int activeOrdersCount;
  final int prepBaseMinutes;
  final int deliveryFeePiasters;
  final String printerIp;
  final int printerPort;
  final int totalOrdersCount;
  final int revenuePiasters;

  const BranchModel({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.addressAr,
    required this.lat,
    required this.lng,
    required this.deliveryRadiusKm,
    required this.zones,
    required this.isOpen,
    required this.maxActiveOrders,
    required this.activeOrdersCount,
    required this.prepBaseMinutes,
    required this.deliveryFeePiasters,
    required this.printerIp,
    required this.printerPort,
    this.totalOrdersCount = 0,
    this.revenuePiasters = 0,
  });

  factory BranchModel.fromJson(Map<String, dynamic> j) {
    final rawZones = j['zones'];
    final zones = rawZones is List
        ? rawZones.map((e) => e.toString()).toList()
        : <String>[];
    return BranchModel(
      id: (j['id'] ?? '').toString(),
      nameAr: (j['nameAr'] ?? j['name_ar'] ?? '').toString(),
      nameEn: (j['nameEn'] ?? j['name_en'] ?? '').toString(),
      addressAr: (j['addressAr'] ?? j['address_ar'] ?? '').toString(),
      lat: ((j['lat'] as num?) ?? 30.0626).toDouble(),
      lng: ((j['lng'] as num?) ?? 31.3357).toDouble(),
      deliveryRadiusKm: ((j['deliveryRadiusKm'] ?? j['delivery_radius_km'] ?? 8.5) as num).toDouble(),
      zones: zones,
      isOpen: j['isOpen'] == true || j['is_open'] == 1,
      maxActiveOrders: ((j['maxActiveOrders'] ?? j['max_active_orders'] ?? 25) as num).toInt(),
      activeOrdersCount: ((j['activeOrdersCount'] ?? j['active_orders_count'] ?? 0) as num).toInt(),
      prepBaseMinutes: ((j['prepBaseMinutes'] ?? j['prep_base_minutes'] ?? 14) as num).toInt(),
      deliveryFeePiasters: ((j['deliveryFeePiasters'] ?? j['delivery_fee_piasters'] ?? 2500) as num).toInt(),
      printerIp: (j['printerIp'] ?? j['printer_ip'] ?? '').toString(),
      printerPort: ((j['printerPort'] ?? j['printer_port'] ?? 9100) as num).toInt(),
      totalOrdersCount: ((j['totalOrdersCount'] ?? 0) as num).toInt(),
      revenuePiasters: ((j['revenuePiasters'] ?? 0) as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'nameAr': nameAr,
        'nameEn': nameEn,
        'addressAr': addressAr,
        'lat': lat,
        'lng': lng,
        'deliveryRadiusKm': deliveryRadiusKm,
        'zones': zones,
        'isOpen': isOpen,
        'maxActiveOrders': maxActiveOrders,
        'activeOrdersCount': activeOrdersCount,
        'prepBaseMinutes': prepBaseMinutes,
        'deliveryFeePiasters': deliveryFeePiasters,
        'printerIp': printerIp,
        'printerPort': printerPort,
        'totalOrdersCount': totalOrdersCount,
        'revenuePiasters': revenuePiasters,
      };
}

class BranchCandidateModel {
  final BranchModel branch;
  final double distanceKm;
  final int etaMinutes;
  final bool eligible;
  final String? ineligibilityReasonAr;

  const BranchCandidateModel({
    required this.branch,
    required this.distanceKm,
    required this.etaMinutes,
    required this.eligible,
    this.ineligibilityReasonAr,
  });

  factory BranchCandidateModel.fromJson(Map<String, dynamic> j) =>
      BranchCandidateModel(
        branch: BranchModel.fromJson(
          Map<String, dynamic>.from((j['branch'] as Map?) ?? const {}),
        ),
        distanceKm: ((j['distanceKm'] ?? 0) as num).toDouble(),
        etaMinutes: ((j['etaMinutes'] ?? 20) as num).toInt(),
        eligible: j['eligible'] == true,
        ineligibilityReasonAr: j['ineligibilityReasonAr']?.toString(),
      );
}

class CategoryModel {
  final String id;
  final String nameAr;
  final String nameEn;
  final String iconKey;
  final String tintHex;

  const CategoryModel({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.iconKey,
    required this.tintHex,
  });

  factory CategoryModel.fromJson(Map<String, dynamic> j) => CategoryModel(
        id: (j['id'] ?? '').toString(),
        nameAr: (j['nameAr'] ?? j['name_ar'] ?? '').toString(),
        nameEn: (j['nameEn'] ?? j['name_en'] ?? '').toString(),
        iconKey: (j['iconKey'] ?? j['icon_key'] ?? 'burger').toString(),
        tintHex: (j['tintHex'] ?? j['tint_hex'] ?? '#4F8C12').toString(),
      );
}

class MenuOptionChoiceModel {
  final String id;
  final String nameAr;
  final int deltaPiasters;

  const MenuOptionChoiceModel({
    required this.id,
    required this.nameAr,
    required this.deltaPiasters,
  });

  factory MenuOptionChoiceModel.fromJson(Map<String, dynamic> j) =>
      MenuOptionChoiceModel(
        id: (j['id'] ?? '').toString(),
        nameAr: (j['nameAr'] ?? '').toString(),
        deltaPiasters: ((j['deltaPiasters'] ?? 0) as num).toInt(),
      );
}

class MenuOptionGroupModel {
  final String id;
  final String titleAr;
  final bool isRadio;
  final bool isRequired;
  final String badgeAr;
  final List<MenuOptionChoiceModel> choices;

  const MenuOptionGroupModel({
    required this.id,
    required this.titleAr,
    required this.isRadio,
    required this.isRequired,
    required this.badgeAr,
    required this.choices,
  });

  factory MenuOptionGroupModel.fromJson(Map<String, dynamic> j) {
    final rawChoices = j['choices'];
    return MenuOptionGroupModel(
      id: (j['id'] ?? '').toString(),
      titleAr: (j['titleAr'] ?? '').toString(),
      isRadio: j['isRadio'] == true,
      isRequired: j['isRequired'] == true,
      badgeAr: (j['badgeAr'] ?? '').toString(),
      choices: rawChoices is List
          ? rawChoices
              .map((c) => MenuOptionChoiceModel.fromJson(
                    Map<String, dynamic>.from(c as Map),
                  ))
              .toList()
          : const <MenuOptionChoiceModel>[],
    );
  }
}

class MenuItemModel {
  final String id;
  final String categoryId;
  final String nameAr;
  final String nameEn;
  final String descriptionAr;
  final String descriptionEn;
  final int basePricePiasters;
  final int effectivePricePiasters;
  final int? pendingPricePiasters;
  final String priceStatus;
  final bool isAvailable;
  final int calories;
  final int prepMinutes;
  final double rating;
  final String reviewsLabel;
  final String imageUrl;
  final bool forYou;
  final String? branchOnlyId;
  final List<MenuOptionGroupModel> options;

  const MenuItemModel({
    required this.id,
    required this.categoryId,
    required this.nameAr,
    required this.nameEn,
    required this.descriptionAr,
    required this.descriptionEn,
    required this.basePricePiasters,
    required this.effectivePricePiasters,
    this.pendingPricePiasters,
    required this.priceStatus,
    required this.isAvailable,
    required this.calories,
    required this.prepMinutes,
    required this.rating,
    required this.reviewsLabel,
    required this.imageUrl,
    required this.forYou,
    this.branchOnlyId,
    required this.options,
  });

  factory MenuItemModel.fromJson(Map<String, dynamic> j) {
    final rawOpts = j['options'];
    return MenuItemModel(
      id: (j['id'] ?? '').toString(),
      categoryId: (j['categoryId'] ?? '').toString(),
      nameAr: (j['nameAr'] ?? '').toString(),
      nameEn: (j['nameEn'] ?? '').toString(),
      descriptionAr: (j['descriptionAr'] ?? '').toString(),
      descriptionEn: (j['descriptionEn'] ?? '').toString(),
      basePricePiasters: ((j['basePricePiasters'] ?? 0) as num).toInt(),
      effectivePricePiasters: ((j['effectivePricePiasters'] ?? j['basePricePiasters'] ?? 0) as num).toInt(),
      pendingPricePiasters: (j['pendingPricePiasters'] as num?)?.toInt(),
      priceStatus: (j['priceStatus'] ?? 'none').toString(),
      isAvailable: j['isAvailable'] != false,
      calories: ((j['calories'] ?? 350) as num).toInt(),
      prepMinutes: ((j['prepMinutes'] ?? 12) as num).toInt(),
      rating: ((j['rating'] ?? 4.8) as num).toDouble(),
      reviewsLabel: (j['reviewsLabel'] ?? '1.0k').toString(),
      imageUrl: (j['imageUrl'] ?? '').toString(),
      forYou: j['forYou'] == true,
      branchOnlyId: j['branchOnlyId']?.toString(),
      options: rawOpts is List
          ? rawOpts
              .map((o) => MenuOptionGroupModel.fromJson(
                    Map<String, dynamic>.from(o as Map),
                  ))
              .toList()
          : const <MenuOptionGroupModel>[],
    );
  }
}

class VoucherModel {
  final String code;
  final String badgeAr;
  final String titleAr;
  final String subtitleAr;
  final String discountType;
  final int discountValue;
  final int minSubtotalPiasters;
  final int maxDiscountPiasters;

  const VoucherModel({
    required this.code,
    required this.badgeAr,
    required this.titleAr,
    required this.subtitleAr,
    required this.discountType,
    required this.discountValue,
    required this.minSubtotalPiasters,
    required this.maxDiscountPiasters,
  });

  factory VoucherModel.fromJson(Map<String, dynamic> j) => VoucherModel(
        code: (j['code'] ?? '').toString(),
        badgeAr: (j['badgeAr'] ?? '').toString(),
        titleAr: (j['titleAr'] ?? '').toString(),
        subtitleAr: (j['subtitleAr'] ?? '').toString(),
        discountType: (j['discountType'] ?? 'percent').toString(),
        discountValue: ((j['discountValue'] ?? 0) as num).toInt(),
        minSubtotalPiasters: ((j['minSubtotalPiasters'] ?? 0) as num).toInt(),
        maxDiscountPiasters: ((j['maxDiscountPiasters'] ?? 50000) as num).toInt(),
      );
}

class BranchMenuBundle {
  final BranchModel branch;
  final List<CategoryModel> categories;
  final List<MenuItemModel> items;
  final List<VoucherModel> vouchers;

  const BranchMenuBundle({
    required this.branch,
    required this.categories,
    required this.items,
    required this.vouchers,
  });
}

class RoutingResolutionModel {
  final BranchModel selectedBranch;
  final double distanceKm;
  final int etaMinutes;
  final bool routedAutomatically;
  final String routingReasonAr;
  final List<BranchCandidateModel> candidates;
  final BranchMenuBundle menu;

  const RoutingResolutionModel({
    required this.selectedBranch,
    required this.distanceKm,
    required this.etaMinutes,
    required this.routedAutomatically,
    required this.routingReasonAr,
    required this.candidates,
    required this.menu,
  });

  factory RoutingResolutionModel.fromJson(Map<String, dynamic> j) {
    final selected = BranchModel.fromJson(
      Map<String, dynamic>.from((j['selectedBranch'] as Map?) ?? const {}),
    );
    final menuObj = Map<String, dynamic>.from((j['menu'] as Map?) ?? const {});
    final rawCats = menuObj['categories'];
    final rawItems = menuObj['items'];
    final rawVouchers = menuObj['vouchers'];
    final rawCandidates = j['candidates'];

    return RoutingResolutionModel(
      selectedBranch: selected,
      distanceKm: ((j['distanceKm'] ?? 0) as num).toDouble(),
      etaMinutes: ((j['etaMinutes'] ?? 20) as num).toInt(),
      routedAutomatically: j['routedAutomatically'] != false,
      routingReasonAr: (j['routingReasonAr'] ?? '').toString(),
      candidates: rawCandidates is List
          ? rawCandidates
              .map((c) => BranchCandidateModel.fromJson(
                    Map<String, dynamic>.from(c as Map),
                  ))
              .toList()
          : const <BranchCandidateModel>[],
      menu: BranchMenuBundle(
        branch: selected,
        categories: rawCats is List
            ? rawCats
                .map((c) => CategoryModel.fromJson(
                      Map<String, dynamic>.from(c as Map),
                    ))
                .toList()
            : const <CategoryModel>[],
        items: rawItems is List
            ? rawItems
                .map((i) => MenuItemModel.fromJson(
                      Map<String, dynamic>.from(i as Map),
                    ))
                .toList()
            : const <MenuItemModel>[],
        vouchers: rawVouchers is List
            ? rawVouchers
                .map((v) => VoucherModel.fromJson(
                      Map<String, dynamic>.from(v as Map),
                    ))
                .toList()
            : const <VoucherModel>[],
      ),
    );
  }
}

class OrderLineModel {
  final String id;
  final String itemId;
  final String nameAr;
  final String modsSummaryAr;
  final int unitPricePiasters;
  final int qty;
  final int lineTotalPiasters;

  const OrderLineModel({
    required this.id,
    required this.itemId,
    required this.nameAr,
    required this.modsSummaryAr,
    required this.unitPricePiasters,
    required this.qty,
    required this.lineTotalPiasters,
  });

  factory OrderLineModel.fromJson(Map<String, dynamic> j) => OrderLineModel(
        id: (j['id'] ?? '').toString(),
        itemId: (j['item_id'] ?? j['itemId'] ?? '').toString(),
        nameAr: (j['name_ar'] ?? j['nameAr'] ?? '').toString(),
        modsSummaryAr: (j['mods_summary_ar'] ?? j['modsSummaryAr'] ?? '').toString(),
        unitPricePiasters: ((j['unit_price_piasters'] ?? j['unitPricePiasters'] ?? 0) as num).toInt(),
        qty: ((j['qty'] ?? 1) as num).toInt(),
        lineTotalPiasters: ((j['line_total_piasters'] ?? j['lineTotalPiasters'] ?? 0) as num).toInt(),
      );
}

class OrderAuditEntryModel {
  final String id;
  final String actorRole;
  final String action;
  final String? fromStatus;
  final String? toStatus;
  final String? fromBranchId;
  final String? toBranchId;
  final String reason;
  final int createdAt;

  const OrderAuditEntryModel({
    required this.id,
    required this.actorRole,
    required this.action,
    this.fromStatus,
    this.toStatus,
    this.fromBranchId,
    this.toBranchId,
    required this.reason,
    required this.createdAt,
  });

  factory OrderAuditEntryModel.fromJson(Map<String, dynamic> j) =>
      OrderAuditEntryModel(
        id: (j['id'] ?? '').toString(),
        actorRole: (j['actor_role'] ?? '').toString(),
        action: (j['action'] ?? '').toString(),
        fromStatus: j['from_status']?.toString(),
        toStatus: j['to_status']?.toString(),
        fromBranchId: j['from_branch_id']?.toString(),
        toBranchId: j['to_branch_id']?.toString(),
        reason: (j['reason'] ?? '').toString(),
        createdAt: ((j['created_at'] ?? 0) as num).toInt(),
      );
}

class ThermalReceiptModel {
  final String orderNumber;
  final String branchNameAr;
  final String branchAddressAr;
  final String customerName;
  final String customerPhone;
  final String deliveryAddressAr;
  final String customerNote;
  final String printerIp;
  final int printerPort;
  final String totalEgpText;
  final String escPosTextPreview;

  const ThermalReceiptModel({
    required this.orderNumber,
    required this.branchNameAr,
    required this.branchAddressAr,
    required this.customerName,
    required this.customerPhone,
    required this.deliveryAddressAr,
    required this.customerNote,
    required this.printerIp,
    required this.printerPort,
    required this.totalEgpText,
    required this.escPosTextPreview,
  });

  factory ThermalReceiptModel.fromJson(Map<String, dynamic> j) =>
      ThermalReceiptModel(
        orderNumber: (j['orderNumber'] ?? '').toString(),
        branchNameAr: (j['branchNameAr'] ?? '').toString(),
        branchAddressAr: (j['branchAddressAr'] ?? '').toString(),
        customerName: (j['customerName'] ?? '').toString(),
        customerPhone: (j['customerPhone'] ?? '').toString(),
        deliveryAddressAr: (j['deliveryAddressAr'] ?? '').toString(),
        customerNote: (j['customerNote'] ?? '').toString(),
        printerIp: (j['printerIp'] ?? '').toString(),
        printerPort: ((j['printerPort'] ?? 9100) as num).toInt(),
        totalEgpText: (j['totalEgpText'] ?? '').toString(),
        escPosTextPreview: (j['escPosTextPreview'] ?? '').toString(),
      );
}

class OrderModel {
  final String id;
  final String orderNumber;
  final String customerId;
  final String customerName;
  final String? customerPhone;
  final bool customerPhoneRedacted;
  final String branchId;
  final String branchNameAr;
  final String branchAddressAr;
  final double? branchLat;
  final double? branchLng;
  final bool routedAutomatically;
  final String routingReason;
  final double distanceKm;
  final double? pickupDistanceKm;
  final int etaMinutes;
  final String deliveryLabel;
  final String deliveryStreet;
  final String deliveryArea;
  final double? deliveryLat;
  final double? deliveryLng;
  final OrderStatus status;
  final int subtotalPiasters;
  final int discountPiasters;
  final int deliveryFeePiasters;
  final int totalPiasters;
  final String? voucherCode;
  final String customerNote;
  final String? deliveryPin;
  final String? courierId;
  final String? courierName;
  final String? courierPhone;
  final String? acceptedBy;
  final int acceptDeadlineAt;
  final bool isOverdue;
  final int createdAt;
  final int? deliveredAt;
  final List<OrderLineModel> items;
  final List<OrderAuditEntryModel> auditLogs;
  final ThermalReceiptModel? receipt;

  const OrderModel({
    required this.id,
    required this.orderNumber,
    required this.customerId,
    required this.customerName,
    this.customerPhone,
    this.customerPhoneRedacted = false,
    required this.branchId,
    required this.branchNameAr,
    required this.branchAddressAr,
    this.branchLat,
    this.branchLng,
    required this.routedAutomatically,
    required this.routingReason,
    required this.distanceKm,
    this.pickupDistanceKm,
    required this.etaMinutes,
    required this.deliveryLabel,
    required this.deliveryStreet,
    required this.deliveryArea,
    this.deliveryLat,
    this.deliveryLng,
    required this.status,
    required this.subtotalPiasters,
    required this.discountPiasters,
    required this.deliveryFeePiasters,
    required this.totalPiasters,
    this.voucherCode,
    required this.customerNote,
    this.deliveryPin,
    this.courierId,
    this.courierName,
    this.courierPhone,
    this.acceptedBy,
    required this.acceptDeadlineAt,
    required this.isOverdue,
    required this.createdAt,
    this.deliveredAt,
    required this.items,
    required this.auditLogs,
    this.receipt,
  });

  factory OrderModel.fromJson(Map<String, dynamic> j) {
    final rawItems = j['items'];
    final rawAudits = j['auditLogs'];
    final rawReceipt = j['receipt'];
    final rawPhone = j['customer_phone'] ?? j['customerPhone'];

    return OrderModel(
      id: (j['id'] ?? '').toString(),
      orderNumber: (j['order_number'] ?? j['orderNumber'] ?? '').toString(),
      customerId: (j['customer_id'] ?? '').toString(),
      customerName: (j['customer_name'] ?? '').toString(),
      customerPhone: rawPhone?.toString(),
      customerPhoneRedacted: j['customerPhoneRedacted'] == true || rawPhone == null,
      branchId: (j['branch_id'] ?? '').toString(),
      branchNameAr: (j['branch_name_ar'] ?? '').toString(),
      branchAddressAr: (j['branch_address_ar'] ?? '').toString(),
      branchLat: (j['branch_lat'] as num?)?.toDouble(),
      branchLng: (j['branch_lng'] as num?)?.toDouble(),
      routedAutomatically: j['routed_automatically'] == 1 || j['routedAutomatically'] == true,
      routingReason: (j['routing_reason'] ?? '').toString(),
      distanceKm: ((j['distance_km'] ?? 0) as num).toDouble(),
      pickupDistanceKm: (j['pickupDistanceKm'] as num?)?.toDouble(),
      etaMinutes: ((j['eta_minutes'] ?? 20) as num).toInt(),
      deliveryLabel: (j['delivery_label'] ?? '').toString(),
      deliveryStreet: (j['delivery_street'] ?? '').toString(),
      deliveryArea: (j['delivery_area'] ?? '').toString(),
      deliveryLat: (j['delivery_lat'] as num?)?.toDouble(),
      deliveryLng: (j['delivery_lng'] as num?)?.toDouble(),
      status: OrderStatus.fromWire((j['status'] ?? 'pending_acceptance').toString()),
      subtotalPiasters: ((j['subtotal_piasters'] ?? 0) as num).toInt(),
      discountPiasters: ((j['discount_piasters'] ?? 0) as num).toInt(),
      deliveryFeePiasters: ((j['delivery_fee_piasters'] ?? 0) as num).toInt(),
      totalPiasters: ((j['total_piasters'] ?? 0) as num).toInt(),
      voucherCode: j['voucher_code']?.toString(),
      customerNote: (j['customer_note'] ?? '').toString(),
      deliveryPin: j['delivery_pin']?.toString(),
      courierId: j['courier_id']?.toString(),
      courierName: j['courier_name']?.toString(),
      courierPhone: j['courier_phone']?.toString(),
      acceptedBy: j['accepted_by']?.toString(),
      acceptDeadlineAt: ((j['accept_deadline_at'] ?? 0) as num).toInt(),
      isOverdue: j['isOverdue'] == true,
      createdAt: ((j['created_at'] ?? 0) as num).toInt(),
      deliveredAt: (j['delivered_at'] as num?)?.toInt(),
      items: rawItems is List
          ? rawItems
              .map((i) => OrderLineModel.fromJson(
                    Map<String, dynamic>.from(i as Map),
                  ))
              .toList()
          : const <OrderLineModel>[],
      auditLogs: rawAudits is List
          ? rawAudits
              .map((a) => OrderAuditEntryModel.fromJson(
                    Map<String, dynamic>.from(a as Map),
                  ))
              .toList()
          : const <OrderAuditEntryModel>[],
      receipt: rawReceipt is Map
          ? ThermalReceiptModel.fromJson(Map<String, dynamic>.from(rawReceipt))
          : null,
    );
  }
}

class AppNotificationModel {
  final String id;
  final String? orderId;
  final String titleAr;
  final String bodyAr;
  final bool isRead;
  final int createdAt;

  const AppNotificationModel({
    required this.id,
    this.orderId,
    required this.titleAr,
    required this.bodyAr,
    required this.isRead,
    required this.createdAt,
  });

  factory AppNotificationModel.fromJson(Map<String, dynamic> j) =>
      AppNotificationModel(
        id: (j['id'] ?? '').toString(),
        orderId: j['order_id']?.toString(),
        titleAr: (j['title_ar'] ?? '').toString(),
        bodyAr: (j['body_ar'] ?? '').toString(),
        isRead: j['is_read'] == 1 || j['isRead'] == true,
        createdAt: ((j['created_at'] ?? 0) as num).toInt(),
      );
}

class CourierSettlementModel {
  final String id;
  final String courierName;
  final int ordersCount;
  final int collectedCashPiasters;
  final String notes;
  final int createdAt;

  const CourierSettlementModel({
    required this.id,
    required this.courierName,
    required this.ordersCount,
    required this.collectedCashPiasters,
    required this.notes,
    required this.createdAt,
  });

  factory CourierSettlementModel.fromJson(Map<String, dynamic> j) =>
      CourierSettlementModel(
        id: (j['id'] ?? '').toString(),
        courierName: (j['courier_name'] ?? '').toString(),
        ordersCount: ((j['orders_count'] ?? 0) as num).toInt(),
        collectedCashPiasters: ((j['collected_cash_piasters'] ?? 0) as num).toInt(),
        notes: (j['notes'] ?? '').toString(),
        createdAt: ((j['created_at'] ?? 0) as num).toInt(),
      );
}

class CourierCashSummaryModel {
  final int unsettledOrdersCount;
  final int unsettledCashPiasters;
  final List<Map<String, dynamic>> unsettledOrders;
  final List<CourierSettlementModel> settlements;

  const CourierCashSummaryModel({
    required this.unsettledOrdersCount,
    required this.unsettledCashPiasters,
    required this.unsettledOrders,
    required this.settlements,
  });

  factory CourierCashSummaryModel.fromJson(Map<String, dynamic> j) {
    final rawUnsettled = j['unsettledOrders'];
    final rawSettle = j['settlements'];
    return CourierCashSummaryModel(
      unsettledOrdersCount: ((j['unsettledOrdersCount'] ?? 0) as num).toInt(),
      unsettledCashPiasters: ((j['unsettledCashPiasters'] ?? 0) as num).toInt(),
      unsettledOrders: rawUnsettled is List
          ? rawUnsettled
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList()
          : const <Map<String, dynamic>>[],
      settlements: rawSettle is List
          ? rawSettle
              .map((s) => CourierSettlementModel.fromJson(
                    Map<String, dynamic>.from(s as Map),
                  ))
              .toList()
          : const <CourierSettlementModel>[],
    );
  }
}

class OwnerDashboardModel {
  final int totalOrders;
  final int grossSalesPiasters;
  final int deliveredSalesPiasters;
  final int pendingCount;
  final int preparingCount;
  final int readyCount;
  final int outForDeliveryCount;
  final int deliveredCount;
  final List<BranchModel> branches;
  final List<OrderModel> overdueOrders;
  final List<Map<String, dynamic>> pendingPriceOverrides;
  final List<Map<String, dynamic>> recentAudits;
  final List<CourierSettlementModel> recentSettlements;

  const OwnerDashboardModel({
    required this.totalOrders,
    required this.grossSalesPiasters,
    required this.deliveredSalesPiasters,
    required this.pendingCount,
    required this.preparingCount,
    required this.readyCount,
    required this.outForDeliveryCount,
    required this.deliveredCount,
    required this.branches,
    required this.overdueOrders,
    required this.pendingPriceOverrides,
    required this.recentAudits,
    required this.recentSettlements,
  });

  factory OwnerDashboardModel.fromJson(Map<String, dynamic> j) {
    final kpis = Map<String, dynamic>.from((j['kpis'] as Map?) ?? const {});
    final rawBranches = j['branches'];
    final rawOverdue = j['overdueOrders'];
    final rawOverrides = j['pendingPriceOverrides'];
    final rawAudits = j['recentAudits'];
    final rawSettle = j['recentSettlements'];

    return OwnerDashboardModel(
      totalOrders: ((kpis['total_orders'] ?? 0) as num).toInt(),
      grossSalesPiasters: ((kpis['gross_sales_piasters'] ?? 0) as num).toInt(),
      deliveredSalesPiasters: ((kpis['delivered_sales_piasters'] ?? 0) as num).toInt(),
      pendingCount: ((kpis['pending_count'] ?? 0) as num).toInt(),
      preparingCount: ((kpis['preparing_count'] ?? 0) as num).toInt(),
      readyCount: ((kpis['ready_count'] ?? 0) as num).toInt(),
      outForDeliveryCount: ((kpis['out_for_delivery_count'] ?? 0) as num).toInt(),
      deliveredCount: ((kpis['delivered_count'] ?? 0) as num).toInt(),
      branches: rawBranches is List
          ? rawBranches
              .map((b) => BranchModel.fromJson(Map<String, dynamic>.from(b as Map)))
              .toList()
          : const <BranchModel>[],
      overdueOrders: rawOverdue is List
          ? rawOverdue
              .map((o) => OrderModel.fromJson(Map<String, dynamic>.from(o as Map)))
              .toList()
          : const <OrderModel>[],
      pendingPriceOverrides: rawOverrides is List
          ? rawOverrides
              .map((p) => Map<String, dynamic>.from(p as Map))
              .toList()
          : const <Map<String, dynamic>>[],
      recentAudits: rawAudits is List
          ? rawAudits
              .map((a) => Map<String, dynamic>.from(a as Map))
              .toList()
          : const <Map<String, dynamic>>[],
      recentSettlements: rawSettle is List
          ? rawSettle
              .map((s) => CourierSettlementModel.fromJson(
                    Map<String, dynamic>.from(s as Map),
                  ))
              .toList()
          : const <CourierSettlementModel>[],
    );
  }
}
