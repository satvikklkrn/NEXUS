import 'dart:convert';
import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

import '../../core/app_config.dart';
import '../models/phase2_models.dart';
import '../repositories/merchant_repositories.dart';

class BackupPreview {
  const BackupPreview({
    required this.backupVersion,
    required this.exportedAt,
    required this.businessName,
    required this.customersCount,
    required this.suppliersCount,
    required this.supplierTransactionsCount,
    required this.productsCount,
    required this.transactionsCount,
    required this.historyCount,
    required this.teamMembersCount,
    required this.hasSettings,
  });

  final int backupVersion;
  final DateTime? exportedAt;
  final String businessName;
  final int customersCount;
  final int suppliersCount;
  final int supplierTransactionsCount;
  final int productsCount;
  final int transactionsCount;
  final int historyCount;
  final int teamMembersCount;
  final bool hasSettings;

  int get totalRecords =>
      customersCount +
      suppliersCount +
      supplierTransactionsCount +
      productsCount +
      transactionsCount +
      historyCount +
      teamMembersCount;
}

class ValidatedBackup {
  const ValidatedBackup({
    required this.preview,
    required this.customers,
    required this.suppliers,
    required this.supplierTransactions,
    required this.products,
    required this.transactions,
    required this.history,
    required this.teamMembers,
    this.settings,
  });

  final BackupPreview preview;
  final List<Customer> customers;
  final List<Supplier> suppliers;
  final List<SupplierTransaction> supplierTransactions;
  final List<Product> products;
  final List<LocalTransaction> transactions;
  final List<TransactionHistoryEntry> history;
  final List<TeamMember> teamMembers;
  final MerchantSettings? settings;
}

class BackupService {
  const BackupService(this._db);

  static const int currentBackupVersion = 2;

  final VyaporaDatabase _db;

  Future<String> buildJsonBackup() async {
    final customers = await _db.customers.getAll();
    final suppliers = await _db.suppliers.getAll();
    final supplierTxs = await _db.suppliers.getTransactions();
    final products = await _db.inventory.getAll();
    final txs = await _db.transactions.getAll();
    final history = await _db.history.getHistory();
    final team = await _db.team.getMembers();
    final settings = await _db.settings.load();

    final payload = {
      'app': AppConfig.appName,
      'tagline': AppConfig.tagline,
      'backup_version': currentBackupVersion,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'settings': settings.toMap(),
      'customers': customers.map((c) => c.toMap()).toList(),
      'suppliers': suppliers.map((s) => s.toMap()).toList(),
      'supplier_transactions': supplierTxs.map((t) => t.toMap()).toList(),
      'inventory': products.map((p) => p.toMap()).toList(),
      'transactions': txs.map((t) => t.toMap()).toList(),
      'transaction_history': history.map((h) => h.toMap()).toList(),
      'team_members': team.map((m) => m.toMap()).toList(),
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<String> buildCsvBackup() async {
    final customers = await _db.customers.getAll();
    final suppliers = await _db.suppliers.getAll();
    final supplierTxs = await _db.suppliers.getTransactions();
    final products = await _db.inventory.getAll();
    final txs = await _db.transactions.getAll();
    final history = await _db.history.getHistory();

    String esc(String v) => '"${v.replaceAll('"', '""')}"';
    final buf = StringBuffer();
    buf.writeln(esc('${AppConfig.appName} Full Business Backup'));
    buf.writeln('Exported At,${esc(DateTime.now().toUtc().toIso8601String())}');
    buf.writeln();

    buf.writeln(
      'SECTION,ID,NAME_OR_PARTY,PHONE_OR_SKU,TYPE,AMOUNT_OR_PRICE,BALANCE_OR_STOCK,TIMESTAMP',
    );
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
    for (final st in supplierTxs) {
      buf.writeln([
        'SUPPLIER_TX',
        st.id,
        st.supplierName,
        st.paymentMethod,
        st.txType,
        st.amount.toStringAsFixed(2),
        st.notes,
        st.timestamp.toIso8601String(),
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

  /// Parses and strictly validates a JSON backup before any database writes.
  ValidatedBackup validateAndParseBackup(String jsonContent) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(jsonContent);
    } catch (e) {
      throw const FormatException('Backup file is not valid JSON.');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid Vyapora backup format.');
    }
    if (decoded['app'] != AppConfig.appName) {
      throw const FormatException('This file is not a Vyapora backup.');
    }
    final rawVersion = decoded['backup_version'];
    if (rawVersion is! int ||
        rawVersion < 1 ||
        rawVersion > currentBackupVersion) {
      throw FormatException(
        'Unsupported backup version ($rawVersion). Please update Vyapora.',
      );
    }

    List<T> parseList<T>(
      String key,
      T Function(Map<String, dynamic>) fromMap,
    ) {
      final raw = decoded[key];
      if (raw == null) return <T>[];
      if (raw is! List) {
        throw FormatException('Backup section "$key" is corrupted.');
      }
      final result = <T>[];
      for (final item in raw) {
        if (item is! Map) {
          throw FormatException('Invalid entry in backup section "$key".');
        }
        final map = Map<String, dynamic>.from(item);
        if ((map['id'] as String? ?? '').trim().isEmpty) {
          throw FormatException('Missing record ID in "$key".');
        }
        result.add(fromMap(map));
      }
      return result;
    }

    final customers = parseList('customers', Customer.fromMap);
    final suppliers = parseList('suppliers', Supplier.fromMap);
    final supplierTransactions =
        parseList('supplier_transactions', SupplierTransaction.fromMap);
    final products = parseList('inventory', Product.fromMap);
    final transactions = parseList('transactions', LocalTransaction.fromMap);
    final history =
        parseList('transaction_history', TransactionHistoryEntry.fromMap);
    final teamMembers = parseList('team_members', TeamMember.fromMap);

    MerchantSettings? settings;
    final rawSettings = decoded['settings'];
    if (rawSettings != null) {
      if (rawSettings is! Map) {
        throw const FormatException('Backup settings section is corrupted.');
      }
      settings = MerchantSettings.fromMap(
        Map<String, dynamic>.from(rawSettings),
      );
    }

    final exportedAt = decoded['exported_at'] is String
        ? DateTime.tryParse(decoded['exported_at'] as String)?.toLocal()
        : null;

    return ValidatedBackup(
      preview: BackupPreview(
        backupVersion: rawVersion,
        exportedAt: exportedAt,
        businessName: settings?.businessName ?? AppConfig.appName,
        customersCount: customers.length,
        suppliersCount: suppliers.length,
        supplierTransactionsCount: supplierTransactions.length,
        productsCount: products.length,
        transactionsCount: transactions.length,
        historyCount: history.length,
        teamMembersCount: teamMembers.length,
        hasSettings: settings != null,
      ),
      customers: customers,
      suppliers: suppliers,
      supplierTransactions: supplierTransactions,
      products: products,
      transactions: transactions,
      history: history,
      teamMembers: teamMembers,
      settings: settings,
    );
  }

  /// Validates and atomically restores a validated backup into [VyaporaDatabase].
  Future<BackupRestoreResult> restoreFromValidated(
    ValidatedBackup backup, {
    bool replaceExisting = false,
    bool restoreSettings = true,
  }) async {
    return _db.restoreBackup(
      customers: backup.customers,
      suppliers: backup.suppliers,
      supplierTransactions: backup.supplierTransactions,
      products: backup.products,
      transactions: backup.transactions,
      history: backup.history,
      teamMembers: backup.teamMembers,
      settings: restoreSettings ? backup.settings : null,
      replaceExisting: replaceExisting,
    );
  }

  /// Validates and restores directly from a JSON backup string.
  Future<BackupRestoreResult> restoreFromJson(
    String jsonContent, {
    bool replaceExisting = false,
    bool restoreSettings = true,
  }) async {
    final validated = validateAndParseBackup(jsonContent);
    return restoreFromValidated(
      validated,
      replaceExisting: replaceExisting,
      restoreSettings: restoreSettings,
    );
  }

  Future<void> recordBackupTimestamp() async {
    final current = await _db.settings.load();
    await _db.settings.save(
      current.copyWith(lastBackupAt: DateTime.now().toUtc()),
    );
  }

  Future<String> shareJsonBackup() async {
    final json = await buildJsonBackup();
    final fileName =
        'vyapora_backup_${DateTime.now().millisecondsSinceEpoch}.json';
    final file = XFile.fromData(
      Uint8List.fromList(utf8.encode(json)),
      mimeType: 'application/json',
      name: fileName,
    );
    await Share.shareXFiles(
      [file],
      subject: 'Vya.pora Full Business Backup (JSON)',
    );
    await recordBackupTimestamp();
    return fileName;
  }

  Future<String> shareCsvBackup() async {
    final csv = await buildCsvBackup();
    final fileName =
        'vyapora_backup_${DateTime.now().millisecondsSinceEpoch}.csv';
    final file = XFile.fromData(
      Uint8List.fromList(utf8.encode(csv)),
      mimeType: 'text/csv',
      name: fileName,
    );
    await Share.shareXFiles(
      [file],
      subject: 'Vya.pora Full Business Backup (CSV)',
    );
    await recordBackupTimestamp();
    return fileName;
  }
}
