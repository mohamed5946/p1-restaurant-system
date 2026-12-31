import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';
import 'cart_checkout_page.dart';

/// Product customization page using [MenuItemModel.options] in integer piasters,
/// enforcing `minSelect`, `maxSelect`, and per-branch choice availability,
/// with note to restaurant, parabolic fly-to-cart, and Qadora Purple & Gold styling.
class DishDetailPage extends StatefulWidget {
  final MenuItemModel dish;
  final String branchNameAr;

  const DishDetailPage({
    super.key,
    required this.dish,
    required this.branchNameAr,
  });

  @override
  State<DishDetailPage> createState() => _DishDetailPageState();
}

class _DishDetailPageState extends State<DishDetailPage> {
  final ScrollController _scrollCtrl = ScrollController();
  final TextEditingController _noteCtrl = TextEditingController();
  final GlobalKey _addBtnKey = GlobalKey();
  final GlobalKey _cartTargetKey = GlobalKey();

  final Map<String, Set<String>> _selectedByGroup = <String, Set<String>>{};
  int _qty = 1;
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    for (final grp in widget.dish.options) {
      final initial = <String>{};
      if (grp.isRadio) {
        final firstAvail =
            grp.choices.where((c) => c.isAvailable).firstOrNull;
        if (firstAvail != null) {
          initial.add(firstAvail.id);
        }
      } else if (grp.minSelect > 0) {
        for (final c
            in grp.choices.where((c) => c.isAvailable).take(grp.minSelect)) {
          initial.add(c.id);
        }
      }
      _selectedByGroup[grp.id] = initial;
    }
    _scrollCtrl.addListener(_onScroll);
  }

  void _onScroll() {
    final next = _scrollCtrl.offset > 150;
    if (next != _scrolled && mounted) {
      setState(() => _scrolled = next);
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Set<String> _groupSet(String groupId) =>
      _selectedByGroup.putIfAbsent(groupId, () => <String>{});

  String? get _validationNoticeAr {
    for (final grp in widget.dish.options) {
      final count = _groupSet(grp.id).length;
      if (count < grp.minSelect) {
        return P1Formatters.toWesternDigits(
          'اختر ${grp.minSelect} على الأقل من «${grp.titleAr}»',
        );
      }
      if (grp.maxSelect > 0 && count > grp.maxSelect) {
        return P1Formatters.toWesternDigits(
          'الحد الأقصى في «${grp.titleAr}» هو ${grp.maxSelect}',
        );
      }
    }
    return null;
  }

  int get _unitPricePiasters {
    int price = widget.dish.effectivePricePiasters;
    for (final grp in widget.dish.options) {
      final selected = _groupSet(grp.id);
      for (final c in grp.choices) {
        if (selected.contains(c.id)) {
          price += c.deltaPiasters;
        }
      }
    }
    return price;
  }

  List<String> get _selectedOptionIds {
    final ids = <String>[];
    for (final grp in widget.dish.options) {
      final selected = _groupSet(grp.id);
      for (final c in grp.choices) {
        if (selected.contains(c.id)) {
          ids.add(c.id);
        }
      }
    }
    return ids;
  }

  String get _modsSummaryAr {
    final labels = <String>[];
    for (final grp in widget.dish.options) {
      final selected = _groupSet(grp.id);
      for (final c in grp.choices) {
        if (selected.contains(c.id)) {
          labels.add(c.nameAr);
        }
      }
    }
    return labels.isEmpty ? 'عادي' : labels.join(' · ');
  }

  void _toggleChoice(MenuOptionGroupModel grp, MenuOptionChoiceModel choice) {
    if (!choice.isAvailable) {
      showFoodieToast(
        context,
        title: 'هذا الاختيار غير متاح حاليًا في الفرع',
        icon: Icons.info_outline_rounded,
      );
      return;
    }

    setState(() {
      final set = _groupSet(grp.id);
      if (grp.isRadio || grp.maxSelect == 1) {
        if (set.contains(choice.id) && grp.minSelect == 0) {
          set.clear();
        } else {
          set
            ..clear()
            ..add(choice.id);
        }
        return;
      }

      if (set.contains(choice.id)) {
        set.remove(choice.id);
      } else {
        if (grp.maxSelect > 0 && set.length >= grp.maxSelect) {
          showFoodieToast(
            context,
            title: P1Formatters.toWesternDigits(
              'الحد الأقصى في «${grp.titleAr}» هو ${grp.maxSelect}',
            ),
            icon: Icons.tune_rounded,
          );
          return;
        }
        set.add(choice.id);
      }
    });
  }

  void _handleAddToCart(CustomerViewModel vm) {
    final notice = _validationNoticeAr;
    if (notice != null) {
      showFoodieToast(
        context,
        title: notice,
        icon: Icons.error_outline_rounded,
      );
      return;
    }

    final qty = _qty;
    final unitPiasters = _unitPricePiasters;
    final selectedIds = _selectedOptionIds;
    final mods = _modsSummaryAr;
    final note = _noteCtrl.text.trim();
    final fallbackIcon = FoodieColors.categoryIconFor(widget.dish.categoryId);

    launchFlyToCart(
      context: context,
      sourceKey: _addBtnKey,
      targetKey: _cartTargetKey,
      imageUrl: widget.dish.imageUrl,
      fallbackIcon: fallbackIcon,
      onArrive: () {
        vm.addToCart(
          item: widget.dish,
          selectedOptionIds: selectedIds,
          modsSummaryAr: mods,
          unitPricePiasters: unitPiasters,
          qty: qty,
          itemNote: note,
        );
        if (mounted) {
          showFoodieToast(
            context,
            title: 'تمت إضافة $qty × ${widget.dish.nameAr} للسلة',
            subtitle: P1Formatters.formatMoneyFullPiasters(unitPiasters * qty),
          );
        }
      },
    );
  }

  String _groupRuleSubtitle(MenuOptionGroupModel grp) {
    if (grp.minSelect > 0 && grp.maxSelect == 1) {
      return 'إجباري · اختر 1';
    }
    if (grp.minSelect > 0 && grp.maxSelect > 1) {
      return P1Formatters.toWesternDigits(
        'إجباري · من ${grp.minSelect} إلى ${grp.maxSelect}',
      );
    }
    if (grp.maxSelect > 0) {
      return P1Formatters.toWesternDigits('اختياري · حتى ${grp.maxSelect}');
    }
    return 'اختياري';
  }

  @override
  Widget build(BuildContext context) {
    final vm = CustomerViewModelScope.of(context);
    final dish = widget.dish;
    final totalPiasters = _unitPricePiasters * _qty;
    final fallbackIcon = FoodieColors.categoryIconFor(dish.categoryId);
    final validationNotice = _validationNoticeAr;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: CustomScrollView(
          controller: _scrollCtrl,
          slivers: [
            SliverAppBar(
              expandedHeight: 245,
              pinned: true,
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.white,
              elevation: _scrolled ? 1 : 0,
              leading: Padding(
                padding: const EdgeInsets.all(8),
                child: FoodieFloatCircleButton(
                  icon: Icons.arrow_back_rounded,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ),
              title: AnimatedOpacity(
                opacity: _scrolled ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 200),
                child: Text(
                  dish.nameAr,
                  style: const TextStyle(
                    color: FoodieColors.text,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              centerTitle: true,
              actions: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    FoodieFloatCircleButton(
                      key: _cartTargetKey,
                      icon: Icons.shopping_bag_outlined,
                      tooltip: 'السلة',
                      onTap: () {
                        Navigator.of(context).push(
                          CupertinoPageRoute<void>(
                            builder: (_) => const CartCheckoutPage(
                              isEmbeddedTab: false,
                            ),
                          ),
                        );
                      },
                    ),
                    Positioned(
                      top: -2,
                      right: -2,
                      child: FoodieAnimatedBadge(count: vm.totalCartQty),
                    ),
                  ],
                ),
                const SizedBox(width: 14),
              ],
              flexibleSpace: FlexibleSpaceBar(
                background: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 84, 24, 14),
                  child: Hero(
                    tag: 'dish_${dish.id}',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: FoodImage(
                        url: dish.imageUrl,
                        fallbackIcon: fallbackIcon,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 138),
              sliver: SliverList(
                delegate: SliverChildListDelegate(<Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          dish.nameAr,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: FoodieColors.text,
                            height: 1.28,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: FoodieColors.goldSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: FoodieColors.gold.withValues(alpha: 0.6),
                          ),
                        ),
                        child: Text(
                          P1Formatters.formatMoneyFullPiasters(
                            dish.effectivePricePiasters,
                          ),
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w900,
                            color: FoodieColors.goldInk,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    P1Formatters.toWesternDigits(
                      '${widget.branchNameAr} · ★ ${dish.rating}',
                    ),
                    softWrap: true,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: FoodieColors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (dish.descriptionAr.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      dish.descriptionAr,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: FoodieColors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                  ],
                  if (dish.ingredientsAr.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: FoodieColors.softPurple,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'المكونات: ${dish.ingredientsAr}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: FoodieColors.royalPurple,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      _MetaBadge(
                        icon: Icons.schedule_rounded,
                        label: P1Formatters.toWesternDigits(
                          'تحضير ${dish.prepMinutes} دقيقة',
                        ),
                      ),
                      if (dish.calories > 0)
                        _MetaBadge(
                          icon: Icons.local_fire_department_rounded,
                          label: P1Formatters.toWesternDigits(
                            '${dish.calories} سعر حراري',
                          ),
                        ),
                      if (dish.branchOnlyId != null)
                        const _MetaBadge(
                          icon: Icons.stars_rounded,
                          label: 'صنف حصري لهذا الفرع',
                          highlighted: true,
                        ),
                    ],
                  ),
                  const Divider(height: 28, color: FoodieColors.border),

                  // Dynamic Option Groups with minSelect & maxSelect
                  ...dish.options.map((grp) {
                    final selectedSet = _groupSet(grp.id);
                    final missingRequired = selectedSet.length < grp.minSelect;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  grp.titleAr,
                                  style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: missingRequired
                                      ? FoodieColors.goldSoft
                                      : (grp.isRequired
                                            ? FoodieColors.softPurple
                                            : const Color(0xFFF2F4F6)),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  _groupRuleSubtitle(grp),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: missingRequired
                                        ? FoodieColors.goldInk
                                        : (grp.isRequired
                                              ? FoodieColors.royalPurple
                                              : FoodieColors.textSecondary),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ...grp.choices.map((choice) {
                            final selected = selectedSet.contains(choice.id);
                            final avail = choice.isAvailable;

                            final String deltaLabel;
                            if (!avail) {
                              deltaLabel = 'غير متاح بالفرع';
                            } else if (choice.deltaPiasters == 0) {
                              deltaLabel = 'بدون زيادة';
                            } else {
                              deltaLabel =
                                  '+${P1Formatters.formatMoneyFullPiasters(choice.deltaPiasters)}';
                            }

                            return Opacity(
                              opacity: avail ? 1.0 : 0.48,
                              child: InkWell(
                                key: ValueKey<String>(
                                  'dish_option_${grp.id}_${choice.id}',
                                ),
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _toggleChoice(grp, choice),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      (grp.isRadio || grp.maxSelect == 1)
                                          ? FoodieOptionRadio(
                                              selected: selected,
                                            )
                                          : QadoraOptionMultiIndicator(
                                              selected: selected,
                                            ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Text(
                                          choice.nameAr,
                                          softWrap: true,
                                          style: TextStyle(
                                            color: FoodieColors.text,
                                            fontSize: 13.5,
                                            fontWeight: selected
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        deltaLabel,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: !avail
                                              ? FoodieColors.danger
                                              : FoodieColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                    );
                  }),

                  const Text(
                    'ملاحظة على هذا الصنف للمطبخ (اختياري)',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const ValueKey<String>('dish_note_field'),
                    controller: _noteCtrl,
                    maxLength: 200,
                    maxLines: 2,
                    decoration: InputDecoration(
                      hintText: 'مثال: دقة زيادة، بدون بصل، شطة خفيفة...',
                      hintStyle: const TextStyle(
                        color: FoodieColors.textMuted,
                        fontSize: 13,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: FoodieColors.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: FoodieColors.royalPurple,
                          width: 1.8,
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ],
        ),
        bottomSheet: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: FoodieColors.border)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (validationNotice != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        validationNotice,
                        style: const TextStyle(
                          fontSize: 11.8,
                          fontWeight: FontWeight.w800,
                          color: FoodieColors.royalPurple,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Container(
                        height: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: FoodieColors.softPurple,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          children: [
                            _QtyCircleBtn(
                              icon: Icons.remove_rounded,
                              onTap: () {
                                if (_qty > 1) {
                                  setState(() => _qty--);
                                }
                              },
                            ),
                            SizedBox(
                              width: 30,
                              child: Text(
                                P1Formatters.toWesternDigits('$_qty'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            _QtyCircleBtn(
                              icon: Icons.add_rounded,
                              onTap: () => setState(() => _qty++),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SizedBox(
                          key: _addBtnKey,
                          height: 48,
                          child: ElevatedButton(
                            key: const ValueKey<String>('dish_add_to_cart_cta'),
                            onPressed: () => _handleAddToCart(vm),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: validationNotice == null
                                  ? FoodieColors.gold
                                  : FoodieColors.border,
                              foregroundColor: FoodieColors.goldInk,
                              elevation: 0,
                              shape: const StadiumBorder(),
                            ),
                            child: Text(
                              'أضف للسلة · ${P1Formatters.formatMoneyFullPiasters(totalPiasters)}',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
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
      ),
    );
  }
}

class _MetaBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool highlighted;

  const _MetaBadge({
    required this.icon,
    required this.label,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: highlighted ? FoodieColors.softPurple : FoodieColors.fieldBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 14,
            color: highlighted
                ? FoodieColors.royalPurple
                : FoodieColors.textSecondary,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: highlighted
                  ? FoodieColors.royalPurple
                  : FoodieColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _QtyCircleBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _QtyCircleBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 17, color: FoodieColors.royalPurple),
      ),
    );
  }
}
