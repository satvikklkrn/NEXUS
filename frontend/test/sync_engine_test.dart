import 'package:flutter_test/flutter_test.dart';
import 'package:vyapora/data/local/local_store_memory.dart';
import 'package:vyapora/data/remote/sync_api_client.dart';
import 'package:vyapora/data/sync/sync_engine.dart';
import 'package:vyapora/domain/models/merchant_transaction.dart';
import 'package:vyapora/domain/models/sync_models.dart';

class _FakeSyncApiClient implements SyncApiClient {
  final Map<String, MerchantTransaction> serverDb = {};
  bool simulateConflictOnNextPush = false;

  @override
  Future<bool> checkHealth() async => true;

  @override
  Future<SyncPushResult> pushTransactions({
    required String merchantId,
    required List<MerchantTransaction> transactions,
  }) async {
    final accepted = <String>[];
    final duplicates = <String>[];
    final conflicts = <SyncConflict>[];
    final now = DateTime.now().toUtc();

    for (final tx in transactions) {
      if (simulateConflictOnNextPush && serverDb.containsKey(tx.clientTxId)) {
        final serverRecord = serverDb[tx.clientTxId]!;
        conflicts.add(
          SyncConflict(
            clientTxId: tx.clientTxId,
            reason: 'Server version is newer',
            clientRecord: tx,
            serverRecord: serverRecord,
          ),
        );
        continue;
      }

      if (serverDb.containsKey(tx.clientTxId) && tx.baseVersion == 0) {
        duplicates.add(tx.clientTxId);
        continue;
      }

      serverDb[tx.clientTxId] = tx.copyWith(
        baseVersion: tx.version,
        syncStatus: SyncStatus.synced,
      );
      accepted.add(tx.clientTxId);
    }

    return SyncPushResult(
      acceptedIds: accepted,
      duplicateIds: duplicates,
      conflicts: conflicts,
      serverTime: now,
    );
  }

  @override
  Future<SyncPullResult> pullTransactions({
    required String merchantId,
    DateTime? since,
  }) async {
    return SyncPullResult(
      transactions: serverDb.values.toList(),
      serverTime: DateTime.now().toUtc(),
    );
  }

  @override
  Future<MerchantTransaction> resolveConflict({
    required String merchantId,
    required String clientTxId,
    required String strategy,
    MerchantTransaction? clientRecord,
  }) async {
    if (strategy == 'keep_client' && clientRecord != null) {
      final updated = clientRecord.copyWith(
        version: serverDb[clientTxId]!.version + 1,
        syncStatus: SyncStatus.synced,
      );
      serverDb[clientTxId] = updated;
      return updated;
    }
    return serverDb[clientTxId]!;
  }

  @override
  Future<RemoteChangesPayload> downloadChanges({
    required String merchantId,
    DateTime? cursor,
    int limit = 100,
  }) async {
    return RemoteChangesPayload(
      customers: [],
      products: [],
      sales: [],
      payments: [],
      stockMovements: [],
      serverTime: DateTime.now().toUtc(),
    );
  }

  @override
  Future<List<EntityConflictRecord>> fetchConflicts({
    required String merchantId,
  }) async =>
      [];

  @override
  Future<EntityConflictRecord> resolveEntityConflict({
    required String merchantId,
    required String conflictId,
    required String strategy,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<List<OperationAckResult>> uploadOperations({
    required String merchantId,
    required List<OutboxOperation> operations,
  }) async =>
      [];
}

void main() {
  test('Offline write queues locally, syncs once, and prevents duplicates', () async {
    final store = MemoryLocalStore();
    final api = _FakeSyncApiClient();
    final engine = SyncEngine(
      localStore: store,
      apiClient: api,
      merchantId: 'merchant-test',
    );

    final tx = await engine.createLocalTransaction(
      customerName: 'Asha Traders',
      txType: TxType.sale,
      amount: 750.0,
      paymentMethod: 'upi',
    );

    expect((await store.getPendingQueue()).length, 1);

    final firstSync = await engine.synchronize();
    expect(firstSync.pushedCount, 1);
    expect((await store.getPendingQueue()).length, 0);

    // Simulate dropped ACK: server saved tx, but client still has baseVersion=0
    await store.upsertTransaction(
      tx.copyWith(baseVersion: 0, syncStatus: SyncStatus.pending),
    );
    await store.enqueueSync(
      SyncQueueItem(
        clientTxId: tx.clientTxId,
        action: 'upsert',
        enqueuedAt: DateTime.now().toUtc(),
      ),
    );
    final retrySync = await engine.synchronize();
    expect(retrySync.duplicateCount, 1);
    expect(api.serverDb.length, 1);
  });

  test('Detects version conflict and resolves with keep_client', () async {
    final store = MemoryLocalStore();
    final api = _FakeSyncApiClient();
    final engine = SyncEngine(
      localStore: store,
      apiClient: api,
      merchantId: 'merchant-test',
    );

    final tx = await engine.createLocalTransaction(
      customerName: 'Kiran Store',
      txType: TxType.sale,
      amount: 500.0,
      paymentMethod: 'cash',
    );
    await engine.synchronize();

    api.simulateConflictOnNextPush = true;
    await engine.updateLocalTransaction(
      tx.copyWith(syncStatus: SyncStatus.synced),
      customerName: 'Kiran Store',
      txType: TxType.sale,
      amount: 650.0,
      paymentMethod: 'cash',
      notes: 'Updated offline',
    );

    final conflictSync = await engine.synchronize();
    expect(conflictSync.conflictCount, 1);

    final conflicts = await store.getConflicts();
    expect(conflicts.length, 1);

    await engine.resolveConflict(conflict: conflicts.first, strategy: 'keep_client');
    expect((await store.getConflicts()).length, 0);
    final updatedLocal = await store.getTransactionById(tx.clientTxId);
    expect(updatedLocal?.amount, 650.0);
    expect(updatedLocal?.syncStatus, SyncStatus.synced);
  });
}

