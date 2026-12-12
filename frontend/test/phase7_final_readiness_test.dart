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
import 'package:vyapora/domain/services/reminder_service.dart';
import 'package:vyapora/domain/services/reports_service.dart';
import 'package:vyapora/presentation/state/merchant_controller.dart';
import 'package:vyapora/presentation/state/workspace_controller.dart';

class _FakeConnectivity implements Connectivity {
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      [ConnectivityResult.none];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();
}

class _OfflineApi implements SyncApiClient {
  @override
  Future<bool> checkHealth() async => false;

  @override
  Future<RemoteChangesPayload> downloadChanges({
    required String merchantId,
    DateTime? cursor,
    int limit = 100,
  }) async =>
      RemoteChangesPayload(
        customers: [],
        products: [],
        sales: [],
        payments: [],
        stockMovements: [],
        serverTime: DateTime.now().toUtc(),
      );

  @override
  Future<List<EntityConflictRecord>> fetchConflicts({
    required String merchantId,
  }) async =>
      [];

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

  @override
  Future<EntityConflictRecord> resolveEntityConflict({
    required String merchantId,
    required String conflictId,
    required String strategy,
  }) =>
      throw UnimplementedError();

  @override
  Future<List<OperationAckResult>> uploadOperations({
    required String merchantId,
    required List<OutboxOperation> operations,
  }) async =>
      [];
}

void main() {
  test('Scenario A: Complete new merchant workflow + Demo Mode isolation', () async {
    final realDb = IndexedDbVyaporaDatabase(
      dbName: 'phase7_real_db',
      idbFactory: newIdbFactoryMemory(),
    );
    final demoDb = IndexedDbVyaporaDatabase(
      dbName: 'phase7_demo_db',
      idbFactory: newIdbFactoryMemory(),
    );
    final api = _OfflineApi();
    final localStore = MemoryLocalStore();
    final merchant = MerchantController(
      localStore: localStore,
      apiClient: api,
      syncEngine: SyncEngine(
        localStore: localStore,
        apiClient: api,
        merchantId: 'm-p7',
      ),
      connectivity: _FakeConnectivity(),
    );
    await merchant.init();

    final workspace = WorkspaceController(
      database: realDb,
      demoDatabaseOverride: demoDb,
      merchantController: merchant,
      apiClient: api,
      connectivity: _FakeConnectivity(),
    );
    await workspace.init();

    // 1. Add customer & products
    await workspace.addCustomer(
      name: 'Vikram General',
      phone: '+91 98450 11122',
    );
    await workspace.addProduct(
      name: 'Sugar (1kg)',
      sku: 'SUG-01',
      category: 'Grocery',
      price: 45.0,
      purchasePrice: 38.0,
      stockQty: 20,
      lowStockThreshold: 5,
      unit: 'kg',
    );

    final cust = workspace.customers.first;
    final prod = workspace.products.first;

    // 2. Cash sale of 2 kg = 90.0
    await workspace.createBill(
      customer: cust,
      items: [BillLineItem(product: prod, quantity: 2)],
      paymentMode: 'cash',
      paidAmount: 90.0,
    );
    expect(workspace.products.first.stockQty, 18);
    expect(workspace.customers.first.outstandingBalance, 0.0);

    // 3. Credit sale of 4 kg = 180.0
    await workspace.createBill(
      customer: workspace.customers.first,
      items: [BillLineItem(product: workspace.products.first, quantity: 4)],
      paymentMode: 'credit',
      paidAmount: 0.0,
    );
    expect(workspace.products.first.stockQty, 14);
    expect(workspace.customers.first.outstandingBalance, 180.0);

    // 4. Partial payment of 80.0 -> remaining 100.0
    await workspace.collectPayment(
      customer: workspace.customers.first,
      amount: 80.0,
      paymentMethod: 'upi',
    );
    expect(workspace.customers.first.outstandingBalance, 100.0);

    // 5. Daily report & reminder match DB
    final daily = await ReportsService(realDb).getDailyReport(DateTime.now());
    expect(daily.totalSales, 270.0);
    expect(daily.cashSales, 90.0);
    expect(daily.creditSales, 180.0);
    expect(daily.paymentsReceived, 170.0); // 90 cash + 80 payment
    expect(daily.outstandingCredit, 100.0);

    final reminder = const ReminderService().generateDraft(
      customer: workspace.customers.first,
      language: ReminderLanguage.english,
    );
    expect(reminder, contains('100'));

    // 6. Enter & exit Demo Mode -> real store remains completely isolated
    await workspace.enterDemoMode();
    expect(workspace.isDemoMode, isTrue);
    expect(workspace.customers.any((c) => c.name == 'Asha Traders'), isTrue);
    expect(workspace.customers.any((c) => c.name == 'Vikram General'), isFalse);
    expect(workspace.products.length, 50);
    expect(workspace.customers.length, 20);
    expect((await demoDb.transactions.getAll()).length, greaterThanOrEqualTo(50));
    expect(workspace.suppliers.length, 5);

    await workspace.exitDemoMode();
    expect(workspace.isDemoMode, isFalse);
    expect(workspace.customers.length, 1);
    expect(workspace.customers.first.name, 'Vikram General');
    expect(workspace.customers.first.outstandingBalance, 100.0);

    await realDb.close();
    await demoDb.close();
  });
}

