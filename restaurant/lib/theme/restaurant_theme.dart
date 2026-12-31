import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

/// Qadora (قدورة) operational brand tokens (Royal Purple & Golden Yellow),
/// deterministic EGP->piaster parser, and status styling.
class RestaurantBrand {
  const RestaurantBrand._();

  static const Color deepPurple = QadoraPalette.deepPurple;
  static const Color royalPurple = QadoraPalette.royalPurple;
  static const Color plumDark = QadoraPalette.plumDark;
  static const Color gold = QadoraPalette.gold;
  static const Color goldOrange = QadoraPalette.goldOrange;
  static const Color goldInk = QadoraPalette.goldInk;
  static const Color softPurpleBg = QadoraPalette.purpleWash;
  static const Color softGoldBg = QadoraPalette.goldWash;
  static const Color surfaceBg = QadoraPalette.surfaceBg;
  static const Color cardBorder = QadoraPalette.cardBorder;
  static const Color ink = QadoraPalette.titleInk;
  static const Color mutedInk = QadoraPalette.mutedInk;
  static const Color crimson = QadoraPalette.crimson;
  static const Color softCrimsonBg = QadoraPalette.crimsonWash;
  static const Color amber = QadoraPalette.amber;
  static const Color softAmberBg = QadoraPalette.amberWash;
  static const Color emerald = QadoraPalette.emerald;
  static const Color softEmeraldBg = QadoraPalette.emeraldWash;

  static ThemeData buildTheme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: royalPurple,
      primary: royalPurple,
      secondary: gold,
      surface: Colors.white,
      error: crimson,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: surfaceBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: royalPurple,
        surfaceTintColor: royalPurple,
        foregroundColor: Colors.white,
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
        fillColor: QadoraPalette.fieldBg,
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
          borderSide: const BorderSide(color: royalPurple, width: 1.8),
        ),
      ),
    );
  }

  /// Deterministic integer parsing from EGP user input (e.g. "65" or "65.50") into exact piasters.
  /// Allows 0 when [allowZero] is true (e.g. free option choices).
  static int? parseEgpToPiasters(String raw, {bool allowZero = false}) {
    final clean = P1Formatters.toWesternDigits(raw).trim().replaceAll(',', '');
    if (clean.isEmpty) {
      return allowZero ? 0 : null;
    }
    final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(clean);
    if (match == null) {
      return null;
    }
    final whole = int.tryParse(match.group(1)!) ?? 0;
    final fracPart = match.group(2) ?? '';
    final cents = fracPart.isEmpty ? 0 : int.parse(fracPart.padRight(2, '0'));
    final piasters = (whole * 100) + cents;
    if (allowZero) {
      return piasters >= 0 ? piasters : null;
    }
    return piasters > 0 ? piasters : null;
  }

  static String formatPiastersInputEgp(int piasters) {
    final whole = piasters ~/ 100;
    final rem = piasters % 100;
    if (rem == 0) {
      return '$whole';
    }
    return '$whole.${rem.toString().padLeft(2, '0')}';
  }

  static Color statusColor(OrderStatus status) {
    switch (status) {
      case OrderStatus.pendingAcceptance:
        return amber;
      case OrderStatus.preparing:
        return royalPurple;
      case OrderStatus.ready:
        return emerald;
      case OrderStatus.outForDelivery:
        return const Color(0xFF2563EB);
      case OrderStatus.delivered:
        return emerald;
      case OrderStatus.cancelled:
        return crimson;
      case OrderStatus.returningToBranch:
        return crimson;
      case OrderStatus.returnedToBranch:
        return mutedInk;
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
      case OrderStatus.returningToBranch:
        return Icons.assignment_return_rounded;
      case OrderStatus.returnedToBranch:
        return Icons.inventory_rounded;
    }
  }

  static String auditActionLabelAr(String action) {
    switch (action) {
      case 'order_created':
      case 'order_created_and_routed':
        return 'إرسال وتوجيه الطلب';
      case 'customer_cancelled_before_accept':
        return 'إلغاء من العميل قبل القبول';
      case 'order_accepted':
      case 'branch_accepted_and_printed':
        return 'قبول الفرع وطباعة البون';
      case 'order_marked_ready':
        return 'اكتمال التحضير وجاهز للدليفري';
      case 'branch_transferred':
        return 'تحويل الطلب لفرع آخر';
      case 'courier_picked_up':
        return 'استلام الدليفري من الفرع';
      case 'order_delivered_pin_verified':
        return 'تسليم للعميل بكود التأكيد وتحصيل النقدية';
      case 'courier_reported_delivery_failed':
        return 'فشل توصيل — راجع للفرع';
      case 'branch_confirmed_return':
        return 'تأكيد استلام المرتجع بالفرع وتحرير المندوب';
      default:
        return action;
    }
  }

  static String actorRoleLabelAr(String rawRole) {
    switch (rawRole) {
      case 'customer':
        return 'العميل';
      case 'branch_staff':
        return 'مسؤول الفرع';
      case 'owner':
        return 'مالك المطعم / النظام';
      case 'courier':
        return 'مندوب الدليفري';
      default:
        return rawRole;
    }
  }
}
