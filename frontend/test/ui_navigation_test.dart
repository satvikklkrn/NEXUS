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
import 'package:vyapora/domain/models/sync_models.dart';
import 'package:vyapora/presentation/screens/home_shell.dart';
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

class _OfflineFakeApi implements SyncApiClient {
  @override
  Future<bool> checkHealth() async => false;

  @override
  Future<SyncPullResult> pullTransactions({
    required String merchantId,
    DateTime? since,
  }) async {
    return SyncPullResult(transactions: [], serverTime: DateTime.now().toUtc());
  }

  @override
  Future<SyncPushResult> pushTransactions({
    required String merchantId,
    required List<MerchantTransaction> transactions,
  }) async {
    return SyncPushResult(
      acceptedIds: [],
      duplicateIds: [],
      conflicts: [],
      serverTime: DateTime.now().toUtc(),
    );
  }

  @override
  Future<MerchantTransaction> resolveConflict({
    required String merchantId,
    required String clientTxId,
    required String strategy,
    MerchantTransaction? clientRecord,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<RemoteChangesPayload> downloadChanges({
    required String merchantId,
    DateTime? cursor,
    int limit = 100,
  }) async {
    return RemoteChangesPayload(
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
  Future<List<OperationAckResult>> uploadOperations({
    required String merchantId,
    required List<OutboxOperation> operations,
  }) async =>
      [];
}

Future<WorkspaceController> _buildWorkspace() async {
  final store = MemoryLocalStore();
  final db = IndexedDbVyaporaDatabase(
    dbName: 'ui_test_db',
    idbFactory: newIdbFactoryMemory(),
  );
  final api = _OfflineFakeApi();
  final engine = SyncEngine(
    localStore: store,
    apiClient: api,
    merchantId: 'merchant-ui-test',
  );
  final merchant = MerchantController(
    localStore: store,
    apiClient: api,
    syncEngine: engine,
    connectivity: _FakeConnectivity(),
  );
  await merchant.init();
  final workspace = WorkspaceController(
    database: db,
    merchantController: merchant,
    connectivity: _FakeConnectivity(),
  );
  await workspace.init();
  return workspace;
}

void main() {
  testWidgets('Desktop Web 7-section sidebar renders and navigates without My Plan', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final workspace = await tester.runAsync(() async {
      final w = await _buildWorkspace();
      await w.addCustomer(name: 'Ramesh', phone: '+91 98765 00001');
      await w.addProduct(
        name: 'Rice',
        sku: 'R-01',
        category: 'Grains',
        price: 500,
        stockQty: 10,
        lowStockThreshold: 3,
        unit: 'bag',
      );
      return w;
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: VyaPoraTheme.light(),
        home: HomeShell(workspace: workspace!),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Confirm exact 7 sections and no My Plan
    expect(find.text('My Plan'), findsNothing);
    expect(find.text('Ledger'), findsOneWidget);
    expect(find.text('Collection'), findsOneWidget);
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Multi Device'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);
    expect(find.text('Help & Support'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    // Confirm Simple Mode (default) shows the 5 clean everyday tabs at the top
    expect(find.widgetWithText(ChoiceChip, 'Home'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'New Bill'), findsWidgets);
    expect(find.widgetWithText(ChoiceChip, 'Collect Money'), findsWidgets);
    expect(find.widgetWithText(ChoiceChip, 'Customers'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'My Stock'), findsWidgets);

    await tester.tap(find.widgetWithText(ChoiceChip, 'New Bill'));
    await tester.pump(const Duration(milliseconds: 300));

    // Switch to Advanced Mode and confirm all 8 Ledger tabs appear
    await tester.runAsync(() => workspace.setAdvancedMode(true));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.widgetWithText(ChoiceChip, 'Dashboard'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Customer Ledger'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Billing'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Inventory'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Payments'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Reports'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'History'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Sync Center'), findsOneWidget);

    await tester.tap(find.text('Account'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.widgetWithText(ChoiceChip, 'Customer Khata'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Supplier Khata'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Download Backup'), findsOneWidget);

    await tester.tap(find.text('Collection'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Payment Collection'), findsOneWidget);

    await tester.tap(find.text('Multi Device'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Multi-Device & Team Access'), findsOneWidget);

    await tester.tap(find.text('Help & Support'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Help & Support Centre'), findsOneWidget);
  });

  testWidgets('Mobile Android layout renders bottom nav and drawer without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final workspace = await tester.runAsync(_buildWorkspace);
    await tester.pumpWidget(
      MaterialApp(
        theme: VyaPoraTheme.light(),
        home: HomeShell(workspace: workspace!),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Quick Actions'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Home'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'New Bill'), findsWidgets);

    await tester.tap(find.text('Menu'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Help & Support'), findsOneWidget);
    expect(find.text('My Plan'), findsNothing);
    // Sidebar drawer no longer has nested Ledger sub-items
    expect(find.widgetWithText(ListTile, 'Customer Khata'), findsNothing);
  });
}
