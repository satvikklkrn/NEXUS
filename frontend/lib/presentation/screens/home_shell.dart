import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';
import 'billing_screen.dart';
import 'customers_screen.dart';
import 'dashboard_screen.dart';
import 'inventory_screen.dart';
import 'payments_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';
import 'sync_center_screen.dart';
import 'transaction_history_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.workspace});

  final WorkspaceController workspace;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  static const _destinations = [
    _NavItem(
      label: 'Dashboard',
      icon: Icons.dashboard_outlined,
      selectedIcon: Icons.dashboard_rounded,
    ),
    _NavItem(
      label: 'Billing',
      icon: Icons.point_of_sale_outlined,
      selectedIcon: Icons.point_of_sale_rounded,
    ),
    _NavItem(
      label: 'Customers',
      icon: Icons.people_outline_rounded,
      selectedIcon: Icons.people_rounded,
    ),
    _NavItem(
      label: 'Inventory',
      icon: Icons.inventory_2_outlined,
      selectedIcon: Icons.inventory_2_rounded,
    ),
    _NavItem(
      label: 'Payments',
      icon: Icons.payments_outlined,
      selectedIcon: Icons.payments_rounded,
    ),
    _NavItem(
      label: 'Reports',
      icon: Icons.bar_chart_outlined,
      selectedIcon: Icons.bar_chart_rounded,
    ),
    _NavItem(
      label: 'History',
      icon: Icons.receipt_long_outlined,
      selectedIcon: Icons.receipt_long_rounded,
    ),
    _NavItem(
      label: 'Sync',
      icon: Icons.cloud_sync_outlined,
      selectedIcon: Icons.cloud_sync_rounded,
    ),
    _NavItem(
      label: 'Settings',
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings_rounded,
    ),
  ];

  void _navigateTo(int index) {
    setState(() => _selectedIndex = index);
  }

  void _openMoreSheet() {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'More Modules',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
            for (final idx in [4, 5, 6, 7, 8])
              ListTile(
                leading: Icon(
                  _selectedIndex == idx
                      ? _destinations[idx].selectedIcon
                      : _destinations[idx].icon,
                  color: _selectedIndex == idx
                      ? VyaPoraTheme.primaryNavy
                      : VyaPoraTheme.textMuted,
                ),
                title: Text(
                  _destinations[idx].label,
                  style: TextStyle(
                    fontWeight: _selectedIndex == idx
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _navigateTo(idx);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.workspace,
      builder: (context, _) {
        final ctrl = widget.workspace.merchantController;
        final pendingCount = widget.workspace.outboxPendingCount +
            widget.workspace.outboxFailedCount;
        final conflictCount = widget.workspace.unresolvedConflictCount;
        final syncBadgeCount = pendingCount + conflictCount;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 840;

            final screenBody = !widget.workspace.initialized && !ctrl.initialized
                ? const Center(child: CircularProgressIndicator())
                : IndexedStack(
                    index: _selectedIndex,
                    children: [
                      DashboardScreen(
                        workspace: widget.workspace,
                        isDesktop: isDesktop,
                        onNewSale: () => _navigateTo(1),
                        onAddCustomer: () => _navigateTo(2),
                        onCollectPayment: () => _navigateTo(4),
                        onAddProduct: () => _navigateTo(3),
                        onOpenSync: () => _navigateTo(7),
                        onOpenInventory: () => _navigateTo(3),
                        onOpenCustomers: () => _navigateTo(2),
                        onOpenHistory: () => _navigateTo(6),
                      ),
                      BillingScreen(
                        workspace: widget.workspace,
                        isDesktop: isDesktop,
                      ),
                      CustomersScreen(
                        workspace: widget.workspace,
                        isDesktop: isDesktop,
                      ),
                      InventoryScreen(
                        workspace: widget.workspace,
                        isDesktop: isDesktop,
                      ),
                      PaymentsScreen(
                        workspace: widget.workspace,
                        isDesktop: isDesktop,
                      ),
                      ReportsScreen(
                        workspace: widget.workspace,
                        isDesktop: isDesktop,
                      ),
                      TransactionHistoryScreen(
                        workspace: widget.workspace,
                        isDesktop: isDesktop,
                      ),
                      SyncCenterScreen(
                        workspace: widget.workspace,
                        isDesktop: isDesktop,
                      ),
                      SettingsScreen(
                        workspace: widget.workspace,
                        isDesktop: isDesktop,
                      ),
                    ],
                  );

            final mobileNavIndex = _selectedIndex <= 3 ? _selectedIndex : 4;

            return Scaffold(
              appBar: AppBar(
                toolbarHeight: 64,
                title: isDesktop
                    ? Text(
                        _destinations[_selectedIndex].label,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 20,
                        ),
                      )
                    : const VyaPoraLogo(size: 34),
                actions: [
                  if (isDesktop || constraints.maxWidth >= 420)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: SyncStatusBadge(
                        isOnline: widget.workspace.isNetworkAvailable &&
                            widget.workspace.isServerAvailable,
                        isSyncing: widget.workspace.isSyncing,
                        pendingCount: pendingCount,
                        conflictCount: conflictCount,
                      ),
                    ),
                  IconButton(
                    tooltip: 'Sync Now',
                    onPressed: widget.workspace.isSyncing
                        ? null
                        : widget.workspace.syncNow,
                    icon: const Icon(Icons.sync_rounded),
                  ),
                  const SizedBox(width: 8),
                ],
                bottom: const PreferredSize(
                  preferredSize: Size.fromHeight(1),
                  child: Divider(height: 1),
                ),
              ),
              body: isDesktop
                  ? Row(
                      children: [
                        Container(
                          width: constraints.maxWidth >= 1120 ? 228 : 84,
                          color: VyaPoraTheme.cardWhite,
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 16,
                                ),
                                child: VyaPoraLogo(
                                  size: 36,
                                  showText: constraints.maxWidth >= 1120,
                                ),
                              ),
                              const Divider(height: 1),
                              Expanded(
                                child: NavigationRail(
                                  selectedIndex: _selectedIndex,
                                  extended: constraints.maxWidth >= 1120,
                                  onDestinationSelected: _navigateTo,
                                  destinations: List.generate(
                                    _destinations.length,
                                    (idx) {
                                      final item = _destinations[idx];
                                      final isSyncTab = idx == 7;
                                      return NavigationRailDestination(
                                        icon: isSyncTab
                                            ? Badge(
                                                isLabelVisible:
                                                    syncBadgeCount > 0,
                                                label: Text('$syncBadgeCount'),
                                                child: Icon(item.icon),
                                              )
                                            : Icon(item.icon),
                                        selectedIcon: Icon(item.selectedIcon),
                                        label: Text(item.label),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(child: screenBody),
                      ],
                    )
                  : screenBody,
              bottomNavigationBar: isDesktop
                  ? null
                  : NavigationBar(
                      selectedIndex: mobileNavIndex,
                      onDestinationSelected: (idx) {
                        if (idx == 4) {
                          _openMoreSheet();
                        } else {
                          _navigateTo(idx);
                        }
                      },
                      destinations: [
                        const NavigationDestination(
                          icon: Icon(Icons.dashboard_outlined),
                          selectedIcon: Icon(Icons.dashboard_rounded),
                          label: 'Dashboard',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.point_of_sale_outlined),
                          selectedIcon: Icon(Icons.point_of_sale_rounded),
                          label: 'Billing',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.people_outline_rounded),
                          selectedIcon: Icon(Icons.people_rounded),
                          label: 'Customers',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.inventory_2_outlined),
                          selectedIcon: Icon(Icons.inventory_2_rounded),
                          label: 'Inventory',
                        ),
                        NavigationDestination(
                          icon: Badge(
                            isLabelVisible: syncBadgeCount > 0,
                            label: Text('$syncBadgeCount'),
                            child: const Icon(Icons.grid_view_rounded),
                          ),
                          label: 'More',
                        ),
                      ],
                    ),
            );
          },
        );
      },
    );
  }
}

class _NavItem {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
