import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../../domain/models/phase2_models.dart';
import '../../domain/services/reminder_service.dart';

class PaymentReminderDialog extends StatefulWidget {
  const PaymentReminderDialog({
    super.key,
    required this.customer,
    this.merchantName,
    this.upiId,
  });

  final Customer customer;
  final String? merchantName;
  final String? upiId;

  @override
  State<PaymentReminderDialog> createState() => _PaymentReminderDialogState();
}

class _PaymentReminderDialogState extends State<PaymentReminderDialog> {
  final ReminderService _service = const ReminderService();
  late final TextEditingController _msgCtrl;
  ReminderLanguage _language = ReminderLanguage.english;
  bool _includeUpi = true;

  @override
  void initState() {
    super.initState();
    _msgCtrl = TextEditingController(text: _buildDraft());
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  String _buildDraft() {
    return _service.generateDraft(
      customer: widget.customer,
      language: _language,
      merchantName: widget.merchantName,
      upiId: _includeUpi ? widget.upiId : null,
    );
  }

  void _regenerate() {
    setState(() {
      _msgCtrl.text = _buildDraft();
    });
  }

  Future<void> _copyMessage() async {
    await Clipboard.setData(ClipboardData(text: _msgCtrl.text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Reminder draft copied to clipboard.')),
    );
  }

  Future<void> _shareMessage() async {
    await Share.share(
      _msgCtrl.text,
      subject: 'Payment Reminder - ${widget.customer.name}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return AlertDialog(
      title: Text('${strings.t('reminder_title')} • ${widget.customer.name}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.tf('balance_to_collect', {
                  'amount': '₹${widget.customer.outstandingBalance.toStringAsFixed(2)}',
                }),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: VyaPoraTheme.warningAmber,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: ReminderLanguage.values
                    .map(
                      (lang) => ChoiceChip(
                        label: Text(lang.label),
                        selected: _language == lang,
                        onSelected: (_) {
                          _language = lang;
                          _regenerate();
                        },
                      ),
                    )
                    .toList(),
              ),
              if (widget.upiId != null && widget.upiId!.isNotEmpty)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Include Merchant UPI ID'),
                  value: _includeUpi,
                  onChanged: (v) {
                    _includeUpi = v ?? true;
                    _regenerate();
                  },
                ),
              const SizedBox(height: 8),
              TextField(
                controller: _msgCtrl,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Editable Reminder Draft',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                strings.t('reminder_notice'),
                style: const TextStyle(fontSize: 11.5, color: VyaPoraTheme.textMuted),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(strings.t('close')),
        ),
        OutlinedButton.icon(
          onPressed: _copyMessage,
          icon: const Icon(Icons.copy_rounded, size: 17),
          label: Text(strings.t('copy_message')),
        ),
        FilledButton.icon(
          onPressed: _shareMessage,
          icon: const Icon(Icons.share_rounded, size: 17),
          label: Text(strings.t('share')),
        ),
      ],
    );
  }
}

