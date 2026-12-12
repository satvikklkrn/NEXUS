import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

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

    final confirmed = await confirmActionDialog(
      context,
      title: 'Confirm Payment Collection',
      message:
          'Record ₹${amount.toStringAsFixed(2)} received from ${customer.name} via ${_method.toUpperCase()}?',
      confirmLabel: 'Record Payment',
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
        const SnackBar(content: Text('Payment saved to local database.')),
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
              const SectionHeader(
                title: 'Collect Money',
                subtitle: 'Record cash or UPI received from a customer',
              ),
              const SizedBox(height: 14),
              if (customers.isEmpty) ...[
                const Text('Add a customer first before collecting payments.'),
                if (widget.onGoToCustomers != null) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: widget.onGoToCustomers,
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                    label: const Text('Add Customer'),
                  ),
                ],
              ] else ...[
                DropdownButtonFormField<String>(
                  key: ValueKey('payment_customer_$resolvedCustomerId'),
                  initialValue: resolvedCustomerId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Select Customer'),
                  items: customers
                      .map(
                        (c) => DropdownMenuItem(
                          value: c.id,
                          child: Text(
                            '${c.name} (To Collect: ${currency.format(c.outstandingBalance)})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  validator: (v) =>
                      (v == null || !customers.any((c) => c.id == v))
                          ? 'Select a valid customer'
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
                          ? VyaPoraTheme.warningAmber.withValues(alpha: 0.1)
                          : VyaPoraTheme.accentTeal.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          selectedCustomer.outstandingBalance > 0
                              ? 'Balance to Collect: ${currency.format(selectedCustomer.outstandingBalance)}'
                              : 'No pending balance for ${selectedCustomer.name}',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: selectedCustomer.outstandingBalance > 0
                                ? VyaPoraTheme.warningAmber
                                : VyaPoraTheme.accentTeal,
                          ),
                        ),
                        if (selectedCustomer.outstandingBalance > 0)
                          ActionChip(
                            label: Text(
                              'Fill Full ${currency.format(selectedCustomer.outstandingBalance)}',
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
                  decoration: const InputDecoration(
                    labelText: 'Amount Received (INR) *',
                    prefixText: '₹ ',
                  ),
                  validator: (v) {
                    final val = double.tryParse((v ?? '').trim());
                    if (val == null || val <= 0) return 'Enter amount > 0';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _method,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'How was it Paid?'),
                  items: const [
                    DropdownMenuItem(
                      value: 'upi',
                      child: Text(
                        'UPI (GPay / PhonePe / Paytm)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'cash',
                      child: Text('Cash', overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem(
                      value: 'other',
                      child: Text(
                        'Bank / Other',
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
                  decoration: const InputDecoration(labelText: 'Note (optional)'),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _recordPayment,
                    icon: const Icon(Icons.payments_outlined),
                    label: Text(
                      _saving ? 'Saving...' : 'Save Payment Received',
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
              title: 'Payment History',
              subtitle: '${payments.length} collection entries',
            ),
            const SizedBox(height: 10),
            if (payments.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('No payments recorded yet.')),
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

