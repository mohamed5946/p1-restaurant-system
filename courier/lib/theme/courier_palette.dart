import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

/// Qadora Courier design tokens:
/// Royal Purple (`#5E2299`) & Deep Purple (`#342F50`) headers + high-contrast
/// Golden Yellow (`#FAAE09`) CTAs with dark readable ink (`#1F1230`) + crisp white cards.
class CourierPalette {
  const CourierPalette._();

  static const Color royalPurple = QadoraPalette.royalPurple;
  static const Color deepPurple = QadoraPalette.deepPurple;
  static const Color nightPurple = QadoraPalette.plumDark;

  static const Color gold = QadoraPalette.gold;
  static const Color goldOrange = QadoraPalette.goldOrange;
  static const Color goldInk = QadoraPalette.goldInk;
  static const Color goldWash = QadoraPalette.goldWash;
  static const Color purpleWash = QadoraPalette.purpleWash;

  static const Color canvasBg = QadoraPalette.surfaceBg;
  static const Color cardBg = Colors.white;
  static const Color surfaceMuted = QadoraPalette.fieldBg;
  static const Color borderSubtle = QadoraPalette.cardBorder;

  static const Color bodyInk = QadoraPalette.titleInk;
  static const Color secondaryInk = Color(0xFF3D3450);
  static const Color mutedInk = QadoraPalette.mutedInk;

  static const Color dangerRed = QadoraPalette.crimson;
  static const Color dangerInk = Color(0xFF991B1B);
  static const Color dangerWash = QadoraPalette.crimsonWash;

  static const Color amberWarn = QadoraPalette.amber;
  static const Color amberInk = Color(0xFF92400E);
  static const Color amberWash = QadoraPalette.amberWash;

  static const Color successGreen = QadoraPalette.emerald;
  static const Color successBorder = Color(0xFF16A34A);
  static const Color successWash = QadoraPalette.emeraldWash;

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
          color: royalPurple.withValues(alpha: 0.045),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ],
    );
  }

  static ThemeData buildTheme() {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: royalPurple,
      brightness: Brightness.light,
      primary: royalPurple,
      secondary: gold,
      surface: cardBg,
      error: dangerRed,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: baseScheme,
      scaffoldBackgroundColor: canvasBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: royalPurple,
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
          borderSide: const BorderSide(color: royalPurple, width: 1.9),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: dangerRed, width: 1.5),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: nightPurple,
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
