import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';
import 'address_editor_sheet.dart';
import 'cart_checkout_page.dart';
import 'dish_detail_page.dart';

class HomeTab extends StatefulWidget {
  final VoidCallback onOpenOffersTab;
  final VoidCallback onOpenOrdersTab;

  const HomeTab({
    super.key,
    required this.onOpenOffersTab,
    required this.onOpenOrdersTab,
  });

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  final GlobalKey _cartBagKey = GlobalKey();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openCartPage(BuildContext context) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => const CartCheckoutPage(isEmbeddedTab: false),
      ),
    );
  }

  void _openDish(BuildContext context, MenuItemModel dish, String branchName) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => DishDetailPage(dish: dish, branchNameAr: branchName),
      ),
    );
  }

  void _quickAddDish(BuildContext context, CustomerViewModel vm, MenuItemModel dish, GlobalKey srcKey) {
    launchFlyToCart(
      context: context,
      sourceKey: srcKey,
      targetKey: _cartBagKey,
      imageUrl: dish.imageUrl,
      fallbackIcon: FoodieColors.categoryIconFor(dish.categoryId),
      onArrive: () {
        vm.quickAddToCart(dish);
        if (context.mounted) {
          showFoodieToast(
            context,
            title: 'اتضاف 1 × ${dish.nameAr} للسلة',
            subtitle: P1Formatters.formatMoneyFullPiasters(dish.effectivePricePiasters),
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = CustomerViewModelScope.of(context);
    final branch = vm.selectedBranch;
    final addr = vm.currentAddress;
    final items = vm.filteredMenuItems;
    final forYou = vm.forYouMenuItems;

    return Column(
      children: [
        // Foodie Olive Rounded Header
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [FoodieColors.oliveTop, FoodieColors.oliveBottom],
            ),
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(
            16,
            MediaQuery.of(context).padding.top + 10,
            16,
            16,
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => showCustomerAddressEditorSheet(context, vm, existing: addr),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'التوصيل إلى',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.white.withValues(alpha: 0.74),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              const Icon(
                                Icons.location_on_rounded,
                                size: 16,
                                color: FoodieColors.lime,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  addr != null
                                      ? '${addr.label} · ${addr.area}'
                                      : 'حدد عنوان التوصيل أو موقعك',
                                  softWrap: true,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: Colors.white,
                                size: 18,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Notifications Bell
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _headerCircleButton(
                        icon: Icons.notifications_none_rounded,
                        onTap: widget.onOpenOrdersTab,
                      ),
                      if (vm.unreadNotificationsCount > 0)
                        Positioned(
                          top: -3,
                          right: -3,
                          child: FoodieAnimatedBadge(
                            count: vm.unreadNotificationsCount,
                            borderColor: FoodieColors.oliveBottom,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 8),
                  // Cart Bag Target for Parabolic Arc
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _headerCircleButton(
                        key: _cartBagKey,
                        icon: Icons.shopping_bag_outlined,
                        onTap: () => _openCartPage(context),
                      ),
                      Positioned(
                        top: -3,
                        right: -3,
                        child: FoodieAnimatedBadge(
                          count: vm.totalCartQty,
                          borderColor: FoodieColors.oliveBottom,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Search Pill
              Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.search_rounded, color: FoodieColors.textMuted, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: vm.setSearchQuery,
                        style: const TextStyle(fontSize: 13.5),
                        decoration: const InputDecoration(
                          hintText: 'دور على برجر، بروستد، مشويات أو مشروب...',
                          hintStyle: TextStyle(color: FoodieColors.textMuted, fontSize: 13),
                          border: InputBorder.none,
                          isDense: true,
                        ),
                      ),
                    ),
                    if (vm.searchQuery.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          _searchCtrl.clear();
                          vm.setSearchQuery('');
                        },
                        child: const Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: FoodieColors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Scrollable Body
        Expanded(
          child: RefreshIndicator(
            color: FoodieColors.limeText,
            onRefresh: () => vm.refreshRoutingAndMenu(silent: false),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 110),
              children: [
                // Server-Authoritative Branch Banner Card
                if (branch != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: FoodieColors.border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFFD92626), Color(0xFFB71C1C)],
                            ),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: const Text(
                            'G',
                            style: TextStyle(
                              color: Color(0xFFFFD54F),
                              fontSize: 23,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                branch.nameAr,
                                softWrap: true,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                P1Formatters.toWesternDigits(
                                  'الزمن المتوقع: ${vm.currentEtaMinutes} دقيقة · ${vm.routing?.routingReasonAr ?? ""}',
                                ),
                                softWrap: true,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: FoodieColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          key: const ValueKey<String>('open_branch_picker_btn'),
                          onPressed: () => showManualBranchPickerSheet(context, vm),
                          child: const Text(
                            'تغيير الفرع',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: FoodieColors.limeText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                if (vm.catalogErrorAr != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: FoodieColors.dangerSoft,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: FoodieColors.danger),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.cloud_off_rounded, color: FoodieColors.danger),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            vm.catalogErrorAr!,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: FoodieColors.danger,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => ServerConnectionSheet.show(
                            context,
                            config: vm.config,
                            authGateway: vm.authGateway,
                            logger: vm.logger,
                            appTitleAr: 'جولدن جريل — العميل',
                          ),
                          child: const Text('رابط السيرفر'),
                        ),
                      ],
                    ),
                  ),

                // Foodie Hero Free-Delivery Promo Banner
                GestureDetector(
                  onTap: () async {
                    final applied = await vm.claimAndApplyVoucher('FREE30');
                    if (!context.mounted) return;
                    showFoodieToast(
                      context,
                      title: applied
                          ? 'تم استلام وتفعيل الكوبون FREE30'
                          : 'الكوبون FREE30 تم استخدامه من قبل',
                      subtitle: applied ? 'توصيل مجاني للطلبات من 250 جنيه' : null,
                      icon: Icons.delivery_dining_rounded,
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF1B582C), Color(0xFF3D8428), Color(0xFF59A62E)],
                      ),
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF225C22).withValues(alpha: 0.24),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 82,
                          height: 82,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: const Icon(
                            Icons.delivery_dining_rounded,
                            size: 48,
                            color: Color(0xFFE9FF8F),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'توصيل سريع\nومجاني!',
                                style: TextStyle(
                                  color: Color(0xFFE9FF8F),
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                  height: 1.1,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                'توصيل مجاني بالكامل للطلبات فوق 250 جنيه بالكود FREE30.',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.92),
                                  fontSize: 11.5,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFF6B2C),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  vm.isVoucherUsed('FREE30')
                                      ? 'FREE30 مستخدم'
                                      : 'استلم FREE30 ←',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // Categories Horizontal Strip
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'التصنيفات',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                    GestureDetector(
                      onTap: () => vm.setCategory('all'),
                      child: const Text(
                        'عرض الكل',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: FoodieColors.limeText,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 84,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _categoryPill(
                        id: 'all',
                        label: 'الكل',
                        icon: Icons.restaurant_rounded,
                        tint: FoodieColors.limeText,
                        active: vm.selectedCategoryId == 'all',
                        onTap: () => vm.setCategory('all'),
                      ),
                      ...vm.categories.map(
                        (cat) => _categoryPill(
                          id: cat.id,
                          label: cat.nameAr,
                          icon: FoodieColors.categoryIconFor(cat.iconKey),
                          tint: FoodieColors.parseHexColor(cat.tintHex),
                          active: vm.selectedCategoryId == cat.id,
                          onTap: () => vm.setCategory(cat.id),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                if (vm.loadingCatalog && items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(36),
                    child: Center(
                      child: CircularProgressIndicator(color: FoodieColors.limeText),
                    ),
                  )
                else if (items.isEmpty)
                  GuidedEmptyState(
                    icon: Icons.restaurant_menu_rounded,
                    titleAr: 'لا توجد أصناف متاحة مطابقة حاليًا',
                    subtitleAr:
                        'تأكد من اتصال السيرفر السحابي أو امسح فلتر البحث لعرض منيو الفرع الحالي.',
                    actionLabelAr: 'تحديث المنيو من السيرفر',
                    onAction: () {
                      _searchCtrl.clear();
                      vm.setSearchQuery('');
                      vm.setCategory('all');
                      vm.refreshRoutingAndMenu(silent: false);
                    },
                  )
                else ...[
                  if (forYou.isNotEmpty) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'مختارات ليك من الفرع',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                        GestureDetector(
                          onTap: widget.onOpenOffersTab,
                          child: const Text(
                            'العروض والكوبونات',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: FoodieColors.limeText,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],

                  // Full Available Menu for Server-Selected Branch (First-Entry Stagger Only!)
                  ...List<Widget>.generate(items.length, (idx) {
                    final dish = items[idx];
                    final addKey = GlobalKey();
                    return FirstEntryStaggerItem(
                      itemKey: 'cust_dish_${branch?.id ?? "b"}_${dish.id}',
                      index: idx,
                      registry: vm.homeMenuStaggerRegistry,
                      child: GestureDetector(
                        onTap: () => _openDish(
                          context,
                          dish,
                          branch?.nameAr ?? 'جولدن جريل',
                        ),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: FoodieColors.border),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (dish.branchOnlyId != null)
                                      Container(
                                        margin: const EdgeInsets.only(bottom: 4),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: FoodieColors.limeSoft,
                                          borderRadius: BorderRadius.circular(99),
                                        ),
                                        child: const Text(
                                          'حصري لهذا الفرع',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: FoodieColors.limeText,
                                          ),
                                        ),
                                      ),
                                    // Full dish name NEVER truncated!
                                    Text(
                                      dish.nameAr,
                                      softWrap: true,
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      dish.descriptionAr,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: FoodieColors.textSecondary,
                                        height: 1.35,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        Text(
                                          P1Formatters.formatMoneyCompactPiasters(
                                            dish.effectivePricePiasters,
                                          ),
                                          style: const TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        const Icon(
                                          Icons.star_rounded,
                                          size: 14,
                                          color: FoodieColors.gold,
                                        ),
                                        const SizedBox(width: 2),
                                        Text(
                                          P1Formatters.toWesternDigits(
                                            '${dish.rating} · ${dish.prepMinutes} د',
                                          ),
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: FoodieColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Hero(
                                    tag: 'dish_${dish.id}',
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(14),
                                      child: SizedBox(
                                        width: 86,
                                        height: 86,
                                        child: FoodImage(
                                          url: dish.imageUrl,
                                          fallbackIcon: FoodieColors.categoryIconFor(
                                            dish.categoryId,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    left: -4,
                                    bottom: -4,
                                    child: GestureDetector(
                                      key: addKey,
                                      onTap: () => _quickAddDish(context, vm, dish, addKey),
                                      child: Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                          color: FoodieColors.lime,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 2,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.add_rounded,
                                          size: 19,
                                          color: FoodieColors.limeInk,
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
                    );
                  }),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _headerCircleButton({
    Key? key,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: key,
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.15),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: 19),
      ),
    );
  }

  Widget _categoryPill({
    required String id,
    required String label,
    required IconData icon,
    required Color tint,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: GestureDetector(
        key: ValueKey<String>('cat_chip_$id'),
        onTap: onTap,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: active ? FoodieColors.limeSoft : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: active ? FoodieColors.lime : FoodieColors.border,
                  width: 2,
                ),
              ),
              child: Icon(icon, color: tint, size: 25),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                color: active ? FoodieColors.text : FoodieColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
