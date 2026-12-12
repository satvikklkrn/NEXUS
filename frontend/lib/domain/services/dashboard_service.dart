import '../../core/money_math.dart';
import '../models/phase2_models.dart';
import '../repositories/merchant_repositories.dart';

class DashboardAnalytics {
  const DashboardAnalytics({
    required this.summary,
    required this.monthlySales,
    required this.recentTransactions,
  });

  final DashboardSummary summary;
  final double monthlySales;
  final List<LocalTransaction> recentTransactions;
}

class DashboardService {
  DashboardService(this._db);

  final VyaporaDatabase _db;

  Future<DashboardAnalytics> loadAnalytics() async {
    final summary = await _db.transactions.getDashboardSummary();
    final txs = await _db.transactions.getAll();
    final history = await _db.history.getHistory();
    final reversedIds = <String>{
      for (final h in history)
        if (h.actionType == 'transaction_reversed' &&
            h.relatedTransactionId.isNotEmpty)
          h.relatedTransactionId,
      for (final t in txs)
        if (t.txType == LocalTxType.reversal)
          ...?(() {
            final m = RegExp(r'^Reversal of ([^:]+):').firstMatch(t.itemDetails);
            return m != null ? [m.group(1)!] : null;
          })(),
    };
    final now = DateTime.now();

    var monthlyPaise = 0;
    for (final t in txs) {
      if (reversedIds.contains(t.id)) continue;
      final local = t.timestamp.toLocal();
      final isSale = t.txType == LocalTxType.cashSale ||
          t.txType == LocalTxType.creditSale;
      if (isSale && local.year == now.year && local.month == now.month) {
        monthlyPaise += MoneyMath.toPaise(t.totalAmount);
      }
    }

    return DashboardAnalytics(
      summary: summary,
      monthlySales: MoneyMath.fromPaise(monthlyPaise),
      recentTransactions: txs.take(10).toList(),
    );
  }
}

