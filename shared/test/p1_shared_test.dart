import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p1_shared/p1_shared.dart';

void main() {
  test('P1Formatters enforces Western digits 0-9, compact/full money, and Arabic month dates', () {
    expect(P1Formatters.toWesternDigits('طلب رقم ١٢٣٤٥ - ٠١٠'), 'طلب رقم 12345 - 010');
    expect(P1Formatters.formatMoneyCompactPiasters(16500), '165 جنيه');
    expect(P1Formatters.formatMoneyCompactPiasters(1250000), '12.5 ألف جنيه');
    expect(P1Formatters.formatMoneyFullPiasters(47550), '475.50 جنيه');
    expect(P1Formatters.formatMoneyFullPiasters(16500, alwaysShowCents: true), '165.00 جنيه');

    final formattedDate = P1Formatters.formatArabicMonthDate(
      DateTime(2026, 12, 26, 14, 5).millisecondsSinceEpoch,
    );
    expect(formattedDate.contains('ديسمبر'), isTrue);
    expect(formattedDate.contains('2026'), isTrue);
    expect(RegExp(r'[٠-٩]').hasMatch(formattedDate), isFalse);
  });

  test('DiagnosticsLogger redacts JWTs, Bearer tokens, passwords, and PINs', () {
    final logger = DiagnosticsLogger();
    logger.error(
      DiagCategory.auth,
      'Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig123',
      'Payload {"password":"MySecretPassword","delivery_pin":"4829","token":"abc12345"}',
    );
    final report = logger.exportRedactedReport();
    expect(report.contains('MySecretPassword'), isFalse);
    expect(report.contains('4829'), isFalse);
    expect(report.contains('abc12345'), isFalse);
    expect(report.contains('eyJhbGciOiJIUzI1NiJ9'), isFalse);
    expect(report.contains('[REDACTED]'), isTrue);
  });

  testWidgets('P1AnimatedToggle toggles smoothly without ON/OFF or شغال/مقفول text', (tester) async {
    bool current = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (ctx, setState) => P1AnimatedToggle(
              value: current,
              onChanged: (next) => setState(() => current = next),
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('ON'), findsNothing);
    expect(find.textContaining('OFF'), findsNothing);
    expect(find.textContaining('شغال'), findsNothing);
    expect(find.textContaining('مقفول'), findsNothing);

    await tester.tap(find.byType(P1AnimatedToggle));
    await tester.pumpAndSettle();
    expect(current, isTrue);
  });

  testWidgets('IdentityVerificationCard enables Verify only on 6 digits and handles error/success', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: IdentityVerificationCard(
            onVerifyCode: (code) async {
              if (code == '654321') {
                return const OtpVerifyResult(
                  verified: true,
                  message: 'Identity verified',
                  attemptsLeft: 4,
                  lockedUntil: 0,
                );
              }
              return const OtpVerifyResult(
                verified: false,
                message: 'كود غير صحيح — متبقي 3 محاولات',
                attemptsLeft: 3,
                lockedUntil: 0,
              );
            },
          ),
        ),
      ),
    );

    ElevatedButton btn() =>
        tester.widget<ElevatedButton>(find.byKey(const ValueKey<String>('otp_verify_btn')));

    expect(btn().onPressed, isNull);

    // Paste 6 wrong digits into box 0 -> distributes across all 6 boxes & enables button
    await tester.enterText(find.byKey(const ValueKey<String>('otp_box_0')), '111111');
    await tester.pump();
    expect(btn().onPressed, isNotNull);

    await tester.tap(find.byKey(const ValueKey<String>('otp_verify_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('متبقي 3 محاولات'), findsOneWidget);
    expect(btn().onPressed, isNull); // Boxes cleared automatically on error

    // Enter valid 6 digits -> displays green "Identity verified"
    await tester.enterText(find.byKey(const ValueKey<String>('otp_box_0')), '654321');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('otp_verify_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Identity verified'), findsOneWidget);
  });
}
