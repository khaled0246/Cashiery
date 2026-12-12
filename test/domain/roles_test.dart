import 'package:cashiery/core/utils/money.dart';
import 'package:cashiery/domain/entities/models.dart';
import 'package:cashiery/domain/usecases/sale_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// اختبارات الصلاحيات: ما يراه/يفعله كل دور.
/// مهمّة لأن الكاشير لا يجب أن يرى الأرباح أو يعدّل الأسعار أو يعمل مرتجعًا.
void main() {
  group('UserRole — صلاحيات', () {
    test('رؤية الأرباح للمالك والمدير فقط', () {
      expect(UserRole.owner.canSeeProfits, true);
      expect(UserRole.manager.canSeeProfits, true);
      expect(UserRole.cashier.canSeeProfits, false);
    });

    test('إدارة المستخدمين للمالك فقط', () {
      expect(UserRole.owner.canManageUsers, true);
      expect(UserRole.manager.canManageUsers, false);
      expect(UserRole.cashier.canManageUsers, false);
    });

    test('إلغاء الفواتير والمرتجعات للمالك والمدير', () {
      expect(UserRole.owner.canVoidSales, true);
      expect(UserRole.manager.canVoidSales, true);
      expect(UserRole.cashier.canVoidSales, false);
    });

    test('تعديل المنتجات للمالك والمدير (الكاشير يضيف فقط)', () {
      expect(UserRole.owner.canEditProducts, true);
      expect(UserRole.manager.canEditProducts, true);
      expect(UserRole.cashier.canEditProducts, false);
    });

    test('سقف الخصم تصاعدي بحسب الدور', () {
      expect(UserRole.cashier.maxDiscountPercent, lessThan(UserRole.manager.maxDiscountPercent));
      expect(UserRole.manager.maxDiscountPercent, lessThanOrEqualTo(UserRole.owner.maxDiscountPercent));
      expect(UserRole.cashier.maxDiscountPercent, 10);
    });

    test('التسميات العربية', () {
      expect(UserRole.owner.arabicLabel, 'المالك');
      expect(UserRole.manager.arabicLabel, 'مدير');
      expect(UserRole.cashier.arabicLabel, 'كاشير');
    });

    test('fromName تتحمّل قيمة غير معروفة (تعود كاشير)', () {
      expect(UserRole.fromName('owner'), UserRole.owner);
      expect(UserRole.fromName('unknown-role'), UserRole.cashier);
      expect(UserRole.fromName(''), UserRole.cashier);
    });
  });

  group('الحد الأقصى للمبلغ المدفوع (paidToRecord)', () {
    /// نفس السلوك المستخدم في checkout_sheet: لا يُسجَّل مدفوع أكبر من الإجمالي.
    Money toRecord(CartTotals totals, Money paid) => paid.min(totals.total);

    CartTotals cart({int price = 10000, int qty = 1000}) => SaleCalculator.compute(
          lines: [
            CartLine(
              product: Product(
                id: 1,
                name: 'منتج',
                costPrice: const Money(6000),
                salePrice: Money(price),
                stockQty: const Qty(10000),
              ),
              qty: Qty(qty),
              unitPrice: Money(price),
            ),
          ],
        );

    test('دفع زائد عن الإجمالي يُقصّ إلى الإجمالي', () {
      final t = cart();
      expect(toRecord(t, const Money(50000)).cents, t.total.cents);
    });

    test('دفع أقل يُحفظ كما هو ويظهر متبقي', () {
      final t = cart();
      final paid = toRecord(t, const Money(4000));
      expect(paid.cents, 4000);
      final withPaid = SaleCalculator.compute(
        lines: [
          CartLine(
            product: Product(
              id: 1,
              name: 'منتج',
              costPrice: const Money(6000),
              salePrice: const Money(10000),
              stockQty: const Qty(10000),
            ),
            qty: const Qty(1000),
            unitPrice: const Money(10000),
          ),
        ],
        paid: paid,
      );
      expect(withPaid.due.cents, withPaid.total.cents - 4000);
    });

    test('الدفع عند الاستلام (credit) لا يُسجَّل مدفوع', () {
      final t = cart();
      expect(toRecord(t, const Money.zero()).cents, 0);
    });
  });

  group('سقف الخصم — حساب المبلغ المسموح', () {
    /// نفس المعادلة المستخدمة في شاشة السلة: نسبة من الأساس مع تقريب قرش واحد.
    Money allowed(Money base, num capPercent) =>
        capPercent >= 100 ? base : Discount.percent(capPercent).resolvedAmount(base);

    test('الكاشير: 10% من 1000 ج.م = 100 ج.م', () {
      expect(allowed(const Money(100000), 10).cents, 10000);
    });

    test('المدير: 30% من 250 ج.م = 75 ج.م', () {
      expect(allowed(const Money(25000), 30).cents, 7500);
    });

    test('المالك: بدون سقف', () {
      expect(allowed(const Money(25000), 100).cents, 25000);
    });

    test('المبلغ المطلوب أكبر من السقف يُقصّ إلى السقف', () {
      final base = const Money(10000); // 100 ج.م
      final requested = Discount.percent(50).resolvedAmount(base); // 50 ج.م
      final cap = allowed(base, 10); // 10 ج.م
      expect(requested.cents > cap.cents, true);
      expect(cap.cents, 1000);
    });

    test('خصم بمبلغ ثابت أكبر من الأساس يُقصّ إلى الأساس عبر resolvedAmount', () {
      expect(const Discount.amount(999999).resolvedAmount(const Money(5000)).cents, 5000);
    });
  });
}
