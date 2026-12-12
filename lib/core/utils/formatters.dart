/// تنسيق الأرقام/العملات/التواريخ بالعربية والإنجليزية.
library;

import 'package:intl/intl.dart';

class Formatters {
  static const String defaultCurrency = 'EGP';
  static const String defaultCurrencySymbol = 'ج.م';

  static const Map<String, String> currencySymbols = {
    'EGP': 'ج.م',
    'SAR': 'ر.س',
    'AED': 'د.إ',
    'KWD': 'د.ك',
    'QAR': 'ر.ق',
    'USD': r'$',
    'EUR': '€',
  };

  /// 123456 قرش -> "1,234.56"
  static String moneyFromCents(int cents, {bool withSymbol = true, String currency = defaultCurrency}) {
    final n = NumberFormat('#,##0.00', 'en');
    final s = n.format(cents / 100.0);
    if (!withSymbol) return s;
    return '$s ${currencySymbols[currency] ?? currency}';
  }

  /// 1234567 -> "1,234.567" للكميات الكسرية
  static String qty(int milli, {bool trimZeros = true}) {
    final n = NumberFormat('#,##0.0##', 'en');
    var s = n.format(milli / 1000.0);
    if (trimZeros) s = s.replaceAll(RegExp(r'\.?0+$'), '');
    return s.isEmpty ? '0' : s;
  }

  static String date(DateTime d) => DateFormat('yyyy/MM/dd', 'en').format(d);
  static String dateTime(DateTime d) => DateFormat('yyyy/MM/dd HH:mm', 'en').format(d);
  static String time(DateTime d) => DateFormat('HH:mm', 'en').format(d);
  static String monthDay(DateTime d) => DateFormat('dd/MM', 'en').format(d);

  /// التاريخ الهجري غير مطلوب افتراضيًا، لكن منسّق قصير للطوابع الزمنية بالعربية.
  /// تاريخ بأسماء الشهور العربية. يعود لصيغة رقمية لو لم تُهيَّأ بيانات
  /// اللغة العربية في intl (لا يحدث داخل التطبيق لأن flutter_localizations يهيّئها).
  static String dateAr(DateTime d) {
    try {
      return DateFormat('d MMMM y', 'ar').format(d);
    } catch (_) {
      return DateFormat('yyyy/MM/dd', 'en').format(d);
    }
  }

  static String percent(num v) => '${v.toStringAsFixed(1)}%';
}
