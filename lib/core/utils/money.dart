/// أدوات الحسابات المالية — كل المبالغ تُخزَّن كأعداد صحيحة (قروش) لتجنّب أخطاء
/// تقريب الأعداد العشرية. 1 جنيه = 100 قرش.
library;

import 'dart:math' as math;

/// غلاف حول مبلغ مالي بوحدة "أصغر جزء من العملة" (قروش/سنت).
class Money implements Comparable<Money> {
  /// القيمة بالقروش (قد تكون سالبة للمرتجعات/القيود العكسية).
  final int cents;

  const Money(this.cents);
  const Money.zero() : cents = 0;

  /// من رقم جنيه عشري: 12.345 -> 1235 قرش (half-up).
  ///
  /// نضيف epsilon صغيرًا لتفادي مشاكل تمثيل الـdouble (12.345*100 = 1234.4999).
  factory Money.fromDecimal(num amount) {
    final scaled = amount * 100;
    return Money((scaled + (scaled < 0 ? -1e-7 : 1e-7)).round());
  }

  /// من نص أُدخله المستخدم، مع تجاهل الفواصل العربية.
  factory Money.parse(String input) {
    var cleaned = input
        .replaceAll('٬', '') // فاصلة الآلاف العربية
        .replaceAll('٫', '.') // العلامة العشرية العربية
        .replaceAll('،', '.')
        .replaceAll(',', '')
        .replaceAll(' ', '')
        .trim();
    // تحويل الأرقام العربية-الهندية ٠١٢٣٤٥٦٧٨٩ إلى لاتينية
    const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
    for (var i = 0; i < 10; i++) {
      cleaned = cleaned.replaceAll(arabicDigits[i], '$i');
    }
    final v = double.tryParse(cleaned);
    if (v == null) throw const FormatException('مبلغ غير صالح');
    return Money.fromDecimal(v);
  }

  double get asDouble => cents / 100.0;

  bool get isZero => cents == 0;
  bool get isNegative => cents < 0;
  bool get isPositive => cents > 0;

  Money operator +(Money other) => Money(cents + other.cents);
  Money operator -(Money other) => Money(cents - other.cents);
  Money operator -() => Money(-cents);
  Money operator *(int factor) => Money(cents * factor);
  Money abs() => Money(cents.abs());
  Money get negated => Money(-cents);

  Money min(Money other) => cents <= other.cents ? this : other;
  Money max(Money other) => cents >= other.cents ? this : other;

  /// حصة نسبية (مثل: نسبة خصم) مع تقريب half-away-from-zero لأقرب قرش.
  Money percentage(num pct) {
    final raw = cents * pct / 100.0;
    return Money(_roundHalfAwayFromZero(raw));
  }

  static int _roundHalfAwayFromZero(num v) =>
      v >= 0 ? (v + 0.5).floor() : (v - 0.5).ceil();

  @override
  int compareTo(Money other) => cents.compareTo(other.cents);

  @override
  bool operator ==(Object other) => other is Money && other.cents == cents;

  @override
  int get hashCode => cents.hashCode;

  @override
  String toString() => 'Money(${asDouble.toStringAsFixed(2)})';
}

/// كمية قابلة للكسر (كيلو/لتر/متر) — تُخزَّن كـ milli-units (3 منازل).
class Qty implements Comparable<Qty> {
  final int milli;

  const Qty(this.milli);
  const Qty.zero() : milli = 0;
  factory Qty.fromDecimal(num v) {
    final scaled = v * 1000;
    return Qty((scaled + (scaled < 0 ? -1e-6 : 1e-6)).round());
  }

  double get asDouble => milli / 1000.0;
  bool get isZero => milli == 0;

  Qty operator +(Qty o) => Qty(milli + o.milli);
  Qty operator -(Qty o) => Qty(milli - o.milli);
  Qty operator -() => Qty(-milli);

  /// الضرب في سعر المال: (سعر × كمية) مع تقريب لأقرب قرش.
  Money timesUnitPrice(Money unitPrice) {
    final raw = unitPrice.cents * milli / 1000.0;
    return Money(Money._roundHalfAwayFromZero(raw));
  }

  @override
  int compareTo(Qty o) => milli.compareTo(o.milli);

  @override
  bool operator ==(Object other) => other is Qty && other.milli == milli;

  @override
  int get hashCode => milli.hashCode;

  @override
  String toString() => asDouble.toStringAsFixed(3);
}

/// حساب النسبة المركّبة أو التوزيع النسبي لمجموع مبالغ (لتوزيع خصم الفاتورة
/// على البنود بدقة قرش واحد، بحيث لا يضيع/يزيد أي قرش).
List<Money> distributeProportionally(List<Money> parts, Money target) {
  final totalCents = parts.fold<int>(0, (s, m) => s + m.cents);
  if (totalCents == 0 || target.cents == 0) {
    return List<Money>.filled(parts.length, const Money.zero());
  }
  final result = <int>[];
  var allocated = 0;
  for (var i = 0; i < parts.length; i++) {
    if (i == parts.length - 1) {
      result.add(target.cents - allocated);
    } else {
      final share =
          (target.cents * parts[i].cents / totalCents).round();
      result.add(share);
      allocated += share;
    }
  }
  return result.map(Money.new).toList(growable: false);
}

/// دالة مساعدة لحساب نسبة نمو آمنة (تتجنّب القسمة على صفر في الرسوم البيانية).
double safeRatio(num numerator, num denominator) =>
    denominator == 0 ? 0 : numerator / denominator;

/// تقريب مبلغ للنسبة المئوية للتغير (لوحة التحكم: مقارنة اليوم بالأمس).
double percentChange(num current, num previous) {
  if (previous == 0) return current == 0 ? 0 : 100;
  return ((current - previous) / previous) * 100.0;
}

/// أقرب عدد صحيح لعدد، مع دعم القيم السالبة.
int roundHalfUp(num v) => math.max(-1, 1) * (v.abs() + 0.5).floor() * (v < 0 ? -1 : 1);
