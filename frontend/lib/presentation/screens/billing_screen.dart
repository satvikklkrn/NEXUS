import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/app_theme.dart';
import '../../domain/models/phase2_models.dart';
import '../../domain/services/billing_service.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';

class BillingScreen extends StatefulWidget {
  const BillingScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
  });

  final WorkspaceController workspace;
  final bool isDesktop;

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _paidCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  String? _selectedCustomerId;
  final Map<String, int> _cart = {};
  String _paymentMode = 'cash'; // cash | upi | credit | partial
  bool _submitting = false;

  @override
  void dispose() {
    _paidCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  List<BillLineItem> get _lineItems {
    final items = <BillLineItem>[];
    for (final p in widget.workspace.products) {
      final qty = _cart[p.id] ?? 0;
      if (qty > 0) {
        items.add(BillLineItem(product: p, quantity: qty));
      }
    }
    return items;
  }

  BillingCalculation get _calc => BillingService.calculate(
        items: _lineItems,
        paymentMode: _paymentMode,
        enteredPaidAmount: double.tryParse(_paidCtrl.text.trim()) ?? 0.0,
      );

  double get _subtotal => _calc.subtotal;
  double get _paidAmount => _calc.paidAmount;
  double get _remainingBalance => _calc.remainingCredit;

  void _setQty(Product product, int nextQty) {
    if (nextQty > product.stockQty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Only ${product.stockQty} ${product.unit} available for ${product.name}.',
          ),
        ),
      );
      return;
    }
    setState(() {
      if (nextQty <= 0) {
        _cart.remove(product.id);
      } else {
        _cart[product.id] = nextQty;
      }
    });
  }

  Future<void> _submitBill() async {
    final customers = widget.workspace.customers;
    if (customers.isEmpty) return;
    final customer = customers.firstWhere(
      (c) => c.id == _selectedCustomerId,
      orElse: () => customers.first,
    );

    if (_lineItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one product to create a bill.')),
      );
      return;
    }

    if (!_formKey.currentState!.validate()) return;

    final confirmed = await confirmActionDialog(
      context,
      title: 'Confirm Bill',
      message:
          'Create bill of ₹${_subtotal.toStringAsFixed(2)} for ${customer.name} '
          '(Paid: ₹${_paidAmount.toStringAsFixed(2)}, Remaining Credit: ₹${_remainingBalance.toStringAsFixed(2)})?',
      confirmLabel: 'Create Bill',
    );
    if (!confirmed || !mounted) return;

    setState(() => _submitting = true);
    try {
      await widget.workspace.createBill(
        customer: customer,
        items: _lineItems,
        paymentMode: _paymentMode,
        paidAmount: _paidAmount,
        notes: _notesCtrl.text,
        submissionId: const Uuid().v4(),
      );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _cart.clear();
        _paidCtrl.clear();
        _notesCtrl.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bill saved to local database.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final customers = widget.workspace.customers;
    final products = widget.workspace.products;

    if (customers.isEmpty || products.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: EmptyStateCard(
          icon: Icons.point_of_sale_rounded,
          title: 'Setup Required for Billing',
          message: 'Add at least one customer and one product before creating a bill.',
        ),
      );
    }

    _selectedCustomerId ??= customers.first.id;

    final productSelector = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader(
              title: 'Select Products & Quantities',
              subtitle: 'Tap + to add items to the current bill',
            ),
            const SizedBox(height: 12),
            ...products.map((p) {
              final qty = _cart[p.id] ?? 0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: qty > 0
                        ? VyaPoraTheme.primaryNavy.withValues(alpha: 0.04)
                        : VyaPoraTheme.surfaceBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: qty > 0
                          ? VyaPoraTheme.primaryNavy
                          : VyaPoraTheme.borderGrey,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              '${currency.format(p.price)} / ${p.unit} • Stock: ${p.stockQty}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: VyaPoraTheme.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: qty > 0 ? () => _setQty(p, qty - 1) : null,
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      SizedBox(
                        width: 30,
                        child: Text(
                          '$qty',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        onPressed: () => _setQty(p, qty + 1),
                        icon: const Icon(
                          Icons.add_circle_outline,
                          color: VyaPoraTheme.primaryNavy,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );

    final summaryPanel = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader(title: 'Customer & Payment'),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _selectedCustomerId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Select Customer'),
                items: customers
                    .map(
                      (c) => DropdownMenuItem(
                        value: c.id,
                        child: Text(
                          '${c.name} (Due: ${currency.format(c.outstandingBalance)})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _selectedCustomerId = v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _paymentMode,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Payment Mode'),
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('Full Cash')),
                  DropdownMenuItem(value: 'upi', child: Text('Full UPI')),
                  DropdownMenuItem(value: 'credit', child: Text('Full Credit (Khata)')),
                  DropdownMenuItem(value: 'partial', child: Text('Partial Payment')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _paymentMode = v);
                },
              ),
              if (_paymentMode == 'partial') ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _paidCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount Paid Now (INR)',
                    prefixText: '₹ ',
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (v) {
                    final parsed = double.tryParse((v ?? '').trim());
                    if (parsed == null || parsed <= 0 || parsed >= _subtotal) {
                      return 'Enter partial amount between ₹1 and ₹${_subtotal.toStringAsFixed(0)}';
                    }
                    return null;
                  },
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _notesCtrl,
                decoration: const InputDecoration(labelText: 'Bill Notes (optional)'),
              ),
              const Divider(height: 28),
              _SummaryRow('Items', '${_lineItems.length}'),
              const SizedBox(height: 6),
              _SummaryRow('Subtotal', currency.format(_subtotal)),
              const SizedBox(height: 6),
              _SummaryRow('Total Bill', currency.format(_subtotal), bold: true),
              const SizedBox(height: 6),
              _SummaryRow('Paid Now', currency.format(_paidAmount)),
              const SizedBox(height: 6),
              _SummaryRow(
                'Remaining Balance',
                currency.format(_remainingBalance),
                highlight: _remainingBalance > 0,
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _submitting ? null : _submitBill,
                  icon: const Icon(Icons.check_circle_outline),
                  label: Text(_submitting ? 'Saving...' : 'Complete Bill'),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return SingleChildScrollView(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      child: widget.isDesktop
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: productSelector),
                const SizedBox(width: 16),
                Expanded(flex: 2, child: summaryPanel),
              ],
            )
          : Column(
              children: [
                productSelector,
                const SizedBox(height: 16),
                summaryPanel,
              ],
            ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow(
    this.label,
    this.value, {
    this.bold = false,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool bold;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: bold ? VyaPoraTheme.textPrimary : VyaPoraTheme.textMuted,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: bold ? 17 : 14,
            fontWeight: bold || highlight ? FontWeight.w800 : FontWeight.w600,
            color: highlight
                ? VyaPoraTheme.warningAmber
                : VyaPoraTheme.textPrimary,
          ),
        ),
      ],
    );
  }
}

