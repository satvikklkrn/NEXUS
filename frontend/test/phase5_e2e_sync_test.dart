import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:vyapora/data/local/vyapora_db_indexeddb.dart';
import 'package:vyapora/data/remote/sync_api_client.dart';
import 'package:vyapora/domain/models/merchant_transaction.dart';
import 'package:vyapora/domain/models/phase2_models.dart';
import 'package:vyapora/domain/models/sync_models.dart';
import 'package:vyapora/domain/services/billing_service.dart';
import 'package:vyapora/domain/services/inventory_service.dart';
import 'package:vyapora/domain/services/payment_service.dart';
import 'package:vyapora/domain/services/sync_service.dart';

class _InMemoryCloudServer implements SyncApiClient {
  bool online = false;
  bool failNextUpload = false;

  final Map<String, OperationAckResult> processedOps = {};
  final Map<String, Map<String, dynamic>> customers = {};
  final Map<String, Map<String, dynamic>> products = {};
  final List<Map<String, dynamic>> sales = [];
  final List<Map<String, dynamic>> payments = [];
  final List<EntityConflictRecord> conflicts = [];

  @override
  Future<bool> checkHealth() async => online;

  @override
  Future<List<OperationAckResult>> uploadOperations({
    required String merchantId,
    required List<OutboxOperation> operations,
  }) async {
    if (!online) throw Exception('Network offline');
    if (failNextUpload) {
      failNextUpload = false;
      throw Exception('Simulated mid-sync network interruption');
    }

    final acks = <OperationAckResult>[];
    final now = DateTime.now().toUtc();

    for (final op in operations) {
      if (processedOps.containsKey(op.operationId)) {
        final orig = processedOps[op.operationId]!;
        acks.add(
          OperationAckResult(
            operationId: op.operationId,
            entityId: op.entityId,
            status: 'duplicate',
            serverVersion: orig.serverVersion,
            serverAckAt: orig.serverAckAt,
            detail: 'Duplicate operation ignored',
          ),
        );
        continue;
      }

      late final OperationAckResult ack;
      if (op.operationType == 'customer_create') {
        customers[op.entityId] = {...op.payload, 'id': op.entityId, 'version': 1};
        ack = OperationAckResult(
          operationId: op.operationId,
          entityId: op.entityId,
          status: 'accepted',
          serverVersion: 1,
          serverAckAt: now,
        );
      } else if (op.operationType == 'customer_update') {
        final existing = customers[op.entityId]!;
        final serverVer = existing['version'] as int;
        final baseVer = op.payload['base_version'] as int;
        if (baseVer != serverVer) {
          final cid = 'conflict-${conflicts.length + 1}';
          conflicts.add(
            EntityConflictRecord(
              id: cid,
              merchantId: merchantId,
              entityId: op.entityId,
              entityType: 'customer',
              conflictingField: 'profile',
              localVersion: baseVer,
              serverVersion: serverVer,
              deviceId: op.deviceId,
              localPayload: op.payload,
              serverPayload: existing,
              resolutionStatus: 'unresolved',
              createdAt: now,
            ),
          );
          ack = OperationAckResult(
            operationId: op.operationId,
            entityId: op.entityId,
            status: 'conflict',
            serverVersion: serverVer,
            serverAckAt: now,
            detail: 'Version conflict',
            conflictId: cid,
          );
        } else {
          final nextVer = serverVer + 1;
          customers[op.entityId] = {...existing, ...op.payload, 'version': nextVer};
          ack = OperationAckResult(
            operationId: op.operationId,
            entityId: op.entityId,
            status: 'accepted',
            serverVersion: nextVer,
            serverAckAt: now,
          );
        }
      } else if (op.operationType == 'product_create') {
        products[op.entityId] = {...op.payload, 'id': op.entityId, 'version': 1};
        ack = OperationAckResult(
          operationId: op.operationId,
          entityId: op.entityId,
          status: 'accepted',
          serverVersion: 1,
          serverAckAt: now,
        );
      } else if (op.operationType == 'stock_addition' ||
          op.operationType == 'stock_reduction') {
        final prodId = op.payload['product_id'] as String;
        final delta = op.payload['delta_qty'] as int;
        final cur = products[prodId]!['current_stock'] as int;
        products[prodId]!['current_stock'] = cur + delta;
        ack = OperationAckResult(
          operationId: op.operationId,
          entityId: op.entityId,
          status: 'accepted',
          serverAckAt: now,
        );
      } else if (op.operationType == 'credit_sale' ||
          op.operationType == 'cash_sale') {
        sales.add({'id': op.entityId, ...op.payload});
        ack = OperationAckResult(
          operationId: op.operationId,
          entityId: op.entityId,
          status: 'accepted',
          serverAckAt: now,
        );
      } else if (op.operationType == 'payment') {
        payments.add({'id': op.entityId, ...op.payload});
        ack = OperationAckResult(
          operationId: op.operationId,
          entityId: op.entityId,
          status: 'accepted',
          serverAckAt: now,
        );
      } else {
        ack = OperationAckResult(
          operationId: op.operationId,
          entityId: op.entityId,
          status: 'accepted',
          serverAckAt: now,
        );
      }
      processedOps[op.operationId] = ack;
      acks.add(ack);
    }
    return acks;
  }

  @override
  Future<RemoteChangesPayload> downloadChanges({
    required String merchantId,
    DateTime? cursor,
    int limit = 100,
  }) async {
    return RemoteChangesPayload(
      customers: customers.values.toList(),
      products: products.values.toList(),
      sales: sales,
      payments: payments,
      stockMovements: [],
      serverTime: DateTime.now().toUtc(),
    );
  }

  @override
  Future<List<EntityConflictRecord>> fetchConflicts({
    required String merchantId,
  }) async =>
      conflicts.where((c) => c.resolutionStatus == 'unresolved').toList();

  @override
  Future<EntityConflictRecord> resolveEntityConflict({
    required String merchantId,
    required String conflictId,
    required String strategy,
  }) async {
    final idx = conflicts.indexWhere((c) => c.id == conflictId);
    final orig = conflicts[idx];
    final resolved = EntityConflictRecord(
      id: orig.id,
      merchantId: orig.merchantId,
      entityId: orig.entityId,
      entityType: orig.entityType,
      conflictingField: orig.conflictingField,
      localVersion: orig.localVersion,
      serverVersion: orig.serverVersion,
      deviceId: orig.deviceId,
      localPayload: orig.localPayload,
      serverPayload: orig.serverPayload,
      resolutionStatus: 'resolved',
      resolutionDetails: 'Resolved via $strategy',
      createdAt: orig.createdAt,
      resolvedAt: DateTime.now().toUtc(),
    );
    conflicts[idx] = resolved;
    return resolved;
  }

  // Legacy stubs
  @override
  Future<SyncPullResult> pullTransactions({
    required String merchantId,
    DateTime? since,
  }) async =>
      SyncPullResult(transactions: [], serverTime: DateTime.now().toUtc());

  @override
  Future<SyncPushResult> pushTransactions({
    required String merchantId,
    required List<MerchantTransaction> transactions,
  }) async =>
      SyncPushResult(
        acceptedIds: [],
        duplicateIds: [],
        conflicts: [],
        serverTime: DateTime.now().toUtc(),
      );

  @override
  Future<MerchantTransaction> resolveConflict({
    required String merchantId,
    required String clientTxId,
    required String strategy,
    MerchantTransaction? clientRecord,
  }) =>
      throw UnimplementedError();
}

void main() {
  test('Test A, B, C, D, G: Offline sale & payment -> restart -> reconnect -> duplicate & interruption recovery', () async {
    final sharedIdb = newIdbFactoryMemory();
    final server = _InMemoryCloudServer(); // starts offline

    var db = IndexedDbVyaporaDatabase(
      dbName: 'e2e_device_1',
      deviceId: 'dev-1',
      idbFactory: sharedIdb,
    );
    await db.init();

    // Test A: Offline sale
    final cust = await db.customers.add(name: 'Asha', phone: '+919820111223');
    final prod = await InventoryService(db).addProduct(
      name: 'Rice',
      sku: 'R-1',
      category: 'Grains',
      sellingPrice: 500.0,
      currentStock: 10,
      lowStockThreshold: 2,
      unit: 'bag',
    );
    await BillingService(db).createBill(
      customerId: cust.id,
      items: [BillLineItem(product: prod, quantity: 2)],
      paymentMode: 'credit',
      enteredPaidAmount: 0.0,
    );

    // Test B: Offline payment
    await PaymentService(db).recordPayment(
      customerId: cust.id,
      amount: 400.0,
      paymentMethod: 'upi',
    );
    expect((await db.customers.getById(cust.id))?.outstandingBalance, 600.0);
    expect((await db.inventory.getById(prod.id))?.stockQty, 8);

    // Close & reopen DB (simulates app restart / browser refresh)
    await db.close();
    db = IndexedDbVyaporaDatabase(
      dbName: 'e2e_device_1',
      deviceId: 'dev-1',
      idbFactory: sharedIdb,
    );
    await db.init();
    expect((await db.customers.getById(cust.id))?.outstandingBalance, 600.0);
    expect((await db.outbox.getPendingAndFailed()).length, 4);

    // Test G: Interrupted sync (server online, but upload fails)
    server.online = true;
    server.failNextUpload = true;
    final sync = SyncService(
      database: db,
      apiClient: server,
      merchantId: 'merchant-1',
      retryDelayBase: const Duration(milliseconds: 1),
    );
    // All 3 backoff attempts fail on 1st call? failNextUpload only fails once, so backoff succeeds on attempt 2!
    // Let's verify no operations are lost or duplicated:
    final res = await sync.synchronize();
    expect(res.acceptedCount, 4);
    expect((await db.outbox.getPendingAndFailed()), isEmpty);
    expect(server.sales.length, 1);
    expect(server.payments.length, 1);

    // Test D: Re-deliver same operationId directly -> duplicate ack, still 1 sale
    final syncedOps = await db.outbox.getAll(status: OutboxStatus.synced);
    final dupAcks = await server.uploadOperations(
      merchantId: 'merchant-1',
      operations: syncedOps,
    );
    expect(dupAcks.every((a) => a.status == 'duplicate'), isTrue);
    expect(server.sales.length, 1);
    expect(server.payments.length, 1);

    await db.close();
  });

  test('Test E & F: Conflicting customer edits & multi-device inventory movements', () async {
    final server = _InMemoryCloudServer()..online = true;
    final db1 = IndexedDbVyaporaDatabase(
      dbName: 'dev1',
      deviceId: 'dev-1',
      idbFactory: newIdbFactoryMemory(),
    );
    final db2 = IndexedDbVyaporaDatabase(
      dbName: 'dev2',
      deviceId: 'dev-2',
      idbFactory: newIdbFactoryMemory(),
    );
    await db1.init();
    await db2.init();

    // Device 1 creates customer & product and syncs
    final c1 = await db1.customers.add(name: 'Kiran', phone: '+919765433445');
    final p1 = await InventoryService(db1).addProduct(
      name: 'Oil',
      sku: 'OIL-1',
      category: 'Oils',
      sellingPrice: 150.0,
      currentStock: 20,
      lowStockThreshold: 5,
      unit: 'bottle',
    );
    final sync1 = SyncService(database: db1, apiClient: server, merchantId: 'm1');
    await sync1.synchronize();

    // Seed same v1 entities onto Device 2's local store without enqueueing creates
    // by using direct update simulation on Device 2:
    final now = DateTime.now().toUtc();
    final opUpdateDev1 = OutboxOperation(
      operationId: 'op-d1-upd',
      entityId: c1.id,
      entityType: 'customer',
      operationType: 'customer_update',
      deviceId: 'dev-1',
      userId: 'm1',
      clientTimestamp: now,
      localSequence: 10,
      payload: {'name': 'Kiran Store', 'phone': c1.phone, 'base_version': 1},
    );
    await server.uploadOperations(merchantId: 'm1', operations: [opUpdateDev1]);

    // Device 2 offline edits stale v1 + adds +5 stock; Device 1 adds -3 stock
    await InventoryService(db1).adjustStock(
      productId: p1.id,
      deltaQty: -3,
      reason: 'Dev1 reduction',
    );
    await sync1.synchronize();

    final sync2 = SyncService(database: db2, apiClient: server, merchantId: 'm1');
    final opConflictDev2 = OutboxOperation(
      operationId: 'op-d2-upd',
      entityId: c1.id,
      entityType: 'customer',
      operationType: 'customer_update',
      deviceId: 'dev-2',
      userId: 'm1',
      clientTimestamp: now,
      localSequence: 1,
      payload: {'name': 'Kiran Mart', 'phone': c1.phone, 'base_version': 1},
    );
    final opStockDev2 = OutboxOperation(
      operationId: 'op-d2-stk',
      entityId: 'stk-d2',
      entityType: 'stock_movement',
      operationType: 'stock_addition',
      deviceId: 'dev-2',
      userId: 'm1',
      clientTimestamp: now,
      localSequence: 2,
      payload: {'product_id': p1.id, 'delta_qty': 5, 'reason': 'Dev2 restock'},
    );
    final acks = await server.uploadOperations(
      merchantId: 'm1',
      operations: [opConflictDev2, opStockDev2],
    );
    expect(acks[0].status, 'conflict');
    expect(acks[1].status, 'accepted');

    // Test F: 20 - 3 + 5 = 22
    expect(server.products[p1.id]!['current_stock'], 22);

    // Test E: Resolve conflict and verify audit history
    final remoteConflicts = await server.fetchConflicts(merchantId: 'm1');
    expect(remoteConflicts.length, 1);
    await db2.conflicts.save(remoteConflicts.first);
    await sync2.resolveConflict(
      conflict: remoteConflicts.first,
      strategy: 'keep_client',
    );
    expect(await db2.conflicts.getUnresolved(), isEmpty);
    final hist = await db2.history.getHistory();
    expect(hist.any((h) => h.actionType == 'conflict_resolved'), isTrue);

    await db1.close();
    await db2.close();
  });
}

