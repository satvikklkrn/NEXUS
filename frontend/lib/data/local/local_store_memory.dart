import '../../domain/models/merchant_transaction.dart';
import '../../domain/models/sync_models.dart';
import '../../domain/repositories/local_store.dart';

/// In-memory LocalStore used strictly for headless Dart unit tests.
class MemoryLocalStore implements LocalStore {
  final Map<String, MerchantTransaction> _transactions = {};
  final Map<String, SyncQueueItem> _queue = {};
  final Map<String, SyncConflict> _conflicts = {};
  DateTime? _lastSyncedAt;

  @override
  Future<void> init() async {}

  @override
  Future<List<MerchantTransaction>> getTransactions({
    bool includeDeleted = false,
  }) async {
    return _transactions.values
        .where((tx) => includeDeleted || tx.deletedAt == null)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  @override
  Future<MerchantTransaction?> getTransactionById(String clientTxId) async {
    return _transactions[clientTxId];
  }

  @override
  Future<void> upsertTransaction(MerchantTransaction tx) async {
    _transactions[tx.clientTxId] = tx;
  }

  @override
  Future<void> enqueueSync(SyncQueueItem item) async {
    _queue[item.clientTxId] = item;
  }

  @override
  Future<List<SyncQueueItem>> getPendingQueue() async {
    return _queue.values.toList()
      ..sort((a, b) => a.enqueuedAt.compareTo(b.enqueuedAt));
  }

  @override
  Future<void> removeFromQueue(String clientTxId) async {
    _queue.remove(clientTxId);
  }

  @override
  Future<void> saveConflict(SyncConflict conflict) async {
    _conflicts[conflict.clientTxId] = conflict;
  }

  @override
  Future<List<SyncConflict>> getConflicts() async {
    return _conflicts.values.toList();
  }

  @override
  Future<void> removeConflict(String clientTxId) async {
    _conflicts.remove(clientTxId);
  }

  @override
  Future<DateTime?> getLastSyncedAt() async => _lastSyncedAt;

  @override
  Future<void> setLastSyncedAt(DateTime timestamp) async {
    _lastSyncedAt = timestamp.toUtc();
  }
}

