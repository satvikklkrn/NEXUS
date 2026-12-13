import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../domain/models/merchant_transaction.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';

class PaymentsScreen extends StatefulWidget {
  const PaymentsScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
    this.initialCustomerId,
    this.onGoToCustomers,
  });

  final WorkspaceController workspace;
  final bool isDesktop;
  final String? initialCustomerId;
  final VoidCallback? onGoToCustomers;

  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  String? _selectedCustomerId;
  String _method = 'upi';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selectedCustomerId = widget.initialCustomerId;
  }

  @override
  void didUpdateWidget(covariant PaymentsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialCustomerId != null &&
        widget.initialCustomerId != oldWidget.initialCustomerId) {
      _selectedCustomerId = widget.initialCustomerId;
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _recordPayment() async {
    if (!_formKey.currentState!.validate()) return;
    final customers = widget.workspace.customers;
    if (customers.isEmpty) return;

    final customer = customers.firstWhere(
      (c) => c.id == _selectedCustomerId,
      orElse: () => customers.first,
    );
    final amount = double.parse(_amountCtrl.text.trim());

    final strings = AppStrings.of(context);
    final confirmed = await confirmActionDialog(
      context,
      title: strings.t('confirm_payment_title'),
      message: strings.tf('confirm_payment_msg', {
        'amount': '₹${amount.toStringAsFixed(2)}',
        'name': customer.name,
        'method': _method.toUpperCase(),
      }),
      confirmLabel: strings.t('record_payment'),
    );
    if (!confirmed || !mounted) return;

    setState(() => _saving = true);
    try {
      await widget.workspace.collectPayment(
        customer: customer,
        amount: amount,
        paymentMethod: _method,
        notes: _notesCtrl.text,
        submissionId: const Uuid().v4(),
      );
      if (!mounted) return;

      setState(() {
        _saving = false;
        _amountCtrl.clear();
        _notesCtrl.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.t('payment_saved'))),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final customers = widget.workspace.customers;
    final payments = widget.workspace.allTransactions
        .where(
          (t) =>
              t.txType == TxType.creditReceived ||
              (t.txType == TxType.sale && t.paymentMethod != 'credit'),
        )
        .toList();

    String? resolvedCustomerId;
    if (customers.isNotEmpty) {
      resolvedCustomerId =
          customers.any((c) => c.id == _selectedCustomerId)
              ? _selectedCustomerId!
              : customers.first.id;
      _selectedCustomerId = resolvedCustomerId;
    } else {
      _selectedCustomerId = null;
    }

    final selectedCustomer = resolvedCustomerId == null
        ? null
        : customers.where((c) => c.id == resolvedCustomerId).firstOrNull;

    final formCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                title: strings.t('payments_title'),
                subtitle: strings.t('payments_sub'),
              ),
              const SizedBox(height: 14),
              if (customers.isEmpty) ...[
                Text(strings.t('no_customers_payment_hint')),
                if (widget.onGoToCustomers != null) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: widget.onGoToCustomers,
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                    label: Text(strings.t('add_customer')),
                  ),
                ],
              ] else ...[
                DropdownButtonFormField<String>(
                  key: ValueKey('payment_customer_$resolvedCustomerId'),
                  initialValue: resolvedCustomerId,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: strings.t('select_customer')),
                  items: customers
                      .map(
                        (c) => DropdownMenuItem(
                          value: c.id,
                          child: Text(
                            '${c.name} (${currency.format(c.outstandingBalance)})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  validator: (v) =>
                      (v == null || !customers.any((c) => c.id == v))
                          ? strings.t('select_valid_customer')
                          : null,
                  onChanged: (v) => setState(() => _selectedCustomerId = v),
                ),
                if (selectedCustomer != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: selectedCustomer.outstandingBalance > 0
                          ? Theme.of(context).colorScheme.tertiaryContainer
                          : Theme.of(context).colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: selectedCustomer.outstandingBalance > 0
                            ? VyaPoraTheme.warningAmber.withValues(alpha: 0.35)
                            : VyaPoraTheme.secondaryTeal.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          selectedCustomer.outstandingBalance > 0
                              ? strings.tf('balance_to_collect', {
                                  'amount': currency.format(selectedCustomer.outstandingBalance),
                                })
                              : strings.tf('no_pending_balance_for', {
                                  'name': selectedCustomer.name,
                                }),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: selectedCustomer.outstandingBalance > 0
                                ? Theme.of(context).colorScheme.onTertiaryContainer
                                : Theme.of(context).colorScheme.onSecondaryContainer,
                          ),
                        ),
                        if (selectedCustomer.outstandingBalance > 0)
                          ActionChip(
                            label: Text(
                              strings.tf('fill_full', {
                                'amount': currency.format(selectedCustomer.outstandingBalance),
                              }),
                            ),
                            onPressed: () {
                              _amountCtrl.text = selectedCustomer.outstandingBalance
                                  .toStringAsFixed(2);
                            },
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _amountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: strings.t('amount_received_inr'),
                    prefixText: '₹ ',
                  ),
                  validator: (v) {
                    final val = double.tryParse((v ?? '').trim());
                    if (val == null || val <= 0) {
                      return strings.t('enter_amount_gt_zero');
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _method,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: strings.t('how_paid')),
                  items: [
                    DropdownMenuItem(
                      value: 'upi',
                      child: Text(
                        strings.t('upi_label'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'cash',
                      child: Text(
                        strings.t('cash_label'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'other',
                      child: Text(
                        strings.t('bank_other_label'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _method = v);
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notesCtrl,
                  decoration: InputDecoration(labelText: strings.t('note_optional')),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _recordPayment,
                    style: FilledButton.styleFrom(
                      backgroundColor: VyaPoraTheme.secondaryTeal,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(50),
                    ),
                    icon: const Icon(Icons.payments_outlined),
                    label: Text(
                      _saving
                          ? strings.t('saving')
                          : strings.t('save_payment_received'),
                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    final historyCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: strings.t('recent_payments_received'),
              subtitle: '${payments.length}',
            ),
            const SizedBox(height: 10),
            if (payments.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text(strings.t('no_payments_recorded'))),
              )
            else
              ...payments.map(
                (t) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor:
                        VyaPoraTheme.accentTeal.withValues(alpha: 0.12),
                    child: const Icon(
                      Icons.arrow_downward_rounded,
                      color: VyaPoraTheme.accentTeal,
                      size: 18,
                    ),
                  ),
                  title: Text(
                    t.customerName,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${t.paymentMethod.toUpperCase()} • ${DateFormat.yMMMd().add_jm().format(t.createdAt.toLocal())}',
                  ),
                  trailing: Text(
                    currency.format(t.amount),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: VyaPoraTheme.accentTeal,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    return SingleChildScrollView(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      child: widget.isDesktop
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: formCard),
                const SizedBox(width: 16),
                Expanded(flex: 3, child: historyCard),
              ],
            )
          : Column(
              children: [
                formCard,
                const SizedBox(height: 16),
                historyCard,
              ],
            ),
    );
  }
}

