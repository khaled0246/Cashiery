import 'package:cashiery/core/security/crypto_box.dart';
import 'package:cashiery/core/utils/barcode_utils.dart';
import 'package:cashiery/core/utils/formatters.dart';
import 'package:cashiery/core/utils/money.dart';
import 'package:cashiery/core/utils/validators.dart';
import 'package:cashiery/domain/entities/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BarcodeUtils', () {
    test('خانة التحقق EAN-13', () {
      expect(BarcodeUtils.ean13CheckDigit('622103100012'), '6');
      expect(BarcodeUtils.isValidEan13('6221031000126'), true);
      expect(BarcodeUtils.isValidEan13('6221031000123'), false);
    });

    test('باركود داخلي صالح وفريد', () {
      final a = BarcodeUtils.internalBarcodeFromSequence(1001);
      final b = BarcodeUtils.internalBarcodeFromSequence(1002);
      expect(a.length, 13);
      expect(BarcodeUtils.isValidEan13(a), true);
      expect(BarcodeUtils.isValidEan13(b), true);
      expect(a, isNot(b));
      expect(BarcodeUtils.isInternal(a), true);
    });

    test('باركود من معرّف المنتج', () {
      final code = BarcodeUtils.internalBarcodeForProduct(42);
      expect(code.length, 13);
      expect(BarcodeUtils.isInternal(code), true);
    });
  });

  group('Validators', () {
    test('باركود صالح/غير صالح', () {
      expect(Validators.isValidBarcode('6221031000126'), true);
      expect(Validators.isValidBarcode('12345678'), true);
      expect(Validators.isValidBarcode(''), false);
      expect(Validators.isValidBarcode('BAD\tCODE'), false); // حرف خارج المدى المقبول
      expect(Validators.isValidBarcode('SPACE-01'), true);
    });

    test('تحويل الأرقام المصرية للصيغة الدولية', () {
      expect(Validators.normalizePhone('01001234567'), '201001234567');
      expect(Validators.normalizePhone('+20 100 123 4567'), '201001234567');
      expect(Validators.normalizePhone('00201001234567'), '201001234567');
      expect(Validators.normalizePhone('٠١٠٠١٢٣٤٥٦٧'), '201001234567');
      expect(Validators.normalizePhone('01001234567', defaultCountry: '966'), '9661001234567');
    });

    test('موبايل مصري صحيح', () {
      expect(Validators.isEgyptianMobile('01001234567'), true);
      expect(Validators.isEgyptianMobile('01101234567'), true);
      expect(Validators.isEgyptianMobile('01201234567'), true);
      expect(Validators.isEgyptianMobile('01501234567'), true);
      expect(Validators.isEgyptianMobile('02001234567'), false);
      expect(Validators.isEgyptianMobile('12345'), false);
      expect(Validators.whatsappPhone('01001234567'), '201001234567');
    });

    test('PIN', () {
      expect(Validators.isValidPin('1234'), true);
      expect(Validators.isValidPin('123456'), true);
      expect(Validators.isValidPin('123'), false);
      expect(Validators.isValidPin('abcdef'), false);
    });
  });

  group('CryptoBox', () {
    test('hash وverify للـPIN', () {
      final hash = CryptoBox.hashPin('1234', iterations: 1000);
      expect(CryptoBox.verifyPin('1234', hash), true);
      expect(CryptoBox.verifyPin('0000', hash), false);
      expect(CryptoBox.verifyPin('1234', 'garbage'), false);
    });

    test('salt عشوائي ينتج تجزئة مختلفة لنفس الـPIN', () {
      final a = CryptoBox.hashPin('1234', iterations: 100);
      final b = CryptoBox.hashPin('1234', iterations: 100);
      expect(a, isNot(b));
    });

    test('تشفير/فك تشفير الحقول الحساسة', () {
      final encrypted = CryptoBox.encryptField('01001234567', 'device-key');
      expect(encrypted.startsWith('enc:'), true);
      expect(encrypted, isNot(contains('01001234567')));
      expect(CryptoBox.decryptField(encrypted, 'device-key'), '01001234567');
      expect(CryptoBox.decryptField('plain-value', 'device-key'), 'plain-value');
    });
  });

  group('Formatters', () {
    test('تنسيق المبالغ', () {
      expect(Formatters.moneyFromCents(123456, withSymbol: false), '1,234.56');
      expect(Formatters.moneyFromCents(123456), contains('ج.م'));
      expect(Formatters.moneyFromCents(0), contains('0.00'));
    });

    test('تنسيق الكميات', () {
      expect(Formatters.qty(1500), '1.5');
      expect(Formatters.qty(2000), '2');
      expect(Formatters.qty(0), '0');
      expect(Formatters.qty(333), '0.333');
    });
  });

  group('Discount', () {
    test('نسبة مخزّنة بدقة عشرية', () {
      final d = Discount.percent(12.5);
      expect(d.percentValue, 12.5);
      expect(d.resolvedAmount(const Money(1000)).cents, 125);
    });

    test('fromRaw', () {
      final d = Discount.fromRaw('percent', 125); // 12.5%
      expect(d.percentValue, 12.5);
      final a = Discount.fromRaw('amount', 500);
      expect(a.resolvedAmount(const Money(1000)).cents, 500);
    });
  });

  group('UserRole', () {
    test('الصلاحيات', () {
      expect(UserRole.owner.canSeeProfits, true);
      expect(UserRole.manager.canSeeProfits, true);
      expect(UserRole.cashier.canSeeProfits, false);
      expect(UserRole.cashier.canVoidSales, false);
      expect(UserRole.owner.canManageUsers, true);
      expect(UserRole.cashier.canManageUsers, false);
    });
  });
}
