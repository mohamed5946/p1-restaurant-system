import 'dart:async';
import 'package:flutter/material.dart';
import 'package:p1_shared/p1_shared.dart';
import 'services/courier_location_service.dart';
import 'theme/courier_palette.dart';
import 'view_models/courier_view_model.dart';
import 'views/active_delivery_tab.dart';
import 'views/cash_settlement_tab.dart';
import 'views/courier_auth_screen.dart';
import 'views/courier_profile_tab.dart';
import 'views/ready_orders_tab.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final logger = DiagnosticsLogger();
  final config = ServerConfigController(
    storagePrefix: 'p1_courier',
    logger: logger,
  );
  await config.load();

  final httpClient = P1HttpClient(
    config: config,
    logger: logger,
    clientAppName: 'p1_courier',
  );
  final authGateway = RemoteAuthGateway(httpClient);
  final courierGateway = RemoteCourierGateway(httpClient);
  final eventsGateway = RemoteRealtimeEventsGateway(httpClient);

  final viewModel = CourierViewModel(
    config: config,
    authGateway: authGateway,
    courierGateway: courierGateway,
    eventsGateway: eventsGateway,
    logger: logger,
    locationProvider: const GeolocatorCourierLocationProvider(),
    autoPollInterval: const Duration(seconds: 12),
  );

  runApp(CourierApp(viewModel: viewModel));
}

class CourierApp extends StatelessWidget {
  final CourierViewModel viewModel;

  const CourierApp({
    super.key,
    required this.viewModel,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'كابتن الدليفري — قدورة',
      debugShowCheckedModeBanner: false,
      theme: CourierPalette.buildTheme(),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[
          viewModel,
          viewModel.config,
        ]),
        builder: (context, _) {
          if (!viewModel.isLoggedIn) {
            return CourierAuthScreen(viewModel: viewModel);
          }
          return CourierHomeShell(viewModel: viewModel);
        },
      ),
    );
  }
}

class CourierHomeShell extends StatefulWidget {
  final CourierViewModel viewModel;

  const CourierHomeShell({
    super.key,
    required this.viewModel,
  });

  @override
  State<CourierHomeShell> createState() => _CourierHomeShellState();
}

class _CourierHomeShellState extends State<CourierHomeShell> {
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
        unawaited(widget.viewModel.ensureWorkspaceLoaded());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final tabIndex = vm.currentTabIndex;
    final unsettledCount = vm.cashSummary?.unsettledOrdersCount ?? 0;

    final pages = <Widget>[
      ReadyOrdersTab(viewModel: vm),
      ActiveDeliveryTab(viewModel: vm),
      CashSettlementTab(viewModel: vm),
      CourierProfileTab(viewModel: vm),
    ];

    return Scaffold(
      extendBody: true,
      backgroundColor: CourierPalette.canvasBg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            QadoraRealtimeBanner(
              stateName: vm.realtimeState.name,
              labelAr: vm.realtimeState.labelAr,
            ),
            Expanded(
              child: IndexedStack(
                index: tabIndex,
                children: pages,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: FloatingPillNav(
        currentIndex: tabIndex,
        onTap: vm.setTab,
        badgeColor: CourierPalette.gold,
        badgeTextColor: CourierPalette.goldInk,
        items: <FloatingPillNavItem>[
          FloatingPillNavItem(
            icon: Icons.inventory_2_outlined,
            activeIcon: Icons.inventory_2_rounded,
            label: 'طلبات جاهزة',
            badgeCount: vm.readyOrders.length,
          ),
          FloatingPillNavItem(
            icon: Icons.two_wheeler_outlined,
            activeIcon: Icons.two_wheeler_rounded,
            label: 'التوصيلة الحالية',
            badgeCount: vm.hasActiveOrder ? 1 : 0,
          ),
          FloatingPillNavItem(
            icon: Icons.account_balance_wallet_outlined,
            activeIcon: Icons.account_balance_wallet_rounded,
            label: 'تسوية النقدية',
            badgeCount: unsettledCount,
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
