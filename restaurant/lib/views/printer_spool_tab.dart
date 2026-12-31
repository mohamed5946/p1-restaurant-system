import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import '../printer/receipt_printer_gateway.dart';
import '../theme/restaurant_theme.dart';
import '../view_models/restaurant_view_model.dart';
import 'widgets/thermal_receipt_preview_dialog.dart';

class PrinterSpoolTab extends StatefulWidget {
  final RestaurantViewModel viewModel;

  const PrinterSpoolTab({
    super.key,
    required this.viewModel,
  });

  @override
  State<PrinterSpoolTab> createState() => _PrinterSpoolTabState();
}

class _PrinterSpoolTabState extends State<PrinterSpoolTab> {
  late final TextEditingController _ipCtrl;
  late final TextEditingController _portCtrl;
  int? _capacityDraft;
  String? _loadedBranchId;

  @override
  void initState() {
    super.initState();
    final spooler = widget.viewModel.spooler;
    _ipCtrl = TextEditingController(text: spooler.configuredIp);
    _portCtrl = TextEditingController(
      text: P1Formatters.toWesternDigits('${spooler.configuredPort}'),
    );
  }

  @override
  void dispose() {
    _ipCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  void _syncDraftWithBranch(BranchModel? branch) {
    if (branch == null) return;
    if (_loadedBranchId != branch.id) {
      _loadedBranchId = branch.id;
      _capacityDraft = branch.maxActiveOrders;
      if (_ipCtrl.text.trim().isEmpty && branch.printerIp.isNotEmpty) {
        _ipCtrl.text = branch.printerIp;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final spooler = vm.spooler;
    final branch = vm.activeManageBranch;
    _syncDraftWithBranch(branch);

    return AnimatedBuilder(
      animation: spooler,
      builder: (context, _) {
        final jobs = spooler.jobs;
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 115),
          children: [
            if (branch != null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: RestaurantBrand.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.storefront_rounded,
                          color: RestaurantBrand.royalPurple,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            branch.nameAr,
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'استقبال الطلبات في الفرع',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                              Text(
                                'عند الإيقاف يوجّه السيرفر الطلبات تلقائيًا للفرع المؤهل التالي',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: RestaurantBrand.mutedInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        P1AnimatedToggle(
                          value: branch.isOpen,
                          onChanged: vm.isSavingBranchSettings
                              ? null
                              : (next) => vm.updateBranchSettings(
                                    branchId: branch.id,
                                    isOpen: next,
                                  ),
                        ),
                      ],
                    ),
                    const Divider(height: 22),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'السعة القصوى للطلبات النشطة متزامنة',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                              Text(
                                P1Formatters.toWesternDigits(
                                  'الحمل الحالي: ${branch.activeOrdersCount} طلب نشط',
                                ),
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: RestaurantBrand.mutedInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                            final cur =
                                _capacityDraft ?? branch.maxActiveOrders;
                            if (cur > 1) {
                              setState(() => _capacityDraft = cur - 1);
                            }
                          },
                          icon: const Icon(Icons.remove_circle_outline_rounded),
                        ),
                        Text(
                          P1Formatters.toWesternDigits(
                            '${_capacityDraft ?? branch.maxActiveOrders}',
                          ),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                            final cur =
                                _capacityDraft ?? branch.maxActiveOrders;
                            setState(() => _capacityDraft = cur + 1);
                          },
                          icon: const Icon(Icons.add_circle_outline_rounded),
                        ),
                        if ((_capacityDraft ?? branch.maxActiveOrders) !=
                            branch.maxActiveOrders)
                          FilledButton(
                            onPressed: vm.isSavingBranchSettings
                                ? null
                                : () => vm.updateBranchSettings(
                                      branchId: branch.id,
                                      maxActiveOrders: _capacityDraft,
                                    ),
                            style: FilledButton.styleFrom(
                              backgroundColor: RestaurantBrand.gold,
                              foregroundColor: RestaurantBrand.goldInk,
                            ),
                            child: const Text(
                              'حفظ',
                              style: TextStyle(fontWeight: FontWeight.w900),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),

            // Thermal Printer ESC/POS Configuration Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: RestaurantBrand.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.print_rounded,
                        color: RestaurantBrand.royalPurple,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'طابعة بونات مطبخ قدورة الحرارية (80mm ESC/POS)',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'طباعة البون تلقائيًا فور ضغط «قبول الطلب»',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      P1AnimatedToggle(
                        value: spooler.autoPrintOnAccept,
                        onChanged: (val) => spooler.setAutoPrintOnAccept(val),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: TextField(
                            controller: _ipCtrl,
                            keyboardType: TextInputType.url,
                            inputFormatters: const [
                              WesternDigitsTextInputFormatter(),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Printer Static IP',
                              hintText: '192.168.1.200',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: TextField(
                            controller: _portCtrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: const [
                              WesternDigitsTextInputFormatter(),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'TCP Port',
                              hintText: '9100',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: vm.isSavingBranchSettings
                              ? null
                              : () async {
                                  final messenger =
                                      ScaffoldMessenger.of(context);
                                  final ip = _ipCtrl.text.trim();
                                  final port =
                                      int.tryParse(_portCtrl.text.trim()) ??
                                          9100;
                                  await spooler.updateEndpoint(
                                    ip: ip,
                                    port: port,
                                  );
                                  if (branch != null) {
                                    await vm.updateBranchSettings(
                                      branchId: branch.id,
                                      printerIp: ip,
                                      printerPort: port,
                                    );
                                  }
                                  messenger.showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'تم حفظ عنوان الطابعة الحرارية بنجاح',
                                      ),
                                    ),
                                  );
                                },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: RestaurantBrand.gold,
                            foregroundColor: RestaurantBrand.goldInk,
                            elevation: 0,
                            shape: const StadiumBorder(),
                          ),
                          icon: const Icon(Icons.save_rounded, size: 18),
                          label: const Text(
                            'حفظ عنوان الطابعة',
                            style: TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: spooler.isBusy
                            ? null
                            : () async {
                                final job = await spooler.runTestPrint(
                                  branchNameAr: branch?.nameAr ?? 'قدورة',
                                  branchAddressAr:
                                      branch?.addressAr ?? 'القاهرة',
                                );
                                if (!context.mounted) return;
                                await ThermalReceiptPreviewDialog.show(
                                  context,
                                  receipt: job.receipt,
                                  spooler: spooler,
                                  existingJobId: job.id,
                                );
                              },
                        icon: const Icon(Icons.receipt_long_rounded, size: 18),
                        label: const Text(
                          'بون تجريبي',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: RestaurantBrand.softPurpleBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: RestaurantBrand.royalPurple.withValues(alpha: 0.25),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'متطلبات العتاد للطباعة التلقائية داخل الفرع:',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  ...ReceiptSpoolerController.hardwareRequirementsAr.map(
                    (line) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '• ',
                            style: TextStyle(fontWeight: FontWeight.w900),
                          ),
                          Expanded(
                            child: Text(
                              line,
                              style: const TextStyle(fontSize: 12, height: 1.4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  P1Formatters.toWesternDigits(
                    'سجل البونات المطبوعة (${jobs.length})',
                  ),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (jobs.isNotEmpty)
                  TextButton(
                    onPressed: spooler.clearHistory,
                    child: const Text('مسح السجل'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (jobs.isEmpty)
              GuidedEmptyState(
                icon: Icons.receipt_outlined,
                titleAr: 'سجل الطباعة فارغ حاليًا',
                subtitleAr:
                    'كل طلب تقبله يولد بون 80mm تلقائيًا هنا مع إمكانية المعاينة وإعادة الطباعة.',
                actionLabelAr: 'إنشاء بون تجريبي الآن',
                onAction: () => spooler.runTestPrint(
                  branchNameAr: branch?.nameAr ?? 'قدورة',
                  branchAddressAr: branch?.addressAr ?? 'القاهرة',
                ),
              )
            else
              ...jobs.map((job) {
                final ok = job.status == PrintJobStatus.printed;
                final failed = job.status == PrintJobStatus.failed;
                final badgeColor = ok
                    ? RestaurantBrand.emerald
                    : (failed
                        ? RestaurantBrand.crimson
                        : RestaurantBrand.amber);
                return Container(
                  margin: const EdgeInsets.only(bottom: 9),
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: failed
                          ? RestaurantBrand.crimson
                          : RestaurantBrand.cardBorder,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            job.receipt.orderNumber,
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: badgeColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              job.status.labelAr,
                              style: TextStyle(
                                color: badgeColor,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            P1Formatters.formatArabicMonthDate(
                              job.createdAtMs,
                            ),
                            style: const TextStyle(
                              fontSize: 11,
                              color: RestaurantBrand.mutedInk,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        job.statusMessageAr,
                        style: TextStyle(
                          fontSize: 12,
                          color: failed
                              ? RestaurantBrand.crimson
                              : RestaurantBrand.mutedInk,
                          fontWeight:
                              failed ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => ThermalReceiptPreviewDialog.show(
                              context,
                              receipt: job.receipt,
                              spooler: spooler,
                              orderId: job.orderId,
                              existingJobId: job.id,
                            ),
                            icon: const Icon(
                              Icons.visibility_outlined,
                              size: 16,
                            ),
                            label: const Text('معاينة 80mm'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonalIcon(
                            onPressed: spooler.isBusy
                                ? null
                                : () => spooler.reprintJob(job.id),
                            icon: const Icon(Icons.replay_rounded, size: 16),
                            label: const Text('إعادة طباعة'),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
          ],
        );
      },
    );
  }
}
