import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Official Qadora (قدورة) brand color tokens extracted from the restaurant & uniform reference:
/// - Primary Royal Purple: #5E2299
/// - Deep Slate Purple: #342F50 / #24143D
/// - Golden Yellow Accent: #FAAE09 (paired strictly with dark ink #1F1230 for high readability)
/// - Warm Golden Orange: #EA9508
class QadoraPalette {
  const QadoraPalette._();

  static const Color royalPurple = Color(0xFF5E2299);
  static const Color midPurple = Color(0xFF4A1B7A);
  static const Color deepPurple = Color(0xFF342F50);
  static const Color plumDark = Color(0xFF231338);
  static const Color purpleWash = Color(0xFFF3ECFA);
  static const Color purpleSoftBorder = Color(0xFFD8C6F0);

  static const Color gold = Color(0xFFFAAE09);
  static const Color goldOrange = Color(0xFFEA9508);
  static const Color goldWash = Color(0xFFFFF6DC);
  static const Color goldInk = Color(0xFF1F1230);

  static const Color surfaceBg = Color(0xFFF7F6FA);
  static const Color cardSurface = Colors.white;
  static const Color cardBorder = Color(0xFFE4DFEE);
  static const Color fieldBg = Color(0xFFF4F1F8);

  static const Color titleInk = Color(0xFF1B1329);
  static const Color bodyInk = Color(0xFF2B2338);
  static const Color mutedInk = Color(0xFF6B637B);

  static const Color emerald = Color(0xFF15803D);
  static const Color emeraldWash = Color(0xFFDCFCE7);
  static const Color amber = Color(0xFFD97706);
  static const Color amberWash = Color(0xFFFEF3C7);
  static const Color crimson = Color(0xFFDC2626);
  static const Color crimsonWash = Color(0xFFFFE4E6);
}

/// Official Qadora logo (KADDOURA / KOSHARY & PIZZA) from the single
/// pack master, bundled as `shared/assets/brand/qadora_logo_512.png` — swapping that one
/// file (plus regenerated icons) rebrands every header/login/profile.
/// Falls back to the typographic mark if the asset ever fails to load.
class QadoraBrandMark extends StatelessWidget {
  final double size;
  final bool lightOnDark;
  final String? subtitleAr;

  const QadoraBrandMark({
    super.key,
    this.size = 48,
    this.lightOnDark = true,
    this.subtitleAr,
  });

  static const String logoAsset = 'assets/brand/qadora_logo_512.png';
  static const String logoPackage = 'p1_shared';

  Widget _typographicFallback() {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[QadoraPalette.gold, QadoraPalette.goldOrange],
          ),
          borderRadius: BorderRadius.circular(size * 0.30),
          border: Border.all(
            color: lightOnDark
                ? Colors.white.withValues(alpha: 0.32)
                : QadoraPalette.royalPurple.withValues(alpha: 0.25),
            width: 1.6,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Text(
              'قدورة',
              style: TextStyle(
                color: QadoraPalette.goldInk,
                fontSize: size * 0.33,
                fontWeight: FontWeight.w900,
                height: 1.0,
              ),
            ),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: 'شعار قدورة',
          image: true,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Image.asset(
                logoAsset,
                package: logoPackage,
                width: size,
                height: size,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
              errorBuilder: (_, _, _) => _typographicFallback(),
            ),
          ),
        ),
        if (subtitleAr != null && subtitleAr!.isNotEmpty) ...[
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'قدورة',
                  style: TextStyle(
                    color: lightOnDark ? Colors.white : QadoraPalette.titleInk,
                    fontSize: size * 0.38,
                    fontWeight: FontWeight.w900,
                    height: 1.15,
                  ),
                ),
                Text(
                  subtitleAr!,
                  softWrap: true,
                  style: TextStyle(
                    color: lightOnDark
                        ? QadoraPalette.gold
                        : QadoraPalette.mutedInk,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Audible & tactile operational alert player so new orders, delays, print failures,
/// and status changes never pass silently.
class QadoraAlertCue {
  const QadoraAlertCue._();

  static bool _isTestEnv() =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  static Future<void> play(String soundKey) async {
    if (_isTestEnv()) return;
    try {
      await SystemSound.play(SystemSoundType.alert);
      if (soundKey == 'urgent_order' || soundKey == 'alert_warning') {
        await HapticFeedback.heavyImpact();
      } else {
        await HapticFeedback.mediumImpact();
      }
    } catch (_) {}
  }
}
