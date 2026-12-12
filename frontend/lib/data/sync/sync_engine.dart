import 'package:uuid/uuid.dart';

import '../../domain/models/merchant_transaction.dart';
import '../../domain/models/sync_models.dart';
import '../../domain/repositories/local_store.dart';
import '../remote/sync_api_client.dart';

class SyncEngine {
  SyncEngine({
    required this.localStore,
    required this.apiClient,
    required this.merchantId,
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid();

  final LocalStore localStore;
  final SyncApiClient apiClient;
  final String merchantId;
  final Uuid _uuid;

  bool _isSyncing = false;

  Future<MerchantTransaction> createLocalTransaction({
    required String customerName,
    required TxType txType,
    required double amount,
    required String paymentMethod,
    String notes = '',
  }) async {
    final now = DateTime.now().toUtc();
    final tx = MerchantTransaction(
      clientTxId: _uuid.v4(),
      merchantId: merchantId,
      customerName: customerName.trim().isEmpty ? 'Walk-in Customer' : customerName.trim(),
      txType: txType,
      amount: amount,
      paymentMethod: paymentMethod,
      notes: notes.trim(),
      version: 1,
      baseVersion: 0,
      syncStatus: SyncStatus.pending,
      createdAt: now,
      updatedAt: now,
    );

    await localStore.upsertTransaction(tx);
    await localStore.enqueueSync(
      SyncQueueItem(
        clientTxId: tx.clientTxId,
        action: 'upsert',
        enqueuedAt: now,
      ),
    );
    return tx;
  }

  Future<MerchantTransaction> updateLocalTransaction(
    MerchantTransaction existing, {
    required String customerName,
    required TxType txType,
    required double amount,
    required String paymentMethod,
    required String notes,
  }) async {
    final now = DateTime.now().toUtc();
    final updated = existing.copyWith(
      customerName: customerName.trim().isEmpty ? 'Walk-in Customer' : customerName.trim(),
      txType: txType,
      amount: amount,
      paymentMethod: paymentMethod,
      notes: notes.trim(),
      baseVersion: existing.syncStatus == SyncStatus.synced ? existing.version : existing.baseVersion,
      version: existing.version + 1,
      syncStatus: SyncStatus.pending,
      updatedAt: now,
    );

    await localStore.upsertTransaction(updated);
    await localStore.enqueueSync(
      SyncQueueItem(
        clientTxId: updated.clientTxId,
        action: 'upsert',
        enqueuedAt: now,
      ),
    );
    return updated;
  }

  Future<SyncSummary> synchronize() async {
    if (_isSyncing) {
      return SyncSummary(
        pushedCount: 0,
        duplicateCount: 0,
        pulledCount: 0,
        conflictCount: (await localStore.getConflicts()).length,
        lastSyncedAt: await localStore.getLastSyncedAt(),
      );
    }

    _isSyncing = true;
    try {
      final queue = await localStore.getPendingQueue();
      final pendingTxs = <MerchantTransaction>[];
      for (final item in queue) {
        final tx = await localStore.getTransactionById(item.clientTxId);
        if (tx != null) {
          pendingTxs.add(tx);
        } else {
          await localStore.removeFromQueue(item.clientTxId);
        }
      }

      var pushedCount = 0;
      var duplicateCount = 0;
      var conflictCount = 0;

      if (pendingTxs.isNotEmpty) {
        final pushRes = await apiClient.pushTransactions(
          merchantId: merchantId,
          transactions: pendingTxs,
        );

        for (final id in [...pushRes.acceptedIds, ...pushRes.duplicateIds]) {
          final current = await localStore.getTransactionById(id);
          if (current != null) {
            await localStore.upsertTransaction(
              current.copyWith(
                baseVersion: current.version,
                syncStatus: SyncStatus.synced,
              ),
            );
          }
          await localStore.removeFromQueue(id);
        }

        for (final conflict in pushRes.conflicts) {
          final current = await localStore.getTransactionById(conflict.clientTxId);
          if (current != null) {
            await localStore.upsertTransaction(
              current.copyWith(syncStatus: SyncStatus.conflict),
            );
          }
          await localStore.saveConflict(conflict);
          await localStore.removeFromQueue(conflict.clientTxId);
        }

        pushedCount = pushRes.acceptedIds.length;
        duplicateCount = pushRes.duplicateIds.length;
        conflictCount = pushRes.conflicts.length;
      }

      final lastSync = await localStore.getLastSyncedAt();
      final pullRes = await apiClient.pullTransactions(
        merchantId: merchantId,
        since: lastSync,
      );

      var pulledCount = 0;
      final activeConflicts = {
        for (final c in await localStore.getConflicts()) c.clientTxId,
      };
      final stillQueued = {
        for (final q in await localStore.getPendingQueue()) q.clientTxId,
      };

      for (final remoteTx in pullRes.transactions) {
        if (activeConflicts.contains(remoteTx.clientTxId) ||
            stillQueued.contains(remoteTx.clientTxId)) {
          continue;
        }
        await localStore.upsertTransaction(
          remoteTx.copyWith(
            baseVersion: remoteTx.version,
            syncStatus: SyncStatus.synced,
          ),
        );
        pulledCount++;
      }

      await localStore.setLastSyncedAt(pullRes.serverTime);

      return SyncSummary(
        pushedCount: pushedCount,
        duplicateCount: duplicateCount,
        pulledCount: pulledCount,
        conflictCount: conflictCount,
        lastSyncedAt: pullRes.serverTime,
      );
    } catch (e) {
      return SyncSummary(
        pushedCount: 0,
        duplicateCount: 0,
        pulledCount: 0,
        conflictCount: (await localStore.getConflicts()).length,
        lastSyncedAt: await localStore.getLastSyncedAt(),
        errorMessage: e.toString(),
      );
    } finally {
      _isSyncing = false;
    }
  }

  Future<void> resolveConflict({
    required SyncConflict conflict,
    required String strategy,
  }) async {
    final resolved = await apiClient.resolveConflict(
      merchantId: merchantId,
      clientTxId: conflict.clientTxId,
      strategy: strategy,
      clientRecord: strategy == 'keep_client' ? conflict.clientRecord : null,
    );
    await localStore.upsertTransaction(
      resolved.copyWith(
        baseVersion: resolved.version,
        syncStatus: SyncStatus.synced,
      ),
    );
    await localStore.removeConflict(conflict.clientTxId);
  }
}

