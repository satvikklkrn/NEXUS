import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../../data/remote/sync_api_client.dart';
import '../../data/sync/sync_engine.dart';
import '../../domain/models/merchant_transaction.dart';
import '../../domain/models/sync_models.dart';
import '../../domain/repositories/local_store.dart';

class MerchantController extends ChangeNotifier {
  MerchantController({
    required this.localStore,
    required this.apiClient,
    required this.syncEngine,
    Connectivity? connectivity,
    this.enableAutoSync = true,
  }) : _connectivity = connectivity ?? Connectivity();

  final LocalStore localStore;
  final SyncApiClient apiClient;
  final SyncEngine syncEngine;
  final Connectivity _connectivity;

  /// Legacy auto-sync toggle. Disabled in app startup because
  /// [WorkspaceController] owns the authoritative [SyncService].
  final bool enableAutoSync;

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  List<MerchantTransaction> _transactions = [];
  List<SyncQueueItem> _pendingQueue = [];
  List<SyncConflict> _conflicts = [];
  DateTime? _lastSyncedAt;
  bool _isOnline = true;
  bool _isSyncing = false;
  bool _initialized = false;
  String? _statusMessage;

  List<MerchantTransaction> get transactions => _transactions;
  List<SyncQueueItem> get pendingQueue => _pendingQueue;
  List<SyncConflict> get conflicts => _conflicts;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  bool get isOnline => _isOnline;
  bool get isSyncing => _isSyncing;
  bool get initialized => _initialized;
  String? get statusMessage => _statusMessage;

  double get totalSales => _transactions
      .where((t) => t.txType == TxType.sale)
      .fold(0.0, (sum, t) => sum + t.amount);

  double get totalExpenses => _transactions
      .where((t) => t.txType == TxType.expense)
      .fold(0.0, (sum, t) => sum + t.amount);

  double get netCashflow => totalSales - totalExpenses;

  double get creditOutstanding {
    final given = _transactions
        .where((t) => t.txType == TxType.creditGiven)
        .fold(0.0, (sum, t) => sum + t.amount);
    final received = _transactions
        .where((t) => t.txType == TxType.creditReceived)
        .fold(0.0, (sum, t) => sum + t.amount);
    return (given - received).clamp(0.0, double.infinity);
  }

  Future<void> init() async {
    await localStore.init();
    await _reloadLocalState();
    _initialized = true;
    notifyListeners();

    final initialConnectivity = await _connectivity.checkConnectivity();
    _isOnline = !initialConnectivity.contains(ConnectivityResult.none);
    if (!enableAutoSync) {
      return;
    }

    _connectivitySub = _connectivity.onConnectivityChanged.listen((results) {
      final nowOnline = !results.contains(ConnectivityResult.none);
      if (nowOnline && !_isOnline) {
        _isOnline = true;
        syncNow();
      } else {
        _isOnline = nowOnline;
        notifyListeners();
      }
    });

    if (_isOnline) {
      await syncNow();
    }
  }

  Future<void> _reloadLocalState() async {
    _transactions = await localStore.getTransactions();
    _pendingQueue = await localStore.getPendingQueue();
    _conflicts = await localStore.getConflicts();
    _lastSyncedAt = await localStore.getLastSyncedAt();
  }

  Future<void> addTransaction({
    required String customerName,
    required TxType txType,
    required double amount,
    required String paymentMethod,
    String notes = '',
  }) async {
    await syncEngine.createLocalTransaction(
      customerName: customerName,
      txType: txType,
      amount: amount,
      paymentMethod: paymentMethod,
      notes: notes,
    );
    await _reloadLocalState();
    _statusMessage = _isOnline
        ? 'Saved locally & syncing...'
        : 'Saved offline. Queued for sync.';
    notifyListeners();

    if (_isOnline) {
      await syncNow();
    }
  }

  Future<void> editTransaction(
    MerchantTransaction existing, {
    required String customerName,
    required TxType txType,
    required double amount,
    required String paymentMethod,
    required String notes,
  }) async {
    await syncEngine.updateLocalTransaction(
      existing,
      customerName: customerName,
      txType: txType,
      amount: amount,
      paymentMethod: paymentMethod,
      notes: notes,
    );
    await _reloadLocalState();
    _statusMessage = 'Updated locally. Pending sync.';
    notifyListeners();

    if (_isOnline) {
      await syncNow();
    }
  }

  Future<void> syncNow() async {
    if (_isSyncing) return;
    _isSyncing = true;
    notifyListeners();

    final serverReachable = await apiClient.checkHealth();
    if (!serverReachable) {
      _isOnline = false;
      _isSyncing = false;
      _statusMessage = 'Offline mode: changes safely persisted locally.';
      notifyListeners();
      return;
    }

    _isOnline = true;
    final summary = await syncEngine.synchronize();
    await _reloadLocalState();
    _isSyncing = false;

    if (summary.hasError) {
      _statusMessage = 'Sync paused: ${summary.errorMessage}';
    } else if (summary.conflictCount > 0) {
      _statusMessage =
          '${summary.conflictCount} conflict(s) detected. Review in Sync tab.';
    } else {
      _statusMessage =
          'Synced (${summary.pushedCount} pushed, ${summary.pulledCount} pulled)';
    }
    notifyListeners();
  }

  Future<void> resolveConflict(SyncConflict conflict, String strategy) async {
    await syncEngine.resolveConflict(conflict: conflict, strategy: strategy);
    await _reloadLocalState();
    _statusMessage = 'Conflict resolved ($strategy)';
    notifyListeners();
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    super.dispose();
  }
}

