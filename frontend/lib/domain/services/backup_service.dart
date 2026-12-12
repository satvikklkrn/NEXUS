import 'dart:convert';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

import '../../core/app_config.dart';
import '../models/phase2_models.dart';
import '../repositories/merchant_repositories.dart';

class BackupResult {
  const BackupResult({
    required this.customersRestored,
    required this.suppliersRestored,
    required this.productsRestored,
  });

  final int customersRestored;
  final int suppliersRestored;
  final int productsRestored;
}

class BackupService {
  const BackupService(this._db);

  final VyaporaDatabase _db;

  Future<String> buildJsonBackup() async {
    final customers = await _db.customers.getAll();
    final suppliers = await _db.suppliers.getAll();
    final supplierTxs = await _db.suppliers.getTransactions();
    final products = await _db.inventory.getAll();
    final txs = await _db.transactions.getAll();
    final history = await _db.history.getHistory();
    final settings = await _db.settings.load();

    final payload = {
      'app': AppConfig.appName,
      'tagline': AppConfig.tagline,
      'backup_version': 1,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'settings': settings.toMap(),
      'customers': customers.map((c) => c.toMap()).toList(),
      'suppliers': suppliers.map((s) => s.toMap()).toList(),
      'supplier_transactions': supplierTxs.map((t) => t.toMap()).toList(),
      'inventory': products.map((p) => p.toMap()).toList(),
      'transactions': txs.map((t) => t.toMap()).toList(),
      'transaction_history': history.map((h) => h.toMap()).toList(),
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<String> buildCsvBackup() async {
    final customers = await _db.customers.getAll();
    final suppliers = await _db.suppliers.getAll();
    final products = await _db.inventory.getAll();
    final txs = await _db.transactions.getAll();
    final history = await _db.history.getHistory();

    String esc(String v) => '"${v.replaceAll('"', '""')}"';
    final buf = StringBuffer();
    buf.writeln(esc('${AppConfig.appName} Full Business Backup'));
    buf.writeln('Exported At,${esc(DateTime.now().toUtc().toIso8601String())}');
    buf.writeln();

    buf.writeln('SECTION,ID,NAME_OR_PARTY,PHONE_OR_SKU,TYPE,AMOUNT_OR_PRICE,BALANCE_OR_STOCK,TIMESTAMP');
    for (final c in customers) {
      buf.writeln([
        'CUSTOMER',
        c.id,
        c.name,
        c.phone,
        'khata',
        c.totalCreditGiven.toStringAsFixed(2),
        c.outstandingBalance.toStringAsFixed(2),
        c.updatedAt.toIso8601String(),
      ].map(esc).join(','));
    }
    for (final s in suppliers) {
      buf.writeln([
        'SUPPLIER',
        s.id,
        s.name,
        s.phone,
        'payable',
        s.totalPurchases.toStringAsFixed(2),
        s.payableBalance.toStringAsFixed(2),
        s.updatedAt.toIso8601String(),
      ].map(esc).join(','));
    }
    for (final p in products) {
      buf.writeln([
        'INVENTORY',
        p.id,
        p.name,
        p.sku,
        p.category,
        p.sellingPrice.toStringAsFixed(2),
        '${p.stockQty} ${p.unit}',
        p.updatedAt.toIso8601String(),
      ].map(esc).join(','));
    }
    for (final t in txs) {
      buf.writeln([
        'TRANSACTION',
        t.id,
        t.customerName,
        t.paymentMethod,
        t.txType.value,
        t.totalAmount.toStringAsFixed(2),
        t.paymentAmount.toStringAsFixed(2),
        t.timestamp.toIso8601String(),
      ].map(esc).join(','));
    }
    for (final h in history) {
      buf.writeln([
        'HISTORY',
        h.id,
        h.relatedTransactionId,
        h.actionType,
        h.previousValue,
        h.newValue,
        h.description,
        h.timestamp.toIso8601String(),
      ].map(esc).join(','));
    }
    return buf.toString();
  }

  Future<BackupResult> restoreFromJson(String jsonContent) async {
    final decoded = jsonDecode(jsonContent);
    if (decoded is! Map<String, dynamic> || decoded['app'] != AppConfig.appName) {
      throw FormatException('Invalid Vyapora backup file.');
    }

    var custCount = 0;
    for (final raw in (decoded['customers'] as List<dynamic>? ?? [])) {
      final c = Customer.fromMap(Map<String, dynamic>.from(raw as Map));
      if (await _db.customers.getById(c.id) == null) {
        await _db.customers.add(
          name: c.name,
          phone: c.phone,
          address: c.address,
          openingBalance: c.outstandingBalance,
          dueDate: c.dueDate,
          notes: c.notes,
        );
        custCount++;
      }
    }

    var supCount = 0;
    for (final raw in (decoded['suppliers'] as List<dynamic>? ?? [])) {
      final s = Supplier.fromMap(Map<String, dynamic>.from(raw as Map));
      if (await _db.suppliers.getById(s.id) == null) {
        await _db.suppliers.add(
          name: s.name,
          phone: s.phone,
          address: s.address,
          openingPayable: s.payableBalance,
          notes: s.notes,
        );
        supCount++;
      }
    }

    var prodCount = 0;
    for (final raw in (decoded['inventory'] as List<dynamic>? ?? [])) {
      final p = Product.fromMap(Map<String, dynamic>.from(raw as Map));
      if (await _db.inventory.getById(p.id) == null) {
        await _db.inventory.add(
          name: p.name,
          sku: p.sku,
          category: p.category,
          sellingPrice: p.sellingPrice,
          purchasePrice: p.purchasePrice,
          currentStock: p.stockQty,
          lowStockThreshold: p.lowStockThreshold,
          unit: p.unit,
        );
        prodCount++;
      }
    }

    return BackupResult(
      customersRestored: custCount,
      suppliersRestored: supCount,
      productsRestored: prodCount,
    );
  }

  Future<void> shareJsonBackup() async {
    final json = await buildJsonBackup();
    final file = XFile.fromData(
      Uint8List.fromList(utf8.encode(json)),
      mimeType: 'application/json',
      name: 'vyapora_backup_${DateTime.now().millisecondsSinceEpoch}.json',
    );
    await Share.shareXFiles([file], subject: 'Vya.pora Full Business Backup (JSON)');
  }

  Future<void> shareCsvBackup() async {
    final csv = await buildCsvBackup();
    final file = XFile.fromData(
      Uint8List.fromList(utf8.encode(csv)),
      mimeType: 'text/csv',
      name: 'vyapora_backup_${DateTime.now().millisecondsSinceEpoch}.csv',
    );
    await Share.shareXFiles([file], subject: 'Vya.pora Full Business Backup (CSV)');
  }
}

