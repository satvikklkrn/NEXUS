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
import 'package:vyapora/domain/services/sync_service.dart';
import 'package:vyapora/presentation/screens/billing_screen.dart';
import 'package:vyapora/presentation/screens/payments_screen.dart';
import 'package:vyapora/presentation/screens/transaction_history_screen.dart';
import 'package:vyapora/presentation/state/merchant_controller.dart';
import 'package:vyapora/presentation/state/workspace_controller.dart';

class _NoopConnectivity implements Connectivity {
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      [ConnectivityResult.wifi];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();
}

class _ConfigurableSyncApi implements SyncApiClient {
  bool healthy = true;
  RemoteChangesPayload? nextChanges;
  List<OperationAckResult> Function(List<OutboxOperation> ops)? onUpload;
  int uploadCalls = 0;

  @override
  Future<bool> checkHealth() async => healthy;

  @override
  Future<List<OperationAckResult>> uploadOperations({
    required String merchantId,
    required List<OutboxOperation> operations,
  }) async {
    uploadCalls++;
    if (onUpload != null) return onUpload!(operations);
    final now = DateTime.now().toUtc();
    return operations
        .map(
          (op) => OperationAckResult(
            operationId: op.operationId,
            entityId: op.entityId,
            status: 'accepted',
            serverVersion: 1,
            serverAckAt: now,
          ),
        )
        .toList();
  }

  @override
  Future<RemoteChangesPayload> downloadChanges({
    required String merchantId,
    DateTime? cursor,
    int limit = 100,
  }) async {
    return nextChanges ??
        RemoteChangesPayload(
          customers: [],
          products: [],
          sales: [],
          payments: [],
          stockMovements: [],
          serverTime: DateTime.now().toUtc(),
        );
  }

  @override
  Future<List<EntityConflictRecord>> fetchConflicts({
    required String merchantId,
  }) async =>
      [];

  @override
  Future<EntityConflictRecord> resolveEntityConflict({
    required String merchantId,
    required String conflictId,
    required String strategy,
  }) {
    throw UnimplementedError();
  }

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
  }) {
    throw UnimplementedError();
  }
}

Future<WorkspaceController> _makeWorkspace(String dbName) async {
  final store = MemoryLocalStore();
  final db = IndexedDbVyaporaDatabase(
    dbName: dbName,
    idbFactory: newIdbFactoryMemory(),
  );
  final api = _ConfigurableSyncApi()..healthy = false;
  final engine = SyncEngine(
    localStore: store,
    apiClient: api,
    merchantId: 'merchant-reg',
  );
  final merchant = MerchantController(
    localStore: store,
    apiClient: api,
    syncEngine: engine,
    connectivity: _NoopConnectivity(),
  );
  await merchant.init();
  final workspace = WorkspaceController(
    database: db,
    merchantController: merchant,
    apiClient: api,
    connectivity: _NoopConnectivity(),
  );
  await workspace.init();
  return workspace;
}

void main() {
  testWidgets('Task 1: Billing & Payments recover safely when selected customer is deleted', (tester) async {
    final w = await tester.runAsync(() async {
      final ws = await _makeWorkspace('task1_cust_delete_db');
      await ws.addCustomer(name: 'Alpha', phone: '+919000000001');
      await ws.addCustomer(name: 'Beta', phone: '+919000000002');
      await ws.addProduct(
        name: 'Sugar',
        sku: 'SUG-1',
        category: 'Grains',
        price: 50,
        stockQty: 10,
        lowStockThreshold: 2,
        unit: 'kg',
      );
      return ws;
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: VyaPoraTheme.light(),
        home: Scaffold(
          body: AnimatedBuilder(
            animation: w!,
            builder: (_, __) => Column(
              children: [
                Expanded(child: BillingScreen(workspace: w, isDesktop: true)),
                Expanded(child: PaymentsScreen(workspace: w, isDesktop: true)),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);

    // Delete the initially selected customer (Beta is first by updatedAt DESC)
    final firstId = w.customers.first.id;
    await tester.runAsync(() => w.deleteCustomer(firstId));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(DropdownButtonFormField<String>), findsNWidgets(4));
  });

  test('Task 2: Reversal restores stock once, fixes totals, and blocks double reversal', () async {
    final db = IndexedDbVyaporaDatabase(
      dbName: 'task2_reversal_db',
      idbFactory: newIdbFactoryMemory(),
    );
    await db.init();
    final c = await db.customers.add(name: 'Raju', phone: '+919111111111');
    final p = await db.inventory.add(
      name: 'Tea',
      sku: 'TEA-1',
      category: 'Beverages',
      sellingPrice: 200,
      currentStock: 10,
      lowStockThreshold: 2,
      unit: 'pack',
    );

    final sale = await db.transactions.recordSale(
      customer: c,
      items: [BillLineItem(product: p, quantity: 3)],
      paymentMode: 'partial',
      paidAmount: 250,
    );

    expect((await db.inventory.getById(p.id))!.stockQty, 7);
    expect((await db.customers.getById(c.id))!.outstandingBalance, 350);

    await db.transactions.reverseTransaction(
      transactionId: sale.id,
      reason: 'Customer cancelled',
    );

    // Stock restored, customer balance zeroed, summary excludes reversed sale
    expect((await db.inventory.getById(p.id))!.stockQty, 10);
    final custAfter = (await db.customers.getById(c.id))!;
    expect(custAfter.outstandingBalance, 0);
    expect(custAfter.totalCreditGiven, 0);
    expect(custAfter.totalPaid, 0);

    final summary = await db.transactions.getDashboardSummary();
    expect(summary.totalSales, 0);
    expect(summary.todaysSales, 0);
    expect(summary.totalPaymentsCollected, 0);

    final daily = await ReportsService(db).getDailyReport(DateTime.now());
    expect(daily.totalSales, 0);
    expect(daily.paymentsReceived, 0);

    // Original transaction + reversal both remain visible in localTransactions
    final allTxs = await db.transactions.getAll();
    expect(allTxs.any((t) => t.id == sale.id), isTrue);
    expect(allTxs.any((t) => t.txType == LocalTxType.reversal), isTrue);

    // Second reversal attempt throws StateError
    await expectLater(
      () => db.transactions.reverseTransaction(
        transactionId: sale.id,
        reason: 'Duplicate attempt',
      ),
      throwsStateError,
    );
  });

  testWidgets('Task 2 UI: History displays Reversed badge and prevents repeat reversal', (tester) async {
    final ws = await tester.runAsync(() async {
      final w = await _makeWorkspace('task2_history_ui_db');
      await w.addCustomer(name: 'Meena', phone: '+919222222222');
      await w.addProduct(
        name: 'Milk',
        sku: 'MLK-1',
        category: 'Dairy',
        price: 50,
        stockQty: 5,
        lowStockThreshold: 1,
        unit: 'pack',
      );
      await w.createBill(
        customer: w.customers.first,
        items: [BillLineItem(product: w.products.first, quantity: 2)],
        paymentMode: 'cash',
        paidAmount: 100,
      );
      final txId = w.localTransactions
          .firstWhere((t) => t.txType == LocalTxType.cashSale)
          .id;
      await w.reverseTransaction(transactionId: txId, reason: 'Returned');
      return w;
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: VyaPoraTheme.light(),
        home: Scaffold(
          body: TransactionHistoryScreen(workspace: ws!, isDesktop: true),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Reversed'), findsOneWidget);
    expect(find.text('Reversal'), findsOneWidget);
    expect(find.byTooltip('Reverse Transaction'), findsNothing);
  });

  test('Tasks 3 & 4: Updates sync_status on ack, applies remote changes, protects pending edits, and halts cursor on errors', () async {
    final db = IndexedDbVyaporaDatabase(
      dbName: 'task3_4_sync_db',
      idbFactory: newIdbFactoryMemory(),
    );
    await db.init();
    final api = _ConfigurableSyncApi();
    final sync = SyncService(
      database: db,
      apiClient: api,
      merchantId: 'merchant-1',
      retryDelayBase: Duration.zero,
    );

    final c1 = await db.customers.add(name: 'Local Customer', phone: '+919333333333');
    final p1 = await db.inventory.add(
      name: 'Rice',
      sku: 'R-10',
      category: 'Grains',
      sellingPrice: 100,
      currentStock: 20,
      lowStockThreshold: 3,
      unit: 'kg',
    );
    final sale = await db.transactions.recordSale(
      customer: c1,
      items: [BillLineItem(product: p1, quantity: 2)],
      paymentMode: 'credit',
      paidAmount: 0,
    );

    // Before sync, local_transactions.sync_status is 'local'
    expect((await db.transactions.getById(sale.id))!.syncStatus, 'local');

    // Sync #1: accept outbox ops and return remote customer + sale from another device
    final now = DateTime.now().toUtc();
    api.nextChanges = RemoteChangesPayload(
      customers: [
        {
          'id': 'remote-cust-1',
          'name': 'Remote Shop',
          'phone': '+919444444444',
          'address': 'Main Rd',
          'total_credit': 500.0,
          'total_paid': 100.0,
          'outstanding_balance': 400.0,
          'notes': '',
          'version': 1,
          'created_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
      ],
      products: [],
      sales: [
        {
          'id': 'remote-sale-1',
          'customer_id': 'remote-cust-1',
          'tx_type': 'credit_sale',
          'item_details': 'Oil x2',
          'total_amount': 500.0,
          'payment_amount': 100.0,
          'payment_method': 'partial',
          'notes': 'Remote bill',
          'created_at': now.toIso8601String(),
        },
      ],
      payments: [],
      stockMovements: [],
      serverTime: now,
    );

    final res1 = await sync.synchronize();
    expect(res1.acceptedCount, 3);
    expect(res1.pulledCount, 2);
    expect((await db.transactions.getById(sale.id))!.syncStatus, 'synced');
    expect((await db.customers.getById('remote-cust-1'))?.name, 'Remote Shop');
    expect((await db.transactions.getById('remote-sale-1'))?.syncStatus, 'synced');
    expect(await db.outbox.getLastSyncedAt(), now);

    // Create a local pending edit on c1 and verify server change does NOT overwrite it
    await db.customers.update(c1.copyWith(name: 'Pending Local Name'));
    final later = now.add(const Duration(minutes: 5));
    api.onUpload = (ops) => ops
        .map(
          (o) => OperationAckResult(
            operationId: o.operationId,
            entityId: o.entityId,
            status: 'rejected',
            serverAckAt: later,
            detail: 'Simulated temporary failure',
          ),
        )
        .toList();
    api.nextChanges = RemoteChangesPayload(
      customers: [
        {
          'id': c1.id,
          'name': 'Stale Server Name',
          'phone': c1.phone,
          'address': '',
          'total_credit': 200.0,
          'total_paid': 0.0,
          'outstanding_balance': 200.0,
          'notes': '',
          'version': 5,
          'created_at': now.toIso8601String(),
          'updated_at': later.toIso8601String(),
        },
      ],
      products: [],
      sales: [
        {
          'id': 'bad-sale-1',
          'customer_id': 'remote-cust-1',
          'tx_type': 'unsupported_type',
          'total_amount': 10.0,
          'payment_amount': 0.0,
          'created_at': later.toIso8601String(),
        },
      ],
      payments: [],
      stockMovements: [],
      serverTime: later,
    );

    final res2 = await sync.synchronize();
    expect((await db.customers.getById(c1.id))!.name, 'Pending Local Name');
    // Unsupported tx_type error is reported and prevents advancing lastSyncedAt
    expect(res2.message, contains('error'));
    expect(await db.outbox.getLastSyncedAt(), now);
  });

  testWidgets('Narrow mobile (320px) Billing & Payments render without RenderFlex overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final ws = await tester.runAsync(() => _makeWorkspace('p1_narrow_mobile'));
    await tester.runAsync(() async {
      await ws!.addCustomer(
        name: 'Sri Venkateshwara Wholesale Provision Store',
        phone: '+919988776655',
        openingBalance: 12500.0,
      );
      await ws.addProduct(
        name: 'Basmati Rice (25kg)',
        sku: 'R-25',
        category: 'Grains',
        price: 1850.0,
        stockQty: 20,
        lowStockThreshold: 5,
        unit: 'bag',
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: VyaPoraTheme.light(),
        home: Scaffold(body: BillingScreen(workspace: ws!, isDesktop: false)),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      MaterialApp(
        theme: VyaPoraTheme.light(),
        home: Scaffold(body: PaymentsScreen(workspace: ws, isDesktop: false)),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
