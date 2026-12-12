import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:vyapora/core/app_theme.dart';
import 'package:vyapora/data/local/local_store_memory.dart';
import 'package:vyapora/data/local/vyapora_db_indexeddb.dart';
import 'package:vyapora/data/remote/sync_api_client.dart';
import 'package:vyapora/data/sync/sync_engine.dart';
import 'package:vyapora/domain/models/merchant_transaction.dart';
import 'package:vyapora/domain/models/phase2_models.dart';
import 'package:vyapora/domain/models/sync_models.dart';
import 'package:vyapora/domain/services/reports_service.dart';
import 'package:vyapora/presentation/screens/home_shell.dart';
import 'package:vyapora/presentation/state/merchant_controller.dart';
import 'package:vyapora/presentation/state/workspace_controller.dart';
import 'package:vyapora/presentation/widgets/cashflow_chart.dart';

class _OfflineConnectivity implements Connectivity {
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
        customers: const [],
        products: const [],
        sales: const [],
        payments: const [],
        stockMovements: const [],
        serverTime: DateTime.now().toUtc(),
      );

  @override
  Future<List<EntityConflictRecord>> fetchConflicts({
    required String merchantId,
  }) async =>
      const [];

  @override
  Future<SyncPullResult> pullTransactions({
    required String merchantId,
    DateTime? since,
  }) async =>
      SyncPullResult(
        transactions: const [],
        serverTime: DateTime.now().toUtc(),
      );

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
      const [];
}

Future<WorkspaceController> _makeWorkspace(
  IdbFactory factory,
  String dbName,
) async {
  final store = MemoryLocalStore();
  final db = IndexedDbVyaporaDatabase(dbName: dbName, idbFactory: factory);
  final api = _OfflineApi();
  final merchant = MerchantController(
    localStore: store,
    apiClient: api,
    syncEngine: SyncEngine(
      localStore: store,
      apiClient: api,
      merchantId: 'm-mode',
    ),
    connectivity: _OfflineConnectivity(),
    enableAutoSync: false,
  );
  await merchant.init();
  final ws = WorkspaceController(
    database: db,
    merchantController: merchant,
    apiClient: api,
    connectivity: _OfflineConnectivity(),
  );
  await ws.init();
  return ws;
}

void main() {
  testWidgets(
      'Fresh install starts in Simple Mode, switches to Advanced Mode immediately, and persists across restart',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final sharedFactory = newIdbFactoryMemory();
    final ws1 = await tester.runAsync(
      () => _makeWorkspace(sharedFactory, 'mode_persist_db'),
    );

    // 1. Fresh install defaults to Simple Mode
    expect(ws1!.isSimpleMode, isTrue);
    expect(ws1.isAdvancedMode, isFalse);

    await tester.pumpWidget(
      MaterialApp(
        theme: VyaPoraTheme.light(),
        home: HomeShell(workspace: ws1),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Simple Mode UI on Dashboard
    expect(find.widgetWithText(ChoiceChip, 'Home'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'New Bill'), findsOneWidget);
    expect(find.text('New Bill'), findsWidgets);
    expect(find.text('Collect Money'), findsWidgets);
    expect(find.text('You Will Get'), findsOneWidget);
    expect(find.text('My Stock'), findsWidgets);
    expect(find.byType(CashflowChart), findsNothing);

    // 2. Switch to Advanced Mode in Settings -> updates UI immediately
    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Interface Mode'), findsOneWidget);
    expect(find.text('Simple Mode (Recommended)'), findsOneWidget);
    expect(find.text('Advanced Mode'), findsOneWidget);

    await tester.runAsync(() => ws1.setAdvancedMode(true));
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('Ledger'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CashflowChart), findsOneWidget);
    expect(find.text('Money Received'), findsOneWidget);

    // 3. Core workflows work in both modes
    await tester.runAsync(() async {
      await ws1.addCustomer(name: 'Raju', phone: '+91 98450 11223');
      await ws1.addProduct(
        name: 'Rice',
        sku: 'R-01',
        category: 'Grains',
        price: 500.0,
        stockQty: 10,
        lowStockThreshold: 2,
        unit: 'bag',
      );
      await ws1.createBill(
        customer: ws1.customers.first,
        items: [BillLineItem(product: ws1.products.first, quantity: 2)],
        paymentMode: 'credit',
        paidAmount: 0.0,
      );
      await ws1.collectPayment(
        customer: ws1.customers.first,
        amount: 400.0,
        paymentMethod: 'upi',
      );
      final report = await ReportsService(ws1.database).getDailyReport(DateTime.now());
      expect(report.totalSales, 1000.0);
      expect(report.paymentsReceived, 400.0);
    });

    // 4. Close and reopen -> Advanced Mode persists
    await tester.runAsync(() => ws1.database.close());
    ws1.dispose();

    final ws2 = await tester.runAsync(
      () => _makeWorkspace(sharedFactory, 'mode_persist_db'),
    );
    expect(ws2!.isAdvancedMode, isTrue);
    expect(ws2.isSimpleMode, isFalse);
    await tester.runAsync(() => ws2.database.close());
    ws2.dispose();
  });
}
