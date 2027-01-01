import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../contracts/courier_registration_code.dart';
import '../formatting/p1_formatters.dart';
import '../models/domain_models.dart';
import 'qadora_brand.dart';

/// Circular ring that gradually empties over the code's lifetime, like
/// Google Authenticator. [fraction] 1.0 = freshly issued, 0.0 = expired.
/// This ring is the primary expiry display — there is no numeric seconds
/// counter next to the code.
class CourierCodeRing extends StatelessWidget {
  final double fraction;
  final bool urgent;
  final double size;

  const CourierCodeRing({
    super.key,
    required this.fraction,
    this.urgent = false,
    this.size = 54,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _CourierCodeRingPainter(
          fraction: fraction.clamp(0.0, 1.0).toDouble(),
          color: urgent ? QadoraPalette.crimson : QadoraPalette.goldOrange,
          trackColor: QadoraPalette.purpleWash,
        ),
        child: Center(
          child: Icon(
            Icons.delivery_dining_rounded,
            size: size * 0.42,
            color: urgent
                ? QadoraPalette.crimson
                : QadoraPalette.royalPurple,
          ),
        ),
      ),
    );
  }
}

class _CourierCodeRingPainter extends CustomPainter {
  final double fraction;
  final Color color;
  final Color trackColor;

  const _CourierCodeRingPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.11;
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(stroke / 2);
    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawCircle(rect.center, arcRect.width / 2, track);
    if (fraction <= 0) return;
    final arc = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    // Starts at the top and shrinks clockwise as time runs out.
    canvas.drawArc(
      arcRect,
      -math.pi / 2,
      math.pi * 2 * fraction,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(_CourierCodeRingPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor;
}

/// «كود تسجيل الدليفري» — the branch manager's rotating 4-digit code.
///
/// Visible only to the owner and branch staff. The owner picks a branch;
/// branch staff always see their own branch. The ring beside the code
/// empties over the 2 minutes, synced to the server clock via
/// `serverTimeMs`; at expiry [onExpired] fires so the caller refetches,
/// and a rotated code (after use) resets the ring immediately because the
/// new code carries a fresh expiry.
class CourierRegistrationCodeCard extends StatefulWidget {
  final UserRole? role;
  final List<BranchModel> branches;

  /// Owner's currently selected branch (ignored for branch staff).
  final String? selectedBranchId;

  /// Branch staff's own assigned branch.
  final String? userBranchId;

  final CourierRegistrationCode? code;
  final bool isLoading;
  final String? errorAr;
  final ValueChanged<String> onBranchSelected;
  final VoidCallback onRefresh;

  /// Fired once when the displayed code reaches expiry.
  final VoidCallback? onExpired;

  /// Injectable clock for tests.
  final int Function()? nowMsProvider;

  const CourierRegistrationCodeCard({
    super.key,
    required this.role,
    required this.branches,
    required this.selectedBranchId,
    required this.userBranchId,
    required this.code,
    required this.isLoading,
    required this.errorAr,
    required this.onBranchSelected,
    required this.onRefresh,
    this.onExpired,
    this.nowMsProvider,
  });

  @override
  State<CourierRegistrationCodeCard> createState() =>
      _CourierRegistrationCodeCardState();
}

class _CourierRegistrationCodeCardState
    extends State<CourierRegistrationCodeCard> {
  Timer? _ticker;
  int? _expiryNotifiedForMs;

  int get _nowMs =>
      widget.nowMsProvider?.call() ??
      DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    _startTicker();
    if (widget.code == null && !widget.isLoading && widget.errorAr == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.code == null) widget.onRefresh();
      });
    }
  }

  @override
  void didUpdateWidget(CourierRegistrationCodeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.code?.expiresAtMs != widget.code?.expiresAtMs) {
      // Rotated code: ring resets from the new expiry on the next frame.
      _expiryNotifiedForMs = null;
    }
    _startTicker();
  }

  void _startTicker() {
    _ticker?.cancel();
    if (widget.code == null) return;
    // ~10fps is plenty smooth for a 2-minute ring and cheap on battery.
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted) return;
      final code = widget.code;
      if (code != null &&
          code.isExpiredAt(_nowMs) &&
          _expiryNotifiedForMs != code.expiresAtMs) {
        _expiryNotifiedForMs = code.expiresAtMs;
        widget.onExpired?.call();
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!canRoleViewCourierRegistrationCode(widget.role)) {
      return const SizedBox.shrink();
    }
    final isOwner = widget.role == UserRole.owner;
    final branchId = resolveCourierCodeBranchId(
      role: widget.role,
      userBranchId: widget.userBranchId,
      selectedBranchId: widget.selectedBranchId,
      branchIds: widget.branches.map((b) => b.id).toList(),
    );
    BranchModel? branch;
    for (final b in widget.branches) {
      if (b.id == branchId) branch = b;
    }
    final code = widget.code;
    final nowMs = _nowMs;
    final fraction = code?.remainingFractionAt(nowMs) ?? 0;
    final remainingMs = code?.remainingMsAt(nowMs) ?? 0;
    final urgent = code != null && remainingMs <= 15000;

    return Container(
      key: const ValueKey<String>('courier_registration_code_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: QadoraPalette.purpleSoftBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.pin_rounded,
                color: QadoraPalette.royalPurple,
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Text(
                  'كود تسجيل الدليفري',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: QadoraPalette.titleInk,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey<String>('courier_code_refresh_btn'),
                tooltip: 'تحديث الكود',
                onPressed: widget.isLoading ? null : widget.onRefresh,
                icon: widget.isLoading
                    ? const SizedBox(
                        width: 19,
                        height: 19,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: QadoraPalette.royalPurple,
                        ),
                      )
                    : const Icon(
                        Icons.refresh_rounded,
                        color: QadoraPalette.royalPurple,
                      ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'ادي الكود ده للمندوب الجديد وهو بيسجل حسابه من برنامج الدليفري. '
            'الكود بيتجدد كل دقيقتين، وبيتلغي فورًا بعد ما ييستخدم مرة واحدة.',
            style: TextStyle(
              fontSize: 12.5,
              color: QadoraPalette.mutedInk,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          if (isOwner && widget.branches.isNotEmpty)
            DropdownButtonFormField<String>(
              key: const ValueKey<String>('courier_code_branch_dropdown'),
              initialValue: branchId,
              decoration: const InputDecoration(labelText: 'الفرع'),
              items: widget.branches
                  .map(
                    (b) => DropdownMenuItem<String>(
                      value: b.id,
                      child: Text(b.nameAr),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) widget.onBranchSelected(v);
              },
            )
          else
            Row(
              children: [
                const Icon(
                  Icons.storefront_rounded,
                  size: 18,
                  color: QadoraPalette.royalPurple,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    branch?.nameAr ?? 'فرعك المسند',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: QadoraPalette.bodyInk,
                    ),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 14),
          if (widget.errorAr != null && widget.errorAr!.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: QadoraPalette.crimsonWash,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: QadoraPalette.crimson,
                    size: 19,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      P1Formatters.toWesternDigits(widget.errorAr!),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: QadoraPalette.crimson,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (code == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Center(
                child: Text(
                  'جارٍ جلب الكود الحالي…',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: QadoraPalette.mutedInk,
                  ),
                ),
              ),
            )
          else
            Semantics(
              label: 'كود تسجيل الدليفري الحالي، '
                  'متبقي ${code.remainingLabelAt(nowMs)} على انتهائه',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CourierCodeRing(
                    key: const ValueKey<String>('courier_code_ring'),
                    fraction: fraction,
                    urgent: urgent,
                  ),
                  const SizedBox(width: 18),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      code.code,
                      key: const ValueKey<String>('courier_code_value'),
                      style: TextStyle(
                        fontSize: 46,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 10,
                        color: urgent
                            ? QadoraPalette.crimson
                            : QadoraPalette.royalPurple,
                        height: 1.1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
