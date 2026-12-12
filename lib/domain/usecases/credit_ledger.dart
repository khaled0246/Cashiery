/// سياسة الائتمان والمديونية للعملاء والموردين.
library;

import '../../core/utils/money.dart';
import '../entities/models.dart';

class CreditPolicy {
  /// هل يمكن إتمام بيع آجل بهذا المبلغ؟
  static CreditDecision canCharge({
    required Customer customer,
    required Money amount,
    bool override = false,
  }) {
    if (!amount.isPositive) {
      return const CreditDecision(true, 'لا يوجد مبلغ آجل');
    }
    if (customer.creditLimit.isPositive) {
      final projected = customer.balance + amount;
      if (projected.cents > customer.creditLimit.cents && !override) {
        return CreditDecision(
          false,
          'تجاوز سقف الائتمان: المتاح ${_fmt(customer.creditLimit - customer.balance)} من أصل ${_fmt(customer.creditLimit)}',
        );
      }
    }
    return CreditDecision(true, 'الرصيد بعد العملية: ${_fmt(customer.balance + amount)}');
  }

  /// تحصيل دفعة من عميل: لا تتجاوز المديونية الحالية (إلا لتسجيل دفعة مقدّمة).
  static Money applyPayment({required Customer customer, required Money payment}) {
    final p = payment.cents > customer.balance.cents ? customer.balance : payment;
    return customer.balance - p;
  }

  /// الرصيد الجديد بعد قيد.
  static Money newBalance({required Money current, required Money debit, required Money credit}) =>
      current + debit - credit;

  static String _fmt(Money m) => '${(m.cents / 100).toStringAsFixed(2)}';
}

class CreditDecision {
  final bool allowed;
  final String message;
  const CreditDecision(this.allowed, this.message);
}
