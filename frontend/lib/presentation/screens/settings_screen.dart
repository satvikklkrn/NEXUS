import 'package:flutter/material.dart';

import '../../core/app_config.dart';
import '../../core/app_theme.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
  });

  final WorkspaceController workspace;
  final bool isDesktop;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _ownerCtrl;
  late final TextEditingController _businessCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _gstCtrl;
  late final TextEditingController _upiCtrl;
  late final TextEditingController _thresholdCtrl;
  late bool _autoSync;
  late bool _lowStockAlerts;

  @override
  void initState() {
    super.initState();
    final s = widget.workspace.settings;
    _ownerCtrl = TextEditingController(text: s.ownerName);
    _businessCtrl = TextEditingController(text: s.businessName);
    _phoneCtrl = TextEditingController(text: s.phone);
    _gstCtrl = TextEditingController(text: s.gstNumber);
    _upiCtrl = TextEditingController(text: s.upiId);
    _thresholdCtrl = TextEditingController(text: '${s.defaultLowStockThreshold}');
    _autoSync = s.autoSyncOnReconnect;
    _lowStockAlerts = s.lowStockAlertsEnabled;
  }

  @override
  void dispose() {
    _ownerCtrl.dispose();
    _businessCtrl.dispose();
    _phoneCtrl.dispose();
    _gstCtrl.dispose();
    _upiCtrl.dispose();
    _thresholdCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    await widget.workspace.updateSettings(
      widget.workspace.settings.copyWith(
        ownerName: _ownerCtrl.text.trim(),
        businessName: _businessCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
        gstNumber: _gstCtrl.text.trim(),
        upiId: _upiCtrl.text.trim(),
        defaultLowStockThreshold:
            int.tryParse(_thresholdCtrl.text.trim()) ?? 8,
        autoSyncOnReconnect: _autoSync,
        lowStockAlertsEnabled: _lowStockAlerts,
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Settings saved to local database.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      children: [
        const SectionHeader(
          title: 'Settings & Merchant Profile',
          subtitle: 'Business details, stock thresholds, and sync preferences',
        ),
        const SizedBox(height: 14),
        Form(
          key: _formKey,
          child: Column(
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Merchant & Business Details',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _ownerCtrl,
                        decoration:
                            const InputDecoration(labelText: 'Merchant Name *'),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Required' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _businessCtrl,
                        decoration:
                            const InputDecoration(labelText: 'Business Name *'),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Required' : null,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _phoneCtrl,
                              decoration:
                                  const InputDecoration(labelText: 'Phone *'),
                              validator: (v) =>
                                  (v == null || v.trim().length < 7)
                                      ? 'Invalid phone'
                                      : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _upiCtrl,
                              decoration:
                                  const InputDecoration(labelText: 'UPI ID'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _gstCtrl,
                        decoration:
                            const InputDecoration(labelText: 'GSTIN (optional)'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Inventory & App Preferences',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _thresholdCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Default Low-Stock Alert Threshold',
                        ),
                        validator: (v) {
                          final n = int.tryParse((v ?? '').trim());
                          if (n == null || n < 0) return 'Enter 0 or higher';
                          return null;
                        },
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Low-Stock Dashboard Alerts'),
                        subtitle: const Text(
                          'Highlight products below threshold on dashboard',
                        ),
                        value: _lowStockAlerts,
                        onChanged: (v) => setState(() => _lowStockAlerts = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Auto-Sync on Reconnect'),
                        subtitle: const Text(
                          'Automatically push queued entries when online',
                        ),
                        value: _autoSync,
                        onChanged: (v) => setState(() => _autoSync = v),
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(
                          onPressed: _save,
                          child: const Text('Save Preferences'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const VyaPoraLogo(size: 38),
                const SizedBox(height: 10),
                const Text(
                  '${AppConfig.appName} • HackIgnite 1.0 PS05',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Cross-platform offline-first merchant management for Android & Web.',
                  style: TextStyle(
                    fontSize: 13,
                    color: VyaPoraTheme.textMuted,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: widget.workspace.reopenOnboarding,
                  icon: const Icon(Icons.slideshow_rounded, size: 18),
                  label: const Text('Replay Onboarding Tour'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

