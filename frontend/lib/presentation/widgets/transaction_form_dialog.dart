import 'package:flutter/material.dart';

import '../../domain/models/merchant_transaction.dart';

class TransactionFormResult {
  const TransactionFormResult({
    required this.customerName,
    required this.txType,
    required this.amount,
    required this.paymentMethod,
    required this.notes,
  });

  final String customerName;
  final TxType txType;
  final double amount;
  final String paymentMethod;
  final String notes;
}

class TransactionFormDialog extends StatefulWidget {
  const TransactionFormDialog({super.key, this.existing});

  final MerchantTransaction? existing;

  @override
  State<TransactionFormDialog> createState() => _TransactionFormDialogState();
}

class _TransactionFormDialogState extends State<TransactionFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _customerCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _notesCtrl;
  late TxType _txType;
  late String _paymentMethod;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _customerCtrl = TextEditingController(text: e?.customerName ?? '');
    _amountCtrl = TextEditingController(
      text: e != null ? e.amount.toStringAsFixed(2) : '',
    );
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    _txType = e?.txType ?? TxType.sale;
    _paymentMethod = e?.paymentMethod ?? 'cash';
  }

  @override
  void dispose() {
    _customerCtrl.dispose();
    _amountCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(
      TransactionFormResult(
        customerName: _customerCtrl.text,
        txType: _txType,
        amount: double.parse(_amountCtrl.text.trim()),
        paymentMethod: _paymentMethod,
        notes: _notesCtrl.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return AlertDialog(
      title: Text(isEdit ? 'Edit Transaction' : 'New Transaction'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _customerCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Customer / Party Name',
                    hintText: 'Walk-in Customer',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<TxType>(
                  initialValue: _txType,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: TxType.values
                      .map(
                        (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                      )
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _txType = val);
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Amount (INR)',
                    prefixText: '₹ ',
                  ),
                  validator: (val) {
                    final parsed = double.tryParse((val ?? '').trim());
                    if (parsed == null || parsed <= 0) {
                      return 'Enter a valid amount > 0';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _paymentMethod,
                  decoration: const InputDecoration(labelText: 'Payment Method'),
                  items: const [
                    DropdownMenuItem(value: 'cash', child: Text('Cash')),
                    DropdownMenuItem(value: 'upi', child: Text('UPI')),
                    DropdownMenuItem(value: 'card', child: Text('Card')),
                    DropdownMenuItem(value: 'credit', child: Text('Credit / Khata')),
                  ],
                  onChanged: (val) {
                    if (val != null) setState(() => _paymentMethod = val);
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Notes (optional)'),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(isEdit ? 'Save Changes' : 'Save'),
        ),
      ],
    );
  }
}

