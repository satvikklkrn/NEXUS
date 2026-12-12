import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../../core/app_config.dart';
import '../../data/remote/sync_api_client.dart';
import '../../domain/models/merchant_transaction.dart';
import '../../domain/models/phase2_models.dart';
import '../../domain/models/sync_models.dart';
import '../../domain/repositories/merchant_repositories.dart';
import '../../domain/services/billing_service.dart';
import '../../domain/services/dashboard_service.dart';
import '../../domain/services/inventory_service.dart';
import '../../domain/services/ledger_service.dart';
import '../../domain/services/payment_service.dart';
import '../../domain/services/sync_service.dart';
import '../../domain/services/transaction_history_service.dart';
import 'merchant_controller.dart';

/// Phase 03/04/05 Workspace Controller backed by [VyaporaDatabase],
/// dedicated domain services, and [SyncService].
class WorkspaceController extends ChangeNotifier {
  WorkspaceController({
    required this.database,
    required this.merchantController,
    SyncApiClient? apiClient,
    Connectivity? connectivity,
  })  : ledgerService = LedgerService(database),
        billingService = BillingService(database),
        paymentService = PaymentService(database),
        inventoryService = InventoryService(database),
        historyService = TransactionHistoryService(database),
        dashboardService = DashboardService(database),
        syncService = SyncService(
          database: database,
          apiClient: apiClient ?? merchantController.apiClient,
          merchantId: AppConfig.defaultMerchantId,
        ),
        _connectivity = connectivity ?? Connectivity() {
    merchantController.addListener(_onMerchantChanged);
  }

  final VyaporaDatabase database;
  final MerchantController merchantController;
  final LedgerService ledgerService;
  final BillingService billingService;
  final PaymentService paymentService;
  final InventoryService inventoryService;
  final TransactionHistoryService historyService;
  final DashboardService dashboardService;
  final SyncService syncService;
  final Connectivity _connectivity;

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  bool _showOnboarding = true;
  bool _isLoading = false;
  bool _initialized = false;
  String? _lastError;

  MerchantSettings _settings = MerchantSettings.defaults;
  List<Customer> _customers = [];
  List<Product> _products = [];
  List<LocalTransaction> _localTransactions = [];
  List<TransactionHistoryEntry> _historyEntries = [];
  List<OutboxOperation> _outboxOperations = [];
  List<EntityConflictRecord> _entityConflicts = [];
  DateTime? _lastOutboxSyncedAt;
  bool _isNetworkAvailable = true;
  bool _isServerAvailable = false;
  bool _isSyncing = false;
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
        } else if (wasOffline && _settings.autoSyncOnReconnect) {
          syncNow();
        } else {
          notifyListeners();
        }
      });
    } catch (e) {
      _lastError = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> refreshAll() async {
    _customers = await database.customers.getAll();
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

  Future<void> syncNow() async {
    if (_isSyncing) return;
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

    final result = await syncService.synchronize(
      onProgress: (msg) {
        _syncProgressMessage = msg;
        notifyListeners();
      },
    );

    _isServerAvailable = result.serverAvailable;
    _syncProgressMessage = result.message;
    _isSyncing = false;
    await refreshAll();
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
    String notes = '',
  }) async {
    try {
      await database.customers.add(
        name: name,
        phone: phone,
        address: address,
        openingBalance: openingBalance,
        notes: notes,
      );
      _lastError = null;
      await refreshAll();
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
    required String notes,
  }) async {
    try {
      await database.customers.update(
        existing.copyWith(
          name: name,
          phone: phone,
          address: address,
          notes: notes,
        ),
      );
      _lastError = null;
      await refreshAll();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> deleteCustomer(String id) async {
    try {
      await database.customers.delete(id);
      _lastError = null;
      await refreshAll();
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
      await refreshAll();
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
      await refreshAll();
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
      await refreshAll();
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
      await refreshAll();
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
      await refreshAll();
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
      await refreshAll();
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
      await refreshAll();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> updateSettings(MerchantSettings updated) async {
    await database.settings.save(updated);
    await refreshAll();
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    merchantController.removeListener(_onMerchantChanged);
    super.dispose();
  }
}
