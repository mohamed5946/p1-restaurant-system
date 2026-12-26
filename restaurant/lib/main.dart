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
    clientAppName: 'p1_restaurant',
  );

  final authGateway = RemoteAuthGateway(httpClient);
  final branchGateway = RemoteBranchGateway(httpClient);
  final ownerGateway = RemoteOwnerAdminGateway(httpClient);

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

class _RestaurantAppState extends State<RestaurantApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(widget.viewModel.bootstrap());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    return MaterialApp(
      title: 'إدارة الفرع والمطعم — جولدن جريل',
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

class RestaurantMainShell extends StatelessWidget {
  final RestaurantViewModel viewModel;

  const RestaurantMainShell({
    super.key,
    required this.viewModel,
  });

  @override
  Widget build(BuildContext context) {
    final vm = viewModel;
    final user = vm.currentUser;
    final branchTitle = vm.isOwner
        ? 'وضع المالك (Admin · كل الفروع)'
        : (vm.activeManageBranch?.nameAr ?? 'إدارة الفرع');

    final tabs = <Widget>[
      OrdersKitchenTab(viewModel: vm),
      MenuAvailabilityTab(viewModel: vm),
      PrinterSpoolTab(viewModel: vm),
      OwnerAdminTab(viewModel: vm),
    ];

    return Scaffold(
      extendBody: true,
      backgroundColor: RestaurantBrand.surfaceBg,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              branchTitle,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900),
            ),
            if (user != null)
              Text(
                '${user.name} · ${user.role.labelAr}',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: RestaurantBrand.mutedInk,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: vm.isRefreshing ? null : () => vm.refreshAll(silent: false),
            icon: vm.isRefreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'رابط السيرفر السحابي (Cloudflare)',
            onPressed: () => ServerConnectionSheet.show(
              context,
              config: vm.serverConfig,
              authGateway: vm.authGateway,
              logger: vm.logger,
              appTitleAr: 'برنامج المطعم والإدارة',
            ),
            icon: const Icon(Icons.cloud_done_outlined),
          ),
          IconButton(
            tooltip: 'سجل التشخيص',
            onPressed: () => DiagnosticsViewerScreen.open(
              context,
              logger: vm.logger,
              appTitleAr: 'برنامج المطعم والإدارة',
            ),
            icon: const Icon(Icons.bug_report_outlined),
          ),
          IconButton(
            tooltip: 'تسجيل الخروج',
            onPressed: vm.logout,
            icon: const Icon(Icons.logout_rounded, color: RestaurantBrand.crimson),
          ),
        ],
      ),
      body: IndexedStack(
        index: vm.currentTabIndex,
        children: tabs,
      ),
      bottomNavigationBar: FloatingPillNav(
        currentIndex: vm.currentTabIndex,
        onTap: vm.setTabIndex,
        activeColor: RestaurantBrand.forest,
        badgeColor: RestaurantBrand.lime,
        badgeTextColor: RestaurantBrand.deepOlive,
        items: <FloatingPillNavItem>[
          FloatingPillNavItem(
            icon: Icons.soup_kitchen_outlined,
            activeIcon: Icons.soup_kitchen_rounded,
            label: 'المطبخ والطلبات',
            badgeCount: vm.unacceptedOrders.length,
          ),
          const FloatingPillNavItem(
            icon: Icons.restaurant_menu_outlined,
            activeIcon: Icons.restaurant_menu_rounded,
            label: 'إتاحة المنيو',
          ),
          FloatingPillNavItem(
            icon: Icons.print_outlined,
            activeIcon: Icons.print_rounded,
            label: 'الطابعة والفرع',
            badgeCount: vm.spooler.jobs.length,
          ),
          FloatingPillNavItem(
            icon: Icons.analytics_outlined,
            activeIcon: Icons.analytics_rounded,
            label: vm.isOwner ? 'لوحة المالك' : 'حساب الفرع',
            badgeCount: vm.ownerAlertBadgeCount,
          ),
        ],
      ),
    );
  }
}
