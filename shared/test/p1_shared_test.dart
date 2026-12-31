import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p1_shared/p1_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  test('ServerConfigController pins full build-time HTTPS URL, rejects invalid URLs, and purges legacy stored URLs', () async {
    expect(
      kDefaultCloudflareApiUrl,
      'https://p1-restaurant-api.ma4670156.workers.dev',
    );

    expect(() => validateCompiledServerUrl(''), throwsStateError);
    expect(
      () => validateCompiledServerUrl('http://p1-restaurant-api.ma4670156.workers.dev'),
      throwsStateError,
    );
    expect(() => validateCompiledServerUrl('https://localhost'), throwsStateError);

    SharedPreferences.setMockInitialValues(<String, Object>{
      'p1_customer_base_url': 'https://broken-old-url.workers.dev',
    });

    final logger = DiagnosticsLogger();
    final config = ServerConfigController(
      storagePrefix: 'p1_customer',
      logger: logger,
    );
    await config.load();

    // Must ignore and purge legacy saved URL and remain locked to the compiled endpoint
    expect(config.baseUrl, 'https://p1-restaurant-api.ma4670156.workers.dev');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('p1_customer_base_url'), isFalse);

    // Diagnostics log must never expose the server URL
    final report = logger.exportRedactedReport();
    expect(report.contains('workers.dev'), isFalse);
  });

  test('DiagnosticsLogger redacts JWTs, Bearer tokens, passwords, PINs, and server host URLs', () {
    final logger = DiagnosticsLogger();
    logger.error(
      DiagCategory.auth,
      'Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig123',
      'URL https://p1-restaurant-api.ma4670156.workers.dev/api/v1/health Payload {"password":"MySecretPassword","delivery_pin":"4829","token":"abc12345"}',
    );
    final report = logger.exportRedactedReport();
    expect(report.contains('MySecretPassword'), isFalse);
    expect(report.contains('4829'), isFalse);
    expect(report.contains('abc12345'), isFalse);
    expect(report.contains('eyJhbGciOiJIUzI1NiJ9'), isFalse);
    expect(report.contains('ma4670156.workers.dev'), isFalse);
    expect(report.contains('[REDACTED]'), isTrue);
  });

  test('OrderStatus parses returning_to_branch and returned_to_branch cleanly', () {
    expect(
      OrderStatus.fromWire('returning_to_branch'),
      OrderStatus.returningToBranch,
    );
    expect(
      OrderStatus.fromWire('returned_to_branch'),
      OrderStatus.returnedToBranch,
    );
    expect(OrderStatus.returningToBranch.isFailedOrReturned, isTrue);
    expect(OrderStatus.returnedToBranch.isTerminal, isTrue);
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

    await tester.enterText(find.byKey(const ValueKey<String>('otp_box_0')), '111111');
    await tester.pump();
    expect(btn().onPressed, isNotNull);

    await tester.tap(find.byKey(const ValueKey<String>('otp_verify_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('متبقي 3 محاولات'), findsOneWidget);
    expect(btn().onPressed, isNull);

    await tester.enterText(find.byKey(const ValueKey<String>('otp_box_0')), '654321');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('otp_verify_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Identity verified'), findsOneWidget);
  });
}
