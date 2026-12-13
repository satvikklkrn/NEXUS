import 'package:flutter/material.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';
import 'account_screen.dart';
import 'billing_screen.dart';
import 'collection_screen.dart';
import 'customers_screen.dart';
import 'dashboard_screen.dart';
import 'help_support_screen.dart';
import 'inventory_screen.dart';
import 'multi_device_screen.dart';
import 'payments_screen.dart';
import 'profile_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';
import 'sync_center_screen.dart';
import 'transaction_history_screen.dart';

enum MainSection {
  ledger,
  collection,
  account,
  multiDevice,
  profile,
  helpSupport,
  settings,
}

enum LedgerSubView {
  dashboard,
  customers,
  billing,
  inventory,
  payments,
  reports,
  history,
  syncCenter,
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.workspace});

  final WorkspaceController workspace;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  MainSection _section = MainSection.ledger;
  LedgerSubView _ledgerSub = LedgerSubView.dashboard;
  bool _sidebarCollapsed = false;
  String? _focusedCustomerId;
  String _historyQuery = '';

  void _selectLedger(
    LedgerSubView sub, {
    String? customerId,
    String? historyQuery,
  }) {
    setState(() {
      _section = MainSection.ledger;
      _ledgerSub = sub;
      if (customerId != null) {
        _focusedCustomerId = customerId;
      }
      if (historyQuery != null) {
        _historyQuery = historyQuery;
      } else if (sub != LedgerSubView.history) {
        _historyQuery = '';
      }
    });
  }

  void _selectSection(MainSection sec) {
    setState(() => _section = sec);
  }

  String _currentTitle(AppStrings strings) {
    return switch (_section) {
      MainSection.ledger => switch (_ledgerSub) {
          LedgerSubView.dashboard => strings.t('dashboard'),
          LedgerSubView.customers => strings.t('customers'),
          LedgerSubView.billing => strings.t('billing'),
          LedgerSubView.inventory => strings.t('inventory'),
          LedgerSubView.payments => strings.t('payments'),
          LedgerSubView.reports => strings.t('reports'),
          LedgerSubView.history => strings.t('history'),
          LedgerSubView.syncCenter => strings.t('sync_center'),
        },
      MainSection.collection => strings.t('collection'),
      MainSection.account => strings.t('account'),
      MainSection.multiDevice => strings.t('multi_device'),
      MainSection.profile => strings.t('profile'),
      MainSection.helpSupport => strings.t('help_support'),
      MainSection.settings => strings.t('settings'),
    };
  }

  Widget _buildLedgerTopBar(AppStrings strings, int syncBadgeCount) {
    final isSimple = widget.workspace.isSimpleMode;
    final items = <(LedgerSubView, IconData, String)>[
      if (isSimple) ...[
        (LedgerSubView.dashboard, Icons.home_outlined, strings.t('home')),
        (LedgerSubView.billing, Icons.point_of_sale_outlined, strings.t('new_bill')),
        (LedgerSubView.payments, Icons.currency_rupee_rounded, strings.t('collect_money')),
        (LedgerSubView.customers, Icons.people_outline_rounded, strings.t('customers_simple')),
        (LedgerSubView.inventory, Icons.inventory_2_outlined, strings.t('my_stock')),
      ] else ...[
        (LedgerSubView.dashboard, Icons.dashboard_outlined, strings.t('dashboard')),
        (LedgerSubView.customers, Icons.people_outline_rounded, strings.t('customers')),
        (LedgerSubView.billing, Icons.point_of_sale_outlined, strings.t('billing')),
        (LedgerSubView.inventory, Icons.inventory_2_outlined, strings.t('inventory')),
        (LedgerSubView.payments, Icons.payments_outlined, strings.t('payments')),
        (LedgerSubView.reports, Icons.bar_chart_outlined, strings.t('reports')),
        (LedgerSubView.history, Icons.receipt_long_outlined, strings.t('history')),
        (LedgerSubView.syncCenter, Icons.cloud_sync_outlined, strings.t('sync_center')),
      ],
    ];

    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.surface,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              ChoiceChip(
                avatar: Icon(
                  items[i].$2,
                  size: 16,
                  color: _ledgerSub == items[i].$1
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(items[i].$3),
                    if (items[i].$1 == LedgerSubView.syncCenter &&
                        syncBadgeCount > 0) ...[
                      const SizedBox(width: 6),
                      Badge(label: Text('$syncBadgeCount')),
                    ],
                  ],
                ),
                selected: _ledgerSub == items[i].$1,
                onSelected: (_) => _selectLedger(items[i].$1),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildActiveScreen(bool isDesktop) {
    final strings = AppStrings(widget.workspace.settings.languageCode);
    final syncBadgeCount = widget.workspace.outboxPendingCount +
        widget.workspace.outboxFailedCount +
        widget.workspace.unresolvedConflictCount;

    switch (_section) {
      case MainSection.ledger:
        final content = switch (_ledgerSub) {
          LedgerSubView.dashboard => DashboardScreen(
              workspace: widget.workspace,
              isDesktop: isDesktop,
              onNewSale: () => _selectLedger(LedgerSubView.billing),
              onAddCustomer: () => _selectLedger(LedgerSubView.customers),
              onCollectPayment: () => _selectLedger(LedgerSubView.payments),
              onAddProduct: () => _selectLedger(LedgerSubView.inventory),
              onOpenSync: () => _selectLedger(LedgerSubView.syncCenter),
              onOpenInventory: () => _selectLedger(LedgerSubView.inventory),
              onOpenCustomers: () => _selectLedger(LedgerSubView.customers),
              onOpenHistory: () => _selectLedger(LedgerSubView.history),
            ),
          LedgerSubView.customers => CustomersScreen(
              workspace: widget.workspace,
              isDesktop: isDesktop,
              initialCustomerId: _focusedCustomerId,
              onCreateBillFor: (c) =>
                  _selectLedger(LedgerSubView.billing, customerId: c.id),
              onCollectPaymentFor: (c) =>
                  _selectLedger(LedgerSubView.payments, customerId: c.id),
            ),
          LedgerSubView.billing => BillingScreen(
              workspace: widget.workspace,
              isDesktop: isDesktop,
              initialCustomerId: _focusedCustomerId,
              onGoToCustomers: () => _selectLedger(LedgerSubView.customers),
              onGoToInventory: () => _selectLedger(LedgerSubView.inventory),
            ),
          LedgerSubView.inventory => InventoryScreen(
              workspace: widget.workspace,
              isDesktop: isDesktop,
            ),
          LedgerSubView.payments => PaymentsScreen(
              workspace: widget.workspace,
              isDesktop: isDesktop,
              initialCustomerId: _focusedCustomerId,
              onGoToCustomers: () => _selectLedger(LedgerSubView.customers),
            ),
          LedgerSubView.reports => ReportsScreen(
              workspace: widget.workspace,
              isDesktop: isDesktop,
            ),
          LedgerSubView.history => TransactionHistoryScreen(
              workspace: widget.workspace,
              isDesktop: isDesktop,
              initialQuery: _historyQuery,
            ),
          LedgerSubView.syncCenter => SyncCenterScreen(
              workspace: widget.workspace,
              isDesktop: isDesktop,
            ),
        };
        return Column(
          children: [
            _buildLedgerTopBar(strings, syncBadgeCount),
            const Divider(height: 1),
            Expanded(child: content),
          ],
        );
      case MainSection.collection:
        return CollectionScreen(
          workspace: widget.workspace,
          isDesktop: isDesktop,
          onOpenLedger: (c) =>
              _selectLedger(LedgerSubView.customers, customerId: c.id),
          onRecordPayment: (c) =>
              _selectLedger(LedgerSubView.payments, customerId: c.id),
          onViewHistory: (c) =>
              _selectLedger(LedgerSubView.history, historyQuery: c.name),
          onQuickRecordPayment: () => _selectLedger(LedgerSubView.payments),
        );
      case MainSection.account:
        return AccountScreen(
          workspace: widget.workspace,
          isDesktop: isDesktop,
        );
      case MainSection.multiDevice:
        return MultiDeviceScreen(
          workspace: widget.workspace,
          isDesktop: isDesktop,
        );
      case MainSection.profile:
        return ProfileScreen(
          workspace: widget.workspace,
          isDesktop: isDesktop,
        );
      case MainSection.helpSupport:
        return HelpSupportScreen(isDesktop: isDesktop);
      case MainSection.settings:
        return SettingsScreen(
          workspace: widget.workspace,
          isDesktop: isDesktop,
        );
    }
  }

  Widget _buildSidebarContent({
    required AppStrings strings,
    required bool collapsed,
    required bool inDrawer,
  }) {
    final syncBadgeCount = widget.workspace.outboxPendingCount +
        widget.workspace.outboxFailedCount +
        widget.workspace.unresolvedConflictCount;

    void closeDrawerIfNeeded() {
      if (inDrawer) Navigator.of(context).pop();
    }

    Widget sectionTile({
      required IconData icon,
      required String label,
      required bool selected,
      required VoidCallback onTap,
      Widget? trailing,
    }) {
      if (collapsed) {
        return Tooltip(
          message: label,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: selected
                    ? Theme.of(context).colorScheme.primary
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Icon(
                  icon,
                  color: selected
                      ? Theme.of(context).colorScheme.onPrimary
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: ListTile(
          dense: true,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          selected: selected,
          selectedTileColor: Theme.of(context).colorScheme.primary,
          leading: Icon(
            icon,
            size: 20,
            color: selected
                ? Theme.of(context).colorScheme.onPrimary
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          title: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              fontSize: 13.5,
              color: selected
                  ? Theme.of(context).colorScheme.onPrimary
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          trailing: trailing,
          onTap: onTap,
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Row(
            children: [
              Expanded(
                child: VyaPoraLogo(size: 34, showText: !collapsed),
              ),
              if (!inDrawer)
                IconButton(
                  tooltip: collapsed
                      ? strings.t('expand_sidebar')
                      : strings.t('collapse_sidebar'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      setState(() => _sidebarCollapsed = !_sidebarCollapsed),
                  icon: Icon(
                    collapsed ? Icons.chevron_right : Icons.chevron_left,
                    size: 20,
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            children: [
              // 1. Ledger
              sectionTile(
                icon: Icons.menu_book_rounded,
                label: strings.t('ledger'),
                selected: _section == MainSection.ledger,
                trailing: !collapsed && syncBadgeCount > 0
                    ? Badge(label: Text('$syncBadgeCount'))
                    : null,
                onTap: () {
                  _selectSection(MainSection.ledger);
                  closeDrawerIfNeeded();
                },
              ),

              // 2. Collection
              sectionTile(
                icon: Icons.account_balance_wallet_outlined,
                label: strings.t('collection'),
                selected: _section == MainSection.collection,
                onTap: () {
                  _selectSection(MainSection.collection);
                  closeDrawerIfNeeded();
                },
              ),

              // 3. Account
              sectionTile(
                icon: Icons.account_box_outlined,
                label: strings.t('account'),
                selected: _section == MainSection.account,
                onTap: () {
                  _selectSection(MainSection.account);
                  closeDrawerIfNeeded();
                },
              ),

              // 4. Multi Device
              sectionTile(
                icon: Icons.devices_rounded,
                label: strings.t('multi_device'),
                selected: _section == MainSection.multiDevice,
                onTap: () {
                  _selectSection(MainSection.multiDevice);
                  closeDrawerIfNeeded();
                },
              ),

              // 5. Profile
              sectionTile(
                icon: Icons.badge_outlined,
                label: strings.t('profile'),
                selected: _section == MainSection.profile,
                onTap: () {
                  _selectSection(MainSection.profile);
                  closeDrawerIfNeeded();
                },
              ),

              // 6. Help & Support
              sectionTile(
                icon: Icons.help_outline_rounded,
                label: strings.t('help_support'),
                selected: _section == MainSection.helpSupport,
                onTap: () {
                  _selectSection(MainSection.helpSupport);
                  closeDrawerIfNeeded();
                },
              ),

              // 7. Settings
              sectionTile(
                icon: Icons.settings_outlined,
                label: strings.t('settings'),
                selected: _section == MainSection.settings,
                onTap: () {
                  _selectSection(MainSection.settings);
                  closeDrawerIfNeeded();
                },
              ),
            ],
          ),
        ),
        if (!collapsed)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.workspace.settings.businessName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.workspace.isSimpleMode
                        ? strings.t('simple_mode')
                        : strings.t('advanced_mode'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.secondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.workspace,
      builder: (context, _) {
        final ctrl = widget.workspace.merchantController;
        final strings = AppStrings(widget.workspace.settings.languageCode);
        final pendingCount = widget.workspace.outboxPendingCount +
            widget.workspace.outboxFailedCount;
        final conflictCount = widget.workspace.unresolvedConflictCount;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 840;

            final screenBody = !widget.workspace.initialized && !ctrl.initialized
                ? const Center(child: CircularProgressIndicator())
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: KeyedSubtree(
                      key: ValueKey('$_section-$_ledgerSub'),
                      child: _buildActiveScreen(isDesktop),
                    ),
                  );

            final mobileNavIndex = switch (_section) {
              MainSection.ledger => 0,
              MainSection.collection => 1,
              MainSection.account => 2,
              MainSection.profile => 3,
              _ => 4,
            };

            return AppStringsScope(
              strings: strings,
              child: Scaffold(
              key: _scaffoldKey,
              drawer: isDesktop
                  ? null
                  : Drawer(
                      child: SafeArea(
                        child: _buildSidebarContent(
                          strings: strings,
                          collapsed: false,
                          inDrawer: true,
                        ),
                      ),
                    ),
              appBar: AppBar(
                toolbarHeight: 64,
                leading: isDesktop
                    ? null
                    : IconButton(
                        tooltip: 'Open Navigation',
                        icon: const Icon(Icons.menu_rounded),
                        onPressed: () =>
                            _scaffoldKey.currentState?.openDrawer(),
                      ),
                title: isDesktop
                    ? Text(
                        _currentTitle(strings),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 20,
                        ),
                      )
                    : const VyaPoraLogo(size: 32),
                actions: [
                  if (widget.workspace.isDemoMode)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Chip(
                        label: Text(
                          strings.t('demo_badge'),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: VyaPoraTheme.warningAmber,
                          ),
                        ),
                        backgroundColor:
                            VyaPoraTheme.warningAmber.withValues(alpha: 0.12),
                        side: BorderSide(
                          color:
                              VyaPoraTheme.warningAmber.withValues(alpha: 0.35),
                        ),
                      ),
                    ),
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
                    tooltip: strings.t('sync_now'),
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
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: _sidebarCollapsed ? 76 : 244,
                          child: Material(
                            color: Theme.of(context).cardTheme.color,
                            child: _buildSidebarContent(
                              strings: strings,
                              collapsed: _sidebarCollapsed,
                              inDrawer: false,
                            ),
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
                        switch (idx) {
                          case 0:
                            _selectSection(MainSection.ledger);
                            break;
                          case 1:
                            _selectSection(MainSection.collection);
                            break;
                          case 2:
                            _selectSection(MainSection.account);
                            break;
                          case 3:
                            _selectSection(MainSection.profile);
                            break;
                          case 4:
                            _scaffoldKey.currentState?.openDrawer();
                            break;
                        }
                      },
                      destinations: [
                        NavigationDestination(
                          icon: const Icon(Icons.menu_book_outlined),
                          selectedIcon: const Icon(Icons.menu_book_rounded),
                          label: strings.t('ledger'),
                        ),
                        NavigationDestination(
                          icon: const Icon(Icons.account_balance_wallet_outlined),
                          selectedIcon:
                              const Icon(Icons.account_balance_wallet_rounded),
                          label: strings.t('collection'),
                        ),
                        NavigationDestination(
                          icon: const Icon(Icons.account_box_outlined),
                          selectedIcon: const Icon(Icons.account_box_rounded),
                          label: strings.t('account'),
                        ),
                        NavigationDestination(
                          icon: const Icon(Icons.badge_outlined),
                          selectedIcon: const Icon(Icons.badge_rounded),
                          label: strings.t('profile'),
                        ),
                        NavigationDestination(
                          icon: const Icon(Icons.menu_rounded),
                          label: strings.t('menu'),
                        ),
                      ],
                    ),
              ),
            );
          },
        );
      },
    );
  }
}
