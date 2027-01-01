import 'dart:async';
import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import 'printer/receipt_printer_gateway.dart';
import 'theme/restaurant_theme.dart';
import 'view_models/restaurant_view_model.dart';
import 'views/menu_availability_tab.dart';
import 'views/orders_kitchen_tab.dart';
import 'views/owner_admin_tab.dart';
import 'views/printer_spool_tab.dart';
import 'views/product_catalog_manager_tab.dart';
import 'views/restaurant_auth_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final logger = DiagnosticsLogger();
  final serverConfig = ServerConfigController(
    storagePrefix: 'p1_restaurant',
    logger: logger,
  );
  await serverConfig.load();

  final httpClient = P1HttpClient(
    config: serverConfig,
    logger: logger,
    clientAppName: 'qadora_restaurant',
  );

  final authGateway = RemoteAuthGateway(httpClient);
  final branchGateway = RemoteBranchGateway(httpClient);
  final ownerGateway = RemoteOwnerAdminGateway(httpClient);
  final courierCodeGateway = RemoteCourierRegistrationCodeGateway(httpClient);
  final eventsGateway = RemoteRealtimeEventsGateway(httpClient);

  final printerService = TcpEscPosPrinterService(logger: logger);
  final spooler = ReceiptSpoolerController(
    printerGateway: printerService,
    logger: logger,
  );
  await spooler.load();

  final viewModel = RestaurantViewModel(
    serverConfig: serverConfig,
    authGateway: authGateway,
    branchGateway: branchGateway,
    ownerGateway: ownerGateway,
    courierCodeGateway: courierCodeGateway,
    eventsGateway: eventsGateway,
    spooler: spooler,
    logger: logger,
  );

  runApp(RestaurantApp(viewModel: viewModel));
}

class RestaurantApp extends StatefulWidget {
  final RestaurantViewModel viewModel;

  const RestaurantApp({
    super.key,
    required this.viewModel,
  });

  @override
  State<RestaurantApp> createState() => _RestaurantAppState();
}

class _RestaurantAppState extends State<RestaurantApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          precacheImage(
            const AssetImage(
              QadoraBrandMark.logoAsset,
              package: QadoraBrandMark.logoPackage,
            ),
            context,
          ),
        );
        unawaited(widget.viewModel.bootstrap());
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.viewModel.isLoggedIn) {
      unawaited(widget.viewModel.refreshAll(silent: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    return MaterialApp(
      title: 'قدورة — إدارة الفروع والمطعم',
      debugShowCheckedModeBanner: false,
      theme: RestaurantBrand.buildTheme(),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[
          vm,
          vm.serverConfig,
          vm.spooler,
        ]),
        builder: (context, _) {
          if (!vm.isLoggedIn) {
            return RestaurantAuthScreen(viewModel: vm);
          }
          return RestaurantMainShell(viewModel: vm);
        },
      ),
    );
  }
}

class RestaurantMainShell extends StatefulWidget {
  final RestaurantViewModel viewModel;

  const RestaurantMainShell({
    super.key,
    required this.viewModel,
  });

  @override
  State<RestaurantMainShell> createState() => _RestaurantMainShellState();
}

class _RestaurantMainShellState extends State<RestaurantMainShell> {
  bool _otpDialogOpen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _checkOtpPrompt();
  }

  void _checkOtpPrompt() {
    final vm = widget.viewModel;
    if (vm.requiresOtpPrompt && !_otpDialogOpen) {
      _otpDialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        vm.clearOtpRequirementFlag();
        await vm.requestOwnerVerificationOtp();
        if (!mounted) {
          _otpDialogOpen = false;
          return;
        }
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (ctx) => Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: IdentityVerificationCard(
              titleAr: 'توثيق هوية المالك للعمليات الحساسة',
              subtitleAr:
                  'يشترط السيرفر إدخال كود التحقق المكون من 6 أرقام قبل تعديل المنيو أو الفروع أو الأسعار',
              onVerifyCode: vm.verifyOwnerOtp,
              challenge: vm.lastOtpChallenge,
              onRequestChallenge: vm.requestOwnerVerificationOtp,
              onVerifiedSuccess: () {
                Future<void>.delayed(const Duration(milliseconds: 700), () {
                  if (ctx.mounted) Navigator.of(ctx).pop();
                });
              },
            ),
          ),
        );
        _otpDialogOpen = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    _checkOtpPrompt();
    final vm = widget.viewModel;
    final user = vm.currentUser;
    final isOwner = vm.isOwner;
    final activeBranch = vm.activeManageBranch;

    final tabs = isOwner
        ? <Widget>[
            OrdersKitchenTab(viewModel: vm),
            MenuAvailabilityTab(viewModel: vm),
            ProductCatalogManagerTab(viewModel: vm),
            PrinterSpoolTab(viewModel: vm),
            OwnerAdminTab(viewModel: vm),
          ]
        : <Widget>[
            OrdersKitchenTab(viewModel: vm),
            MenuAvailabilityTab(viewModel: vm),
            PrinterSpoolTab(viewModel: vm),
            OwnerAdminTab(viewModel: vm),
          ];

    final ownerTabIndex = isOwner ? 4 : 3;
    final safeIndex = vm.currentTabIndex.clamp(0, tabs.length - 1);
    final inOwnerDashboard = isOwner && safeIndex == ownerTabIndex;

    final todayLabel = P1Formatters.formatArabicMonthDate(
      DateTime.now().millisecondsSinceEpoch,
    );
    final headerTitle = inOwnerDashboard
        ? 'مطاعم قدورة • $todayLabel'
        : (activeBranch != null
            ? activeBranch.nameAr
            : 'قدورة — لم يتم تسجيل فرع بعد');

    return Scaffold(
      extendBody: true,
      backgroundColor: RestaurantBrand.surfaceBg,
      body: Column(
        children: [
          // Qadora Purple Operational Header matching Images 02 & 03
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: <Color>[
                  RestaurantBrand.royalPurple,
                  RestaurantBrand.deepPurple,
                ],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
            ),
            padding: EdgeInsets.fromLTRB(
              16,
              MediaQuery.of(context).padding.top + 10,
              16,
              14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const QadoraBrandMark(size: 42, lightOnDark: true),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: RestaurantBrand.gold,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              inOwnerDashboard
                                  ? 'لوحة المالك والإدارة — قدورة'
                                  : 'برنامج المطعم والفرع — قدورة',
                              style: const TextStyle(
                                color: RestaurantBrand.goldInk,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            headerTitle,
                            softWrap: true,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          if (user != null)
                            Text(
                              '${user.name} · ${user.role.labelAr}',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFFE2D7F3),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'تحديث',
                      onPressed: vm.isRefreshing
                          ? null
                          : () => vm.refreshAll(silent: false),
                      icon: vm.isRefreshing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: RestaurantBrand.gold,
                              ),
                            )
                          : const Icon(Icons.refresh_rounded, color: Colors.white),
                    ),
                    IconButton(
                      tooltip: 'سجل التشخيص',
                      onPressed: () => DiagnosticsViewerScreen.open(
                        context,
                        logger: vm.logger,
                        authGateway: vm.authGateway,
                        appTitleAr: 'قدورة — برنامج المطعم والإدارة',
                      ),
                      icon: const Icon(
                        Icons.fact_check_outlined,
                        color: Colors.white,
                      ),
                    ),
                    IconButton(
                      tooltip: 'تسجيل الخروج',
                      onPressed: vm.logout,
                      icon: const Icon(
                        Icons.logout_rounded,
                        color: RestaurantBrand.gold,
                      ),
                    ),
                  ],
                ),
                // Top Mode Switcher Pills between Branch Operations and Owner Dashboard (Images 02 & 03)
                if (isOwner) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _HeaderModePill(
                        key: const ValueKey<String>('mode_pill_branch_ops'),
                        label: 'تشغيل الفرع (كاشير / مطبخ)',
                        selected: safeIndex == 0,
                        onTap: () => vm.setTabIndex(0),
                      ),
                      const SizedBox(width: 8),
                      _HeaderModePill(
                        key: const ValueKey<String>('mode_pill_product_mgr'),
                        label: 'إدارة المنتجات',
                        selected: safeIndex == 2,
                        onTap: () => vm.setTabIndex(2),
                      ),
                      const SizedBox(width: 8),
                      _HeaderModePill(
                        key: const ValueKey<String>('mode_pill_owner_dash'),
                        label: 'لوحة المالك والفروع',
                        selected: safeIndex == ownerTabIndex,
                        onTap: () => vm.setTabIndex(ownerTabIndex),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          QadoraRealtimeBanner(
            stateName: vm.realtimeState.name,
            labelAr: vm.realtimeState.labelAr,
          ),
          Expanded(
            child: IndexedStack(
              index: safeIndex,
              children: tabs,
            ),
          ),
        ],
      ),
      bottomNavigationBar: FloatingPillNav(
        currentIndex: safeIndex,
        onTap: vm.setTabIndex,
        items: <FloatingPillNavItem>[
          FloatingPillNavItem(
            icon: Icons.soup_kitchen_outlined,
            activeIcon: Icons.soup_kitchen_rounded,
            label: 'تشغيل الفرع',
            badgeCount: vm.kitchenAlertBadgeCount,
          ),
          const FloatingPillNavItem(
            icon: Icons.tune_rounded,
            activeIcon: Icons.tune_rounded,
            label: 'إتاحة الفرع',
          ),
          if (isOwner)
            const FloatingPillNavItem(
              icon: Icons.restaurant_menu_outlined,
              activeIcon: Icons.restaurant_menu_rounded,
              label: 'المنتجات',
            ),
          FloatingPillNavItem(
            icon: Icons.print_outlined,
            activeIcon: Icons.print_rounded,
            label: 'الطابعة',
            badgeCount: vm.latestFailedPrintJob != null ? 1 : 0,
          ),
          FloatingPillNavItem(
            icon: Icons.analytics_outlined,
            activeIcon: Icons.analytics_rounded,
            label: isOwner ? 'لوحة المالك' : 'حساب الفرع',
            badgeCount: vm.ownerAlertBadgeCount,
          ),
        ],
      ),
    );
  }
}

class _HeaderModePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _HeaderModePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Flexible(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? RestaurantBrand.gold
                : Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected ? RestaurantBrand.goldInk : Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
    );
  }
}
