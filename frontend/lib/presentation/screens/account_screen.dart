import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/app_theme.dart';
import '../../domain/models/phase2_models.dart';
import '../../domain/services/backup_service.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';
import 'customers_screen.dart';

enum AccountSubsection {
  customerKhata('Customer Khata'),
  supplierKhata('Supplier Khata'),
  downloadBackup('Download Backup');

  const AccountSubsection(this.label);
  final String label;
}

class AccountScreen extends StatefulWidget {
  const AccountScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
    this.initialSubsection = AccountSubsection.customerKhata,
  });

  final WorkspaceController workspace;
  final bool isDesktop;
  final AccountSubsection initialSubsection;

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  late AccountSubsection _subsection;
  Supplier? _selectedSupplier;
  String _supplierQuery = '';

  @override
  void initState() {
    super.initState();
    _subsection = widget.initialSubsection;
  }

  @override
  void didUpdateWidget(covariant AccountScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSubsection != widget.initialSubsection) {
      _subsection = widget.initialSubsection;
    }
  }

  Future<void> _openSupplierForm([Supplier? existing]) async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final addrCtrl = TextEditingController(text: existing?.address ?? '');
    final balCtrl = TextEditingController(text: '0');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Supplier' : 'Edit Supplier'),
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
                    decoration: const InputDecoration(labelText: 'Supplier Name *'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Phone Number *'),
                    validator: (v) => (v == null || v.trim().length < 7)
                        ? 'Enter valid phone'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: addrCtrl,
                    decoration: const InputDecoration(labelText: 'Address (optional)'),
                  ),
                  if (existing == null) ...[
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: balCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Opening Payable (INR)',
                        prefixText: '₹ ',
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: notesCtrl,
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
            child: Text(existing == null ? 'Add Supplier' : 'Save'),
          ),
        ],
      ),
    );

    if (ok != true || !mounted) return;
    try {
      if (existing == null) {
        await widget.workspace.addSupplier(
          name: nameCtrl.text,
          phone: phoneCtrl.text,
          address: addrCtrl.text,
          openingPayable: double.tryParse(balCtrl.text.trim()) ?? 0.0,
          notes: notesCtrl.text,
        );
      } else {
        await widget.workspace.updateSupplier(
          existing.copyWith(
            name: nameCtrl.text.trim(),
            phone: phoneCtrl.text.trim(),
            address: addrCtrl.text.trim(),
            notes: notesCtrl.text.trim(),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _openSupplierTxDialog(Supplier supplier, bool isPurchase) async {
    final formKey = GlobalKey<FormState>();
    final amtCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    var method = isPurchase ? 'credit' : 'upi';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isPurchase
              ? 'Record Purchase • ${supplier.name}'
              : 'Pay Supplier • ${supplier.name}',
        ),
        content: SizedBox(
          width: 400,
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: amtCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount (INR) *',
                    prefixText: '₹ ',
                  ),
                  validator: (v) {
                    final n = double.tryParse((v ?? '').trim());
                    if (n == null || n <= 0) return 'Enter amount > 0';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Method'),
                  items: [
                    if (isPurchase)
                      const DropdownMenuItem(value: 'credit', child: Text('Credit (Payable)')),
                    const DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    const DropdownMenuItem(value: 'upi', child: Text('UPI')),
                    const DropdownMenuItem(value: 'other', child: Text('Other')),
                  ],
                  onChanged: (v) {
                    if (v != null) method = v;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'Notes'),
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
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(ctx).pop(true);
              }
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );

    if (ok != true || !mounted) return;
    try {
      final amount = double.parse(amtCtrl.text.trim());
      if (isPurchase) {
        await widget.workspace.recordSupplierPurchase(
          supplierId: supplier.id,
          amount: amount,
          paymentMethod: method,
          notes: notesCtrl.text,
        );
      } else {
        await widget.workspace.recordSupplierPayment(
          supplierId: supplier.id,
          amount: amount,
          paymentMethod: method,
          notes: notesCtrl.text,
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _downloadJsonBackup() async {
    final backup = BackupService(widget.workspace.database);
    try {
      await backup.shareJsonBackup();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('JSON backup generated successfully.')),
      );
    } catch (_) {
      final json = await backup.buildJsonBackup();
      await Clipboard.setData(ClipboardData(text: json));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('JSON backup copied to clipboard.')),
      );
    }
  }

  Future<void> _downloadCsvBackup() async {
    final backup = BackupService(widget.workspace.database);
    try {
      await backup.shareCsvBackup();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('CSV backup generated successfully.')),
      );
    } catch (_) {
      final csv = await backup.buildCsvBackup();
      await Clipboard.setData(ClipboardData(text: csv));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('CSV backup copied to clipboard.')),
      );
    }
  }

  Future<void> _restoreBackup() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final bytes = picked.files.first.bytes;
      if (bytes == null) {
        throw Exception('Unable to read selected backup file.');
      }
      final content = utf8.decode(bytes);
      final result =
          await BackupService(widget.workspace.database).restoreFromJson(content);
      await widget.workspace.refreshAll();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Restored ${result.customersRestored} customer(s), '
            '${result.suppliersRestored} supplier(s), '
            '${result.productsRestored} product(s).',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Restore failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            widget.isDesktop ? 24 : 16,
            16,
            widget.isDesktop ? 24 : 16,
            4,
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: AccountSubsection.values
                  .map(
                    (s) => Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(s.label),
                        selected: _subsection == s,
                        onSelected: (_) => setState(() => _subsection = s),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
        Expanded(
          child: switch (_subsection) {
            AccountSubsection.customerKhata => CustomersScreen(
                workspace: widget.workspace,
                isDesktop: widget.isDesktop,
              ),
            AccountSubsection.supplierKhata => _buildSupplierKhata(),
            AccountSubsection.downloadBackup => _buildBackupView(),
          },
        ),
      ],
    );
  }

  Widget _buildSupplierKhata() {
    final currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹');
    final q = _supplierQuery.trim().toLowerCase();
    final filtered = widget.workspace.suppliers.where((s) {
      if (q.isEmpty) return true;
      return s.name.toLowerCase().contains(q) || s.phone.toLowerCase().contains(q);
    }).toList();
    final totalPayable = filtered.fold<double>(0.0, (sum, s) => sum + s.payableBalance);
    final selected = _selectedSupplier != null
        ? widget.workspace.suppliers
            .where((s) => s.id == _selectedSupplier!.id)
            .firstOrNull
        : (filtered.isNotEmpty ? filtered.first : null);

    return Padding(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            title: 'Supplier Khata (Payables)',
            subtitle:
                '${widget.workspace.suppliers.length} suppliers • Total Payable: ${currency.format(totalPayable)}',
            trailing: FilledButton.icon(
              onPressed: () => _openSupplierForm(),
              icon: const Icon(Icons.add_business_outlined, size: 18),
              label: const Text('Add Supplier'),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            decoration: const InputDecoration(
              hintText: 'Search suppliers by name or phone...',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => _supplierQuery = v),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: filtered.isEmpty
                ? EmptyStateCard(
                    icon: Icons.storefront_outlined,
                    title: 'No suppliers recorded',
                    message:
                        'Supplier Khata stays strictly separate from Customer Khata.',
                    actionLabel: 'Add Supplier',
                    onAction: () => _openSupplierForm(),
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final s = filtered[index];
                      final txs = widget.workspace.supplierTransactions
                          .where((t) => t.supplierId == s.id)
                          .toList();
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
                                          s.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15.5,
                                          ),
                                        ),
                                        Text(
                                          '${s.phone}${s.address.isNotEmpty ? ' • ${s.address}' : ''}',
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
                                        currency.format(s.payableBalance),
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 16,
                                          color: s.payableBalance > 0
                                              ? VyaPoraTheme.dangerRed
                                              : VyaPoraTheme.accentTeal,
                                        ),
                                      ),
                                      const Text(
                                        'Payable',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: VyaPoraTheme.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Total Purchases: ${currency.format(s.totalPurchases)} • Paid: ${currency.format(s.totalPaid)} • Entries: ${txs.length}',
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
                                  FilledButton.tonal(
                                    onPressed: () => _openSupplierTxDialog(s, true),
                                    child: const Text('Record Purchase'),
                                  ),
                                  OutlinedButton(
                                    onPressed: s.payableBalance > 0
                                        ? () => _openSupplierTxDialog(s, false)
                                        : null,
                                    child: const Text('Pay Supplier'),
                                  ),
                                  TextButton(
                                    onPressed: () => _openSupplierForm(s),
                                    child: const Text('Edit'),
                                  ),
                                ],
                              ),
                              if (selected?.id == s.id && txs.isNotEmpty) ...[
                                const Divider(height: 18),
                                ...txs.take(4).map(
                                      (t) => ListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        title: Text(
                                          '${t.txType == 'purchase' ? 'Purchase' : 'Payment'} (${t.paymentMethod.toUpperCase()})',
                                        ),
                                        subtitle: Text(
                                          DateFormat.yMMMd()
                                              .add_jm()
                                              .format(t.timestamp.toLocal()),
                                        ),
                                        trailing: Text(
                                          currency.format(t.amount),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                              ],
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

  Widget _buildBackupView() {
    return ListView(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      children: [
        const SectionHeader(
          title: 'Business Data Backup & Restore',
          subtitle:
              'Export Customers, Suppliers, Inventory, Sales, Payments, Stock Movements & History',
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Records included: ${widget.workspace.customers.length} customers, '
                  '${widget.workspace.suppliers.length} suppliers, '
                  '${widget.workspace.products.length} products, '
                  '${widget.workspace.localTransactions.length} transactions, '
                  '${widget.workspace.historyEntries.length} audit entries.',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: _downloadJsonBackup,
                      icon: const Icon(Icons.data_object_rounded, size: 18),
                      label: const Text('Download JSON Backup'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _downloadCsvBackup,
                      icon: const Icon(Icons.table_chart_outlined, size: 18),
                      label: const Text('Download CSV Export'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _restoreBackup,
                      icon: const Icon(Icons.restore_rounded, size: 18),
                      label: const Text('Restore from JSON Backup'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

