/// توليد والتحقق من الباركود — خاصة الباركود الداخلي EAN-13 للمنتجات التي
/// لا تمتلك باركودًا مصنعيًا (بادئة 200–299 محجوزة للمتاجر).
library;

class BarcodeUtils {
  /// البادئة الداخلية الافتراضية.
  static const String internalPrefix = '200';

  /// حساب خانة التحقق EAN-13: الأرقام من اليسار، وزن متبادل 1،3.
  static String ean13CheckDigit(String twelveDigits) {
    assert(twelveDigits.length == 12);
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      final d = int.parse(twelveDigits[i]);
      sum += (i.isEven) ? d : d * 3;
    }
    final check = (10 - (sum % 10)) % 10;
    return '$check';
  }

  static bool isValidEan13(String code) {
    if (!RegExp(r'^\d{13}$').hasMatch(code)) return false;
    return ean13CheckDigit(code.substring(0, 12)) == code[12];
  }

  /// يولّد باركودًا داخليًا من رقم تسلسلي: 200 + 9 أرقام + check.
  static String internalBarcodeFromSequence(int seq, {String prefix = internalPrefix}) {
    final seqPart = seq.toString().padLeft(12 - prefix.length, '0');
    final body = (prefix + seqPart).substring(0, 12);
    return body + ean13CheckDigit(body);
  }

  /// يشتق باركودًا داخليًا من معرّف المنتج (يُستخدم عند الترقيم الذاتي).
  static String internalBarcodeForProduct(int productId) =>
      internalBarcodeFromSequence(productId);

  static bool isInternal(String code) => code.startsWith(internalPrefix);

  /// اقتراح باركود داخلي جديد (يعتمد على الوقت) — للتوليد من واجهة المنتج
  /// عندما يريد المستخدم باركودًا فوريًا قبل الحفظ.
  static String suggestInternalBarcode() =>
      internalBarcodeFromSequence((DateTime.now().millisecondsSinceEpoch % 900000) + 1000);
}
