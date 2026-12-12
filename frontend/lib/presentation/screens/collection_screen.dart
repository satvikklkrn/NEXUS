import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/app_theme.dart';
import '../../domain/models/phase2_models.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';
import '../widgets/payment_reminder_dialog.dart';

enum CollectionTab {
  all('All'),
  dueToday('Due Today'),
  pendingDue('Overdue / No Date'),
  upcomingDue('Due Soon'),
  defaulters('Long Overdue');

  const CollectionTab(this.label);
  final String label;
}

class CollectionScreen extends StatefulWidget {
  const CollectionScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
    required this.onOpenLedger,
    required this.onRecordPayment,
    required this.onViewHistory,
    this.onQuickRecordPayment,
  });

  final WorkspaceController workspace;
  final bool isDesktop;
  final void Function(Customer customer) onOpenLedger;
  final void Function(Customer customer) onRecordPayment;
  final void Function(Customer customer) onViewHistory;
  final VoidCallback? onQuickRecordPayment;

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  CollectionTab _tab = CollectionTab.all;
  String _query = '';

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  String _computeStatus(Customer c, DateTime today, int overdueDays) {
    if (c.outstandingBalance <= 0) return 'Paid';
    if (c.dueDate == null) return 'To Collect';
    final due = _dateOnly(c.dueDate!.toLocal());
    final diff = due.difference(today).inDays;
    if (diff == 0) return 'Due Today';
    if (diff < 0) {
      if (diff.abs() >= overdueDays) return 'Long Overdue';
      return 'Overdue';
    }
    if (diff <= 7) return 'Due Soon';
    return 'Scheduled';
  }

  List<Customer> _filterCustomers(List<Customer> all, int overdueDays) {
    final today = _dateOnly(DateTime.now());
    final q = _query.trim().toLowerCase();

    return all.where((c) {
      if (q.isNotEmpty &&
          !c.name.toLowerCase().contains(q) &&
          !c.phone.toLowerCase().contains(q)) {
        return false;
      }
      if (_tab == CollectionTab.all) return true;
      if (c.outstandingBalance <= 0) return false;
      final due = c.dueDate != null ? _dateOnly(c.dueDate!.toLocal()) : null;

      switch (_tab) {
        case CollectionTab.all:
          return true;
        case CollectionTab.dueToday:
          return due != null && due.isAtSameMomentAs(today);
        case CollectionTab.pendingDue:
          return due == null || due.isBefore(today);
        case CollectionTab.upcomingDue:
          return due != null &&
              due.isAfter(today) &&
              due.difference(today).inDays <= 7;
        case CollectionTab.defaulters:
          return due != null &&
              due.isBefore(today) &&
              today.difference(due).inDays >= overdueDays;
      }
    }).toList()
      ..sort((a, b) => b.outstandingBalance.compareTo(a.outstandingBalance));
  }

  DateTime? _lastPaymentDateFor(Customer c) {
    final payments = widget.workspace.localTransactions
        .where(
          (t) =>
              t.customerId == c.id &&
              (t.txType == LocalTxType.payment || t.paymentAmount > 0),
        )
        .toList();
    if (payments.isEmpty) return null;
    payments.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return payments.first.timestamp.toLocal();
  }

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final overdueDays = widget.workspace.settings.overdueDaysThreshold;
    final filtered = _filterCustomers(widget.workspace.customers, overdueDays);
    final today = _dateOnly(DateTime.now());

    return Padding(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'Payment Collection',
            subtitle:
                'See who owes you money and collect payments ($overdueDays+ days = Long Overdue)',
            trailing: FilledButton.icon(
              onPressed: widget.onQuickRecordPayment ??
                  (filtered.isNotEmpty
                      ? () => widget.onRecordPayment(filtered.first)
                      : null),
              icon: const Icon(Icons.payments_outlined, size: 18),
              label: const Text('Collect Payment'),
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: CollectionTab.values
                  .map(
                    (t) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(t.label),
                        selected: _tab == t,
                        onSelected: (_) => setState(() => _tab = t),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search customers by name or mobile number...',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: filtered.isEmpty
                ? EmptyStateCard(
                    icon: Icons.event_available_rounded,
                    title: 'No customers in ${_tab.label}',
                    message:
                        'Customers with matching due dates and outstanding balances appear here.',
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final c = filtered[index];
                      final status = _computeStatus(c, today, overdueDays);
                      final lastPay = _lastPaymentDateFor(c);
                      final dueText = c.dueDate != null
                          ? DateFormat.yMMMd().format(c.dueDate!.toLocal())
                          : 'Not set';
                      final lastPayText = lastPay != null
                          ? DateFormat.yMMMd().format(lastPay)
                          : 'No payments yet';

                      final statusColor = switch (status) {
                        'Paid' => VyaPoraTheme.accentTeal,
                        'Long Overdue' => VyaPoraTheme.dangerRed,
                        'Overdue' => VyaPoraTheme.warningAmber,
                        'Due Today' => VyaPoraTheme.primaryNavy,
                        _ => VyaPoraTheme.textMuted,
                      };

                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          c.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15.5,
                                          ),
                                        ),
                                        Text(
                                          c.phone,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            color: VyaPoraTheme.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        currency.format(c.outstandingBalance),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 16,
                                          color: c.outstandingBalance > 0
                                              ? statusColor
                                              : VyaPoraTheme.accentTeal,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: statusColor.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          status,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: statusColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Due Date: $dueText  •  Last Payment: $lastPayText',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: VyaPoraTheme.textMuted,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (c.outstandingBalance > 0)
                                    FilledButton.icon(
                                      onPressed: () => widget.onRecordPayment(c),
                                      icon: const Icon(Icons.currency_rupee_rounded, size: 16),
                                      label: const Text('Collect Payment'),
                                    ),
                                  if (c.outstandingBalance > 0)
                                    OutlinedButton.icon(
                                      onPressed: () {
                                        showDialog<void>(
                                          context: context,
                                          builder: (_) => PaymentReminderDialog(
                                            customer: c,
                                            merchantName: widget
                                                .workspace.settings.businessName,
                                            upiId: widget.workspace.settings.upiId,
                                          ),
                                        );
                                      },
                                      icon: const Icon(Icons.message_outlined, size: 16),
                                      label: const Text('Remind'),
                                    ),
                                  OutlinedButton(
                                    onPressed: () => widget.onOpenLedger(c),
                                    child: const Text('View Khata'),
                                  ),
                                  TextButton(
                                    onPressed: () => widget.onViewHistory(c),
                                    child: const Text('History'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

