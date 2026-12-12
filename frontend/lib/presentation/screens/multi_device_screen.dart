import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/app_theme.dart';
import '../../domain/models/phase2_models.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';

class MultiDeviceScreen extends StatefulWidget {
  const MultiDeviceScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
  });

  final WorkspaceController workspace;
  final bool isDesktop;

  @override
  State<MultiDeviceScreen> createState() => _MultiDeviceScreenState();
}

class _MultiDeviceScreenState extends State<MultiDeviceScreen> {
  Future<void> _openInviteDialog() async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final deviceCtrl = TextEditingController(text: 'Android Phone');
    var role = 'staff';
    var relationship = 'staff';
    var canFinance = false;
    var canSettings = false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Invite Team / Family Member'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Full Name *'),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Mobile Number *'),
                      validator: (v) => (v == null || v.trim().length < 7)
                          ? 'Enter valid mobile'
                          : null,
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: relationship,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Member Type'),
                      items: const [
                        DropdownMenuItem(value: 'family', child: Text('Family Member')),
                        DropdownMenuItem(value: 'partner', child: Text('Business Partner')),
                        DropdownMenuItem(value: 'staff', child: Text('Staff Member')),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setDialogState(() {
                          relationship = v;
                          if (v == 'partner') {
                            role = 'partner';
                            canFinance = true;
                          } else if (v == 'staff') {
                            role = 'staff';
                            canFinance = false;
                            canSettings = false;
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: role,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Access Role'),
                      items: const [
                        DropdownMenuItem(value: 'owner', child: Text('Owner (Full Access)')),
                        DropdownMenuItem(value: 'partner', child: Text('Partner')),
                        DropdownMenuItem(value: 'staff', child: Text('Staff (Restricted)')),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setDialogState(() {
                          role = v;
                          if (v == 'owner') {
                            canFinance = true;
                            canSettings = true;
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: deviceCtrl,
                      decoration: const InputDecoration(labelText: 'Device Name'),
                    ),
                    const SizedBox(height: 6),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Financial Records Access'),
                      value: canFinance,
                      onChanged: (v) => setDialogState(() => canFinance = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Business Settings Access'),
                      value: canSettings,
                      onChanged: (v) => setDialogState(() => canSettings = v),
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
              child: const Text('Invite & Authorize'),
            ),
          ],
        ),
      ),
    );

    if (ok != true || !mounted) return;
    await widget.workspace.inviteTeamMember(
      name: nameCtrl.text,
      phone: phoneCtrl.text,
      role: role,
      relationship: relationship,
      deviceName: deviceCtrl.text,
      canManageFinance: canFinance,
      canManageSettings: canSettings,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Team member invited and logged in history.')),
    );
  }

  Future<void> _revoke(TeamMember m) async {
    final ok = await confirmActionDialog(
      context,
      title: 'Revoke Device Access?',
      message: 'Revoke access for ${m.name} (${m.deviceName})?',
      confirmLabel: 'Revoke Access',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await widget.workspace.revokeTeamAccess(m.id);
  }

  @override
  Widget build(BuildContext context) {
    final members = widget.workspace.teamMembers;
    final activeCount = members.where((m) => m.status == 'active').length;

    return ListView(
      padding: EdgeInsets.all(widget.isDesktop ? 24 : 16),
      children: [
        SectionHeader(
          title: 'Multi-Device & Team Access',
          subtitle:
              'Manage family members, business partners, staff & connected devices ($activeCount active)',
          trailing: FilledButton.icon(
            onPressed: _openInviteDialog,
            icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
            label: const Text('Invite Member'),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: ListTile(
            leading: Icon(
              widget.workspace.isServerAvailable
                  ? Icons.cloud_done_rounded
                  : Icons.devices_rounded,
              color: VyaPoraTheme.accentTeal,
            ),
            title: Text(
              'Primary Owner: ${widget.workspace.settings.ownerName}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              'Role: Owner (Full Access) • Sync status: ${widget.workspace.syncProgressMessage}',
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (members.isEmpty)
          EmptyStateCard(
            icon: Icons.devices_other_rounded,
            title: 'No team devices added yet',
            message:
                'Invite family members, partners, or staff with role-based permissions.',
            actionLabel: 'Invite Member',
            onAction: _openInviteDialog,
          )
        else
          ...members.map(
            (m) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: m.status == 'active'
                        ? VyaPoraTheme.primaryNavy.withValues(alpha: 0.1)
                        : Colors.grey.withValues(alpha: 0.15),
                    child: Icon(
                      Icons.smartphone_rounded,
                      color: m.status == 'active'
                          ? VyaPoraTheme.primaryNavy
                          : VyaPoraTheme.textMuted,
                    ),
                  ),
                  title: Text(
                    '${m.name} (${m.role.toUpperCase()})',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${m.phone} • ${m.deviceName} • ${m.relationship}\n'
                    'Finance: ${m.canManageFinance ? 'Yes' : 'Restricted'} • '
                    'Settings: ${m.canManageSettings ? 'Yes' : 'No'} • '
                    'Last sync: ${DateFormat.yMMMd().format(m.lastSyncAt.toLocal())}',
                  ),
                  isThreeLine: true,
                  trailing: m.status == 'active'
                      ? OutlinedButton(
                          onPressed: () => _revoke(m),
                          child: const Text('Revoke'),
                        )
                      : const Chip(label: Text('Revoked')),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

