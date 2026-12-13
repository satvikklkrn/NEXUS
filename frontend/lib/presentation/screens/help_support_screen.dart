import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_strings.dart';
import '../../core/app_theme.dart';
import '../widgets/fintech_widgets.dart';

class HelpSupportScreen extends StatefulWidget {
  const HelpSupportScreen({
    super.key,
    required this.isDesktop,
  });

  final bool isDesktop;

  @override
  State<HelpSupportScreen> createState() => _HelpSupportScreenState();
}

class _HelpSupportScreenState extends State<HelpSupportScreen> {
  String _query = '';
  final _supportFormKey = GlobalKey<FormState>();
  final _subjectCtrl = TextEditingController();
  final _messageCtrl = TextEditingController();

  static const _knTopics = [
    _HelpTopic(
      category: 'ಎ. ಪ್ರಾರಂಭಿಕ ಮಾಹಿತಿ',
      icon: Icons.rocket_launch_outlined,
      title: 'ವ್ಯಾಪೋರ ಪರಿಚಯ ಮತ್ತು ಅಂಗಡಿ ವಿವರ',
      steps: [
        '1. ನಿಮ್ಮ ಅಂಗಡಿ ಹೆಸರು, ಮಾಲೀಕರ ಹೆಸರು ಮತ್ತು ಭಾವಚಿತ್ರವನ್ನು ಸೇರಿಸಲು ಪ್ರೊಫೈಲ್ ತೆರೆಯಿರಿ.',
        '2. ಗ್ರಾಹಕರನ್ನು ಸೇರಿಸಲು ಖಾತೆ ಪುಸ್ತಕ → ಗ್ರಾಹಕರು ವಿಭಾಗಕ್ಕೆ ಹೋಗಿ.',
        '3. ದಾಸ್ತಾನು ಸೇರಿಸಲು ನನ್ನ ದಾಸ್ತಾನು ವಿಭಾಗದಲ್ಲಿ ಹೊಸ ವಸ್ತು ಸೇರಿಸಿ.',
      ],
    ),
    _HelpTopic(
      category: 'ಬಿ. ಗ್ರಾಹಕರ ನಿರ್ವಹಣೆ',
      icon: Icons.people_outline_rounded,
      title: 'ಗ್ರಾಹಕರು, ಸಾಲದ ಬಿಲ್ ಮತ್ತು ಪಾವತಿಗಳು',
      steps: [
        '1. ಹೊಸ ಬಿಲ್ ಮೂಲಕ ನಗದು, ಯುಪಿಐ ಅಥವಾ ಸಾಲದ ಬಿಲ್ ತಯಾರಿಸಿ.',
        '2. ಗ್ರಾಹಕ ಖಾತಾದಲ್ಲಿ ಒಟ್ಟು ಸಾಲ, ಪಾವತಿ ಮತ್ತು ಬಾಕಿ ಮೊತ್ತವನ್ನು ನೋಡಿ.',
        '3. ಹಣ ಪಡೆಯಲು ವಸೂಲಿ ಅಥವಾ ಹಣ ಪಡೆಯಿರಿ ವಿಭಾಗವನ್ನು ಬಳಸಿ.',
      ],
    ),
    _HelpTopic(
      category: 'ಸಿ. ಪೂರೈಕೆದಾರರ ನಿರ್ವಹಣೆ',
      icon: Icons.storefront_outlined,
      title: 'ಪೂರೈಕೆದಾರರು ಮತ್ತು ಕೊಡಬೇಕಾದ ಹಣ',
      steps: [
        '1. ಖಾತೆಗಳು → ಪೂರೈಕೆದಾರ ಖಾತಾ ತೆರೆಯಿರಿ.',
        '2. ಪೂರೈಕೆದಾರರನ್ನು ಸೇರಿಸಿ ಮತ್ತು ಖರೀದಿ ಹಾಗೂ ಪಾವತಿಗಳನ್ನು ದಾಖಲಿಸಿ.',
      ],
    ),
    _HelpTopic(
      category: 'ಡಿ. ಆಫ್‌ಲೈನ್ ಬಳಕೆ',
      icon: Icons.cloud_off_rounded,
      title: 'ಇಂಟರ್ನೆಟ್ ಇಲ್ಲದೆ ವ್ಯಾಪೋರ ಬಳಸುವುದು',
      steps: [
        '1. ಇಂಟರ್ನೆಟ್ ಇಲ್ಲದಿದ್ದರೂ ಬಿಲ್ ಮತ್ತು ಪಾವತಿಗಳು ಫೋನ್‌ನಲ್ಲಿ ಸುರಕ್ಷಿತವಾಗಿ ಉಳಿಯುತ್ತವೆ.',
        '2. ಇಂಟರ್ನೆಟ್ ಬಂದ ತಕ್ಷಣ ಎಲ್ಲಾ ದಾಖಲೆಗಳು ಸ್ವಯಂಚಾಲಿತವಾಗಿ ಸಿಂಕ್ ಆಗುತ್ತವೆ.',
      ],
    ),
    _HelpTopic(
      category: 'ಇ. ಬ್ಯಾಕಪ್ ಮತ್ತು ಮರುಸ್ಥಾಪನೆ',
      icon: Icons.backup_outlined,
      title: 'ಅಂಗಡಿ ಮಾಹಿತಿ ಬ್ಯಾಕಪ್ ತೆಗೆದುಕೊಳ್ಳುವುದು',
      steps: [
        '1. ಖಾತೆಗಳು → ಬ್ಯಾಕಪ್ ವಿಭಾಗದಿಂದ ಪೂರ್ಣ ಬ್ಯಾಕಪ್ ಫೈಲ್ ಡೌನ್‌ಲೋಡ್ ಮಾಡಿ.',
        '2. ಬ್ಯಾಕಪ್ ಮರುಸ್ಥಾಪಿಸಿ ಬಟನ್ ಒತ್ತಿ ನಿಮ್ಮ ಮಾಹಿತಿಯನ್ನು ಸುರಕ್ಷಿತವಾಗಿ ಮರಳಿ ಪಡೆಯಿರಿ.',
      ],
    ),
  ];

  static const _topics = [
    _HelpTopic(
      category: 'A. Getting Started',
      icon: Icons.rocket_launch_outlined,
      title: 'Welcome to Vya.pora & Business Setup',
      steps: [
        '1. Open Profile from the sidebar to set your Business Name, Owner Name, and store photo.',
        '2. Go to Ledger → Customer Accounts and tap Add Customer to create your first khata.',
        '3. Open Ledger → Inventory and tap Add Product to enter selling price and stock levels.',
      ],
    ),
    _HelpTopic(
      category: 'B. Customer Management',
      icon: Icons.people_outline_rounded,
      title: 'Customers, Credit Sales & Payments',
      steps: [
        '1. Use Billing to select a customer and add multiple products to a cash or credit bill.',
        '2. Open Customer Khata to view Total Credit, Total Payments, and Outstanding Balance.',
        '3. Use Collection or Payments to record partial or full payments safely.',
      ],
    ),
    _HelpTopic(
      category: 'C. Supplier Management',
      icon: Icons.storefront_outlined,
      title: 'Managing Suppliers & Payables',
      steps: [
        '1. Open Account → Supplier Khata (kept strictly separate from Customer Khata).',
        '2. Tap Add Supplier to save supplier contact details.',
        '3. Use Record Purchase and Pay Supplier to track amounts payable.',
      ],
    ),
    _HelpTopic(
      category: 'D. Offline Mode',
      icon: Icons.cloud_off_rounded,
      title: 'Using Vya.pora Without Internet',
      steps: [
        '1. Every sale, payment, and stock change is saved immediately on your phone (SQLite) or browser (IndexedDB).',
        '2. Offline changes are queued in the Sync Outbox and survive app restarts or browser refreshes.',
        '3. Check the top badge or Sync Center to see pending counts and tap Sync Now when online.',
      ],
    ),
    _HelpTopic(
      category: 'E. Multi Device',
      icon: Icons.devices_rounded,
      title: 'Team Members, Roles & Devices',
      steps: [
        '1. Open Multi Device and tap Invite Member to add Family, Partner, or Staff.',
        '2. Assign Owner, Partner, or Staff permissions carefully.',
        '3. Use Revoke at any time to remove access for a lost or old device.',
      ],
    ),
    _HelpTopic(
      category: 'F. Backup',
      icon: Icons.backup_outlined,
      title: 'Downloading & Restoring Business Backups',
      steps: [
        '1. Open Account → Download Backup.',
        '2. Choose Download JSON Backup (for full restore) or Download CSV Export (for spreadsheets).',
        '3. Use Restore from JSON Backup to import saved records safely.',
      ],
    ),
    _HelpTopic(
      category: 'G. Frequently Asked Questions',
      icon: Icons.help_outline_rounded,
      title: 'Common Questions',
      steps: [
        'Q: Will I lose data if I refresh Chrome? A: No, IndexedDB saves data locally per port (use --web-port=8080).',
        'Q: Are credit sales counted as cash received? A: Never. Only cash/UPI payments received count toward collections.',
        'Q: What happens if a sync retries twice? A: Unique operation IDs prevent duplicate sales or payments.',
      ],
    ),
  ];

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _messageCtrl.dispose();
    super.dispose();
  }

  Future<void> _copySupportDraft() async {
    if (!_supportFormKey.currentState!.validate()) return;
    final text = 'Vya.pora Support Request\n'
        'Subject: ${_subjectCtrl.text.trim()}\n'
        'Details: ${_messageCtrl.text.trim()}';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Support request copied to clipboard for sharing with your administrator.'),
      ),
    );
    _subjectCtrl.clear();
    _messageCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final q = _query.trim().toLowerCase();
    final sourceTopics = strings.code == 'kn' ? _knTopics : _topics;
    final filtered = sourceTopics.where((t) {
      if (q.isEmpty) return true;
      return t.category.toLowerCase().contains(q) ||
          t.title.toLowerCase().contains(q) ||
          t.steps.any((s) => s.toLowerCase().contains(q));
    }).toList();

    return ListView(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      children: [
        SectionHeader(
          title: strings.t('help_title'),
          subtitle: strings.t('help_sub'),
        ),
        const SizedBox(height: 12),
        TextField(
          decoration: InputDecoration(
            hintText: strings.t('search_help_hint'),
            prefixIcon: const Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          EmptyStateCard(
            icon: Icons.search_off_rounded,
            title: strings.t('no_products_found'),
            message: strings.t('help_sub'),
          )
        else
          ...filtered.map(
            (topic) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: ExpansionTile(
                  leading: Icon(topic.icon, color: VyaPoraTheme.primaryNavy),
                  title: Text(
                    topic.category,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: VyaPoraTheme.accentTeal,
                    ),
                  ),
                  subtitle: Text(
                    topic.title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  children: topic.steps
                      .map(
                        (step) => Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(step, style: const TextStyle(height: 1.4)),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Form(
              key: _supportFormKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.t('contact_support'),
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    strings.t('help_sub'),
                    style: const TextStyle(fontSize: 12.5, color: VyaPoraTheme.textMuted),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _subjectCtrl,
                    decoration: InputDecoration(labelText: strings.t('reason_req')),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? strings.t('reason_req') : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _messageCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: strings.t('note_optional'),
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? strings.t('reason_req') : null,
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: _copySupportDraft,
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: Text(strings.t('send_message_support')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HelpTopic {
  const _HelpTopic({
    required this.category,
    required this.icon,
    required this.title,
    required this.steps,
  });

  final String category;
  final IconData icon;
  final String title;
  final List<String> steps;
}

