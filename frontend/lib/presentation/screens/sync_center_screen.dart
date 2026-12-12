import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/app_theme.dart';
import '../../domain/models/sync_models.dart';
import '../state/workspace_controller.dart';
import '../widgets/fintech_widgets.dart';

class SyncCenterScreen extends StatelessWidget {
  const SyncCenterScreen({
    super.key,
    required this.workspace,
    required this.isDesktop,
  });

  final WorkspaceController workspace;
  final bool isDesktop;

  static String _friendlyOpLabel(OutboxOperation op) {
    return switch (op.operationType) {
      'customer_create' => 'New Customer',
      'customer_update' => 'Customer Edit',
      'product_create' => 'New Item',
      'product_update' => 'Item Edit',
      'cash_sale' => 'Cash / UPI Bill',
      'credit_sale' => 'Credit Bill (Khata)',
      'payment' => 'Payment Received',
      'stock_addition' => 'Stock Added',
      'stock_reduction' => 'Stock Reduced',
      'stock_adjustment' => 'Stock Adjusted',
      'reversal' => 'Cancelled / Reversed Entry',
      _ => op.operationType,
    };
  }

  @override
  Widget build(BuildContext context) {
    final lastSyncText = workspace.lastOutboxSyncedAt != null
        ? DateFormat.yMMMd().add_jm().format(workspace.lastOutboxSyncedAt!.toLocal())
        : 'Not synced yet';
    final isOnline = workspace.isNetworkAvailable && workspace.isServerAvailable;
    final hasError = workspace.outboxFailedCount > 0 ||
        workspace.syncProgressMessage.toLowerCase().contains('unavailable') ||
        workspace.syncProgressMessage.toLowerCase().contains('failed');

    return ListView(
      padding: EdgeInsets.all(isDesktop ? 24 : 16),
      children: [
        const SectionHeader(
          title: 'Cloud Backup & Sync',
          subtitle: 'Keep your shop records safely backed up across devices',
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Wrap(
              spacing: 14,
              runSpacing: 14,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isOnline
                              ? Icons.cloud_done_rounded
                              : Icons.cloud_off_rounded,
                          color: isOnline
                              ? VyaPoraTheme.accentTeal
                              : VyaPoraTheme.warningAmber,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          isOnline
                              ? 'Connected & Ready to Backup'
                              : (workspace.isNetworkAvailable
                                  ? 'Working Offline (Saved on Device)'
                                  : 'No Internet (Saved on Device)'),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Last successful sync: $lastSyncText',
                      style: const TextStyle(color: VyaPoraTheme.textMuted),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Progress: ${workspace.syncProgressMessage}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: hasError
                            ? VyaPoraTheme.dangerRed
                            : VyaPoraTheme.primaryNavy,
                      ),
                    ),
                  ],
                ),
                FilledButton.icon(
                  onPressed: workspace.isSyncing ? null : workspace.syncNow,
                  icon: workspace.isSyncing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.sync_rounded),
                  label: Text(workspace.isSyncing ? 'Syncing...' : 'Sync Now'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _SyncCounterChip(
              label: 'Waiting to Sync',
              count: workspace.outboxPendingCount,
              color: VyaPoraTheme.warningAmber,
            ),
            _SyncCounterChip(
              label: 'Backed Up',
              count: workspace.outboxSyncedCount,
              color: VyaPoraTheme.accentTeal,
            ),
            _SyncCounterChip(
              label: 'Needs Retry',
              count: workspace.outboxFailedCount,
              color: VyaPoraTheme.dangerRed,
            ),
            _SyncCounterChip(
              label: 'Needs Choice',
              count: workspace.unresolvedConflictCount,
              color: VyaPoraTheme.primaryNavy,
            ),
          ],
        ),
        const SizedBox(height: 18),
        SectionHeader(
          title: 'Recent Sync Entries (${workspace.outboxOperations.length})',
          subtitle: 'Saved safely on this device even if you restart or lose internet',
        ),
        const SizedBox(height: 8),
        if (workspace.outboxOperations.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No operations queued yet.'),
            ),
          )
        else
          ...workspace.outboxOperations.reversed.take(20).map(
            (op) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: Icon(
                    switch (op.status) {
                      OutboxStatus.synced => Icons.check_circle_outline,
                      OutboxStatus.failed => Icons.error_outline,
                      OutboxStatus.conflict => Icons.warning_amber_rounded,
                      OutboxStatus.syncing => Icons.sync,
                      OutboxStatus.pending => Icons.schedule_rounded,
                    },
                    color: switch (op.status) {
                      OutboxStatus.synced => VyaPoraTheme.accentTeal,
                      OutboxStatus.failed => VyaPoraTheme.dangerRed,
                      OutboxStatus.conflict => VyaPoraTheme.warningAmber,
                      OutboxStatus.syncing => VyaPoraTheme.primaryNavy,
                      OutboxStatus.pending => VyaPoraTheme.warningAmber,
                    },
                  ),
                  title: Text(
                    _friendlyOpLabel(op),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Status: ${op.status == OutboxStatus.synced ? 'Backed up' : (op.status == OutboxStatus.pending ? 'Waiting to sync' : op.status.value)}${op.retryCount > 0 ? ' • Retries: ${op.retryCount}' : ''}${op.lastError != null ? '\nNote: ${op.lastError}' : ''}',
                  ),
                  trailing: Text(
                    DateFormat.jm().format(op.clientTimestamp.toLocal()),
                    style: const TextStyle(
                      fontSize: 12,
                      color: VyaPoraTheme.textMuted,
                    ),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 18),
        SectionHeader(
          title: 'Unresolved Conflicts (${workspace.unresolvedConflictCount})',
          subtitle: 'Preserved local & server versions requiring review',
        ),
        const SizedBox(height: 8),
        if (workspace.entityConflicts.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No unresolved conflicts detected.'),
            ),
          )
        else
          ...workspace.entityConflicts.map(
            (EntityConflictRecord c) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${c.entityType == 'customer' ? 'Customer' : 'Item'} Edited on Two Devices',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Choose which copy to keep (Device v${c.localVersion} vs Cloud v${c.serverVersion})',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: VyaPoraTheme.textMuted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text('This Device: ${c.localPayload['name'] ?? c.localPayload}'),
                      const SizedBox(height: 4),
                      Text('Cloud Copy: ${c.serverPayload['name'] ?? c.serverPayload}'),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: () async {
                              final ok = await confirmActionDialog(
                                context,
                                title: 'Keep Cloud Copy?',
                                message:
                                    'Use the cloud version for this ${c.entityType}?',
                              );
                              if (ok) {
                                await workspace.resolveEntityConflict(
                                  c,
                                  'keep_server',
                                );
                              }
                            },
                            child: const Text('Keep Cloud Copy'),
                          ),
                          FilledButton(
                            onPressed: () async {
                              final ok = await confirmActionDialog(
                                context,
                                title: 'Keep My Device Copy?',
                                message:
                                    'Save your device changes to the cloud?',
                              );
                              if (ok) {
                                await workspace.resolveEntityConflict(
                                  c,
                                  'keep_client',
                                );
                              }
                            },
                            child: const Text('Keep My Device Copy'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _SyncCounterChip extends StatelessWidget {
  const _SyncCounterChip({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  static String _friendlyOpLabel(OutboxOperation op) {
    return switch (op.operationType) {
      'customer_create' => 'New Customer',
      'customer_update' => 'Customer Edit',
      'product_create' => 'New Item',
      'product_update' => 'Item Edit',
      'cash_sale' => 'Cash / UPI Bill',
      'credit_sale' => 'Credit Bill (Khata)',
      'payment' => 'Payment Received',
      'stock_addition' => 'Stock Added',
      'stock_reduction' => 'Stock Reduced',
      'stock_adjustment' => 'Stock Adjusted',
      'reversal' => 'Cancelled / Reversed Entry',
      _ => op.operationType,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
