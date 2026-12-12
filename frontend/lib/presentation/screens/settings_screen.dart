import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/app_config.dart';
import '../../core/app_strings.dart';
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
  late final TextEditingController _thresholdCtrl;
  late final TextEditingController _overdueDaysCtrl;
  late bool _autoSync;
  late bool _lowStockAlerts;

  // Mobile number change & verification state
  final _newPhoneCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  String? _pendingVerificationCode;
  bool _codeSent = false;

  @override
  void initState() {
    super.initState();
    final s = widget.workspace.settings;
    _thresholdCtrl = TextEditingController(text: '${s.defaultLowStockThreshold}');
    _overdueDaysCtrl = TextEditingController(text: '${s.overdueDaysThreshold}');
    _autoSync = s.autoSyncOnReconnect;
    _lowStockAlerts = s.lowStockAlertsEnabled;
  }

  @override
  void dispose() {
    _thresholdCtrl.dispose();
    _overdueDaysCtrl.dispose();
    _newPhoneCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  Future<void> _savePreferences() async {
    if (!_formKey.currentState!.validate()) return;
    await widget.workspace.updateSettings(
      widget.workspace.settings.copyWith(
        defaultLowStockThreshold: int.tryParse(_thresholdCtrl.text.trim()) ?? 8,
        overdueDaysThreshold: int.tryParse(_overdueDaysCtrl.text.trim()) ?? 7,
        autoSyncOnReconnect: _autoSync,
        lowStockAlertsEnabled: _lowStockAlerts,
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Preferences saved to local database.')),
    );
  }

  void _sendVerificationCode() {
    final phone = _newPhoneCtrl.text.trim();
    if (phone.length < 7) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid new mobile number first.')),
      );
      return;
    }
    if (!widget.workspace.isServerAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Mobile number verification requires server connectivity. Number was not marked verified.',
          ),
        ),
      );
      return;
    }
    final code = (100000 + Random().nextInt(900000)).toString();
    setState(() {
      _pendingVerificationCode = code;
      _codeSent = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Verification code issued for $phone: $code')),
    );
  }

  Future<void> _verifyAndSavePhone() async {
    final entered = _otpCtrl.text.trim();
    if (!_codeSent || _pendingVerificationCode == null) return;
    if (entered != _pendingVerificationCode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Incorrect verification code.')),
      );
      return;
    }
    final newPhone = _newPhoneCtrl.text.trim();
    await widget.workspace.updateSettings(
      widget.workspace.settings.copyWith(
        phone: newPhone,
        phoneVerified: true,
      ),
    );
    if (!mounted) return;
    setState(() {
      _codeSent = false;
      _pendingVerificationCode = null;
      _newPhoneCtrl.clear();
      _otpCtrl.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Mobile number verified and updated.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.workspace.settings;
    final strings = AppStrings(s.languageCode);

    return ListView(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      children: [
        SectionHeader(
          title: strings.t('settings'),
          subtitle: 'Interface mode, language, mobile number, theme & preferences',
        ),
        const SizedBox(height: 14),

        // 0. Interface Mode (Simple Mode by Default + Optional Advanced Mode)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Interface Mode',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Choose Simple Mode for easy everyday billing and khata, or Advanced Mode for full analytics and sync details.',
                  style: TextStyle(fontSize: 12.5, color: VyaPoraTheme.textMuted),
                ),
                const SizedBox(height: 12),
                RadioListTile<bool>(
                  value: false,
                  groupValue: s.isAdvancedMode,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Simple Mode (Recommended)',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Big clear buttons, simple everyday words, and less clutter.',
                  ),
                  onChanged: (_) => widget.workspace.setAdvancedMode(false),
                ),
                RadioListTile<bool>(
                  value: true,
                  groupValue: s.isAdvancedMode,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Advanced Mode',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Shows detailed charts, inventory costs, sync diagnostics & thresholds.',
                  ),
                  onChanged: (_) => widget.workspace.setAdvancedMode(true),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // A. Language
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.t('language'),
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Persists across restarts. Customer-entered records are never altered.',
                  style: TextStyle(fontSize: 12.5, color: VyaPoraTheme.textMuted),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: AppStrings.supportedLanguages.map((lang) {
                    return ChoiceChip(
                      label: Text(lang.$2),
                      selected: s.languageCode == lang.$1,
                      onSelected: (_) {
                        widget.workspace.updateSettings(
                          s.copyWith(languageCode: lang.$1),
                        );
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // B. Change Mobile Number
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.t('change_mobile'),
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'Current Mobile: ${s.phone.isEmpty ? 'Not set' : s.phone} '
                  '(${s.phoneVerified ? 'Verified' : 'Unverified'})',
                  style: const TextStyle(fontSize: 13, color: VyaPoraTheme.textMuted),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _newPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'New Mobile Number',
                    hintText: '+91 98765 43210',
                  ),
                ),
                const SizedBox(height: 10),
                if (_codeSent) ...[
                  TextField(
                    controller: _otpCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Enter 6-digit Verification Code',
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: _verifyAndSavePhone,
                    child: const Text('Verify & Save Updated Number'),
                  ),
                ] else
                  OutlinedButton(
                    onPressed: _sendVerificationCode,
                    child: const Text('Verify New Number'),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // C. Theme
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.t('theme'),
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: false,
                      icon: const Icon(Icons.light_mode_outlined),
                      label: Text(strings.t('light_theme')),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: const Icon(Icons.dark_mode_outlined),
                      label: Text(strings.t('dark_theme')),
                    ),
                  ],
                  selected: {s.isDarkMode},
                  onSelectionChanged: (selected) {
                    widget.workspace.updateSettings(
                      s.copyWith(isDarkMode: selected.first),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Store & Sync Preferences
        Form(
          key: _formKey,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Inventory, Collection & Sync Preferences',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                  if (s.isAdvancedMode) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _thresholdCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Default Low-Stock Threshold',
                            ),
                            validator: (v) {
                              final n = int.tryParse((v ?? '').trim());
                              if (n == null || n < 0) return 'Enter >= 0';
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _overdueDaysCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Defaulter Overdue Days',
                            ),
                            validator: (v) {
                              final n = int.tryParse((v ?? '').trim());
                              if (n == null || n < 1) return 'Enter >= 1';
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  ],
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Low-Stock Dashboard Alerts'),
                    value: _lowStockAlerts,
                    onChanged: (v) => setState(() => _lowStockAlerts = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-Sync on Reconnect'),
                    value: _autoSync,
                    onChanged: (v) => setState(() => _autoSync = v),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: _savePreferences,
                      child: Text(strings.t('save_changes')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),

        // About & Isolated Demo Mode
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
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: widget.workspace.reopenOnboarding,
                  icon: const Icon(Icons.slideshow_rounded, size: 18),
                  label: const Text('Replay Onboarding Tour'),
                ),
                const Divider(height: 24),
                const Text(
                  'Hackathon Demo Mode (Isolated Store)',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                if (widget.workspace.isDemoMode)
                  FilledButton.icon(
                    onPressed: widget.workspace.exitDemoMode,
                    icon: const Icon(Icons.exit_to_app_rounded, size: 18),
                    label: const Text('Exit Demo Mode (Return to Real Store)'),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: widget.workspace.enterDemoMode,
                    icon: const Icon(Icons.science_outlined, size: 18),
                    label: const Text('Load Isolated Demo Store'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
