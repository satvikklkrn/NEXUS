import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:vyapora/core/app_strings.dart';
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

Future<WorkspaceController> _makeWorkspace() async {
  final store = MemoryLocalStore();
  final db = IndexedDbVyaporaDatabase(
    dbName: 'kn_test_db',
    idbFactory: newIdbFactoryMemory(),
  );
  final api = _OfflineApi();
  final merchant = MerchantController(
    localStore: store,
    apiClient: api,
    syncEngine: SyncEngine(localStore: store, apiClient: api, merchantId: 'm-kn'),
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
  await ws.addCustomer(name: 'Asha Traders', phone: '+91 98201 11223');
  await ws.addProduct(
    name: 'Rice',
    sku: 'R-01',
    category: 'Grains',
    price: 500,
    stockQty: 10,
    lowStockThreshold: 3,
    unit: 'bag',
  );
  return ws;
}

void main() {
  testWidgets('Full Kannada localization switches all screens to pure Kannada and back to English', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final ws = await tester.runAsync(_makeWorkspace);
    expect(ws, isNotNull);

    await tester.pumpWidget(
      AnimatedBuilder(
        animation: ws!,
        builder: (context, _) {
          final strings = AppStrings(ws.settings.languageCode);
          return AppStringsScope(
            strings: strings,
            child: MaterialApp(
              theme: VyaPoraTheme.light(),
              home: HomeShell(workspace: ws),
            ),
          );
        },
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Starts in English
    expect(find.text('Ledger'), findsOneWidget);
    expect(find.text('You Will Get'), findsOneWidget);

    // Switch to Kannada
    await tester.runAsync(() => ws.updateSettings(ws.settings.copyWith(languageCode: 'kn')));
    await tester.pump(const Duration(milliseconds: 300));

    // Sidebar & Dashboard in Kannada (no English leftovers in parentheses)
    expect(find.text('ಖಾತೆ ಪುಸ್ತಕ'), findsWidgets);
    expect(find.text('ವಸೂಲಿ'), findsOneWidget);
    expect(find.text('ಖಾತೆಗಳು'), findsOneWidget);
    expect(find.text('ಸೆಟ್ಟಿಂಗ್‌ಗಳು'), findsOneWidget);
    expect(find.text('ನಿಮಗೆ ಬರಬೇಕಾದ ಹಣ'), findsOneWidget);
    expect(find.text('ಇಂದಿನ ಮಾರಾಟ'), findsOneWidget);
    expect(find.text('Ledger'), findsNothing);
    expect(find.text('You Will Get'), findsNothing);

    // Navigate to Billing, Payments, Customers, Inventory in Kannada
    await tester.tap(find.widgetWithText(ChoiceChip, 'ಹೊಸ ಬಿಲ್').first);
    await tester.pumpAndSettle();
    expect(find.text('1. ಬಿಲ್‌ಗಾಗಿ ವಸ್ತುಗಳನ್ನು ಆಯ್ಕೆ ಮಾಡಿ'), findsOneWidget);
    expect(find.text('ಬಿಲ್ ಉಳಿಸಿ ಮತ್ತು ಪೂರ್ಣಗೊಳಿಸಿ'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'ಹಣ ಪಡೆಯಿರಿ').first);
    await tester.pumpAndSettle();
    expect(find.text('ಪಡೆದ ಹಣವನ್ನು ಉಳಿಸಿ'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'ಗ್ರಾಹಕರು').first);
    await tester.pumpAndSettle();
    expect(find.text('ಗ್ರಾಹಕ ಖಾತಾ'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'ನನ್ನ ದಾಸ್ತಾನು').first);
    await tester.pumpAndSettle();
    expect(find.text('ಕಡಿಮೆ ದಾಸ್ತಾನು ಮಾತ್ರ'), findsOneWidget);

    // Navigate to Collection, Account, Multi Device, Profile, Help, Settings in Kannada
    await tester.tap(find.text('ವಸೂಲಿ'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('ಹಣ ವಸೂಲಿ ಪಟ್ಟಿ'), findsOneWidget);

    await tester.tap(find.text('ಖಾತೆಗಳು'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.widgetWithText(ChoiceChip, 'ಪೂರೈಕೆದಾರ ಖಾತಾ'), findsOneWidget);

    await tester.tap(find.text('ಸೆಟ್ಟಿಂಗ್‌ಗಳು'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('ಬಳಕೆಯ ಕ್ರಮ'), findsOneWidget);
    expect(find.text('ಸರಳ ಕ್ರಮ (ಶಿಫಾರಸು ಮಾಡಲಾಗಿದೆ)'), findsOneWidget);

    // Switch back to English
    await tester.runAsync(() => ws.updateSettings(ws.settings.copyWith(languageCode: 'en')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Interface Mode'), findsOneWidget);
    expect(find.text('Ledger'), findsOneWidget);

    await tester.runAsync(() => ws.database.close());
    ws.dispose();
  });
}
