import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/app_theme.dart';
import '../state/workspace_controller.dart';
import '../widgets/cashflow_chart.dart';
import '../widgets/fintech_widgets.dart';

class ReportsScreen extends StatelessWidget {
  const ReportsScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
  });

  final WorkspaceController workspace;
  final bool isDesktop;

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final netCashflow = workspace.totalSales - workspace.totalExpenses;
    final inventoryValue = workspace.products.fold<double>(
      0.0,
      (sum, p) => sum + (p.price * p.stockQty),
    );
    final dueCustomers = workspace.customers
        .where((c) => c.outstandingBalance > 0)
        .toList()
      ..sort((a, b) => b.outstandingBalance.compareTo(a.outstandingBalance));

    return SingleChildScrollView(
      padding: EdgeInsets.all(isDesktop ? 24 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            title: 'Financial & Inventory Reports',
            subtitle: 'Daily sales, monthly cashflow, credit balances & stock valuation',
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 900 ? 4 : 2;
              return GridView.count(
                crossAxisCount: cols,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: isDesktop ? 1.7 : 1.2,
                children: [
                  MetricKpiCard(
                    title: 'Daily Sales',
                    value: currency.format(workspace.todaysSales),
                    subtitle: 'Today',
                    icon: Icons.today_rounded,
                    accentColor: VyaPoraTheme.accentTeal,
                  ),
                  MetricKpiCard(
                    title: 'Monthly Sales',
                    value: currency.format(workspace.totalSales),
                    subtitle: 'Current period',
                    icon: Icons.calendar_month_rounded,
                    accentColor: VyaPoraTheme.primaryNavy,
                  ),
                  MetricKpiCard(
                    title: 'Net Cashflow',
                    value: currency.format(netCashflow),
                    subtitle: 'Sales minus expenses',
                    icon: Icons.account_balance_rounded,
                    accentColor: netCashflow >= 0
                        ? VyaPoraTheme.successGreen
                        : VyaPoraTheme.dangerRed,
                  ),
                  MetricKpiCard(
                    title: 'Stock Valuation',
                    value: currency.format(inventoryValue),
                    subtitle: '${workspace.products.length} SKUs tracked',
                    icon: Icons.inventory_rounded,
                    accentColor: VyaPoraTheme.warningAmber,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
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
                  child: _OutstandingBalancesCard(
                    dueCustomers: dueCustomers,
                    currency: currency,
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
            _OutstandingBalancesCard(
              dueCustomers: dueCustomers,
              currency: currency,
            ),
          ],
          const SizedBox(height: 18),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader(
                    title: 'Inventory Health Report',
                    subtitle: 'Stock levels and reorder thresholds',
                  ),
                  const SizedBox(height: 10),
                  ...workspace.products.map(
                    (p) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        p.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${p.sku} • Threshold: ${p.lowStockThreshold} ${p.unit}',
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${p.stockQty} ${p.unit}',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: p.isLowStock
                                  ? VyaPoraTheme.dangerRed
                                  : VyaPoraTheme.textPrimary,
                            ),
                          ),
                          Text(
                            currency.format(p.price * p.stockQty),
                            style: const TextStyle(
                              fontSize: 12,
                              color: VyaPoraTheme.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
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

class _OutstandingBalancesCard extends StatelessWidget {
  const _OutstandingBalancesCard({
    required this.dueCustomers,
    required this.currency,
  });

  final List dueCustomers;
  final NumberFormat currency;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader(
              title: 'Outstanding Balances',
              subtitle: 'Credit summary by customer',
            ),
            const SizedBox(height: 8),
            if (dueCustomers.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: Text('All customer accounts are settled.')),
              )
            else
              ...dueCustomers.map(
                (c) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    c.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(c.phone),
                  trailing: Text(
                    currency.format(c.outstandingBalance),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: VyaPoraTheme.warningAmber,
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

