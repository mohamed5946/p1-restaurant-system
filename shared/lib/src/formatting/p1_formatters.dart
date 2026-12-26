import 'package:flutter/services.dart';

/// Deterministic Western digits (0-9), money (piasters -> EGP), and Arabic month date formatters.
class P1Formatters {
  const P1Formatters._();

  static const List<String> _arabicMonths = <String>[
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر',
  ];

  /// Converts any Eastern Arabic (٠-٩) or Persian (۰-۹) digits to Western digits (0-9).
  static String toWesternDigits(String input) {
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      if (rune >= 0x0660 && rune <= 0x0669) {
        buffer.writeCharCode(0x30 + (rune - 0x0660));
      } else if (rune >= 0x06F0 && rune <= 0x06F9) {
        buffer.writeCharCode(0x30 + (rune - 0x06F0));
      } else {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString();
  }

  static String _groupThousands(int value) {
    final negative = value < 0;
    final digits = value.abs().toString();
    final buf = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) {
        buf.write(',');
      }
      buf.write(digits[i]);
    }
    return negative ? '-${buf.toString()}' : buf.toString();
  }

  /// Compact list formatter: no fractional piasters in lists, abbreviates large amounts >= 10,000 EGP.
  static String formatMoneyCompactPiasters(int piasters, {bool arabic = true}) {
    final negative = piasters < 0;
    final absPiasters = piasters.abs();
    final wholeEgp = (absPiasters / 100).round();
    final sign = negative ? '-' : '';

    if (wholeEgp >= 1000000) {
      final millions = wholeEgp / 1000000.0;
      final txt = millions % 1 == 0
          ? millions.toInt().toString()
          : millions.toStringAsFixed(1);
      return arabic ? '$sign$txt مليون جنيه' : '${sign}EGP ${txt}M';
    }
    if (wholeEgp >= 10000) {
      final thousands = wholeEgp / 1000.0;
      final txt = thousands % 1 == 0
          ? thousands.toInt().toString()
          : thousands.toStringAsFixed(1);
      return arabic ? '$sign$txt ألف جنيه' : '${sign}EGP ${txt}K';
    }
    final grouped = _groupThousands(wholeEgp);
    return arabic ? '$sign$grouped جنيه' : '${sign}EGP $grouped';
  }

  /// Exact detail formatter: shows full grouped amount including exact piasters when present (or .00 when exact).
  static String formatMoneyFullPiasters(
    int piasters, {
    bool arabic = true,
    bool alwaysShowCents = false,
  }) {
    final negative = piasters < 0;
    final absPiasters = piasters.abs();
    final whole = absPiasters ~/ 100;
    final cents = absPiasters % 100;
    final sign = negative ? '-' : '';
    final grouped = _groupThousands(whole);
    final hasCents = cents > 0 || alwaysShowCents;
    final numPart = hasCents
        ? '$grouped.${cents.toString().padLeft(2, '0')}'
        : grouped;
    return arabic ? '$sign$numPart جنيه' : '${sign}EGP $numPart';
  }

  /// Formats epoch milliseconds using Arabic month name and Western digits 0-9.
  static String formatArabicMonthDate(int epochMs, {bool includeTime = true}) {
    if (epochMs <= 0) return 'غير محدد';
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs).toLocal();
    final monthName = _arabicMonths[dt.month - 1];
    final datePart = '${dt.day} $monthName ${dt.year}';
    if (!includeTime) return toWesternDigits(datePart);

    final isPm = dt.hour >= 12;
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = isPm ? 'م' : 'ص';
    return toWesternDigits('$datePart · $hour12:$minute $period');
  }
}

/// TextInputFormatter that normalizes any Eastern Arabic numerals into Western 0-9 as the user types.
class WesternDigitsTextInputFormatter extends TextInputFormatter {
  const WesternDigitsTextInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final converted = P1Formatters.toWesternDigits(newValue.text);
    return newValue.copyWith(text: converted);
  }
}
