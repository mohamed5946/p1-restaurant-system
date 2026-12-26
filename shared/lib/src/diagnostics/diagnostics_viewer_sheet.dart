import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../formatting/p1_formatters.dart';
import 'diagnostics_logger.dart';

class DiagnosticsViewerScreen extends StatefulWidget {
  final DiagnosticsLogger logger;
  final String appTitleAr;

  const DiagnosticsViewerScreen({
    super.key,
    required this.logger,
    required this.appTitleAr,
  });

  static Future<void> open(
    BuildContext context, {
    required DiagnosticsLogger logger,
    required String appTitleAr,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DiagnosticsViewerScreen(
          logger: logger,
          appTitleAr: appTitleAr,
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

  Color _levelColor(DiagLevel level) {
    switch (level) {
      case DiagLevel.info:
        return const Color(0xFF4F8C12);
      case DiagLevel.warn:
        return const Color(0xFFD97706);
      case DiagLevel.error:
        return const Color(0xFFE5484D);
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

          return Scaffold(
            backgroundColor: const Color(0xFFF6F7F9),
            appBar: AppBar(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.white,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'سجل التشخيص والأمان',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '${widget.appTitleAr} · بدون أي توكنات أو أسرار',
                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF687066)),
                  ),
                ],
              ),
              actions: [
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
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilterChip(
                          selected: _errorsOnly,
                          label: Text('الأخطاء فقط (${widget.logger.errorCount})'),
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
                                  color: Color(0xFF98A096),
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
                                      backgroundColor: const Color(0xFF9BE03F),
                                      foregroundColor: const Color(0xFF172706),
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
                                          color: Color(0xFF687066),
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
                                  SelectableText(
                                    entry.details,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: Color(0xFF424A40),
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
