import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:p1_shared/p1_shared.dart';

import 'theme/foodie_colors.dart';
import 'view_models/customer_view_model.dart';
import 'views/cart_checkout_page.dart';
import 'views/customer_auth_screen.dart';
import 'views/home_tab.dart';
import 'views/offers_tab.dart';
import 'views/orders_tab.dart';
import 'views/profile_tab.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
  );

  final logger = DiagnosticsLogger();
  final config = ServerConfigController(
    storagePrefix: 'p1_customer',
    logger: logger,
  );
  await config.load();

  final httpClient = P1HttpClient(
    config: config,
    logger: logger,
    clientAppName: 'p1_customer',
  );
  final authGateway = RemoteAuthGateway(httpClient);
  final customerGateway = RemoteCustomerGateway(httpClient);
  final eventsGateway = RemoteRealtimeEventsGateway(httpClient);

  final viewModel = CustomerViewModel(
    config: config,
    authGateway: authGateway,
    customerGateway: customerGateway,
    eventsGateway: eventsGateway,
    logger: logger,
  );

  runApp(CustomerFoodieApp(viewModel: viewModel));
}

class CustomerFoodieApp extends StatefulWidget {
  final CustomerViewModel viewModel;

  const CustomerFoodieApp({
    super.key,
    required this.viewModel,
  });

  @override
  State<CustomerFoodieApp> createState() => _CustomerFoodieAppState();
}

class _CustomerFoodieAppState extends State<CustomerFoodieApp> {
  @override
  void initState() {
    super.initState();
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
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    return CustomerViewModelScope(
      viewModel: vm,
      child: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[vm, vm.config]),
        builder: (context, _) {
          return MaterialApp(
            title: 'قدورة — طلبات التوصيل',
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              useMaterial3: true,
              scaffoldBackgroundColor: FoodieColors.bg,
              colorScheme: ColorScheme.fromSeed(
                seedColor: FoodieColors.royalPurple,
                primary: FoodieColors.royalPurple,
                secondary: FoodieColors.gold,
              ),
            ),
            builder: (context, child) {
              return Directionality(
                textDirection: TextDirection.rtl,
                child: child ?? const SizedBox.shrink(),
              );
            },
            home: !vm.bootstrapped
                ? const Scaffold(
                    backgroundColor: FoodieColors.deepPurple,
                    body: Center(
                      child: CircularProgressIndicator(color: FoodieColors.gold),
                    ),
                  )
                : (vm.isLoggedIn
                    ? const CustomerMainShell()
                    : const CustomerAuthScreen()),
          );
        },
      ),
    );
  }
}

class CustomerMainShell extends StatefulWidget {
  const CustomerMainShell({super.key});

  @override
  State<CustomerMainShell> createState() => _CustomerMainShellState();
}

class _CustomerMainShellState extends State<CustomerMainShell> {
  int _tabIndex = 0;

  void _switchTab(int index) {
    if (_tabIndex == index) return;
    setState(() => _tabIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final vm = CustomerViewModelScope.of(context);

    final pages = <Widget>[
      HomeTab(
        onOpenOffersTab: () => _switchTab(3),
        onOpenOrdersTab: () => _switchTab(1),
        onOpenCartTab: () => _switchTab(2),
      ),
      OrdersTab(onBrowseMenu: () => _switchTab(0)),
      CartCheckoutPage(
        isEmbeddedTab: true,
        onBrowseMenu: () => _switchTab(0),
        onOpenOrdersTab: () => _switchTab(1),
      ),
      OffersTab(onBrowseMenu: () => _switchTab(0)),
      const ProfileTab(),
    ];

    return Scaffold(
      extendBody: true,
      backgroundColor: FoodieColors.bg,
      body: Column(
        children: [
          QadoraRealtimeBanner(
            stateName: vm.realtimeState.name,
            labelAr: vm.realtimeState.labelAr,
          ),
          Expanded(
            child: IndexedStack(
              index: _tabIndex,
              children: pages,
            ),
          ),
        ],
      ),
      bottomNavigationBar: FloatingPillNav(
        currentIndex: _tabIndex,
        onTap: _switchTab,
        badgeColor: FoodieColors.gold,
        badgeTextColor: FoodieColors.goldInk,
        items: <FloatingPillNavItem>[
          const FloatingPillNavItem(
            icon: Icons.home_outlined,
            activeIcon: Icons.home_rounded,
            label: 'الرئيسية',
          ),
          FloatingPillNavItem(
            icon: Icons.receipt_long_outlined,
            activeIcon: Icons.receipt_long_rounded,
            label: 'طلباتي',
            badgeCount: vm.activeOrdersCount,
          ),
          FloatingPillNavItem(
            icon: Icons.shopping_bag_outlined,
            activeIcon: Icons.shopping_bag_rounded,
            label: 'السلة',
            badgeCount: vm.totalCartQty,
          ),
          const FloatingPillNavItem(
            icon: Icons.local_offer_outlined,
            activeIcon: Icons.local_offer_rounded,
            label: 'العروض',
          ),
          const FloatingPillNavItem(
            icon: Icons.person_outline_rounded,
            activeIcon: Icons.person_rounded,
            label: 'حسابي',
          ),
        ],
      ),
    );
  }
}
