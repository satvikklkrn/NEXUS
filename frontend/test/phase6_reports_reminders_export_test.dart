import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:vyapora/data/local/vyapora_db_indexeddb.dart';
import 'package:vyapora/data/remote/sync_api_client.dart';
import 'package:vyapora/domain/models/merchant_transaction.dart';
import 'package:vyapora/domain/models/phase2_models.dart';
import 'package:vyapora/domain/models/sync_models.dart';
import 'package:vyapora/domain/services/billing_service.dart';
import 'package:vyapora/domain/services/inventory_service.dart';
import 'package:vyapora/domain/services/payment_service.dart';
import 'package:vyapora/domain/services/reminder_service.dart';
import 'package:vyapora/domain/services/report_export_service.dart';
import 'package:vyapora/domain/services/reports_service.dart';
import 'package:vyapora/domain/services/sync_service.dart';
import 'package:vyapora/presentation/widgets/payment_reminder_dialog.dart';

class _FakeSyncServer implements SyncApiClient {
  bool online = false;

  @override
  Future<bool> checkHealth() async => online;

  @override
  Future<List<OperationAckResult>> uploadOperations({
    required String merchantId,
    required List<OutboxOperation> operations,
  }) async {
    final now = DateTime.now().toUtc();
    return operations
        .map(
          (o) => OperationAckResult(
            operationId: o.operationId,
            entityId: o.entityId,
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
  Future<EntityConflictRecord> resolveEntityConflict({
    required String merchantId,
    required String conflictId,
    required String strategy,
  }) =>
      throw UnimplementedError();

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
}

void main() {
  Future<IndexedDbVyaporaDatabase> createDb(String name) async {
    final db = IndexedDbVyaporaDatabase(
      dbName: name,
      idbFactory: newIdbFactoryMemory(),
    );
    await db.init();
    return db;
  }

  test('Daily & Monthly reports separate cash vs credit and compute totals accurately', () async {
    final db = await createDb('daily_monthly_report_test');
    final inv = InventoryService(db);
    final billing = BillingService(db);
    final payment = PaymentService(db);
    final reports = ReportsService(db);

    final cust1 = await db.customers.add(name: 'Asha', phone: '+919820111223');
    final cust2 = await db.customers.add(name: 'Kiran', phone: '+919765433445');
    final prod = await inv.addProduct(
      name: 'Rice',
      sku: 'R-1',
      category: 'Grains',
      sellingPrice: 500.0,
      currentStock: 20,
      lowStockThreshold: 5,
      unit: 'bag',
    );

    // Cash sale: 1000
    await billing.createBill(
      customerId: cust1.id,
      items: [BillLineItem(product: prod, quantity: 2)],
      paymentMode: 'cash',
      enteredPaidAmount: 1000.0,
    );
    // Partial credit sale: total 1500, paid 500 -> credit 1000
    await billing.createBill(
      customerId: cust2.id,
      items: [BillLineItem(product: prod, quantity: 3)],
      paymentMode: 'partial',
      enteredPaidAmount: 500.0,
    );
    // Payment collected: 300
    await payment.recordPayment(
      customerId: cust2.id,
      amount: 300.0,
      paymentMethod: 'upi',
    );

    final now = DateTime.now();
    final daily = await reports.getDailyReport(now);
    expect(daily.totalSales, 2500.0);
    expect(daily.cashSales, 1500.0);
    expect(daily.creditSales, 1000.0);
    expect(daily.paymentsReceived, 1800.0); // 1000 + 500 + 300 (excludes unpaid 700 credit)
    expect(daily.customersServed, 2);
    expect(daily.productsSold, 5);
    expect(daily.outstandingCredit, 700.0);

    final monthly = await reports.getMonthlyReport(now.year, now.month);
    expect(monthly.totalSales, 2500.0);
    expect(monthly.totalPaymentsCollected, 1800.0);
    expect(monthly.salesCount, 2);
    expect(monthly.paymentsCount, 1);
    expect(monthly.salesChangePercent, isNull); // no previous month data

    // Customer outstanding sorting
    final sorted = await reports.getCustomerOutstandingReport(onlyWithBalance: true);
    expect(sorted.length, 1);
    expect(sorted.first.name, 'Kiran');
    expect(sorted.first.outstandingBalance, 700.0);

    await db.close();
  });

  test('Inventory report omits valuation when cost data is missing and computes when present', () async {
    final db = await createDb('inv_report_test');
    final inv = InventoryService(db);
    final reports = ReportsService(db);

    await inv.addProduct(
      name: 'NoCostItem',
      sku: 'NC-1',
      category: 'General',
      sellingPrice: 100.0,
      currentStock: 3,
      lowStockThreshold: 5,
      unit: 'unit',
    );
    var rep = await reports.getInventoryReport();
    expect(rep.costValuation, isNull);
    expect(rep.lowStockProducts.length, 1);

    await inv.addProduct(
      name: 'CostedItem',
      sku: 'C-1',
      category: 'General',
      sellingPrice: 150.0,
      purchasePrice: 100.0,
      currentStock: 4,
      lowStockThreshold: 2,
      unit: 'unit',
    );
    rep = await reports.getInventoryReport();
    expect(rep.costValuation, 400.0);
    expect(rep.costedProductCount, 1);

    await db.close();
  });

  test('Reminder service generates EN/HI/KN drafts without creating payments', () async {
    final db = await createDb('reminder_test');
    final cust = await db.customers.add(
      name: 'Ramesh',
      phone: '+919811145678',
      openingBalance: 1250.0,
    );
    const reminder = ReminderService();
    final en = reminder.generateDraft(
      customer: cust,
      language: ReminderLanguage.english,
      merchantName: 'Sharma Store',
    );
    final hi = reminder.generateDraft(
      customer: cust,
      language: ReminderLanguage.hindi,
    );
    final kn = reminder.generateDraft(
      customer: cust,
      language: ReminderLanguage.kannada,
    );
    expect(en, contains('1,250'));
    expect(en, contains('Sharma Store'));
    expect(hi, contains('Ramesh'));
    expect(kn, contains('Ramesh'));

    // Generating reminders must not create any payment transaction
    expect(await db.payments.getPayments(), isEmpty);
    await db.close();
  });

  testWidgets('PaymentReminderDialog allows editing & copying without creating payment', (tester) async {
    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall methodCall) async {
        if (methodCall.method == 'Clipboard.setData') {
          copiedText = (methodCall.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );

    final now = DateTime.now().toUtc();
    final cust = Customer(
      id: 'c1',
      name: 'Sita',
      phone: '+919000011111',
      outstandingBalance: 850.0,
      totalCreditGiven: 850.0,
      totalPaid: 0.0,
      createdAt: now,
      updatedAt: now,
      lastActivityAt: now,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PaymentReminderDialog(
            customer: cust,
            merchantName: 'Vya.pora Mart',
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'Custom reminder for Sita ₹850');
    await tester.tap(find.text('Copy'));
    await tester.pump();

    expect(copiedText, 'Custom reminder for Sita ₹850');
  });

  test('CSV and PDF export handle populated and empty reports', () async {
    const exporter = ReportExportService();
    const emptyTable = ReportExportTable(
      title: 'Sales Report',
      dateRangeLabel: 'Today',
      summaryPairs: [('Total Sales', '₹0.00')],
      headers: ['Timestamp', 'Customer', 'Amount'],
      rows: [],
    );

    final csv = exporter.buildCsv(emptyTable);
    expect(csv, contains('Vya.pora'));
    expect(csv, contains('No records for selected period'));

    final pdfBytes = await exporter.buildPdf(emptyTable);
    expect(pdfBytes.length, greaterThan(100));
    expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
  });

  test('Offline reports count pending ops once and remain consistent after sync', () async {
    final db = await createDb('offline_sync_report_test');
    final server = _FakeSyncServer(); // offline initially
    final inv = InventoryService(db);
    final billing = BillingService(db);
    final reports = ReportsService(db);

    final cust = await db.customers.add(name: 'Offline Buyer', phone: '+919999900000');
    final prod = await inv.addProduct(
      name: 'Tea',
      sku: 'T-1',
      category: 'Beverages',
      sellingPrice: 200.0,
      currentStock: 10,
      lowStockThreshold: 2,
      unit: 'pack',
    );
    await billing.createBill(
      customerId: cust.id,
      items: [BillLineItem(product: prod, quantity: 3)],
      paymentMode: 'credit',
      enteredPaidAmount: 0.0,
    );

    final offlineDaily = await reports.getDailyReport(DateTime.now());
    expect(offlineDaily.totalSales, 600.0);
    expect(offlineDaily.hasPendingSync, isTrue);
    expect(offlineDaily.pendingSyncCount, 3);

    // Reconnect and sync
    server.online = true;
    final sync = SyncService(database: db, apiClient: server, merchantId: 'm1');
    final syncRes = await sync.synchronize();
    expect(syncRes.acceptedCount, 3);

    final syncedDaily = await reports.getDailyReport(DateTime.now());
    expect(syncedDaily.totalSales, 600.0);
    expect(syncedDaily.hasPendingSync, isFalse);
    expect(syncedDaily.pendingSyncCount, 0);

    await db.close();
  });
}

