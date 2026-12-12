import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:vyapora/data/local/local_store_memory.dart';
import 'package:vyapora/data/local/vyapora_db_indexeddb.dart';
import 'package:vyapora/data/remote/sync_api_client.dart';
import 'package:vyapora/data/sync/sync_engine.dart';
import 'package:vyapora/domain/models/merchant_transaction.dart';
import 'package:vyapora/domain/models/phase2_models.dart';
import 'package:vyapora/domain/models/sync_models.dart';
import 'package:vyapora/presentation/state/merchant_controller.dart';
import 'package:vyapora/presentation/state/workspace_controller.dart';

class _ToggleConnectivity implements Connectivity {
  List<ConnectivityResult> current = [ConnectivityResult.none];
  final _ctrl = StreamController<List<ConnectivityResult>>.broadcast();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => current;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => _ctrl.stream;

  void setOnline(bool online) {
    current = [online ? ConnectivityResult.wifi : ConnectivityResult.none];
    _ctrl.add(current);
  }

  Future<void> dispose() => _ctrl.close();
}

class _FullCloudServerMock implements SyncApiClient {
  bool online = false;
  final Set<String> processedOps = {};
  final List<OutboxOperation> receivedInOrder = [];
  final Map<String, Map<String, dynamic>> suppliers = {};
  final List<Map<String, dynamic>> supplierTransactions = [];
  final Map<String, Map<String, dynamic>> teamMembers = {};
  final Map<String, Map<String, dynamic>> customers = {};
  final Map<String, Map<String, dynamic>> products = {};
  Map<String, dynamic>? merchantSettings;
  final List<EntityConflictRecord> conflicts = [];

  @override
  Future<bool> checkHealth() async => online;

  @override
  Future<List<OperationAckResult>> uploadOperations({
    required String merchantId,
    required List<OutboxOperation> operations,
  }) async {
    final now = DateTime.now().toUtc();
    final acks = <OperationAckResult>[];
    for (final op in operations) {
      if (!processedOps.add(op.operationId)) {
        acks.add(
          OperationAckResult(
            operationId: op.operationId,
            entityId: op.entityId,
            status: 'duplicate',
            serverAckAt: now,
          ),
        );
        continue;
      }
      receivedInOrder.add(op);
      switch (op.operationType) {
        case 'customer_create':
          customers[op.entityId] = {
            'id': op.entityId,
            'name': op.payload['name'],
            'phone': op.payload['phone'],
            'version': 1,
            'created_at': now.toIso8601String(),
            'updated_at': now.toIso8601String(),
          };
          break;
        case 'customer_delete':
          if (customers.containsKey(op.entityId)) {
            customers[op.entityId]!['deleted_at'] = now.toIso8601String();
            customers[op.entityId]!['version'] = 2;
          }
          break;
        case 'product_create':
          products[op.entityId] = {
            'id': op.entityId,
            'name': op.payload['name'],
            'sku': op.payload['sku'],
            'selling_price': op.payload['selling_price'],
            'current_stock': op.payload['current_stock'],
            'version': 1,
            'created_at': now.toIso8601String(),
            'updated_at': now.toIso8601String(),
          };
          break;
        case 'product_delete':
          if (products.containsKey(op.entityId)) {
            products[op.entityId]!['deleted_at'] = now.toIso8601String();
            products[op.entityId]!['version'] = 2;
          }
          break;
        case 'supplier_create':
          suppliers[op.entityId] = {
            'id': op.entityId,
            'name': op.payload['name'],
            'phone': op.payload['phone'],
            'payable_balance': op.payload['opening_payable'] ?? 0.0,
            'version': 1,
            'created_at': now.toIso8601String(),
            'updated_at': now.toIso8601String(),
          };
          break;
        case 'supplier_update':
          final existing = suppliers[op.entityId];
          final baseVer = (op.payload['base_version'] as num?)?.toInt() ?? 1;
          final serverVer = (existing?['version'] as num?)?.toInt() ?? 1;
          if (existing != null && baseVer != serverVer) {
            conflicts.add(
              EntityConflictRecord(
                id: 'conf-${op.operationId}',
                merchantId: merchantId,
                entityId: op.entityId,
                entityType: 'supplier',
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
            acks.add(
              OperationAckResult(
                operationId: op.operationId,
                entityId: op.entityId,
                status: 'conflict',
                serverVersion: serverVer,
                serverAckAt: now,
                conflictId: 'conf-${op.operationId}',
              ),
            );
            continue;
          }
          if (existing != null) {
            existing['name'] = op.payload['name'];
            existing['version'] = serverVer + 1;
            existing['updated_at'] = now.toIso8601String();
          }
          break;
        case 'supplier_delete':
          if (suppliers.containsKey(op.entityId)) {
            suppliers[op.entityId]!['deleted_at'] = now.toIso8601String();
            suppliers[op.entityId]!['version'] = 2;
          }
          break;
        case 'supplier_purchase':
        case 'supplier_payment':
          supplierTransactions.add({
            'id': op.entityId,
            'operation_id': op.operationId,
            'supplier_id': op.payload['supplier_id'],
            'tx_type': op.operationType == 'supplier_purchase' ? 'purchase' : 'payment',
            'amount': op.payload['amount'],
            'payment_method': op.payload['payment_method'],
            'created_at': now.toIso8601String(),
          });
          break;
        case 'team_create':
          teamMembers[op.entityId] = {
            'id': op.entityId,
            'name': op.payload['name'],
            'phone': op.payload['phone'],
            'role': op.payload['role'],
            'status': 'active',
            'created_at': now.toIso8601String(),
          };
          break;
        case 'team_update':
          if (teamMembers.containsKey(op.entityId)) {
            teamMembers[op.entityId]!['role'] = op.payload['role'];
            teamMembers[op.entityId]!['status'] = op.payload['status'];
          }
          break;
        case 'team_delete':
          if (teamMembers.containsKey(op.entityId)) {
            teamMembers[op.entityId]!['deleted_at'] = now.toIso8601String();
          }
          break;
        case 'settings_update':
          merchantSettings = Map<String, dynamic>.from(op.payload['settings'] as Map);
          break;
      }
      acks.add(
        OperationAckResult(
          operationId: op.operationId,
          entityId: op.entityId,
          status: 'accepted',
          serverAckAt: now,
        ),
      );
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
      sales: const [],
      payments: const [],
      stockMovements: const [],
      suppliers: suppliers.values.toList(),
      supplierTransactions: supplierTransactions,
      teamMembers: teamMembers.values.toList(),
      merchantSettings: merchantSettings,
      serverTime: DateTime.now().toUtc(),
    );
  }

  @override
  Future<List<EntityConflictRecord>> fetchConflicts({
    required String merchantId,
  }) async =>
      conflicts;

  @override
  Future<EntityConflictRecord> resolveEntityConflict({
    required String merchantId,
    required String conflictId,
    required String strategy,
  }) async {
    final c = conflicts.firstWhere((e) => e.id == conflictId);
    return EntityConflictRecord(
      id: c.id,
      merchantId: c.merchantId,
      entityId: c.entityId,
      entityType: c.entityType,
      conflictingField: c.conflictingField,
      localVersion: c.localVersion,
      serverVersion: c.serverVersion,
      deviceId: c.deviceId,
      localPayload: c.localPayload,
      serverPayload: c.serverPayload,
      resolutionStatus: 'resolved',
      resolutionDetails: strategy,
      createdAt: c.createdAt,
      resolvedAt: DateTime.now().toUtc(),
    );
  }

  @override
  Future<SyncPullResult> pullTransactions({
    required String merchantId,
    DateTime? since,
  }) async =>
      SyncPullResult(transactions: const [], serverTime: DateTime.now().toUtc());

  @override
  Future<SyncPushResult> pushTransactions({
    required String merchantId,
    required List<MerchantTransaction> transactions,
  }) async =>
      SyncPushResult(
        acceptedIds: const [],
        duplicateIds: const [],
        conflicts: const [],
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
  test('Phase 5 Complete Sync: offline CRUD/delete for customers, products, suppliers, team & settings + cross-device tombstones', () async {
    final server = _FullCloudServerMock();
    final conn = _ToggleConnectivity();
    final idbFactory = newIdbFactoryMemory();

    Future<WorkspaceController> makeDevice(String name) async {
      final db = IndexedDbVyaporaDatabase(dbName: name, idbFactory: idbFactory);
      final store = MemoryLocalStore();
      final merchant = MerchantController(
        localStore: store,
        apiClient: server,
        syncEngine: SyncEngine(localStore: store, apiClient: server, merchantId: 'm-p5c'),
        connectivity: conn,
        enableAutoSync: false,
      );
      await merchant.init();
      final ws = WorkspaceController(
        database: db,
        merchantController: merchant,
        apiClient: server,
        connectivity: conn,
      );
      await ws.init();
      return ws;
    }

    final dev1 = await makeDevice('p5c_dev1');
    final dev2 = await makeDevice('p5c_dev2');

    // Device 1 offline operations
    await dev1.addCustomer(name: 'Offline Cust', phone: '+91 90000 11111');
    final custId = dev1.customers.first.id;
    await dev1.deleteCustomer(custId);

    await dev1.addProduct(
      name: 'Offline Soap',
      sku: 'OS-1',
      category: 'Care',
      price: 40.0,
      stockQty: 10,
      lowStockThreshold: 2,
      unit: 'pcs',
    );
    final prodId = dev1.products.first.id;
    await dev1.deleteProduct(prodId);

    await dev1.addSupplier(name: 'Agro Mills', phone: '+91 98888 11111');
    final sup = dev1.suppliers.first;
    await dev1.recordSupplierPurchase(
      supplierId: sup.id,
      amount: 2000.0,
      paymentMethod: 'credit',
    );
    await dev1.recordSupplierPayment(
      supplierId: sup.id,
      amount: 500.0,
      paymentMethod: 'upi',
    );

    await dev1.inviteTeamMember(
      name: 'Ravi',
      phone: '+91 97777 11111',
      role: 'Staff',
      relationship: 'Staff',
      deviceName: 'Phone 2',
      canManageFinance: false,
      canManageSettings: false,
    );
    final tm = dev1.teamMembers.first;
    await dev1.updateTeamPermissions(
      memberId: tm.id,
      role: 'Partner',
      canManageFinance: true,
      canManageSettings: false,
    );
    await dev1.deleteTeamMember(tm.id);

    await dev1.updateSettings(
      MerchantSettings.defaults.copyWith(
        businessName: 'Synced Kirana',
        languageCode: 'hi',
      ),
    );

    // Outbox queued all operations in sequence
    expect(dev1.outboxPendingCount, greaterThanOrEqualTo(11));

    // Reconnect and sync Device 1
    server.online = true;
    conn.setOnline(true);
    await dev1.syncNow();

    expect(dev1.outboxPendingCount, 0);
    expect(dev1.outboxFailedCount, 0);
    expect(server.customers[custId]!['deleted_at'], isNotNull);
    expect(server.products[prodId]!['deleted_at'], isNotNull);
    expect(server.suppliers[sup.id], isNotNull);
    expect(server.supplierTransactions.length, 2);
    expect(server.teamMembers[tm.id]!['deleted_at'], isNotNull);
    expect(server.merchantSettings!['business_name'], 'Synced Kirana');

    // Device 2 syncs and receives supplier, transactions, and settings
    await dev2.syncNow();
    expect(dev2.suppliers.length, 1);
    expect(dev2.suppliers.first.name, 'Agro Mills');
    expect(dev2.supplierTransactions.length, 2);
    expect(dev2.settings.businessName, 'Synced Kirana');
    expect(dev2.settings.languageCode, 'hi');

    // Newer local settings change on Device 2 is NOT overwritten by older server data
    server.online = false;
    await dev2.updateSettings(
      dev2.settings.copyWith(businessName: 'Newer Local Name'),
    );
    server.online = true;
    // Simulate pulling older server changes directly before dev2 uploads
    await dev2.database.applyRemoteChanges(
      customers: const [],
      products: const [],
      sales: const [],
      payments: const [],
      stockMovements: const [],
      merchantSettings: server.merchantSettings,
    );
    expect((await dev2.database.settings.load()).businessName, 'Newer Local Name');

    // Supplier delete propagates cross-device
    await dev1.deleteSupplier(sup.id);
    await dev1.syncNow();
    await dev2.syncNow();
    expect(dev2.suppliers, isEmpty);

    dev1.dispose();
    dev2.dispose();
    await dev1.database.close();
    await dev2.database.close();
    await conn.dispose();
  });
}
