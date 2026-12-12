import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:vyapora/data/local/vyapora_db_indexeddb.dart';
import 'package:vyapora/domain/models/phase2_models.dart';

void main() {
  test('Empty database initializes cleanly on first install', () async {
    final db = IndexedDbVyaporaDatabase(
      dbName: 'empty_test',
      idbFactory: newIdbFactoryMemory(),
    );
    await db.init();

    expect(await db.customers.getAll(), isEmpty);
    expect(await db.inventory.getAll(), isEmpty);
    expect(await db.transactions.getAll(), isEmpty);
    expect(await db.history.getHistory(), isEmpty);

    final summary = await db.transactions.getDashboardSummary();
    expect(summary.totalSales, 0);
    expect(summary.totalCustomers, 0);
    expect(summary.totalProducts, 0);
    await db.close();
  });

  test('Persistence across close/reopen + CRUD + atomic sale/payment + preserved history', () async {
    final sharedFactory = newIdbFactoryMemory();
    var db = IndexedDbVyaporaDatabase(
      dbName: 'vyapora_persist_test',
      idbFactory: sharedFactory,
    );
    await db.init();

    // 1. Add customer offline & prevent duplicate phone
    final customer = await db.customers.add(
      name: 'Asha Traders',
      phone: '+91 98201 11223',
      address: 'Market Road',
      openingBalance: 100.0,
    );
    await expectLater(
      db.customers.add(name: 'Duplicate', phone: '+91 98201 11223'),
      throwsStateError,
    );

    // 2. Add and edit inventory item
    final product = await db.inventory.add(
      name: 'Basmati Rice',
      sku: 'RICE-01',
      category: 'Grains',
      sellingPrice: 1000.0,
      purchasePrice: 820.0,
      currentStock: 10,
      lowStockThreshold: 5,
      unit: 'bag',
    );
    final updatedProd = await db.inventory.update(
      product.copyWith(name: 'Basmati Rice Premium'),
    );
    expect(updatedProd.name, 'Basmati Rice Premium');

    // 3. Record partial-payment sale (total 2000, paid 500 -> credit 1500)
    await db.transactions.recordSale(
      customer: customer,
      items: [BillLineItem(product: updatedProd, quantity: 2)],
      paymentMode: 'partial',
      paidAmount: 500.0,
    );

    final afterSaleProd = await db.inventory.getById(product.id);
    expect(afterSaleProd?.stockQty, 8);

    final afterSaleCust = await db.customers.getById(customer.id);
    expect(afterSaleCust?.outstandingBalance, 1600.0);

    // 4. Record payment of 600 -> outstanding becomes 1000
    await db.payments.recordPayment(
      customer: afterSaleCust!,
      amount: 600.0,
      paymentMethod: 'upi',
    );
    final afterPayCust = await db.customers.getById(customer.id);
    expect(afterPayCust?.outstandingBalance, 1000.0);

    // 5. Save settings
    await db.settings.save(
      MerchantSettings.defaults.copyWith(businessName: 'Asha Kirana'),
    );

    // 6. Close and reopen database to verify restart persistence
    await db.close();
    db = IndexedDbVyaporaDatabase(
      dbName: 'vyapora_persist_test',
      idbFactory: sharedFactory,
    );
    await db.init();

    final persistedCustomers = await db.customers.getAll(query: 'Asha');
    expect(persistedCustomers.length, 1);
    expect(persistedCustomers.first.outstandingBalance, 1000.0);

    final persistedProducts = await db.inventory.getAll(query: 'Basmati');
    expect(persistedProducts.length, 1);
    expect(persistedProducts.first.stockQty, 8);

    final summary = await db.transactions.getDashboardSummary();
    expect(summary.totalSales, 2000.0);
    expect(summary.totalPaymentsCollected, 1100.0);
    expect(summary.totalOutstandingCredit, 1000.0);

    final loadedSettings = await db.settings.load();
    expect(loadedSettings.businessName, 'Asha Kirana');

    // 7. Delete customer & product, confirm transaction history is preserved
    final historyBeforeDelete = await db.history.getHistory();
    expect(historyBeforeDelete.isNotEmpty, isTrue);

    await db.customers.delete(customer.id);
    await db.inventory.delete(product.id);

    expect(await db.customers.getAll(), isEmpty);
    expect(await db.inventory.getAll(), isEmpty);

    final historyAfterDelete = await db.history.getHistory();
    expect(historyAfterDelete.length, greaterThan(historyBeforeDelete.length));
    await db.close();
  });
}

