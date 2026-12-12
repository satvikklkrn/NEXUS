import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:vyapora/data/local/vyapora_db_indexeddb.dart';
import 'package:vyapora/domain/models/phase2_models.dart';
import 'package:vyapora/domain/models/sync_models.dart';
import 'package:vyapora/domain/repositories/merchant_repositories.dart';
import 'package:vyapora/domain/services/backup_service.dart';
import 'package:vyapora/domain/services/billing_service.dart';
import 'package:vyapora/domain/services/inventory_service.dart';
import 'package:vyapora/domain/services/payment_service.dart';
import 'package:vyapora/domain/services/transaction_history_service.dart';

class _FailingRestoreDb implements VyaporaDatabase {
  _FailingRestoreDb(this.inner);
  final VyaporaDatabase inner;

  @override
  CustomerRepository get customers => inner.customers;
  @override
  InventoryRepository get inventory => inner.inventory;
  @override
  TransactionRepository get transactions => inner.transactions;
  @override
  PaymentRepository get payments => inner.payments;
  @override
  HistoryRepository get history => inner.history;
  @override
  SettingsRepository get settings => inner.settings;
  @override
  OutboxRepository get outbox => inner.outbox;
  @override
  ConflictRepository get conflicts => inner.conflicts;
  @override
  SupplierRepository get suppliers => inner.suppliers;
  @override
  TeamRepository get team => inner.team;
  @override
  Future<void> init() => inner.init();
  @override
  Future<void> close() => inner.close();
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
  }) =>
      inner.applyRemoteChanges(
        customers: customers,
        products: products,
        sales: sales,
        payments: payments,
        stockMovements: stockMovements,
        suppliers: suppliers,
        supplierTransactions: supplierTransactions,
        teamMembers: teamMembers,
        merchantSettings: merchantSettings,
      );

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
    throw StateError('Simulated disk write failure during restore');
  }
}

void main() {
  test('Full backup includes all entities, preserves IDs & relationships, and avoids duplicate outbox uploads', () async {
    final srcDb = IndexedDbVyaporaDatabase(
      dbName: 'p4_backup_src',
      idbFactory: newIdbFactoryMemory(),
    );
    await srcDb.init();

    final cust = await srcDb.customers.add(
      name: 'Ramesh Traders',
      phone: '+91 98450 11122',
      address: 'MG Road',
    );
    final sup = await srcDb.suppliers.add(
      name: 'Karnataka Mills',
      phone: '+91 99001 22334',
      address: 'APMC',
    );
    await srcDb.suppliers.recordPurchase(
      supplierId: sup.id,
      amount: 5000.0,
      paymentMethod: 'credit',
      notes: 'Rice lot',
    );
    final prod = await InventoryService(srcDb).addProduct(
      name: 'Basmati Rice',
      sku: 'BR-25',
      category: 'Grains',
      sellingPrice: 1800.0,
      purchasePrice: 1500.0,
      currentStock: 20,
      lowStockThreshold: 5,
      unit: 'bag',
    );
    final bill = await BillingService(srcDb).createBill(
      customerId: cust.id,
      items: [BillLineItem(product: prod, quantity: 2)],
      paymentMode: 'credit',
      enteredPaidAmount: 0.0,
      notes: 'Credit bill',
    );
    await PaymentService(srcDb).recordPayment(
      customerId: cust.id,
      amount: 1000.0,
      paymentMethod: 'upi',
      notes: 'Partial UPI',
    );
    await InventoryService(srcDb).adjustStock(
      productId: prod.id,
      deltaQty: 5,
      reason: 'Restock',
    );
    await TransactionHistoryService(srcDb).reverseTransaction(
      transactionId: bill.id,
      reason: 'Duplicate entry',
    );
    await srcDb.team.inviteMember(
      name: 'Anil',
      phone: '+91 97410 55555',
      role: 'Staff',
      relationship: 'Staff',
      deviceName: 'Counter Phone',
      canManageFinance: false,
      canManageSettings: false,
    );
    await srcDb.settings.save(
      MerchantSettings.defaults.copyWith(
        businessName: 'Ramesh Kirana Store',
        languageCode: 'kn',
        isDarkMode: true,
        lastBackupAt: DateTime.utc(2026, 12, 12, 10, 0),
      ),
    );

    final jsonBackup = await BackupService(srcDb).buildJsonBackup();
    final validated = BackupService(srcDb).validateAndParseBackup(jsonBackup);

    expect(validated.preview.backupVersion, BackupService.currentBackupVersion);
    expect(validated.preview.businessName, 'Ramesh Kirana Store');
    expect(validated.preview.customersCount, 1);
    expect(validated.preview.suppliersCount, 1);
    expect(validated.preview.supplierTransactionsCount, 1);
    expect(validated.preview.productsCount, 1);
    expect(validated.preview.transactionsCount, 5); // init stock + sale + payment + adjust + reversal
    expect(validated.preview.historyCount, greaterThanOrEqualTo(5));
    expect(validated.preview.teamMembersCount, 1);

    // Restore into a fresh DB
    final dstDb = IndexedDbVyaporaDatabase(
      dbName: 'p4_backup_dst',
      idbFactory: newIdbFactoryMemory(),
    );
    await dstDb.init();

    final result = await BackupService(dstDb).restoreFromJson(jsonBackup);
    expect(result.customersRestored, 1);
    expect(result.suppliersRestored, 1);
    expect(result.supplierTransactionsRestored, 1);
    expect(result.productsRestored, 1);
    expect(result.transactionsRestored, 5);
    expect(result.teamMembersRestored, 1);
    expect(result.settingsRestored, isTrue);

    // IDs and relationships are preserved
    final restoredCust = await dstDb.customers.getById(cust.id);
    expect(restoredCust, isNotNull);
    expect(restoredCust!.name, 'Ramesh Traders');
    final restoredSupTxs = await dstDb.suppliers.getTransactions(supplierId: sup.id);
    expect(restoredSupTxs.length, 1);
    final restoredSettings = await dstDb.settings.load();
    expect(restoredSettings.businessName, 'Ramesh Kirana Store');
    expect(restoredSettings.languageCode, 'kn');
    expect(restoredSettings.isDarkMode, isTrue);

    // Restored records MUST NOT enqueue duplicate outbox operations
    expect(await dstDb.outbox.getAll(), isEmpty);

    await srcDb.close();
    await dstDb.close();
  });

  test('Restore with existing data skips duplicates in merge mode and replaces in replace mode', () async {
    final srcDb = IndexedDbVyaporaDatabase(
      dbName: 'p4_merge_src',
      idbFactory: newIdbFactoryMemory(),
    );
    await srcDb.init();
    final c1 = await srcDb.customers.add(name: 'Backup Customer', phone: '+91 90000 11111');
    final jsonBackup = await BackupService(srcDb).buildJsonBackup();

    final dstDb = IndexedDbVyaporaDatabase(
      dbName: 'p4_merge_dst',
      idbFactory: newIdbFactoryMemory(),
    );
    await dstDb.init();
    await dstDb.customers.add(name: 'Existing Local Customer', phone: '+91 90000 22222');

    // Merge mode: adds c1 while keeping existing customer
    final mergeRes = await BackupService(dstDb).restoreFromJson(jsonBackup, replaceExisting: false);
    expect(mergeRes.customersRestored, 1);
    expect((await dstDb.customers.getAll()).length, 2);

    // Re-running merge with same backup skips duplicate ID without overwriting
    final dupRes = await BackupService(dstDb).restoreFromJson(jsonBackup, replaceExisting: false);
    expect(dupRes.customersRestored, 0);
    expect(dupRes.skippedDuplicates, greaterThanOrEqualTo(1));
    expect((await dstDb.customers.getAll()).length, 2);

    // Replace mode: removes existing local customer and leaves only backup customer
    final replaceRes = await BackupService(dstDb).restoreFromJson(jsonBackup, replaceExisting: true);
    expect(replaceRes.customersRestored, 1);
    final afterReplace = await dstDb.customers.getAll();
    expect(afterReplace.length, 1);
    expect(afterReplace.first.id, c1.id);

    await srcDb.close();
    await dstDb.close();
  });

  test('Invalid backup files and failed restores never corrupt or discard existing data', () async {
    final db = IndexedDbVyaporaDatabase(
      dbName: 'p4_invalid_test',
      idbFactory: newIdbFactoryMemory(),
    );
    await db.init();
    await db.customers.add(name: 'Safe Customer', phone: '+91 91111 22222');

    final service = BackupService(db);

    expect(() => service.validateAndParseBackup('not json'), throwsFormatException);
    expect(
      () => service.validateAndParseBackup(jsonEncode({'app': 'OtherApp', 'backup_version': 2})),
      throwsFormatException,
    );
    expect(
      () => service.validateAndParseBackup(jsonEncode({'app': 'Vya.pora', 'backup_version': 99})),
      throwsFormatException,
    );
    expect(
      () => service.validateAndParseBackup(jsonEncode({
        'app': 'Vya.pora',
        'backup_version': 2,
        'customers': [
          {'name': 'Missing ID'}
        ],
      })),
      throwsFormatException,
    );

    // Simulate failed DB write during restore
    final validJson = await service.buildJsonBackup();
    final failingService = BackupService(_FailingRestoreDb(db));
    await expectLater(
      failingService.restoreFromJson(validJson, replaceExisting: true),
      throwsStateError,
    );

    // Existing merchant data remains completely intact
    final customers = await db.customers.getAll();
    expect(customers.length, 1);
    expect(customers.first.name, 'Safe Customer');

    await db.close();
  });
}
