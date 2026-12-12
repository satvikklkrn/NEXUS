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
        for (final ack in acks) {
          final original = opById[ack.operationId];
          switch (ack.status) {
            case 'accepted':
              acceptedCount++;
              await database.outbox.updateStatus(
                ack.operationId,
                OutboxStatus.synced,
                serverAckAt: ack.serverAckAt,
              );
              break;
            case 'duplicate':
              duplicateCount++;
              await database.outbox.updateStatus(
                ack.operationId,
                OutboxStatus.synced,
                serverAckAt: ack.serverAckAt,
              );
              break;
            case 'conflict':
              conflictCount++;
              await database.outbox.updateStatus(
                ack.operationId,
                OutboxStatus.conflict,
                lastError: ack.detail,
                serverAckAt: ack.serverAckAt,
              );
              break;
            default:
              failedCount++;
              await database.outbox.updateStatus(
                ack.operationId,
                OutboxStatus.failed,
                retryCount: (original?.retryCount ?? 0) + 1,
                lastError: ack.detail,
              );
              break;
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
      final pulledCount = changes.customers.length +
          changes.products.length +
          changes.sales.length +
          changes.payments.length;

      await database.outbox.setLastSyncedAt(changes.serverTime);

      final String message;
      if (conflictCount > 0) {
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
        failedCount: failedCount,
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

