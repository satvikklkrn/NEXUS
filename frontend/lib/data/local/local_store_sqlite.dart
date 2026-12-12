import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../domain/models/merchant_transaction.dart';
import '../../domain/models/sync_models.dart';
import '../../domain/repositories/local_store.dart';

class SqliteLocalStore implements LocalStore {
  Database? _db;

  Future<Database> get _database async {
    if (_db != null) return _db!;
    await init();
    return _db!;
  }

  @override
  Future<void> init() async {
    if (_db != null) return;
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, 'vyapora_merchant.db');
    _db = await openDatabase(
      fullPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE transactions (
            client_tx_id TEXT PRIMARY KEY,
            merchant_id TEXT NOT NULL,
            customer_name TEXT NOT NULL,
            tx_type TEXT NOT NULL,
            amount REAL NOT NULL,
            payment_method TEXT NOT NULL,
            notes TEXT NOT NULL,
            version INTEGER NOT NULL,
            base_version INTEGER NOT NULL,
            sync_status TEXT NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            deleted_at TEXT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE sync_queue (
            client_tx_id TEXT PRIMARY KEY,
            action TEXT NOT NULL,
            enqueued_at TEXT NOT NULL,
            retry_count INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE sync_conflicts (
            client_tx_id TEXT PRIMARY KEY,
            payload_json TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE sync_meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
      },
    );
  }

  @override
  Future<List<MerchantTransaction>> getTransactions({
    bool includeDeleted = false,
  }) async {
    final db = await _database;
    final rows = await db.query(
      'transactions',
      where: includeDeleted ? null : 'deleted_at IS NULL',
      orderBy: 'updated_at DESC',
    );
    return rows.map((row) => MerchantTransaction.fromMap(row)).toList();
  }

  @override
  Future<MerchantTransaction?> getTransactionById(String clientTxId) async {
    final db = await _database;
    final rows = await db.query(
      'transactions',
      where: 'client_tx_id = ?',
      whereArgs: [clientTxId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return MerchantTransaction.fromMap(rows.first);
  }

  @override
  Future<void> upsertTransaction(MerchantTransaction tx) async {
    final db = await _database;
    await db.insert(
      'transactions',
      tx.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> enqueueSync(SyncQueueItem item) async {
    final db = await _database;
    await db.insert(
      'sync_queue',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<SyncQueueItem>> getPendingQueue() async {
    final db = await _database;
    final rows = await db.query('sync_queue', orderBy: 'enqueued_at ASC');
    return rows.map((row) => SyncQueueItem.fromMap(row)).toList();
  }

  @override
  Future<void> removeFromQueue(String clientTxId) async {
    final db = await _database;
    await db.delete(
      'sync_queue',
      where: 'client_tx_id = ?',
      whereArgs: [clientTxId],
    );
  }

  @override
  Future<void> saveConflict(SyncConflict conflict) async {
    final db = await _database;
    await db.insert(
      'sync_conflicts',
      {
        'client_tx_id': conflict.clientTxId,
        'payload_json': jsonEncode(conflict.toMap()),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<SyncConflict>> getConflicts() async {
    final db = await _database;
    final rows = await db.query('sync_conflicts');
    return rows
        .map(
          (row) => SyncConflict.fromMap(
            jsonDecode(row['payload_json'] as String) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  @override
  Future<void> removeConflict(String clientTxId) async {
    final db = await _database;
    await db.delete(
      'sync_conflicts',
      where: 'client_tx_id = ?',
      whereArgs: [clientTxId],
    );
  }

  @override
  Future<DateTime?> getLastSyncedAt() async {
    final db = await _database;
    final rows = await db.query(
      'sync_meta',
      where: 'key = ?',
      whereArgs: ['last_synced_at'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DateTime.tryParse(rows.first['value'] as String)?.toUtc();
  }

  @override
  Future<void> setLastSyncedAt(DateTime timestamp) async {
    final db = await _database;
    await db.insert(
      'sync_meta',
      {
        'key': 'last_synced_at',
        'value': timestamp.toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}

