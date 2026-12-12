import '../../core/money_math.dart';
import '../models/phase2_models.dart';
import '../repositories/merchant_repositories.dart';

class CustomerLedgerView {
  const CustomerLedgerView({
    required this.customer,
    required this.totalCredit,
    required this.totalPayments,
    required this.outstandingBalance,
    required this.transactions,
  });

  final Customer customer;
  final double totalCredit;
  final double totalPayments;
  final double outstandingBalance;
  final List<LocalTransaction> transactions;
}

class LedgerService {
  LedgerService(this._db);

  final VyaporaDatabase _db;

  Future<CustomerLedgerView> getCustomerLedger(
    String customerId, {
    DateTime? fromDate,
    DateTime? toDate,
    LocalTxType? filterType,
  }) async {
    final customer = await _db.customers.getById(customerId);
    if (customer == null) {
      throw StateError('Customer not found.');
    }

    final allTxs = await _db.transactions.getAll();
    final customerTxs = allTxs.where((t) {
      if (t.customerId != customerId) return false;
      if (filterType != null && t.txType != filterType) return false;
      if (fromDate != null && t.timestamp.isBefore(fromDate.toUtc())) {
        return false;
      }
      if (toDate != null && t.timestamp.isAfter(toDate.toUtc())) {
        return false;
      }
      return true;
    }).toList();

    final outstanding = MoneyMath.clampZero(
      MoneyMath.subtract(customer.totalCreditGiven, customer.totalPaid),
    );

    return CustomerLedgerView(
      customer: customer,
      totalCredit: MoneyMath.round2(customer.totalCreditGiven),
      totalPayments: MoneyMath.round2(customer.totalPaid),
      outstandingBalance: outstanding,
      transactions: customerTxs,
    );
  }
}

