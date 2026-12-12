import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:vyapora/data/local/vyapora_db_indexeddb.dart';
import 'package:vyapora/domain/models/phase2_models.dart';
import 'package:vyapora/domain/services/billing_service.dart';
import 'package:vyapora/domain/services/dashboard_service.dart';
import 'package:vyapora/domain/services/inventory_service.dart';
import 'package:vyapora/domain/services/ledger_service.dart';
import 'package:vyapora/domain/services/payment_service.dart';
import 'package:vyapora/domain/services/transaction_history_service.dart';

void main() {
  Future<IndexedDbVyaporaDatabase> createDb(String name) async {
    final db = IndexedDbVyaporaDatabase(
      dbName: name,
      idbFactory: newIdbFactoryMemory(),
    );
    await db.init();
    return db;
  }

  group('Ledger tests', () {
    test('Credit sale -> partial payment -> remaining payment updates balance accurately', () async {
      final db = await createDb('ledger_test');
      final billing = BillingService(db);
      final payment = PaymentService(db);
      final ledger = LedgerService(db);
      final inv = InventoryService(db);

      final cust = await db.customers.add(
        name: 'Asha Traders',
        phone: '+91 98201 11223',
      );
      final prod = await inv.addProduct(
        name: 'Rice Bag',
        sku: 'R-01',
        category: 'Grains',
        sellingPrice: 1200.50,
        currentStock: 10,
        lowStockThreshold: 3,
        unit: 'bag',
      );

      // 1. Credit sale of 1200.50
      await billing.createBill(
        customerId: cust.id,
        items: [BillLineItem(product: prod, quantity: 1)],
        paymentMode: 'credit',
        enteredPaidAmount: 0.0,
      );
      var view = await ledger.getCustomerLedger(cust.id);
      expect(view.totalCredit, 1200.50);
      expect(view.totalPayments, 0.0);
      expect(view.outstandingBalance, 1200.50);

      // 2. Partial payment of 500.25
      await payment.recordPayment(
        customerId: cust.id,
        amount: 500.25,
        paymentMethod: 'upi',
      );
      view = await ledger.getCustomerLedger(cust.id);
      expect(view.totalPayments, 500.25);
      expect(view.outstandingBalance, 700.25);

      // 3. Remaining payment of 700.25
      await payment.recordPayment(
        customerId: cust.id,
        amount: 700.25,
        paymentMethod: 'cash',
      );
      view = await ledger.getCustomerLedger(cust.id);
      expect(view.totalPayments, 1200.50);
      expect(view.outstandingBalance, 0.0);
      expect(view.transactions.length, 3);

      await db.close();
    });
  });

  group('Billing tests', () {
    test('Single & multi-product bills, stock deduction, credit vs cash classification', () async {
      final db = await createDb('billing_test');
      final billing = BillingService(db);
      final inv = InventoryService(db);
      final dashboard = DashboardService(db);

      final cust = await db.customers.add(
        name: 'Kiran Store',
        phone: '+91 97654 33445',
      );
      final p1 = await inv.addProduct(
        name: 'Oil 1L',
        sku: 'O-01',
        category: 'Oils',
        sellingPrice: 149.99,
        currentStock: 10,
        lowStockThreshold: 3,
        unit: 'bottle',
      );
      final p2 = await inv.addProduct(
        name: 'Dal 1kg',
        sku: 'D-01',
        category: 'Pulses',
        sellingPrice: 80.01,
        currentStock: 10,
        lowStockThreshold: 3,
        unit: 'pack',
      );

      // 1. Single product cash sale (149.99 * 2 = 299.98)
      await billing.createBill(
        customerId: cust.id,
        items: [BillLineItem(product: p1, quantity: 2)],
        paymentMode: 'cash',
        enteredPaidAmount: 299.98,
      );
      expect((await db.inventory.getById(p1.id))?.stockQty, 8);
      // Cash sale must NOT increase outstanding credit
      expect((await db.customers.getById(cust.id))?.outstandingBalance, 0.0);

      // 2. Multi-product credit sale (149.99 + 80.01 * 2 = 310.01)
      await billing.createBill(
        customerId: cust.id,
        items: [
          BillLineItem(product: p1, quantity: 1),
          BillLineItem(product: p2, quantity: 2),
        ],
        paymentMode: 'credit',
        enteredPaidAmount: 0.0,
      );
      expect((await db.inventory.getById(p1.id))?.stockQty, 7);
      expect((await db.inventory.getById(p2.id))?.stockQty, 8);
      expect((await db.customers.getById(cust.id))?.outstandingBalance, 310.01);

      // Dashboard must classify cash received (299.98) separately from credit sales
      final analytics = await dashboard.loadAnalytics();
      expect(analytics.summary.totalSales, 609.99);
      expect(analytics.summary.totalPaymentsCollected, 299.98);
      expect(analytics.summary.totalOutstandingCredit, 310.01);

      await db.close();
    });
  });

  group('Payment tests', () {
    test('Partial/full payments work and invalid/overpayment amounts are rejected', () async {
      final db = await createDb('payment_test');
      final payment = PaymentService(db);

      final cust = await db.customers.add(
        name: 'Meera',
        phone: '+91 99112 77889',
        openingBalance: 500.0,
      );

      await expectLater(
        payment.recordPayment(
          customerId: cust.id,
          amount: 0.0,
          paymentMethod: 'cash',
        ),
        throwsArgumentError,
      );
      await expectLater(
        payment.recordPayment(
          customerId: cust.id,
          amount: 500.01,
          paymentMethod: 'upi',
        ),
        throwsArgumentError,
      );

      await payment.recordPayment(
        customerId: cust.id,
        amount: 200.0,
        paymentMethod: 'cash',
      );
      expect((await db.customers.getById(cust.id))?.outstandingBalance, 300.0);

      await payment.recordPayment(
        customerId: cust.id,
        amount: 300.0,
        paymentMethod: 'upi',
      );
      expect((await db.customers.getById(cust.id))?.outstandingBalance, 0.0);

      await db.close();
    });
  });

  group('Inventory tests', () {
    test('Add/reduce stock, prevent negative stock, reject insufficient sale, low-stock alerts', () async {
      final db = await createDb('inventory_test');
      final inv = InventoryService(db);
      final billing = BillingService(db);

      final cust = await db.customers.add(
        name: 'Suresh',
        phone: '+91 98111 45678',
      );
      final prod = await inv.addProduct(
        name: 'Atta 10kg',
        sku: 'A-10',
        category: 'Flour',
        sellingPrice: 440.0,
        currentStock: 5,
        lowStockThreshold: 4,
        unit: 'bag',
      );

      await inv.adjustStock(productId: prod.id, deltaQty: 3, reason: 'Restock');
      expect((await db.inventory.getById(prod.id))?.stockQty, 8);

      await inv.adjustStock(productId: prod.id, deltaQty: -4, reason: 'Damage');
      expect((await db.inventory.getById(prod.id))?.stockQty, 4);

      // Low-stock alert triggered at threshold 4
      final alerts = await inv.getLowStockAlerts();
      expect(alerts.length, 1);

      // Prevent negative stock adjustment
      await expectLater(
        inv.adjustStock(productId: prod.id, deltaQty: -5, reason: 'Invalid'),
        throwsStateError,
      );

      // Reject sale with insufficient stock
      await expectLater(
        billing.createBill(
          customerId: cust.id,
          items: [BillLineItem(product: prod, quantity: 6)],
          paymentMode: 'cash',
          enteredPaidAmount: 2640.0,
        ),
        throwsStateError,
      );
      expect((await db.inventory.getById(prod.id))?.stockQty, 4);

      await db.close();
    });
  });

  group('Integrity tests', () {
    test('Failed multi-item bill leaves zero partial updates, history preserved, duplicates prevented', () async {
      final db = await createDb('integrity_test');
      final inv = InventoryService(db);
      final billing = BillingService(db);
      final payment = PaymentService(db);
      final history = TransactionHistoryService(db);

      final cust = await db.customers.add(
        name: 'Integrity Buyer',
        phone: '+91 90000 12345',
      );
      final p1 = await inv.addProduct(
        name: 'Item A',
        sku: 'IA',
        category: 'General',
        sellingPrice: 100.0,
        currentStock: 10,
        lowStockThreshold: 2,
        unit: 'unit',
      );
      final p2 = await inv.addProduct(
        name: 'Item B',
        sku: 'IB',
        category: 'General',
        sellingPrice: 200.0,
        currentStock: 1,
        lowStockThreshold: 2,
        unit: 'unit',
      );

      // 1. Multi-item bill fails on p2 (qty 2 > stock 1): p1 stock & customer must stay untouched
      await expectLater(
        billing.createBill(
          customerId: cust.id,
          items: [
            BillLineItem(product: p1, quantity: 3),
            BillLineItem(product: p2, quantity: 2),
          ],
          paymentMode: 'credit',
          enteredPaidAmount: 0.0,
        ),
        throwsStateError,
      );
      expect((await db.inventory.getById(p1.id))?.stockQty, 10);
      expect((await db.inventory.getById(p2.id))?.stockQty, 1);
      expect((await db.customers.getById(cust.id))?.outstandingBalance, 0.0);

      // 2. Duplicate submission protection on billing & payment
      final bill1 = await billing.createBill(
        customerId: cust.id,
        items: [BillLineItem(product: p1, quantity: 2)],
        paymentMode: 'credit',
        enteredPaidAmount: 0.0,
        submissionId: 'dup-bill-key',
      );
      final bill2 = await billing.createBill(
        customerId: cust.id,
        items: [BillLineItem(product: p1, quantity: 2)],
        paymentMode: 'credit',
        enteredPaidAmount: 0.0,
        submissionId: 'dup-bill-key',
      );
      expect(bill1.id, bill2.id);
      expect((await db.inventory.getById(p1.id))?.stockQty, 8);
      expect((await db.customers.getById(cust.id))?.outstandingBalance, 200.0);

      final pay1 = await payment.recordPayment(
        customerId: cust.id,
        amount: 50.0,
        paymentMethod: 'cash',
        submissionId: 'dup-pay-key',
      );
      final pay2 = await payment.recordPayment(
        customerId: cust.id,
        amount: 50.0,
        paymentMethod: 'cash',
        submissionId: 'dup-pay-key',
      );
      expect(pay1.id, pay2.id);
      expect((await db.customers.getById(cust.id))?.outstandingBalance, 150.0);

      // 3. Reversal preserves original record & creates audit trail
      await history.reverseTransaction(
        transactionId: bill1.id,
        reason: 'Customer cancelled order',
      );
      final allTxs = await history.getTransactions();
      expect(allTxs.any((t) => t.id == bill1.id), isTrue);
      expect(allTxs.any((t) => t.txType == LocalTxType.reversal), isTrue);
      final audit = await history.getAuditTrail(relatedTransactionId: bill1.id);
      expect(audit.any((a) => a.actionType == 'transaction_reversed'), isTrue);

      await db.close();
    });
  });
}

