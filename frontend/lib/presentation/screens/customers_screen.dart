import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../domain/models/phase2_models.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';
import '../widgets/payment_reminder_dialog.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
    this.initialCustomerId,
    this.onCreateBillFor,
    this.onCollectPaymentFor,
  });

  final WorkspaceController workspace;
  final bool isDesktop;
  final String? initialCustomerId;
  final void Function(Customer customer)? onCreateBillFor;
  final void Function(Customer customer)? onCollectPaymentFor;

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  String _query = '';
  Customer? _selectedCustomer;

  @override
  void initState() {
    super.initState();
    _syncInitialCustomer();
  }

  @override
  void didUpdateWidget(covariant CustomersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialCustomerId != null &&
        widget.initialCustomerId != oldWidget.initialCustomerId) {
      _syncInitialCustomer();
    }
  }

  void _syncInitialCustomer() {
    if (widget.initialCustomerId == null) return;
    final found = widget.workspace.customers
        .where((c) => c.id == widget.initialCustomerId)
        .firstOrNull;
    if (found != null) {
      _selectedCustomer = found;
    }
  }

  Future<void> _openCustomerForm([Customer? existing]) async {
    final strings = AppStrings.of(context);
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    final balCtrl = TextEditingController(text: '0');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    DateTime? selectedDueDate = existing?.dueDate;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
        title: Text(
          existing == null
              ? strings.t('add_customer')
              : strings.t('edit_customer'),
        ),
        content: SizedBox(
          width: 420,
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: strings.t('customer_name_req'),
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? strings.t('customer_name_req') : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: strings.t('mobile_number_req'),
                    ),
                    validator: (v) => (v == null || v.trim().length < 7)
                        ? strings.t('mobile_number_req')
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: addressCtrl,
                    decoration: InputDecoration(labelText: strings.t('address_opt')),
                  ),
                  if (existing == null) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: balCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Previous Balance Owed (INR)',
                        helperText: 'Enter 0 if starting fresh',
                        prefixText: '₹ ',
                      ),
                      validator: (v) {
                        final parsed = double.tryParse((v ?? '').trim());
                        if (parsed == null || parsed < 0) {
                          return 'Enter 0 or a positive number';
                        }
                        return null;
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Payment Due Date (optional)'),
                    subtitle: Text(
                      selectedDueDate != null
                          ? DateFormat.yMMMd().format(selectedDueDate!.toLocal())
                          : 'Not set',
                    ),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        if (selectedDueDate != null)
                          IconButton(
                            onPressed: () =>
                                setDialogState(() => selectedDueDate = null),
                            icon: const Icon(Icons.clear, size: 18),
                          ),
                        TextButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: selectedDueDate ?? DateTime.now(),
                              firstDate: DateTime.now().subtract(
                                const Duration(days: 365),
                              ),
                              lastDate: DateTime.now().add(
                                const Duration(days: 365 * 2),
                              ),
                            );
                            if (picked != null) {
                              setDialogState(() => selectedDueDate = picked);
                            }
                          },
                          child: const Text('Pick Date'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Notes'),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(ctx).pop(true);
              }
            },
            child: Text(existing == null ? 'Add Customer' : 'Save Changes'),
          ),
        ],
      ),
      ),
    );

    if (saved != true || !mounted) return;
    try {
      if (existing == null) {
        await widget.workspace.addCustomer(
          name: nameCtrl.text,
          phone: phoneCtrl.text,
          address: addressCtrl.text,
          openingBalance: double.tryParse(balCtrl.text.trim()) ?? 0.0,
          dueDate: selectedDueDate,
          notes: notesCtrl.text,
        );
      } else {
        await widget.workspace.updateCustomer(
          existing,
          name: nameCtrl.text,
          phone: phoneCtrl.text,
          address: addressCtrl.text,
          dueDate: selectedDueDate,
          clearDueDate: selectedDueDate == null,
          notes: notesCtrl.text,
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _deleteCustomer(Customer customer) async {
    final ok = await confirmActionDialog(
      context,
      title: 'Delete Customer?',
      message:
          'Remove ${customer.name} from customer list? Transaction history will be preserved.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await widget.workspace.deleteCustomer(customer.id);
    if (_selectedCustomer?.id == customer.id && mounted) {
      setState(() => _selectedCustomer = null);
    }
  }

  void _openProfileSheet(Customer customer) {
    if (widget.isDesktop) {
      setState(() => _selectedCustomer = customer);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        builder: (_, controller) => SingleChildScrollView(
          controller: controller,
          padding: const EdgeInsets.all(20),
          child: _CustomerProfilePanel(
            customer: customer,
            transactions: widget.workspace.localTransactions
                .where(
                  (t) =>
                      t.customerId == customer.id ||
                      (t.customerId == null && t.customerName == customer.name),
                )
                .toList(),
            reversedIds: widget.workspace.reversedTransactionIds,
            merchantName: widget.workspace.settings.businessName,
            upiId: widget.workspace.settings.upiId,
            onEdit: () {
              Navigator.of(ctx).pop();
              _openCustomerForm(customer);
            },
            onCreateBill: widget.onCreateBillFor == null
                ? null
                : () {
                    Navigator.of(ctx).pop();
                    widget.onCreateBillFor!(customer);
                  },
            onCollectPayment: widget.onCollectPaymentFor == null
                ? null
                : () {
                    Navigator.of(ctx).pop();
                    widget.onCollectPaymentFor!(customer);
                  },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final filtered = widget.workspace.customers.where((c) {
      final q = _query.trim().toLowerCase();
      if (q.isEmpty) return true;
      return c.name.toLowerCase().contains(q) || c.phone.toLowerCase().contains(q);
    }).toList();

    final selected = _selectedCustomer != null
        ? widget.workspace.customers
            .where((c) => c.id == _selectedCustomer!.id)
            .firstOrNull
        : (filtered.isNotEmpty ? filtered.first : null);

    return Padding(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: strings.t('customers_title'),
            subtitle:
                '${widget.workspace.customers.length} • ${strings.t('you_will_get')}: ${currency.format(widget.workspace.totalOutstandingCredit)}',
            trailing: FilledButton.icon(
              onPressed: () => _openCustomerForm(),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
              label: Text(strings.t('add_customer')),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search customers by name or phone...',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: filtered.isEmpty
                ? EmptyStateCard(
                    icon: Icons.people_outline_rounded,
                    title: 'No matching customers',
                    message:
                        'Try a different search term or add a new customer to start tracking khata.',
                    actionLabel: 'Add Customer',
                    onAction: () => _openCustomerForm(),
                  )
                : widget.isDesktop
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 3,
                            child: _CustomerList(
                              customers: filtered,
                              selectedId: selected?.id,
                              currency: currency,
                              onTap: (c) => setState(() => _selectedCustomer = c),
                              onEdit: _openCustomerForm,
                              onDelete: _deleteCustomer,
                            ),
                          ),
                          const SizedBox(width: 16),
                          if (selected != null)
                            Expanded(
                              flex: 2,
                              child: SingleChildScrollView(
                                child: Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(20),
                                    child: _CustomerProfilePanel(
                                      customer: selected,
                                      transactions: widget.workspace.localTransactions
                                          .where(
                                            (t) =>
                                                t.customerId == selected.id ||
                                                (t.customerId == null &&
                                                    t.customerName == selected.name),
                                          )
                                          .toList(),
                                      reversedIds: widget.workspace.reversedTransactionIds,
                                      merchantName: widget.workspace.settings.businessName,
                                      upiId: widget.workspace.settings.upiId,
                                      onEdit: () => _openCustomerForm(selected),
                                      onCreateBill: widget.onCreateBillFor == null
                                          ? null
                                          : () => widget.onCreateBillFor!(selected),
                                      onCollectPayment: widget.onCollectPaymentFor == null
                                          ? null
                                          : () => widget.onCollectPaymentFor!(selected),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      )
                    : _CustomerList(
                        customers: filtered,
                        selectedId: null,
                        currency: currency,
                        onTap: _openProfileSheet,
                        onEdit: _openCustomerForm,
                        onDelete: _deleteCustomer,
                      ),
          ),
        ],
      ),
    );
  }
}

class _CustomerList extends StatelessWidget {
  const _CustomerList({
    required this.customers,
    required this.selectedId,
    required this.currency,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  final List<Customer> customers;
  final String? selectedId;
  final NumberFormat currency;
  final void Function(Customer) onTap;
  final void Function(Customer) onEdit;
  final void Function(Customer) onDelete;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      itemCount: customers.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final c = customers[index];
        final isSelected = c.id == selectedId;
        return Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: isSelected
                  ? Theme.of(context).colorScheme.secondary
                  : Theme.of(context).colorScheme.outlineVariant,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: InkWell(
            onTap: () => onTap(c),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor:
                            VyaPoraTheme.primaryNavy.withValues(alpha: 0.1),
                        child: Text(
                          c.name.isNotEmpty ? c.name[0].toUpperCase() : '?',
                          style: const TextStyle(
                            color: VyaPoraTheme.primaryNavy,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              c.phone,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: VyaPoraTheme.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            currency.format(c.outstandingBalance),
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15.5,
                              color: c.outstandingBalance > 0
                                  ? VyaPoraTheme.warningAmber
                                  : VyaPoraTheme.accentTeal,
                            ),
                          ),
                          Text(
                            c.outstandingBalance > 0 ? 'To Collect' : 'Paid',
                            style: const TextStyle(
                              fontSize: 11,
                              color: VyaPoraTheme.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton.icon(
                        onPressed: () => onTap(c),
                        icon: const Icon(Icons.menu_book_outlined, size: 16),
                        label: const Text('Open Khata'),
                      ),
                      TextButton.icon(
                        onPressed: () => onEdit(c),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Edit'),
                      ),
                      TextButton.icon(
                        onPressed: () => onDelete(c),
                        style: TextButton.styleFrom(
                          foregroundColor: VyaPoraTheme.dangerRed,
                        ),
                        icon: const Icon(Icons.delete_outline, size: 16),
                        label: const Text('Remove'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CustomerProfilePanel extends StatelessWidget {
  const _CustomerProfilePanel({
    required this.customer,
    required this.transactions,
    required this.reversedIds,
    required this.merchantName,
    required this.upiId,
    required this.onEdit,
    this.onCreateBill,
    this.onCollectPayment,
  });

  final Customer customer;
  final List<LocalTransaction> transactions;
  final Set<String> reversedIds;
  final String merchantName;
  final String upiId;
  final VoidCallback onEdit;
  final VoidCallback? onCreateBill;
  final VoidCallback? onCollectPayment;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final creditHistory = transactions
        .where(
          (t) =>
              t.txType == LocalTxType.creditSale && !reversedIds.contains(t.id),
        )
        .toList();
    final paymentHistory = transactions
        .where(
          (t) =>
              !reversedIds.contains(t.id) &&
              (t.txType == LocalTxType.payment ||
                  ((t.txType == LocalTxType.cashSale ||
                          t.txType == LocalTxType.creditSale) &&
                      t.paymentAmount > 0)),
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    customer.name,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    customer.phone,
                    style: const TextStyle(color: VyaPoraTheme.textMuted),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('Edit'),
            ),
          ],
        ),
        if (customer.notes.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            customer.notes,
            style: const TextStyle(fontSize: 13, color: VyaPoraTheme.textMuted),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (onCreateBill != null)
              FilledButton.icon(
                onPressed: onCreateBill,
                icon: const Icon(Icons.point_of_sale_rounded, size: 17),
                label: const Text('Create Bill'),
              ),
            if (onCollectPayment != null && customer.outstandingBalance > 0)
              FilledButton.tonalIcon(
                onPressed: onCollectPayment,
                icon: const Icon(Icons.currency_rupee_rounded, size: 17),
                label: const Text('Collect Money'),
              ),
            if (customer.outstandingBalance > 0)
              OutlinedButton.icon(
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (_) => PaymentReminderDialog(
                      customer: customer,
                      merchantName: merchantName,
                      upiId: upiId,
                    ),
                  );
                },
                icon: const Icon(Icons.message_outlined, size: 17),
                label: const Text('Remind'),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Wrap(
            spacing: 20,
            runSpacing: 12,
            children: [
              _StatCol('To Collect', currency.format(customer.outstandingBalance)),
              _StatCol('Total on Credit', currency.format(customer.totalCreditGiven)),
              _StatCol('Money Paid', currency.format(customer.totalPaid)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Credit Bills',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        if (creditHistory.isEmpty)
          const Text(
            'No credit bills yet.',
            style: TextStyle(fontSize: 13, color: VyaPoraTheme.textMuted),
          )
        else
          ...creditHistory.map(
            (t) => ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(t.itemDetails.isEmpty ? 'Credit bill' : t.itemDetails),
              subtitle: Text(
                DateFormat.yMMMd().add_jm().format(t.timestamp.toLocal()),
              ),
              trailing: Text(
                currency.format(t.totalAmount - t.paymentAmount),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: VyaPoraTheme.warningAmber,
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        const Text(
          'Payments Received',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        if (paymentHistory.isEmpty)
          const Text(
            'No payments recorded.',
            style: TextStyle(fontSize: 13, color: VyaPoraTheme.textMuted),
          )
        else
          ...paymentHistory.map(
            (t) => ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${t.paymentMethod.toUpperCase()} • ${t.txType.label}'),
              subtitle: Text(
                DateFormat.yMMMd().add_jm().format(t.timestamp.toLocal()),
              ),
              trailing: Text(
                currency.format(t.paymentAmount),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: VyaPoraTheme.accentTeal,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _StatCol extends StatelessWidget {
  const _StatCol(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: VyaPoraTheme.textMuted),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
        ),
      ],
    );
  }
}

