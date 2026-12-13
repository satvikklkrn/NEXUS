import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../domain/models/phase2_models.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';

class TransactionHistoryScreen extends StatefulWidget {
  const TransactionHistoryScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
    this.initialQuery = '',
  });

  final WorkspaceController workspace;
  final bool isDesktop;
  final String initialQuery;

  @override
  State<TransactionHistoryScreen> createState() =>
      _TransactionHistoryScreenState();
}

class _TransactionHistoryScreenState extends State<TransactionHistoryScreen> {
  String _filter = 'all'; // all | sales | payments | stock | audit
  int _visibleLimit = 40;
  late TextEditingController _searchCtrl;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _query = widget.initialQuery;
    _searchCtrl = TextEditingController(text: widget.initialQuery);
  }

  @override
  void didUpdateWidget(covariant TransactionHistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialQuery != oldWidget.initialQuery) {
      _query = widget.initialQuery;
      _searchCtrl.text = widget.initialQuery;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  static String _friendlyAction(String raw) {
    return switch (raw) {
      'customer_created' => 'Customer Added',
      'customer_edited' => 'Customer Updated',
      'customer_deleted' => 'Customer Removed',
      'product_created' => 'Item Added',
      'product_edited' => 'Item Updated',
      'product_deleted' => 'Item Removed',
      'stock_added' => 'Stock Added',
      'stock_reduced' => 'Stock Reduced',
      'sale_stock_deduction' => 'Stock Sold',
      'credit_sale_recorded' => 'Credit Bill Saved',
      'cash_sale_recorded' => 'Cash/UPI Bill Saved',
      'payment_recorded' => 'Payment Received',
      'transaction_reversed' => 'Entry Cancelled / Reversed',
      'reversal_stock_restoration' => 'Stock Restored (Reversal)',
      'conflict_resolved' => 'Sync Difference Resolved',
      'supplier_created' => 'Supplier Added',
      'supplier_purchase' => 'Supplier Purchase Recorded',
      'supplier_payment' => 'Supplier Paid',
      'team_member_invited' => 'Team Member Added',
      'team_access_revoked' => 'Team Access Removed',
      _ => raw.replaceAll('_', ' '),
    };
  }

  Future<void> _confirmAndReverse(LocalTransaction t) async {
    final formKey = GlobalKey<FormState>();
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reverse Transaction?'),
        content: SizedBox(
          width: 400,
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Reverse ${t.txType.label} of ₹${(t.txType == LocalTxType.payment ? t.paymentAmount : t.totalAmount).toStringAsFixed(2)} for ${t.customerName}? '
                  'Original records and audit history will be preserved.',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Reversal Reason *',
                    hintText: 'e.g., Customer returned items / Wrong entry',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Reason is required'
                      : null,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: VyaPoraTheme.dangerRed,
            ),
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(ctx).pop(true);
              }
            },
            child: const Text('Reverse'),
          ),
        ],
      ),
    );
    final reason = reasonCtrl.text.trim();
    reasonCtrl.dispose();
    if (confirmed != true || !mounted) return;
    try {
      await widget.workspace.reverseTransaction(
        transactionId: t.id,
        reason: reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transaction reversed and audit logged.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final strings = AppStrings.of(context);
    final allTxs = widget.workspace.localTransactions;
    final reversedIds = widget.workspace.reversedTransactionIds;
    final stockChanges = widget.workspace.stockMovements;
    final auditEntries = widget.workspace.historyEntries;

    final q = _query.trim().toLowerCase();
    final filteredTxs = allTxs.where((t) {
      if (q.isNotEmpty &&
          !t.customerName.toLowerCase().contains(q) &&
          !t.itemDetails.toLowerCase().contains(q) &&
          !t.notes.toLowerCase().contains(q)) {
        return false;
      }
      if (_filter == 'sales') {
        return t.txType == LocalTxType.cashSale ||
            t.txType == LocalTxType.creditSale;
      }
      if (_filter == 'payments') {
        return t.txType == LocalTxType.payment ||
            ((t.txType == LocalTxType.cashSale ||
                    t.txType == LocalTxType.creditSale) &&
                t.paymentAmount > 0);
      }
      return true;
    }).toList();

    return Padding(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: strings.t('history_title'),
            subtitle: strings.t('history_sub'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: strings.t('search'),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.isNotEmpty
                  ? IconButton(
                      tooltip: strings.t('clear'),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _query = '');
                      },
                      icon: const Icon(Icons.clear),
                    )
                  : null,
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 10),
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
                                _friendlyAction(h.actionType),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${h.description.isNotEmpty ? h.description : (h.previousValue.isEmpty ? h.newValue : '${h.previousValue} → ${h.newValue}')}\n${DateFormat.yMMMd().add_jm().format(h.timestamp.toLocal())}',
                              ),
                              isThreeLine: false,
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
                          final isReversed = reversedIds.contains(t.id);
                          final isReversalEntry = t.txType == LocalTxType.reversal;
                          final canReverse = !isReversed &&
                              !isReversalEntry &&
                              t.txType != LocalTxType.stockAdjustment;
                          final displayAmount = t.txType == LocalTxType.payment
                              ? t.paymentAmount
                              : t.totalAmount;
                          final syncLabel = t.syncStatus == 'local'
                              ? 'pending'
                              : t.syncStatus;
                          final syncColor = switch (syncLabel) {
                            'synced' => VyaPoraTheme.accentTeal,
                            'conflict' || 'failed' => VyaPoraTheme.dangerRed,
                            _ => VyaPoraTheme.warningAmber,
                          };
                          return Card(
                            child: ListTile(
                              title: Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    t.customerName,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      decoration: isReversed
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                  if (isReversed)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: VyaPoraTheme.dangerRed
                                            .withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Text(
                                        'Reversed',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: VyaPoraTheme.dangerRed,
                                        ),
                                      ),
                                    )
                                  else if (isReversalEntry)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: VyaPoraTheme.warningAmber
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Text(
                                        'Reversal',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: VyaPoraTheme.warningAmber,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              subtitle: Text(
                                '${t.txType.label} • ${t.paymentMethod.toUpperCase()} • ${DateFormat.yMMMd().add_jm().format(t.timestamp.toLocal())}${t.itemDetails.isNotEmpty ? '\n${t.itemDetails}' : ''}',
                              ),
                              isThreeLine: t.itemDetails.isNotEmpty,
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        currency.format(displayAmount),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          decoration: isReversed
                                              ? TextDecoration.lineThrough
                                              : null,
                                        ),
                                      ),
                                      Text(
                                        syncLabel,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: syncColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (canReverse)
                                    IconButton(
                                      tooltip: 'Reverse Transaction',
                                      onPressed: () => _confirmAndReverse(t),
                                      icon: const Icon(
                                        Icons.undo_rounded,
                                        size: 19,
                                        color: VyaPoraTheme.dangerRed,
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

