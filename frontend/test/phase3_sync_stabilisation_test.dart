import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:vyapora/data/local/local_store_memory.dart';
import 'package:vyapora/data/local/vyapora_db_indexeddb.dart';
import 'package:vyapora/data/remote/sync_api_client.dart';
import 'package:vyapora/data/sync/sync_engine.dart';
import 'package:vyapora/domain/models/merchant_transaction.dart';
import 'package:vyapora/domain/models/sync_models.dart';
import 'package:vyapora/presentation/state/merchant_controller.dart';
import 'package:vyapora/presentation/state/workspace_controller.dart';

class _ControllableConnectivity implements Connectivity {
  List<ConnectivityResult> current = [ConnectivityResult.wifi];
  final _controller = StreamController<List<ConnectivityResult>>.broadcast();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => current;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      _controller.stream;

  void emit(List<ConnectivityResult> results) {
    current = results;
    _controller.add(results);
  }

  Future<void> dispose() => _controller.close();
}

class _TrackingSyncApi implements SyncApiClient {
  int legacyPushCalls = 0;
  int legacyPullCalls = 0;
  int v2UploadCalls = 0;
  int v2DownloadCalls = 0;
  final Set<String> processedOperationIds = {};

  @override
  Future<bool> checkHealth() async => true;

  @override
  Future<SyncPushResult> pushTransactions({
    required String merchantId,
    required List<MerchantTransaction> transactions,
  }) async {
    legacyPushCalls++;
    return SyncPushResult(
      acceptedIds: const [],
      duplicateIds: const [],
      conflicts: const [],
      serverTime: DateTime.now().toUtc(),
    );
  }

  @override
  Future<SyncPullResult> pullTransactions({
    required String merchantId,
    DateTime? since,
  }) async {
    legacyPullCalls++;
    return SyncPullResult(
      transactions: const [],
      serverTime: DateTime.now().toUtc(),
    );
  }

  @override
  Future<MerchantTransaction> resolveConflict({
    required String merchantId,
    required String clientTxId,
    required String strategy,
    MerchantTransaction? clientRecord,
  }) =>
      throw UnimplementedError();

  @override
  Future<List<OperationAckResult>> uploadOperations({
    required String merchantId,
    required List<OutboxOperation> operations,
  }) async {
    v2UploadCalls++;
    final now = DateTime.now().toUtc();
    return operations.map((op) {
      final isDup = !processedOperationIds.add(op.operationId);
      return OperationAckResult(
        operationId: op.operationId,
        entityId: op.entityId,
        status: isDup ? 'duplicate' : 'accepted',
        serverAckAt: now,
      );
    }).toList();
  }

  @override
  Future<RemoteChangesPayload> downloadChanges({
    required String merchantId,
    DateTime? cursor,
    int limit = 100,
  }) async {
    v2DownloadCalls++;
    return RemoteChangesPayload(
      customers: const [],
      products: const [],
      sales: const [],
      payments: const [],
      stockMovements: const [],
      serverTime: DateTime.now().toUtc(),
    );
  }

  @override
  Future<List<EntityConflictRecord>> fetchConflicts({
    required String merchantId,
  }) async =>
      const [];

  @override
  Future<EntityConflictRecord> resolveEntityConflict({
    required String merchantId,
    required String conflictId,
    required String strategy,
  }) =>
      throw UnimplementedError();
}

void main() {
  test(
      'Only WorkspaceController syncs on startup/reconnect; legacy MerchantController auto-sync is disabled and Demo Mode does not sync',
      () async {
    final store = MemoryLocalStore();
    final db = IndexedDbVyaporaDatabase(
      dbName: 'p3_stabilisation_real',
      idbFactory: newIdbFactoryMemory(),
    );
    final demoDb = IndexedDbVyaporaDatabase(
      dbName: 'p3_stabilisation_demo',
      idbFactory: newIdbFactoryMemory(),
    );
    final api = _TrackingSyncApi();
    final conn = _ControllableConnectivity();

    final legacyEngine = SyncEngine(
      localStore: store,
      apiClient: api,
      merchantId: 'm-stab',
    );
    final merchant = MerchantController(
      localStore: store,
      apiClient: api,
      syncEngine: legacyEngine,
      connectivity: conn,
      enableAutoSync: false,
    );
    await merchant.init();

    final workspace = WorkspaceController(
      database: db,
      demoDatabaseOverride: demoDb,
      merchantController: merchant,
      apiClient: api,
      connectivity: conn,
    );
    await workspace.init();

    // Allow unawaited startup syncNow() to settle
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(api.legacyPushCalls, 0);
    expect(api.legacyPullCalls, 0);
    expect(api.v2DownloadCalls, 1);
    expect(workspace.lastOutboxSyncedAt, isNotNull);

    // Go offline, create customer, then reconnect
    conn.emit([ConnectivityResult.none]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await workspace.addCustomer(name: 'Stabilised Shop', phone: '+91 90000 11111');
    expect(workspace.outboxPendingCount, 1);

    conn.emit([ConnectivityResult.wifi]);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(api.legacyPushCalls, 0);
    expect(api.legacyPullCalls, 0);
    expect(api.v2UploadCalls, 1);
    expect(workspace.outboxPendingCount, 0);
    expect(api.processedOperationIds.length, 1);

    // While online, new mutations automatically sync without calling syncNow()
    await workspace.addCustomer(name: 'Auto Synced Shop', phone: '+91 90000 22222');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(api.v2UploadCalls, 2);
    expect(workspace.outboxPendingCount, 0);
    expect(api.processedOperationIds.length, 2);

    // Demo Mode must not upload demo data to the backend
    final uploadsBeforeDemo = api.v2UploadCalls;
    await workspace.enterDemoMode();
    await workspace.syncNow();
    expect(api.v2UploadCalls, uploadsBeforeDemo);
    expect(workspace.syncProgressMessage, contains('Demo mode'));

    await workspace.exitDemoMode();
    workspace.dispose();
    merchant.dispose();
    await db.close();
    await demoDb.close();
    await conn.dispose();
  });
}
