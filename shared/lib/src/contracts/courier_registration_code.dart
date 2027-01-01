import '../formatting/p1_formatters.dart';
import '../models/domain_models.dart';

/// Courier self-registration code shown by the branch manager.
///
/// This replaces the old courier SMS/WhatsApp identity OTP: the manager
/// reads the current 4-digit code in the restaurant app and tells it to the
/// courier in person. The code is one-time, rotates immediately after a
/// successful registration, and expires after [ttlSeconds] (120s).
///
/// The code value itself must never be written to diagnostics logs.
class CourierRegistrationCode {
  final String branchId;
  final String code;

  /// Server epoch milliseconds when this code stops being valid.
  final int expiresAtMs;

  /// Server epoch milliseconds at the moment the server issued the reply.
  final int serverTimeMs;

  /// Local epoch milliseconds when the reply was received; combined with
  /// [serverTimeMs] this gives the clock offset so the countdown ring stays
  /// in sync with the server even when the device clock is wrong.
  final int receivedAtLocalMs;

  final int ttlSeconds;

  const CourierRegistrationCode({
    required this.branchId,
    required this.code,
    required this.expiresAtMs,
    required this.serverTimeMs,
    required this.receivedAtLocalMs,
    this.ttlSeconds = 120,
  });

  factory CourierRegistrationCode.fromJson(
    Map<String, dynamic> res, {
    int? receivedAtLocalMs,
  }) {
    int asInt(Object? v, [int fallback = 0]) =>
        v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? fallback;
    final nowLocal =
        receivedAtLocalMs ?? DateTime.now().millisecondsSinceEpoch;
    final serverTime = asInt(res['serverTimeMs'], nowLocal);
    final ttl = asInt(res['ttlSeconds'], 120);
    return CourierRegistrationCode(
      branchId: (res['branchId'] ?? '').toString(),
      // Keep leading zeros: the code is a 4-character string, never a number.
      code: P1Formatters.toWesternDigits((res['code'] ?? '').toString())
          .trim()
          .padLeft(4, '0'),
      expiresAtMs: asInt(res['expiresAt'], serverTime + ttl * 1000),
      serverTimeMs: serverTime,
      receivedAtLocalMs: nowLocal,
      ttlSeconds: ttl <= 0 ? 120 : ttl,
    );
  }

  /// serverNow - localNow at receipt time.
  int get serverOffsetMs => serverTimeMs - receivedAtLocalMs;

  /// Milliseconds left before expiry, judged on the server clock.
  int remainingMsAt(int localNowMs) =>
      expiresAtMs - (localNowMs + serverOffsetMs);

  bool isExpiredAt(int localNowMs) => remainingMsAt(localNowMs) <= 0;

  /// 1.0 = freshly issued, 0.0 = expired. Drives the circular ring.
  double remainingFractionAt(int localNowMs) {
    final totalMs = ttlSeconds * 1000;
    if (totalMs <= 0) return 0;
    final fraction = remainingMsAt(localNowMs) / totalMs;
    if (fraction.isNaN) return 0;
    return fraction.clamp(0.0, 1.0).toDouble();
  }

  /// mm:ss of the remaining time. Accessibility semantics only — the visual
  /// primary display is the decreasing ring, not a numeric counter.
  String remainingLabelAt(int localNowMs) =>
      formatCourierCodeRemaining(remainingMsAt(localNowMs));
}

/// Exactly 4 Western digits (Eastern Arabic digits are normalised first).
bool isValidCourierRegistrationCode(String raw) {
  final clean = P1Formatters.toWesternDigits(raw).trim();
  return RegExp(r'^\d{4}$').hasMatch(clean);
}

String normalizeCourierRegistrationCode(String raw) =>
    P1Formatters.toWesternDigits(raw).trim();

String formatCourierCodeRemaining(int remainingMs) {
  final clamped = remainingMs < 0 ? 0 : remainingMs;
  final totalSeconds = (clamped / 1000).ceil();
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}';
}

/// Only the owner and branch staff (branch manager) may see the code.
/// Customers and couriers never do.
bool canRoleViewCourierRegistrationCode(UserRole? role) =>
    role == UserRole.owner || role == UserRole.branchStaff;

/// Which branch's code a viewer may fetch:
/// - owner: the branch they selected (falling back to the first branch),
/// - branch staff: strictly their own assigned branch, selection ignored,
/// - anyone else: null (no code).
String? resolveCourierCodeBranchId({
  required UserRole? role,
  required String? userBranchId,
  required String? selectedBranchId,
  required List<String> branchIds,
}) {
  switch (role) {
    case UserRole.owner:
      if (selectedBranchId != null &&
          selectedBranchId.isNotEmpty &&
          branchIds.contains(selectedBranchId)) {
        return selectedBranchId;
      }
      return branchIds.isEmpty ? null : branchIds.first;
    case UserRole.branchStaff:
      final own = userBranchId?.trim() ?? '';
      return own.isEmpty ? null : own;
    case UserRole.customer:
    case UserRole.courier:
    case null:
      return null;
  }
}

/// Clear Arabic message for the server's courier-code error codes.
/// Falls back to the server's own Arabic message for anything else.
String courierRegistrationErrorAr(String? errorCode, String? serverMessageAr) {
  switch (errorCode) {
    case 'COURIER_CODE_REQUIRED':
      return 'لازم تدخل كود تسجيل الدليفري المكون من 4 أرقام — اطلبه من مسؤول الفرع في المطعم';
    case 'COURIER_CODE_INVALID':
      return 'كود التسجيل غلط — اتأكد من الكود الحالي عند مسؤول الفرع واكتبه زي ما هو';
    case 'COURIER_CODE_EXPIRED':
      return 'كود التسجيل انتهت صلاحيته — اطلب الكود الجديد الحالي من مسؤول الفرع وحاول تاني';
    default:
      final msg = serverMessageAr?.trim() ?? '';
      return msg.isEmpty
          ? 'تعذر إنشاء حساب المندوب حاليًا، حاول مرة أخرى'
          : msg;
  }
}

/// Realtime event fired (without the code in the payload) when a branch's
/// code rotates after use or expiry; the restaurant UI refetches on it.
const String kCourierRegistrationCodeRotatedEvent =
    'courier_registration_code_rotated';

bool isCourierRegistrationCodeRotatedEvent(RealtimeEventModel event) =>
    event.eventType == kCourierRegistrationCodeRotatedEvent;
