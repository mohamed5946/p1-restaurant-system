import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/restaurant_theme.dart';
import '../view_models/restaurant_view_model.dart';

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

  Future<void> _showPriceOverrideSheet(BuildContext context, MenuItemModel item) async {
    final vm = widget.viewModel;
    final currentEgp = (item.effectivePricePiasters / 100).toStringAsFixed(
      item.effectivePricePiasters % 100 == 0 ? 0 : 2,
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
                      : 'طلب استثناء سعر للصنف (يتطلب موافقة المالك)',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  '${item.nameAr} · السعر الأساسي الموحد: ${P1Formatters.formatMoneyFullPiasters(item.basePricePiasters)}',
                  softWrap: true,
                  style: const TextStyle(fontSize: 12.5, color: RestaurantBrand.mutedInk),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: const [WesternDigitsTextInputFormatter()],
                  decoration: InputDecoration(
                    labelText: 'السعر المقترح بالجنيه المصري',
                    hintText: '185',
                    errorText: errorAr,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (item.priceStatus == 'approved' || item.priceStatus == 'pending')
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
                          final piasters = RestaurantBrand.parseEgpToPiasters(priceCtrl.text);
                          if (piasters == null) {
                            setSheetState(() {
                              errorAr = 'أدخل مبلغًا صحيحًا بالجنيه (مثل 175 أو 175.50)';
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
                          backgroundColor: RestaurantBrand.lime,
                          foregroundColor: RestaurantBrand.deepOlive,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          vm.isOwner ? 'حفظ واعتماد السعر فورًا' : 'إرسال للمالك للموافقة',
                          style: const TextStyle(fontWeight: FontWeight.w800),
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

  Future<void> _showAddMenuItemSheet(BuildContext context) async {
    final vm = widget.viewModel;
    final cats = vm.menuBundle?.categories ?? const <CategoryModel>[];
    String chosenCatId = cats.isNotEmpty ? cats.first.id : 'burger';
    bool branchExclusive = false;
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    String? err;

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
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'إضافة صنف جديد للمنيو',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: chosenCatId,
                    decoration: const InputDecoration(labelText: 'التصنيف'),
                    items: cats
                        .map(
                          (c) => DropdownMenuItem<String>(
                            value: c.id,
                            child: Text(c.nameAr),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setSheetState(() => chosenCatId = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'اسم الصنف بالعربية'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'وصف الصنف ومكوناته'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: priceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: const [WesternDigitsTextInputFormatter()],
                    decoration: const InputDecoration(labelText: 'السعر الأساسي بالجنيه'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'صنف حصري لـ «${vm.activeManageBranch?.nameAr ?? "الفرع الحالي"}» فقط',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                      ),
                      P1AnimatedToggle(
                        value: branchExclusive,
                        onChanged: (val) => setSheetState(() => branchExclusive = val),
                      ),
                    ],
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      err!,
                      style: const TextStyle(color: RestaurantBrand.crimson, fontSize: 12.5),
                    ),
                  ],
                  const SizedBox(height: 14),
                  ElevatedButton(
                    onPressed: () async {
                      final piasters = RestaurantBrand.parseEgpToPiasters(priceCtrl.text);
                      if (nameCtrl.text.trim().length < 3 || piasters == null) {
                        setSheetState(() => err = 'أدخل اسم الصنف وسعرًا صحيحًا بالجنيه');
                        return;
                      }
                      Navigator.pop(ctx);
                      await vm.createNewMenuItem(
                        categoryId: chosenCatId,
                        nameAr: nameCtrl.text,
                        descriptionAr: descCtrl.text.trim().isEmpty
                            ? 'محضر طازجًا في مطبخ جولدن جريل'
                            : descCtrl.text,
                        basePricePiasters: piasters,
                        branchOnlyId: branchExclusive ? vm.effectiveManageBranchId : null,
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RestaurantBrand.lime,
                      foregroundColor: RestaurantBrand.deepOlive,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'إضافة الصنف للمنيو',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    nameCtrl.dispose();
    descCtrl.dispose();
    priceCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final bundle = vm.menuBundle;
    final items = vm.filteredMenuItems;
    final activeBranch = vm.activeManageBranch;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 110),
      children: [
        // Branch context card + Owner Add Item button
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
                  const Icon(Icons.restaurant_menu_rounded, color: RestaurantBrand.olive),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      activeBranch != null
                          ? 'إدارة إتاحة منيو: ${activeBranch.nameAr}'
                          : 'إدارة إتاحة المنيو',
                      softWrap: true,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (vm.isOwner)
                    FilledButton.icon(
                      onPressed: () => _showAddMenuItemSheet(context),
                      style: FilledButton.styleFrom(
                        backgroundColor: RestaurantBrand.lime,
                        foregroundColor: RestaurantBrand.deepOlive,
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text(
                        'صنف جديد',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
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
                  hintText: 'ابحث باسم الصنف...',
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
            icon: Icons.fastfood_outlined,
            titleAr: 'لا توجد أصناف مطابقة للبحث',
            subtitleAr: 'يمكنك مسح البحث أو تحديث المنيو من السيرفر السحابي.',
            actionLabelAr: 'إظهار كل الأصناف',
            onAction: () {
              _searchCtrl.clear();
              vm.setMenuSearchQuery('');
              vm.setSelectedCategoryId(null);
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
                              // Full dish name NEVER truncated!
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
                                      color: RestaurantBrand.olive,
                                    ),
                                  ),
                                  if (item.branchOnlyId != null)
                                    _statusBadge(
                                      'خاص بالفرع',
                                      RestaurantBrand.forest,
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
                        // iOS-style animated toggle WITHOUT ON/OFF text beside it!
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
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          P1Formatters.toWesternDigits(
                            'تحضير ${item.prepMinutes} دقيقة · ${item.calories} سعرة',
                          ),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: RestaurantBrand.mutedInk,
                          ),
                        ),
                        TextButton.icon(
                          key: ValueKey<String>('override_price_btn_${item.id}'),
                          onPressed: busy
                              ? null
                              : () => _showPriceOverrideSheet(context, item),
                          icon: const Icon(Icons.price_change_outlined, size: 17),
                          label: Text(
                            vm.isOwner ? 'تعديل سعر الفرع' : 'طلب تعديل السعر',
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
