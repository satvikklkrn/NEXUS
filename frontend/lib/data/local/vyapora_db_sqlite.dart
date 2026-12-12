import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../core/money_math.dart';
import '../../domain/models/phase2_models.dart';
import '../../domain/models/sync_models.dart';
import '../../domain/repositories/merchant_repositories.dart';

class SqliteVyaporaDatabase implements VyaporaDatabase {
  SqliteVyaporaDatabase({
    this.dbPath,
    this.dbFileName = 'vyapora_phase3.db',
    this.deviceId = 'android-device',
    this.accountId = '11111111-1111-1111-1111-111111111111',
    DatabaseFactory? databaseFactory,
    Uuid? uuid,
  })  : _customFactory = databaseFactory,
        _uuid = uuid ?? const Uuid();

  final String? dbPath;
  final String dbFileName;
  final String deviceId;
  final String accountId;
  final DatabaseFactory? _customFactory;
  final Uuid _uuid;

  Database? _db;

  late final _customers = _SqliteCustomerRepo(this);
  late final _inventory = _SqliteInventoryRepo(this);
  late final _transactions = _SqliteTransactionRepo(this);
  late final _payments = _SqlitePaymentRepo(this);
  late final _history = _SqliteHistoryRepo(this);
  late final _settings = _SqliteSettingsRepo(this);
  late final _outbox = _SqliteOutboxRepo(this);
  late final _conflicts = _SqliteConflictRepo(this);
  late final _suppliers = _SqliteSupplierRepo(this);
  late final _team = _SqliteTeamRepo(this);

  @override
  CustomerRepository get customers => _customers;
  @override
  InventoryRepository get inventory => _inventory;
  @override
  TransactionRepository get transactions => _transactions;
  @override
  PaymentRepository get payments => _payments;
  @override
  HistoryRepository get history => _history;
  @override
  SettingsRepository get settings => _settings;
  @override
  OutboxRepository get outbox => _outbox;
  @override
  ConflictRepository get conflicts => _conflicts;
  @override
  SupplierRepository get suppliers => _suppliers;
  @override
  TeamRepository get team => _team;

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    await init();
    return _db!;
  }

  @override
  Future<void> init() async {
    if (_db != null && _db!.isOpen) return;

    final factory = _customFactory ?? databaseFactory;
    final resolvedPath = dbPath ?? p.join(await getDatabasesPath(), dbFileName);

    _db = await factory.openDatabase(
      resolvedPath,
      options: OpenDatabaseOptions(
        version: 6,
        onCreate: (db, version) async {
          await _createPhase3Tables(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await _createPhase3Tables(db);
          }
          if (oldVersion < 3) {
            await db.execute(
              'ALTER TABLE local_transactions ADD COLUMN submission_id TEXT NULL',
            );
            await db.execute(
              "ALTER TABLE transaction_history ADD COLUMN related_entity_id TEXT NOT NULL DEFAULT ''",
            );
            await db.execute(
              "ALTER TABLE transaction_history ADD COLUMN description TEXT NOT NULL DEFAULT ''",
            );
          }
          if (oldVersion < 4) {
            await db.execute(
              'ALTER TABLE customers ADD COLUMN version INTEGER NOT NULL DEFAULT 1',
            );
            await db.execute(
              'ALTER TABLE inventory ADD COLUMN version INTEGER NOT NULL DEFAULT 1',
            );
            await _createPhase5Tables(db);
          }
          if (oldVersion < 5) {
            await _createPerformanceIndexes(db);
          }
          if (oldVersion < 6) {
            await db.execute(
              'ALTER TABLE customers ADD COLUMN due_date TEXT NULL',
            );
            await _createSidebarUpdateTables(db);
          }
        },
      ),
    );
  }

  Future<void> _createPhase3Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS customers (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT NOT NULL,
        address TEXT NOT NULL DEFAULT '',
        total_credit REAL NOT NULL DEFAULT 0,
        total_paid REAL NOT NULL DEFAULT 0,
        outstanding_balance REAL NOT NULL DEFAULT 0,
        notes TEXT NOT NULL DEFAULT '',
        version INTEGER NOT NULL DEFAULT 1,
        due_date TEXT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        last_activity_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS inventory (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        sku TEXT NOT NULL DEFAULT '',
        category TEXT NOT NULL DEFAULT 'General',
        selling_price REAL NOT NULL,
        purchase_price REAL NULL,
        current_stock INTEGER NOT NULL DEFAULT 0,
        low_stock_threshold INTEGER NOT NULL DEFAULT 5,
        unit TEXT NOT NULL DEFAULT 'unit',
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS local_transactions (
        id TEXT PRIMARY KEY,
        tx_type TEXT NOT NULL,
        customer_id TEXT NULL,
        customer_name TEXT NOT NULL,
        item_details TEXT NOT NULL DEFAULT '',
        total_amount REAL NOT NULL,
        payment_amount REAL NOT NULL,
        payment_method TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        notes TEXT NOT NULL DEFAULT '',
        sync_status TEXT NOT NULL DEFAULT 'pending',
        submission_id TEXT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS transaction_history (
        id TEXT PRIMARY KEY,
        related_transaction_id TEXT NOT NULL,
        action_type TEXT NOT NULL,
        previous_value TEXT NOT NULL DEFAULT '',
        new_value TEXT NOT NULL DEFAULT '',
        timestamp TEXT NOT NULL,
        related_entity_id TEXT NOT NULL DEFAULT '',
        description TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_settings (
        key TEXT PRIMARY KEY,
        value_json TEXT NOT NULL
      )
    ''');
    await _createPhase5Tables(db);
    await _createSidebarUpdateTables(db);
    await _createPerformanceIndexes(db);
  }

  Future<void> _createSidebarUpdateTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS suppliers (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT NOT NULL,
        address TEXT NOT NULL DEFAULT '',
        total_purchases REAL NOT NULL DEFAULT 0,
        total_paid REAL NOT NULL DEFAULT 0,
        payable_balance REAL NOT NULL DEFAULT 0,
        notes TEXT NOT NULL DEFAULT '',
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS supplier_transactions (
        id TEXT PRIMARY KEY,
        supplier_id TEXT NOT NULL,
        supplier_name TEXT NOT NULL,
        tx_type TEXT NOT NULL,
        amount REAL NOT NULL,
        payment_method TEXT NOT NULL,
        notes TEXT NOT NULL DEFAULT '',
        timestamp TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS team_members (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        phone TEXT NOT NULL,
        role TEXT NOT NULL,
        relationship TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'active',
        device_name TEXT NOT NULL,
        can_manage_finance INTEGER NOT NULL DEFAULT 0,
        can_manage_settings INTEGER NOT NULL DEFAULT 0,
        last_sync_at TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createPerformanceIndexes(Database db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_customers_phone ON customers (phone)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_customers_updated ON customers (updated_at DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_inventory_sku ON inventory (sku)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_local_tx_ts ON local_transactions (timestamp DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_local_tx_customer ON local_transactions (customer_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_local_tx_sub ON local_transactions (submission_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_history_rel ON transaction_history (related_transaction_id, timestamp DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_outbox_status_seq ON sync_outbox (status, local_sequence)',
    );
  }

  Future<void> _createPhase5Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_outbox (
        operation_id TEXT PRIMARY KEY,
        entity_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        operation_type TEXT NOT NULL,
        device_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        client_timestamp TEXT NOT NULL,
        local_sequence INTEGER NOT NULL,
        payload_json TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        retry_count INTEGER NOT NULL DEFAULT 0,
        last_error TEXT NULL,
        server_ack_at TEXT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS entity_conflicts (
        id TEXT PRIMARY KEY,
        merchant_id TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        conflicting_field TEXT NOT NULL,
        local_version INTEGER NOT NULL,
        server_version INTEGER NOT NULL,
        device_id TEXT NOT NULL,
        local_payload_json TEXT NOT NULL,
        server_payload_json TEXT NOT NULL,
        resolution_status TEXT NOT NULL DEFAULT 'unresolved',
        resolution_details TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        resolved_at TEXT NULL
      )
    ''');
  }

  Future<void> _enqueueOutboxInTxn(
    Transaction txn, {
    required String entityId,
    required String entityType,
    required String operationType,
    required Map<String, dynamic> payload,
    required DateTime timestamp,
  }) async {
    final seqRows = await txn.rawQuery(
      'SELECT COALESCE(MAX(local_sequence), 0) AS max_seq FROM sync_outbox',
    );
    final nextSeq = ((seqRows.first['max_seq'] as num?)?.toInt() ?? 0) + 1;
    await txn.insert('sync_outbox', {
      'operation_id': _uuid.v4(),
      'entity_id': entityId,
      'entity_type': entityType,
      'operation_type': operationType,
      'device_id': deviceId,
      'user_id': accountId,
      'client_timestamp': timestamp.toUtc().toIso8601String(),
      'local_sequence': nextSeq,
      'payload_json': jsonEncode(payload),
      'status': OutboxStatus.pending.value,
      'retry_count': 0,
      'last_error': null,
      'server_ack_at': null,
    });
  }

  @override
  Future<void> close() async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
      _db = null;
    }
  }

  @override
  Future<RemoteApplyResult> applyRemoteChanges({
    required List<Map<String, dynamic>> customers,
    required List<Map<String, dynamic>> products,
    required List<Map<String, dynamic>> sales,
    required List<Map<String, dynamic>> payments,
    required List<Map<String, dynamic>> stockMovements,
    List<Map<String, dynamic>> suppliers = const [],
    List<Map<String, dynamic>> supplierTransactions = const [],
    List<Map<String, dynamic>> teamMembers = const [],
    Map<String, dynamic>? merchantSettings,
  }) async {
    final db = await database;
    final protectedCustomers = <String>{};
    final protectedProducts = <String>{};
    final protectedTxs = <String>{};
    final protectedSuppliers = <String>{};
    final protectedSupplierTxs = <String>{};
    final protectedTeamMembers = <String>{};
    var protectSettings = false;
    final localOutboxOps = <String>{};

    final outboxRows = await db.query('sync_outbox');
    for (final row in outboxRows) {
      localOutboxOps.add(row['operation_id'] as String);
      final status = row['status'] as String? ?? 'pending';
      if (status == OutboxStatus.synced.value) continue;
      final entityId = row['entity_id'] as String;
      final entityType = row['entity_type'] as String;
      final payload = Map<String, dynamic>.from(
        jsonDecode(row['payload_json'] as String) as Map,
      );
      if (entityType == 'customer') {
        protectedCustomers.add(entityId);
      } else if (entityType == 'product') {
        protectedProducts.add(entityId);
      } else if (entityType == 'sale') {
        protectedTxs.add(entityId);
        final cid = payload['customer_id'];
        if (cid is String && cid.isNotEmpty) protectedCustomers.add(cid);
        final items = payload['items'];
        if (items is List) {
          for (final item in items) {
            if (item is Map && item['product_id'] is String) {
              protectedProducts.add(item['product_id'] as String);
            }
          }
        }
      } else if (entityType == 'payment') {
        protectedTxs.add(entityId);
        final cid = payload['customer_id'];
        if (cid is String && cid.isNotEmpty) protectedCustomers.add(cid);
      } else if (entityType == 'stock_movement') {
        protectedTxs.add(entityId);
        final pid = payload['product_id'];
        if (pid is String && pid.isNotEmpty) protectedProducts.add(pid);
      } else if (entityType == 'reversal') {
        protectedTxs.add(entityId);
        final targetId = payload['target_transaction_id'];
        if (targetId is String && targetId.isNotEmpty) {
          protectedTxs.add(targetId);
        }
      } else if (entityType == 'supplier') {
        protectedSuppliers.add(entityId);
      } else if (entityType == 'supplier_transaction') {
        protectedSupplierTxs.add(entityId);
        final sid = payload['supplier_id'];
        if (sid is String && sid.isNotEmpty) protectedSuppliers.add(sid);
      } else if (entityType == 'team_member') {
        protectedTeamMembers.add(entityId);
      } else if (entityType == 'merchant_settings') {
        protectSettings = true;
      }
    }

    final conflictRows = await db.query(
      'entity_conflicts',
      where: 'resolution_status = ?',
      whereArgs: ['unresolved'],
    );
    for (final c in conflictRows) {
      final et = c['entity_type'] as String;
      final eid = c['entity_id'] as String;
      if (et == 'customer') protectedCustomers.add(eid);
      if (et == 'product') protectedProducts.add(eid);
      if (et == 'supplier') protectedSuppliers.add(eid);
      if (et == 'team_member') protectedTeamMembers.add(eid);
    }

    var appliedCount = 0;
    var skippedCount = 0;
    final errors = <String>[];

    await db.transaction((txn) async {
      // 1. Customers
      for (final raw in customers) {
        final id = raw['id']?.toString() ?? '';
        final name = raw['name']?.toString().trim() ?? '';
        final phone = raw['phone']?.toString().trim() ?? '';
        if (id.isEmpty || name.isEmpty) {
          errors.add('Remote customer missing required id or name.');
          continue;
        }
        if (protectedCustomers.contains(id)) {
          skippedCount++;
          continue;
        }
        final existingRows = await txn.query(
          'customers',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        final remoteVer = (raw['version'] as num?)?.toInt() ?? 1;
        final createdAt = raw['created_at']?.toString() ??
            DateTime.now().toUtc().toIso8601String();
        final updatedAt = raw['updated_at']?.toString() ?? createdAt;

        if (raw['deleted_at'] != null) {
          if (existingRows.isNotEmpty) {
            final existing = Customer.fromMap(existingRows.first);
            if (existing.version > remoteVer) {
              skippedCount++;
              continue;
            }
            await txn.delete('customers', where: 'id = ?', whereArgs: [id]);
            appliedCount++;
          }
          continue;
        }

        if (existingRows.isNotEmpty) {
          final existing = Customer.fromMap(existingRows.first);
          if (existing.version > remoteVer) {
            skippedCount++;
            continue;
          }
          await txn.update(
            'customers',
            {
              'id': id,
              'name': name,
              'phone': phone,
              'address': (raw['address'] as String?) ?? existing.address,
              'total_credit':
                  (raw['total_credit'] as num?)?.toDouble() ?? existing.totalCreditGiven,
              'total_paid':
                  (raw['total_paid'] as num?)?.toDouble() ?? existing.totalPaid,
              'outstanding_balance':
                  (raw['outstanding_balance'] as num?)?.toDouble() ??
                      existing.outstandingBalance,
              'notes': (raw['notes'] as String?) ?? existing.notes,
              'version': remoteVer,
              'due_date': raw['due_date']?.toString() ??
                  existing.dueDate?.toUtc().toIso8601String(),
              'created_at': existing.createdAt.toUtc().toIso8601String(),
              'updated_at': updatedAt,
              'last_activity_at':
                  raw['last_activity_at']?.toString() ?? updatedAt,
            },
            where: 'id = ?',
            whereArgs: [id],
          );
        } else {
          await txn.insert(
            'customers',
            {
              'id': id,
              'name': name,
              'phone': phone,
              'address': (raw['address'] as String?) ?? '',
              'total_credit': (raw['total_credit'] as num?)?.toDouble() ?? 0.0,
              'total_paid': (raw['total_paid'] as num?)?.toDouble() ?? 0.0,
              'outstanding_balance':
                  (raw['outstanding_balance'] as num?)?.toDouble() ?? 0.0,
              'notes': (raw['notes'] as String?) ?? '',
              'version': remoteVer,
              'due_date': raw['due_date']?.toString(),
              'created_at': createdAt,
              'updated_at': updatedAt,
              'last_activity_at':
                  raw['last_activity_at']?.toString() ?? updatedAt,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        appliedCount++;
      }

      // 2. Products
      for (final raw in products) {
        final id = raw['id']?.toString() ?? '';
        final name = raw['name']?.toString().trim() ?? '';
        final priceNum = raw['selling_price'] as num?;
        if (id.isEmpty || name.isEmpty || priceNum == null) {
          errors.add('Remote product missing required id, name, or selling_price.');
          continue;
        }
        if (protectedProducts.contains(id)) {
          skippedCount++;
          continue;
        }
        final existingRows = await txn.query(
          'inventory',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        final remoteVer = (raw['version'] as num?)?.toInt() ?? 1;
        if (existingRows.isNotEmpty) {
          final existing = Product.fromMap(existingRows.first);
          if (existing.version > remoteVer) {
            skippedCount++;
            continue;
          }
        }
        if (raw['deleted_at'] != null) {
          if (existingRows.isNotEmpty) {
            await txn.delete('inventory', where: 'id = ?', whereArgs: [id]);
            appliedCount++;
          }
          continue;
        }
        final createdAt = raw['created_at']?.toString() ??
            DateTime.now().toUtc().toIso8601String();
        final updatedAt = raw['updated_at']?.toString() ?? createdAt;
        await txn.insert(
          'inventory',
          {
            'id': id,
            'name': name,
            'sku': (raw['sku'] as String?) ?? '',
            'category': (raw['category'] as String?) ?? 'General',
            'selling_price': priceNum.toDouble(),
            'purchase_price': (raw['purchase_price'] as num?)?.toDouble(),
            'current_stock': (raw['current_stock'] as num?)?.toInt() ?? 0,
            'low_stock_threshold':
                (raw['low_stock_threshold'] as num?)?.toInt() ?? 5,
            'unit': (raw['unit'] as String?) ?? 'unit',
            'version': remoteVer,
            'created_at': createdAt,
            'updated_at': updatedAt,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        appliedCount++;
      }

      // 3. Sales
      for (final raw in sales) {
        final id = raw['id']?.toString() ?? '';
        final txType = raw['tx_type']?.toString() ?? '';
        final totalNum = raw['total_amount'] as num?;
        final createdAt = raw['created_at']?.toString() ?? '';
        if (id.isEmpty || txType.isEmpty || totalNum == null || createdAt.isEmpty) {
          errors.add('Remote sale missing required fields.');
          continue;
        }
        if (txType != 'cash_sale' &&
            txType != 'credit_sale' &&
            txType != 'reversal') {
          errors.add('Unsupported remote sale tx_type "$txType" for $id.');
          continue;
        }
        if (protectedTxs.contains(id)) {
          skippedCount++;
          continue;
        }
        final customerId = raw['customer_id']?.toString();
        var customerName = 'Walk-in Customer';
        if (customerId != null && customerId.isNotEmpty) {
          final cRows = await txn.query(
            'customers',
            where: 'id = ?',
            whereArgs: [customerId],
            limit: 1,
          );
          if (cRows.isEmpty) {
            errors.add(
              'Referential integrity error: sale $id references missing customer $customerId.',
            );
            continue;
          }
          customerName = cRows.first['name'] as String;
        }

        final existingTx = await txn.query(
          'local_transactions',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (existingTx.isNotEmpty) {
          if (existingTx.first['sync_status'] != 'synced') {
            await txn.update(
              'local_transactions',
              {'sync_status': 'synced'},
              where: 'id = ?',
              whereArgs: [id],
            );
            appliedCount++;
          } else {
            skippedCount++;
          }
          continue;
        }

        final itemDetails = (raw['item_details'] as String?) ?? '';
        await txn.insert(
          'local_transactions',
          {
            'id': id,
            'tx_type': txType,
            'customer_id': customerId,
            'customer_name': customerName,
            'item_details': itemDetails,
            'total_amount': totalNum.toDouble(),
            'payment_amount': (raw['payment_amount'] as num?)?.toDouble() ?? 0.0,
            'payment_method': (raw['payment_method'] as String?) ?? 'cash',
            'timestamp': createdAt,
            'notes': (raw['notes'] as String?) ?? '',
            'sync_status': 'synced',
            'submission_id': null,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (txType == 'reversal') {
          final m = RegExp(r'^Reversal of ([^:]+):').firstMatch(itemDetails);
          if (m != null) {
            final targetId = m.group(1)!;
            final existingRev = await txn.query(
              'transaction_history',
              where: 'related_transaction_id = ? AND action_type = ?',
              whereArgs: [targetId, 'transaction_reversed'],
              limit: 1,
            );
            if (existingRev.isEmpty) {
              await txn.insert('transaction_history', {
                'id': _uuid.v4(),
                'related_transaction_id': targetId,
                'action_type': 'transaction_reversed',
                'previous_value': '${totalNum.toDouble()}',
                'new_value': '0.0',
                'timestamp': createdAt,
                'related_entity_id': customerId ?? '',
                'description': 'Synced reversal $id: ${(raw['notes'] as String?) ?? ''}',
              });
            }
          }
        }
        appliedCount++;
      }

      // 4. Payments
      for (final raw in payments) {
        final id = raw['id']?.toString() ?? '';
        final customerId = raw['customer_id']?.toString() ?? '';
        final amountNum = raw['amount'] as num?;
        final createdAt = raw['created_at']?.toString() ?? '';
        if (id.isEmpty ||
            customerId.isEmpty ||
            amountNum == null ||
            createdAt.isEmpty) {
          errors.add('Remote payment missing required fields.');
          continue;
        }
        if (protectedTxs.contains(id)) {
          skippedCount++;
          continue;
        }
        final cRows = await txn.query(
          'customers',
          where: 'id = ?',
          whereArgs: [customerId],
          limit: 1,
        );
        if (cRows.isEmpty) {
          errors.add(
            'Referential integrity error: payment $id references missing customer $customerId.',
          );
          continue;
        }
        final customerName = cRows.first['name'] as String;
        final existingTx = await txn.query(
          'local_transactions',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (existingTx.isNotEmpty) {
          if (existingTx.first['sync_status'] != 'synced') {
            await txn.update(
              'local_transactions',
              {'sync_status': 'synced'},
              where: 'id = ?',
              whereArgs: [id],
            );
            appliedCount++;
          } else {
            skippedCount++;
          }
          continue;
        }
        final method = (raw['payment_method'] as String?) ?? 'cash';
        final amount = amountNum.toDouble();
        await txn.insert(
          'local_transactions',
          {
            'id': id,
            'tx_type': LocalTxType.payment.value,
            'customer_id': customerId,
            'customer_name': customerName,
            'item_details': 'Payment (${method.toUpperCase()})',
            'total_amount': amount,
            'payment_amount': amount,
            'payment_method': method,
            'timestamp': createdAt,
            'notes': (raw['notes'] as String?) ?? 'Payment collected',
            'sync_status': 'synced',
            'submission_id': null,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        appliedCount++;
      }

      // 5. Stock movements (manual adjustments only; sale/reversal deductions already tracked on products)
      for (final raw in stockMovements) {
        final id = raw['id']?.toString() ?? '';
        final productId = raw['product_id']?.toString() ?? '';
        final deltaNum = raw['delta_qty'] as num?;
        final createdAt = raw['created_at']?.toString() ?? '';
        final opId = raw['operation_id']?.toString() ?? '';
        final reason = (raw['reason'] as String?) ?? '';
        if (id.isEmpty ||
            productId.isEmpty ||
            deltaNum == null ||
            createdAt.isEmpty) {
          errors.add('Remote stock movement missing required fields.');
          continue;
        }
        if (localOutboxOps.contains(opId) ||
            (opId.contains(':') &&
                (reason.startsWith('Sale ') || reason.startsWith('Reversal ')))) {
          skippedCount++;
          continue;
        }
        if (protectedTxs.contains(id)) {
          skippedCount++;
          continue;
        }
        final pRows = await txn.query(
          'inventory',
          where: 'id = ?',
          whereArgs: [productId],
          limit: 1,
        );
        if (pRows.isEmpty) {
          errors.add(
            'Referential integrity error: stock movement $id references missing product $productId.',
          );
          continue;
        }
        final prod = Product.fromMap(pRows.first);
        final existingTx = await txn.query(
          'local_transactions',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (existingTx.isNotEmpty) {
          skippedCount++;
          continue;
        }
        final delta = deltaNum.toInt();
        await txn.insert(
          'local_transactions',
          {
            'id': id,
            'tx_type': LocalTxType.stockAdjustment.value,
            'customer_id': null,
            'customer_name': prod.name,
            'item_details':
                '${prod.name} (${delta >= 0 ? '+$delta' : '$delta'} ${prod.unit})',
            'total_amount': 0.0,
            'payment_amount': 0.0,
            'payment_method': 'stock',
            'timestamp': createdAt,
            'notes': reason.isEmpty ? 'Synced stock adjustment' : reason,
            'sync_status': 'synced',
            'submission_id': null,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        appliedCount++;
      }

      // 6. Suppliers
      for (final raw in suppliers) {
        final id = raw['id']?.toString() ?? '';
        final name = raw['name']?.toString().trim() ?? '';
        if (id.isEmpty || name.isEmpty) continue;
        if (protectedSuppliers.contains(id)) {
          skippedCount++;
          continue;
        }
        final existingRows = await txn.query(
          'suppliers',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        final remoteVer = (raw['version'] as num?)?.toInt() ?? 1;
        if (existingRows.isNotEmpty) {
          final existing = Supplier.fromMap(existingRows.first);
          if (existing.version > remoteVer) {
            skippedCount++;
            continue;
          }
        }
        if (raw['deleted_at'] != null) {
          if (existingRows.isNotEmpty) {
            await txn.delete('suppliers', where: 'id = ?', whereArgs: [id]);
            appliedCount++;
          }
          continue;
        }
        final createdAt = raw['created_at']?.toString() ??
            DateTime.now().toUtc().toIso8601String();
        final updatedAt = raw['updated_at']?.toString() ?? createdAt;
        await txn.insert(
          'suppliers',
          {
            'id': id,
            'name': name,
            'phone': (raw['phone'] as String?) ?? '',
            'address': (raw['address'] as String?) ?? '',
            'total_purchases': (raw['total_purchases'] as num?)?.toDouble() ?? 0.0,
            'total_paid': (raw['total_paid'] as num?)?.toDouble() ?? 0.0,
            'payable_balance': (raw['payable_balance'] as num?)?.toDouble() ?? 0.0,
            'notes': (raw['notes'] as String?) ?? '',
            'version': remoteVer,
            'created_at': createdAt,
            'updated_at': updatedAt,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        appliedCount++;
      }

      // 7. Supplier Transactions
      for (final raw in supplierTransactions) {
        final id = raw['id']?.toString() ?? '';
        final opId = raw['operation_id']?.toString() ?? '';
        final supplierId = raw['supplier_id']?.toString() ?? '';
        if (id.isEmpty || supplierId.isEmpty) continue;
        if (protectedSupplierTxs.contains(id) ||
            (opId.isNotEmpty && localOutboxOps.contains(opId))) {
          skippedCount++;
          continue;
        }
        final existingRows = await txn.query(
          'supplier_transactions',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (existingRows.isNotEmpty) {
          skippedCount++;
          continue;
        }
        await txn.insert(
          'supplier_transactions',
          {
            'id': id,
            'supplier_id': supplierId,
            'supplier_name': (raw['supplier_name'] as String?) ?? '',
            'tx_type': (raw['tx_type'] as String?) ?? 'purchase',
            'amount': (raw['amount'] as num?)?.toDouble() ?? 0.0,
            'payment_method': (raw['payment_method'] as String?) ?? 'cash',
            'notes': (raw['notes'] as String?) ?? '',
            'timestamp': (raw['created_at'] ?? raw['timestamp'])?.toString() ??
                DateTime.now().toUtc().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        appliedCount++;
      }

      // 8. Team Members
      for (final raw in teamMembers) {
        final id = raw['id']?.toString() ?? '';
        final name = raw['name']?.toString().trim() ?? '';
        if (id.isEmpty || name.isEmpty) continue;
        if (protectedTeamMembers.contains(id)) {
          skippedCount++;
          continue;
        }
        final existingRows = await txn.query(
          'team_members',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (raw['deleted_at'] != null) {
          if (existingRows.isNotEmpty) {
            await txn.delete('team_members', where: 'id = ?', whereArgs: [id]);
            appliedCount++;
          }
          continue;
        }
        final createdAt = raw['created_at']?.toString() ??
            DateTime.now().toUtc().toIso8601String();
        await txn.insert(
          'team_members',
          {
            'id': id,
            'name': name,
            'phone': (raw['phone'] as String?) ?? '',
            'role': (raw['role'] as String?) ?? 'Staff',
            'relationship': (raw['relationship'] as String?) ?? 'Staff',
            'status': (raw['status'] as String?) ?? 'active',
            'device_name': (raw['device_name'] as String?) ?? 'Authorized Device',
            'can_manage_finance':
                (raw['can_manage_finance'] == true || raw['can_manage_finance'] == 1)
                    ? 1
                    : 0,
            'can_manage_settings':
                (raw['can_manage_settings'] == true || raw['can_manage_settings'] == 1)
                    ? 1
                    : 0,
            'last_sync_at': raw['last_sync_at']?.toString() ?? createdAt,
            'created_at': createdAt,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        appliedCount++;
      }

      // 9. Merchant Settings
      if (merchantSettings != null) {
        if (protectSettings) {
          skippedCount++;
        } else {
          final parsed = MerchantSettings.fromMap(merchantSettings);
          await txn.insert(
            'app_settings',
            {
              'key': 'merchant_settings',
              'value_json': jsonEncode(parsed.toMap()),
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          appliedCount++;
        }
      }
    });

    return RemoteApplyResult(
      appliedCount: appliedCount,
      skippedCount: skippedCount,
      errors: errors,
    );
  }

  @override
  Future<BackupRestoreResult> restoreBackup({
    required List<Customer> customers,
    required List<Supplier> suppliers,
    required List<SupplierTransaction> supplierTransactions,
    required List<Product> products,
    required List<LocalTransaction> transactions,
    required List<TransactionHistoryEntry> history,
    required List<TeamMember> teamMembers,
    MerchantSettings? settings,
    required bool replaceExisting,
  }) async {
    final db = await database;
    var custRestored = 0;
    var supRestored = 0;
    var supTxRestored = 0;
    var prodRestored = 0;
    var txRestored = 0;
    var histRestored = 0;
    var teamRestored = 0;
    var skipped = 0;

    await db.transaction((txn) async {
      if (replaceExisting) {
        await txn.delete('customers');
        await txn.delete('suppliers');
        await txn.delete('supplier_transactions');
        await txn.delete('inventory');
        await txn.delete('local_transactions');
        await txn.delete('transaction_history');
        await txn.delete('team_members');
      }

      Future<bool> existsById(String table, String id) async {
        if (replaceExisting) return false;
        final rows = await txn.query(
          table,
          columns: const ['id'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        return rows.isNotEmpty;
      }

      for (final c in customers) {
        if (await existsById('customers', c.id)) {
          skipped++;
          continue;
        }
        await txn.insert('customers', c.toMap());
        custRestored++;
      }
      for (final s in suppliers) {
        if (await existsById('suppliers', s.id)) {
          skipped++;
          continue;
        }
        await txn.insert('suppliers', s.toMap());
        supRestored++;
      }
      for (final st in supplierTransactions) {
        if (await existsById('supplier_transactions', st.id)) {
          skipped++;
          continue;
        }
        await txn.insert('supplier_transactions', st.toMap());
        supTxRestored++;
      }
      for (final p in products) {
        if (await existsById('inventory', p.id)) {
          skipped++;
          continue;
        }
        await txn.insert('inventory', p.toMap());
        prodRestored++;
      }
      for (final t in transactions) {
        if (await existsById('local_transactions', t.id)) {
          skipped++;
          continue;
        }
        await txn.insert('local_transactions', t.toMap());
        txRestored++;
      }
      for (final h in history) {
        if (await existsById('transaction_history', h.id)) {
          skipped++;
          continue;
        }
        await txn.insert('transaction_history', h.toMap());
        histRestored++;
      }
      for (final m in teamMembers) {
        if (await existsById('team_members', m.id)) {
          skipped++;
          continue;
        }
        await txn.insert('team_members', m.toMap());
        teamRestored++;
      }

      if (settings != null) {
        await txn.insert(
          'app_settings',
          {
            'key': 'merchant_settings',
            'value_json': jsonEncode(settings.toMap()),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });

    return BackupRestoreResult(
      customersRestored: custRestored,
      suppliersRestored: supRestored,
      supplierTransactionsRestored: supTxRestored,
      productsRestored: prodRestored,
      transactionsRestored: txRestored,
      historyRestored: histRestored,
      teamMembersRestored: teamRestored,
      settingsRestored: settings != null,
      skippedDuplicates: skipped,
    );
  }
}

class _SqliteCustomerRepo implements CustomerRepository {
  _SqliteCustomerRepo(this.owner);
  final SqliteVyaporaDatabase owner;

  @override
  Future<List<Customer>> getAll({String query = ''}) async {
    final db = await owner.database;
    final q = query.trim().toLowerCase();
    final rows = q.isEmpty
        ? await db.query('customers', orderBy: 'updated_at DESC')
        : await db.query(
            'customers',
            where: 'LOWER(name) LIKE ? OR LOWER(phone) LIKE ?',
            whereArgs: ['%$q%', '%$q%'],
            orderBy: 'updated_at DESC',
          );
    return rows.map((r) => Customer.fromMap(r)).toList();
  }

  @override
  Future<Customer?> getById(String id) async {
    final db = await owner.database;
    final rows = await db.query(
      'customers',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Customer.fromMap(rows.first);
  }

  @override
  Future<Customer> add({
    required String name,
    required String phone,
    String address = '',
    double openingBalance = 0.0,
    DateTime? dueDate,
    String notes = '',
  }) async {
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Customer name cannot be empty.');
    }
    if (cleanPhone.length < 7) {
      throw ArgumentError('Enter a valid phone number.');
    }
    if (openingBalance < 0) {
      throw ArgumentError('Opening balance cannot be negative.');
    }

    final db = await owner.database;
    final existingPhone = await db.query(
      'customers',
      where: 'phone = ?',
      whereArgs: [cleanPhone],
      limit: 1,
    );
    if (existingPhone.isNotEmpty) {
      throw StateError('A customer with phone $cleanPhone already exists.');
    }

    final now = DateTime.now().toUtc();
    final customer = Customer(
      id: owner._uuid.v4(),
      name: cleanName,
      phone: cleanPhone,
      address: address.trim(),
      outstandingBalance: openingBalance,
      totalCreditGiven: openingBalance,
      totalPaid: 0.0,
      dueDate: dueDate,
      createdAt: now,
      updatedAt: now,
      lastActivityAt: now,
      notes: notes.trim(),
    );

    await db.transaction((txn) async {
      await txn.insert(
        'customers',
        customer.toMap(),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': customer.id,
        'action_type': 'customer_created',
        'previous_value': '',
        'new_value': jsonEncode({
          'name': customer.name,
          'phone': customer.phone,
          'opening_balance': openingBalance,
        }),
        'timestamp': now.toIso8601String(),
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: customer.id,
        entityType: 'customer',
        operationType: 'customer_create',
        payload: {
          'name': customer.name,
          'phone': customer.phone,
          'address': customer.address,
          'opening_balance': openingBalance,
          'notes': customer.notes,
        },
        timestamp: now,
      );
    });

    return customer;
  }

  @override
  Future<Customer> update(Customer customer) async {
    if (customer.name.trim().isEmpty) {
      throw ArgumentError('Customer name cannot be empty.');
    }
    final db = await owner.database;
    final existing = await getById(customer.id);
    if (existing == null) {
      throw StateError('Customer ${customer.id} not found.');
    }

    final now = DateTime.now().toUtc();
    final updated = customer.copyWith(
      name: customer.name.trim(),
      phone: customer.phone.trim(),
      address: customer.address.trim(),
      notes: customer.notes.trim(),
      version: existing.version + 1,
      updatedAt: now,
    );

    await db.transaction((txn) async {
      await txn.update(
        'customers',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': updated.id,
        'action_type': 'customer_edited',
        'previous_value': jsonEncode({
          'name': existing.name,
          'phone': existing.phone,
          'address': existing.address,
        }),
        'new_value': jsonEncode({
          'name': updated.name,
          'phone': updated.phone,
          'address': updated.address,
        }),
        'timestamp': now.toIso8601String(),
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: updated.id,
        entityType: 'customer',
        operationType: 'customer_update',
        payload: {
          'name': updated.name,
          'phone': updated.phone,
          'address': updated.address,
          'notes': updated.notes,
          'base_version': existing.version,
        },
        timestamp: now,
      );
    });

    return updated;
  }

  @override
  Future<void> delete(String id) async {
    final db = await owner.database;
    final existing = await getById(id);
    if (existing == null) return;

    final now = DateTime.now().toUtc();
    await db.transaction((txn) async {
      await txn.delete('customers', where: 'id = ?', whereArgs: [id]);
      // Preserve history even when customer is removed
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': id,
        'action_type': 'customer_deleted',
        'previous_value': jsonEncode({
          'name': existing.name,
          'outstanding_balance': existing.outstandingBalance,
        }),
        'new_value': '',
        'timestamp': now.toIso8601String(),
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: id,
        entityType: 'customer',
        operationType: 'customer_delete',
        payload: {'base_version': existing.version},
        timestamp: now,
      );
    });
  }
}

class _SqliteInventoryRepo implements InventoryRepository {
  _SqliteInventoryRepo(this.owner);
  final SqliteVyaporaDatabase owner;

  @override
  Future<List<Product>> getAll({
    String query = '',
    bool lowStockOnly = false,
  }) async {
    final db = await owner.database;
    final rows = await db.query('inventory', orderBy: 'updated_at DESC');
    final q = query.trim().toLowerCase();
    return rows.map((r) => Product.fromMap(r)).where((p) {
      if (lowStockOnly && !p.isLowStock) return false;
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.sku.toLowerCase().contains(q) ||
          p.category.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Future<Product?> getById(String id) async {
    final db = await owner.database;
    final rows = await db.query(
      'inventory',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Product.fromMap(rows.first);
  }

  @override
  Future<Product> add({
    required String name,
    required String sku,
    required String category,
    required double sellingPrice,
    double? purchasePrice,
    required int currentStock,
    required int lowStockThreshold,
    required String unit,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Product name cannot be empty.');
    }
    if (sellingPrice <= 0) {
      throw ArgumentError('Selling price must be greater than zero.');
    }
    if (currentStock < 0 || lowStockThreshold < 0) {
      throw ArgumentError('Stock quantities cannot be negative.');
    }

    final db = await owner.database;
    final now = DateTime.now().toUtc();
    final id = owner._uuid.v4();
    final resolvedSku = sku.trim().isEmpty
        ? 'SKU-${id.substring(0, 6).toUpperCase()}'
        : sku.trim();

    final dup = await db.query(
      'inventory',
      where: 'LOWER(sku) = ?',
      whereArgs: [resolvedSku.toLowerCase()],
      limit: 1,
    );
    if (dup.isNotEmpty) {
      throw StateError('A product with SKU $resolvedSku already exists.');
    }

    final product = Product(
      id: id,
      name: cleanName,
      sku: resolvedSku,
      category: category.trim().isEmpty ? 'General' : category.trim(),
      price: sellingPrice,
      purchasePrice: purchasePrice,
      stockQty: currentStock,
      lowStockThreshold: lowStockThreshold,
      unit: unit.trim().isEmpty ? 'unit' : unit.trim(),
      createdAt: now,
      updatedAt: now,
    );

    await db.transaction((txn) async {
      await txn.insert(
        'inventory',
        product.toMap(),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      final txId = owner._uuid.v4();
      await txn.insert('local_transactions', {
        'id': txId,
        'tx_type': LocalTxType.stockAdjustment.value,
        'customer_id': null,
        'customer_name': product.name,
        'item_details': '${product.name} (+$currentStock ${product.unit})',
        'total_amount': 0.0,
        'payment_amount': 0.0,
        'payment_method': 'stock',
        'timestamp': now.toIso8601String(),
        'notes': 'Initial stock added',
        'sync_status': 'local',
      });
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': txId,
        'action_type': 'product_created',
        'previous_value': '0',
        'new_value': '$currentStock',
        'timestamp': now.toIso8601String(),
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: product.id,
        entityType: 'product',
        operationType: 'product_create',
        payload: {
          'name': product.name,
          'sku': product.sku,
          'category': product.category,
          'selling_price': product.price,
          'purchase_price': product.purchasePrice,
          'current_stock': product.stockQty,
          'low_stock_threshold': product.lowStockThreshold,
          'unit': product.unit,
        },
        timestamp: now,
      );
    });

    return product;
  }

  @override
  Future<Product> update(Product product) async {
    if (product.name.trim().isEmpty) {
      throw ArgumentError('Product name cannot be empty.');
    }
    if (product.price <= 0) {
      throw ArgumentError('Selling price must be greater than zero.');
    }
    final db = await owner.database;
    final existing = await getById(product.id);
    if (existing == null) {
      throw StateError('Product ${product.id} not found.');
    }

    final now = DateTime.now().toUtc();
    final updated = product.copyWith(
      name: product.name.trim(),
      sku: product.sku.trim(),
      category: product.category.trim(),
      unit: product.unit.trim(),
      version: existing.version + 1,
      updatedAt: now,
    );

    await db.transaction((txn) async {
      await txn.update(
        'inventory',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': updated.id,
        'action_type': 'product_edited',
        'previous_value': jsonEncode({
          'name': existing.name,
          'selling_price': existing.price,
          'low_stock_threshold': existing.lowStockThreshold,
        }),
        'new_value': jsonEncode({
          'name': updated.name,
          'selling_price': updated.price,
          'low_stock_threshold': updated.lowStockThreshold,
        }),
        'timestamp': now.toIso8601String(),
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: updated.id,
        entityType: 'product',
        operationType: 'product_update',
        payload: {
          'name': updated.name,
          'sku': updated.sku,
          'category': updated.category,
          'selling_price': updated.price,
          'low_stock_threshold': updated.lowStockThreshold,
          'unit': updated.unit,
          'base_version': existing.version,
        },
        timestamp: now,
      );
    });

    return updated;
  }

  @override
  Future<void> delete(String id) async {
    final db = await owner.database;
    final existing = await getById(id);
    if (existing == null) return;

    final now = DateTime.now().toUtc();
    await db.transaction((txn) async {
      await txn.delete('inventory', where: 'id = ?', whereArgs: [id]);
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': id,
        'action_type': 'product_deleted',
        'previous_value': jsonEncode({
          'name': existing.name,
          'current_stock': existing.stockQty,
        }),
        'new_value': '',
        'timestamp': now.toIso8601String(),
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: id,
        entityType: 'product',
        operationType: 'product_delete',
        payload: {'base_version': existing.version},
        timestamp: now,
      );
    });
  }

  @override
  Future<Product> adjustStock({
    required String productId,
    required int deltaQty,
    required String reason,
  }) async {
    if (deltaQty == 0) {
      throw ArgumentError('Stock adjustment quantity cannot be zero.');
    }
    final db = await owner.database;
    final existing = await getById(productId);
    if (existing == null) {
      throw StateError('Product $productId not found.');
    }
    if (existing.stockQty + deltaQty < 0) {
      throw StateError(
        'Cannot reduce stock below 0 (available: ${existing.stockQty} ${existing.unit}).',
      );
    }

    final nextQty = existing.stockQty + deltaQty;
    final now = DateTime.now().toUtc();
    final updated = existing.copyWith(stockQty: nextQty, updatedAt: now);

    await db.transaction((txn) async {
      await txn.update(
        'inventory',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [productId],
      );
      final txId = owner._uuid.v4();
      await txn.insert('local_transactions', {
        'id': txId,
        'tx_type': LocalTxType.stockAdjustment.value,
        'customer_id': null,
        'customer_name': existing.name,
        'item_details':
            '${existing.name} (${deltaQty >= 0 ? '+$deltaQty' : '$deltaQty'} ${existing.unit})',
        'total_amount': 0.0,
        'payment_amount': 0.0,
        'payment_method': 'stock',
        'timestamp': now.toIso8601String(),
        'notes': reason.trim().isEmpty ? 'Manual adjustment' : reason.trim(),
        'sync_status': 'local',
        'submission_id': null,
      });
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': txId,
        'action_type': deltaQty > 0 ? 'stock_added' : 'stock_reduced',
        'previous_value': '${existing.stockQty}',
        'new_value': '$nextQty',
        'timestamp': now.toIso8601String(),
        'related_entity_id': existing.id,
        'description':
            '${existing.name}: ${deltaQty >= 0 ? '+$deltaQty' : '$deltaQty'} ${existing.unit}',
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: txId,
        entityType: 'stock_movement',
        operationType: deltaQty > 0 ? 'stock_addition' : 'stock_reduction',
        payload: {
          'product_id': existing.id,
          'delta_qty': deltaQty,
          'reason': reason.trim().isEmpty ? 'Manual adjustment' : reason.trim(),
        },
        timestamp: now,
      );
    });

    return updated;
  }
}

class _SqliteTransactionRepo implements TransactionRepository {
  _SqliteTransactionRepo(this.owner);
  final SqliteVyaporaDatabase owner;

  @override
  Future<List<LocalTransaction>> getAll({LocalTxType? filterType}) async {
    final db = await owner.database;
    final rows = filterType == null
        ? await db.query('local_transactions', orderBy: 'timestamp DESC')
        : await db.query(
            'local_transactions',
            where: 'tx_type = ?',
            whereArgs: [filterType.value],
            orderBy: 'timestamp DESC',
          );
    return rows.map((r) => LocalTransaction.fromMap(r)).toList();
  }

  @override
  Future<LocalTransaction?> getById(String id) async {
    final db = await owner.database;
    final rows = await db.query(
      'local_transactions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LocalTransaction.fromMap(rows.first);
  }

  @override
  Future<LocalTransaction> recordSale({
    required Customer customer,
    required List<BillLineItem> items,
    required String paymentMode,
    required double paidAmount,
    String notes = '',
    String? submissionId,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('At least one product is required for a sale.');
    }

    final db = await owner.database;
    if (submissionId != null && submissionId.isNotEmpty) {
      final existingSub = await db.query(
        'local_transactions',
        where: 'submission_id = ?',
        whereArgs: [submissionId],
        limit: 1,
      );
      if (existingSub.isNotEmpty) {
        return LocalTransaction.fromMap(existingSub.first);
      }
    }

    var totalPaise = 0;
    for (final item in items) {
      if (item.quantity <= 0) {
        throw ArgumentError('Quantity for ${item.product.name} must be > 0.');
      }
      totalPaise += MoneyMath.toPaise(item.product.price) * item.quantity;
    }
    final total = MoneyMath.fromPaise(totalPaise);
    final effectivePaid = MoneyMath.round2(paidAmount.clamp(0.0, total));
    final creditDue = MoneyMath.clampZero(MoneyMath.subtract(total, effectivePaid));
    final now = DateTime.now().toUtc();
    final txId = owner._uuid.v4();
    final itemSummary =
        items.map((e) => '${e.product.name} x${e.quantity}').join(', ');
    final txType = MoneyMath.isPositive(creditDue)
        ? LocalTxType.creditSale
        : LocalTxType.cashSale;

    final tx = LocalTransaction(
      id: txId,
      txType: txType,
      customerId: customer.id,
      customerName: customer.name,
      itemDetails: itemSummary,
      totalAmount: total,
      paymentAmount: effectivePaid,
      paymentMethod: paymentMode,
      timestamp: now,
      notes: notes.trim(),
      syncStatus: 'local',
      submissionId: submissionId,
    );

    await db.transaction((txn) async {
      // Validate customer existence and product stock before mutating
      final custRows = await txn.query(
        'customers',
        where: 'id = ?',
        whereArgs: [customer.id],
        limit: 1,
      );
      if (custRows.isEmpty) {
        throw StateError('Customer ${customer.name} does not exist.');
      }
      final currentCust = Customer.fromMap(custRows.first);

      final stockUpdates = <(Product, int)>[];
      for (final item in items) {
        final rows = await txn.query(
          'inventory',
          where: 'id = ?',
          whereArgs: [item.product.id],
          limit: 1,
        );
        if (rows.isEmpty) {
          throw StateError('Product ${item.product.name} does not exist.');
        }
        final current = Product.fromMap(rows.first);
        if (current.stockQty < item.quantity) {
          throw StateError(
            'Insufficient stock for ${current.name}: requested ${item.quantity}, available ${current.stockQty}.',
          );
        }
        stockUpdates.add((current, current.stockQty - item.quantity));
      }

      await txn.insert(
        'local_transactions',
        tx.toMap(),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );

      for (final entry in stockUpdates) {
        final current = entry.$1;
        final nextQty = entry.$2;
        await txn.update(
          'inventory',
          current.copyWith(stockQty: nextQty, updatedAt: now).toMap(),
          where: 'id = ?',
          whereArgs: [current.id],
        );
        await txn.insert('transaction_history', {
          'id': owner._uuid.v4(),
          'related_transaction_id': txId,
          'action_type': 'sale_stock_deduction',
          'previous_value': '${current.stockQty}',
          'new_value': '$nextQty',
          'timestamp': now.toIso8601String(),
          'related_entity_id': current.id,
          'description': '${current.name} sold (${current.stockQty} -> $nextQty)',
        });
      }

      final nextBalance =
          MoneyMath.add(currentCust.outstandingBalance, creditDue);
      final updatedCust = currentCust.copyWith(
        outstandingBalance: nextBalance,
        totalCreditGiven:
            MoneyMath.add(currentCust.totalCreditGiven, creditDue),
        totalPaid: MoneyMath.add(currentCust.totalPaid, effectivePaid),
        updatedAt: now,
        lastActivityAt: now,
      );
      await txn.update(
        'customers',
        updatedCust.toMap(),
        where: 'id = ?',
        whereArgs: [currentCust.id],
      );

      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': txId,
        'action_type': txType == LocalTxType.creditSale
            ? 'credit_sale_recorded'
            : 'cash_sale_recorded',
        'previous_value': '${currentCust.outstandingBalance}',
        'new_value': '$nextBalance',
        'timestamp': now.toIso8601String(),
        'related_entity_id': currentCust.id,
        'description':
            '${txType.label} ₹${total.toStringAsFixed(2)} for ${currentCust.name}',
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: txId,
        entityType: 'sale',
        operationType:
            txType == LocalTxType.creditSale ? 'credit_sale' : 'cash_sale',
        payload: {
          'customer_id': currentCust.id,
          'items': items
              .map((i) => {'product_id': i.product.id, 'quantity': i.quantity})
              .toList(),
          'item_details': itemSummary,
          'payment_amount': effectivePaid,
          'payment_method': paymentMode,
          'notes': notes.trim(),
        },
        timestamp: now,
      );
    });

    return tx;
  }

  @override
  Future<void> updateSyncStatus(String transactionId, String syncStatus) async {
    final db = await owner.database;
    await db.update(
      'local_transactions',
      {'sync_status': syncStatus},
      where: 'id = ?',
      whereArgs: [transactionId],
    );
  }

  @override
  Future<LocalTransaction> reverseTransaction({
    required String transactionId,
    required String reason,
  }) async {
    final db = await owner.database;
    final orig = await getById(transactionId);
    if (orig == null) {
      throw StateError('Transaction $transactionId not found.');
    }
    if (orig.txType == LocalTxType.reversal) {
      throw StateError('Cannot reverse a reversal transaction.');
    }
    if (orig.txType == LocalTxType.stockAdjustment) {
      throw StateError(
        'Stock adjustments cannot be reversed directly; record a counter-adjustment instead.',
      );
    }

    final now = DateTime.now().toUtc();
    final reversalId = owner._uuid.v4();
    final reversal = LocalTransaction(
      id: reversalId,
      txType: LocalTxType.reversal,
      customerId: orig.customerId,
      customerName: orig.customerName,
      itemDetails: 'Reversal of ${orig.id}: ${orig.itemDetails}',
      totalAmount: orig.totalAmount,
      paymentAmount: orig.paymentAmount,
      paymentMethod: orig.paymentMethod,
      timestamp: now,
      notes: reason,
      syncStatus: 'local',
    );

    await db.transaction((txn) async {
      final existingReversal = await txn.query(
        'transaction_history',
        where: 'related_transaction_id = ? AND action_type = ?',
        whereArgs: [transactionId, 'transaction_reversed'],
        limit: 1,
      );
      if (existingReversal.isNotEmpty) {
        throw StateError('Transaction $transactionId has already been reversed.');
      }

      await txn.insert('local_transactions', reversal.toMap());

      // Restore stock exactly once if reversing a sale
      if (orig.txType == LocalTxType.creditSale ||
          orig.txType == LocalTxType.cashSale) {
        final restoreByProduct = <String, int>{};
        final deductionRows = await txn.query(
          'transaction_history',
          where: 'related_transaction_id = ? AND action_type = ?',
          whereArgs: [transactionId, 'sale_stock_deduction'],
        );
        for (final row in deductionRows) {
          final prodId = (row['related_entity_id'] as String?) ?? '';
          final prev = int.tryParse((row['previous_value'] as String?) ?? '');
          final next = int.tryParse((row['new_value'] as String?) ?? '');
          if (prodId.isNotEmpty && prev != null && next != null && prev > next) {
            restoreByProduct[prodId] =
                (restoreByProduct[prodId] ?? 0) + (prev - next);
          }
        }
        if (restoreByProduct.isEmpty) {
          final outboxRows = await txn.query(
            'sync_outbox',
            where: 'entity_id = ? AND entity_type = ?',
            whereArgs: [transactionId, 'sale'],
            limit: 1,
          );
          if (outboxRows.isNotEmpty) {
            final payload = jsonDecode(outboxRows.first['payload_json'] as String)
                as Map<String, dynamic>;
            final items = payload['items'];
            if (items is List) {
              for (final item in items) {
                if (item is Map && item['product_id'] is String) {
                  final pid = item['product_id'] as String;
                  final qty = (item['quantity'] as num?)?.toInt() ?? 0;
                  if (qty > 0) {
                    restoreByProduct[pid] = (restoreByProduct[pid] ?? 0) + qty;
                  }
                }
              }
            }
          }
        }
        for (final entry in restoreByProduct.entries) {
          final prodRows = await txn.query(
            'inventory',
            where: 'id = ?',
            whereArgs: [entry.key],
            limit: 1,
          );
          if (prodRows.isEmpty) continue;
          final current = Product.fromMap(prodRows.first);
          final restoredQty = current.stockQty + entry.value;
          await txn.update(
            'inventory',
            current.copyWith(stockQty: restoredQty, updatedAt: now).toMap(),
            where: 'id = ?',
            whereArgs: [current.id],
          );
          await txn.insert('transaction_history', {
            'id': owner._uuid.v4(),
            'related_transaction_id': reversalId,
            'action_type': 'reversal_stock_restoration',
            'previous_value': '${current.stockQty}',
            'new_value': '$restoredQty',
            'timestamp': now.toIso8601String(),
            'related_entity_id': current.id,
            'description':
                'Restored ${entry.value} ${current.unit} of ${current.name} from reversal of ${orig.id}',
          });
        }
      }

      if (orig.customerId != null) {
        final custRows = await txn.query(
          'customers',
          where: 'id = ?',
          whereArgs: [orig.customerId],
          limit: 1,
        );
        if (custRows.isNotEmpty) {
          final c = Customer.fromMap(custRows.first);
          var nextCredit = c.totalCreditGiven;
          var nextPaid = c.totalPaid;
          if (orig.txType == LocalTxType.creditSale ||
              orig.txType == LocalTxType.cashSale) {
            final creditPortion = MoneyMath.clampZero(
              MoneyMath.subtract(orig.totalAmount, orig.paymentAmount),
            );
            nextCredit = MoneyMath.clampZero(
              MoneyMath.subtract(nextCredit, creditPortion),
            );
            nextPaid = MoneyMath.clampZero(
              MoneyMath.subtract(nextPaid, orig.paymentAmount),
            );
          } else if (orig.txType == LocalTxType.payment) {
            nextPaid = MoneyMath.clampZero(
              MoneyMath.subtract(nextPaid, orig.paymentAmount),
            );
          }
          final nextBal = MoneyMath.clampZero(
            MoneyMath.subtract(nextCredit, nextPaid),
          );
          await txn.update(
            'customers',
            c
                .copyWith(
                  totalCreditGiven: nextCredit,
                  totalPaid: nextPaid,
                  outstandingBalance: nextBal,
                  updatedAt: now,
                )
                .toMap(),
            where: 'id = ?',
            whereArgs: [c.id],
          );
        }
      }

      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': transactionId,
        'action_type': 'transaction_reversed',
        'previous_value': '${orig.totalAmount}',
        'new_value': '0.0',
        'timestamp': now.toIso8601String(),
        'related_entity_id': orig.customerId ?? '',
        'description': 'Reversed by $reversalId: $reason',
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: reversalId,
        entityType: 'reversal',
        operationType: 'reversal',
        payload: {
          'target_transaction_id': transactionId,
          'reason': reason,
        },
        timestamp: now,
      );
    });

    return reversal;
  }

  @override
  Future<DashboardSummary> getDashboardSummary() async {
    final txs = await getAll();
    final history = await owner.history.getHistory();
    final reversedIds = <String>{
      for (final h in history)
        if (h.actionType == 'transaction_reversed' &&
            h.relatedTransactionId.isNotEmpty)
          h.relatedTransactionId,
      for (final t in txs)
        if (t.txType == LocalTxType.reversal)
          ...?(() {
            final m = RegExp(r'^Reversal of ([^:]+):').firstMatch(t.itemDetails);
            return m != null ? [m.group(1)!] : null;
          })(),
    };
    final customers = await owner.customers.getAll();
    final products = await owner.inventory.getAll();
    final now = DateTime.now();

    final salesTxs = txs.where(
      (t) =>
          !reversedIds.contains(t.id) &&
          (t.txType == LocalTxType.cashSale ||
              t.txType == LocalTxType.creditSale),
    );

    final todaysSales = salesTxs
        .where((t) {
          final local = t.timestamp.toLocal();
          return local.year == now.year &&
              local.month == now.month &&
              local.day == now.day;
        })
        .fold<double>(0.0, (sum, t) => MoneyMath.add(sum, t.totalAmount));

    final totalSales = salesTxs.fold<double>(
      0.0,
      (sum, t) => MoneyMath.add(sum, t.totalAmount),
    );

    final totalCollected = txs
        .where(
          (t) =>
              !reversedIds.contains(t.id) &&
              (t.txType == LocalTxType.payment ||
                  t.txType == LocalTxType.cashSale ||
                  t.txType == LocalTxType.creditSale),
        )
        .fold<double>(0.0, (sum, t) => MoneyMath.add(sum, t.paymentAmount));

    final totalDue = customers.fold<double>(
      0.0,
      (sum, c) => MoneyMath.add(sum, c.outstandingBalance),
    );

    return DashboardSummary(
      todaysSales: todaysSales,
      totalSales: totalSales,
      totalPaymentsCollected: totalCollected,
      totalOutstandingCredit: totalDue,
      totalProducts: products.length,
      lowStockCount: products.where((p) => p.isLowStock).length,
      totalCustomers: customers.length,
    );
  }
}

class _SqlitePaymentRepo implements PaymentRepository {
  _SqlitePaymentRepo(this.owner);
  final SqliteVyaporaDatabase owner;

  @override
  Future<List<LocalTransaction>> getPayments({String? customerId}) async {
    final db = await owner.database;
    final rows = customerId == null
        ? await db.query(
            'local_transactions',
            where: 'tx_type = ? OR payment_amount > 0',
            whereArgs: [LocalTxType.payment.value],
            orderBy: 'timestamp DESC',
          )
        : await db.query(
            'local_transactions',
            where: 'customer_id = ? AND (tx_type = ? OR payment_amount > 0)',
            whereArgs: [customerId, LocalTxType.payment.value],
            orderBy: 'timestamp DESC',
          );
    return rows.map((r) => LocalTransaction.fromMap(r)).toList();
  }

  @override
  Future<LocalTransaction> recordPayment({
    required Customer customer,
    required double amount,
    required String paymentMethod,
    String notes = '',
    String? submissionId,
  }) async {
    if (!MoneyMath.isPositive(amount)) {
      throw ArgumentError('Payment amount must be greater than zero.');
    }

    final db = await owner.database;
    if (submissionId != null && submissionId.isNotEmpty) {
      final existingSub = await db.query(
        'local_transactions',
        where: 'submission_id = ?',
        whereArgs: [submissionId],
        limit: 1,
      );
      if (existingSub.isNotEmpty) {
        return LocalTransaction.fromMap(existingSub.first);
      }
    }

    final roundedAmount = MoneyMath.round2(amount);
    final now = DateTime.now().toUtc();
    final txId = owner._uuid.v4();
    final tx = LocalTransaction(
      id: txId,
      txType: LocalTxType.payment,
      customerId: customer.id,
      customerName: customer.name,
      itemDetails: 'Payment (${paymentMethod.toUpperCase()})',
      totalAmount: roundedAmount,
      paymentAmount: roundedAmount,
      paymentMethod: paymentMethod,
      timestamp: now,
      notes: notes.trim().isEmpty ? 'Payment collected' : notes.trim(),
      syncStatus: 'local',
      submissionId: submissionId,
    );

    await db.transaction((txn) async {
      final custRows = await txn.query(
        'customers',
        where: 'id = ?',
        whereArgs: [customer.id],
        limit: 1,
      );
      if (custRows.isEmpty) {
        throw StateError('Customer ${customer.name} does not exist.');
      }
      final currentCust = Customer.fromMap(custRows.first);
      if (MoneyMath.isGreater(roundedAmount, currentCust.outstandingBalance)) {
        throw ArgumentError(
          'Payment ₹${roundedAmount.toStringAsFixed(2)} exceeds outstanding balance ₹${currentCust.outstandingBalance.toStringAsFixed(2)}.',
        );
      }

      await txn.insert(
        'local_transactions',
        tx.toMap(),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );

      final prevBal = currentCust.outstandingBalance;
      final nextBal = MoneyMath.clampZero(
        MoneyMath.subtract(prevBal, roundedAmount),
      );
      await txn.update(
        'customers',
        currentCust
            .copyWith(
              outstandingBalance: nextBal,
              totalPaid: MoneyMath.add(currentCust.totalPaid, roundedAmount),
              updatedAt: now,
              lastActivityAt: now,
            )
            .toMap(),
        where: 'id = ?',
        whereArgs: [currentCust.id],
      );

      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': txId,
        'action_type': 'payment_recorded',
        'previous_value': '$prevBal',
        'new_value': '$nextBal',
        'timestamp': now.toIso8601String(),
        'related_entity_id': currentCust.id,
        'description':
            'Payment ₹${roundedAmount.toStringAsFixed(2)} (${paymentMethod.toUpperCase()}) from ${currentCust.name}',
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: txId,
        entityType: 'payment',
        operationType: 'payment',
        payload: {
          'customer_id': currentCust.id,
          'amount': roundedAmount,
          'payment_method': paymentMethod,
          'notes': tx.notes,
        },
        timestamp: now,
      );
    });

    return tx;
  }
}

class _SqliteHistoryRepo implements HistoryRepository {
  _SqliteHistoryRepo(this.owner);
  final SqliteVyaporaDatabase owner;

  @override
  Future<List<TransactionHistoryEntry>> getHistory({
    String? relatedTransactionId,
  }) async {
    final db = await owner.database;
    final rows = relatedTransactionId == null
        ? await db.query('transaction_history', orderBy: 'timestamp DESC')
        : await db.query(
            'transaction_history',
            where: 'related_transaction_id = ?',
            whereArgs: [relatedTransactionId],
            orderBy: 'timestamp DESC',
          );
    return rows.map((r) => TransactionHistoryEntry.fromMap(r)).toList();
  }

  @override
  Future<void> append(TransactionHistoryEntry entry) async {
    final db = await owner.database;
    await db.insert(
      'transaction_history',
      entry.toMap(),
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }
}

class _SqliteSettingsRepo implements SettingsRepository {
  _SqliteSettingsRepo(this.owner);
  final SqliteVyaporaDatabase owner;

  @override
  Future<MerchantSettings> load() async {
    final db = await owner.database;
    final rows = await db.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: ['merchant_settings'],
      limit: 1,
    );
    if (rows.isEmpty) return MerchantSettings.defaults;
    return MerchantSettings.fromMap(
      jsonDecode(rows.first['value_json'] as String) as Map<String, dynamic>,
    );
  }

  @override
  Future<void> save(MerchantSettings settings) async {
    final db = await owner.database;
    final now = DateTime.now().toUtc();
    await db.transaction((txn) async {
      await txn.insert(
        'app_settings',
        {
          'key': 'merchant_settings',
          'value_json': jsonEncode(settings.toMap()),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: 'merchant_settings',
        entityType: 'merchant_settings',
        operationType: 'settings_update',
        payload: {'settings': settings.toMap()},
        timestamp: now,
      );
    });
  }
}

class _SqliteOutboxRepo implements OutboxRepository {
  _SqliteOutboxRepo(this.owner);
  final SqliteVyaporaDatabase owner;

  OutboxOperation _fromRow(Map<String, dynamic> row) {
    return OutboxOperation(
      operationId: row['operation_id'] as String,
      entityId: row['entity_id'] as String,
      entityType: row['entity_type'] as String,
      operationType: row['operation_type'] as String,
      deviceId: row['device_id'] as String,
      userId: row['user_id'] as String,
      clientTimestamp: DateTime.parse(row['client_timestamp'] as String).toUtc(),
      localSequence: (row['local_sequence'] as num).toInt(),
      payload: Map<String, dynamic>.from(
        jsonDecode(row['payload_json'] as String) as Map,
      ),
      status: OutboxStatus.fromValue(row['status'] as String),
      retryCount: (row['retry_count'] as num).toInt(),
      lastError: row['last_error'] as String?,
      serverAckAt: row['server_ack_at'] != null
          ? DateTime.parse(row['server_ack_at'] as String).toUtc()
          : null,
    );
  }

  @override
  Future<List<OutboxOperation>> getAll({OutboxStatus? status}) async {
    final db = await owner.database;
    final rows = status == null
        ? await db.query('sync_outbox', orderBy: 'local_sequence ASC')
        : await db.query(
            'sync_outbox',
            where: 'status = ?',
            whereArgs: [status.value],
            orderBy: 'local_sequence ASC',
          );
    return rows.map(_fromRow).toList();
  }

  @override
  Future<List<OutboxOperation>> getPendingAndFailed() async {
    final db = await owner.database;
    final rows = await db.query(
      'sync_outbox',
      where: 'status IN (?, ?, ?)',
      whereArgs: [
        OutboxStatus.pending.value,
        OutboxStatus.failed.value,
        OutboxStatus.syncing.value,
      ],
      orderBy: 'local_sequence ASC',
    );
    return rows.map(_fromRow).toList();
  }

  @override
  Future<void> updateStatus(
    String operationId,
    OutboxStatus status, {
    int? retryCount,
    String? lastError,
    DateTime? serverAckAt,
  }) async {
    final db = await owner.database;
    final values = <String, Object?>{
      'status': status.value,
      if (retryCount != null) 'retry_count': retryCount,
      'last_error': lastError,
      if (serverAckAt != null)
        'server_ack_at': serverAckAt.toUtc().toIso8601String(),
    };
    await db.update(
      'sync_outbox',
      values,
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
  }

  @override
  Future<DateTime?> getLastSyncedAt() async {
    final db = await owner.database;
    final rows = await db.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: ['last_outbox_synced_at'],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DateTime.tryParse(rows.first['value_json'] as String)?.toUtc();
  }

  @override
  Future<void> setLastSyncedAt(DateTime timestamp) async {
    final db = await owner.database;
    await db.insert(
      'app_settings',
      {
        'key': 'last_outbox_synced_at',
        'value_json': timestamp.toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}

class _SqliteConflictRepo implements ConflictRepository {
  _SqliteConflictRepo(this.owner);
  final SqliteVyaporaDatabase owner;

  @override
  Future<List<EntityConflictRecord>> getUnresolved() async {
    final db = await owner.database;
    final rows = await db.query(
      'entity_conflicts',
      where: 'resolution_status = ?',
      whereArgs: ['unresolved'],
      orderBy: 'created_at DESC',
    );
    return rows
        .map(
          (r) => EntityConflictRecord(
            id: r['id'] as String,
            merchantId: r['merchant_id'] as String,
            entityId: r['entity_id'] as String,
            entityType: r['entity_type'] as String,
            conflictingField: r['conflicting_field'] as String,
            localVersion: (r['local_version'] as num).toInt(),
            serverVersion: (r['server_version'] as num).toInt(),
            deviceId: r['device_id'] as String,
            localPayload: Map<String, dynamic>.from(
              jsonDecode(r['local_payload_json'] as String) as Map,
            ),
            serverPayload: Map<String, dynamic>.from(
              jsonDecode(r['server_payload_json'] as String) as Map,
            ),
            resolutionStatus: r['resolution_status'] as String,
            resolutionDetails: (r['resolution_details'] as String?) ?? '',
            createdAt: DateTime.parse(r['created_at'] as String).toUtc(),
            resolvedAt: r['resolved_at'] != null
                ? DateTime.parse(r['resolved_at'] as String).toUtc()
                : null,
          ),
        )
        .toList();
  }

  @override
  Future<void> save(EntityConflictRecord conflict) async {
    final db = await owner.database;
    await db.insert(
      'entity_conflicts',
      {
        'id': conflict.id,
        'merchant_id': conflict.merchantId,
        'entity_id': conflict.entityId,
        'entity_type': conflict.entityType,
        'conflicting_field': conflict.conflictingField,
        'local_version': conflict.localVersion,
        'server_version': conflict.serverVersion,
        'device_id': conflict.deviceId,
        'local_payload_json': jsonEncode(conflict.localPayload),
        'server_payload_json': jsonEncode(conflict.serverPayload),
        'resolution_status': conflict.resolutionStatus,
        'resolution_details': conflict.resolutionDetails,
        'created_at': conflict.createdAt.toUtc().toIso8601String(),
        'resolved_at': conflict.resolvedAt?.toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> markResolved(String conflictId, String details) async {
    final db = await owner.database;
    await db.update(
      'entity_conflicts',
      {
        'resolution_status': 'resolved',
        'resolution_details': details,
        'resolved_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [conflictId],
    );
  }
}

class _SqliteSupplierRepo implements SupplierRepository {
  _SqliteSupplierRepo(this.owner);
  final SqliteVyaporaDatabase owner;

  @override
  Future<List<Supplier>> getAll({String query = ''}) async {
    final db = await owner.database;
    final q = query.trim().toLowerCase();
    final rows = q.isEmpty
        ? await db.query('suppliers', orderBy: 'updated_at DESC')
        : await db.query(
            'suppliers',
            where: 'LOWER(name) LIKE ? OR LOWER(phone) LIKE ?',
            whereArgs: ['%$q%', '%$q%'],
            orderBy: 'updated_at DESC',
          );
    return rows.map(Supplier.fromMap).toList();
  }

  @override
  Future<Supplier?> getById(String id) async {
    final db = await owner.database;
    final rows = await db.query('suppliers', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return Supplier.fromMap(rows.first);
  }

  @override
  Future<Supplier> add({
    required String name,
    required String phone,
    String address = '',
    double openingPayable = 0.0,
    String notes = '',
  }) async {
    if (name.trim().isEmpty) throw ArgumentError('Supplier name is required.');
    if (phone.trim().length < 7) throw ArgumentError('Enter a valid phone number.');
    if (openingPayable < 0) throw ArgumentError('Opening payable cannot be negative.');

    final now = DateTime.now().toUtc();
    final supplier = Supplier(
      id: owner._uuid.v4(),
      name: name.trim(),
      phone: phone.trim(),
      address: address.trim(),
      totalPurchases: openingPayable,
      totalPaid: 0.0,
      payableBalance: openingPayable,
      notes: notes.trim(),
      createdAt: now,
      updatedAt: now,
    );

    final db = await owner.database;
    await db.transaction((txn) async {
      await txn.insert('suppliers', supplier.toMap());
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': supplier.id,
        'action_type': 'supplier_created',
        'previous_value': '',
        'new_value': supplier.name,
        'timestamp': now.toIso8601String(),
        'related_entity_id': supplier.id,
        'description': 'Supplier added: ${supplier.name}',
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: supplier.id,
        entityType: 'supplier',
        operationType: 'supplier_create',
        payload: {
          'name': supplier.name,
          'phone': supplier.phone,
          'address': supplier.address,
          'opening_payable': openingPayable,
          'notes': supplier.notes,
        },
        timestamp: now,
      );
    });
    return supplier;
  }

  @override
  Future<Supplier> update(Supplier supplier) async {
    final existing = await getById(supplier.id);
    if (existing == null) throw StateError('Supplier not found.');
    final now = DateTime.now().toUtc();
    final updated = supplier.copyWith(
      version: existing.version + 1,
      updatedAt: now,
    );
    final db = await owner.database;
    await db.transaction((txn) async {
      await txn.update('suppliers', updated.toMap(), where: 'id = ?', whereArgs: [updated.id]);
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: updated.id,
        entityType: 'supplier',
        operationType: 'supplier_update',
        payload: {
          'name': updated.name,
          'phone': updated.phone,
          'address': updated.address,
          'notes': updated.notes,
          'base_version': existing.version,
        },
        timestamp: now,
      );
    });
    return updated;
  }

  @override
  Future<void> delete(String id) async {
    final db = await owner.database;
    final existing = await getById(id);
    if (existing == null) return;
    final now = DateTime.now().toUtc();
    await db.transaction((txn) async {
      await txn.delete('suppliers', where: 'id = ?', whereArgs: [id]);
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': id,
        'action_type': 'supplier_deleted',
        'previous_value': existing.name,
        'new_value': '',
        'timestamp': now.toIso8601String(),
        'related_entity_id': id,
        'description': 'Supplier deleted: ${existing.name}',
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: id,
        entityType: 'supplier',
        operationType: 'supplier_delete',
        payload: {'base_version': existing.version},
        timestamp: now,
      );
    });
  }

  @override
  Future<SupplierTransaction> recordPurchase({
    required String supplierId,
    required double amount,
    required String paymentMethod,
    String notes = '',
  }) async {
    if (!MoneyMath.isPositive(amount)) throw ArgumentError('Purchase amount must be > 0.');
    final rounded = MoneyMath.round2(amount);
    final now = DateTime.now().toUtc();
    final db = await owner.database;
    late final SupplierTransaction stx;

    await db.transaction((txn) async {
      final rows = await txn.query('suppliers', where: 'id = ?', whereArgs: [supplierId], limit: 1);
      if (rows.isEmpty) throw StateError('Supplier not found.');
      final s = Supplier.fromMap(rows.first);
      final paidNow = paymentMethod == 'credit' ? 0.0 : rounded;
      final payableAdd = MoneyMath.subtract(rounded, paidNow);
      final updated = s.copyWith(
        totalPurchases: MoneyMath.add(s.totalPurchases, rounded),
        totalPaid: MoneyMath.add(s.totalPaid, paidNow),
        payableBalance: MoneyMath.add(s.payableBalance, payableAdd),
        updatedAt: now,
      );
      await txn.update('suppliers', updated.toMap(), where: 'id = ?', whereArgs: [s.id]);
      stx = SupplierTransaction(
        id: owner._uuid.v4(),
        supplierId: s.id,
        supplierName: s.name,
        txType: 'purchase',
        amount: rounded,
        paymentMethod: paymentMethod,
        notes: notes.trim(),
        timestamp: now,
      );
      await txn.insert('supplier_transactions', stx.toMap());
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': stx.id,
        'action_type': 'supplier_purchase',
        'previous_value': '${s.payableBalance}',
        'new_value': '${updated.payableBalance}',
        'timestamp': now.toIso8601String(),
        'related_entity_id': s.id,
        'description': 'Supplier purchase ₹${rounded.toStringAsFixed(2)} from ${s.name}',
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: stx.id,
        entityType: 'supplier_transaction',
        operationType: 'supplier_purchase',
        payload: {
          'supplier_id': s.id,
          'amount': rounded,
          'payment_method': paymentMethod,
          'notes': stx.notes,
        },
        timestamp: now,
      );
    });
    return stx;
  }

  @override
  Future<SupplierTransaction> recordPayment({
    required String supplierId,
    required double amount,
    required String paymentMethod,
    String notes = '',
  }) async {
    if (!MoneyMath.isPositive(amount)) throw ArgumentError('Payment amount must be > 0.');
    final rounded = MoneyMath.round2(amount);
    final now = DateTime.now().toUtc();
    final db = await owner.database;
    late final SupplierTransaction stx;

    await db.transaction((txn) async {
      final rows = await txn.query('suppliers', where: 'id = ?', whereArgs: [supplierId], limit: 1);
      if (rows.isEmpty) throw StateError('Supplier not found.');
      final s = Supplier.fromMap(rows.first);
      if (MoneyMath.isGreater(rounded, s.payableBalance)) {
        throw ArgumentError('Payment exceeds supplier payable balance ₹${s.payableBalance.toStringAsFixed(2)}.');
      }
      final updated = s.copyWith(
        totalPaid: MoneyMath.add(s.totalPaid, rounded),
        payableBalance: MoneyMath.clampZero(MoneyMath.subtract(s.payableBalance, rounded)),
        updatedAt: now,
      );
      await txn.update('suppliers', updated.toMap(), where: 'id = ?', whereArgs: [s.id]);
      stx = SupplierTransaction(
        id: owner._uuid.v4(),
        supplierId: s.id,
        supplierName: s.name,
        txType: 'payment',
        amount: rounded,
        paymentMethod: paymentMethod,
        notes: notes.trim(),
        timestamp: now,
      );
      await txn.insert('supplier_transactions', stx.toMap());
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': stx.id,
        'action_type': 'supplier_payment',
        'previous_value': '${s.payableBalance}',
        'new_value': '${updated.payableBalance}',
        'timestamp': now.toIso8601String(),
        'related_entity_id': s.id,
        'description': 'Paid ₹${rounded.toStringAsFixed(2)} to supplier ${s.name}',
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: stx.id,
        entityType: 'supplier_transaction',
        operationType: 'supplier_payment',
        payload: {
          'supplier_id': s.id,
          'amount': rounded,
          'payment_method': paymentMethod,
          'notes': stx.notes,
        },
        timestamp: now,
      );
    });
    return stx;
  }

  @override
  Future<List<SupplierTransaction>> getTransactions({String? supplierId}) async {
    final db = await owner.database;
    final rows = supplierId == null
        ? await db.query('supplier_transactions', orderBy: 'timestamp DESC')
        : await db.query(
            'supplier_transactions',
            where: 'supplier_id = ?',
            whereArgs: [supplierId],
            orderBy: 'timestamp DESC',
          );
    return rows.map(SupplierTransaction.fromMap).toList();
  }
}

class _SqliteTeamRepo implements TeamRepository {
  _SqliteTeamRepo(this.owner);
  final SqliteVyaporaDatabase owner;

  @override
  Future<List<TeamMember>> getMembers() async {
    final db = await owner.database;
    final rows = await db.query('team_members', orderBy: 'created_at ASC');
    return rows.map(TeamMember.fromMap).toList();
  }

  @override
  Future<TeamMember> inviteMember({
    required String name,
    required String phone,
    required String role,
    required String relationship,
    required String deviceName,
    required bool canManageFinance,
    required bool canManageSettings,
  }) async {
    if (name.trim().isEmpty) throw ArgumentError('Member name is required.');
    if (phone.trim().length < 7) throw ArgumentError('Valid phone number required.');
    final now = DateTime.now().toUtc();
    final member = TeamMember(
      id: owner._uuid.v4(),
      name: name.trim(),
      phone: phone.trim(),
      role: role,
      relationship: relationship,
      status: 'active',
      deviceName: deviceName.trim().isEmpty ? 'Authorized Device' : deviceName.trim(),
      canManageFinance: canManageFinance,
      canManageSettings: canManageSettings,
      lastSyncAt: now,
      createdAt: now,
    );
    final db = await owner.database;
    await db.transaction((txn) async {
      await txn.insert('team_members', member.toMap());
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': member.id,
        'action_type': 'team_member_invited',
        'previous_value': '',
        'new_value': '${member.name} (${member.role})',
        'timestamp': now.toIso8601String(),
        'related_entity_id': member.id,
        'description': 'Invited ${member.name} as ${member.role} on ${member.deviceName}',
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: member.id,
        entityType: 'team_member',
        operationType: 'team_create',
        payload: {
          'name': member.name,
          'phone': member.phone,
          'role': member.role,
          'relationship': member.relationship,
          'status': member.status,
          'device_name': member.deviceName,
          'can_manage_finance': member.canManageFinance,
          'can_manage_settings': member.canManageSettings,
          'last_sync_at': member.lastSyncAt.toUtc().toIso8601String(),
        },
        timestamp: now,
      );
    });
    return member;
  }

  @override
  Future<TeamMember> updatePermissions({
    required String memberId,
    required String role,
    required bool canManageFinance,
    required bool canManageSettings,
  }) async {
    final db = await owner.database;
    final rows = await db.query('team_members', where: 'id = ?', whereArgs: [memberId], limit: 1);
    if (rows.isEmpty) throw StateError('Team member not found.');
    final existing = TeamMember.fromMap(rows.first);
    final updated = existing.copyWith(
      role: role,
      canManageFinance: canManageFinance,
      canManageSettings: canManageSettings,
    );
    final now = DateTime.now().toUtc();
    await db.transaction((txn) async {
      await txn.update('team_members', updated.toMap(), where: 'id = ?', whereArgs: [memberId]);
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: memberId,
        entityType: 'team_member',
        operationType: 'team_update',
        payload: {
          'role': updated.role,
          'status': updated.status,
          'can_manage_finance': updated.canManageFinance,
          'can_manage_settings': updated.canManageSettings,
        },
        timestamp: now,
      );
    });
    return updated;
  }

  @override
  Future<void> revokeAccess(String memberId) async {
    final db = await owner.database;
    final rows = await db.query('team_members', where: 'id = ?', whereArgs: [memberId], limit: 1);
    if (rows.isEmpty) return;
    final existing = TeamMember.fromMap(rows.first);
    final now = DateTime.now().toUtc();
    await db.transaction((txn) async {
      await txn.update(
        'team_members',
        {'status': 'revoked'},
        where: 'id = ?',
        whereArgs: [memberId],
      );
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': memberId,
        'action_type': 'team_access_revoked',
        'previous_value': 'active',
        'new_value': 'revoked',
        'timestamp': now.toIso8601String(),
        'related_entity_id': memberId,
        'description': 'Revoked access for ${existing.name} (${existing.deviceName})',
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: memberId,
        entityType: 'team_member',
        operationType: 'team_update',
        payload: {
          'role': existing.role,
          'status': 'revoked',
          'can_manage_finance': existing.canManageFinance,
          'can_manage_settings': existing.canManageSettings,
        },
        timestamp: now,
      );
    });
  }

  @override
  Future<void> deleteMember(String memberId) async {
    final db = await owner.database;
    final rows = await db.query('team_members', where: 'id = ?', whereArgs: [memberId], limit: 1);
    if (rows.isEmpty) return;
    final existing = TeamMember.fromMap(rows.first);
    final now = DateTime.now().toUtc();
    await db.transaction((txn) async {
      await txn.delete('team_members', where: 'id = ?', whereArgs: [memberId]);
      await txn.insert('transaction_history', {
        'id': owner._uuid.v4(),
        'related_transaction_id': memberId,
        'action_type': 'team_member_deleted',
        'previous_value': existing.name,
        'new_value': '',
        'timestamp': now.toIso8601String(),
        'related_entity_id': memberId,
        'description': 'Removed team member ${existing.name}',
      });
      await owner._enqueueOutboxInTxn(
        txn,
        entityId: memberId,
        entityType: 'team_member',
        operationType: 'team_delete',
        payload: const {},
        timestamp: now,
      );
    });
  }
}

