import '../models/phase2_models.dart';
import '../repositories/merchant_repositories.dart';

class TransactionHistoryService {
  TransactionHistoryService(this._db);

  final VyaporaDatabase _db;

  Future<List<LocalTransaction>> getTransactions({LocalTxType? filterType}) {
    return _db.transactions.getAll(filterType: filterType);
  }

  Future<List<TransactionHistoryEntry>> getAuditTrail({
    String? relatedTransactionId,
  }) {
    return _db.history.getHistory(relatedTransactionId: relatedTransactionId);
  }

  Future<LocalTransaction> reverseTransaction({
    required String transactionId,
    required String reason,
  }) {
    if (reason.trim().isEmpty) {
      throw ArgumentError('A reason is required to reverse a transaction.');
    }
    return _db.transactions.reverseTransaction(
      transactionId: transactionId,
      reason: reason.trim(),
    );
  }
}

