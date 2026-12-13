import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../domain/models/merchant_transaction.dart';
import '../state/workspace_controller.dart';
import '../widgets/cashflow_chart.dart';
import '../widgets/fintech_widgets.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
    required this.onNewSale,
    required this.onAddCustomer,
    required this.onCollectPayment,
    required this.onAddProduct,
    required this.onOpenSync,
    required this.onOpenInventory,
    required this.onOpenCustomers,
    required this.onOpenHistory,
  });

  final WorkspaceController workspace;
  final bool isDesktop;
  final VoidCallback onNewSale;
  final VoidCallback onAddCustomer;
  final VoidCallback onCollectPayment;
  final VoidCallback onAddProduct;
  final VoidCallback onOpenSync;
  final VoidCallback onOpenInventory;
  final VoidCallback onOpenCustomers;
  final VoidCallback onOpenHistory;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings(workspace.settings.languageCode);
    final isSimple = workspace.isSimpleMode;
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final isOnline = workspace.isNetworkAvailable && workspace.isServerAvailable;
    final pendingSync = workspace.outboxPendingCount + workspace.outboxFailedCount;
    final lowStock = workspace.lowStockProducts;
    final recentTxs = workspace.allTransactions.take(isSimple ? 3 : 5).toList();
    final reversedIds = workspace.reversedTransactionIds;
    final recentCustomers = workspace.customers.take(4).toList();
    final dueCustomersCount =
        workspace.customers.where((c) => c.outstandingBalance > 0).length;

    final kpiCards = [
      MetricKpiCard(
        title: strings.t('todays_sales'),
        value: currency.format(workspace.todaysSales),
        subtitle: isSimple
            ? strings.t('sales_today')
            : strings.tf('total_sales_prefix', {
                'amount': currency.format(workspace.totalSales),
              }),
        icon: Icons.trending_up_rounded,
        accentColor: VyaPoraTheme.accentTeal,
        onTap: onOpenHistory,
      ),
      MetricKpiCard(
        title: isSimple ? strings.t('you_will_get') : strings.t('money_to_collect'),
        value: currency.format(workspace.totalOutstandingCredit),
        subtitle: dueCustomersCount == 0
            ? strings.t('all_accounts_clear')
            : strings.tf('customers_to_pay', {'count': '$dueCustomersCount'}),
        icon: Icons.account_balance_wallet_outlined,
        accentColor: VyaPoraTheme.warningAmber,
        onTap: onOpenCustomers,
      ),
      if (!isSimple) ...[
        MetricKpiCard(
          title: strings.t('money_received'),
          value: currency.format(workspace.totalPaymentsCollected),
          subtitle: strings.t('cash_upi_received'),
          icon: Icons.payments_outlined,
          accentColor: VyaPoraTheme.primaryNavy,
          onTap: onCollectPayment,
        ),
        MetricKpiCard(
          title: strings.t('items_in_stock'),
          value: '${workspace.products.length}',
          subtitle: lowStock.isEmpty
              ? strings.t('all_stock_ok')
              : strings.tf('items_running_low', {'count': '${lowStock.length}'}),
          icon: Icons.inventory_2_outlined,
          accentColor: lowStock.isEmpty
              ? VyaPoraTheme.successGreen
              : VyaPoraTheme.dangerRed,
          onTap: onOpenInventory,
        ),
      ],
    ];

    final quickActions = [
      _QuickActionTile(
        icon: Icons.point_of_sale_rounded,
        label: isSimple ? strings.t('new_bill') : strings.t('create_bill'),
        subtitle: isSimple
            ? strings.t('make_a_bill')
            : strings.t('cash_upi_credit_bill'),
        backgroundColor: VyaPoraTheme.primaryNavy,
        foregroundColor: Colors.white,
        onTap: onNewSale,
      ),
      _QuickActionTile(
        icon: Icons.currency_rupee_rounded,
        label: isSimple ? strings.t('collect_money') : strings.t('collect_payment'),
        subtitle: isSimple
            ? strings.t('receive_payment')
            : strings.t('record_money_received'),
        backgroundColor: VyaPoraTheme.secondaryTeal,
        foregroundColor: Colors.white,
        onTap: onCollectPayment,
      ),
      _QuickActionTile(
        icon: Icons.person_add_alt_1_rounded,
        label: strings.t('add_customer'),
        subtitle: isSimple
            ? strings.t('add_buyer')
            : strings.t('start_customer_khata'),
        backgroundColor: Theme.of(context).cardTheme.color ?? Colors.white,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        iconBgColor: Theme.of(context).colorScheme.surfaceContainerLow,
        iconFgColor: Theme.of(context).colorScheme.onSurface,
        borderColor: Theme.of(context).colorScheme.outlineVariant,
        onTap: onAddCustomer,
      ),
      _QuickActionTile(
        icon: Icons.inventory_2_outlined,
        label: isSimple ? strings.t('my_stock') : strings.t('add_item'),
        subtitle: isSimple
            ? strings.t('add_or_check_items')
            : strings.t('add_product_stock'),
        backgroundColor: Theme.of(context).cardTheme.color ?? Colors.white,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        iconBgColor: Theme.of(context).colorScheme.secondaryContainer,
        iconFgColor: Theme.of(context).colorScheme.onSecondaryContainer,
        borderColor: Theme.of(context).colorScheme.outlineVariant,
        onTap: onAddProduct,
      ),
    ];

    return SingleChildScrollView(
      padding: EdgeInsets.all(isDesktop ? 24 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isSimple) ...[
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        workspace.settings.businessName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${DateFormat('EEE, d MMM').format(DateTime.now())} · ${strings.t('simple_mode')}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ] else ...[
            // Store greeting & detailed sync status strip (Advanced Mode)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          workspace.settings.businessName,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          pendingSync > 0
                              ? '$pendingSync ${strings.t('waiting_to_sync')} • ${isOnline ? strings.t('backed_up_online') : strings.t('saved_offline')}'
                              : (isOnline
                                  ? strings.t('backed_up_online')
                                  : strings.t('saved_offline')),
                          style: const TextStyle(
                            fontSize: 13,
                            color: VyaPoraTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SyncStatusBadge(
                          isOnline: isOnline,
                          isSyncing: workspace.isSyncing,
                          pendingCount: pendingSync,
                          conflictCount: workspace.unresolvedConflictCount,
                        ),
                        OutlinedButton.icon(
                          onPressed: onOpenSync,
                          icon: const Icon(Icons.sync, size: 17),
                          label: Text(strings.t('sync_center')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
          ],

          // Quick Actions — large, easy-to-tap merchant buttons
          SectionHeader(
            title: strings.t('quick_actions'),
            subtitle: strings.t('quick_actions_sub'),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 900 ? 4 : 2;
              final ratio = constraints.maxWidth >= 900
                  ? 1.45
                  : (constraints.maxWidth >= 440 ? 1.55 : 1.15);
              return GridView.count(
                crossAxisCount: cols,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: ratio,
                children: quickActions,
              );
            },
          ),
          const SizedBox(height: 18),

          // KPI Overview Grid
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = isSimple
                  ? (constraints.maxWidth >= 700 ? 2 : 2)
                  : (constraints.maxWidth >= 1020 ? 4 : 2);
              final ratio = constraints.maxWidth >= 1020
                  ? (isSimple ? 2.8 : 1.65)
                  : constraints.maxWidth >= 600
                      ? 1.9
                      : 1.18;
              return GridView.count(
                crossAxisCount: cols,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: ratio,
                children: kpiCards,
              );
            },
          ),
          const SizedBox(height: 18),

          // Low-stock alert banner if any
          if (lowStock.isNotEmpty && workspace.settings.lowStockAlertsEnabled) ...[
            Card(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: VyaPoraTheme.warningAmber.withValues(alpha: 0.35),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: Theme.of(context).colorScheme.onTertiaryContainer,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        strings.tf('running_low_stock', {
                          'items': lowStock
                              .map((p) => '${p.name} (${p.stockQty} ${p.unit})')
                              .join(', '),
                        }),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color:
                              Theme.of(context).colorScheme.onTertiaryContainer,
                        ),
                      ),
                    ),
                    OutlinedButton(
                      onPressed: onOpenInventory,
                      style: OutlinedButton.styleFrom(
                        backgroundColor:
                            Theme.of(context).colorScheme.surfaceContainerLowest,
                        foregroundColor:
                            Theme.of(context).colorScheme.onTertiaryContainer,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      child: Text(strings.t('add_stock')),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
          ],

          // Analytics chart + Recent Customers (Advanced Mode)
          if (!isSimple) ...[
            if (isDesktop)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: CashflowChart(
                      sales: workspace.totalSales,
                      expenses: workspace.totalExpenses,
                      creditOutstanding: workspace.totalOutstandingCredit,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 2,
                    child: _RecentCustomersCard(
                      customers: recentCustomers,
                      currency: currency,
                      onViewAll: onOpenCustomers,
                    ),
                  ),
                ],
              )
            else ...[
              CashflowChart(
                sales: workspace.totalSales,
                expenses: workspace.totalExpenses,
                creditOutstanding: workspace.totalOutstandingCredit,
              ),
              const SizedBox(height: 16),
              _RecentCustomersCard(
                customers: recentCustomers,
                currency: currency,
                onViewAll: onOpenCustomers,
              ),
            ],
            const SizedBox(height: 18),
          ],

          // Recent Activity Table / List
          if (isSimple)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: onOpenHistory,
                icon: const Icon(Icons.receipt_long_outlined, size: 18),
                label: Text(strings.t('see_past_bills')),
              ),
            )
          else
            Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    title: strings.t('recent_activity'),
                    subtitle: strings.t('recent_activity_sub'),
                    trailing: TextButton(
                      onPressed: onOpenHistory,
                      child: Text(strings.t('view_all')),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (recentTxs.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(strings.t('no_recent_activity')),
                      ),
                    )
                  else if (isDesktop)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columns: const [
                          DataColumn(label: Text('Customer / Party')),
                          DataColumn(label: Text('Type')),
                          DataColumn(label: Text('Method')),
                          DataColumn(label: Text('Amount')),
                          DataColumn(label: Text('Sync')),
                        ],
                        rows: recentTxs
                            .map(
                              (tx) => DataRow(
                                cells: [
                                  DataCell(
                                    Text(
                                      reversedIds.contains(tx.clientTxId)
                                          ? '${tx.customerName} (Reversed)'
                                          : tx.customerName,
                                    ),
                                  ),
                                  DataCell(Text(tx.txType.label)),
                                  DataCell(Text(tx.paymentMethod.toUpperCase())),
                                  DataCell(Text(currency.format(tx.amount))),
                                  DataCell(_SyncStatusPill(status: tx.syncStatus)),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    )
                  else
                    Column(
                      children: recentTxs
                          .map(
                            (tx) => ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                reversedIds.contains(tx.clientTxId)
                                    ? '${tx.customerName} (Reversed)'
                                    : tx.customerName,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                '${tx.txType.label} • ${tx.paymentMethod.toUpperCase()}',
                              ),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    currency.format(tx.amount),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  _SyncStatusPill(status: tx.syncStatus),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentCustomersCard extends StatelessWidget {
  const _RecentCustomersCard({
    required this.customers,
    required this.currency,
    required this.onViewAll,
  });

  final List customers;
  final NumberFormat currency;
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: 'Recent Customers',
              trailing: TextButton(
                onPressed: onViewAll,
                child: const Text('All'),
              ),
            ),
            const SizedBox(height: 8),
            if (customers.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: Text('No customers yet.')),
              )
            else
              ...customers.map(
                (c) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor:
                        VyaPoraTheme.primaryNavy.withValues(alpha: 0.1),
                    child: Text(
                      c.name.isNotEmpty ? c.name[0].toUpperCase() : '?',
                      style: const TextStyle(
                        color: VyaPoraTheme.primaryNavy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  title: Text(
                    c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(c.phone),
                  trailing: Text(
                    c.outstandingBalance > 0
                        ? currency.format(c.outstandingBalance)
                        : 'Settled',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: c.outstandingBalance > 0
                          ? VyaPoraTheme.warningAmber
                          : VyaPoraTheme.accentTeal,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SyncStatusPill extends StatelessWidget {
  const _SyncStatusPill({required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context) {
    final Color color = switch (status) {
      SyncStatus.synced => VyaPoraTheme.accentTeal,
      SyncStatus.pending => VyaPoraTheme.warningAmber,
      SyncStatus.failed => VyaPoraTheme.dangerRed,
      SyncStatus.conflict => VyaPoraTheme.dangerRed,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        status.value,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.onTap,
    this.borderColor,
    this.iconBgColor,
    this.iconFgColor,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? borderColor;
  final Color? iconBgColor;
  final Color? iconFgColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final resolvedIconBg = iconBgColor ?? foregroundColor.withValues(alpha: 0.14);
    final resolvedIconFg = iconFgColor ?? foregroundColor;
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: borderColor != null ? Border.all(color: borderColor!) : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: resolvedIconBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 24, color: resolvedIconFg),
              ),
              const SizedBox(height: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: foregroundColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: foregroundColor.withValues(alpha: 0.78),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

