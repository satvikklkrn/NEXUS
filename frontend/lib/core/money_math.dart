/// Decimal-safe monetary arithmetic using integer paise (1 INR = 100 paise)
/// to avoid IEEE-754 floating-point rounding drift in financial balances.
class MoneyMath {
  static int toPaise(double amount) => (amount * 100).round();

  static double fromPaise(int paise) => paise / 100.0;

  static double round2(double amount) => fromPaise(toPaise(amount));

  static double add(double a, double b) =>
      fromPaise(toPaise(a) + toPaise(b));

  static double subtract(double a, double b) =>
      fromPaise(toPaise(a) - toPaise(b));

  static double multiply(double unitPrice, int quantity) =>
      fromPaise(toPaise(unitPrice) * quantity);

  static bool isPositive(double amount) => toPaise(amount) > 0;

  static bool isGreater(double a, double b) => toPaise(a) > toPaise(b);

  static double clampZero(double amount) {
    final p = toPaise(amount);
    return p <= 0 ? 0.0 : fromPaise(p);
  }
}

