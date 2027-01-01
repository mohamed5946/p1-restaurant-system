import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';

import '../theme/foodie_colors.dart';
import '../view_models/customer_view_model.dart';
import 'address_editor_sheet.dart';
import 'cart_checkout_page.dart';
import 'customer_notifications_sheet.dart';
import 'dish_detail_page.dart';

/// Qadora Customer Menu screen structured after `06-customer-menu.png` in Royal Purple & Gold:
/// - Delivery address + COD-only badge + direct Notifications Bell
/// - Server-selected closest eligible branch card with open status & branch switcher
/// - Real server voucher promo banner (no invented discounts)
/// - Horizontal Qadora categories (`كشري`, `طواجن`, `كريبات`, `بيتزا`, + manager categories)
/// - Rich product cards with large images, price pill, prep time, and `+ أضف للسلة`
/// - Fast floating mini-cart bar above the bottom navigation pill while browsing
class HomeTab extends StatefulWidget {
  final VoidCallback onOpenOffersTab;
  final VoidCallback onOpenOrdersTab;
  final VoidCallback? onOpenCartTab;

  const HomeTab({
    super.key,
    required this.onOpenOffersTab,
    required this.onOpenOrdersTab,
    this.onOpenCartTab,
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
    if (widget.onOpenCartTab != null) {
      widget.onOpenCartTab!();
      return;
    }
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

  void _quickAddDish(
    BuildContext context,
    CustomerViewModel vm,
    MenuItemModel dish,
    GlobalKey srcKey,
  ) {
    // If dish has required option groups where customer should explicitly pick multiple items,
    // open the detail page directly so minSelect/maxSelect choices are transparent.
    final needsExplicitPicker = dish.options.any(
      (g) => g.minSelect > 0 && g.choices.where((c) => c.isAvailable).length > 1,
    );
    if (needsExplicitPicker) {
      _openDish(context, dish, vm.selectedBranch?.nameAr ?? 'قدورة');
      return;
    }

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
            subtitle: P1Formatters.formatMoneyFullPiasters(
              dish.effectivePricePiasters,
            ),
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
    final vouchers = vm.availableVouchers;
    final featuredVoucher = vouchers.isNotEmpty ? vouchers.first : null;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return Stack(
      children: [
        Column(
          children: [
            // Qadora Royal Purple Header
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [
                    FoodieColors.royalPurple,
                    FoodieColors.deepPurple,
                  ],
                ),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(26)),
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
                      const QadoraBrandMark(size: 38),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => showCustomerAddressEditorSheet(
                            context,
                            vm,
                            existing: addr,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      'قدورة · التوصيل إلى',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white.withValues(alpha: 0.8),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: FoodieColors.gold,
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                      child: const Text(
                                        'COD فقط',
                                        style: TextStyle(
                                          color: FoodieColors.goldInk,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.location_on_rounded,
                                    size: 15,
                                    color: FoodieColors.gold,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      addr != null
                                          ? '${addr.label}${addr.area.isNotEmpty ? " · ${addr.area}" : ""}'
                                          : 'حدد عنوان التوصيل لتوجيه أقرب فرع',
                                      softWrap: true,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13.2,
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
                      // Notifications Bell -> Opens Notifications Sheet DIRECTLY
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          _headerCircleButton(
                            key: const ValueKey<String>(
                              'home_notifications_bell_btn',
                            ),
                            icon: Icons.notifications_none_rounded,
                            onTap: () =>
                                showCustomerNotificationsSheet(context, vm),
                          ),
                          if (vm.unreadNotificationsCount > 0)
                            Positioned(
                              top: -3,
                              right: -3,
                              child: FoodieAnimatedBadge(
                                count: vm.unreadNotificationsCount,
                                borderColor: FoodieColors.deepPurple,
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
                              borderColor: FoodieColors.deepPurple,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Inner Server-Selected Closest Eligible Branch Card
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: FoodieColors.nightPurple.withValues(alpha: 0.52),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: FoodieColors.gold.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.storefront_rounded,
                            color: FoodieColors.gold,
                            size: 19,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      branch != null
                                          ? branch.nameAr
                                          : 'بانتظار تفعيل الفروع من إدارة قدورة',
                                      softWrap: true,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  if (branch != null) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: branch.isOpen
                                            ? FoodieColors.emerald
                                            : FoodieColors.danger,
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        branch.isOpen ? 'مفتوح' : 'مغلق',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                branch != null
                                    ? P1Formatters.toWesternDigits(
                                        'أقرب فرع مؤهل من السيرفر · التوصيل ~${vm.currentEtaMinutes} دقيقة',
                                      )
                                    : 'السيرفر يوجه طلبك تلقائيًا لأقرب فرع مفتوح فور إضافته',
                                softWrap: true,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.78),
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          key: const ValueKey<String>('open_branch_picker_btn'),
                          onPressed: () =>
                              showManualBranchPickerSheet(context, vm),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: const Size(0, 32),
                          ),
                          child: const Text(
                            'تغيير الفرع',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                              color: FoodieColors.gold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 11),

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
                        const Icon(
                          Icons.search_rounded,
                          color: FoodieColors.textMuted,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: vm.setSearchQuery,
                            style: const TextStyle(fontSize: 13.5),
                            decoration: const InputDecoration(
                              hintText:
                                  'دور في قدورة على كشري، طواجن، كريب، بيتزا...',
                              hintStyle: TextStyle(
                                color: FoodieColors.textMuted,
                                fontSize: 12.8,
                              ),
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
                color: FoodieColors.royalPurple,
                onRefresh: () => vm.refreshRoutingAndMenu(silent: false),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    14,
                    16,
                    vm.cart.isNotEmpty ? 188 : QadoraLayout.bottomClearance,
                  ),
                  children: [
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
                            const Icon(
                              Icons.cloud_off_rounded,
                              color: FoodieColors.danger,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                P1Formatters.toWesternDigits(
                                  vm.catalogErrorAr!,
                                ),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: FoodieColors.danger,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () =>
                                  vm.refreshRoutingAndMenu(silent: false),
                              child: const Text('إعادة المحاولة'),
                            ),
                          ],
                        ),
                      ),

                    // Real Qadora Promo Banner (only when active server voucher exists)
                    if (featuredVoucher != null) ...[
                      GestureDetector(
                        onTap: () async {
                          final applied = await vm.claimAndApplyVoucher(
                            featuredVoucher.code,
                          );
                          if (!context.mounted) return;
                          showFoodieToast(
                            context,
                            title: applied
                                ? 'تم تفعيل الكوبون ${featuredVoucher.code}'
                                : 'الكوبون ${featuredVoucher.code} مستخدم من قبل',
                            subtitle: applied
                                ? featuredVoucher.subtitleAr
                                : null,
                            icon: Icons.local_offer_rounded,
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topRight,
                              end: Alignment.bottomLeft,
                              colors: [
                                FoodieColors.nightPurple,
                                FoodieColors.royalPurple,
                              ],
                            ),
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: [
                              BoxShadow(
                                color: FoodieColors.royalPurple.withValues(
                                  alpha: 0.24,
                                ),
                                blurRadius: 18,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 66,
                                height: 66,
                                decoration: BoxDecoration(
                                  color: FoodieColors.gold.withValues(
                                    alpha: 0.16,
                                  ),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: FoodieColors.gold.withValues(
                                      alpha: 0.45,
                                    ),
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  P1Formatters.toWesternDigits(
                                    featuredVoucher.badgeAr,
                                  ),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: FoodieColors.gold,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      featuredVoucher.titleAr,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      P1Formatters.toWesternDigits(
                                        featuredVoucher.subtitleAr,
                                      ),
                                      style: TextStyle(
                                        color: Colors.white.withValues(
                                          alpha: 0.88,
                                        ),
                                        fontSize: 11.8,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: FoodieColors.gold,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        vm.isVoucherUsed(featuredVoucher.code)
                                            ? '${featuredVoucher.code} مستخدم'
                                            : (vm.activeVoucherCode ==
                                                      featuredVoucher.code
                                                  ? '${featuredVoucher.code} مفعّل ✓'
                                                  : 'فعّل الكود ${featuredVoucher.code} ←'),
                                        style: const TextStyle(
                                          color: FoodieColors.goldInk,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w900,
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
                      const SizedBox(height: 16),
                    ],

                    // Horizontal Categories Strip: كشري · طواجن · كريبات · بيتزا
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'أقسام منيو قدورة',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: GestureDetector(
                            onTap: widget.onOpenOffersTab,
                            child: const Text(
                              'كل الكوبونات',
                              textAlign: TextAlign.end,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: FoodieColors.royalPurple,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 44,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          _categoryChip(
                            id: 'all',
                            label: 'الكل',
                            icon: Icons.restaurant_menu_rounded,
                            active: vm.selectedCategoryId == 'all',
                            onTap: () => vm.setCategory('all'),
                          ),
                          ...vm.categories.map(
                            (cat) => _categoryChip(
                              id: cat.id,
                              label: cat.nameAr,
                              icon: FoodieColors.categoryIconFor(cat.iconKey),
                              active: vm.selectedCategoryId == cat.id,
                              onTap: () => vm.setCategory(cat.id),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    if (vm.loadingCatalog && items.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(36),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: FoodieColors.royalPurple,
                          ),
                        ),
                      )
                    else if (items.isEmpty)
                      GuidedEmptyState(
                        icon: Icons.rice_bowl_rounded,
                        titleAr: vm.searchQuery.isNotEmpty
                            ? 'لا توجد أصناف مطابقة لبحثك'
                            : 'منيو الفرع قيد التجهيز من إدارة قدورة',
                        subtitleAr: vm.searchQuery.isNotEmpty
                            ? 'جرّب كلمة بحث أخرى أو اعرض كل الأقسام.'
                            : 'بمجرد نشر المدير لأصناف الكشري والطواجن والكريبات والبيتزا ستظهر هنا تلقائيًا بالأسعار والصور الحقيقية.',
                        actionLabelAr: 'تحديث المنيو الآن',
                        onAction: () {
                          _searchCtrl.clear();
                          vm.setSearchQuery('');
                          vm.setCategory('all');
                          vm.refreshRoutingAndMenu(silent: false);
                        },
                      )
                    else ...[
                      // Rich Dish Cards (First-Entry Stagger Only!)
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
                              branch?.nameAr ?? 'قدورة',
                            ),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: FoodieColors.border),
                                boxShadow: [
                                  BoxShadow(
                                    color: FoodieColors.royalPurple.withValues(
                                      alpha: 0.04,
                                    ),
                                    blurRadius: 14,
                                    offset: const Offset(0, 5),
                                  ),
                                ],
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Hero Image Banner + Price & Prep Badges
                                  SizedBox(
                                    height: 152,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        Hero(
                                          tag: 'dish_${dish.id}',
                                          child: FoodImage(
                                            url: dish.imageUrl,
                                            fallbackIcon:
                                                FoodieColors.categoryIconFor(
                                                  dish.categoryId,
                                                ),
                                          ),
                                        ),
                                        Positioned(
                                          top: 10,
                                          right: 10,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: FoodieColors.gold,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              P1Formatters
                                                  .formatMoneyFullPiasters(
                                                    dish.effectivePricePiasters,
                                                  ),
                                              style: const TextStyle(
                                                color: FoodieColors.goldInk,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          top: 10,
                                          left: 10,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: FoodieColors.nightPurple
                                                  .withValues(alpha: 0.82),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(
                                                  Icons.schedule_rounded,
                                                  size: 13,
                                                  color: FoodieColors.gold,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  P1Formatters.toWesternDigits(
                                                    '${dish.prepMinutes} د',
                                                  ),
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        if (dish.branchOnlyId != null)
                                          Positioned(
                                            bottom: 10,
                                            right: 10,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 9,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: FoodieColors.royalPurple,
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              child: const Text(
                                                'حصري لهذا الفرع',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(13),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                dish.nameAr,
                                                softWrap: true,
                                                style: const TextStyle(
                                                  fontSize: 15.5,
                                                  fontWeight: FontWeight.w900,
                                                  color: FoodieColors.text,
                                                ),
                                              ),
                                              if (dish
                                                  .descriptionAr
                                                  .isNotEmpty) ...[
                                                const SizedBox(height: 4),
                                                Text(
                                                  dish.descriptionAr,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 12.2,
                                                    color: FoodieColors
                                                        .textSecondary,
                                                    height: 1.38,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        SizedBox(
                                          key: addKey,
                                          height: 38,
                                          child: ElevatedButton.icon(
                                            key: ValueKey<String>(
                                              'quick_add_${dish.id}',
                                            ),
                                            onPressed: () => _quickAddDish(
                                              context,
                                              vm,
                                              dish,
                                              addKey,
                                            ),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  FoodieColors.gold,
                                              foregroundColor:
                                                  FoodieColors.goldInk,
                                              elevation: 0,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 13,
                                                  ),
                                              shape: const StadiumBorder(),
                                            ),
                                            icon: const Icon(
                                              Icons.add_rounded,
                                              size: 18,
                                            ),
                                            label: const Text(
                                              'أضف للسلة',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w900,
                                              ),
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
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),

        // Fast Floating Mini-Cart Bar above bottom FloatingPillNav while browsing
        if (vm.cart.isNotEmpty)
          Positioned(
            left: 16,
            right: 16,
            bottom: bottomInset + 86,
            child: GestureDetector(
              key: const ValueKey<String>('home_fast_cart_bar'),
              onTap: () => _openCartPage(context),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: FoodieColors.nightPurple,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: FoodieColors.gold.withValues(alpha: 0.45),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: FoodieColors.nightPurple.withValues(alpha: 0.32),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: FoodieColors.gold,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        P1Formatters.toWesternDigits('${vm.totalCartQty}'),
                        style: const TextStyle(
                          color: FoodieColors.goldInk,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'عرض السلة وإتمام الطلب',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13.2,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            P1Formatters.formatMoneyFullPiasters(
                              vm.pricingPreview.subtotalPiasters,
                            ),
                            style: const TextStyle(
                              color: FoodieColors.gold,
                              fontSize: 11.8,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.arrow_forward_rounded,
                      color: FoodieColors.gold,
                      size: 20,
                    ),
                  ],
                ),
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

  Widget _categoryChip({
    required String id,
    required String label,
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 9),
      child: GestureDetector(
        key: ValueKey<String>('cat_chip_$id'),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            color: active ? FoodieColors.royalPurple : Colors.white,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active ? FoodieColors.royalPurple : FoodieColors.border,
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 17,
                color: active ? FoodieColors.gold : FoodieColors.royalPurple,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: active ? Colors.white : FoodieColors.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
