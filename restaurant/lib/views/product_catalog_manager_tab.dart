import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import '../theme/restaurant_theme.dart';
import '../view_models/restaurant_view_model.dart';

class _EditableChoiceDraft {
  String id;
  final TextEditingController nameArCtrl;
  final TextEditingController deltaEgpCtrl;
  bool isAvailable;

  _EditableChoiceDraft({
    required this.id,
    required String nameAr,
    required String deltaEgp,
    this.isAvailable = true,
  })  : nameArCtrl = TextEditingController(text: nameAr),
        deltaEgpCtrl = TextEditingController(text: deltaEgp);

  void dispose() {
    nameArCtrl.dispose();
    deltaEgpCtrl.dispose();
  }
}

class _EditableGroupDraft {
  String id;
  final TextEditingController titleArCtrl;
  bool isRequired;
  int minSelect;
  int maxSelect;
  final List<_EditableChoiceDraft> choices;

  _EditableGroupDraft({
    required this.id,
    required String titleAr,
    this.isRequired = false,
    this.minSelect = 0,
    this.maxSelect = 1,
    List<_EditableChoiceDraft>? choices,
  })  : titleArCtrl = TextEditingController(text: titleAr),
        choices = choices ?? <_EditableChoiceDraft>[];

  void dispose() {
    titleArCtrl.dispose();
    for (final c in choices) {
      c.dispose();
    }
  }
}

/// Dedicated Manager Product & Option Groups Editor:
/// - Create / Edit / Publish / Unpublish Qadora products (Arabic & English names, description,
///   ingredients, category, base price, WebP compressed photo upload, prep minutes, calories,
///   rating, general vs branch-exclusive, display order).
/// - Full Option Groups & Choices editor (required/optional, minSelect, maxSelect, reorder groups & choices,
///   choice prices).
class ProductCatalogManagerTab extends StatefulWidget {
  final RestaurantViewModel viewModel;

  const ProductCatalogManagerTab({
    super.key,
    required this.viewModel,
  });

  @override
  State<ProductCatalogManagerTab> createState() =>
      _ProductCatalogManagerTabState();
}

class _ProductCatalogManagerTabState extends State<ProductCatalogManagerTab> {
  final FirstEntryRegistry _staggerRegistry = FirstEntryRegistry();
  String? _filterCatId;

  Future<void> _showAddCategoryDialog(BuildContext context) async {
    final nameArCtrl = TextEditingController();
    final nameEnCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          title: const Text(
            'إضافة تصنيف جديد للمنيو',
            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameArCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم التصنيف بالعربية (مثال: مشروبات أو حلويات)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameEnCtrl,
                decoration: const InputDecoration(
                  labelText: 'الاسم بالإنجليزية (اختياري)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: RestaurantBrand.gold,
                foregroundColor: RestaurantBrand.goldInk,
                elevation: 0,
              ),
              child: const Text(
                'إضافة التصنيف',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
      ),
    );
    final ar = nameArCtrl.text.trim();
    final en = nameEnCtrl.text.trim();
    nameArCtrl.dispose();
    nameEnCtrl.dispose();
    if (ok == true && ar.length >= 2) {
      await widget.viewModel.createNewCategory(nameAr: ar, nameEn: en);
    }
  }

  Future<void> _openFullProductEditor(
    BuildContext context, {
    MenuItemModel? existing,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _FullProductEditorPage(
          viewModel: widget.viewModel,
          existing: existing,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final cats = vm.adminCategories;
    final allItems = vm.adminItems;
    final items = _filterCatId == null
        ? allItems
        : allItems.where((i) => i.categoryId == _filterCatId).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 115),
      children: [
        // Top Manager Banner + Actions
        Container(
          padding: const EdgeInsets.all(15),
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
                    Icons.restaurant_menu_rounded,
                    color: RestaurantBrand.royalPurple,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'إدارة منتجات وإضافات قدورة المركزية',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showAddCategoryDialog(context),
                    icon: const Icon(Icons.category_outlined, size: 17),
                    label: const Text(
                      'تصنيف جديد',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    key: const ValueKey<String>('open_add_product_editor_btn'),
                    onPressed: () => _openFullProductEditor(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RestaurantBrand.gold,
                      foregroundColor: RestaurantBrand.goldInk,
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 19),
                    label: const Text(
                      'إضافة منتج',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: RestaurantBrand.softPurpleBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.shield_outlined,
                      size: 16,
                      color: RestaurantBrand.royalPurple,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'حماية لقطة الطلبات السابقة: أي تعديل في السعر أو الإضافات أو إيقاف النشر يطبق على الطلبات الجديدة فقط، ولا يغير فواتير الطلبات القديمة.',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: RestaurantBrand.royalPurple,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Categories Strip
        if (cats.isNotEmpty) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  selected: _filterCatId == null,
                  label: Text(
                    P1Formatters.toWesternDigits('الكل (${allItems.length})'),
                  ),
                  onSelected: (_) => setState(() => _filterCatId = null),
                ),
                const SizedBox(width: 8),
                ...cats.map((c) {
                  final count =
                      allItems.where((i) => i.categoryId == c.id).length;
                  return Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      selected: _filterCatId == c.id,
                      label: Text(
                        P1Formatters.toWesternDigits('${c.nameAr} ($count)'),
                      ),
                      onSelected: (_) => setState(
                        () => _filterCatId = _filterCatId == c.id ? null : c.id,
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        if (items.isEmpty)
          GuidedEmptyState(
            icon: const Icon(Icons.add_photo_alternate_outlined),
            titleAr: 'لم تتم إضافة منتجات في هذا التصنيف بعد',
            subtitleAr:
                'أضف منتجات قدورة الحقيقية (كشري، طواجن، كريبات، بيتزا) بصورها وأسعارها ومجموعات الإضافات لتظهر للعملاء.',
            actionLabelAr: 'إضافة أول منتج الآن',
            onAction: () => _openFullProductEditor(context),
          )
        else
          ...List<Widget>.generate(items.length, (idx) {
            final item = items[idx];
            final busy = vm.isMenuItemBusy(item.id);
            final catName = cats
                .where((c) => c.id == item.categoryId)
                .map((c) => c.nameAr)
                .firstOrNull;
            String? exclusiveBranchName;
            if (item.branchOnlyId != null) {
              exclusiveBranchName = vm.branches
                  .where((b) => b.id == item.branchOnlyId)
                  .map((b) => b.nameAr)
                  .firstOrNull;
            }

            return FirstEntryStaggerItem(
              itemKey: 'admin_prod_${item.id}',
              index: idx,
              registry: _staggerRegistry,
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: item.isActive
                        ? RestaurantBrand.cardBorder
                        : RestaurantBrand.mutedInk.withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Product Photo Preview
                        Container(
                          width: 66,
                          height: 66,
                          decoration: BoxDecoration(
                            color: RestaurantBrand.softPurpleBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: RestaurantBrand.cardBorder),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: item.imageUrl.trim().isNotEmpty
                              ? Image.network(
                                  item.imageUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const Icon(
                                    Icons.restaurant_rounded,
                                    color: RestaurantBrand.royalPurple,
                                  ),
                                )
                              : const Icon(
                                  Icons.restaurant_rounded,
                                  color: RestaurantBrand.royalPurple,
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.nameAr,
                                softWrap: true,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              if (item.nameEn.trim().isNotEmpty &&
                                  item.nameEn != item.nameAr)
                                Text(
                                  item.nameEn,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: RestaurantBrand.mutedInk,
                                  ),
                                ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    P1Formatters.formatMoneyFullPiasters(
                                      item.basePricePiasters,
                                    ),
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w900,
                                      color: RestaurantBrand.royalPurple,
                                    ),
                                  ),
                                  if (catName != null)
                                    _badge(catName, RestaurantBrand.deepPurple),
                                  _badge(
                                    item.isActive ? 'منشور' : 'متوقف (مسودة)',
                                    item.isActive
                                        ? RestaurantBrand.emerald
                                        : RestaurantBrand.mutedInk,
                                  ),
                                  if (item.branchOnlyId != null)
                                    _badge(
                                      'حصري: ${exclusiveBranchName ?? item.branchOnlyId}',
                                      RestaurantBrand.goldOrange,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            P1AnimatedToggle(
                              value: item.isActive,
                              semanticLabel: 'نشر ${item.nameAr}',
                              onChanged: busy
                                  ? null
                                  : (next) => vm.toggleProductPublished(
                                        item: item,
                                        isActive: next,
                                      ),
                            ),
                            const SizedBox(height: 4),
                            TextButton.icon(
                              onPressed: () => _openFullProductEditor(
                                context,
                                existing: item,
                              ),
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text(
                                'تعديل كامل',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (item.descriptionAr.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        item.descriptionAr,
                        style: const TextStyle(
                          fontSize: 12,
                          color: RestaurantBrand.mutedInk,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      P1Formatters.toWesternDigits(
                        'مجموعات الإضافات: ${item.options.length} · تحضير ${item.prepMinutes} د · الترتيب: ${item.sortOrder}',
                      ),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: RestaurantBrand.royalPurple,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _badge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

class _FullProductEditorPage extends StatefulWidget {
  final RestaurantViewModel viewModel;
  final MenuItemModel? existing;

  const _FullProductEditorPage({
    required this.viewModel,
    this.existing,
  });

  @override
  State<_FullProductEditorPage> createState() => _FullProductEditorPageState();
}

class _FullProductEditorPageState extends State<_FullProductEditorPage> {
  late String _categoryId;
  late final TextEditingController _nameArCtrl;
  late final TextEditingController _nameEnCtrl;
  late final TextEditingController _descArCtrl;
  late final TextEditingController _ingredientsCtrl;
  late final TextEditingController _priceEgpCtrl;
  late final TextEditingController _prepMinCtrl;
  late final TextEditingController _caloriesCtrl;
  late final TextEditingController _ratingCtrl;
  late final TextEditingController _sortOrderCtrl;
  late final TextEditingController _imageUrlCtrl;

  String? _branchOnlyId;
  bool _isActive = true;
  bool _forYou = true;
  String? _localErr;
  final List<_EditableGroupDraft> _groups = <_EditableGroupDraft>[];

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    final cats = widget.viewModel.adminCategories;
    _categoryId = ex?.categoryId ??
        (cats.isNotEmpty ? cats.first.id : 'koshary');
    _nameArCtrl = TextEditingController(text: ex?.nameAr ?? '');
    _nameEnCtrl = TextEditingController(text: ex?.nameEn ?? '');
    _descArCtrl = TextEditingController(text: ex?.descriptionAr ?? '');
    _ingredientsCtrl = TextEditingController(text: ex?.ingredientsAr ?? '');
    _priceEgpCtrl = TextEditingController(
      text: ex != null
          ? RestaurantBrand.formatPiastersInputEgp(ex.basePricePiasters)
          : '',
    );
    _prepMinCtrl = TextEditingController(
      text: '${ex?.prepMinutes ?? 12}',
    );
    _caloriesCtrl = TextEditingController(
      text: '${ex?.calories ?? 0}',
    );
    _ratingCtrl = TextEditingController(
      text: '${ex?.rating ?? 4.8}',
    );
    _sortOrderCtrl = TextEditingController(
      text: '${ex?.sortOrder ?? 0}',
    );
    _imageUrlCtrl = TextEditingController(text: ex?.imageUrl ?? '');
    _branchOnlyId = ex?.branchOnlyId;
    _isActive = ex?.isActive ?? true;
    _forYou = ex?.forYou ?? true;

    if (ex != null) {
      for (final g in ex.options) {
        _groups.add(
          _EditableGroupDraft(
            id: g.id,
            titleAr: g.titleAr,
            isRequired: g.isRequired,
            minSelect: g.minSelect,
            maxSelect: g.maxSelect,
            choices: g.choices
                .map(
                  (c) => _EditableChoiceDraft(
                    id: c.id,
                    nameAr: c.nameAr,
                    deltaEgp: RestaurantBrand.formatPiastersInputEgp(
                      c.deltaPiasters,
                    ),
                    isAvailable: c.isAvailable,
                  ),
                )
                .toList(),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _nameArCtrl.dispose();
    _nameEnCtrl.dispose();
    _descArCtrl.dispose();
    _ingredientsCtrl.dispose();
    _priceEgpCtrl.dispose();
    _prepMinCtrl.dispose();
    _caloriesCtrl.dispose();
    _ratingCtrl.dispose();
    _sortOrderCtrl.dispose();
    _imageUrlCtrl.dispose();
    for (final g in _groups) {
      g.dispose();
    }
    super.dispose();
  }

  void _addOptionGroup() {
    setState(() {
      final seq = _groups.length + 1;
      _groups.add(
        _EditableGroupDraft(
          id: 'grp_${DateTime.now().millisecondsSinceEpoch}_$seq',
          titleAr: '',
          isRequired: true,
          minSelect: 1,
          maxSelect: 1,
          choices: <_EditableChoiceDraft>[
            _EditableChoiceDraft(
              id: 'ch_${DateTime.now().millisecondsSinceEpoch}_1',
              nameAr: '',
              deltaEgp: '0',
            ),
          ],
        ),
      );
    });
  }

  void _moveGroup(int index, int delta) {
    final next = index + delta;
    if (next < 0 || next >= _groups.length) return;
    setState(() {
      final item = _groups.removeAt(index);
      _groups.insert(next, item);
    });
  }

  void _moveChoice(_EditableGroupDraft group, int index, int delta) {
    final next = index + delta;
    if (next < 0 || next >= group.choices.length) return;
    setState(() {
      final ch = group.choices.removeAt(index);
      group.choices.insert(next, ch);
    });
  }

  Future<void> _pickAndUploadImage() async {
    final uploadedUrl =
        await widget.viewModel.pickCompressAndUploadProductImage();
    if (uploadedUrl != null && mounted) {
      setState(() {
        _imageUrlCtrl.text = uploadedUrl;
      });
    }
  }

  Future<void> _saveProduct() async {
    final nameAr = _nameArCtrl.text.trim();
    final pricePiasters = RestaurantBrand.parseEgpToPiasters(_priceEgpCtrl.text);
    if (nameAr.length < 2 || pricePiasters == null) {
      setState(() {
        _localErr = 'يرجى إدخال اسم المنتج بالعربي وسعر أساسي صحيح أكبر من صفر';
      });
      return;
    }

    final builtGroups = <MenuOptionGroupModel>[];
    for (int gIdx = 0; gIdx < _groups.length; gIdx++) {
      final g = _groups[gIdx];
      final title = g.titleArCtrl.text.trim();
      if (title.isEmpty) {
        setState(() => _localErr = 'أدخل اسم كل مجموعة اختيارات أو احذف الفارغة');
        return;
      }
      final builtChoices = <MenuOptionChoiceModel>[];
      for (int cIdx = 0; cIdx < g.choices.length; cIdx++) {
        final c = g.choices[cIdx];
        final cName = c.nameArCtrl.text.trim();
        if (cName.isEmpty) continue;
        final delta = RestaurantBrand.parseEgpToPiasters(
              c.deltaEgpCtrl.text,
              allowZero: true,
            ) ??
            0;
        builtChoices.add(
          MenuOptionChoiceModel(
            id: c.id,
            nameAr: cName,
            deltaPiasters: delta,
            sortOrder: cIdx,
            isAvailable: c.isAvailable,
          ),
        );
      }
      if (builtChoices.isEmpty) {
        setState(
          () => _localErr = 'المجموعة «$title» يجب أن تحتوي على اختيار واحد على الأقل',
        );
        return;
      }

      final minSel = g.isRequired
          ? (g.minSelect < 1 ? 1 : g.minSelect).clamp(1, builtChoices.length)
          : g.minSelect.clamp(0, builtChoices.length);
      final maxSel = g.maxSelect.clamp(
        minSel < 1 ? 1 : minSel,
        builtChoices.length,
      );
      final badge = g.isRequired
          ? (maxSel == 1 ? 'إجباري · اختر 1' : 'إجباري · $minSel إلى $maxSel')
          : (maxSel < builtChoices.length
              ? 'اختياري · حتى $maxSel'
              : 'اختياري');

      builtGroups.add(
        MenuOptionGroupModel(
          id: g.id,
          titleAr: title,
          isRadio: g.isRequired && maxSel == 1,
          isRequired: g.isRequired || minSel > 0,
          minSelect: minSel,
          maxSelect: maxSel,
          sortOrder: gIdx,
          badgeAr: badge,
          choices: builtChoices,
        ),
      );
    }

    setState(() => _localErr = null);
    final ok = await widget.viewModel.saveFullProduct(
      existingItemId: widget.existing?.id,
      categoryId: _categoryId,
      nameAr: nameAr,
      nameEn: _nameEnCtrl.text.trim(),
      descriptionAr: _descArCtrl.text.trim(),
      ingredientsAr: _ingredientsCtrl.text.trim(),
      basePricePiasters: pricePiasters,
      prepMinutes: int.tryParse(_prepMinCtrl.text.trim()) ?? 12,
      calories: int.tryParse(_caloriesCtrl.text.trim()) ?? 0,
      rating: double.tryParse(_ratingCtrl.text.trim()) ?? 4.8,
      sortOrder: int.tryParse(_sortOrderCtrl.text.trim()) ?? 0,
      imageUrl: _imageUrlCtrl.text.trim(),
      forYou: _forYou,
      branchOnlyId: _branchOnlyId,
      isActive: _isActive,
      options: builtGroups,
    );

    if (ok && mounted) {
      Navigator.of(context).pop();
    } else if (mounted) {
      setState(() {
        _localErr = widget.viewModel.bannerErrorAr;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final cats = vm.adminCategories.isNotEmpty
        ? vm.adminCategories
        : const <CategoryModel>[
            CategoryModel(
              id: 'koshary',
              nameAr: 'كشري',
              nameEn: 'Koshary',
              iconKey: 'koshary',
              tintHex: '#5E2299',
            ),
            CategoryModel(
              id: 'tagine',
              nameAr: 'طواجن',
              nameEn: 'Tagines',
              iconKey: 'tagine',
              tintHex: '#EA9508',
            ),
            CategoryModel(
              id: 'crepe',
              nameAr: 'كريبات',
              nameEn: 'Crepes',
              iconKey: 'crepe',
              tintHex: '#FAAE09',
            ),
            CategoryModel(
              id: 'pizza',
              nameAr: 'بيتزا',
              nameEn: 'Pizza',
              iconKey: 'pizza',
              tintHex: '#342F50',
            ),
          ];

    if (!cats.any((c) => c.id == _categoryId)) {
      _categoryId = cats.first.id;
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: AnimatedBuilder(
        animation: vm,
        builder: (context, _) {
          return Scaffold(
            backgroundColor: RestaurantBrand.surfaceBg,
            appBar: AppBar(
              title: Text(
                widget.existing != null
                    ? 'تعديل منتج: ${widget.existing!.nameAr}'
                    : 'إضافة منتج جديد لمنيو قدورة',
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              actions: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: ElevatedButton.icon(
                    key: const ValueKey<String>('save_full_product_btn'),
                    onPressed: vm.isSavingProduct ? null : _saveProduct,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: RestaurantBrand.gold,
                      foregroundColor: RestaurantBrand.goldInk,
                      elevation: 0,
                    ),
                    icon: vm.isSavingProduct
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_rounded, size: 18),
                    label: const Text(
                      'حفظ المنتج',
                      style: TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
              children: [
                if (_localErr != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: RestaurantBrand.softCrimsonBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: RestaurantBrand.crimson),
                    ),
                    child: Text(
                      _localErr!,
                      style: const TextStyle(
                        color: RestaurantBrand.crimson,
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                      ),
                    ),
                  ),

                // Section 1: Basic Product Info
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
                      const Text(
                        '1) بيانات المنتج الأساسية',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _categoryId,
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
                          if (v != null) setState(() => _categoryId = v);
                        },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const ValueKey<String>('prod_name_ar_field'),
                        controller: _nameArCtrl,
                        decoration: const InputDecoration(
                          labelText: 'اسم المنتج بالعربي (إلزامي)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: TextField(
                          controller: _nameEnCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Product Name (English)',
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const ValueKey<String>('prod_desc_ar_field'),
                        controller: _descArCtrl,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'الوصف والتفاصيل',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _ingredientsCtrl,
                        decoration: const InputDecoration(
                          labelText: 'المكونات (اختياري)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const ValueKey<String>('prod_price_egp_field'),
                              controller: _priceEgpCtrl,
                              keyboardType: const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: const [
                                WesternDigitsTextInputFormatter(),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'السعر الأساسي (ج.م)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _prepMinCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: const [
                                WesternDigitsTextInputFormatter(),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'زمن التحضير (دقيقة)',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _caloriesCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: const [
                                WesternDigitsTextInputFormatter(),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'السعرات الحرارية',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _ratingCtrl,
                              keyboardType: const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              inputFormatters: const [
                                WesternDigitsTextInputFormatter(),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'التقييم (0-5)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _sortOrderCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: const [
                                WesternDigitsTextInputFormatter(),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'ترتيب العرض',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Branch Scope Selector
                      DropdownButtonFormField<String?>(
                        initialValue: _branchOnlyId,
                        decoration: const InputDecoration(
                          labelText: 'نطاق توفر المنتج على الفروع',
                        ),
                        items: <DropdownMenuItem<String?>>[
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('منتج عام في جميع فروع قدورة'),
                          ),
                          ...vm.branches.map(
                            (b) => DropdownMenuItem<String?>(
                              value: b.id,
                              child: Text('حصري لـ: ${b.nameAr}'),
                            ),
                          ),
                        ],
                        onChanged: (val) => setState(() => _branchOnlyId = val),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'حالة النشر في المنيو (ظاهر للعملاء)',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          P1AnimatedToggle(
                            value: _isActive,
                            onChanged: (v) => setState(() => _isActive = v),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'تمييز في قسم «مختارات قدورة»',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          P1AnimatedToggle(
                            value: _forYou,
                            onChanged: (v) => setState(() => _forYou = v),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Section 2: Product Image Upload (Resize First + WebP q80)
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
                      const Text(
                        '2) الصورة الرئيسية للمنتج (تُضغط وتُحول WebP قبل الرفع)',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Container(
                            width: 78,
                            height: 78,
                            decoration: BoxDecoration(
                              color: RestaurantBrand.softPurpleBg,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: RestaurantBrand.cardBorder,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: _imageUrlCtrl.text.trim().isNotEmpty
                                ? Image.network(
                                    _imageUrlCtrl.text.trim(),
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => const Icon(
                                      Icons.broken_image_outlined,
                                      color: RestaurantBrand.royalPurple,
                                    ),
                                  )
                                : const Icon(
                                    Icons.image_outlined,
                                    size: 32,
                                    color: RestaurantBrand.royalPurple,
                                  ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ElevatedButton.icon(
                                  onPressed: vm.isUploadingImage
                                      ? null
                                      : _pickAndUploadImage,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor:
                                        RestaurantBrand.royalPurple,
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                  ),
                                  icon: vm.isUploadingImage
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: RestaurantBrand.gold,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.cloud_upload_outlined,
                                          size: 18,
                                        ),
                                  label: Text(
                                    vm.isUploadingImage
                                        ? 'جارٍ ضغط ورفع الصورة...'
                                        : 'اختيار صورة من الجهاز ورفعها',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'يتم تصغير الأبعاد تلقائيًا وتحويلها لـ WebP بجودة 80 وفحص البصمة على السيرفر.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: RestaurantBrand.mutedInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Section 3: Option Groups & Modifiers Editor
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
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              '3) مجموعات الاختيارات والإضافات',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          FilledButton.icon(
                            key: const ValueKey<String>('add_option_group_btn'),
                            onPressed: _addOptionGroup,
                            style: FilledButton.styleFrom(
                              backgroundColor: RestaurantBrand.gold,
                              foregroundColor: RestaurantBrand.goldInk,
                            ),
                            icon: const Icon(Icons.playlist_add_rounded, size: 18),
                            label: const Text(
                              'مجموعة جديدة',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'مثال: الحجم (إجباري: الحد الأدنى 1 والأقصى 1) أو إضافات الكشري/الجبنة/الصوصات (اختياري مع حد أقصى).',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: RestaurantBrand.mutedInk,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_groups.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            'لا توجد مجموعات اختيارات لهذا المنتج حاليًا — يُطلب بالسعر الأساسي مباشرة.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: RestaurantBrand.mutedInk,
                            ),
                          ),
                        )
                      else
                        ...List<Widget>.generate(_groups.length, (gIdx) {
                          final g = _groups[gIdx];
                          return Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: RestaurantBrand.surfaceBg,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: RestaurantBrand.cardBorder,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: g.titleArCtrl,
                                        decoration: InputDecoration(
                                          labelText: P1Formatters.toWesternDigits(
                                            'اسم المجموعة #${gIdx + 1} (مثال: الحجم / الإضافات)',
                                          ),
                                          fillColor: Colors.white,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'لأعلى',
                                      onPressed: gIdx == 0
                                          ? null
                                          : () => _moveGroup(gIdx, -1),
                                      icon: const Icon(
                                        Icons.arrow_upward_rounded,
                                        size: 18,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'لأسفل',
                                      onPressed: gIdx == _groups.length - 1
                                          ? null
                                          : () => _moveGroup(gIdx, 1),
                                      icon: const Icon(
                                        Icons.arrow_downward_rounded,
                                        size: 18,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'حذف المجموعة',
                                      onPressed: () {
                                        setState(() {
                                          final removed =
                                              _groups.removeAt(gIdx);
                                          removed.dispose();
                                        });
                                      },
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: RestaurantBrand.crimson,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 14,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Text(
                                          'اختيار إجباري',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        P1AnimatedToggle(
                                          value: g.isRequired,
                                          onChanged: (val) => setState(() {
                                            g.isRequired = val;
                                            if (val && g.minSelect < 1) {
                                              g.minSelect = 1;
                                            }
                                            if (!val) {
                                              g.minSelect = 0;
                                            }
                                          }),
                                        ),
                                      ],
                                    ),
                                    _NumberStepperChip(
                                      label: 'الحد الأدنى',
                                      value: g.minSelect,
                                      onDecrement: g.minSelect > (g.isRequired ? 1 : 0)
                                          ? () => setState(() => g.minSelect--)
                                          : null,
                                      onIncrement: g.minSelect < g.choices.length
                                          ? () => setState(() {
                                                g.minSelect++;
                                                if (g.maxSelect < g.minSelect) {
                                                  g.maxSelect = g.minSelect;
                                                }
                                              })
                                          : null,
                                    ),
                                    _NumberStepperChip(
                                      label: 'الحد الأقصى',
                                      value: g.maxSelect,
                                      onDecrement: g.maxSelect >
                                              (g.minSelect < 1 ? 1 : g.minSelect)
                                          ? () => setState(() => g.maxSelect--)
                                          : null,
                                      onIncrement: g.maxSelect < g.choices.length
                                          ? () => setState(() => g.maxSelect++)
                                          : null,
                                    ),
                                  ],
                                ),
                                const Divider(height: 18),
                                ...List<Widget>.generate(
                                  g.choices.length,
                                  (cIdx) {
                                    final ch = g.choices[cIdx];
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            flex: 5,
                                            child: TextField(
                                              controller: ch.nameArCtrl,
                                              decoration: const InputDecoration(
                                                labelText: 'اسم الاختيار / الإضافة',
                                                fillColor: Colors.white,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            flex: 3,
                                            child: TextField(
                                              controller: ch.deltaEgpCtrl,
                                              keyboardType:
                                                  const TextInputType.numberWithOptions(
                                                decimal: true,
                                              ),
                                              inputFormatters: const [
                                                WesternDigitsTextInputFormatter(),
                                              ],
                                              decoration: const InputDecoration(
                                                labelText: 'فرق السعر (ج.م)',
                                                fillColor: Colors.white,
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            visualDensity: VisualDensity.compact,
                                            onPressed: cIdx == 0
                                                ? null
                                                : () => _moveChoice(g, cIdx, -1),
                                            icon: const Icon(
                                              Icons.keyboard_arrow_up_rounded,
                                              size: 19,
                                            ),
                                          ),
                                          IconButton(
                                            visualDensity: VisualDensity.compact,
                                            onPressed:
                                                cIdx == g.choices.length - 1
                                                    ? null
                                                    : () =>
                                                          _moveChoice(g, cIdx, 1),
                                            icon: const Icon(
                                              Icons.keyboard_arrow_down_rounded,
                                              size: 19,
                                            ),
                                          ),
                                          IconButton(
                                            visualDensity: VisualDensity.compact,
                                            onPressed: g.choices.length <= 1
                                                ? null
                                                : () {
                                                    setState(() {
                                                      final rem = g.choices
                                                          .removeAt(cIdx);
                                                      rem.dispose();
                                                    });
                                                  },
                                            icon: const Icon(
                                              Icons.remove_circle_outline_rounded,
                                              color: RestaurantBrand.crimson,
                                              size: 19,
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                                Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: TextButton.icon(
                                    onPressed: () {
                                      setState(() {
                                        final seq = g.choices.length + 1;
                                        g.choices.add(
                                          _EditableChoiceDraft(
                                            id: 'ch_${DateTime.now().millisecondsSinceEpoch}_$seq',
                                            nameAr: '',
                                            deltaEgp: '0',
                                          ),
                                        );
                                      });
                                    },
                                    icon: const Icon(Icons.add_rounded, size: 17),
                                    label: const Text(
                                      'إضافة اختيار داخل المجموعة',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                    ],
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

class _NumberStepperChip extends StatelessWidget {
  final String label;
  final int value;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;

  const _NumberStepperChip({
    required this.label,
    required this.value,
    this.onDecrement,
    this.onIncrement,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: RestaurantBrand.cardBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            padding: EdgeInsets.zero,
            onPressed: onDecrement,
            icon: const Icon(Icons.remove_rounded, size: 16),
          ),
          Text(
            P1Formatters.toWesternDigits('$value'),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            padding: EdgeInsets.zero,
            onPressed: onIncrement,
            icon: const Icon(Icons.add_rounded, size: 16),
          ),
        ],
      ),
    );
  }
}
