import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/app_strings.dart';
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

  String _tabLabel(AppStrings strings, CollectionTab tab) {
    return switch (tab) {
      CollectionTab.all => strings.t('tab_all'),
      CollectionTab.dueToday => strings.t('tab_due_today'),
      CollectionTab.pendingDue => strings.t('tab_pending_due'),
      CollectionTab.upcomingDue => strings.t('tab_upcoming_due'),
      CollectionTab.defaulters => strings.t('tab_defaulters'),
    };
  }

  (String, Color) _computeStatus(
    AppStrings strings,
    Customer c,
    DateTime today,
    int overdueDays,
  ) {
    if (c.outstandingBalance <= 0) {
      return (strings.t('settled'), VyaPoraTheme.accentTeal);
    }
    if (c.dueDate == null) {
      return (strings.t('collect'), VyaPoraTheme.textMuted);
    }
    final due = _dateOnly(c.dueDate!.toLocal());
    final diff = due.difference(today).inDays;
    if (diff == 0) {
      return (strings.t('tab_due_today'), VyaPoraTheme.primaryNavy);
    }
    if (diff < 0) {
      if (diff.abs() >= overdueDays) {
        return (strings.t('tab_defaulters'), VyaPoraTheme.dangerRed);
      }
      return (strings.t('tab_pending_due'), VyaPoraTheme.warningAmber);
    }
    return (strings.t('tab_upcoming_due'), VyaPoraTheme.textMuted);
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
    final strings = AppStrings.of(context);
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
            title: strings.t('collection_title'),
            subtitle: strings.t('collection_sub'),
            trailing: FilledButton.icon(
              onPressed: widget.onQuickRecordPayment ??
                  (filtered.isNotEmpty
                      ? () => widget.onRecordPayment(filtered.first)
                      : null),
              icon: const Icon(Icons.payments_outlined, size: 18),
              label: Text(strings.t('collect_payment')),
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
                        label: Text(_tabLabel(strings, t)),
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
            decoration: InputDecoration(
              hintText: strings.t('search_customers_hint'),
              prefixIcon: const Icon(Icons.search),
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
                      final (status, statusColor) =
                          _computeStatus(strings, c, today, overdueDays);
                      final lastPay = _lastPaymentDateFor(c);
                      final dueText = c.dueDate != null
                          ? DateFormat.yMMMd().format(c.dueDate!.toLocal())
                          : strings.t('no_due_date');
                      final lastPayText = lastPay != null
                          ? DateFormat.yMMMd().format(lastPay)
                          : strings.t('no_payment_yet');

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
                                '${strings.tf('due_date_label', {'date': dueText})}  •  ${strings.tf('last_payment_label', {'date': lastPayText})}',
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
                                      label: Text(strings.t('collect_payment')),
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
                                      label: Text(strings.t('send_reminder')),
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

