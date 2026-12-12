import '../../core/money_math.dart';
import '../models/phase2_models.dart';
import '../repositories/merchant_repositories.dart';

enum ReportDatePreset {
  today('Today'),
  yesterday('Yesterday'),
  last7Days('Last 7 Days'),
  last30Days('Last 30 Days'),
  thisMonth('This Month'),
  previousMonth('Previous Month'),
  custom('Custom Range');

  const ReportDatePreset(this.label);
  final String label;
}

class ReportDateRange {
  const ReportDateRange({
    required this.start,
    required this.end,
    required this.label,
  });

  final DateTime start; // local inclusive start
  final DateTime end; // local inclusive end
  final String label;

  static ReportDateRange fromPreset(
    ReportDatePreset preset, {
    DateTime? nowOverride,
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    final now = nowOverride ?? DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);

    switch (preset) {
      case ReportDatePreset.today:
        return ReportDateRange(start: todayStart, end: todayEnd, label: 'Today');
      case ReportDatePreset.yesterday:
        final y = todayStart.subtract(const Duration(days: 1));
        return ReportDateRange(
          start: y,
          end: DateTime(y.year, y.month, y.day, 23, 59, 59, 999),
          label: 'Yesterday',
        );
      case ReportDatePreset.last7Days:
        return ReportDateRange(
          start: todayStart.subtract(const Duration(days: 6)),
          end: todayEnd,
          label: 'Last 7 Days',
        );
      case ReportDatePreset.last30Days:
        return ReportDateRange(
          start: todayStart.subtract(const Duration(days: 29)),
          end: todayEnd,
          label: 'Last 30 Days',
        );
      case ReportDatePreset.thisMonth:
        return ReportDateRange(
          start: DateTime(now.year, now.month, 1),
          end: todayEnd,
          label: 'This Month',
        );
      case ReportDatePreset.previousMonth:
        final prevMonth = DateTime(now.year, now.month - 1, 1);
        final prevEnd = DateTime(now.year, now.month, 0, 23, 59, 59, 999);
        return ReportDateRange(
          start: prevMonth,
          end: prevEnd,
          label: 'Previous Month',
        );
      case ReportDatePreset.custom:
        final s = customStart ?? todayStart;
        final e = customEnd ?? todayEnd;
        return ReportDateRange(
          start: DateTime(s.year, s.month, s.day),
          end: DateTime(e.year, e.month, e.day, 23, 59, 59, 999),
          label: 'Custom Range',
        );
    }
  }

  bool containsUtc(DateTime utcTimestamp) {
    final local = utcTimestamp.toLocal();
    return !local.isBefore(start) && !local.isAfter(end);
  }
}

class TopSellingProduct {
  const TopSellingProduct({
    required this.productName,
    required this.quantitySold,
    required this.estimatedRevenue,
  });

  final String productName;
  final int quantitySold;
  final double estimatedRevenue;
}

class TrendDataPoint {
  const TrendDataPoint({
    required this.label,
    required this.sales,
    required this.cashSales,
    required this.creditSales,
    required this.paymentsReceived,
  });

  final String label;
  final double sales;
  final double cashSales;
  final double creditSales;
  final double paymentsReceived;
}

class DailyBusinessReport {
  const DailyBusinessReport({
    required this.date,
    required this.totalSales,
    required this.cashSales,
    required this.creditSales,
    required this.paymentsReceived,
    required this.transactionCount,
    required this.customersServed,
    required this.outstandingCredit,
    required this.productsSold,
    required this.stockAdjustments,
    required this.pendingSyncCount,
  });

  final DateTime date;
  final double totalSales;
  final double cashSales;
  final double creditSales;
  final double paymentsReceived;
  final int transactionCount;
  final int customersServed;
  final double outstandingCredit;
  final int productsSold;
  final int stockAdjustments;
  final int pendingSyncCount;

  bool get hasPendingSync => pendingSyncCount > 0;
}

class MonthlyBusinessReport {
  const MonthlyBusinessReport({
    required this.year,
    required this.month,
    required this.totalSales,
    required this.cashSales,
    required this.creditSales,
    required this.totalPaymentsCollected,
    required this.outstandingCredit,
    required this.salesCount,
    required this.paymentsCount,
    required this.topSellingProducts,
    required this.lowStockProducts,
    required this.customerBalances,
    this.previousMonthSales,
    this.salesChangePercent,
    required this.pendingSyncCount,
  });

  final int year;
  final int month;
  final double totalSales;
  final double cashSales;
  final double creditSales;
  final double totalPaymentsCollected;
  final double outstandingCredit;
  final int salesCount;
  final int paymentsCount;
  final List<TopSellingProduct> topSellingProducts;
  final List<Product> lowStockProducts;
  final List<Customer> customerBalances;
  final double? previousMonthSales;
  final double? salesChangePercent;
  final int pendingSyncCount;

  bool get hasPendingSync => pendingSyncCount > 0;
}

class InventoryReport {
  const InventoryReport({
    required this.totalProducts,
    this.costValuation,
    required this.costedProductCount,
    required this.lowStockProducts,
    required this.outOfStockProducts,
    required this.stockAdditionsCount,
    required this.stockReductionsCount,
    required this.movements,
    required this.topSellingProducts,
  });

  final int totalProducts;
  final double? costValuation;
  final int costedProductCount;
  final List<Product> lowStockProducts;
  final List<Product> outOfStockProducts;
  final int stockAdditionsCount;
  final int stockReductionsCount;
  final List<LocalTransaction> movements;
  final List<TopSellingProduct> topSellingProducts;
}

class ReportsService {
  ReportsService(this._db);

  final VyaporaDatabase _db;

  Future<DailyBusinessReport> getDailyReport(DateTime date) async {
    final range = ReportDateRange(
      start: DateTime(date.year, date.month, date.day),
      end: DateTime(date.year, date.month, date.day, 23, 59, 59, 999),
      label: 'Daily',
    );
    final allTxs = await _db.transactions.getAll();
    final reversedIds = await _getReversedIds(allTxs);
    final customers = await _db.customers.getAll();
    final pendingOps = await _db.outbox.getPendingAndFailed();

    final dayTxs = allTxs.where((t) => range.containsUtc(t.timestamp)).toList();

    var totalSalesPaise = 0;
    var cashSalesPaise = 0;
    var creditSalesPaise = 0;
    var paymentsReceivedPaise = 0;
    var productsSold = 0;
    var stockAdjustments = 0;
    final servedCustomers = <String>{};

    for (final t in dayTxs) {
      if (reversedIds.contains(t.id)) continue;
      if (t.txType == LocalTxType.cashSale) {
        final totalP = MoneyMath.toPaise(t.totalAmount);
        final paidP = MoneyMath.toPaise(t.paymentAmount);
        totalSalesPaise += totalP;
        cashSalesPaise += totalP;
        paymentsReceivedPaise += paidP;
        productsSold += _countItemsSold(t.itemDetails);
        if (t.customerId != null) servedCustomers.add(t.customerId!);
      } else if (t.txType == LocalTxType.creditSale) {
        final totalP = MoneyMath.toPaise(t.totalAmount);
        final paidP = MoneyMath.toPaise(t.paymentAmount);
        final creditPortionP = totalP - paidP;
        totalSalesPaise += totalP;
        cashSalesPaise += paidP;
        creditSalesPaise += creditPortionP > 0 ? creditPortionP : 0;
        paymentsReceivedPaise += paidP; // Never count unpaid credit as cash received
        productsSold += _countItemsSold(t.itemDetails);
        if (t.customerId != null) servedCustomers.add(t.customerId!);
      } else if (t.txType == LocalTxType.payment) {
        paymentsReceivedPaise += MoneyMath.toPaise(t.paymentAmount);
        if (t.customerId != null) servedCustomers.add(t.customerId!);
      } else if (t.txType == LocalTxType.stockAdjustment) {
        stockAdjustments++;
      }
    }

    var totalDuePaise = 0;
    for (final c in customers) {
      totalDuePaise += MoneyMath.toPaise(c.outstandingBalance);
    }

    return DailyBusinessReport(
      date: DateTime(date.year, date.month, date.day),
      totalSales: MoneyMath.fromPaise(totalSalesPaise),
      cashSales: MoneyMath.fromPaise(cashSalesPaise),
      creditSales: MoneyMath.fromPaise(creditSalesPaise),
      paymentsReceived: MoneyMath.fromPaise(paymentsReceivedPaise),
      transactionCount: dayTxs.length,
      customersServed: servedCustomers.length,
      outstandingCredit: MoneyMath.fromPaise(totalDuePaise),
      productsSold: productsSold,
      stockAdjustments: stockAdjustments,
      pendingSyncCount: pendingOps.length,
    );
  }

  Future<MonthlyBusinessReport> getMonthlyReport(int year, int month) async {
    final start = DateTime(year, month, 1);
    final end = DateTime(year, month + 1, 0, 23, 59, 59, 999);
    final range = ReportDateRange(start: start, end: end, label: '$year-$month');

    final prevDate = DateTime(year, month - 1, 1);
    final prevRange = ReportDateRange(
      start: prevDate,
      end: DateTime(prevDate.year, prevDate.month + 1, 0, 23, 59, 59, 999),
      label: 'Previous Month',
    );

    final allTxs = await _db.transactions.getAll();
    final reversedIds = await _getReversedIds(allTxs);
    final customers = await _db.customers.getAll();
    final products = await _db.inventory.getAll();
    final pendingOps = await _db.outbox.getPendingAndFailed();

    final monthTxs = allTxs.where((t) => range.containsUtc(t.timestamp)).toList();
    final prevMonthTxs =
        allTxs.where((t) => prevRange.containsUtc(t.timestamp)).toList();

    var totalSalesPaise = 0;
    var cashSalesPaise = 0;
    var creditSalesPaise = 0;
    var paymentsCollectedPaise = 0;
    var salesCount = 0;
    var paymentsCount = 0;

    for (final t in monthTxs) {
      if (reversedIds.contains(t.id)) continue;
      if (t.txType == LocalTxType.cashSale || t.txType == LocalTxType.creditSale) {
        salesCount++;
        final totalP = MoneyMath.toPaise(t.totalAmount);
        final paidP = MoneyMath.toPaise(t.paymentAmount);
        final creditP = totalP - paidP;
        totalSalesPaise += totalP;
        cashSalesPaise += paidP;
        creditSalesPaise += creditP > 0 ? creditP : 0;
        paymentsCollectedPaise += paidP;
      } else if (t.txType == LocalTxType.payment) {
        paymentsCount++;
        paymentsCollectedPaise += MoneyMath.toPaise(t.paymentAmount);
      }
    }

    var prevSalesPaise = 0;
    var hasPrevData = false;
    for (final t in prevMonthTxs) {
      if (reversedIds.contains(t.id)) continue;
      if (t.txType == LocalTxType.cashSale || t.txType == LocalTxType.creditSale) {
        hasPrevData = true;
        prevSalesPaise += MoneyMath.toPaise(t.totalAmount);
      }
    }

    double? prevMonthSales;
    double? salesChangePercent;
    if (hasPrevData && prevSalesPaise > 0) {
      prevMonthSales = MoneyMath.fromPaise(prevSalesPaise);
      salesChangePercent =
          ((totalSalesPaise - prevSalesPaise) / prevSalesPaise) * 100.0;
    }

    var totalDuePaise = 0;
    for (final c in customers) {
      totalDuePaise += MoneyMath.toPaise(c.outstandingBalance);
    }

    final sortedCustomers = customers
        .where((c) => MoneyMath.isPositive(c.outstandingBalance))
        .toList()
      ..sort((a, b) => b.outstandingBalance.compareTo(a.outstandingBalance));

    return MonthlyBusinessReport(
      year: year,
      month: month,
      totalSales: MoneyMath.fromPaise(totalSalesPaise),
      cashSales: MoneyMath.fromPaise(cashSalesPaise),
      creditSales: MoneyMath.fromPaise(creditSalesPaise),
      totalPaymentsCollected: MoneyMath.fromPaise(paymentsCollectedPaise),
      outstandingCredit: MoneyMath.fromPaise(totalDuePaise),
      salesCount: salesCount,
      paymentsCount: paymentsCount,
      topSellingProducts: _computeTopSelling(monthTxs, products, reversedIds),
      lowStockProducts: products.where((p) => p.isLowStock).toList(),
      customerBalances: sortedCustomers,
      previousMonthSales: prevMonthSales,
      salesChangePercent: salesChangePercent,
      pendingSyncCount: pendingOps.length,
    );
  }

  Future<InventoryReport> getInventoryReport({ReportDateRange? range}) async {
    final products = await _db.inventory.getAll();
    final allTxs = await _db.transactions.getAll();
    final reversedIds = await _getReversedIds(allTxs);

    final scopedTxs = range == null
        ? allTxs
        : allTxs.where((t) => range.containsUtc(t.timestamp)).toList();

    var costPaise = 0;
    var costedCount = 0;
    for (final p in products) {
      if (p.purchasePrice != null) {
        costedCount++;
        costPaise += MoneyMath.toPaise(p.purchasePrice!) * p.stockQty;
      }
    }

    final movements = scopedTxs
        .where((t) => t.txType == LocalTxType.stockAdjustment)
        .toList();

    var additions = 0;
    var reductions = 0;
    for (final m in movements) {
      if (m.itemDetails.contains('(+')) {
        additions++;
      } else {
        reductions++;
      }
    }

    return InventoryReport(
      totalProducts: products.length,
      costValuation: costedCount > 0 ? MoneyMath.fromPaise(costPaise) : null,
      costedProductCount: costedCount,
      lowStockProducts: products.where((p) => p.isLowStock).toList(),
      outOfStockProducts: products.where((p) => p.stockQty <= 0).toList(),
      stockAdditionsCount: additions,
      stockReductionsCount: reductions,
      movements: movements,
      topSellingProducts: _computeTopSelling(scopedTxs, products, reversedIds),
    );
  }

  Future<List<Customer>> getCustomerOutstandingReport({
    String query = '',
    bool onlyWithBalance = false,
  }) async {
    final customers = await _db.customers.getAll(query: query);
    final filtered = onlyWithBalance
        ? customers.where((c) => MoneyMath.isPositive(c.outstandingBalance)).toList()
        : customers.toList();
    filtered.sort((a, b) => b.outstandingBalance.compareTo(a.outstandingBalance));
    return filtered;
  }

  Future<List<TrendDataPoint>> getDailyTrend(ReportDateRange range) async {
    final allTxs = await _db.transactions.getAll();
    final reversedIds = await _getReversedIds(allTxs);
    final scoped = allTxs.where((t) => range.containsUtc(t.timestamp)).toList();

    final Map<String, _TrendAccumulator> buckets = {};
    var cursor = DateTime(range.start.year, range.start.month, range.start.day);
    final endDay = DateTime(range.end.year, range.end.month, range.end.day);
    while (!cursor.isAfter(endDay)) {
      final key = '${cursor.month}/${cursor.day}';
      buckets[key] = _TrendAccumulator();
      cursor = cursor.add(const Duration(days: 1));
    }

    for (final t in scoped) {
      if (reversedIds.contains(t.id)) continue;
      final local = t.timestamp.toLocal();
      final key = '${local.month}/${local.day}';
      final acc = buckets[key];
      if (acc == null) continue;
      if (t.txType == LocalTxType.cashSale || t.txType == LocalTxType.creditSale) {
        final totalP = MoneyMath.toPaise(t.totalAmount);
        final paidP = MoneyMath.toPaise(t.paymentAmount);
        final creditP = totalP - paidP;
        acc.sales += totalP;
        acc.cash += paidP;
        acc.credit += creditP > 0 ? creditP : 0;
        acc.payments += paidP;
      } else if (t.txType == LocalTxType.payment) {
        acc.payments += MoneyMath.toPaise(t.paymentAmount);
      }
    }

    return buckets.entries
        .map(
          (e) => TrendDataPoint(
            label: e.key,
            sales: MoneyMath.fromPaise(e.value.sales),
            cashSales: MoneyMath.fromPaise(e.value.cash),
            creditSales: MoneyMath.fromPaise(e.value.credit),
            paymentsReceived: MoneyMath.fromPaise(e.value.payments),
          ),
        )
        .toList();
  }

  static int _countItemsSold(String itemDetails) {
    var count = 0;
    for (final match in RegExp(r'x(\d+)').allMatches(itemDetails)) {
      count += int.tryParse(match.group(1)!) ?? 0;
    }
    return count;
  }

  Future<Set<String>> _getReversedIds(List<LocalTransaction> txs) async {
    final history = await _db.history.getHistory();
    final ids = <String>{};
    for (final h in history) {
      if (h.actionType == 'transaction_reversed' &&
          h.relatedTransactionId.isNotEmpty) {
        ids.add(h.relatedTransactionId);
      }
    }
    for (final t in txs) {
      if (t.txType == LocalTxType.reversal) {
        final m = RegExp(r'^Reversal of ([^:]+):').firstMatch(t.itemDetails);
        if (m != null) ids.add(m.group(1)!);
      }
    }
    return ids;
  }

  static List<TopSellingProduct> _computeTopSelling(
    List<LocalTransaction> txs,
    List<Product> products, [
    Set<String> reversedIds = const {},
  ]) {
    final priceMap = {for (final p in products) p.name: p.sellingPrice};
    final qtyMap = <String, int>{};

    for (final t in txs) {
      if (reversedIds.contains(t.id)) continue;
      if (t.txType != LocalTxType.cashSale && t.txType != LocalTxType.creditSale) {
        continue;
      }
      for (final part in t.itemDetails.split(',')) {
        final trimmed = part.trim();
        final match = RegExp(r'^(.+?)\s+x(\d+)$').firstMatch(trimmed);
        if (match != null) {
          final name = match.group(1)!.trim();
          final qty = int.tryParse(match.group(2)!) ?? 0;
          qtyMap[name] = (qtyMap[name] ?? 0) + qty;
        }
      }
    }

    final list = qtyMap.entries
        .map(
          (e) => TopSellingProduct(
            productName: e.key,
            quantitySold: e.value,
            estimatedRevenue: MoneyMath.multiply(priceMap[e.key] ?? 0.0, e.value),
          ),
        )
        .toList()
      ..sort((a, b) => b.quantitySold.compareTo(a.quantitySold));
    return list;
  }
}

class _TrendAccumulator {
  int sales = 0;
  int cash = 0;
  int credit = 0;
  int payments = 0;
}

