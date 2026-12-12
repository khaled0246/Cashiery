/// محرّك حسابات البيع — مصدر الحقيقة الوحيد للإجماليات.
///
/// يستخدم في: شاشة البيع، حفظ الفاتورة، الإيصال، ولوحة التحكم والتقارير.
/// كل المنطق نقي (pure) وقابل للاختبار بالكامل.
library;

import '../../core/utils/money.dart';
import '../entities/models.dart';

/// نتائج حساب بند واحد.
class LineTotals {
  final CartLine line;
  final Money gross;
  final Money discount;
  final Money net;
  final Money cost;
  final Money invoiceDiscountShare;

  const LineTotals({
    required this.line,
    required this.gross,
    required this.discount,
    required this.net,
    required this.cost,
    required this.invoiceDiscountShare,
  });

  /// الربح بعد توزيع خصم الفاتورة على البند.
  Money get profit => net - invoiceDiscountShare - cost;

  double get qtyValue => line.qty.asDouble;
}

/// إجماليات السلة كاملة.
class CartTotals {
  final List<LineTotals> lines;
  final Money itemsGross;
  final Money itemsDiscount;
  final Money itemsNet;
  final Money invoiceDiscount;
  final Money taxable;
  final Money tax;
  final Money total;
  final Money cost;
  final Money paid;
  final Money change;
  final Money due;
  final num taxRate;

  const CartTotals({
    required this.lines,
    required this.itemsGross,
    required this.itemsDiscount,
    required this.itemsNet,
    required this.invoiceDiscount,
    required this.taxable,
    required this.tax,
    required this.total,
    required this.cost,
    required this.paid,
    required this.change,
    required this.due,
    required this.taxRate,
  });

  static const CartTotals empty = CartTotals(
    lines: [],
    itemsGross: Money.zero(),
    itemsDiscount: Money.zero(),
    itemsNet: Money.zero(),
    invoiceDiscount: Money.zero(),
    taxable: Money.zero(),
    tax: Money.zero(),
    total: Money.zero(),
    cost: Money.zero(),
    paid: Money.zero(),
    change: Money.zero(),
    due: Money.zero(),
    taxRate: 0,
  );

  bool get isEmpty => lines.isEmpty;
  int get itemCount => lines.fold<int>(0, (s, l) => s + l.line.qty.milli);

  /// إجمالي الخصومات (بنود + فاتورة).
  Money get totalDiscount => itemsDiscount + invoiceDiscount;

  /// صافي الربح = الإجمالي − الضريبة − تكلفة البضاعة المباعة.
  Money get grossProfit => total - tax - cost;

  /// الربح كنسبة من الإجمالي.
  double get profitPercent => total.cents == 0 ? 0 : grossProfit.cents * 100 / total.cents;

  bool get hasDue => due.isPositive;
  bool get isFullyPaid => !due.isPositive;
}

/// نتيجة التحقق قبل إتمام البيع.
class SaleValidation {
  final List<String> errors;
  final List<String> warnings;

  const SaleValidation(this.errors, this.warnings);

  bool get isValid => errors.isEmpty;
}

class SaleCalculator {
  /// يحسب إجماليات السلة.
  ///
  /// [taxRate] نسبة مئوية (مثال 14).
  /// [taxInclusive] إذا كانت الأسعار شاملة الضريبة (الضريبة تُستخرج من الإجمالي).
  /// [paid] المبلغ المدفوع (للآجل/الجزئي). defaults إلى total عند الدفع الكامل.
  static CartTotals compute({
    required List<CartLine> lines,
    Discount invoiceDiscount = const Discount.none(),
    num taxRate = 0,
    bool taxEnabled = true,
    bool taxInclusive = false,
    Money? paid,
  }) {
    if (lines.isEmpty) {
      return CartTotals.empty;
    }

    final lt = <LineTotals>[];
    var gross = 0, discount = 0, net = 0, cost = 0;
    for (final l in lines) {
      final g = l.gross;
      final d = l.discountAmount;
      final n = l.netTotal;
      final c = l.costTotal;
      lt.add(LineTotals(
        line: l,
        gross: g,
        discount: d,
        net: n,
        cost: c,
        invoiceDiscountShare: const Money.zero(),
      ));
      gross += g.cents;
      discount += d.cents;
      net += n.cents;
      cost += c.cents;
    }

    final itemsNet = Money(net);
    // خصم الفاتورة لا يتجاوز صافي البنود
    final invDisc = invoiceDiscount.resolvedAmount(itemsNet).min(itemsNet);
    final taxable = itemsNet - invDisc;

    // توزيع خصم الفاتورة على البنود بنسبة صافي كل بند (لتقرير ربح المنتج)
    final shares = distributeProportionally(lt.map((e) => e.net).toList(), invDisc);
    final withShares = List<LineTotals>.generate(lt.length, (i) {
      final e = lt[i];
      return LineTotals(
        line: e.line,
        gross: e.gross,
        discount: e.discount,
        net: e.net,
        cost: e.cost,
        invoiceDiscountShare: shares[i],
      );
    }, growable: false);

    final rate = taxEnabled ? taxRate : 0;
    Money tax;
    Money total;
    if (taxInclusive && rate > 0) {
      // الضريبة مستخرجة من الأسعار: tax = taxable * r / (100 + r)
      final taxCents = (taxable.cents * rate / (100 + rate)).round();
      tax = Money(taxCents);
      total = taxable;
    } else {
      tax = taxable.percentage(rate);
      total = taxable + tax;
    }

    // المبلغ المُحصَّل قد يكون أكبر من الإجمالي ⇒ الباقي للعميل (change)،
    // والمدفوع المسجَّل على الفاتورة لا يتجاوز الإجمالي.
    final cashGiven = (paid ?? total).max(const Money.zero());
    final change = cashGiven.cents > total.cents ? cashGiven - total : const Money.zero();
    final paidAmount = cashGiven - change;
    final due = total - paidAmount;

    return CartTotals(
      lines: withShares,
      itemsGross: Money(gross),
      itemsDiscount: Money(discount),
      itemsNet: itemsNet,
      invoiceDiscount: invDisc,
      taxable: taxable,
      tax: tax,
      total: total,
      cost: Money(cost),
      paid: paidAmount,
      change: change,
      due: due.isNegative ? const Money.zero() : due,
      taxRate: rate,
    );
  }

  /// توليد بنود الفاتورة النهائية من إجماليات السلة (مع snapshot التكلفة والاسم).
  static List<SaleItem> buildSaleItems(CartTotals totals) {
    return totals.lines.map((e) {
      final l = e.line;
      return SaleItem(
        productId: l.product.id,
        productName: l.product.name,
        qty: l.qty,
        unitPrice: l.unitPrice,
        unitCost: l.unitCost,
        discount: l.discount,
        total: l.netTotal,
        unitName: l.product.unit.arabic,
      );
    }).toList(growable: false);
  }

  /// تحقق من صحة البيع قبل الحفظ.
  ///
  /// [customer] مطلوب للآجل. [creditOverridden] لتجاوز سقف الائتمان يدويًا.
  static SaleValidation validate({
    required CartTotals totals,
    required PaymentMethod method,
    Customer? customer,
    bool allowNegativeStock = false,
    bool creditOverridden = false,
  }) {
    final errors = <String>[];
    final warnings = <String>[];

    if (totals.isEmpty) {
      errors.add('السلة فارغة — أضف منتجًا أولًا.');
      return SaleValidation(errors, warnings);
    }

    // التحقق من الكميات والمخزون
    for (final e in totals.lines) {
      final p = e.line.product;
      if (e.line.qty.milli <= 0) {
        errors.add('كمية "${p.name}" يجب أن تكون أكبر من صفر.');
      }
      if (!allowNegativeStock && !p.allowSellWithoutStock && e.line.qty.milli > p.stockQty.milli) {
        errors.add('الكمية المطلوبة من "${p.name}" أكبر من المخزون المتاح (${p.stockQty.asDouble}).');
      }
      if (p.isExpiringSoon) {
        warnings.add('المنتج "${p.name}" قارب على انتهاء الصلاحية.');
      }
    }

    // الآجل يحتاج عميلًا
    if ((method == PaymentMethod.credit || method == PaymentMethod.partial) && customer == null) {
      errors.add('البيع الآجل يحتاج اختيار عميل.');
    }

    if (method == PaymentMethod.partial && !totals.hasDue) {
      warnings.add('الدفع الجزئي بلا متبقي — سيُسجل كدفع كامل.');
    }

    // سقف الائتمان
    if (customer != null && totals.hasDue && customer.creditLimit.isPositive && !creditOverridden) {
      final projected = customer.balance + totals.due;
      if (projected.cents > customer.creditLimit.cents) {
        errors.add(
          'تجاوز سقف الائتمان للعميل "${customer.name}" — المديونية بعد البيع: '
          '${(projected.cents / 100).toStringAsFixed(2)} من أصل ${(customer.creditLimit.cents / 100).toStringAsFixed(2)}.',
        );
      }
    }

    return SaleValidation(errors, warnings);
  }

  /// يقترح المبلغ المدفوع تلقائيًا حسب طريقة الدفع.
  static Money suggestedPaid(CartTotals totals, PaymentMethod method) {
    switch (method) {
      case PaymentMethod.credit:
        return const Money.zero();
      case PaymentMethod.cash:
      case PaymentMethod.wallet:
      case PaymentMethod.visa:
      case PaymentMethod.partial:
        return totals.total;
    }
  }
}
