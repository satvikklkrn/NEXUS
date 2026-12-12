import 'dart:convert';

import 'package:idb_shim/idb_browser.dart';
import 'package:uuid/uuid.dart';

import '../../core/money_math.dart';
import '../../domain/models/phase2_models.dart';
import '../../domain/models/sync_models.dart';
import '../../domain/repositories/merchant_repositories.dart';

class IndexedDbVyaporaDatabase implements VyaporaDatabase {
  IndexedDbVyaporaDatabase({
    this.dbName = 'vyapora_phase3_idb',
    this.deviceId = 'web-browser',
    this.accountId = '11111111-1111-1111-1111-111111111111',
    IdbFactory? idbFactory,
    Uuid? uuid,
  })  : _customFactory = idbFactory,
        _uuid = uuid ?? const Uuid();

  static const _dbVersion = 4;
  static const _customersStore = 'customers';
  static const _inventoryStore = 'inventory';
  static const _txStore = 'local_transactions';
  static const _historyStore = 'transaction_history';
  static const _settingsStore = 'app_settings';
  static const _outboxStore = 'sync_outbox';
  static const _conflictsStore = 'entity_conflicts';
  static const _suppliersStore = 'suppliers';
  static const _supplierTxStore = 'supplier_transactions';
  static const _teamStore = 'team_members';

  final String dbName;
  final String deviceId;
  final String accountId;
  final IdbFactory? _customFactory;
  final Uuid _uuid;

  Database? _db;

  late final _customers = _IdbCustomerRepo(this);
  late final _inventory = _IdbInventoryRepo(this);
  late final _transactions = _IdbTransactionRepo(this);
  late final _payments = _IdbPaymentRepo(this);
  late final _history = _IdbHistoryRepo(this);
  late final _settings = _IdbSettingsRepo(this);
  late final _outbox = _IdbOutboxRepo(this);
  late final _conflicts = _IdbConflictRepo(this);
  late final _suppliers = _IdbSupplierRepo(this);
  late final _team = _IdbTeamRepo(this);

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
    if (_db != null) return _db!;
    await init();
    return _db!;
  }

  @override
  Future<void> init() async {
    if (_db != null) return;
    final factory = _customFactory ?? getIdbFactory();
    if (factory == null) {
      throw UnsupportedError('IndexedDB is not supported in this browser.');
    }
    _db = await factory.open(
      dbName,
      version: _dbVersion,
      onUpgradeNeeded: (VersionChangeEvent event) {
        final db = event.database;
        if (!db.objectStoreNames.contains(_customersStore)) {
          db.createObjectStore(_customersStore, keyPath: 'id');
        }
        if (!db.objectStoreNames.contains(_inventoryStore)) {
          db.createObjectStore(_inventoryStore, keyPath: 'id');
        }
        if (!db.objectStoreNames.contains(_txStore)) {
          db.createObjectStore(_txStore, keyPath: 'id');
        }
        if (!db.objectStoreNames.contains(_historyStore)) {
          db.createObjectStore(_historyStore, keyPath: 'id');
        }
        if (!db.objectStoreNames.contains(_settingsStore)) {
          db.createObjectStore(_settingsStore, keyPath: 'key');
        }
        if (!db.objectStoreNames.contains(_outboxStore)) {
          db.createObjectStore(_outboxStore, keyPath: 'operation_id');
        }
        if (!db.objectStoreNames.contains(_conflictsStore)) {
          db.createObjectStore(_conflictsStore, keyPath: 'id');
        }
        if (!db.objectStoreNames.contains(_suppliersStore)) {
          db.createObjectStore(_suppliersStore, keyPath: 'id');
        }
        if (!db.objectStoreNames.contains(_supplierTxStore)) {
          db.createObjectStore(_supplierTxStore, keyPath: 'id');
        }
        if (!db.objectStoreNames.contains(_teamStore)) {
          db.createObjectStore(_teamStore, keyPath: 'id');
        }
      },
    );
  }

  Future<void> _enqueueOutboxInTxn(
    Transaction txn, {
    required String entityId,
    required String entityType,
    required String operationType,
    required Map<String, dynamic> payload,
    required DateTime timestamp,
  }) async {
    final store = txn.objectStore(_outboxStore);
    final all = await store.getAll();
    var maxSeq = 0;
    for (final raw in all) {
      final seq = ((raw as Map)['local_sequence'] as num?)?.toInt() ?? 0;
      if (seq > maxSeq) maxSeq = seq;
    }
    final op = OutboxOperation(
      operationId: _uuid.v4(),
      entityId: entityId,
      entityType: entityType,
      operationType: operationType,
      deviceId: deviceId,
      userId: accountId,
      clientTimestamp: timestamp,
      localSequence: maxSeq + 1,
      payload: payload,
    );
    await store.put(op.toMap());
  }

  @override
  Future<void> close() async {
    _db?.close();
    _db = null;
  }
}

class _IdbCustomerRepo implements CustomerRepository {
  _IdbCustomerRepo(this.owner);
  final IndexedDbVyaporaDatabase owner;

  @override
  Future<List<Customer>> getAll({String query = ''}) async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._customersStore,
      idbModeReadOnly,
    );
    final raw = await txn
        .objectStore(IndexedDbVyaporaDatabase._customersStore)
        .getAll();
    await txn.completed;

    final q = query.trim().toLowerCase();
    return raw
        .map((e) => Customer.fromMap(Map<String, dynamic>.from(e as Map)))
        .where((c) {
          if (q.isEmpty) return true;
          return c.name.toLowerCase().contains(q) ||
              c.phone.toLowerCase().contains(q);
        })
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  @override
  Future<Customer?> getById(String id) async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._customersStore,
      idbModeReadOnly,
    );
    final raw = await txn
        .objectStore(IndexedDbVyaporaDatabase._customersStore)
        .getObject(id);
    await txn.completed;
    if (raw == null) return null;
    return Customer.fromMap(Map<String, dynamic>.from(raw as Map));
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

    final existing = await getAll();
    if (existing.any((c) => c.phone == cleanPhone)) {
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

    final db = await owner.database;
    final txn = db.transaction(
      [
        IndexedDbVyaporaDatabase._customersStore,
        IndexedDbVyaporaDatabase._historyStore,
        IndexedDbVyaporaDatabase._outboxStore,
      ],
      idbModeReadWrite,
    );
    await txn
        .objectStore(IndexedDbVyaporaDatabase._customersStore)
        .put(customer.toMap());
    await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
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
    await txn.completed;

    return customer;
  }

  @override
  Future<Customer> update(Customer customer) async {
    if (customer.name.trim().isEmpty) {
      throw ArgumentError('Customer name cannot be empty.');
    }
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

    final db = await owner.database;
    final txn = db.transaction(
      [
        IndexedDbVyaporaDatabase._customersStore,
        IndexedDbVyaporaDatabase._historyStore,
        IndexedDbVyaporaDatabase._outboxStore,
      ],
      idbModeReadWrite,
    );
    await txn
        .objectStore(IndexedDbVyaporaDatabase._customersStore)
        .put(updated.toMap());
    await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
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
    await txn.completed;

    return updated;
  }

  @override
  Future<void> delete(String id) async {
    final existing = await getById(id);
    if (existing == null) return;
    final now = DateTime.now().toUtc();

    final db = await owner.database;
    final txn = db.transaction(
      [
        IndexedDbVyaporaDatabase._customersStore,
        IndexedDbVyaporaDatabase._historyStore,
      ],
      idbModeReadWrite,
    );
    await txn
        .objectStore(IndexedDbVyaporaDatabase._customersStore)
        .delete(id);
    await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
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
    await txn.completed;
  }
}

class _IdbInventoryRepo implements InventoryRepository {
  _IdbInventoryRepo(this.owner);
  final IndexedDbVyaporaDatabase owner;

  @override
  Future<List<Product>> getAll({
    String query = '',
    bool lowStockOnly = false,
  }) async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._inventoryStore,
      idbModeReadOnly,
    );
    final raw = await txn
        .objectStore(IndexedDbVyaporaDatabase._inventoryStore)
        .getAll();
    await txn.completed;

    final q = query.trim().toLowerCase();
    return raw
        .map((e) => Product.fromMap(Map<String, dynamic>.from(e as Map)))
        .where((p) {
          if (lowStockOnly && !p.isLowStock) return false;
          if (q.isEmpty) return true;
          return p.name.toLowerCase().contains(q) ||
              p.sku.toLowerCase().contains(q) ||
              p.category.toLowerCase().contains(q);
        })
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  @override
  Future<Product?> getById(String id) async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._inventoryStore,
      idbModeReadOnly,
    );
    final raw = await txn
        .objectStore(IndexedDbVyaporaDatabase._inventoryStore)
        .getObject(id);
    await txn.completed;
    if (raw == null) return null;
    return Product.fromMap(Map<String, dynamic>.from(raw as Map));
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

    final now = DateTime.now().toUtc();
    final id = owner._uuid.v4();
    final resolvedSku = sku.trim().isEmpty
        ? 'SKU-${id.substring(0, 6).toUpperCase()}'
        : sku.trim();

    final existing = await getAll();
    if (existing.any((p) => p.sku.toLowerCase() == resolvedSku.toLowerCase())) {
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

    final db = await owner.database;
    final txn = db.transaction(
      [
        IndexedDbVyaporaDatabase._inventoryStore,
        IndexedDbVyaporaDatabase._txStore,
        IndexedDbVyaporaDatabase._historyStore,
        IndexedDbVyaporaDatabase._outboxStore,
      ],
      idbModeReadWrite,
    );
    await txn
        .objectStore(IndexedDbVyaporaDatabase._inventoryStore)
        .put(product.toMap());
    final txId = owner._uuid.v4();
    await txn.objectStore(IndexedDbVyaporaDatabase._txStore).put({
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
    await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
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
    await txn.completed;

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

    final db = await owner.database;
    final txn = db.transaction(
      [
        IndexedDbVyaporaDatabase._inventoryStore,
        IndexedDbVyaporaDatabase._historyStore,
        IndexedDbVyaporaDatabase._outboxStore,
      ],
      idbModeReadWrite,
    );
    await txn
        .objectStore(IndexedDbVyaporaDatabase._inventoryStore)
        .put(updated.toMap());
    await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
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
    await txn.completed;

    return updated;
  }

  @override
  Future<void> delete(String id) async {
    final existing = await getById(id);
    if (existing == null) return;
    final now = DateTime.now().toUtc();

    final db = await owner.database;
    final txn = db.transaction(
      [
        IndexedDbVyaporaDatabase._inventoryStore,
        IndexedDbVyaporaDatabase._historyStore,
      ],
      idbModeReadWrite,
    );
    await txn
        .objectStore(IndexedDbVyaporaDatabase._inventoryStore)
        .delete(id);
    await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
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
    await txn.completed;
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

    final db = await owner.database;
    final txn = db.transaction(
      [
        IndexedDbVyaporaDatabase._inventoryStore,
        IndexedDbVyaporaDatabase._txStore,
        IndexedDbVyaporaDatabase._historyStore,
        IndexedDbVyaporaDatabase._outboxStore,
      ],
      idbModeReadWrite,
    );
    await txn
        .objectStore(IndexedDbVyaporaDatabase._inventoryStore)
        .put(updated.toMap());
    final txId = owner._uuid.v4();
    await txn.objectStore(IndexedDbVyaporaDatabase._txStore).put({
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
    await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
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
    await txn.completed;

    return updated;
  }
}

class _IdbTransactionRepo implements TransactionRepository {
  _IdbTransactionRepo(this.owner);
  final IndexedDbVyaporaDatabase owner;

  @override
  Future<List<LocalTransaction>> getAll({LocalTxType? filterType}) async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._txStore,
      idbModeReadOnly,
    );
    final raw = await txn
        .objectStore(IndexedDbVyaporaDatabase._txStore)
        .getAll();
    await txn.completed;

    return raw
        .map(
          (e) => LocalTransaction.fromMap(Map<String, dynamic>.from(e as Map)),
        )
        .where((t) => filterType == null || t.txType == filterType)
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  }

  @override
  Future<LocalTransaction?> getById(String id) async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._txStore,
      idbModeReadOnly,
    );
    final raw = await txn
        .objectStore(IndexedDbVyaporaDatabase._txStore)
        .getObject(id);
    await txn.completed;
    if (raw == null) return null;
    return LocalTransaction.fromMap(Map<String, dynamic>.from(raw as Map));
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

    if (submissionId != null && submissionId.isNotEmpty) {
      final all = await getAll();
      final dup = all.where((t) => t.submissionId == submissionId).firstOrNull;
      if (dup != null) return dup;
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

    final db = await owner.database;
    final txn = db.transaction(
      [
        IndexedDbVyaporaDatabase._txStore,
        IndexedDbVyaporaDatabase._inventoryStore,
        IndexedDbVyaporaDatabase._customersStore,
        IndexedDbVyaporaDatabase._historyStore,
        IndexedDbVyaporaDatabase._outboxStore,
      ],
      idbModeReadWrite,
    );

    final invStore = txn.objectStore(IndexedDbVyaporaDatabase._inventoryStore);
    final custStore = txn.objectStore(IndexedDbVyaporaDatabase._customersStore);
    final histStore = txn.objectStore(IndexedDbVyaporaDatabase._historyStore);

    // Pre-validate customer & all stock before writing anything
    final rawCust = await custStore.getObject(customer.id);
    if (rawCust == null) {
      txn.abort();
      throw StateError('Customer ${customer.name} does not exist.');
    }
    final currentCust =
        Customer.fromMap(Map<String, dynamic>.from(rawCust as Map));

    final stockUpdates = <(Product, int)>[];
    for (final item in items) {
      final rawProd = await invStore.getObject(item.product.id);
      if (rawProd == null) {
        txn.abort();
        throw StateError('Product ${item.product.name} does not exist.');
      }
      final current = Product.fromMap(Map<String, dynamic>.from(rawProd as Map));
      if (current.stockQty < item.quantity) {
        txn.abort();
        throw StateError(
          'Insufficient stock for ${current.name}: requested ${item.quantity}, available ${current.stockQty}.',
        );
      }
      stockUpdates.add((current, current.stockQty - item.quantity));
    }

    await txn.objectStore(IndexedDbVyaporaDatabase._txStore).put(tx.toMap());

    for (final entry in stockUpdates) {
      final current = entry.$1;
      final nextQty = entry.$2;
      await invStore.put(
        current.copyWith(stockQty: nextQty, updatedAt: now).toMap(),
      );
      await histStore.put({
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

    final nextBalance = MoneyMath.add(currentCust.outstandingBalance, creditDue);
    await custStore.put(
      currentCust
          .copyWith(
            outstandingBalance: nextBalance,
            totalCreditGiven:
                MoneyMath.add(currentCust.totalCreditGiven, creditDue),
            totalPaid: MoneyMath.add(currentCust.totalPaid, effectivePaid),
            updatedAt: now,
            lastActivityAt: now,
          )
          .toMap(),
    );

    await histStore.put({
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
          '${txType.label} â‚¹${total.toStringAsFixed(2)} for ${currentCust.name}',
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

    await txn.completed;
    return tx;
  }

  @override
  Future<LocalTransaction> reverseTransaction({
    required String transactionId,
    required String reason,
  }) async {
    final orig = await getById(transactionId);
    if (orig == null) {
      throw StateError('Transaction $transactionId not found.');
    }
    if (orig.txType == LocalTxType.reversal) {
      throw StateError('Cannot reverse a reversal transaction.');
    }
    final existingHistory =
        await owner.history.getHistory(relatedTransactionId: transactionId);
    if (existingHistory.any((h) => h.actionType == 'transaction_reversed')) {
      throw StateError('Transaction $transactionId has already been reversed.');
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

    final db = await owner.database;
    final txn = db.transaction(
      [
        IndexedDbVyaporaDatabase._txStore,
        IndexedDbVyaporaDatabase._customersStore,
        IndexedDbVyaporaDatabase._historyStore,
        IndexedDbVyaporaDatabase._outboxStore,
      ],
      idbModeReadWrite,
    );

    await txn.objectStore(IndexedDbVyaporaDatabase._txStore).put(reversal.toMap());

    if (orig.customerId != null) {
      final custStore = txn.objectStore(IndexedDbVyaporaDatabase._customersStore);
      final rawCust = await custStore.getObject(orig.customerId!);
      if (rawCust != null) {
        final c = Customer.fromMap(Map<String, dynamic>.from(rawCust as Map));
        var nextCredit = c.totalCreditGiven;
        var nextPaid = c.totalPaid;
        if (orig.txType == LocalTxType.creditSale) {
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
        await custStore.put(
          c
              .copyWith(
                totalCreditGiven: nextCredit,
                totalPaid: nextPaid,
                outstandingBalance: nextBal,
                updatedAt: now,
              )
              .toMap(),
        );
      }
    }

    await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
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

    await txn.completed;
    return reversal;
  }

  @override
  Future<DashboardSummary> getDashboardSummary() async {
    final txs = await getAll();
    final customers = await owner.customers.getAll();
    final products = await owner.inventory.getAll();
    final now = DateTime.now();

    final salesTxs = txs.where(
      (t) =>
          t.txType == LocalTxType.cashSale || t.txType == LocalTxType.creditSale,
    );

    final todaysSales = salesTxs
        .where((t) {
          final local = t.timestamp.toLocal();
          return local.year == now.year &&
              local.month == now.month &&
              local.day == now.day;
        })
        .fold<double>(0.0, (sum, t) => sum + t.totalAmount);

    final totalSales =
        salesTxs.fold<double>(0.0, (sum, t) => sum + t.totalAmount);

    final totalCollected = txs
        .where(
          (t) =>
              t.txType == LocalTxType.payment ||
              t.txType == LocalTxType.cashSale ||
              t.txType == LocalTxType.creditSale,
        )
        .fold<double>(0.0, (sum, t) => sum + t.paymentAmount);

    final totalDue = customers.fold<double>(
      0.0,
      (sum, c) => sum + c.outstandingBalance,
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

class _IdbPaymentRepo implements PaymentRepository {
  _IdbPaymentRepo(this.owner);
  final IndexedDbVyaporaDatabase owner;

  @override
  Future<List<LocalTransaction>> getPayments({String? customerId}) async {
    final all = await owner.transactions.getAll();
    return all.where((t) {
      if (customerId != null && t.customerId != customerId) return false;
      return t.txType == LocalTxType.payment || t.paymentAmount > 0;
    }).toList();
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
    if (submissionId != null && submissionId.isNotEmpty) {
      final all = await owner.transactions.getAll();
      final dup = all.where((t) => t.submissionId == submissionId).firstOrNull;
      if (dup != null) return dup;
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

    final db = await owner.database;
    final txn = db.transaction(
      [
        IndexedDbVyaporaDatabase._txStore,
        IndexedDbVyaporaDatabase._customersStore,
        IndexedDbVyaporaDatabase._historyStore,
        IndexedDbVyaporaDatabase._outboxStore,
      ],
      idbModeReadWrite,
    );

    final custStore = txn.objectStore(IndexedDbVyaporaDatabase._customersStore);
    final rawCust = await custStore.getObject(customer.id);
    if (rawCust == null) {
      txn.abort();
      throw StateError('Customer ${customer.name} does not exist.');
    }
    final currentCust =
        Customer.fromMap(Map<String, dynamic>.from(rawCust as Map));
    if (MoneyMath.isGreater(roundedAmount, currentCust.outstandingBalance)) {
      txn.abort();
      throw ArgumentError(
        'Payment â‚¹${roundedAmount.toStringAsFixed(2)} exceeds outstanding balance â‚¹${currentCust.outstandingBalance.toStringAsFixed(2)}.',
      );
    }

    await txn.objectStore(IndexedDbVyaporaDatabase._txStore).put(tx.toMap());

    final prevBal = currentCust.outstandingBalance;
    final nextBal = MoneyMath.clampZero(
      MoneyMath.subtract(prevBal, roundedAmount),
    );
    await custStore.put(
      currentCust
          .copyWith(
            outstandingBalance: nextBal,
            totalPaid: MoneyMath.add(currentCust.totalPaid, roundedAmount),
            updatedAt: now,
            lastActivityAt: now,
          )
          .toMap(),
    );

    await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
      'id': owner._uuid.v4(),
      'related_transaction_id': txId,
      'action_type': 'payment_recorded',
      'previous_value': '$prevBal',
      'new_value': '$nextBal',
      'timestamp': now.toIso8601String(),
      'related_entity_id': currentCust.id,
      'description':
          'Payment â‚¹${roundedAmount.toStringAsFixed(2)} (${paymentMethod.toUpperCase()}) from ${currentCust.name}',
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

    await txn.completed;
    return tx;
  }
}

class _IdbHistoryRepo implements HistoryRepository {
  _IdbHistoryRepo(this.owner);
  final IndexedDbVyaporaDatabase owner;

  @override
  Future<List<TransactionHistoryEntry>> getHistory({
    String? relatedTransactionId,
  }) async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._historyStore,
      idbModeReadOnly,
    );
    final raw = await txn
        .objectStore(IndexedDbVyaporaDatabase._historyStore)
        .getAll();
    await txn.completed;

    return raw
        .map(
          (e) => TransactionHistoryEntry.fromMap(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .where(
          (h) =>
              relatedTransactionId == null ||
              h.relatedTransactionId == relatedTransactionId,
        )
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  }

  @override
  Future<void> append(TransactionHistoryEntry entry) async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._historyStore,
      idbModeReadWrite,
    );
    await txn
        .objectStore(IndexedDbVyaporaDatabase._historyStore)
        .put(entry.toMap());
    await txn.completed;
  }
}

class _IdbSettingsRepo implements SettingsRepository {
  _IdbSettingsRepo(this.owner);
  final IndexedDbVyaporaDatabase owner;

  @override
  Future<MerchantSettings> load() async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._settingsStore,
      idbModeReadOnly,
    );
    final raw = await txn
        .objectStore(IndexedDbVyaporaDatabase._settingsStore)
        .getObject('merchant_settings');
    await txn.completed;
    if (raw == null) return MerchantSettings.defaults;
    final map = Map<String, dynamic>.from(raw as Map);
    return MerchantSettings.fromMap(
      jsonDecode(map['value_json'] as String) as Map<String, dynamic>,
    );
  }

  @override
  Future<void> save(MerchantSettings settings) async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._settingsStore,
      idbModeReadWrite,
    );
    await txn.objectStore(IndexedDbVyaporaDatabase._settingsStore).put({
      'key': 'merchant_settings',
      'value_json': jsonEncode(settings.toMap()),
    });
    await txn.completed;
  }
}

class _IdbOutboxRepo implements OutboxRepository {
  _IdbOutboxRepo(this.owner);
  final IndexedDbVyaporaDatabase owner;

  @override
  Future<List<OutboxOperation>> getAll({OutboxStatus? status}) async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._outboxStore,
      idbModeReadOnly,
    );
    final raw = await txn
        .objectStore(IndexedDbVyaporaDatabase._outboxStore)
        .getAll();
    await txn.completed;

    return raw
        .map(
          (e) => OutboxOperation.fromMap(Map<String, dynamic>.from(e as Map)),
        )
        .where((op) => status == null || op.status == status)
        .toList()
      ..sort((a, b) => a.localSequence.compareTo(b.localSequence));
  }

  @override
  Future<List<OutboxOperation>> getPendingAndFailed() async {
    final all = await getAll();
    return all
        .where(
          (op) =>
              op.status == OutboxStatus.pending ||
              op.status == OutboxStatus.failed ||
              op.status == OutboxStatus.syncing,
        )
        .toList();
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
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._outboxStore,
      idbModeReadWrite,
    );
    final store = txn.objectStore(IndexedDbVyaporaDatabase._outboxStore);
    final raw = await store.getObject(operationId);
    if (raw != null) {
      final op = OutboxOperation.fromMap(Map<String, dynamic>.from(raw as Map));
      final updated = op.copyWith(
        status: status,
        retryCount: retryCount,
        lastError: lastError,
        clearError: lastError == null,
        serverAckAt: serverAckAt,
      );
      await store.put(updated.toMap());
    }
    await txn.completed;
  }

  @override
  Future<DateTime?> getLastSyncedAt() async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._settingsStore,
      idbModeReadOnly,
    );
    final raw = await txn
        .objectStore(IndexedDbVyaporaDatabase._settingsStore)
        .getObject('last_outbox_synced_at');
    await txn.completed;
    if (raw == null) return null;
    final map = Map<String, dynamic>.from(raw as Map);
    return DateTime.tryParse(map['value_json'] as String)?.toUtc();
  }

  @override
  Future<void> setLastSyncedAt(DateTime timestamp) async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._settingsStore,
      idbModeReadWrite,
    );
    await txn.objectStore(IndexedDbVyaporaDatabase._settingsStore).put({
      'key': 'last_outbox_synced_at',
      'value_json': timestamp.toUtc().toIso8601String(),
    });
    await txn.completed;
  }
}

class _IdbConflictRepo implements ConflictRepository {
  _IdbConflictRepo(this.owner);
  final IndexedDbVyaporaDatabase owner;

  @override
  Future<List<EntityConflictRecord>> getUnresolved() async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._conflictsStore,
      idbModeReadOnly,
    );
    final raw = await txn
        .objectStore(IndexedDbVyaporaDatabase._conflictsStore)
        .getAll();
    await txn.completed;

    return raw
        .map(
          (e) => EntityConflictRecord.fromMap(
            Map<String, dynamic>.from(e as Map),
          ),
        )
        .where((c) => c.resolutionStatus == 'unresolved')
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<void> save(EntityConflictRecord conflict) async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._conflictsStore,
      idbModeReadWrite,
    );
    await txn
        .objectStore(IndexedDbVyaporaDatabase._conflictsStore)
        .put(conflict.toMap());
    await txn.completed;
  }

  @override
  Future<void> markResolved(String conflictId, String details) async {
    final db = await owner.database;
    final txn = db.transaction(
      IndexedDbVyaporaDatabase._conflictsStore,
      idbModeReadWrite,
    );
    final store = txn.objectStore(IndexedDbVyaporaDatabase._conflictsStore);
    final raw = await store.getObject(conflictId);
    if (raw != null) {
      final c = EntityConflictRecord.fromMap(
        Map<String, dynamic>.from(raw as Map),
      );
      await store.put({
        ...c.toMap(),
        'resolution_status': 'resolved',
        'resolution_details': details,
        'resolved_at': DateTime.now().toUtc().toIso8601String(),
      });
    }
    await txn.completed;
  }
}

class _IdbSupplierRepo implements SupplierRepository {
  _IdbSupplierRepo(this.owner);
  final IndexedDbVyaporaDatabase owner;

  @override
  Future<List<Supplier>> getAll({String query = ''}) async {
    final db = await owner.database;
    final txn = db.transaction(IndexedDbVyaporaDatabase._suppliersStore, idbModeReadOnly);
    final raw = await txn.objectStore(IndexedDbVyaporaDatabase._suppliersStore).getAll();
    await txn.completed;
    final q = query.trim().toLowerCase();
    return raw
        .map((e) => Supplier.fromMap(Map<String, dynamic>.from(e as Map)))
        .where((s) => q.isEmpty || s.name.toLowerCase().contains(q) || s.phone.toLowerCase().contains(q))
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  @override
  Future<Supplier?> getById(String id) async {
    final db = await owner.database;
    final txn = db.transaction(IndexedDbVyaporaDatabase._suppliersStore, idbModeReadOnly);
    final raw = await txn.objectStore(IndexedDbVyaporaDatabase._suppliersStore).getObject(id);
    await txn.completed;
    if (raw == null) return null;
    return Supplier.fromMap(Map<String, dynamic>.from(raw as Map));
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
    final txn = db.transaction(
      [IndexedDbVyaporaDatabase._suppliersStore, IndexedDbVyaporaDatabase._historyStore],
      idbModeReadWrite,
    );
    await txn.objectStore(IndexedDbVyaporaDatabase._suppliersStore).put(supplier.toMap());
    await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
      'id': owner._uuid.v4(),
      'related_transaction_id': supplier.id,
      'action_type': 'supplier_created',
      'previous_value': '',
      'new_value': supplier.name,
      'timestamp': now.toIso8601String(),
      'related_entity_id': supplier.id,
      'description': 'Supplier added: ${supplier.name}',
    });
    await txn.completed;
    return supplier;
  }

  @override
  Future<Supplier> update(Supplier supplier) async {
    final existing = await getById(supplier.id);
    if (existing == null) throw StateError('Supplier not found.');
    final updated = supplier.copyWith(version: existing.version + 1, updatedAt: DateTime.now().toUtc());
    final db = await owner.database;
    final txn = db.transaction(IndexedDbVyaporaDatabase._suppliersStore, idbModeReadWrite);
    await txn.objectStore(IndexedDbVyaporaDatabase._suppliersStore).put(updated.toMap());
    await txn.completed;
    return updated;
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
    final txn = db.transaction(
      [
        IndexedDbVyaporaDatabase._suppliersStore,
        IndexedDbVyaporaDatabase._supplierTxStore,
        IndexedDbVyaporaDatabase._historyStore,
      ],
      idbModeReadWrite,
    );
    final supStore = txn.objectStore(IndexedDbVyaporaDatabase._suppliersStore);
    final raw = await supStore.getObject(supplierId);
    if (raw == null) {
      txn.abort();
      throw StateError('Supplier not found.');
    }
    final s = Supplier.fromMap(Map<String, dynamic>.from(raw as Map));
    final paidNow = paymentMethod == 'credit' ? 0.0 : rounded;
    final payableAdd = MoneyMath.subtract(rounded, paidNow);
    final updated = s.copyWith(
      totalPurchases: MoneyMath.add(s.totalPurchases, rounded),
      totalPaid: MoneyMath.add(s.totalPaid, paidNow),
      payableBalance: MoneyMath.add(s.payableBalance, payableAdd),
      updatedAt: now,
    );
    await supStore.put(updated.toMap());
    final stx = SupplierTransaction(
      id: owner._uuid.v4(),
      supplierId: s.id,
      supplierName: s.name,
      txType: 'purchase',
      amount: rounded,
      paymentMethod: paymentMethod,
      notes: notes.trim(),
      timestamp: now,
    );
    await txn.objectStore(IndexedDbVyaporaDatabase._supplierTxStore).put(stx.toMap());
    await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
      'id': owner._uuid.v4(),
      'related_transaction_id': stx.id,
      'action_type': 'supplier_purchase',
      'previous_value': '${s.payableBalance}',
      'new_value': '${updated.payableBalance}',
      'timestamp': now.toIso8601String(),
      'related_entity_id': s.id,
      'description': 'Supplier purchase â‚¹${rounded.toStringAsFixed(2)} from ${s.name}',
    });
    await txn.completed;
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
    final txn = db.transaction(
      [
        IndexedDbVyaporaDatabase._suppliersStore,
        IndexedDbVyaporaDatabase._supplierTxStore,
        IndexedDbVyaporaDatabase._historyStore,
      ],
      idbModeReadWrite,
    );
    final supStore = txn.objectStore(IndexedDbVyaporaDatabase._suppliersStore);
    final raw = await supStore.getObject(supplierId);
    if (raw == null) {
      txn.abort();
      throw StateError('Supplier not found.');
    }
    final s = Supplier.fromMap(Map<String, dynamic>.from(raw as Map));
    if (MoneyMath.isGreater(rounded, s.payableBalance)) {
      txn.abort();
      throw ArgumentError('Payment exceeds supplier payable balance â‚¹${s.payableBalance.toStringAsFixed(2)}.');
    }
    final updated = s.copyWith(
      totalPaid: MoneyMath.add(s.totalPaid, rounded),
      payableBalance: MoneyMath.clampZero(MoneyMath.subtract(s.payableBalance, rounded)),
      updatedAt: now,
    );
    await supStore.put(updated.toMap());
    final stx = SupplierTransaction(
      id: owner._uuid.v4(),
      supplierId: s.id,
      supplierName: s.name,
      txType: 'payment',
      amount: rounded,
      paymentMethod: paymentMethod,
      notes: notes.trim(),
      timestamp: now,
    );
    await txn.objectStore(IndexedDbVyaporaDatabase._supplierTxStore).put(stx.toMap());
    await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
      'id': owner._uuid.v4(),
      'related_transaction_id': stx.id,
      'action_type': 'supplier_payment',
      'previous_value': '${s.payableBalance}',
      'new_value': '${updated.payableBalance}',
      'timestamp': now.toIso8601String(),
      'related_entity_id': s.id,
      'description': 'Paid â‚¹${rounded.toStringAsFixed(2)} to supplier ${s.name}',
    });
    await txn.completed;
    return stx;
  }

  @override
  Future<List<SupplierTransaction>> getTransactions({String? supplierId}) async {
    final db = await owner.database;
    final txn = db.transaction(IndexedDbVyaporaDatabase._supplierTxStore, idbModeReadOnly);
    final raw = await txn.objectStore(IndexedDbVyaporaDatabase._supplierTxStore).getAll();
    await txn.completed;
    return raw
        .map((e) => SupplierTransaction.fromMap(Map<String, dynamic>.from(e as Map)))
        .where((t) => supplierId == null || t.supplierId == supplierId)
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  }
}

class _IdbTeamRepo implements TeamRepository {
  _IdbTeamRepo(this.owner);
  final IndexedDbVyaporaDatabase owner;

  @override
  Future<List<TeamMember>> getMembers() async {
    final db = await owner.database;
    final txn = db.transaction(IndexedDbVyaporaDatabase._teamStore, idbModeReadOnly);
    final raw = await txn.objectStore(IndexedDbVyaporaDatabase._teamStore).getAll();
    await txn.completed;
    return raw
        .map((e) => TeamMember.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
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
    final txn = db.transaction(
      [IndexedDbVyaporaDatabase._teamStore, IndexedDbVyaporaDatabase._historyStore],
      idbModeReadWrite,
    );
    await txn.objectStore(IndexedDbVyaporaDatabase._teamStore).put(member.toMap());
    await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
      'id': owner._uuid.v4(),
      'related_transaction_id': member.id,
      'action_type': 'team_member_invited',
      'previous_value': '',
      'new_value': '${member.name} (${member.role})',
      'timestamp': now.toIso8601String(),
      'related_entity_id': member.id,
      'description': 'Invited ${member.name} as ${member.role} on ${member.deviceName}',
    });
    await txn.completed;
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
    final txn = db.transaction(IndexedDbVyaporaDatabase._teamStore, idbModeReadWrite);
    final store = txn.objectStore(IndexedDbVyaporaDatabase._teamStore);
    final raw = await store.getObject(memberId);
    if (raw == null) {
      txn.abort();
      throw StateError('Team member not found.');
    }
    final existing = TeamMember.fromMap(Map<String, dynamic>.from(raw as Map));
    final updated = existing.copyWith(
      role: role,
      canManageFinance: canManageFinance,
      canManageSettings: canManageSettings,
    );
    await store.put(updated.toMap());
    await txn.completed;
    return updated;
  }

  @override
  Future<void> revokeAccess(String memberId) async {
    final db = await owner.database;
    final txn = db.transaction(
      [IndexedDbVyaporaDatabase._teamStore, IndexedDbVyaporaDatabase._historyStore],
      idbModeReadWrite,
    );
    final store = txn.objectStore(IndexedDbVyaporaDatabase._teamStore);
    final raw = await store.getObject(memberId);
    if (raw != null) {
      final existing = TeamMember.fromMap(Map<String, dynamic>.from(raw as Map));
      await store.put(existing.copyWith(status: 'revoked').toMap());
      await txn.objectStore(IndexedDbVyaporaDatabase._historyStore).put({
        'id': owner._uuid.v4(),
        'related_transaction_id': memberId,
        'action_type': 'team_access_revoked',
        'previous_value': 'active',
        'new_value': 'revoked',
        'timestamp': DateTime.now().toUtc().toIso8601String(),
        'related_entity_id': memberId,
        'description': 'Revoked access for ${existing.name} (${existing.deviceName})',
      });
    }
    await txn.completed;
  }
}

