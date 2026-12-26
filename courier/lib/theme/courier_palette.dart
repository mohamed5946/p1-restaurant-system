import 'package:flutter/material.dart';

/// Golden Grill Courier design tokens:
/// Deep forest / slate olive headers + high-visibility lime CTAs + crisp white daylight-legible cards.
class CourierPalette {
  const CourierPalette._();

  static const Color forestInk = Color(0xFF1F2D12);
  static const Color forestDeep = Color(0xFF141E0B);
  static const Color forestMid = Color(0xFF2B3E19);

  static const Color limeVolt = Color(0xFF9BE03F);
  static const Color limeInk = Color(0xFF172706);
  static const Color mossGreen = Color(0xFF4F8C12);
  static const Color limeWash = Color(0xFFEEFAD8);

  static const Color canvasBg = Color(0xFFF4F6F1);
  static const Color cardBg = Colors.white;
  static const Color surfaceMuted = Color(0xFFF7F9F5);
  static const Color borderSubtle = Color(0xFFE2E7DD);

  static const Color bodyInk = Color(0xFF151912);
  static const Color secondaryInk = Color(0xFF3E473B);
  static const Color mutedInk = Color(0xFF646D61);

  static const Color dangerRed = Color(0xFFE5484D);
  static const Color dangerInk = Color(0xFFBE123C);
  static const Color dangerWash = Color(0xFFFFF1F2);

  static const Color amberWarn = Color(0xFFD97706);
  static const Color amberInk = Color(0xFF92400E);
  static const Color amberWash = Color(0xFFFFFBEB);

  static const Color successGreen = Color(0xFF15803D);
  static const Color successBorder = Color(0xFF16A34A);
  static const Color successWash = Color(0xFFDCFCE7);

  static BoxDecoration cardDecoration({
    Color borderColor = borderSubtle,
    double borderWidth = 1.2,
    double radius = 20,
    Color backgroundColor = cardBg,
  }) {
    return BoxDecoration(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor, width: borderWidth),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.045),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ],
    );
  }

  static ThemeData buildTheme() {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: mossGreen,
      brightness: Brightness.light,
      primary: forestInk,
      secondary: limeVolt,
      surface: cardBg,
      error: dangerRed,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: baseScheme,
      scaffoldBackgroundColor: canvasBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: forestInk,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceMuted,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: borderSubtle, width: 1.3),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: borderSubtle, width: 1.3),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: mossGreen, width: 1.9),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: dangerRed, width: 1.5),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: forestInk,
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
