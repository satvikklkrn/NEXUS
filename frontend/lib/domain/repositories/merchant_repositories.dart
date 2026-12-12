import '../models/phase2_models.dart';
import '../models/sync_models.dart';

abstract class CustomerRepository {
  Future<List<Customer>> getAll({String query = ''});
  Future<Customer?> getById(String id);
  Future<Customer> add({
    required String name,
    required String phone,
    String address = '',
    double openingBalance = 0.0,
    DateTime? dueDate,
    String notes = '',
  });
  Future<Customer> update(Customer customer);
  Future<void> delete(String id);
}

abstract class InventoryRepository {
  Future<List<Product>> getAll({String query = '', bool lowStockOnly = false});
  Future<Product?> getById(String id);
  Future<Product> add({
    required String name,
    required String sku,
    required String category,
    required double sellingPrice,
    double? purchasePrice,
    required int currentStock,
    required int lowStockThreshold,
    required String unit,
  });
  Future<Product> update(Product product);
  Future<void> delete(String id);
  Future<Product> adjustStock({
    required String productId,
    required int deltaQty,
    required String reason,
  });
}

abstract class TransactionRepository {
  Future<List<LocalTransaction>> getAll({LocalTxType? filterType});
  Future<LocalTransaction?> getById(String id);
  Future<LocalTransaction> recordSale({
    required Customer customer,
    required List<BillLineItem> items,
    required String paymentMode,
    required double paidAmount,
    String notes = '',
    String? submissionId,
  });
  Future<LocalTransaction> reverseTransaction({
    required String transactionId,
    required String reason,
  });
  Future<void> updateSyncStatus(String transactionId, String syncStatus);
  Future<DashboardSummary> getDashboardSummary();
}

abstract class PaymentRepository {
  Future<List<LocalTransaction>> getPayments({String? customerId});
  Future<LocalTransaction> recordPayment({
    required Customer customer,
    required double amount,
    required String paymentMethod,
    String notes = '',
    String? submissionId,
  });
}

abstract class HistoryRepository {
  Future<List<TransactionHistoryEntry>> getHistory({String? relatedTransactionId});
  Future<void> append(TransactionHistoryEntry entry);
}

abstract class SettingsRepository {
  Future<MerchantSettings> load();
  Future<void> save(MerchantSettings settings);
}

abstract class OutboxRepository {
  Future<List<OutboxOperation>> getAll({OutboxStatus? status});
  Future<List<OutboxOperation>> getPendingAndFailed();
  Future<void> updateStatus(
    String operationId,
    OutboxStatus status, {
    int? retryCount,
    String? lastError,
    DateTime? serverAckAt,
  });
  Future<DateTime?> getLastSyncedAt();
  Future<void> setLastSyncedAt(DateTime timestamp);
}

abstract class ConflictRepository {
  Future<List<EntityConflictRecord>> getUnresolved();
  Future<void> save(EntityConflictRecord conflict);
  Future<void> markResolved(String conflictId, String details);
}

abstract class SupplierRepository {
  Future<List<Supplier>> getAll({String query = ''});
  Future<Supplier?> getById(String id);
  Future<Supplier> add({
    required String name,
    required String phone,
    String address = '',
    double openingPayable = 0.0,
    String notes = '',
  });
  Future<Supplier> update(Supplier supplier);
  Future<void> delete(String id);
  Future<SupplierTransaction> recordPurchase({
    required String supplierId,
    required double amount,
    required String paymentMethod,
    String notes = '',
  });
  Future<SupplierTransaction> recordPayment({
    required String supplierId,
    required double amount,
    required String paymentMethod,
    String notes = '',
  });
  Future<List<SupplierTransaction>> getTransactions({String? supplierId});
}

abstract class TeamRepository {
  Future<List<TeamMember>> getMembers();
  Future<TeamMember> inviteMember({
    required String name,
    required String phone,
    required String role,
    required String relationship,
    required String deviceName,
    required bool canManageFinance,
    required bool canManageSettings,
  });
  Future<TeamMember> updatePermissions({
    required String memberId,
    required String role,
    required bool canManageFinance,
    required bool canManageSettings,
  });
  Future<void> revokeAccess(String memberId);
  Future<void> deleteMember(String memberId);
}

/// Platform-independent database facade backed by SQLite (Android)
/// or IndexedDB (Web).
abstract class VyaporaDatabase {
  CustomerRepository get customers;
  InventoryRepository get inventory;
  TransactionRepository get transactions;
  PaymentRepository get payments;
  HistoryRepository get history;
  SettingsRepository get settings;
  OutboxRepository get outbox;
  ConflictRepository get conflicts;
  SupplierRepository get suppliers;
  TeamRepository get team;

  Future<void> init();
  Future<void> close();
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
  });

  /// Atomically restores validated backup records while preserving IDs and
  /// avoiding duplicate outbox uploads.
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
  });
}

class BackupRestoreResult {
  const BackupRestoreResult({
    required this.customersRestored,
    required this.suppliersRestored,
    required this.supplierTransactionsRestored,
    required this.productsRestored,
    required this.transactionsRestored,
    required this.historyRestored,
    required this.teamMembersRestored,
    required this.settingsRestored,
    required this.skippedDuplicates,
  });

  final int customersRestored;
  final int suppliersRestored;
  final int supplierTransactionsRestored;
  final int productsRestored;
  final int transactionsRestored;
  final int historyRestored;
  final int teamMembersRestored;
  final bool settingsRestored;
  final int skippedDuplicates;

  int get totalRestored =>
      customersRestored +
      suppliersRestored +
      supplierTransactionsRestored +
      productsRestored +
      transactionsRestored +
      historyRestored +
      teamMembersRestored;
}

