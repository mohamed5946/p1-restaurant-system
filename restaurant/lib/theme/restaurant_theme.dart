import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

/// Golden Grill operational brand tokens, deterministic EGP->piaster parser, and status styling.
class RestaurantBrand {
  const RestaurantBrand._();

  static const Color deepOlive = Color(0xFF172706);
  static const Color olive = Color(0xFF384A18);
  static const Color forest = Color(0xFF4F8C12);
  static const Color lime = Color(0xFF9BE03F);
  static const Color softLimeBg = Color(0xFFEEFAD8);
  static const Color surfaceBg = Color(0xFFF4F6F0);
  static const Color cardBorder = Color(0xFFE3E8DD);
  static const Color ink = Color(0xFF151912);
  static const Color mutedInk = Color(0xFF636B60);
  static const Color crimson = Color(0xFFE5484D);
  static const Color softCrimsonBg = Color(0xFFFFF1F2);
  static const Color amber = Color(0xFFD97706);
  static const Color softAmberBg = Color(0xFFFFFBEB);
  static const Color emerald = Color(0xFF15803D);
  static const Color softEmeraldBg = Color(0xFFDCFCE7);

  static ThemeData buildTheme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: olive,
      primary: olive,
      secondary: lime,
      surface: Colors.white,
      error: crimson,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: surfaceBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: ink,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: cardBorder),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF8FAF6),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: forest, width: 1.8),
        ),
      ),
    );
  }

  /// Deterministic integer parsing from EGP user input (e.g. "185" or "185.50") into exact piasters.
  /// Never uses floating-point multiplication so rounding drift cannot occur.
  static int? parseEgpToPiasters(String raw) {
    final clean = P1Formatters.toWesternDigits(raw).trim().replaceAll(',', '');
    if (clean.isEmpty) {
      return null;
    }
    final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(clean);
    if (match == null) {
      return null;
    }
    final whole = int.tryParse(match.group(1)!) ?? 0;
    final fracPart = match.group(2) ?? '';
    final cents = fracPart.isEmpty ? 0 : int.parse(fracPart.padRight(2, '0'));
    final piasters = (whole * 100) + cents;
    return piasters > 0 ? piasters : null;
  }

  static Color statusColor(OrderStatus status) {
    switch (status) {
      case OrderStatus.pendingAcceptance:
        return amber;
      case OrderStatus.preparing:
        return const Color(0xFF2563EB);
      case OrderStatus.ready:
        return forest;
      case OrderStatus.outForDelivery:
        return const Color(0xFF7C3AED);
      case OrderStatus.delivered:
        return emerald;
      case OrderStatus.cancelled:
        return crimson;
    }
  }

  static IconData statusIcon(OrderStatus status) {
    switch (status) {
      case OrderStatus.pendingAcceptance:
        return Icons.notifications_active_rounded;
      case OrderStatus.preparing:
        return Icons.soup_kitchen_rounded;
      case OrderStatus.ready:
        return Icons.inventory_2_rounded;
      case OrderStatus.outForDelivery:
        return Icons.delivery_dining_rounded;
      case OrderStatus.delivered:
        return Icons.check_circle_rounded;
      case OrderStatus.cancelled:
        return Icons.cancel_rounded;
    }
  }

  static String auditActionLabelAr(String action) {
    switch (action) {
      case 'order_created':
        return 'إرسال وتوجيه الطلب';
      case 'order_accepted':
        return 'قبول الفرع وبدء التحضير';
      case 'order_marked_ready':
        return 'اكتمال التحضير وجاهز للدليفري';
      case 'branch_transferred':
        return 'تحويل الطلب لفرع آخر';
      case 'courier_picked_up':
        return 'استلام الدليفري من الفرع';
      case 'order_delivered_pin_verified':
        return 'تسليم للعميل بكود التأكيد وتحصيل النقدية';
      default:
        return action;
    }
  }

  static String actorRoleLabelAr(String rawRole) {
    switch (rawRole) {
      case 'customer':
        return 'العميل';
      case 'branch_staff':
        return 'مدير الفرع';
      case 'owner':
        return 'مالك المطعم / النظام';
      case 'courier':
        return 'مندوب الدليفري';
      default:
        return rawRole;
    }
  }
}
