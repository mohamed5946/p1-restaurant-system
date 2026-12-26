import 'package:flutter/material.dart';
import '../contracts/gateways.dart';
import '../diagnostics/diagnostics_logger.dart';
import '../diagnostics/diagnostics_viewer_sheet.dart';
import '../formatting/p1_formatters.dart';
import '../network/server_config_controller.dart';

/// Allows Selena / Mohamed to update the Cloudflare Worker API URL at runtime
/// inside any of the 3 apps without rebuilding, test live connectivity, and open Diagnostics.
class ServerConnectionSheet extends StatefulWidget {
  final ServerConfigController config;
  final AuthGateway authGateway;
  final DiagnosticsLogger logger;
  final String appTitleAr;

  const ServerConnectionSheet({
    super.key,
    required this.config,
    required this.authGateway,
    required this.logger,
    required this.appTitleAr,
  });

  static Future<void> show(
    BuildContext context, {
    required ServerConfigController config,
    required AuthGateway authGateway,
    required DiagnosticsLogger logger,
    required String appTitleAr,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (_) => ServerConnectionSheet(
        config: config,
        authGateway: authGateway,
        logger: logger,
        appTitleAr: appTitleAr,
      ),
    );
  }

  @override
  State<ServerConnectionSheet> createState() => _ServerConnectionSheetState();
}

class _ServerConnectionSheetState extends State<ServerConnectionSheet> {
  late final TextEditingController _urlCtrl;
  bool _testing = false;
  ServerHealthStatus? _health;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: widget.config.baseUrl);
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAndTest() async {
    final next = _urlCtrl.text.trim();
    if (next.isEmpty) return;
    setState(() {
      _testing = true;
      _health = null;
    });
    await widget.config.updateBaseUrl(next);
    _urlCtrl.text = widget.config.baseUrl;
    final status = await widget.authGateway.checkServerHealth();
    if (!mounted) return;
    setState(() {
      _testing = false;
      _health = status;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final h = _health;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFDCDFE4),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Icon(Icons.cloud_done_rounded, color: Color(0xFF4C6224)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'إعداد رابط السيرفر السحابي (Cloudflare)',
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    DiagnosticsViewerScreen.open(
                      context,
                      logger: widget.logger,
                      appTitleAr: widget.appTitleAr,
                    );
                  },
                  icon: const Icon(Icons.bug_report_outlined, size: 17),
                  label: const Text('التشخيص'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'ضع رابط Cloudflare Worker بعد النشر (مثال: https://p1-restaurant-api.<subdomain>.workers.dev) واضغط حفظ واختبار.',
              style: TextStyle(
                fontSize: 12.5,
                color: Color(0xFF687066),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            Directionality(
              textDirection: TextDirection.ltr,
              child: TextField(
                controller: _urlCtrl,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: 'Cloudflare Worker URL',
                  hintText: 'https://p1-restaurant-api.workers.dev',
                  prefixIcon: const Icon(Icons.link_rounded),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                      color: Color(0xFF7BC622),
                      width: 1.8,
                    ),
                  ),
                ),
              ),
            ),
            if (h != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: h.ok
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFFFF1F2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: h.ok
                        ? const Color(0xFF16A34A)
                        : const Color(0xFFE5484D),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      h.ok ? Icons.check_circle_rounded : Icons.error_rounded,
                      color: h.ok
                          ? const Color(0xFF15803D)
                          : const Color(0xFFE5484D),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        h.ok
                            ? P1Formatters.toWesternDigits(
                                'متصل بنجاح (${h.service}) · الفروع: ${h.branchesCount} · الاستجابة: ${h.latencyMs}ms',
                              )
                            : (h.errorAr ?? 'تعذر الاتصال بالسيرفر'),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: h.ok
                              ? const Color(0xFF15803D)
                              : const Color(0xFFBE123C),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _testing ? null : _saveAndTest,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF9BE03F),
                  foregroundColor: const Color(0xFF172706),
                  elevation: 0,
                  shape: const StadiumBorder(),
                ),
                icon: _testing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Icon(Icons.wifi_tethering_rounded),
                label: Text(
                  _testing ? 'جارٍ اختبار السيرفر...' : 'حفظ واختبار الاتصال',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
