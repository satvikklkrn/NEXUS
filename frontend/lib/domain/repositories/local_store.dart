import '../models/merchant_transaction.dart';
import '../models/sync_models.dart';

/// Platform-independent local persistence contract.
/// Implemented by SQLite on Android and IndexedDB on Web.
abstract class LocalStore {
  Future<void> init();

  Future<List<MerchantTransaction>> getTransactions({
    bool includeDeleted = false,
  });

  Future<MerchantTransaction?> getTransactionById(String clientTxId);

  Future<void> upsertTransaction(MerchantTransaction tx);

  Future<void> enqueueSync(SyncQueueItem item);

  Future<List<SyncQueueItem>> getPendingQueue();

  Future<void> removeFromQueue(String clientTxId);

  Future<void> saveConflict(SyncConflict conflict);

  Future<List<SyncConflict>> getConflicts();

  Future<void> removeConflict(String clientTxId);

  Future<DateTime?> getLastSyncedAt();

  Future<void> setLastSyncedAt(DateTime timestamp);
}

