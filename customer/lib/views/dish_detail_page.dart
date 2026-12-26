import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';
import 'cart_checkout_page.dart';

/// Product customization page using [MenuItemModel.options] in integer piasters,
/// note to restaurant, parabolic fly-to-cart, and exact [P1Formatters.formatMoneyFullPiasters].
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

  final Map<String, String> _selectedRadioByGroup = <String, String>{};
  final Set<String> _checkedMultiOptionIds = <String>{};
  int _qty = 1;
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    for (final grp in widget.dish.options) {
      if (grp.isRadio && grp.choices.isNotEmpty) {
        _selectedRadioByGroup[grp.id] = grp.choices.first.id;
      }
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

  int get _unitPricePiasters {
    int price = widget.dish.effectivePricePiasters;
    for (final grp in widget.dish.options) {
      if (grp.isRadio) {
        final chosenId = _selectedRadioByGroup[grp.id];
        for (final c in grp.choices) {
          if (c.id == chosenId) {
            price += c.deltaPiasters;
          }
        }
      } else {
        for (final c in grp.choices) {
          if (_checkedMultiOptionIds.contains(c.id)) {
            price += c.deltaPiasters;
          }
        }
      }
    }
    return price;
  }

  List<String> get _selectedOptionIds {
    final ids = <String>[];
    for (final grp in widget.dish.options) {
      if (grp.isRadio) {
        final chosenId = _selectedRadioByGroup[grp.id];
        if (chosenId != null && chosenId.isNotEmpty) {
          ids.add(chosenId);
        }
      } else {
        for (final c in grp.choices) {
          if (_checkedMultiOptionIds.contains(c.id)) {
            ids.add(c.id);
          }
        }
      }
    }
    return ids;
  }

  String get _modsSummaryAr {
    final labels = <String>[];
    for (final grp in widget.dish.options) {
      if (grp.isRadio) {
        final chosenId = _selectedRadioByGroup[grp.id];
        for (final c in grp.choices) {
          if (c.id == chosenId) {
            labels.add(c.nameAr);
          }
        }
      } else {
        for (final c in grp.choices) {
          if (_checkedMultiOptionIds.contains(c.id)) {
            labels.add(c.nameAr);
          }
        }
      }
    }
    return labels.isEmpty ? 'عادي' : labels.join(' · ');
  }

  void _handleAddToCart(CustomerViewModel vm) {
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

  @override
  Widget build(BuildContext context) {
    final vm = CustomerViewModelScope.of(context);
    final dish = widget.dish;
    final totalPiasters = _unitPricePiasters * _qty;
    final fallbackIcon = FoodieColors.categoryIconFor(dish.categoryId);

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
                  padding: const EdgeInsets.fromLTRB(26, 86, 26, 14),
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
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 128),
              sliver: SliverList(
                delegate: SliverChildListDelegate(<Widget>[
                  // Full Dish Name (NEVER truncated) + Exact Base Price
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          dish.nameAr,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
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
                          color: FoodieColors.limeSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          P1Formatters.formatMoneyFullPiasters(
                            dish.effectivePricePiasters,
                          ),
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: FoodieColors.oliveBottom,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    P1Formatters.toWesternDigits(
                      '${widget.branchNameAr} · ★ ${dish.rating} (${dish.reviewsLabel})',
                    ),
                    softWrap: true,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: FoodieColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    dish.descriptionAr,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: FoodieColors.textSecondary,
                      height: 1.5,
                    ),
                  ),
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

                  // Dynamic Integer-Piaster Option Groups
                  ...dish.options.map((grp) {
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
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (grp.badgeAr.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: grp.isRequired
                                        ? FoodieColors.limeSoft
                                        : const Color(0xFFF2F4F6),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    P1Formatters.toWesternDigits(grp.badgeAr),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: grp.isRequired
                                          ? FoodieColors.limeText
                                          : FoodieColors.textSecondary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ...grp.choices.map((choice) {
                            final selected = grp.isRadio
                                ? _selectedRadioByGroup[grp.id] == choice.id
                                : _checkedMultiOptionIds.contains(choice.id);

                            final String deltaLabel;
                            if (grp.isRadio) {
                              deltaLabel = P1Formatters.formatMoneyFullPiasters(
                                dish.effectivePricePiasters +
                                    choice.deltaPiasters,
                              );
                            } else if (choice.deltaPiasters == 0) {
                              deltaLabel = 'مجاناً';
                            } else {
                              deltaLabel =
                                  '+${P1Formatters.formatMoneyFullPiasters(choice.deltaPiasters)}';
                            }

                            return InkWell(
                              key: ValueKey<String>(
                                'dish_option_${grp.id}_${choice.id}',
                              ),
                              borderRadius: BorderRadius.circular(12),
                              onTap: () {
                                setState(() {
                                  if (grp.isRadio) {
                                    _selectedRadioByGroup[grp.id] = choice.id;
                                  } else {
                                    if (!_checkedMultiOptionIds.remove(
                                      choice.id,
                                    )) {
                                      _checkedMultiOptionIds.add(choice.id);
                                    }
                                  }
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                  horizontal: 4,
                                ),
                                child: Row(
                                  children: [
                                    grp.isRadio
                                        ? FoodieOptionRadio(selected: selected)
                                        : FoodieOptionCheckbox(
                                            checked: selected,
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
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      deltaLabel,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: FoodieColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                    );
                  }),

                  const Text(
                    'ملحوظة للمطعم',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const ValueKey<String>('dish_note_field'),
                    controller: _noteCtrl,
                    maxLength: 200,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: 'مثال: بدون بصل، تسوية زيادة، مناديل إضافية...',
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
                          color: FoodieColors.lime,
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
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                children: [
                  Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF4F6F4),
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
                              fontWeight: FontWeight.w800,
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
                          backgroundColor: FoodieColors.lime,
                          foregroundColor: FoodieColors.limeInk,
                          elevation: 0,
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          'أضف للسلة · ${P1Formatters.formatMoneyFullPiasters(totalPiasters)}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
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
        color: highlighted ? FoodieColors.limeSoft : const Color(0xFFF4F6F4),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 14,
            color: highlighted
                ? FoodieColors.limeText
                : FoodieColors.textSecondary,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: highlighted
                  ? FoodieColors.oliveBottom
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
        child: Icon(icon, size: 17, color: FoodieColors.text),
      ),
    );
  }
}
