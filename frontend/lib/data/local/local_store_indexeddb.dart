import 'package:idb_shim/idb_browser.dart';

import '../../domain/models/merchant_transaction.dart';
import '../../domain/models/sync_models.dart';
import '../../domain/repositories/local_store.dart';

class IndexedDbLocalStore implements LocalStore {
  static const _dbName = 'vyapora_merchant_idb';
  static const _dbVersion = 1;
  static const _txStore = 'transactions';
  static const _queueStore = 'sync_queue';
  static const _conflictStore = 'sync_conflicts';
  static const _metaStore = 'sync_meta';

  Database? _db;

  Future<Database> get _database async {
    if (_db != null) return _db!;
    await init();
    return _db!;
  }

  @override
  Future<void> init() async {
    if (_db != null) return;
    final factory = getIdbFactory();
    if (factory == null) {
      throw UnsupportedError('IndexedDB is not available in this browser');
    }
    _db = await factory.open(
      _dbName,
      version: _dbVersion,
      onUpgradeNeeded: (VersionChangeEvent event) {
        final db = event.database;
        if (!db.objectStoreNames.contains(_txStore)) {
          db.createObjectStore(_txStore, keyPath: 'client_tx_id');
        }
        if (!db.objectStoreNames.contains(_queueStore)) {
          db.createObjectStore(_queueStore, keyPath: 'client_tx_id');
        }
        if (!db.objectStoreNames.contains(_conflictStore)) {
          db.createObjectStore(_conflictStore, keyPath: 'client_tx_id');
        }
        if (!db.objectStoreNames.contains(_metaStore)) {
          db.createObjectStore(_metaStore, keyPath: 'key');
        }
      },
    );
  }

  @override
  Future<List<MerchantTransaction>> getTransactions({
    bool includeDeleted = false,
  }) async {
    final db = await _database;
    final txn = db.transaction(_txStore, idbModeReadOnly);
    final store = txn.objectStore(_txStore);
    final rawList = await store.getAll();
    await txn.completed;

    final list = rawList
        .map((e) => MerchantTransaction.fromMap(Map<String, dynamic>.from(e as Map)))
        .where((tx) => includeDeleted || tx.deletedAt == null)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Future<MerchantTransaction?> getTransactionById(String clientTxId) async {
    final db = await _database;
    final txn = db.transaction(_txStore, idbModeReadOnly);
    final store = txn.objectStore(_txStore);
    final raw = await store.getObject(clientTxId);
    await txn.completed;
    if (raw == null) return null;
    return MerchantTransaction.fromMap(Map<String, dynamic>.from(raw as Map));
  }

  @override
  Future<void> upsertTransaction(MerchantTransaction tx) async {
    final db = await _database;
    final txn = db.transaction(_txStore, idbModeReadWrite);
    await txn.objectStore(_txStore).put(tx.toMap());
    await txn.completed;
  }

  @override
  Future<void> enqueueSync(SyncQueueItem item) async {
    final db = await _database;
    final txn = db.transaction(_queueStore, idbModeReadWrite);
    await txn.objectStore(_queueStore).put(item.toMap());
    await txn.completed;
  }

  @override
  Future<List<SyncQueueItem>> getPendingQueue() async {
    final db = await _database;
    final txn = db.transaction(_queueStore, idbModeReadOnly);
    final rawList = await txn.objectStore(_queueStore).getAll();
    await txn.completed;

    final list = rawList
        .map((e) => SyncQueueItem.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList()
      ..sort((a, b) => a.enqueuedAt.compareTo(b.enqueuedAt));
    return list;
  }

  @override
  Future<void> removeFromQueue(String clientTxId) async {
    final db = await _database;
    final txn = db.transaction(_queueStore, idbModeReadWrite);
    await txn.objectStore(_queueStore).delete(clientTxId);
    await txn.completed;
  }

  @override
  Future<void> saveConflict(SyncConflict conflict) async {
    final db = await _database;
    final txn = db.transaction(_conflictStore, idbModeReadWrite);
    await txn.objectStore(_conflictStore).put(conflict.toMap());
    await txn.completed;
  }

  @override
  Future<List<SyncConflict>> getConflicts() async {
    final db = await _database;
    final txn = db.transaction(_conflictStore, idbModeReadOnly);
    final rawList = await txn.objectStore(_conflictStore).getAll();
    await txn.completed;
    return rawList
        .map((e) => SyncConflict.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  @override
  Future<void> removeConflict(String clientTxId) async {
    final db = await _database;
    final txn = db.transaction(_conflictStore, idbModeReadWrite);
    await txn.objectStore(_conflictStore).delete(clientTxId);
    await txn.completed;
  }

  @override
  Future<DateTime?> getLastSyncedAt() async {
    final db = await _database;
    final txn = db.transaction(_metaStore, idbModeReadOnly);
    final raw = await txn.objectStore(_metaStore).getObject('last_synced_at');
    await txn.completed;
    if (raw == null) return null;
    final map = Map<String, dynamic>.from(raw as Map);
    return DateTime.tryParse(map['value'] as String)?.toUtc();
  }

  @override
  Future<void> setLastSyncedAt(DateTime timestamp) async {
    final db = await _database;
    final txn = db.transaction(_metaStore, idbModeReadWrite);
    await txn.objectStore(_metaStore).put({
      'key': 'last_synced_at',
      'value': timestamp.toUtc().toIso8601String(),
    });
    await txn.completed;
  }
}

