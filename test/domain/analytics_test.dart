import 'package:cashiery/core/utils/money.dart';
import 'package:cashiery/domain/entities/models.dart';
import 'package:cashiery/domain/usecases/analytics.dart';
import 'package:cashiery/domain/usecases/credit_ledger.dart';
import 'package:cashiery/domain/usecases/inventory_policy.dart';
import 'package:flutter_test/flutter_test.dart';

SaleInvoice _invoice({
  required DateTime at,
  int total = 10000,
  int tax = 0,
  int cost = 6000,
  int discount = 0,
  bool isReturn = false,
  SaleStatus status = SaleStatus.completed,
  List<SaleItem> items = const [],
}) =>
    SaleInvoice(
      id: 1,
      number: 'INV-1',
      userId: 1,
      userName: 'المالك',
      items: items,
      itemsSubtotal: Money(total - tax),
      discountTotal: Money(discount),
      taxAmount: Money(tax),
      total: Money(isReturn ? -total : total),
      paid: Money(isReturn ? -total : total),
      due: const Money.zero(),
      costTotal: Money(isReturn ? -cost : cost),
      createdAt: at,
      isReturn: isReturn,
      status: status,
    );

SaleItem _item({int productId = 1, int qty = 1000, int total = 5000, int cost = 3000, String name = 'منتج'}) => SaleItem(
      productId: productId,
      productName: name,
      qty: Qty(qty),
      unitPrice: Money((total * 1000 / qty).round()),
      unitCost: Money((cost * 1000 / qty).round()),
      discount: const Discount.none(),
      total: Money(total),
    );

void main() {
  final base = DateTime(2024, 5, 10, 12);

  group('Analytics.periodStats', () {
    test('مبيعات وربح بدون مصروفات', () {
      final stats = Analytics.periodStats(
        invoices: [
          _invoice(at: base, total: 10000, cost: 6000),
          _invoice(at: base.add(const Duration(hours: 1)), total: 5000, cost: 3000),
        ],
        expenses: [],
        from: DateTime(2024, 5, 10),
        to: DateTime(2024, 5, 11),
      );
      expect(stats.sales.cents, 15000);
      expect(stats.cost.cents, 9000);
      expect(stats.netProfit.cents, 6000);
      expect(stats.invoiceCount, 2);
      expect(stats.averageInvoice.cents, 7500);
    });

    test('المصروفات تُخصم من صافي الربح', () {
      final stats = Analytics.periodStats(
        invoices: [_invoice(at: base, total: 10000, cost: 6000)],
        expenses: [
          Expense(id: 1, categoryId: 1, categoryName: 'إيجار', amount: const Money(1500), createdAt: base, userId: 1),
        ],
        from: DateTime(2024, 5, 10),
        to: DateTime(2024, 5, 11),
      );
      expect(stats.expenses.cents, 1500);
      expect(stats.netProfit.cents, 2500);
    });

    test('المرتجعات تُخصم من المبيعات والتكلفة', () {
      final stats = Analytics.periodStats(
        invoices: [
          _invoice(at: base, total: 10000, cost: 6000),
          _invoice(at: base.add(const Duration(hours: 2)), total: 2000, cost: 1200, isReturn: true),
        ],
        expenses: [],
        from: DateTime(2024, 5, 10),
        to: DateTime(2024, 5, 11),
      );
      expect(stats.sales.cents, 8000); // 10000 - 2000 مرتجع
      expect(stats.returns.cents, 2000);
      expect(stats.cost.cents, 4800); // 6000 - 1200 تكلفة مُعادة
      expect(stats.netProfit.cents, 3200);
    });

    test('الفواتير الملغاة والفترات الأخرى لا تُحسب', () {
      final stats = Analytics.periodStats(
        invoices: [
          _invoice(at: base, status: SaleStatus.voided),
          _invoice(at: DateTime(2024, 4, 1)), // خارج الفترة
        ],
        expenses: [],
        from: DateTime(2024, 5, 10),
        to: DateTime(2024, 5, 11),
      );
      expect(stats.invoiceCount, 0);
      expect(stats.sales.cents, 0);
    });

    test('الضريبة تُستبعد من صافي المبيعات', () {
      final stats = Analytics.periodStats(
        invoices: [_invoice(at: base, total: 11400, tax: 1400, cost: 6000)],
        expenses: [],
        from: DateTime(2024, 5, 10),
        to: DateTime(2024, 5, 11),
      );
      expect(stats.sales.cents, 10000);
      expect(stats.tax.cents, 1400);
      expect(stats.netProfit.cents, 4000);
    });
  });

  group('Analytics.dailySeries', () {
    test('نقطة لكل يوم في النطاق', () {
      final points = Analytics.dailySeries(
        invoices: [_invoice(at: base)],
        expenses: [],
        from: DateTime(2024, 5, 10),
        to: DateTime(2024, 5, 12),
      );
      expect(points.length, 3);
      expect(points.first.sales.cents, 10000);
      expect(points[1].sales.cents, 0);
    });
  });

  group('Analytics.topProducts', () {
    test('ترتيب الأكثر مبيعًا والأكثر ربحًا + تأثير المرتجع', () {
      final invoices = [
        _invoice(at: base, items: [
          _item(productId: 1, qty: 5000, total: 5000, cost: 3000, name: 'أ'),
          _item(productId: 2, qty: 1000, total: 4000, cost: 1000, name: 'ب'),
        ]),
        _invoice(at: base, isReturn: true, items: [
          _item(productId: 1, qty: 1000, total: 1000, cost: 600, name: 'أ'),
        ]),
      ];
      final byQty = Analytics.topProducts(invoices: invoices, from: DateTime(2024, 5, 10), to: DateTime(2024, 5, 11));
      expect(byQty.first.productId, 1);
      expect(byQty.first.qtySold.milli, 4000); // 5 - 1 مرتجع

      final byProfit = Analytics.topProducts(
        invoices: invoices,
        from: DateTime(2024, 5, 10),
        to: DateTime(2024, 5, 11),
        byProfit: true,
      );
      expect(byProfit.first.productId, 2); // ربح 3000 مقابل 2000-400
    });
  });

  group('Analytics.inventoryValue', () {
    test('قيمة المخزون ونواقص', () {
      final products = [
        Product(id: 1, name: 'أ', costPrice: const Money(1000), salePrice: const Money(1500), stockQty: const Qty(3000), minQty: const Qty(1000)),
        Product(id: 2, name: 'ب', costPrice: const Money(500), salePrice: const Money(800), stockQty: const Qty(0), minQty: const Qty(500)),
      ];
      final inv = Analytics.inventoryValue(products);
      expect(inv.atCost.cents, 3000);
      expect(inv.atSale.cents, 4500);
      expect(inv.outOfStockCount, 1);
    });
  });

  group('Analytics.receivables', () {
    test('ترتيب المدينين والإجمالي', () {
      final customers = [
        Customer(id: 1, name: 'أ', balance: const Money(5000), createdAt: base),
        Customer(id: 2, name: 'ب', balance: const Money(2000), createdAt: base),
        Customer(id: 3, name: 'ج', balance: const Money(0), createdAt: base),
      ];
      final r = Analytics.receivables(customers);
      expect(r.total.cents, 7000);
      expect(r.sorted.length, 2);
      expect(r.sorted.first.id, 1);
    });
  });

  group('CreditPolicy', () {
    test('سقف الائتمان', () {
      final c = Customer(id: 1, name: 'أ', creditLimit: const Money(10000), balance: const Money(4000), createdAt: base);
      expect(CreditPolicy.canCharge(customer: c, amount: const Money(5000)).allowed, true);
      final blocked = CreditPolicy.canCharge(customer: c, amount: const Money(7000));
      expect(blocked.allowed, false);
      expect(blocked.message, contains('سقف'));
      expect(CreditPolicy.canCharge(customer: c, amount: const Money(7000), override: true).allowed, true);
    });

    test('تسجيل دفعة لا تتجاوز المديونية', () {
      final c = Customer(id: 1, name: 'أ', balance: const Money(4000), createdAt: base);
      expect(CreditPolicy.applyPayment(customer: c, payment: const Money(10000)).cents, 0);
      expect(CreditPolicy.applyPayment(customer: c, payment: const Money(1500)).cents, 2500);
    });
  });

  group('InventoryPolicy', () {
    test('متوسط التكلفة المرجّح', () {
      final avg = InventoryPolicy.weightedAverageCost(
        currentCost: const Money(1000),
        currentQty: const Qty(10000),
        incomingQty: const Qty(10000),
        incomingUnitCost: const Money(2000),
      );
      expect(avg.cents, 1500);
    });

    test('مخزون صفري → التكلفة الجديدة مباشرة', () {
      final avg = InventoryPolicy.weightedAverageCost(
        currentCost: const Money(1000),
        currentQty: const Qty(0),
        incomingQty: const Qty(5000),
        incomingUnitCost: const Money(2500),
      );
      expect(avg.cents, 2500);
    });

    test('التحقق من إمكانية الصرف', () {
      final p = Product(id: 1, name: 'أ', costPrice: const Money(100), salePrice: const Money(200), stockQty: const Qty(1000));
      expect(InventoryPolicy.canTake(product: p, requested: const Qty(1000)), true);
      expect(InventoryPolicy.canTake(product: p, requested: const Qty(1500)), false);
      expect(InventoryPolicy.canTake(product: p, requested: const Qty(1500), allowNegativeStock: true), true);
    });

    test('فرق الجرد', () {
      final p = Product(id: 1, name: 'أ', costPrice: const Money(100), salePrice: const Money(200), stockQty: const Qty(1000));
      expect(InventoryPolicy.adjustmentDelta(p, const Qty(1500)).milli, 500);
      expect(InventoryPolicy.adjustmentDelta(p, const Qty(400)).milli, -600);
    });
  });

  group('Analytics.expectedCashForShift', () {
    test('الكاش المتوقع = افتتاحي + نقدي − مصروفات', () {
      final shift = Shift(id: 1, userId: 1, userName: 'أ', openedAt: base, openingCash: const Money(10000));
      final invoices = [
        SaleInvoice(
          id: 1, number: 'INV-1', userId: 1, userName: 'أ', shiftId: 1, items: const [],
          itemsSubtotal: const Money(5000), discountTotal: const Money.zero(), taxAmount: const Money.zero(),
          total: const Money(5000), paid: const Money(5000), due: const Money.zero(),
          costTotal: const Money(3000), paymentMethod: PaymentMethod.cash, createdAt: base,
        ),
        SaleInvoice(
          id: 2, number: 'INV-2', userId: 1, userName: 'أ', shiftId: 1, items: const [],
          itemsSubtotal: const Money(5000), discountTotal: const Money.zero(), taxAmount: const Money.zero(),
          total: const Money(5000), paid: const Money(5000), due: const Money.zero(),
          costTotal: const Money(3000), paymentMethod: PaymentMethod.visa, createdAt: base,
        ),
      ];
      final cash = Analytics.expectedCashForShift(
        invoices: invoices,
        expenses: [
          Expense(id: 1, categoryId: 1, categoryName: 'مواصلات', amount: const Money(1000), createdAt: base, userId: 1),
        ],
        shift: shift,
      );
      expect(cash.cents, 14000); // 10000 + 5000 (كاش فقط) - 1000
    });
  });
}
