import '../../core/money_math.dart';
import '../models/phase2_models.dart';
import '../repositories/merchant_repositories.dart';

class PaymentService {
  PaymentService(this._db);

  final VyaporaDatabase _db;

  Future<LocalTransaction> recordPayment({
    required String customerId,
    required double amount,
    required String paymentMethod,
    String notes = '',
    String? submissionId,
  }) async {
    if (!MoneyMath.isPositive(amount)) {
      throw ArgumentError('Payment amount must be greater than ₹0.');
    }

    final customer = await _db.customers.getById(customerId);
    if (customer == null) {
      throw StateError('Selected customer does not exist.');
    }

    final roundedAmount = MoneyMath.round2(amount);
    if (MoneyMath.isGreater(roundedAmount, customer.outstandingBalance)) {
      throw ArgumentError(
        'Payment ₹${roundedAmount.toStringAsFixed(2)} exceeds outstanding balance ₹${customer.outstandingBalance.toStringAsFixed(2)} for ${customer.name}.',
      );
    }

    return _db.payments.recordPayment(
      customer: customer,
      amount: roundedAmount,
      paymentMethod: paymentMethod,
      notes: notes,
      submissionId: submissionId,
    );
  }

  Future<List<LocalTransaction>> getPayments({String? customerId}) {
    return _db.payments.getPayments(customerId: customerId);
  }
}

