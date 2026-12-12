import '../../core/money_math.dart';
import '../models/phase2_models.dart';
import '../repositories/merchant_repositories.dart';

class BillingCalculation {
  const BillingCalculation({
    required this.subtotal,
    required this.total,
    required this.paidAmount,
    required this.remainingCredit,
  });

  final double subtotal;
  final double total;
  final double paidAmount;
  final double remainingCredit;
}

class BillingService {
  BillingService(this._db);

  final VyaporaDatabase _db;

  static BillingCalculation calculate({
    required List<BillLineItem> items,
    required String paymentMode,
    required double enteredPaidAmount,
  }) {
    var totalPaise = 0;
    for (final item in items) {
      totalPaise += MoneyMath.toPaise(item.product.sellingPrice) * item.quantity;
    }
    final total = MoneyMath.fromPaise(totalPaise);

    final double paid;
    if (paymentMode == 'cash' || paymentMode == 'upi') {
      paid = total;
    } else if (paymentMode == 'credit') {
      paid = 0.0;
    } else {
      paid = MoneyMath.round2(enteredPaidAmount.clamp(0.0, total));
    }

    final remaining = MoneyMath.clampZero(MoneyMath.subtract(total, paid));
    return BillingCalculation(
      subtotal: total,
      total: total,
      paidAmount: paid,
      remainingCredit: remaining,
    );
  }

  Future<LocalTransaction> createBill({
    required String customerId,
    required List<BillLineItem> items,
    required String paymentMode,
    required double enteredPaidAmount,
    String notes = '',
    String? submissionId,
  }) async {
    if (items.isEmpty) {
      throw ArgumentError('Select at least one product for billing.');
    }

    final customer = await _db.customers.getById(customerId);
    if (customer == null) {
      throw StateError('Selected customer does not exist.');
    }

    // Validate all quantities and stock availability against current DB state
    final validatedItems = <BillLineItem>[];
    for (final item in items) {
      if (item.quantity <= 0) {
        throw ArgumentError('Quantity for ${item.product.name} must be > 0.');
      }
      final currentProd = await _db.inventory.getById(item.product.id);
      if (currentProd == null) {
        throw StateError('Product "${item.product.name}" no longer exists.');
      }
      if (item.quantity > currentProd.currentStock) {
        throw StateError(
          'Insufficient stock for ${currentProd.name}: requested ${item.quantity}, available ${currentProd.currentStock}.',
        );
      }
      validatedItems.add(
        BillLineItem(product: currentProd, quantity: item.quantity),
      );
    }

    final calc = calculate(
      items: validatedItems,
      paymentMode: paymentMode,
      enteredPaidAmount: enteredPaidAmount,
    );

    if (paymentMode == 'partial' &&
        (!MoneyMath.isPositive(calc.paidAmount) ||
            !MoneyMath.isGreater(calc.total, calc.paidAmount))) {
      throw ArgumentError(
        'Partial payment must be greater than ₹0 and less than total bill ₹${calc.total.toStringAsFixed(2)}.',
      );
    }

    return _db.transactions.recordSale(
      customer: customer,
      items: validatedItems,
      paymentMode: paymentMode,
      paidAmount: calc.paidAmount,
      notes: notes,
      submissionId: submissionId,
    );
  }
}

