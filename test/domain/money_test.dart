import 'package:cashiery/core/utils/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Money', () {
    test('يحوّل الجنيه إلى قروش بتقريب half-up', () {
      expect(Money.fromDecimal(12.345).cents, 1235);
      expect(Money.fromDecimal(0.004).cents, 0);
      expect(Money.fromDecimal(1.5).cents, 150);
    }, skip: false);

    test('جمع وطرح وضرب', () {
      const a = Money(1500);
      const b = Money(500);
      expect((a + b).cents, 2000);
      expect((a - b).cents, 1000);
      expect((a * 3).cents, 4500);
      expect((-a).cents, -1500);
    });

    test('النسبة المئوية تُقرَّب لأقرب قرش (half-away-from-zero)', () {
      expect(const Money(1000).percentage(14).cents, 140);
      expect(const Money(333).percentage(10).cents, 33);
      expect(const Money(-333).percentage(10).cents, -33);
    });

    test('parse يتجاهل الفواصل العربية', () {
      expect(Money.parse('1,234.50').cents, 123450);
      expect(Money.parse('١٢٣').cents, 12300);
      expect(() => Money.parse('abc'), throwsFormatException);
    });

    test('min / max / abs', () {
      expect(const Money(10).min(const Money(20)).cents, 10);
      expect(const Money(10).max(const Money(20)).cents, 20);
      expect(const Money(-7).abs().cents, 7);
    });
  });

  group('Qty', () {
    test('ضرب الكمية في سعر الوحدة بدقة', () {
      expect(const Qty(1500).timesUnitPrice(const Money(1000)).cents, 1500); // 1.5 × 10
      expect(const Qty(333).timesUnitPrice(const Money(1000)).cents, 333);
      expect(const Qty.zero().timesUnitPrice(const Money(1000)).cents, 0);
    });

    test('fromDecimal يحفظ 3 منازل', () {
      expect(Qty.fromDecimal(2.345).milli, 2345);
    });
  });

  group('distributeProportionally', () {
    test('توزيع خصم على البنود دون فقد أي قرش', () {
      final parts = [const Money(1000), const Money(2000), const Money(3000)];
      final shares = distributeProportionally(parts, const Money(101));
      expect(shares.fold<int>(0, (s, m) => s + m.cents), 101);
      expect(shares[2].cents, greaterThan(shares[0].cents));
    });

    test('حالة الصفر', () {
      final shares = distributeProportionally([const Money(100), const Money(200)], const Money.zero());
      expect(shares.every((m) => m.cents == 0), true);
    });
  });

  group('percentChange', () {
    test('يحسب نسبة التغيير بأمان', () {
      expect(percentChange(150, 100), 50);
      expect(percentChange(50, 100), -50);
      expect(percentChange(100, 0), 100);
      expect(percentChange(0, 0), 0);
    });
  });
}
