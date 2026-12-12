import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/app_config.dart';
import '../../domain/models/merchant_transaction.dart';
import '../../domain/models/sync_models.dart';
import '../state/merchant_controller.dart';
import '../widgets/cashflow_chart.dart';
import '../widgets/transaction_form_dialog.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final MerchantController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  Future<void> _openTransactionDialog([MerchantTransaction? existing]) async {
    final result = await showDialog<TransactionFormResult>(
      context: context,
      builder: (_) => TransactionFormDialog(existing: existing),
    );
    if (result == null) return;

    if (existing == null) {
      await widget.controller.addTransaction(
        customerName: result.customerName,
        txType: result.txType,
        amount: result.amount,
        paymentMethod: result.paymentMethod,
        notes: result.notes,
      );
    } else {
      await widget.controller.editTransaction(
        existing,
        customerName: result.customerName,
        txType: result.txType,
        amount: result.amount,
        paymentMethod: result.paymentMethod,
        notes: result.notes,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 800;
            final pendingCount = ctrl.pendingQueue.length;
            final conflictCount = ctrl.conflicts.length;

            final body = !ctrl.initialized
                ? const Center(child: CircularProgressIndicator())
                : IndexedStack(
                    index: _selectedIndex,
                    children: [
                      _DashboardView(
                        controller: ctrl,
                        isDesktop: isDesktop,
                        onAdd: () => _openTransactionDialog(),
                      ),
                      _LedgerView(
                        controller: ctrl,
                        isDesktop: isDesktop,
                        onEdit: _openTransactionDialog,
                      ),
                      _SyncCenterView(controller: ctrl),
                    ],
                  );

            return Scaffold(
              appBar: AppBar(
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      AppConfig.appName,
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      AppConfig.tagline,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                actions: [
                  _StatusChip(
                    isOnline: ctrl.isOnline,
                    isSyncing: ctrl.isSyncing,
                    pendingCount: pendingCount,
                    conflictCount: conflictCount,
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Sync Now',
                    onPressed: ctrl.isSyncing ? null : ctrl.syncNow,
                    icon: const Icon(Icons.sync),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
              body: isDesktop
                  ? Row(
                      children: [
                        NavigationRail(
                          selectedIndex: _selectedIndex,
                          extended: constraints.maxWidth >= 1100,
                          onDestinationSelected: (idx) {
                            setState(() => _selectedIndex = idx);
                          },
                          leading: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: FloatingActionButton.extended(
                              heroTag: 'desktop_fab',
                              onPressed: () => _openTransactionDialog(),
                              icon: const Icon(Icons.add),
                              label: const Text('New Entry'),
                            ),
                          ),
                          destinations: [
                            const NavigationRailDestination(
                              icon: Icon(Icons.dashboard_outlined),
                              selectedIcon: Icon(Icons.dashboard),
                              label: Text('Dashboard'),
                            ),
                            const NavigationRailDestination(
                              icon: Icon(Icons.receipt_long_outlined),
                              selectedIcon: Icon(Icons.receipt_long),
                              label: Text('Ledger'),
                            ),
                            NavigationRailDestination(
                              icon: Badge(
                                isLabelVisible: pendingCount + conflictCount > 0,
                                label: Text('${pendingCount + conflictCount}'),
                                child: const Icon(Icons.cloud_sync_outlined),
                              ),
                              selectedIcon: const Icon(Icons.cloud_sync),
                              label: const Text('Sync Center'),
                            ),
                          ],
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(child: body),
                      ],
                    )
                  : body,
              floatingActionButton: isDesktop
                  ? null
                  : FloatingActionButton.extended(
                      heroTag: 'mobile_fab',
                      onPressed: () => _openTransactionDialog(),
                      icon: const Icon(Icons.add),
                      label: const Text('New Entry'),
                    ),
              bottomNavigationBar: isDesktop
                  ? null
                  : NavigationBar(
                      selectedIndex: _selectedIndex,
                      onDestinationSelected: (idx) {
                        setState(() => _selectedIndex = idx);
                      },
                      destinations: [
                        const NavigationDestination(
                          icon: Icon(Icons.dashboard_outlined),
                          selectedIcon: Icon(Icons.dashboard),
                          label: 'Dashboard',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.receipt_long_outlined),
                          selectedIcon: Icon(Icons.receipt_long),
                          label: 'Ledger',
                        ),
                        NavigationDestination(
                          icon: Badge(
                            isLabelVisible: pendingCount + conflictCount > 0,
                            label: Text('${pendingCount + conflictCount}'),
                            child: const Icon(Icons.cloud_sync_outlined),
                          ),
                          selectedIcon: const Icon(Icons.cloud_sync),
                          label: 'Sync',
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

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.isOnline,
    required this.isSyncing,
    required this.pendingCount,
    required this.conflictCount,
  });

  final bool isOnline;
  final bool isSyncing;
  final int pendingCount;
  final int conflictCount;

  @override
  Widget build(BuildContext context) {
    final Color color;
    final String label;
    if (isSyncing) {
      color = Colors.blue;
      label = 'Syncing...';
    } else if (conflictCount > 0) {
      color = Colors.orange;
      label = '$conflictCount Conflict';
    } else if (!isOnline) {
      color = Colors.amber.shade800;
      label = pendingCount > 0 ? 'Offline ($pendingCount queued)' : 'Offline';
    } else {
      color = Colors.teal;
      label = pendingCount > 0 ? 'Online ($pendingCount pending)' : 'Synced';
    }

    return Chip(
      avatar: Icon(
        isOnline ? Icons.cloud_done : Icons.cloud_off,
        size: 16,
        color: color,
      ),
      label: Text(label, style: TextStyle(color: color, fontSize: 12)),
      side: BorderSide(color: color.withValues(alpha: 0.3)),
      backgroundColor: color.withValues(alpha: 0.08),
    );
  }
}

class _DashboardView extends StatelessWidget {
  const _DashboardView({
    required this.controller,
    required this.isDesktop,
    required this.onAdd,
  });

  final MerchantController controller;
  final bool isDesktop;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

    final kpis = [
      _KpiCard(
        title: 'Total Sales',
        value: currency.format(controller.totalSales),
        icon: Icons.trending_up,
        color: Colors.teal,
      ),
      _KpiCard(
        title: 'Expenses',
        value: currency.format(controller.totalExpenses),
        icon: Icons.trending_down,
        color: Colors.redAccent,
      ),
      _KpiCard(
        title: 'Net Cashflow',
        value: currency.format(controller.netCashflow),
        icon: Icons.account_balance_wallet_outlined,
        color: Colors.indigo,
      ),
      _KpiCard(
        title: 'Credit Due',
        value: currency.format(controller.creditOutstanding),
        icon: Icons.pending_actions,
        color: Colors.amber.shade800,
      ),
    ];

    return SingleChildScrollView(
      padding: EdgeInsets.all(isDesktop ? 24 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (controller.statusMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: MaterialBanner(
                content: Text(controller.statusMessage!),
                leading: const Icon(Icons.info_outline),
                actions: [
                  TextButton(
                    onPressed: controller.syncNow,
                    child: const Text('Sync'),
                  ),
                ],
              ),
            ),
          GridView.count(
            crossAxisCount: isDesktop ? 4 : 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: isDesktop ? 2.1 : 1.55,
            children: kpis,
          ),
          const SizedBox(height: 16),
          if (isDesktop)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: CashflowChart(
                    sales: controller.totalSales,
                    expenses: controller.totalExpenses,
                    creditOutstanding: controller.creditOutstanding,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 2,
                  child: _RecentTransactionsCard(
                    transactions: controller.transactions.take(6).toList(),
                  ),
                ),
              ],
            )
          else ...[
            CashflowChart(
              sales: controller.totalSales,
              expenses: controller.totalExpenses,
              creditOutstanding: controller.creditOutstanding,
            ),
            const SizedBox(height: 16),
            _RecentTransactionsCard(
              transactions: controller.transactions.take(6).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentTransactionsCard extends StatelessWidget {
  const _RecentTransactionsCard({required this.transactions});

  final List<MerchantTransaction> transactions;

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Recent Activity',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            if (transactions.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text('No transactions yet. Tap "New Entry" to start.'),
                ),
              )
            else
              ...transactions.map(
                (tx) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tx.customerName),
                  subtitle: Text('${tx.txType.label} • ${tx.paymentMethod.toUpperCase()}'),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        currency.format(tx.amount),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        tx.syncStatus.value,
                        style: TextStyle(
                          fontSize: 11,
                          color: tx.syncStatus == SyncStatus.synced
                              ? Colors.teal
                              : Colors.orange,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LedgerView extends StatelessWidget {
  const _LedgerView({
    required this.controller,
    required this.isDesktop,
    required this.onEdit,
  });

  final MerchantController controller;
  final bool isDesktop;
  final Future<void> Function(MerchantTransaction) onEdit;

  @override
  Widget build(BuildContext context) {
    final txs = controller.transactions;
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');

    if (txs.isEmpty) {
      return const Center(
        child: Text('Ledger is empty. Add your first offline or online entry.'),
      );
    }

    if (isDesktop) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Card(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: const [
                DataColumn(label: Text('Customer')),
                DataColumn(label: Text('Type')),
                DataColumn(label: Text('Method')),
                DataColumn(label: Text('Amount')),
                DataColumn(label: Text('Status')),
                DataColumn(label: Text('Actions')),
              ],
              rows: txs
                  .map(
                    (tx) => DataRow(
                      cells: [
                        DataCell(Text(tx.customerName)),
                        DataCell(Text(tx.txType.label)),
                        DataCell(Text(tx.paymentMethod.toUpperCase())),
                        DataCell(Text(currency.format(tx.amount))),
                        DataCell(Text(tx.syncStatus.value)),
                        DataCell(
                          IconButton(
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => onEdit(tx),
                          ),
                        ),
                      ],
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: txs.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final tx = txs[index];
        return Card(
          child: ListTile(
            title: Text(tx.customerName),
            subtitle: Text('${tx.txType.label} • ${tx.paymentMethod.toUpperCase()}'),
            trailing: Text(
              currency.format(tx.amount),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            onTap: () => onEdit(tx),
          ),
        );
      },
    );
  }
}

class _SyncCenterView extends StatelessWidget {
  const _SyncCenterView({required this.controller});

  final MerchantController controller;

  @override
  Widget build(BuildContext context) {
    final lastSyncText = controller.lastSyncedAt != null
        ? DateFormat.yMMMd().add_jm().format(controller.lastSyncedAt!.toLocal())
        : 'Never';

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: ListTile(
            leading: Icon(
              controller.isOnline ? Icons.cloud_done : Icons.cloud_off,
              color: controller.isOnline ? Colors.teal : Colors.orange,
            ),
            title: Text(controller.isOnline ? 'Connected to Sync Server' : 'Offline Mode'),
            subtitle: Text('Last synced: $lastSyncText\nPending queue: ${controller.pendingQueue.length}'),
            trailing: FilledButton.icon(
              onPressed: controller.isSyncing ? null : controller.syncNow,
              icon: const Icon(Icons.sync),
              label: const Text('Sync Now'),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Conflicts (${controller.conflicts.length})',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
        ),
        const SizedBox(height: 8),
        if (controller.conflicts.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No sync conflicts detected.'),
            ),
          )
        else
          ...controller.conflicts.map(
            (SyncConflict c) => Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${c.clientRecord.customerName} (${c.clientTxId})',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(c.reason),
                    const SizedBox(height: 8),
                    Text('Local Amount: ₹${c.clientRecord.amount.toStringAsFixed(2)}'),
                    Text('Server Amount: ₹${c.serverRecord.amount.toStringAsFixed(2)}'),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () =>
                              controller.resolveConflict(c, 'keep_server'),
                          child: const Text('Keep Server'),
                        ),
                        FilledButton(
                          onPressed: () =>
                              controller.resolveConflict(c, 'keep_client'),
                          child: const Text('Keep Local'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

