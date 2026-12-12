import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/app_theme.dart';
import '../../domain/models/merchant_transaction.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';

class TransactionHistoryScreen extends StatefulWidget {
  const TransactionHistoryScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
  });

  final WorkspaceController workspace;
  final bool isDesktop;

  @override
  State<TransactionHistoryScreen> createState() =>
      _TransactionHistoryScreenState();
}

class _TransactionHistoryScreenState extends State<TransactionHistoryScreen> {
  String _filter = 'all'; // all | sales | payments | stock
  int _visibleLimit = 40;

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final allTxs = widget.workspace.allTransactions;
    final stockChanges = widget.workspace.stockMovements;
    final auditEntries = widget.workspace.historyEntries;

    final filteredTxs = allTxs.where((t) {
      if (_filter == 'sales') {
        return t.txType == TxType.sale || t.txType == TxType.creditGiven;
      }
      if (_filter == 'payments') {
        return t.txType == TxType.creditReceived ||
            (t.txType == TxType.sale && t.paymentMethod != 'credit');
      }
      return true;
    }).toList();

    return Padding(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            title: 'Transaction & Stock History',
            subtitle: 'Sales, payments, stock adjustments, timestamps & sync status',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('All Transactions'),
                selected: _filter == 'all',
                onSelected: (_) => setState(() => _filter = 'all'),
              ),
              ChoiceChip(
                label: const Text('Sales & Credit'),
                selected: _filter == 'sales',
                onSelected: (_) => setState(() => _filter = 'sales'),
              ),
              ChoiceChip(
                label: const Text('Payments'),
                selected: _filter == 'payments',
                onSelected: (_) => setState(() => _filter = 'payments'),
              ),
              ChoiceChip(
                label: const Text('Stock Changes'),
                selected: _filter == 'stock',
                onSelected: (_) => setState(() => _filter = 'stock'),
              ),
              ChoiceChip(
                label: const Text('Audit Log'),
                selected: _filter == 'audit',
                onSelected: (_) => setState(() => _filter = 'audit'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: _filter == 'audit'
                ? (auditEntries.isEmpty
                    ? const EmptyStateCard(
                        icon: Icons.history_rounded,
                        title: 'No audit history yet',
                        message:
                            'All customer, inventory, sale, and payment changes are preserved here.',
                      )
                    : ListView.separated(
                        itemCount: auditEntries.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final h = auditEntries[index];
                          return Card(
                            child: ListTile(
                              leading: const CircleAvatar(
                                child: Icon(Icons.history_rounded, size: 18),
                              ),
                              title: Text(
                                h.actionType,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                'Ref: ${h.relatedTransactionId}\n${h.previousValue.isEmpty ? '' : '${h.previousValue} → '}${h.newValue}\n${DateFormat.yMMMd().add_jm().format(h.timestamp.toLocal())}',
                              ),
                              isThreeLine: true,
                            ),
                          );
                        },
                      ))
                : _filter == 'stock'
                ? (stockChanges.isEmpty
                    ? const EmptyStateCard(
                        icon: Icons.swap_vert_rounded,
                        title: 'No stock changes',
                        message: 'Stock adjustments and billed items appear here.',
                      )
                    : ListView.separated(
                        itemCount: stockChanges.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final s = stockChanges[index];
                          final isPositive = s.deltaQty >= 0;
                          return Card(
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: (isPositive
                                        ? VyaPoraTheme.accentTeal
                                        : VyaPoraTheme.warningAmber)
                                    .withValues(alpha: 0.12),
                                child: Icon(
                                  isPositive
                                      ? Icons.add_rounded
                                      : Icons.remove_rounded,
                                  color: isPositive
                                      ? VyaPoraTheme.accentTeal
                                      : VyaPoraTheme.warningAmber,
                                ),
                              ),
                              title: Text(
                                s.productName,
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                '${s.reason} • ${DateFormat.yMMMd().add_jm().format(s.timestamp.toLocal())}',
                              ),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '${isPositive ? '+' : ''}${s.deltaQty}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                      color: isPositive
                                          ? VyaPoraTheme.accentTeal
                                          : VyaPoraTheme.warningAmber,
                                    ),
                                  ),
                                  Text(
                                    s.syncLabel,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: VyaPoraTheme.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ))
                : (filteredTxs.isEmpty
                    ? const EmptyStateCard(
                        icon: Icons.receipt_long_outlined,
                        title: 'No transactions found',
                        message: 'Create a sale or collect a payment to populate history.',
                      )
                    : ListView.separated(
                        itemCount: filteredTxs.length > _visibleLimit
                            ? _visibleLimit + 1
                            : filteredTxs.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          if (index >= _visibleLimit) {
                            return Center(
                              child: OutlinedButton(
                                onPressed: () =>
                                    setState(() => _visibleLimit += 40),
                                child: Text(
                                  'Load More (${filteredTxs.length - _visibleLimit} remaining)',
                                ),
                              ),
                            );
                          }
                          final t = filteredTxs[index];
                          return Card(
                            child: ListTile(
                              title: Text(
                                t.customerName,
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              subtitle: Text(
                                '${t.txType.label} • ${t.paymentMethod.toUpperCase()} • ${DateFormat.yMMMd().add_jm().format(t.createdAt.toLocal())}',
                              ),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    currency.format(t.amount),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    t.syncStatus.value,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: t.syncStatus == SyncStatus.synced
                                          ? VyaPoraTheme.accentTeal
                                          : t.syncStatus == SyncStatus.conflict
                                              ? VyaPoraTheme.dangerRed
                                              : VyaPoraTheme.warningAmber,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      )),
          ),
        ],
      ),
    );
  }
}

