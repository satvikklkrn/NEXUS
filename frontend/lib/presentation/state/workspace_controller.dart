import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../../core/app_config.dart';
import '../../data/local/vyapora_db_factory.dart';
import '../../data/remote/sync_api_client.dart';
import '../../domain/models/merchant_transaction.dart';
import '../../domain/models/phase2_models.dart';
import '../../domain/models/sync_models.dart';
import '../../domain/repositories/merchant_repositories.dart';
import '../../domain/services/billing_service.dart';
import '../../domain/services/dashboard_service.dart';
import '../../domain/services/demo_data_seeder.dart';
import '../../domain/services/inventory_service.dart';
import '../../domain/services/ledger_service.dart';
import '../../domain/services/payment_service.dart';
import '../../domain/services/sync_service.dart';
import '../../domain/services/transaction_history_service.dart';
import 'merchant_controller.dart';

/// Phase 03/04/05/07 Workspace Controller backed by [VyaporaDatabase],
/// dedicated domain services, [SyncService], and isolated Hackathon Demo Mode.
class WorkspaceController extends ChangeNotifier {
  WorkspaceController({
    required VyaporaDatabase database,
    required this.merchantController,
    VyaporaDatabase? demoDatabaseOverride,
    SyncApiClient? apiClient,
    Connectivity? connectivity,
  })  : _realDatabase = database,
        _activeDatabase = database,
        _demoDatabaseOverride = demoDatabaseOverride,
        _apiClient = apiClient ?? merchantController.apiClient,
        _connectivity = connectivity ?? Connectivity() {
    _bindServices(_activeDatabase);
    merchantController.addListener(_onMerchantChanged);
  }

  final VyaporaDatabase _realDatabase;
  final VyaporaDatabase? _demoDatabaseOverride;
  VyaporaDatabase _activeDatabase;
  VyaporaDatabase? _demoDatabase;
  final SyncApiClient _apiClient;

  final MerchantController merchantController;
  late LedgerService ledgerService;
  late BillingService billingService;
  late PaymentService paymentService;
  late InventoryService inventoryService;
  late TransactionHistoryService historyService;
  late DashboardService dashboardService;
  late SyncService syncService;
  final Connectivity _connectivity;

  bool _isDemoMode = false;
  bool get isDemoMode => _isDemoMode;
  VyaporaDatabase get database => _activeDatabase;

  void _bindServices(VyaporaDatabase db) {
    ledgerService = LedgerService(db);
    billingService = BillingService(db);
    paymentService = PaymentService(db);
    inventoryService = InventoryService(db);
    historyService = TransactionHistoryService(db);
    dashboardService = DashboardService(db);
    syncService = SyncService(
      database: db,
      apiClient: _apiClient,
      merchantId: AppConfig.defaultMerchantId,
    );
  }

  Future<void> enterDemoMode() async {
    if (_isDemoMode) return;
    _isLoading = true;
    notifyListeners();
    try {
      _demoDatabase ??=
          _demoDatabaseOverride ?? createVyaporaDatabase(demoMode: true);
      await _demoDatabase!.init();
      await const DemoDataSeeder().seedIfEmpty(_demoDatabase!);
      _activeDatabase = _demoDatabase!;
      _bindServices(_activeDatabase);
      _isDemoMode = true;
      await refreshAll();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> exitDemoMode() async {
    if (!_isDemoMode) return;
    _isLoading = true;
    notifyListeners();
    try {
      _activeDatabase = _realDatabase;
      _bindServices(_activeDatabase);
      _isDemoMode = false;
      await refreshAll();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  bool _showOnboarding = true;
  bool _isLoading = false;
  bool _initialized = false;
  String? _lastError;

  MerchantSettings _settings = MerchantSettings.defaults;
  List<Customer> _customers = [];
  List<Supplier> _suppliers = [];
  List<SupplierTransaction> _supplierTransactions = [];
  List<TeamMember> _teamMembers = [];
  List<Product> _products = [];
  List<LocalTransaction> _localTransactions = [];
  List<TransactionHistoryEntry> _historyEntries = [];
  List<OutboxOperation> _outboxOperations = [];
  List<EntityConflictRecord> _entityConflicts = [];
  DateTime? _lastOutboxSyncedAt;
  bool _isNetworkAvailable = true;
  bool _isServerAvailable = false;
  bool _isSyncing = false;
  bool _pendingAutoSync = false;
  String _syncProgressMessage = 'Ready';
  DashboardSummary _summary = const DashboardSummary(
    todaysSales: 0,
    totalSales: 0,
    totalPaymentsCollected: 0,
    totalOutstandingCredit: 0,
    totalProducts: 0,
    lowStockCount: 0,
    totalCustomers: 0,
  );

  bool get showOnboarding => _showOnboarding;
  bool get isLoading => _isLoading;
  bool get initialized => _initialized;
  String? get lastError => _lastError;
  MerchantSettings get settings => _settings;
  List<Customer> get customers => List.unmodifiable(_customers);
  List<Supplier> get suppliers => List.unmodifiable(_suppliers);
  List<SupplierTransaction> get supplierTransactions =>
      List.unmodifiable(_supplierTransactions);
  List<TeamMember> get teamMembers => List.unmodifiable(_teamMembers);
  List<Product> get products => List.unmodifiable(_products);
  List<LocalTransaction> get localTransactions =>
      List.unmodifiable(_localTransactions);
  List<TransactionHistoryEntry> get historyEntries =>
      List.unmodifiable(_historyEntries);
  List<OutboxOperation> get outboxOperations =>
      List.unmodifiable(_outboxOperations);
  List<EntityConflictRecord> get entityConflicts =>
      List.unmodifiable(_entityConflicts);
  DateTime? get lastOutboxSyncedAt => _lastOutboxSyncedAt;
  bool get isNetworkAvailable => _isNetworkAvailable;
  bool get isServerAvailable => _isServerAvailable;
  bool get isSyncing => _isSyncing;
  String get syncProgressMessage => _syncProgressMessage;
  int get outboxPendingCount => _outboxOperations
      .where((o) => o.status == OutboxStatus.pending || o.status == OutboxStatus.syncing)
      .length;
  int get outboxSyncedCount =>
      _outboxOperations.where((o) => o.status == OutboxStatus.synced).length;
  int get outboxFailedCount =>
      _outboxOperations.where((o) => o.status == OutboxStatus.failed).length;
  int get unresolvedConflictCount => _entityConflicts.length;
  DashboardSummary get summary => _summary;

  Set<String> get reversedTransactionIds {
    final ids = <String>{};
    for (final h in _historyEntries) {
      if (h.actionType == 'transaction_reversed' &&
          h.relatedTransactionId.isNotEmpty) {
        ids.add(h.relatedTransactionId);
      }
    }
    for (final t in _localTransactions) {
      if (t.txType == LocalTxType.reversal) {
        final match = RegExp(r'^Reversal of ([^:]+):').firstMatch(t.itemDetails);
        if (match != null) ids.add(match.group(1)!);
      }
    }
    return ids;
  }

  /// Maps persisted [LocalTransaction] records to [MerchantTransaction] for
  /// existing dashboard/history/payment widgets.
  List<MerchantTransaction> get allTransactions {
    return _localTransactions
        .map(
          (t) => MerchantTransaction(
            clientTxId: t.id,
            merchantId: 'local',
            customerName: t.customerName,
            txType: switch (t.txType) {
              LocalTxType.cashSale => TxType.sale,
              LocalTxType.creditSale => TxType.creditGiven,
              LocalTxType.payment => TxType.creditReceived,
              LocalTxType.stockAdjustment => TxType.expense,
              LocalTxType.reversal => TxType.expense,
            },
            amount: t.txType == LocalTxType.payment
                ? t.paymentAmount
                : t.totalAmount,
            paymentMethod: t.paymentMethod,
            notes: t.itemDetails.isNotEmpty ? t.itemDetails : t.notes,
            version: 1,
            baseVersion: 1,
            syncStatus: SyncStatus.fromValue(t.syncStatus),
            createdAt: t.timestamp,
            updatedAt: t.timestamp,
          ),
        )
        .toList();
  }

  List<StockMovement> get stockMovements {
    return _localTransactions
        .where((t) => t.txType == LocalTxType.stockAdjustment)
        .map(
          (t) => StockMovement(
            id: t.id,
            productId: t.id,
            productName: t.customerName,
            deltaQty: _parseDelta(t.itemDetails),
            reason: t.notes,
            timestamp: t.timestamp,
            syncLabel: 'Saved locally',
          ),
        )
        .toList();
  }

  static int _parseDelta(String details) {
    final match = RegExp(r'\(([+-]?\d+)').firstMatch(details);
    if (match == null) return 0;
    return int.tryParse(match.group(1)!) ?? 0;
  }

  double get todaysSales => _summary.todaysSales;
  double get totalSales => _summary.totalSales;
  double get totalExpenses => 0.0;
  double get totalPaymentsCollected => _summary.totalPaymentsCollected;
  double get totalOutstandingCredit => _summary.totalOutstandingCredit;
  List<Product> get lowStockProducts =>
      _products.where((p) => p.isLowStock).toList();

  Future<void> init() async {
    _isLoading = true;
    notifyListeners();
    try {
      await database.init();
      await refreshAll();
      _initialized = true;
      _lastError = null;

      final conn = await _connectivity.checkConnectivity();
      _isNetworkAvailable = !conn.contains(ConnectivityResult.none);
      _connectivitySub = _connectivity.onConnectivityChanged.listen((results) {
        final nowOnline = !results.contains(ConnectivityResult.none);
        final wasOffline = !_isNetworkAvailable;
        _isNetworkAvailable = nowOnline;
        if (!nowOnline) {
          _isServerAvailable = false;
          _syncProgressMessage = 'Internet unavailable.';
          notifyListeners();
        } else if (wasOffline &&
            _settings.autoSyncOnReconnect &&
            !_isDemoMode) {
          syncNow();
        } else {
          notifyListeners();
        }
      });

      if (_isNetworkAvailable &&
          _settings.autoSyncOnReconnect &&
          !_isDemoMode) {
        unawaited(syncNow());
      }
    } catch (e) {
      _lastError = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> refreshAll() async {
    _customers = await database.customers.getAll();
    _suppliers = await database.suppliers.getAll();
    _supplierTransactions = await database.suppliers.getTransactions();
    _teamMembers = await database.team.getMembers();
    _products = await inventoryService.getProducts();
    _localTransactions = await historyService.getTransactions();
    _historyEntries = await historyService.getAuditTrail();
    _outboxOperations = await database.outbox.getAll();
    _entityConflicts = await database.conflicts.getUnresolved();
    _lastOutboxSyncedAt = await database.outbox.getLastSyncedAt();
    _settings = await database.settings.load();
    final analytics = await dashboardService.loadAnalytics();
    _summary = analytics.summary;
    notifyListeners();
  }

  void _scheduleAutoSync() {
    if (!_initialized || _isDemoMode) return;
    if (!_isNetworkAvailable || !_settings.autoSyncOnReconnect) return;
    if (_isSyncing) {
      _pendingAutoSync = true;
      return;
    }
    unawaited(syncNow());
  }

  Future<void> _refreshAndAutoSync() async {
    await refreshAll();
    _scheduleAutoSync();
  }

  Future<void> syncNow() async {
    if (_isSyncing) {
      _pendingAutoSync = true;
      return;
    }
    if (_isDemoMode) {
      _syncProgressMessage = 'Demo mode: sync paused to protect real store.';
      notifyListeners();
      return;
    }
    final conn = await _connectivity.checkConnectivity();
    _isNetworkAvailable = !conn.contains(ConnectivityResult.none);
    if (!_isNetworkAvailable) {
      _isServerAvailable = false;
      _syncProgressMessage = 'Internet unavailable.';
      notifyListeners();
      return;
    }

    _isSyncing = true;
    _syncProgressMessage = 'Starting synchronization...';
    notifyListeners();

    try {
      final result = await syncService.synchronize(
        onProgress: (msg) {
          _syncProgressMessage = msg;
          notifyListeners();
        },
      );

      _isServerAvailable = result.serverAvailable;
      _syncProgressMessage = result.message;
    } finally {
      _isSyncing = false;
      await refreshAll();
      if (_pendingAutoSync &&
          _isNetworkAvailable &&
          _settings.autoSyncOnReconnect &&
          !_isDemoMode) {
        _pendingAutoSync = false;
        unawaited(syncNow());
      } else {
        _pendingAutoSync = false;
      }
    }
  }

  Future<void> resolveEntityConflict(
    EntityConflictRecord conflict,
    String strategy,
  ) async {
    await syncService.resolveConflict(conflict: conflict, strategy: strategy);
    _syncProgressMessage = 'Conflict resolved ($strategy).';
    await refreshAll();
  }

  void _onMerchantChanged() {
    notifyListeners();
  }

  void completeOnboarding() {
    _showOnboarding = false;
    notifyListeners();
  }

  void reopenOnboarding() {
    _showOnboarding = true;
    notifyListeners();
  }

  void clearError() {
    _lastError = null;
    notifyListeners();
  }

  // --- Customers ---
  Future<void> addCustomer({
    required String name,
    required String phone,
    String address = '',
    double openingBalance = 0.0,
    DateTime? dueDate,
    String notes = '',
  }) async {
    try {
      await database.customers.add(
        name: name,
        phone: phone,
        address: address,
        openingBalance: openingBalance,
        dueDate: dueDate,
        notes: notes,
      );
      _lastError = null;
      await _refreshAndAutoSync();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> updateCustomer(
    Customer existing, {
    required String name,
    required String phone,
    String address = '',
    DateTime? dueDate,
    bool clearDueDate = false,
    required String notes,
  }) async {
    try {
      await database.customers.update(
        existing.copyWith(
          name: name,
          phone: phone,
          address: address,
          dueDate: dueDate,
          clearDueDate: clearDueDate,
          notes: notes,
        ),
      );
      _lastError = null;
      await _refreshAndAutoSync();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  // --- Suppliers (strictly separate from Customer Khata) ---
  Future<void> addSupplier({
    required String name,
    required String phone,
    String address = '',
    double openingPayable = 0.0,
    String notes = '',
  }) async {
    await database.suppliers.add(
      name: name,
      phone: phone,
      address: address,
      openingPayable: openingPayable,
      notes: notes,
    );
    await _refreshAndAutoSync();
  }

  Future<void> updateSupplier(Supplier supplier) async {
    await database.suppliers.update(supplier);
    await _refreshAndAutoSync();
  }

  Future<void> recordSupplierPurchase({
    required String supplierId,
    required double amount,
    required String paymentMethod,
    String notes = '',
  }) async {
    await database.suppliers.recordPurchase(
      supplierId: supplierId,
      amount: amount,
      paymentMethod: paymentMethod,
      notes: notes,
    );
    await _refreshAndAutoSync();
  }

  Future<void> recordSupplierPayment({
    required String supplierId,
    required double amount,
    required String paymentMethod,
    String notes = '',
  }) async {
    await database.suppliers.recordPayment(
      supplierId: supplierId,
      amount: amount,
      paymentMethod: paymentMethod,
      notes: notes,
    );
    await _refreshAndAutoSync();
  }

  // --- Multi Device / Team ---
  Future<void> inviteTeamMember({
    required String name,
    required String phone,
    required String role,
    required String relationship,
    required String deviceName,
    required bool canManageFinance,
    required bool canManageSettings,
  }) async {
    await database.team.inviteMember(
      name: name,
      phone: phone,
      role: role,
      relationship: relationship,
      deviceName: deviceName,
      canManageFinance: canManageFinance,
      canManageSettings: canManageSettings,
    );
    await _refreshAndAutoSync();
  }

  Future<void> updateTeamPermissions({
    required String memberId,
    required String role,
    required bool canManageFinance,
    required bool canManageSettings,
  }) async {
    await database.team.updatePermissions(
      memberId: memberId,
      role: role,
      canManageFinance: canManageFinance,
      canManageSettings: canManageSettings,
    );
    await _refreshAndAutoSync();
  }

  Future<void> revokeTeamAccess(String memberId) async {
    await database.team.revokeAccess(memberId);
    await _refreshAndAutoSync();
  }

  Future<void> deleteSupplier(String id) async {
    await database.suppliers.delete(id);
    await _refreshAndAutoSync();
  }

  Future<void> deleteTeamMember(String memberId) async {
    await database.team.deleteMember(memberId);
    await _refreshAndAutoSync();
  }

  Future<void> deleteCustomer(String id) async {
    try {
      await database.customers.delete(id);
      _lastError = null;
      await _refreshAndAutoSync();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  // --- Inventory ---
  Future<void> addProduct({
    required String name,
    required String sku,
    required String category,
    required double price,
    double? purchasePrice,
    required int stockQty,
    required int lowStockThreshold,
    required String unit,
  }) async {
    try {
      await database.inventory.add(
        name: name,
        sku: sku,
        category: category,
        sellingPrice: price,
        purchasePrice: purchasePrice,
        currentStock: stockQty,
        lowStockThreshold: lowStockThreshold,
        unit: unit,
      );
      _lastError = null;
      await _refreshAndAutoSync();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> updateProduct(
    Product existing, {
    required String name,
    required String sku,
    required String category,
    required double price,
    double? purchasePrice,
    required int lowStockThreshold,
    required String unit,
  }) async {
    try {
      await database.inventory.update(
        existing.copyWith(
          name: name,
          sku: sku,
          category: category,
          price: price,
          purchasePrice: purchasePrice,
          lowStockThreshold: lowStockThreshold,
          unit: unit,
        ),
      );
      _lastError = null;
      await _refreshAndAutoSync();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> deleteProduct(String id) async {
    try {
      await database.inventory.delete(id);
      _lastError = null;
      await _refreshAndAutoSync();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> adjustStock({
    required String productId,
    required int deltaQty,
    required String reason,
  }) async {
    try {
      await inventoryService.adjustStock(
        productId: productId,
        deltaQty: deltaQty,
        reason: reason,
      );
      _lastError = null;
      await _refreshAndAutoSync();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  // --- Billing & Payments ---
  Future<void> createBill({
    required Customer customer,
    required List<BillLineItem> items,
    required String paymentMode,
    required double paidAmount,
    String notes = '',
    String? submissionId,
  }) async {
    try {
      await billingService.createBill(
        customerId: customer.id,
        items: items,
        paymentMode: paymentMode,
        enteredPaidAmount: paidAmount,
        notes: notes,
        submissionId: submissionId,
      );
      _lastError = null;
      await _refreshAndAutoSync();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> collectPayment({
    required Customer customer,
    required double amount,
    required String paymentMethod,
    String notes = '',
    String? submissionId,
  }) async {
    try {
      await paymentService.recordPayment(
        customerId: customer.id,
        amount: amount,
        paymentMethod: paymentMethod,
        notes: notes,
        submissionId: submissionId,
      );
      _lastError = null;
      await _refreshAndAutoSync();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> reverseTransaction({
    required String transactionId,
    required String reason,
  }) async {
    try {
      await historyService.reverseTransaction(
        transactionId: transactionId,
        reason: reason,
      );
      _lastError = null;
      await _refreshAndAutoSync();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> updateSettings(MerchantSettings updated) async {
    await database.settings.save(updated);
    await _refreshAndAutoSync();
  }

  bool get isAdvancedMode => _settings.isAdvancedMode;
  bool get isSimpleMode => !_settings.isAdvancedMode;

  Future<void> setAdvancedMode(bool advanced) async {
    await updateSettings(_settings.copyWith(isAdvancedMode: advanced));
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    merchantController.removeListener(_onMerchantChanged);
    super.dispose();
  }
}
