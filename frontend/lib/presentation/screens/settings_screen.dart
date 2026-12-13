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
    final strings = AppStrings.of(context);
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
      SnackBar(content: Text(strings.t('prefs_saved'))),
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
          subtitle: strings.t('settings_sub'),
        ),
        const SizedBox(height: 14),

        // 0. Interface Mode (Simple Mode by Default + Optional Advanced Mode)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.t('interface_mode'),
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  strings.t('interface_mode_sub'),
                  style: const TextStyle(fontSize: 12.5, color: VyaPoraTheme.textMuted),
                ),
                const SizedBox(height: 12),
                RadioListTile<bool>(
                  value: false,
                  groupValue: s.isAdvancedMode,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    strings.t('simple_mode_rec'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(strings.t('simple_mode_desc')),
                  onChanged: (_) => widget.workspace.setAdvancedMode(false),
                ),
                RadioListTile<bool>(
                  value: true,
                  groupValue: s.isAdvancedMode,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    strings.t('advanced_mode'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(strings.t('advanced_mode_desc')),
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
                Text(
                  strings.t('language_sub'),
                  style: const TextStyle(fontSize: 12.5, color: VyaPoraTheme.textMuted),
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
                  strings.tf('current_mobile', {
                    'phone': s.phone.isEmpty ? strings.t('not_set') : s.phone,
                    'status': s.phoneVerified
                        ? strings.t('verified')
                        : strings.t('unverified'),
                  }),
                  style: const TextStyle(fontSize: 13, color: VyaPoraTheme.textMuted),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _newPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: strings.t('new_mobile_label'),
                    hintText: '+91 98765 43210',
                  ),
                ),
                const SizedBox(height: 10),
                if (_codeSent) ...[
                  TextField(
                    controller: _otpCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '6-digit code',
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: _verifyAndSavePhone,
                    child: Text(strings.t('verify_save_number')),
                  ),
                ] else
                  OutlinedButton(
                    onPressed: _sendVerificationCode,
                    child: Text(strings.t('verify_new_number')),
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
                  Text(
                    strings.t('store_sync_prefs'),
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                  if (s.isAdvancedMode) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _thresholdCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: strings.t('default_low_stock'),
                            ),
                            validator: (v) {
                              final n = int.tryParse((v ?? '').trim());
                              if (n == null || n < 0) return '>= 0';
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _overdueDaysCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: strings.t('defaulter_days'),
                            ),
                            validator: (v) {
                              final n = int.tryParse((v ?? '').trim());
                              if (n == null || n < 1) return '>= 1';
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
                    title: Text(strings.t('low_stock_alerts_label')),
                    value: _lowStockAlerts,
                    onChanged: (v) => setState(() => _lowStockAlerts = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(strings.t('auto_sync_label')),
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
                Text(
                  strings.t('demo_mode_title'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                if (widget.workspace.isDemoMode)
                  FilledButton.icon(
                    onPressed: widget.workspace.exitDemoMode,
                    icon: const Icon(Icons.exit_to_app_rounded, size: 18),
                    label: Text(strings.t('exit_demo_store')),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: widget.workspace.enterDemoMode,
                    icon: const Icon(Icons.science_outlined, size: 18),
                    label: Text(strings.t('load_demo_store')),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
