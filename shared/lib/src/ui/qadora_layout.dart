import 'package:flutter/material.dart';

import '../formatting/p1_formatters.dart';
import 'qadora_brand.dart';

/// Layout contract for the floating pill navigation bar.
///
/// The bar floats above content (`Scaffold.extendBody = true`) with
/// transparent corners, so every scrollable tab must reserve
/// [QadoraLayout.bottomClearance] at its end and primary actions live in a
/// [QadoraStickyActionBar] above the pill — never underneath it.
class QadoraLayout {
  const QadoraLayout._();

  /// Pill height (64) + its bottom margin (14) + breathing room.
  static const double floatingNavHeight = 64;
  static const double floatingNavBottomMargin = 14;
  static const double bottomClearance = 112;

  /// Bottom padding for a scrollable that sits under the floating pill,
  /// honouring the device safe-area inset.
  static double scrollBottomPadding(BuildContext context) {
    return bottomClearance + MediaQuery.of(context).padding.bottom;
  }

  /// Realistic ETA clamp: server/fixture values outside 5–120 minutes are
  /// display bugs, not promises to the customer.
  static int clampEtaMinutes(int etaMinutes) => etaMinutes.clamp(5, 120);

  static String formatEtaAr(int etaMinutes) =>
      P1Formatters.toWesternDigits('~${clampEtaMinutes(etaMinutes)} دقيقة');

  /// Branch acceptance-delay label with a realistic ceiling. A fixture
  /// order created days ago must not render as "534295:16".
  static String formatAcceptDelayAr({
    required int acceptDeadlineAtMs,
    required bool isOverdue,
    int? nowMs,
  }) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final diffSec = ((acceptDeadlineAtMs - now) / 1000).floor();
    if (isOverdue || diffSec <= 0) {
      final lateMinutes = (diffSec.abs() / 60).ceil();
      if (lateMinutes >= 120) {
        return 'تأخر قبول الفرع أكثر من ساعتين — يلزم تصرف فوري';
      }
      if (lateMinutes >= 60) {
        return P1Formatters.toWesternDigits(
          'تأخر قبول الفرع منذ ساعة و${lateMinutes - 60} دقيقة — يلزم تصرف فوري',
        );
      }
      final secs = (diffSec.abs() % 60).toString().padLeft(2, '0');
      return P1Formatters.toWesternDigits(
        'تأخر قبول الفرع منذ ${lateMinutes - 1 < 0 ? 0 : lateMinutes - 1}:$secs — يلزم تصرف فوري',
      );
    }
    final cappedSec = diffSec > 3600 ? 3600 : diffSec;
    final mins = cappedSec ~/ 60;
    final secs = (cappedSec % 60).toString().padLeft(2, '0');
    return P1Formatters.toWesternDigits(
        'متبقي $mins:$secs للقبول — مهلة الاعتماد 10 دقائق',
      );
  }
}

/// Sticky primary-action area that always sits above the floating pill:
/// cart confirmation, delivery completion, and similar must be reachable
/// without scrolling and never covered by the navigation bar.
class QadoraStickyActionBar extends StatelessWidget {
  final Widget child;
  final bool aboveFloatingNav;

  const QadoraStickyActionBar({
    super.key,
    required this.child,
    this.aboveFloatingNav = true,
  });

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final clearance = aboveFloatingNav
        ? QadoraLayout.floatingNavHeight +
            QadoraLayout.floatingNavBottomMargin +
            10 +
            bottomInset
        : bottomInset + 12;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 10, 16, clearance),
      decoration: BoxDecoration(
        color: QadoraPalette.surfaceBg.withValues(alpha: 0.97),
        border: const Border(
          top: BorderSide(color: QadoraPalette.cardBorder),
        ),
        boxShadow: [
          BoxShadow(
            color: QadoraPalette.plumDark.withValues(alpha: 0.08),
            blurRadius: 18,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Polished placeholder for products without a real photo yet: Qadora
/// purple/gold wash, category icon, and the brand mark — never a broken
/// image glyph and never an invented food photo.
class QadoraProductPlaceholder extends StatelessWidget {
  final IconData icon;
  final String? labelAr;

  const QadoraProductPlaceholder({
    super.key,
    this.icon = Icons.restaurant_rounded,
    this.labelAr,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: <Color>[QadoraPalette.purpleWash, QadoraPalette.goldWash],
        ),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.85),
              shape: BoxShape.circle,
              border: Border.all(color: QadoraPalette.purpleSoftBorder),
            ),
            child: Icon(icon, size: 26, color: QadoraPalette.royalPurple),
          ),
          if (labelAr != null && labelAr!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                labelAr!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: QadoraPalette.mutedInk,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Thin connection-state banner: visible only while reconnecting or in
/// bounded fallback, so a silent disconnect can never look like "no orders".
class QadoraRealtimeBanner extends StatelessWidget {
  final String stateName;
  final String labelAr;

  const QadoraRealtimeBanner({
    super.key,
    required this.stateName,
    required this.labelAr,
  });

  @override
  Widget build(BuildContext context) {
    if (stateName != 'reconnecting' && stateName != 'fallbackPolling') {
      return const SizedBox.shrink();
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      color: QadoraPalette.amberWash,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: QadoraPalette.amber,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            labelAr,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: QadoraPalette.amber,
            ),
          ),
        ],
      ),
    );
  }
}
