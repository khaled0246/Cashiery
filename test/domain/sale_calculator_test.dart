import 'package:cashiery/core/utils/money.dart';
import 'package:cashiery/domain/entities/models.dart';
import 'package:cashiery/domain/usecases/sale_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

Product _product({
  int id = 1,
  String name = 'مياه',
  int cost = 300,
  int sale = 500,
  int stockMilli = 10000,
  bool allowNoStock = false,
  Qty minQty = const Qty(0),
  DateTime? expiry,
}) =>
    Product(
      id: id,
      name: name,
      costPrice: Money(cost),
      salePrice: Money(sale),
      stockQty: Qty(stockMilli),
      allowSellWithoutStock: allowNoStock,
      minQty: minQty,
      expiryDate: expiry,
    );

CartLine _line(Product p, {double qty = 1, int? price, Discount discount = const Discount.none()}) =>
    CartLine(
      product: p,
      qty: Qty.fromDecimal(qty),
      unitPrice: Money(price ?? p.salePrice.cents),
      discount: discount,
    );

void main() {
  group('إجماليات السلة', () {
    test('سلة فارغة', () {
      final t = SaleCalculator.compute(lines: []);
      expect(t.isEmpty, true);
      expect(t.total.cents, 0);
    });

    test('بند واحد بدون خصم/ضريبة', () {
      final t = SaleCalculator.compute(lines: [_line(_product(), qty: 3)]);
      expect(t.itemsGross.cents, 1500);
      expect(t.total.cents, 1500);
      expect(t.cost.cents, 900);
      expect(t.grossProfit.cents, 600);
      expect(t.due.cents, 0);
    });

    test('الكمية الكسرية (كجم) تُحسب بدقة', () {
      final p = _product(cost: 2000, sale: 3500);
      final t = SaleCalculator.compute(lines: [_line(p, qty: 1.5)]);
      expect(t.itemsGross.cents, 5250);
      expect(t.cost.cents, 3000);
      expect(t.grossProfit.cents, 2250);
    });

    test('خصم نسبة على البند', () {
      final t = SaleCalculator.compute(lines: [
        _line(_product(), qty: 2, discount: Discount.percent(10)),
      ]);
      expect(t.itemsGross.cents, 1000);
      expect(t.itemsDiscount.cents, 100);
      expect(t.total.cents, 900);
    });

    test('خصم مبلغ على البند لا يتجاوز إجمالي البند', () {
      final t = SaleCalculator.compute(lines: [
        _line(_product(), qty: 1, discount: const Discount.amount(99999)),
      ]);
      expect(t.itemsDiscount.cents, 500);
      expect(t.total.cents, 0);
      expect(t.total.isNegative, false);
    });

    test('خصم على الفاتورة (مبلغ) يُخصم بعد خصوم البنود', () {
      final t = SaleCalculator.compute(
        lines: [_line(_product(), qty: 2, discount: Discount.percent(10))],
        invoiceDiscount: const Discount.amount(50),
      );
      expect(t.itemsNet.cents, 900);
      expect(t.invoiceDiscount.cents, 50);
      expect(t.taxable.cents, 850);
      expect(t.total.cents, 850);
    });

    test('خصم على الفاتورة (نسبة)', () {
      final t = SaleCalculator.compute(
        lines: [_line(_product(), qty: 4)],
        invoiceDiscount: Discount.percent(25),
      );
      expect(t.total.cents, 1500); // 2000 - 500
    });

    test('الضريبة تُحسب بعد الخصم', () {
      final t = SaleCalculator.compute(
        lines: [_line(_product(), qty: 1)],
        invoiceDiscount: Discount.percent(20),
        taxRate: 14,
      );
      // 500 - 400 = taxable، tax = 400*14% = 56
      expect(t.taxable.cents, 400);
      expect(t.tax.cents, 56);
      expect(t.total.cents, 456);
      // صافي الربح = الإجمالي - الضريبة - التكلفة = 456-56-300 = 100
      expect(t.grossProfit.cents, 100);
    });

    test('الضريبة الشاملة تُستخرج من السعر', () {
      final t = SaleCalculator.compute(
        lines: [_line(_product(), qty: 1)],
        taxRate: 14,
        taxInclusive: true,
      );
      // السعر 500 شامل: tax = 500*14/114 = 61.4 → 61
      expect(t.total.cents, 500);
      expect(t.tax.cents, 61);
      expect(t.taxable.cents, 500);
    });

    test('تعطيل الضريبة من زر الشاشة', () {
      final t = SaleCalculator.compute(
        lines: [_line(_product())],
        taxRate: 14,
        taxEnabled: false,
      );
      expect(t.tax.cents, 0);
      expect(t.total.cents, 500);
    });

    test('الدفع الجزئي والآجل والباقي', () {
      final t = SaleCalculator.compute(
        lines: [_line(_product(), qty: 4)], // 2000
        paid: const Money(12000),
      );
      expect(t.total.cents, 2000);
      expect(t.paid.cents, 2000); // المسجَّل على الفاتورة = الإجمالي
      expect(t.change.cents, 10000); // الباقي للعميل
      expect(t.due.cents, 0);
    });

    test('دفع أقل من الإجمالي → متبقي', () {
      final t = SaleCalculator.compute(
        lines: [_line(_product(), qty: 4)], // 2000
        paid: const Money(500),
      );
      expect(t.paid.cents, 500);
      expect(t.due.cents, 1500);
      expect(t.hasDue, true);
    });

    test('توزيع خصم الفاتورة على البنود يحافظ على المجموع', () {
      final t = SaleCalculator.compute(
        lines: [
          _line(_product(id: 1), qty: 1),
          _line(_product(id: 2, cost: 700, sale: 1000), qty: 1),
        ],
        invoiceDiscount: const Discount.amount(100),
      );
      final sharesSum = t.lines.fold<int>(0, (s, l) => s + l.invoiceDiscountShare.cents);
      expect(sharesSum, 100);
      expect(t.lines.first.invoiceDiscountShare.cents, greaterThan(0));
    });
  });

  group('التحقق قبل البيع', () {
    test('سلة فارغة', () {
      final v = SaleCalculator.validate(
        totals: SaleCalculator.compute(lines: []),
        method: PaymentMethod.cash,
      );
      expect(v.isValid, false);
      expect(v.errors.first, contains('فارغة'));
    });

    test('البيع أكبر من المخزون مرفوض افتراضيًا', () {
      final t = SaleCalculator.compute(lines: [_line(_product(stockMilli: 1000), qty: 2)]);
      final v = SaleCalculator.validate(totals: t, method: PaymentMethod.cash);
      expect(v.isValid, false);
      expect(v.errors.first, contains('أكبر من المخزون'));
    });

    test('استثناء المنتج allowSellWithoutStock', () {
      final t = SaleCalculator.compute(lines: [_line(_product(stockMilli: 0, allowNoStock: true))]);
      expect(SaleCalculator.validate(totals: t, method: PaymentMethod.cash).isValid, true);
    });

    test('إعداد السماح بالسالب', () {
      final t = SaleCalculator.compute(lines: [_line(_product(stockMilli: 0))]);
      expect(SaleCalculator.validate(totals: t, method: PaymentMethod.cash).isValid, false);
      expect(
        SaleCalculator.validate(totals: t, method: PaymentMethod.cash, allowNegativeStock: true).isValid,
        true,
      );
    });

    test('الآجل يحتاج عميلًا', () {
      final t = SaleCalculator.compute(lines: [_line(_product())], paid: const Money.zero());
      final v = SaleCalculator.validate(totals: t, method: PaymentMethod.credit);
      expect(v.isValid, false);
      expect(v.errors.first, contains('عميل'));
    });

    test('سقف الائتمان يمنع تجاوز الرصيد', () {
      final customer = Customer(
        id: 1,
        name: 'أحمد',
        creditLimit: const Money(10000),
        balance: const Money(9000),
        createdAt: DateTime(2024),
      );
      final t = SaleCalculator.compute(lines: [_line(_product(), qty: 10)], paid: const Money.zero()); // 5000
      final v = SaleCalculator.validate(totals: t, method: PaymentMethod.credit, customer: customer);
      expect(v.isValid, false);
      expect(v.errors.first, contains('سقف الائتمان'));

      final overridden = SaleCalculator.validate(
        totals: t,
        method: PaymentMethod.credit,
        customer: customer,
        creditOverridden: true,
      );
      expect(overridden.isValid, true);
    });

    test('العميل بلا سقف ائتمان (0) مسموح', () {
      final customer = Customer(id: 1, name: 'X', createdAt: DateTime(2024));
      final t = SaleCalculator.compute(lines: [_line(_product())], paid: const Money.zero());
      expect(
        SaleCalculator.validate(totals: t, method: PaymentMethod.credit, customer: customer).isValid,
        true,
      );
    });

    test('تحذير قرب انتهاء الصلاحية', () {
      final p = _product(expiry: DateTime.now().add(const Duration(days: 5)));
      final t = SaleCalculator.compute(lines: [_line(p)]);
      final v = SaleCalculator.validate(totals: t, method: PaymentMethod.cash);
      expect(v.isValid, true);
      expect(v.warnings.any((w) => w.contains('الصلاحية')), true);
    });
  });

  group('بناء بنود الفاتورة', () {
    test('snapshot التكلفة والاسم داخل البند', () {
      final p = _product(name: 'شيبسي', cost: 600, sale: 1000);
      final t = SaleCalculator.compute(lines: [_line(p, qty: 2)]);
      final items = SaleCalculator.buildSaleItems(t);
      expect(items.single.productName, 'شيبسي');
      expect(items.single.unitCost.cents, 600);
      expect(items.single.total.cents, 2000);
      expect(items.single.profit.cents, 800);
      expect(items.single.costTotal.cents, 1200);
    });
  });
}
