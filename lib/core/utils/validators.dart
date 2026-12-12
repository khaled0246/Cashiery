/// تحقّق من المدخلات + تطبيع أرقام الهاتف والباركود. كل الدوال نقية (pure).
library;

class Validators {
  /// باركود صالح: أرقام فقط لـEAN-8/13 وCode128 الرقمي، أو رمز QR نصي ≤ 200 حرف.
  static bool isValidBarcode(String raw) {
    final v = raw.trim();
    if (v.isEmpty || v.length > 200) return false;
    final numeric = RegExp(r'^[0-9]+$');
    if (numeric.hasMatch(v)) {
      return const [8, 12, 13, 14].contains(v.length) || (v.length >= 4 && v.length <= 20);
    }
    // Code128/QR نصي: حروف/أرقام/رموز شائعة
    return RegExp(r'^[\x20-\x7E\u0600-\u06FF\-_.\/]+$').hasMatch(v);
  }

  /// تحقق من رقم موبايل مصري: 01xxxxxxxxx (11 رقم) أو بصيغة دولية.
  static bool isEgyptianMobile(String input) {
    final digits = normalizePhone(input);
    // 201xxxxxxxxx أو 1xxxxxxxxx
    if (digits.startsWith('20')) return RegExp(r'^20(10|11|12|15)\d{8}$').hasMatch(digits);
    return RegExp(r'^1(0|1|2|5)\d{8}$').hasMatch(digits);
  }

  /// تطبيع رقم الهاتف لصيغة دولية بدون + (واتساب): 
  /// "01001234567" + defaultCountry "20" -> "201001234567".
  static String normalizePhone(String input, {String defaultCountry = '20'}) {
    var s = input.trim();
    s = s.replaceAll(RegExp(r'[\s\-\(\)]'), '');
    // أرقام عربية-هندية إلى لاتينية
    const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
    for (var i = 0; i < 10; i++) {
      s = s.replaceAll(arabicDigits[i], '$i');
    }
    if (s.startsWith('+')) s = s.substring(1);
    if (s.startsWith('00')) s = s.substring(2);
    if (s.startsWith('0')) {
      // رقم محلي بدون كود الدولة
      s = defaultCountry + s.substring(1);
    } else if (!s.startsWith(defaultCountry) && s.length <= 10) {
      s = defaultCountry + s;
    }
    return s;
  }

  /// رقم واتساب جاهز للاستخدام في wa.me
  static String whatsappPhone(String input, {String defaultCountry = '20'}) =>
      normalizePhone(input, defaultCountry: defaultCountry);

  static bool isValidPin(String pin) => RegExp(r'^\d{4,6}$').hasMatch(pin);

  static String? requiredText(String? v, {String message = 'هذا الحقل مطلوب'}) {
    if (v == null || v.trim().isEmpty) return message;
    return null;
  }

  static String? positiveNumber(String? v) {
    final d = double.tryParse(v?.replaceAll(',', '.') ?? '');
    if (d == null) return 'أدخل رقمًا صالحًا';
    if (d < 0) return 'لا يمكن أن يكون سالبًا';
    return null;
  }
}
