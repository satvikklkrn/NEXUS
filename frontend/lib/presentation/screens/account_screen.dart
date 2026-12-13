import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/app_strings.dart';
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
      final fileName = await backup.shareJsonBackup();
      await widget.workspace.refreshAll();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Backup created: $fileName')),
      );
    } catch (_) {
      try {
        final json = await backup.buildJsonBackup();
        await Clipboard.setData(ClipboardData(text: json));
        await backup.recordBackupTimestamp();
        await widget.workspace.refreshAll();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Share unavailable; JSON backup copied to clipboard.'),
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not create backup: $e')),
        );
      }
    }
  }

  Future<void> _downloadCsvBackup() async {
    final backup = BackupService(widget.workspace.database);
    try {
      final fileName = await backup.shareCsvBackup();
      await widget.workspace.refreshAll();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('CSV exported: $fileName')),
      );
    } catch (_) {
      try {
        final csv = await backup.buildCsvBackup();
        await Clipboard.setData(ClipboardData(text: csv));
        await backup.recordBackupTimestamp();
        await widget.workspace.refreshAll();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Share unavailable; CSV backup copied to clipboard.'),
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not export CSV: $e')),
        );
      }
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
      final file = picked.files.first;
      final bytes = file.bytes;
      if (bytes == null) {
        throw Exception('Unable to read selected backup file.');
      }
      final content = utf8.decode(bytes);
      final backupService = BackupService(widget.workspace.database);
      final validated = backupService.validateAndParseBackup(content);
      if (!mounted) return;

      final replaceExisting = await _confirmRestoreDialog(
        fileName: file.name,
        preview: validated.preview,
      );
      if (replaceExisting == null) return;

      final result = await backupService.restoreFromValidated(
        validated,
        replaceExisting: replaceExisting,
      );
      await widget.workspace.refreshAll();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Restored ${result.customersRestored} customer(s), '
            '${result.suppliersRestored} supplier(s), '
            '${result.productsRestored} product(s), '
            '${result.transactionsRestored} transaction(s)'
            '${result.skippedDuplicates > 0 ? ' (${result.skippedDuplicates} existing skipped)' : ''}.',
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

  Future<bool?> _confirmRestoreDialog({
    required String fileName,
    required BackupPreview preview,
  }) {
    var replaceExisting = false;
    final exportedLabel = preview.exportedAt != null
        ? DateFormat.yMMMd().add_jm().format(preview.exportedAt!)
        : 'Unknown date';

    return showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Preview & Restore Backup'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'File: $fileName',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Shop: ${preview.businessName} • Saved: $exportedLabel (v${preview.backupVersion})',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: VyaPoraTheme.textMuted,
                  ),
                ),
                const Divider(height: 20),
                Text('• Customers: ${preview.customersCount}'),
                Text('• Suppliers: ${preview.suppliersCount} (${preview.supplierTransactionsCount} entries)'),
                Text('• Inventory Products: ${preview.productsCount}'),
                Text('• Bills, Payments & Stock: ${preview.transactionsCount}'),
                Text('• Audit History: ${preview.historyCount}'),
                const SizedBox(height: 14),
                const Text(
                  'How should we restore this backup?',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
                const SizedBox(height: 6),
                RadioListTile<bool>(
                  value: false,
                  groupValue: replaceExisting,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Add missing records only (Recommended)'),
                  subtitle: const Text('Keeps all your current shop data untouched.'),
                  onChanged: (v) => setDialogState(() => replaceExisting = v!),
                ),
                RadioListTile<bool>(
                  value: true,
                  groupValue: replaceExisting,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Replace existing shop data'),
                  subtitle: const Text('Clears current local records and restores this backup.'),
                  onChanged: (v) => setDialogState(() => replaceExisting = v!),
                ),
                if (replaceExisting)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: VyaPoraTheme.warningAmber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'Warning: Replacing will remove your current local customers, products, bills, and payments before loading this file.',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(replaceExisting),
              child: Text(replaceExisting ? 'Replace & Restore' : 'Restore Now'),
            ),
          ],
        ),
      ),
    );
  }

  String _subLabel(AppStrings strings, AccountSubsection s) {
    return switch (s) {
      AccountSubsection.customerKhata => strings.t('customer_khata'),
      AccountSubsection.supplierKhata => strings.t('supplier_khata'),
      AccountSubsection.downloadBackup => strings.t('download_backup'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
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
                        label: Text(_subLabel(strings, s)),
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
    final strings = AppStrings.of(context);
    final lastBackup = widget.workspace.settings.lastBackupAt;
    final lastBackupLabel = lastBackup != null
        ? DateFormat.yMMMd().add_jm().format(lastBackup.toLocal())
        : strings.t('no_backup_yet');

    return ListView(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      children: [
        SectionHeader(
          title: strings.t('backup_title'),
          subtitle: strings.t('backup_sub'),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.history_rounded,
                      size: 18,
                      color: VyaPoraTheme.accentTeal,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.tf('last_backup_date', {'date': lastBackupLabel}),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  strings.tf('backup_info', {
                    'ver': '${BackupService.currentBackupVersion}',
                    'cust': '${widget.workspace.customers.length}',
                    'sup': '${widget.workspace.suppliers.length}',
                    'prod': '${widget.workspace.products.length}',
                    'tx': '${widget.workspace.localTransactions.length}',
                    'hist': '${widget.workspace.historyEntries.length}',
                  }),
                  style: const TextStyle(
                    fontSize: 13,
                    color: VyaPoraTheme.textMuted,
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: _downloadJsonBackup,
                      icon: const Icon(Icons.backup_rounded, size: 18),
                      label: Text(strings.t('create_backup_json')),
                    ),
                    OutlinedButton.icon(
                      onPressed: _downloadCsvBackup,
                      icon: const Icon(Icons.table_chart_outlined, size: 18),
                      label: Text(strings.t('export_csv')),
                    ),
                    OutlinedButton.icon(
                      onPressed: _restoreBackup,
                      icon: const Icon(Icons.restore_rounded, size: 18),
                      label: Text(strings.t('restore_backup')),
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

