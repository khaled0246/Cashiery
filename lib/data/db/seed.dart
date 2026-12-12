/// بيانات البداية: مستخدم "المالك" بـPIN افتراضي 1234، تصنيفات ومصروفات شائعة،
/// إعدادات المتجر الافتراضية، وسجل العدادات.
library;

import 'package:sqflite/sqflite.dart';

import '../../core/security/crypto_box.dart';

class SeedData {
  static const String defaultOwnerPin = '1234';

  static Future<void> run(Database db) async {
    final now = DateTime.now().millisecondsSinceEpoch;

    // ---- المالك الافتراضي ----
    await db.insert('users', {
      'name': 'المالك',
      'role': 'owner',
      'pin_hash': CryptoBox.hashPin(defaultOwnerPin, iterations: 10000),
      'is_active': 1,
      'created_at': now,
    });

    // ---- تصنيفات وأقسام جاهزة (قابلة للتعديل) ----
    const categories = ['عام', 'مشروبات', 'أغذية', 'منظفات', 'أدوات منزلية'];
    for (var i = 0; i < categories.length; i++) {
      await db.insert('categories', {'name': categories[i], 'sort_order': i});
    }

    // ---- تصنيفات مصروفات شائعة في السوق المصري ----
    const expenseCats = [
      'إيجار',
      'كهرباء ومياه',
      'رواتب',
      'مواصلات',
      'نقل بضاعة',
      'صيانة',
      'أخرى',
    ];
    for (final c in expenseCats) {
      await db.insert('expense_categories', {'name': c});
    }

    // ---- الإعدادات الافتراضية ----
    final defaults = <String, String>{
      'store_name': 'متجر كاشيري',
      'currency': 'EGP',
      'tax_enabled': '0',
      'tax_rate': '0',
      'tax_inclusive': '0',
      'allow_negative_stock': '0',
      'invoice_footer': 'شكرًا لتعاملكم معنا 🌟',
      'printer_width': '58',
      'invoice_send_mode': 'whatsapp_text',
      'default_country_code': '20',
      'language': 'ar',
      'theme_mode': 'system',
      'encrypt_sensitive': '1',
      'low_stock_threshold': '5',
      'auto_backup': '0',
      'business_type': 'retail',
      'onboarding_done': '0',
    };
    for (final e in defaults.entries) {
      await db.insert('settings', {'key': e.key, 'value': e.value});
    }

    // ---- العدادات ----
    await db.insert('app_counters', {'key': 'invoice_serial', 'value': 0});
    await db.insert('app_counters', {'key': 'return_serial', 'value': 0});
    await db.insert('app_counters', {'key': 'purchase_serial', 'value': 0});
    await db.insert('app_counters', {'key': 'internal_barcode', 'value': 1000});
  }
}
