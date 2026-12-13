import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../core/app_strings.dart';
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
    this.initialCustomerId,
    this.onGoToCustomers,
    this.onGoToInventory,
  });

  final WorkspaceController workspace;
  final bool isDesktop;
  final String? initialCustomerId;
  final VoidCallback? onGoToCustomers;
  final VoidCallback? onGoToInventory;

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _paidCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  String? _selectedCustomerId;
  String _productQuery = '';
  final Map<String, int> _cart = {};
  String _paymentMode = 'cash'; // cash | upi | credit | partial
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _selectedCustomerId = widget.initialCustomerId;
  }

  @override
  void didUpdateWidget(covariant BillingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialCustomerId != null &&
        widget.initialCustomerId != oldWidget.initialCustomerId) {
      _selectedCustomerId = widget.initialCustomerId;
    }
  }

  @override
  void dispose() {
    _paidCtrl.dispose();
    _notesCtrl.dispose();
    _scrollCtrl.dispose();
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
    final strings = AppStrings.of(context);
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final customers = widget.workspace.customers;
    final products = widget.workspace.products;

    if (customers.isEmpty || products.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: EmptyStateCard(
            icon: Icons.point_of_sale_rounded,
            title: 'Setup Required for Billing',
            message: customers.isEmpty
                ? 'Add your first customer before creating a bill.'
                : 'Add at least one item in Inventory before creating a bill.',
            actionLabel:
                customers.isEmpty ? 'Add Customer' : 'Add Item in Inventory',
            onAction: customers.isEmpty
                ? widget.onGoToCustomers
                : widget.onGoToInventory,
          ),
        ),
      );
    }

    final filteredProducts = products.where((p) {
      final q = _productQuery.trim().toLowerCase();
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.category.toLowerCase().contains(q) ||
          p.sku.toLowerCase().contains(q);
    }).toList();

    final resolvedCustomerId =
        customers.any((c) => c.id == _selectedCustomerId)
            ? _selectedCustomerId!
            : customers.first.id;
    _selectedCustomerId = resolvedCustomerId;

    final productSelector = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: strings.t('choose_items_bill'),
              subtitle: strings.t('search_tap_plus'),
            ),
            const SizedBox(height: 12),
            TextField(
              decoration: InputDecoration(
                hintText: strings.t('search_item_name_cat'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _productQuery = v),
            ),
            const SizedBox(height: 12),
            if (filteredProducts.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Center(child: Text(strings.t('no_items_match'))),
              )
            else
              ...filteredProducts.map((p) {
                final qty = _cart[p.id] ?? 0;
                final outOfStock = p.stockQty <= 0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: qty > 0
                          ? VyaPoraTheme.primaryNavy.withValues(alpha: 0.05)
                          : Theme.of(context).scaffoldBackgroundColor,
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
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                outOfStock
                                    ? '${currency.format(p.price)} / ${p.unit} • Out of stock'
                                    : '${currency.format(p.price)} / ${p.unit} • ${p.stockQty} left',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: outOfStock
                                      ? VyaPoraTheme.dangerRed
                                      : VyaPoraTheme.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton.filledTonal(
                          tooltip: 'Decrease quantity',
                          onPressed: qty > 0 ? () => _setQty(p, qty - 1) : null,
                          icon: const Icon(Icons.remove_rounded),
                        ),
                        SizedBox(
                          width: 34,
                          child: Text(
                            '$qty',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        IconButton.filledTonal(
                          tooltip: 'Increase quantity',
                          onPressed: outOfStock ? null : () => _setQty(p, qty + 1),
                          icon: const Icon(Icons.add_rounded),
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
              SectionHeader(title: strings.t('customer_payment_step')),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('billing_customer_$resolvedCustomerId'),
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
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _paymentMode,
                isExpanded: true,
                decoration: InputDecoration(labelText: strings.t('how_paying')),
                items: [
                  DropdownMenuItem(value: 'cash', child: Text(strings.t('paid_cash_full'))),
                  DropdownMenuItem(value: 'upi', child: Text(strings.t('paid_upi_full'))),
                  DropdownMenuItem(value: 'credit', child: Text(strings.t('add_khata_credit'))),
                  DropdownMenuItem(value: 'partial', child: Text(strings.t('part_cash_khata'))),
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
                  decoration: InputDecoration(
                    labelText: strings.t('amount_paid_now'),
                    prefixText: '₹ ',
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (v) {
                    final parsed = double.tryParse((v ?? '').trim());
                    if (parsed == null || parsed <= 0 || parsed >= _subtotal) {
                      return strings.t('enter_valid_amount');
                    }
                    return null;
                  },
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _notesCtrl,
                decoration: InputDecoration(labelText: strings.t('note_optional')),
              ),
              const Divider(height: 28),
              _SummaryRow(strings.t('items_label'), '${_lineItems.length}'),
              const SizedBox(height: 6),
              _SummaryRow(strings.t('subtotal_label'), currency.format(_subtotal)),
              const SizedBox(height: 6),
              _SummaryRow(strings.t('total_bill'), currency.format(_subtotal), bold: true),
              const SizedBox(height: 6),
              _SummaryRow(strings.t('paid_now'), currency.format(_paidAmount)),
              const SizedBox(height: 6),
              _SummaryRow(
                strings.t('remaining_due'),
                currency.format(_remainingBalance),
                highlight: _remainingBalance > 0,
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _submitting ? null : _submitBill,
                  icon: const Icon(Icons.check_circle_outline),
                  label: Text(
                    _submitting
                        ? strings.t('saving_bill')
                        : strings.t('save_complete_bill'),
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (widget.isDesktop) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: productSelector),
            const SizedBox(width: 16),
            Expanded(flex: 2, child: summaryPanel),
          ],
        ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: _scrollCtrl,
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                summaryPanel,
                const SizedBox(height: 16),
                productSelector,
              ],
            ),
          ),
        ),
        if (_lineItems.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: Theme.of(context).cardTheme.color,
              border: const Border(top: BorderSide(color: VyaPoraTheme.borderGrey)),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${_lineItems.length} item${_lineItems.length == 1 ? '' : 's'} • Total ${currency.format(_subtotal)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14.5,
                          ),
                        ),
                        Text(
                          _remainingBalance > 0
                              ? strings.tf('khata_credit_amount', {
                                  'amount': currency.format(_remainingBalance),
                                })
                              : strings.t('paid_in_full'),
                          style: const TextStyle(
                            fontSize: 12,
                            color: VyaPoraTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _submitting ? null : _submitBill,
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: Text(
                      _submitting
                          ? strings.t('saving')
                          : strings.t('complete_bill'),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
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
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: bold
                  ? Theme.of(context).colorScheme.onSurface
                  : Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: bold ? 17 : 14,
              fontWeight: bold || highlight ? FontWeight.w800 : FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: highlight
                  ? VyaPoraTheme.warningAmber
                  : Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}

