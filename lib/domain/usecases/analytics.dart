/// حسابات لوحة التحكم والتقارير: المبيعات، صافي الربح، المخزون، الآجل، الأكثر مبيعًا.
/// كل الدوال نقية وتعمل على قوائم الفواتير/المصروفات/المنتجات.
library;

import '../../core/utils/money.dart';
import '../entities/models.dart';

/// إحصاءات فترة زمنية.
class PeriodStats {
  final DateTime from;
  final DateTime to;
  final Money sales; // صافي المبيعات بدون ضريبة
  final Money salesWithTax; // الإجمالي المدفوع من العميل
  final Money returns;
  final Money cost; // تكلفة البضاعة المباعة
  final Money discounts;
  final Money tax;
  final Money expenses;
  final Money netProfit;
  final int invoiceCount;
  final Money averageInvoice;

  const PeriodStats({
    required this.from,
    required this.to,
    required this.sales,
    required this.salesWithTax,
    required this.returns,
    required this.cost,
    required this.discounts,
    required this.tax,
    required this.expenses,
    required this.netProfit,
    required this.invoiceCount,
    required this.averageInvoice,
  });

  /// إحصاءات فارغة (بداية حقبة زمنية كقيمة محايدة).
  /// ملاحظة: `static final` لأن DateTime ليس const.
  static final PeriodStats empty = PeriodStats(
    from: DateTime.fromMillisecondsSinceEpoch(0),
    to: DateTime.fromMillisecondsSinceEpoch(0),
    sales: Money.zero(),
    salesWithTax: Money.zero(),
    returns: Money.zero(),
    cost: Money.zero(),
    discounts: Money.zero(),
    tax: Money.zero(),
    expenses: Money.zero(),
    netProfit: Money.zero(),
    invoiceCount: 0,
    averageInvoice: Money.zero(),
  );

}

/// فئة لتحليل المبيعات على مستوى المنتجات.
class ProductSalesStat {
  final int productId;
  final String name;
  final Qty qtySold;
  final Money revenue;
  final Money profit;

  const ProductSalesStat({
    required this.productId,
    required this.name,
    required this.qtySold,
    required this.revenue,
    required this.profit,
  });
}

/// نقطة على الرسم البياني اليومي.
class DailyPoint {
  final DateTime day;
  final Money sales;
  final Money profit;

  const DailyPoint(this.day, this.sales, this.profit);
}

class Analytics {
  /// يحسب إحصاءات فترة. [invoices] تشمل فواتير ومرتجعات (isReturn).
  static PeriodStats periodStats({
    required List<SaleInvoice> invoices,
    required List<Expense> expenses,
    required DateTime from,
    required DateTime to,
  }) {
    var sales = 0, salesWithTax = 0, returns = 0, cost = 0, discounts = 0, tax = 0;
    var count = 0;

    bool inRange(DateTime d) => !d.isBefore(from) && d.isBefore(to);

    for (final inv in invoices) {
      if (inv.status != SaleStatus.completed) continue;
      if (!inRange(inv.createdAt)) continue;

      if (inv.isReturn) {
        // المرتجع يُخزَّن بقيم سالبة؛ نستخدم القيمة المطلقة ثم نطرحها من الإجماليات.
        final rTotal = inv.total.cents.abs();
        final rCost = inv.costTotal.cents.abs();
        returns += rTotal;
        cost -= rCost; // إعادة التكلفة للمخزون
        discounts -= inv.discountTotal.cents.abs();
        tax -= inv.taxAmount.cents.abs();
        continue;
      }

      count++;
      sales += (inv.total - inv.taxAmount).cents; // صافي المبيعات
      salesWithTax += inv.total.cents;
      cost += inv.costTotal.cents;
      discounts += inv.discountTotal.cents;
      tax += inv.taxAmount.cents;
    }

    // صافي المبيعات بعد المرتجعات
    final netSales = sales - returns;
    final netCost = cost; // المرتجع خصم التكلفة أعلاه
    final periodExpenses = expenses
        .where((e) => inRange(e.createdAt))
        .fold<int>(0, (s, e) => s + e.amount.cents);

    final profit = netSales - netCost - periodExpenses;

    return PeriodStats(
      from: from,
      to: to,
      sales: Money(netSales),
      salesWithTax: Money(salesWithTax - returns),
      returns: Money(returns),
      cost: Money(netCost),
      discounts: Money(discounts),
      tax: Money(tax),
      expenses: Money(periodExpenses),
      netProfit: Money(profit),
      invoiceCount: count,
      averageInvoice: Money(count == 0 ? 0 : (netSales / count).round()),
    );
  }

  /// إجمالي المبيعات لكل يوم في نطاق (لرسم بياني).
  static List<DailyPoint> dailySeries({
    required List<SaleInvoice> invoices,
    required List<Expense> expenses,
    required DateTime from,
    required DateTime to,
  }) {
    final days = <DateTime>[];
    var cursor = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day);
    while (!cursor.isAfter(end)) {
      days.add(cursor);
      cursor = cursor.add(const Duration(days: 1));
    }
    return days.map((d) {
      final next = d.add(const Duration(days: 1));
      final s = periodStats(invoices: invoices, expenses: expenses, from: d, to: next);
      return DailyPoint(d, s.sales, s.netProfit);
    }).toList(growable: false);
  }

  /// الأكثر مبيعًا أو الأكثر ربحًا، من فواتير الفترة.
  static List<ProductSalesStat> topProducts({
    required List<SaleInvoice> invoices,
    required DateTime from,
    required DateTime to,
    bool byProfit = false,
    int limit = 10,
  }) {
    final map = <int, ProductSalesStat>{};
    for (final inv in invoices) {
      if (inv.status != SaleStatus.completed) continue;
      if (inv.createdAt.isBefore(from) || !inv.createdAt.isBefore(to)) continue;
      final sign = inv.isReturn ? -1 : 1;
      for (final item in inv.items) {
        final prev = map[item.productId];
        final qty = Qty(item.qty.milli * sign);
        final revenue = Money(item.total.cents * sign);
        final profit = Money(item.profit.cents * sign);
        map[item.productId] = ProductSalesStat(
          productId: item.productId,
          name: prev?.name ?? item.productName,
          qtySold: (prev?.qtySold ?? const Qty.zero()) + qty,
          revenue: (prev?.revenue ?? const Money.zero()) + revenue,
          profit: (prev?.profit ?? const Money.zero()) + profit,
        );
      }
    }
    final list = map.values.toList();
    list.sort((a, b) => byProfit
        ? b.profit.cents.compareTo(a.profit.cents)
        : b.qtySold.milli.compareTo(a.qtySold.milli));
    return list.take(limit).toList(growable: false);
  }

  /// قيمة المخزون الإجمالية.
  static ({Money atCost, Money atSale, int itemCount, int lowStockCount, int outOfStockCount})
      inventoryValue(List<Product> products) {
    var cost = 0, sale = 0, low = 0, out = 0;
    for (final p in products) {
      if (p.deletedAt != null) continue;
      cost += p.stockValueAtCost.cents;
      sale += p.stockValueAtSale.cents;
      if (p.isOutOfStock) {
        out++;
      } else if (p.isLowStock) {
        low++;
      }
    }
    return (
      atCost: Money(cost),
      atSale: Money(sale),
      itemCount: products.length,
      lowStockCount: low,
      outOfStockCount: out,
    );
  }

  /// إجمالي المديونية عند العملاء مرتبة تنازليًا.
  static ({Money total, List<Customer> sorted}) receivables(List<Customer> customers) {
    final debtors = customers.where((c) => c.balance.isPositive).toList()
      ..sort((a, b) => b.balance.cents.compareTo(a.balance.cents));
    final total = debtors.fold<int>(0, (s, c) => s + c.balance.cents);
    return (total: Money(total), sorted: debtors);
  }

  /// أعلى المنتجات ربحية بناءً على السعر الحالي (تحليل سريع للكتالوج).
  static List<Product> highestMargin(List<Product> products, {int limit = 5}) {
    final list = products.where((p) => p.deletedAt == null && p.costPrice.isPositive).toList()
      ..sort((a, b) => b.unitProfit.cents.compareTo(a.unitProfit.cents));
    return list.take(limit).toList(growable: false);
  }

  /// ملخص الوردية الحالية (نقدي متوقع).
  static Money expectedCashForShift({
    required List<SaleInvoice> invoices,
    required List<Expense> expenses,
    required Shift shift,
  }) {
    var cash = shift.openingCash.cents;
    for (final inv in invoices) {
      if (inv.shiftId != shift.id || inv.status != SaleStatus.completed) continue;
      if (inv.isReturn) {
        cash -= inv.paid.cents;
        continue;
      }
      if (inv.paymentMethod == PaymentMethod.cash) {
        cash += (inv.paid - inv.change).cents;
      } else if (inv.paymentMethod == PaymentMethod.partial) {
        cash += inv.paid.cents; // يفترض الدفعة الجزئية نقدية (يمكن تعديلها لاحقًا)
      }
    }
    for (final e in expenses) {
      if (!e.createdAt.isBefore(shift.openedAt)) {
        cash -= e.amount.cents;
      }
    }
    return Money(cash);
  }
}
