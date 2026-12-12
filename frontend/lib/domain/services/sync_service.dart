import 'dart:async';

import 'package:uuid/uuid.dart';

import '../../data/remote/sync_api_client.dart';
import '../models/phase2_models.dart';
import '../models/sync_models.dart';
import '../repositories/merchant_repositories.dart';

class SyncRunResult {
  const SyncRunResult({
    required this.acceptedCount,
    required this.duplicateCount,
    required this.failedCount,
    required this.conflictCount,
    required this.pulledCount,
    required this.message,
    this.serverAvailable = true,
  });

  final int acceptedCount;
  final int duplicateCount;
  final int failedCount;
  final int conflictCount;
  final int pulledCount;
  final String message;
  final bool serverAvailable;
}

class SyncService {
  SyncService({
    required this.database,
    required this.apiClient,
    required this.merchantId,
    this.maxRetries = 5,
    this.retryDelayBase = const Duration(milliseconds: 250),
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid();

  final VyaporaDatabase database;
  final SyncApiClient apiClient;
  final String merchantId;
  final int maxRetries;
  final Duration retryDelayBase;
  final Uuid _uuid;

  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;

  static const Set<String> _txEntityTypes = {
    'sale',
    'payment',
    'stock_movement',
    'reversal',
  };

  Future<SyncRunResult> synchronize({
    void Function(String progress)? onProgress,
  }) async {
    if (_isSyncing) {
      return const SyncRunResult(
        acceptedCount: 0,
        duplicateCount: 0,
        failedCount: 0,
        conflictCount: 0,
        pulledCount: 0,
        message: 'Synchronization already in progress.',
      );
    }

    _isSyncing = true;
    try {
      onProgress?.call('Checking server connectivity...');
      final reachable = await apiClient.checkHealth();
      if (!reachable) {
        return const SyncRunResult(
          acceptedCount: 0,
          duplicateCount: 0,
          failedCount: 0,
          conflictCount: 0,
          pulledCount: 0,
          serverAvailable: false,
          message: 'Server unavailable. Changes remain queued locally.',
        );
      }

      final queue = await database.outbox.getPendingAndFailed();
      final eligible = queue
          .where((op) => op.retryCount < maxRetries)
          .toList()
        ..sort((a, b) => a.localSequence.compareTo(b.localSequence));

      var acceptedCount = 0;
      var duplicateCount = 0;
      var failedCount = 0;
      var conflictCount = 0;

      if (eligible.isNotEmpty) {
        onProgress?.call('Uploading ${eligible.length} pending operation(s)...');
        for (final op in eligible) {
          await database.outbox.updateStatus(op.operationId, OutboxStatus.syncing);
        }

        List<OperationAckResult> acks;
        try {
          acks = await _uploadWithBackoff(eligible);
        } catch (e) {
          for (final op in eligible) {
            await database.outbox.updateStatus(
              op.operationId,
              OutboxStatus.failed,
              retryCount: op.retryCount + 1,
              lastError: e.toString(),
            );
            if (_txEntityTypes.contains(op.entityType)) {
              await database.transactions.updateSyncStatus(op.entityId, 'failed');
            }
          }
          return SyncRunResult(
            acceptedCount: 0,
            duplicateCount: 0,
            failedCount: eligible.length,
            conflictCount: 0,
            pulledCount: 0,
            message: 'Some operations failed: $e',
          );
        }

        final opById = {for (final op in eligible) op.operationId: op};
        final ackedIds = <String>{};
        for (final ack in acks) {
          ackedIds.add(ack.operationId);
          final original = opById[ack.operationId];
          final isTx = original != null && _txEntityTypes.contains(original.entityType);
          switch (ack.status) {
            case 'accepted':
              acceptedCount++;
              await database.outbox.updateStatus(
                ack.operationId,
                OutboxStatus.synced,
                serverAckAt: ack.serverAckAt,
              );
              if (isTx) {
                await database.transactions.updateSyncStatus(ack.entityId, 'synced');
              }
              break;
            case 'duplicate':
              duplicateCount++;
              await database.outbox.updateStatus(
                ack.operationId,
                OutboxStatus.synced,
                serverAckAt: ack.serverAckAt,
              );
              if (isTx) {
                await database.transactions.updateSyncStatus(ack.entityId, 'synced');
              }
              break;
            case 'conflict':
              conflictCount++;
              await database.outbox.updateStatus(
                ack.operationId,
                OutboxStatus.conflict,
                lastError: ack.detail,
                serverAckAt: ack.serverAckAt,
              );
              if (isTx) {
                await database.transactions.updateSyncStatus(ack.entityId, 'conflict');
              }
              break;
            default:
              failedCount++;
              await database.outbox.updateStatus(
                ack.operationId,
                OutboxStatus.failed,
                retryCount: (original?.retryCount ?? 0) + 1,
                lastError: ack.detail,
              );
              if (isTx) {
                await database.transactions.updateSyncStatus(ack.entityId, 'failed');
              }
              break;
          }
        }

        // Any eligible operation missing from server acks must remain pending/failed, never synced
        for (final op in eligible) {
          if (!ackedIds.contains(op.operationId)) {
            failedCount++;
            await database.outbox.updateStatus(
              op.operationId,
              OutboxStatus.failed,
              retryCount: op.retryCount + 1,
              lastError: 'Missing server acknowledgement for operation.',
            );
            if (_txEntityTypes.contains(op.entityType)) {
              await database.transactions.updateSyncStatus(op.entityId, 'failed');
            }
          }
        }
      }

      if (conflictCount > 0) {
        onProgress?.call('Fetching conflict details...');
        final remoteConflicts = await apiClient.fetchConflicts(merchantId: merchantId);
        for (final c in remoteConflicts) {
          await database.conflicts.save(c);
        }
      }

      onProgress?.call('Downloading remote changes...');
      final cursor = await database.outbox.getLastSyncedAt();
      final changes = await apiClient.downloadChanges(
        merchantId: merchantId,
        cursor: cursor,
      );

      onProgress?.call('Applying remote changes locally...');
      final applyResult = await database.applyRemoteChanges(
        customers: changes.customers,
        products: changes.products,
        sales: changes.sales,
        payments: changes.payments,
        stockMovements: changes.stockMovements,
        suppliers: changes.suppliers,
        supplierTransactions: changes.supplierTransactions,
        teamMembers: changes.teamMembers,
        merchantSettings: changes.merchantSettings,
      );
      final pulledCount = applyResult.appliedCount;

      if (!applyResult.hasErrors) {
        await database.outbox.setLastSyncedAt(changes.serverTime);
      }

      final String message;
      if (applyResult.hasErrors) {
        message =
            'Remote sync completed with ${applyResult.errors.length} error(s): ${applyResult.errors.first}';
      } else if (conflictCount > 0) {
        message = 'Conflicts need attention ($conflictCount unresolved).';
      } else if (failedCount > 0) {
        message = 'Some operations failed ($failedCount failed).';
      } else if (eligible.isEmpty && pulledCount == 0) {
        message = 'No pending changes.';
      } else {
        message = 'Synchronization completed.';
      }

      return SyncRunResult(
        acceptedCount: acceptedCount,
        duplicateCount: duplicateCount,
        failedCount: failedCount + applyResult.errors.length,
        conflictCount: conflictCount,
        pulledCount: pulledCount,
        message: message,
      );
    } finally {
      _isSyncing = false;
    }
  }

  Future<List<OperationAckResult>> _uploadWithBackoff(
    List<OutboxOperation> operations,
  ) async {
    Object? lastErr;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        return await apiClient.uploadOperations(
          merchantId: merchantId,
          operations: operations,
        );
      } catch (e) {
        lastErr = e;
        if (attempt < 2) {
          await Future<void>.delayed(retryDelayBase * (1 << attempt));
        }
      }
    }
    throw lastErr!;
  }

  Future<void> resolveConflict({
    required EntityConflictRecord conflict,
    required String strategy,
  }) async {
    final resolved = await apiClient.resolveEntityConflict(
      merchantId: merchantId,
      conflictId: conflict.id,
      strategy: strategy,
    );
    await database.conflicts.markResolved(
      conflict.id,
      resolved.resolutionDetails,
    );
    final conflictOps = await database.outbox.getAll(status: OutboxStatus.conflict);
    for (final op in conflictOps) {
      if (op.entityId == conflict.entityId) {
        await database.outbox.updateStatus(
          op.operationId,
          OutboxStatus.synced,
          serverAckAt: resolved.resolvedAt ?? DateTime.now().toUtc(),
        );
      }
    }
    await database.history.append(
      TransactionHistoryEntry(
        id: _uuid.v4(),
        relatedTransactionId: conflict.id,
        actionType: 'conflict_resolved',
        previousValue: 'v${conflict.serverVersion}',
        newValue: strategy,
        timestamp: DateTime.now().toUtc(),
        relatedEntityId: conflict.entityId,
        description: resolved.resolutionDetails,
      ),
    );
  }
}

