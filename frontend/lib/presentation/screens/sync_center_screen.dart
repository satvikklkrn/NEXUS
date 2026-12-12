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
          title: 'Synchronization Center',
          subtitle: 'Persistent outbox queue, cloud status & conflict resolution',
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
                              ? 'Connected to Sync Server'
                              : (workspace.isNetworkAvailable
                                  ? 'Server Unavailable (Local Mode)'
                                  : 'Offline Mode Active'),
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
              label: 'Pending',
              count: workspace.outboxPendingCount,
              color: VyaPoraTheme.warningAmber,
            ),
            _SyncCounterChip(
              label: 'Synced',
              count: workspace.outboxSyncedCount,
              color: VyaPoraTheme.accentTeal,
            ),
            _SyncCounterChip(
              label: 'Failed',
              count: workspace.outboxFailedCount,
              color: VyaPoraTheme.dangerRed,
            ),
            _SyncCounterChip(
              label: 'Conflicts',
              count: workspace.unresolvedConflictCount,
              color: VyaPoraTheme.primaryNavy,
            ),
          ],
        ),
        const SizedBox(height: 18),
        SectionHeader(
          title: 'Outbox Operations (${workspace.outboxOperations.length})',
          subtitle: 'Ordered by local sequence; persisted across restarts',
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
                    '#${op.localSequence} • ${op.operationType} (${op.entityType})',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Status: ${op.status.value} • Retries: ${op.retryCount}${op.lastError != null ? '\nError: ${op.lastError}' : ''}',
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
                        '${c.entityType.toUpperCase()} Conflict • ${c.conflictingField}',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Entity: ${c.entityId} • Local v${c.localVersion} vs Server v${c.serverVersion}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: VyaPoraTheme.textMuted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text('Local Payload: ${c.localPayload}'),
                      const SizedBox(height: 4),
                      Text('Server Payload: ${c.serverPayload}'),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: () async {
                              final ok = await confirmActionDialog(
                                context,
                                title: 'Keep Server Version?',
                                message:
                                    'Resolve conflict by keeping server v${c.serverVersion}?',
                              );
                              if (ok) {
                                await workspace.resolveEntityConflict(
                                  c,
                                  'keep_server',
                                );
                              }
                            },
                            child: const Text('Keep Server'),
                          ),
                          FilledButton(
                            onPressed: () async {
                              final ok = await confirmActionDialog(
                                context,
                                title: 'Keep Local Version?',
                                message:
                                    'Resolve conflict by applying local edits to server?',
                              );
                              if (ok) {
                                await workspace.resolveEntityConflict(
                                  c,
                                  'keep_client',
                                );
                              }
                            },
                            child: const Text('Keep Local'),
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
