import 'dart:math' as math;

import '../formatting/p1_formatters.dart';
import '../models/domain_models.dart';

/// A map pin: exact coordinates the user placed on the building, plus the
/// GPS accuracy when it came from the device location.
class GeoPoint {
  final double lat;
  final double lng;
  final double? accuracyMeters;

  const GeoPoint({required this.lat, required this.lng, this.accuracyMeters});

  bool get isValid => isValidLatLng(lat, lng);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'lat': lat,
        'lng': lng,
        if (accuracyMeters != null) 'accuracyMeters': accuracyMeters,
      };

  @override
  bool operator ==(Object other) =>
      other is GeoPoint && other.lat == lat && other.lng == lng;

  @override
  int get hashCode => Object.hash(lat, lng);

  @override
  String toString() => 'GeoPoint($lat, $lng)';
}

bool isValidLatLng(double? lat, double? lng) =>
    lat != null &&
    lng != null &&
    lat.isFinite &&
    lng.isFinite &&
    lat >= -90 &&
    lat <= 90 &&
    lng >= -180 &&
    lng <= 180 &&
    // 0,0 is the classic "no fix" sentinel, never a real Qadora pin.
    !(lat == 0 && lng == 0);

double clampLatitude(double lat) => lat.clamp(-85.0, 85.0).toDouble();
double clampLongitude(double lng) => lng.clamp(-180.0, 180.0).toDouble();

/// Great-circle distance in metres (haversine, deterministic code — money
/// and distance decisions never come from an AI guess).
double haversineMeters(GeoPoint a, GeoPoint b) {
  const earthRadiusM = 6371000.0;
  final dLat = _toRad(b.lat - a.lat);
  final dLng = _toRad(b.lng - a.lng);
  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_toRad(a.lat)) *
          math.cos(_toRad(b.lat)) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return 2 * earthRadiusM * math.asin(math.min(1, math.sqrt(h)));
}

double _toRad(double deg) => deg * math.pi / 180;

String formatGeoPointAr(GeoPoint p) => P1Formatters.toWesternDigits(
      '${p.lat.toStringAsFixed(5)}, ${p.lng.toStringAsFixed(5)}',
    );

String formatDistanceAr(double meters) {
  if (meters < 1000) {
    return P1Formatters.toWesternDigits('${meters.round()} متر');
  }
  return P1Formatters.toWesternDigits(
      '${(meters / 1000).toStringAsFixed(1)} كم');
}

// ---------------------------------------------------------------------------
// Active-order location edit (quote / confirm / branch approval)
// ---------------------------------------------------------------------------

/// Server quote for moving an active order's delivery pin.
/// Contract (coordinator reconciles exact names with the server worker):
/// POST /api/v1/orders/:id/location/quote
///   -> {quote:{distanceKm, deliveryFeePiasters, feeDifferencePiasters,
///        insideZone, requiresBranchApproval}}
/// The parser tolerates flat/nested shapes and field aliases.
class OrderLocationQuote {
  final String quoteId;
  final double distanceKm;
  final int deliveryFeePiasters;

  /// Extra COD the customer pays on top of the current total (can be
  /// negative/zero when the new pin is closer or same zone).
  final int feeDifferencePiasters;
  final bool insideZone;
  final bool requiresBranchApproval;
  final int? newTotalPiasters;

  const OrderLocationQuote({
    this.quoteId = '',
    required this.distanceKm,
    required this.deliveryFeePiasters,
    required this.feeDifferencePiasters,
    required this.insideZone,
    required this.requiresBranchApproval,
    this.newTotalPiasters,
  });

  bool get hasExtraFee => feeDifferencePiasters > 0;

  factory OrderLocationQuote.fromJson(Map<String, dynamic> res) {
    final nested = res['quote'] ?? res['locationQuote'] ?? res['data'];
    final j = nested is Map
        ? Map<String, dynamic>.from(nested)
        : res;
    double asDouble(List<String> keys, [double fallback = 0]) {
      for (final k in keys) {
        final v = j[k];
        if (v is num) return v.toDouble();
        final parsed = double.tryParse('${v ?? ''}');
        if (parsed != null) return parsed;
      }
      return fallback;
    }

    int asInt(List<String> keys, [int fallback = 0]) =>
        asDouble(keys, fallback.toDouble()).round();
    bool asBool(List<String> keys, [bool fallback = false]) {
      for (final k in keys) {
        final v = j[k];
        if (v is bool) return v;
        if (v is num) return v != 0;
        if (v is String) return v.toLowerCase() == 'true' || v == '1';
      }
      return fallback;
    }

    final feeDiff = asInt(const [
      'feeDifferencePiasters',
      'fee_difference_piasters',
      'extraFeePiasters',
      'extra_fee_piasters',
      'differencePiasters',
    ]);
    final outside = asBool(
      const ['outsideZone', 'outside_zone'],
      false,
    );
    final inside = j.containsKey('outsideZone') || j.containsKey('outside_zone')
        ? !outside
        : asBool(
            const ['insideZone', 'inside_zone', 'inZone', 'withinZone'],
            true,
          );
    return OrderLocationQuote(
      quoteId: '${j['quoteId'] ?? j['quote_id'] ?? j['id'] ?? ''}',
      distanceKm: asDouble(const ['newDistanceKm', 'distanceKm', 'distance_km']),
      deliveryFeePiasters: asInt(const [
        'deliveryFeePiasters',
        'delivery_fee_piasters',
        'newDeliveryFeePiasters',
        'new_delivery_fee_piasters',
      ]),
      feeDifferencePiasters: feeDiff,
      insideZone: inside,
      requiresBranchApproval: asBool(
        const [
          'requiresBranchApproval',
          'requires_branch_approval',
          'needsApproval',
          'approvalRequired',
        ],
        // Outside the zone always needs the branch to agree.
        !inside,
      ),
      newTotalPiasters: j.containsKey('newTotalPiasters') ||
              j.containsKey('new_total_piasters') ||
              j.containsKey('totalPiasters')
          ? asInt(const [
              'newTotalPiasters',
              'new_total_piasters',
              'totalPiasters',
            ])
          : null,
    );
  }
}

enum LocationChangeStatus { none, pendingApproval, approved, rejected }

LocationChangeStatus locationChangeStatusFromWire(String? raw) {
  switch ((raw ?? '').toLowerCase()) {
    case 'pending':
    case 'pending_approval':
    case 'awaiting_approval':
    case 'requested':
      return LocationChangeStatus.pendingApproval;
    case 'approved':
    case 'applied':
      return LocationChangeStatus.approved;
    case 'rejected':
    case 'refused':
    case 'declined':
      return LocationChangeStatus.rejected;
    default:
      return LocationChangeStatus.none;
  }
}

/// A customer's requested (not yet applied) delivery-pin move, as shown to
/// the branch for approve/reject and to the customer as "بانتظار موافقة الفرع".
class PendingLocationChange {
  final GeoPoint point;
  final String label;
  final String area;
  final String street;
  final String landmark;
  final int feeDifferencePiasters;
  final double distanceKm;
  final LocationChangeStatus status;
  final String rejectReason;

  const PendingLocationChange({
    required this.point,
    this.label = '',
    this.area = '',
    this.street = '',
    this.landmark = '',
    this.feeDifferencePiasters = 0,
    this.distanceKm = 0,
    this.status = LocationChangeStatus.pendingApproval,
    this.rejectReason = '',
  });

  bool get isPending => status == LocationChangeStatus.pendingApproval;

  String get addressSummaryAr {
    final parts = <String>[
      if (label.trim().isNotEmpty) label.trim(),
      if (area.trim().isNotEmpty) area.trim(),
      if (street.trim().isNotEmpty) street.trim(),
      if (landmark.trim().isNotEmpty) 'علامة: ${landmark.trim()}',
    ];
    return parts.join(' — ');
  }

  /// Parses nested (`pendingLocationChange:{...}`) or flat
  /// (`pending_lat`, `location_change_status`, ...) order payloads.
  /// Returns null when the order carries no location change.
  static PendingLocationChange? tryParse(Map<String, dynamic> j) {
    final nested = j['pendingLocationChange'] ??
        j['pending_location_change'] ??
        j['locationChange'] ??
        j['location_change'];
    final Map<String, dynamic> src;
    if (nested is Map) {
      src = Map<String, dynamic>.from(nested);
    } else {
      src = j;
    }
    double? asDouble(List<String> keys) {
      for (final k in keys) {
        final v = src[k];
        if (v is num) return v.toDouble();
        final parsed = double.tryParse('${v ?? ''}');
        if (parsed != null) return parsed;
      }
      return null;
    }

    String asString(List<String> keys) {
      for (final k in keys) {
        final v = src[k]?.toString().trim() ?? '';
        if (v.isNotEmpty) return v;
      }
      return '';
    }

    final lat = asDouble(const [
      'lat',
      'pendingLat',
      'pending_lat',
      'newLat',
      'new_lat',
      'deliveryLat',
      'delivery_lat',
    ]);
    final lng = asDouble(const [
      'lng',
      'pendingLng',
      'pending_lng',
      'newLng',
      'new_lng',
      'deliveryLng',
      'delivery_lng',
    ]);
    final statusRaw = asString(const [
      'status',
      'locationChangeStatus',
      'location_change_status',
      'pendingLocationStatus',
    ]);
    final status = nested is Map
        ? (statusRaw.isEmpty
            ? LocationChangeStatus.pendingApproval
            : locationChangeStatusFromWire(statusRaw))
        : locationChangeStatusFromWire(statusRaw);
    if (status == LocationChangeStatus.none) return null;
    if (!isValidLatLng(lat, lng)) return null;
    return PendingLocationChange(
      point: GeoPoint(lat: lat!, lng: lng!),
      label: asString(const ['label', 'deliveryLabel', 'delivery_label']),
      area: asString(const ['area', 'deliveryArea', 'delivery_area']),
      street: asString(const ['street', 'deliveryStreet', 'delivery_street']),
      landmark:
          asString(const ['landmark', 'deliveryLandmark', 'delivery_landmark']),
      feeDifferencePiasters: (asDouble(const [
                'feeDifferencePiasters',
                'fee_difference_piasters',
                'extraFeePiasters',
              ]) ??
              0)
          .round(),
      distanceKm: asDouble(const ['distanceKm', 'distance_km']) ?? 0,
      status: status,
      rejectReason: asString(const ['rejectReason', 'reject_reason', 'reason']),
    );
  }
}

/// Customer may move the pin while the order is still in flight.
bool canEditOrderLocation(OrderStatus status) =>
    status == OrderStatus.pendingAcceptance ||
    status == OrderStatus.preparing ||
    status == OrderStatus.ready ||
    status == OrderStatus.outForDelivery;

/// Only owner / branch manager approve a location change or override the
/// delivery geofence.
bool canRoleManageOrderLocation(UserRole? role) =>
    role == UserRole.owner || role == UserRole.branchStaff;

// ---------------------------------------------------------------------------
// Delivery geofence
// ---------------------------------------------------------------------------

const Set<String> kGeofenceErrorCodes = <String>{
  'GEOFENCE_TOO_FAR',
  'DELIVERY_TOO_FAR',
  'OUTSIDE_GEOFENCE',
  'GEOFENCE_REJECTED',
  'TOO_FAR_FROM_DELIVERY',
  'COURIER_TOO_FAR',
  'GEOFENCE_OUTSIDE_RADIUS',
  'GEOFENCE_LOCATION_REQUIRED',
};

bool isGeofenceErrorCode(String? code) =>
    code != null && kGeofenceErrorCodes.contains(code.toUpperCase());

class GeofenceRejection {
  final double? distanceMeters;
  final double? accuracyMeters;
  final double? allowedRadiusMeters;
  final String serverMessageAr;

  const GeofenceRejection({
    this.distanceMeters,
    this.accuracyMeters,
    this.allowedRadiusMeters,
    this.serverMessageAr = '',
  });

  /// Tolerates detail aliases from the server error payload.
  factory GeofenceRejection.fromDetails(
    Map<String, dynamic> details, {
    String serverMessageAr = '',
  }) {
    double? pick(List<String> keys) {
      for (final k in keys) {
        final v = details[k];
        if (v is num) return v.toDouble();
        final parsed = double.tryParse('${v ?? ''}');
        if (parsed != null) return parsed;
      }
      return null;
    }

    var distance = pick(const [
      'distanceMeters',
      'distance_meters',
      'distanceM',
      'distance',
    ]);
    final distanceKm = pick(const ['distanceKm', 'distance_km']);
    distance ??= distanceKm == null ? null : distanceKm * 1000;
    return GeofenceRejection(
      distanceMeters: distance,
      accuracyMeters: pick(const [
        'accuracyMeters',
        'accuracy_meters',
        'accuracyM',
        'accuracy',
        'gpsAccuracyMeters',
      ]),
      allowedRadiusMeters: pick(const [
        'allowedRadiusMeters',
        'allowed_radius_meters',
        'radiusMeters',
        'geofenceRadiusMeters',
        'maxDistanceMeters',
      ]),
      serverMessageAr: serverMessageAr,
    );
  }

  String get guidanceAr {
    final parts = <String>[
      'أنت بعيد عن دبوس التسليم',
      if (distanceMeters != null)
        'المسافة الحالية ${formatDistanceAr(distanceMeters!)}',
      if (allowedRadiusMeters != null)
        'لازم تكون في حدود ${formatDistanceAr(allowedRadiusMeters!)} من العمارة',
      if (accuracyMeters != null)
        'دقة GPS الحالية ±${formatDistanceAr(accuracyMeters!)}',
      'قرّب من العمارة المثبت عليها الدبوس وحاول تاني، ولو الدبوس نفسه غلط بلّغ الفرع',
    ];
    return P1Formatters.toWesternDigits(parts.join(' — '));
  }
}
