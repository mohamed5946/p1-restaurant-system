import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/restaurant_theme.dart';
import '../view_models/restaurant_view_model.dart';

/// Per-branch item & add-on availability control + branch price override proposals.
/// Uses `P1AnimatedToggle` exclusively (zero Checkboxes!).
class MenuAvailabilityTab extends StatefulWidget {
  final RestaurantViewModel viewModel;

  const MenuAvailabilityTab({
    super.key,
    required this.viewModel,
  });

  @override
  State<MenuAvailabilityTab> createState() => _MenuAvailabilityTabState();
}

class _MenuAvailabilityTabState extends State<MenuAvailabilityTab> {
  final FirstEntryRegistry _staggerRegistry = FirstEntryRegistry();
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _showPriceOverrideSheet(
    BuildContext context,
    MenuItemModel item,
  ) async {
    final vm = widget.viewModel;
    final currentEgp = RestaurantBrand.formatPiastersInputEgp(
      item.effectivePricePiasters,
    );
    final priceCtrl = TextEditingController(text: currentEgp);
    String? errorAr;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setSheetState) => Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  vm.isOwner
                      ? 'تعديل سعر الصنف في هذا الفرع (اعتماد فوري للمالك)'
                      : 'اقتراح سعر فرع للصنف (يتطلب اعتماد المالك)',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${item.nameAr} · السعر الأساسي: ${P1Formatters.formatMoneyFullPiasters(item.basePricePiasters)}',
                  softWrap: true,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: RestaurantBrand.mutedInk,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: const [WesternDigitsTextInputFormatter()],
                  decoration: InputDecoration(
                    labelText: 'السعر المقترح بالجنيه المصري',
                    hintText: '75',
                    errorText: errorAr,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (item.priceStatus == 'approved' ||
                        item.priceStatus == 'pending')
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: OutlinedButton(
                          onPressed: () async {
                            Navigator.pop(ctx);
                            await vm.resetItemPriceToBase(itemId: item.id);
                          },
                          child: const Text('استعادة الأساسي'),
                        ),
                      ),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () async {
                          final piasters = RestaurantBrand.parseEgpToPiasters(
                            priceCtrl.text,
                          );
                          if (piasters == null) {
                            setSheetState(() {
                              errorAr =
                                  'أدخل مبلغًا صحيحًا بالجنيه (مثل 65 أو 65.50)';
                            });
                            return;
                          }
                          Navigator.pop(ctx);
                          await vm.submitPriceOverride(
                            itemId: item.id,
                            proposedPricePiasters: piasters,
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: RestaurantBrand.gold,
                          foregroundColor: RestaurantBrand.goldInk,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          vm.isOwner
                              ? 'حفظ واعتماد السعر فورًا'
                              : 'إرسال للمالك للاعتماد',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    priceCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final bundle = vm.menuBundle;
    final items = vm.filteredMenuItems;
    final activeBranch = vm.activeManageBranch;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 115),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: RestaurantBrand.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.tune_rounded,
                    color: RestaurantBrand.royalPurple,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      activeBranch != null
                          ? 'إتاحة الأصناف والإضافات في: ${activeBranch.nameAr}'
                          : 'إتاحة الأصناف والإضافات في الفرع',
                      softWrap: true,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (vm.isOwner)
                    FilledButton.icon(
                      onPressed: () => vm.setTabIndex(2),
                      style: FilledButton.styleFrom(
                        backgroundColor: RestaurantBrand.gold,
                        foregroundColor: RestaurantBrand.goldInk,
                      ),
                      icon: const Icon(Icons.edit_note_rounded, size: 18),
                      label: const Text(
                        'إدارة المنتجات',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
              if (vm.isOwner && vm.branches.length > 1) ...[
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: vm.branches.map((b) {
                      final selected = vm.effectiveManageBranchId == b.id;
                      return Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: ChoiceChip(
                          selected: selected,
                          label: Text(b.nameAr),
                          onSelected: (_) => vm.selectManageBranch(b.id),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _searchCtrl,
                onChanged: vm.setMenuSearchQuery,
                decoration: const InputDecoration(
                  hintText: 'ابحث باسم الصنف في منيو الفرع...',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        if (bundle != null && bundle.categories.isNotEmpty) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  selected: vm.selectedCategoryId == null,
                  label: const Text('كل التصنيفات'),
                  onSelected: (_) => vm.setSelectedCategoryId(null),
                ),
                const SizedBox(width: 8),
                ...bundle.categories.map(
                  (cat) => Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      selected: vm.selectedCategoryId == cat.id,
                      label: Text(cat.nameAr),
                      onSelected: (_) => vm.setSelectedCategoryId(
                        vm.selectedCategoryId == cat.id ? null : cat.id,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        if (vm.isLoadingMenu)
          const Padding(
            padding: EdgeInsets.all(36),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (items.isEmpty)
          GuidedEmptyState(
            icon: Icons.restaurant_menu_rounded,
            titleAr: 'لا توجد منتجات مضافة لهذا الفرع بعد',
            subtitleAr: vm.isOwner
                ? 'افتح صفحة «إدارة المنتجات» لإضافة أصناف الكشري والطواجن والكريبات والبيتزا والإضافات.'
                : 'يضيف مدير المطعم المنتجات والأسعار من صفحة إدارة المنتجات فتظهر هنا للتحكم في إتاحتها بالفرع.',
            actionLabelAr: vm.isOwner ? 'فتح إدارة المنتجات' : 'تحديث المنيو',
            onAction: () {
              if (vm.isOwner) {
                vm.setTabIndex(2);
              } else {
                vm.refreshAll(silent: false);
              }
            },
          )
        else
          ...List<Widget>.generate(items.length, (idx) {
            final item = items[idx];
            final busy = vm.isMenuItemBusy(item.id);
            return FirstEntryStaggerItem(
              itemKey: 'menu_ctrl_${item.id}',
              index: idx,
              registry: _staggerRegistry,
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: item.isAvailable
                        ? RestaurantBrand.cardBorder
                        : RestaurantBrand.crimson.withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.nameAr,
                                softWrap: true,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    P1Formatters.formatMoneyFullPiasters(
                                      item.effectivePricePiasters,
                                    ),
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w900,
                                      color: RestaurantBrand.royalPurple,
                                    ),
                                  ),
                                  if (item.branchOnlyId != null)
                                    _statusBadge(
                                      'خاص بالفرع',
                                      RestaurantBrand.royalPurple,
                                    ),
                                  if (item.priceStatus == 'pending' &&
                                      item.pendingPricePiasters != null)
                                    _statusBadge(
                                      'سعر مقترح (${P1Formatters.formatMoneyCompactPiasters(item.pendingPricePiasters!)}) بانتظار موافقة المالك',
                                      RestaurantBrand.amber,
                                    ),
                                  if (item.priceStatus == 'approved')
                                    _statusBadge(
                                      'سعر فرع معتمد',
                                      RestaurantBrand.emerald,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        P1AnimatedToggle(
                          key: ValueKey<String>('avail_toggle_${item.id}'),
                          value: item.isAvailable,
                          semanticLabel: 'إتاحة ${item.nameAr}',
                          onChanged: busy
                              ? null
                              : (next) => vm.toggleItemAvailability(
                                    item: item,
                                    isAvailable: next,
                                  ),
                        ),
                      ],
                    ),

                    // Per-branch individual add-on/choice availability toggles!
                    if (item.options.isNotEmpty) ...[
                      const Divider(height: 18),
                      ...item.options.map((grp) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${grp.titleAr} (${grp.badgeAr})',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: RestaurantBrand.mutedInk,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: grp.choices.map((ch) {
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: ch.isAvailable
                                          ? RestaurantBrand.surfaceBg
                                          : RestaurantBrand.softCrimsonBg,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          ch.deltaPiasters > 0
                                              ? '${ch.nameAr} (+${P1Formatters.formatMoneyCompactPiasters(ch.deltaPiasters)})'
                                              : ch.nameAr,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: ch.isAvailable
                                                ? RestaurantBrand.ink
                                                : RestaurantBrand.crimson,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        P1AnimatedToggle(
                                          value: ch.isAvailable,
                                          semanticLabel: 'إتاحة ${ch.nameAr}',
                                          onChanged: busy
                                              ? null
                                              : (next) =>
                                                    vm.toggleChoiceAvailability(
                                                      itemId: item.id,
                                                      choiceId: ch.id,
                                                      isAvailable: next,
                                                    ),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],

                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          P1Formatters.toWesternDigits(
                            'تحضير ${item.prepMinutes} دقيقة${item.calories > 0 ? " · ${item.calories} سعرة" : ""}',
                          ),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: RestaurantBrand.mutedInk,
                          ),
                        ),
                        TextButton.icon(
                          key: ValueKey<String>(
                            'override_price_btn_${item.id}',
                          ),
                          onPressed: busy
                              ? null
                              : () => _showPriceOverrideSheet(context, item),
                          icon: const Icon(
                            Icons.price_change_outlined,
                            size: 17,
                          ),
                          label: Text(
                            vm.isOwner ? 'تعديل سعر الفرع' : 'اقتراح سعر فرع',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _statusBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}
