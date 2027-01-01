import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../contracts/gateways.dart';
import '../formatting/p1_formatters.dart';
import '../ui/qadora_brand.dart';
import 'diagnostics_logger.dart';

/// Categorized Diagnostics Viewer with optional live server health summary
/// (displays connection status, branches count, and latency ONLY — NEVER displays or edits the server URL).
class DiagnosticsViewerScreen extends StatefulWidget {
  final DiagnosticsLogger logger;
  final String appTitleAr;
  final AuthGateway? authGateway;

  const DiagnosticsViewerScreen({
    super.key,
    required this.logger,
    required this.appTitleAr,
    this.authGateway,
  });

  static Future<void> open(
    BuildContext context, {
    required DiagnosticsLogger logger,
    required String appTitleAr,
    AuthGateway? authGateway,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DiagnosticsViewerScreen(
          logger: logger,
          appTitleAr: appTitleAr,
          authGateway: authGateway,
        ),
      ),
    );
  }

  @override
  State<DiagnosticsViewerScreen> createState() => _DiagnosticsViewerScreenState();
}

class _DiagnosticsViewerScreenState extends State<DiagnosticsViewerScreen> {
  DiagCategory? _selectedCategory;
  bool _errorsOnly = false;
  bool _checkingHealth = false;
  ServerHealthStatus? _healthStatus;

  @override
  void initState() {
    super.initState();
    if (widget.authGateway != null) {
      _runHealthCheck();
    }
  }

  Future<void> _runHealthCheck() async {
    final gw = widget.authGateway;
    if (gw == null || _checkingHealth) return;
    setState(() => _checkingHealth = true);
    final res = await gw.checkServerHealth();
    if (!mounted) return;
    setState(() {
      _healthStatus = res;
      _checkingHealth = false;
    });
  }

  Color _levelColor(DiagLevel level) {
    switch (level) {
      case DiagLevel.info:
        return QadoraPalette.royalPurple;
      case DiagLevel.warn:
        return QadoraPalette.amber;
      case DiagLevel.error:
        return QadoraPalette.crimson;
    }
  }

  String _levelLabelAr(DiagLevel level) {
    switch (level) {
      case DiagLevel.info:
        return 'معلومة';
      case DiagLevel.warn:
        return 'تنبيه';
      case DiagLevel.error:
        return 'خطأ';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AnimatedBuilder(
        animation: widget.logger,
        builder: (context, _) {
          final filtered = widget.logger.entries.where((e) {
            if (_selectedCategory != null && e.category != _selectedCategory) {
              return false;
            }
            if (_errorsOnly && e.level != DiagLevel.error) {
              return false;
            }
            return true;
          }).toList();

          final h = _healthStatus;

          return Scaffold(
            backgroundColor: QadoraPalette.surfaceBg,
            appBar: AppBar(
              backgroundColor: QadoraPalette.royalPurple,
              foregroundColor: Colors.white,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'سجل التشخيص والأمان',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '${widget.appTitleAr} · بدون أي أسرار أو أكواد أو روابط',
                    style: const TextStyle(fontSize: 11.5, color: Color(0xFFE6DAF5)),
                  ),
                ],
              ),
              actions: [
                if (widget.authGateway != null)
                  IconButton(
                    tooltip: 'فحص الاتصال',
                    onPressed: _checkingHealth ? null : _runHealthCheck,
                    icon: _checkingHealth
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: QadoraPalette.gold,
                            ),
                          )
                        : const Icon(Icons.network_check_rounded),
                  ),
                IconButton(
                  tooltip: 'نسخ التقرير',
                  onPressed: filtered.isEmpty
                      ? null
                      : () async {
                          await Clipboard.setData(
                            ClipboardData(text: widget.logger.exportRedactedReport()),
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('تم نسخ تقرير التشخيص المنقّح للحافظة'),
                            ),
                          );
                        },
                  icon: const Icon(Icons.copy_all_rounded),
                ),
                IconButton(
                  tooltip: 'مسح السجل',
                  onPressed: widget.logger.entries.isEmpty
                      ? null
                      : () => widget.logger.clear(),
                  icon: const Icon(Icons.delete_sweep_rounded),
                ),
              ],
            ),
            body: Column(
              children: [
                // Simple Connection Health Banner (Zero URL display, Zero edit controls!)
                if (widget.authGateway != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: h == null
                          ? Colors.white
                          : (h.ok ? QadoraPalette.emeraldWash : QadoraPalette.crimsonWash),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: h == null
                            ? QadoraPalette.cardBorder
                            : (h.ok ? QadoraPalette.emerald : QadoraPalette.crimson),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          h == null
                              ? Icons.sync_rounded
                              : (h.ok ? Icons.check_circle_rounded : Icons.cloud_off_rounded),
                          color: h == null
                              ? QadoraPalette.royalPurple
                              : (h.ok ? QadoraPalette.emerald : QadoraPalette.crimson),
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            h == null
                                ? 'جارٍ فحص حالة الاتصال السحابي...'
                                : h.ok
                                    ? P1Formatters.toWesternDigits(
                                        'الاتصال السحابي سليم · الفروع المسجلة: ${h.branchesCount} · الاستجابة: ${h.latencyMs} مللي ثانية',
                                      )
                                    : P1Formatters.toWesternDigits(
                                        'غير متصل حاليًا · ${h.errorAr ?? "تحقق من الإنترنت"}',
                                      ),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: h == null
                                  ? QadoraPalette.bodyInk
                                  : (h.ok ? QadoraPalette.emerald : QadoraPalette.crimson),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilterChip(
                          selected: _errorsOnly,
                          label: Text(
                            P1Formatters.toWesternDigits(
                              'الأخطاء فقط (${widget.logger.errorCount})',
                            ),
                          ),
                          onSelected: (val) => setState(() => _errorsOnly = val),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          selected: _selectedCategory == null,
                          label: const Text('كل التصنيفات'),
                          onSelected: (_) => setState(() => _selectedCategory = null),
                        ),
                        const SizedBox(width: 8),
                        ...DiagCategory.values.map((cat) {
                          return Padding(
                            padding: const EdgeInsetsDirectional.only(end: 8),
                            child: ChoiceChip(
                              selected: _selectedCategory == cat,
                              label: Text(cat.labelAr),
                              onSelected: (_) => setState(
                                () => _selectedCategory =
                                    _selectedCategory == cat ? null : cat,
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.fact_check_outlined,
                                  size: 48,
                                  color: QadoraPalette.mutedInk,
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'لا توجد سجلات مطابقة للفلتر الحالي',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                if (_selectedCategory != null || _errorsOnly)
                                  FilledButton(
                                    onPressed: () => setState(() {
                                      _selectedCategory = null;
                                      _errorsOnly = false;
                                    }),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: QadoraPalette.gold,
                                      foregroundColor: QadoraPalette.goldInk,
                                    ),
                                    child: const Text(
                                      'إظهار كل السجلات',
                                      style: TextStyle(fontWeight: FontWeight.w800),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(14),
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (_, idx) {
                            final entry = filtered[idx];
                            final accent = _levelColor(entry.level);
                            return Container(
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: accent.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(99),
                                        ),
                                        child: Text(
                                          '${_levelLabelAr(entry.level)} · ${entry.category.labelAr}',
                                          style: TextStyle(
                                            color: accent,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      const Spacer(),
                                      Text(
                                        P1Formatters.formatArabicMonthDate(
                                          entry.timestampMs,
                                        ),
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: QadoraPalette.mutedInk,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    entry.action,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  if (entry.occurrenceCount > 1)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: Text(
                                        P1Formatters.toWesternDigits(
                                          'تكرر ${entry.occurrenceCount} مرة · آخر مرة ${P1Formatters.formatArabicMonthDate(entry.lastTimestampMs)}',
                                        ),
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                          color: QadoraPalette.amber,
                                        ),
                                      ),
                                    ),
                                  SelectableText(
                                    entry.details,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: QadoraPalette.bodyInk,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
