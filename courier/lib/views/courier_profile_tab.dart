import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/courier_palette.dart';
import '../view_models/courier_view_model.dart';

class CourierProfileTab extends StatelessWidget {
  final CourierViewModel viewModel;

  const CourierProfileTab({
    super.key,
    required this.viewModel,
  });

  @override
  Widget build(BuildContext context) {
    final user = viewModel.currentUser;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 116),
      children: [
        // 1. Courier Identity Header Card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: <Color>[
                CourierPalette.royalPurple,
                CourierPalette.deepPurple,
              ],
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const QadoraBrandMark(size: 54),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user?.name ?? 'كابتن قدورة',
                          softWrap: true,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          P1Formatters.toWesternDigits(
                            '${user?.phone ?? ""} · ${user?.role.labelAr ?? "مندوب دليفري"}',
                          ),
                          style: const TextStyle(
                            color: Color(0xFFE0D7F2),
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: CourierPalette.successWash,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.verified_rounded,
                      size: 16,
                      color: CourierPalette.successGreen,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'حساب مندوب مسجل بكود الفرع',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: CourierPalette.successGreen,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2. Safe Diagnostics Card (NO Server URL UI or Raw URL Display!)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: CourierPalette.cardDecoration(radius: 20),
          child: AnimatedBuilder(
            animation: viewModel.logger,
            builder: (context, _) {
              final count = viewModel.logger.entries.length;
              final errCount = viewModel.logger.errorCount;
              return Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                child: ListTile(
                key: const ValueKey<String>('profile_diagnostics_tile'),
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: CourierPalette.purpleWash,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.monitor_heart_outlined,
                    color: CourierPalette.royalPurple,
                  ),
                ),
                title: const Text(
                  'حالة الاتصال وسجل التشخيص',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: CourierPalette.bodyInk,
                  ),
                ),
                subtitle: Text(
                  P1Formatters.toWesternDigits(
                    'إجمالي الأحداث: $count · الأخطاء: $errCount (بدون روابط أو أسرار)',
                  ),
                  style: const TextStyle(
                    fontSize: 12,
                    color: CourierPalette.mutedInk,
                  ),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  DiagnosticsViewerScreen.open(
                    context,
                    logger: viewModel.logger,
                    authGateway: viewModel.authGateway,
                    appTitleAr: 'قدورة — برنامج المندوب',
                  );
                },
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 18),

        // 3. Logout Button
        SizedBox(
          height: 50,
          child: OutlinedButton.icon(
            key: const ValueKey<String>('courier_logout_btn'),
            onPressed: () => viewModel.logout(),
            style: OutlinedButton.styleFrom(
              foregroundColor: CourierPalette.dangerRed,
              backgroundColor: Colors.white,
              side: const BorderSide(
                color: CourierPalette.dangerRed,
                width: 1.5,
              ),
              shape: const StadiumBorder(),
            ),
            icon: const Icon(Icons.logout_rounded),
            label: const Text(
              'تسجيل الخروج من الحساب',
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
