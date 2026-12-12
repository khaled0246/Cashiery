/// مستودع الإعدادات والمستخدمين (PIN + صلاحيات).
library;

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/security/crypto_box.dart';
import '../../domain/entities/models.dart';
import '../db/app_database.dart';
import '../db/mappers.dart';

class SettingsRepository {
  SettingsRepository(this._app);

  final AppDatabase _app;

  Future<Map<String, String>> all() async {
    final rows = await _app.db.query('settings');
    return {for (final r in rows) r['key'] as String: (r['value'] as String?) ?? ''};
  }

  Future<StoreSettings> load() async {
    final m = await all();
    num d(String key, num fallback) => num.tryParse(m[key] ?? '') ?? fallback;
    bool b(String key, bool fallback) => (m[key] ?? (fallback ? '1' : '0')) == '1';
    return StoreSettings(
      storeName: m['store_name'] ?? 'متجر كاشيري',
      logoPath: m['logo_path'],
      address: (m['address']?.isEmpty ?? true) ? null : m['address'],
      phone: (m['phone']?.isEmpty ?? true) ? null : m['phone'],
      currency: m['currency'] ?? 'EGP',
      taxRate: d('tax_rate', 0),
      taxEnabled: b('tax_enabled', false),
      taxInclusive: b('tax_inclusive', false),
      allowNegativeStock: b('allow_negative_stock', false),
      invoiceFooter: m['invoice_footer'] ?? 'شكرًا لتعاملكم معنا',
      invoiceHeader: m['invoice_header'] ?? '',
      printerPaperWidth: d('printer_width', 58).toInt(),
      lastPrinterId: m['last_printer_id'],
      lastPrinterName: m['last_printer_name'],
      invoiceSendMode: m['invoice_send_mode'] ?? 'whatsapp_text',
      whatsappTemplate: m['whatsapp_template'] ?? StoreSettings.defaults.whatsappTemplate,
      defaultCountryCode: m['default_country_code'] ?? '20',
      language: m['language'] ?? 'ar',
      themeMode: m['theme_mode'] ?? 'system',
      encryptSensitive: b('encrypt_sensitive', true),
      lowStockThreshold: d('low_stock_threshold', 5).toInt(),
      autoBackup: b('auto_backup', false),
      backupFolder: m['backup_folder'],
      businessType: m['business_type'] ?? 'retail',
    );
  }

  Future<void> save(StoreSettings s) async {
    final map = <String, String>{
      'store_name': s.storeName,
      if (s.logoPath != null) 'logo_path': s.logoPath!,
      if (s.address != null) 'address': s.address!,
      if (s.phone != null) 'phone': s.phone!,
      'currency': s.currency,
      'tax_rate': s.taxRate.toString(),
      'tax_enabled': s.taxEnabled ? '1' : '0',
      'tax_inclusive': s.taxInclusive ? '1' : '0',
      'allow_negative_stock': s.allowNegativeStock ? '1' : '0',
      'invoice_footer': s.invoiceFooter,
      'invoice_header': s.invoiceHeader,
      'printer_width': s.printerPaperWidth.toString(),
      if (s.lastPrinterId != null) 'last_printer_id': s.lastPrinterId!,
      if (s.lastPrinterName != null) 'last_printer_name': s.lastPrinterName!,
      'invoice_send_mode': s.invoiceSendMode,
      'whatsapp_template': s.whatsappTemplate,
      'default_country_code': s.defaultCountryCode,
      'language': s.language,
      'theme_mode': s.themeMode,
      'encrypt_sensitive': s.encryptSensitive ? '1' : '0',
      'low_stock_threshold': s.lowStockThreshold.toString(),
      'auto_backup': s.autoBackup ? '1' : '0',
      if (s.backupFolder != null) 'backup_folder': s.backupFolder!,
      'business_type': s.businessType,
    };
    await _app.db.transaction((txn) async {
      for (final e in map.entries) {
        await txn.insert('settings', {'key': e.key, 'value': e.value},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<String?> get(String key) async {
    final rows = await _app.db.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> set(String key, String value) async {
    await _app.db.insert('settings', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

/// مستودع المستخدمين: إنشاء، تسجيل دخول بـPIN، صلاحيات.
class UserRepository {
  UserRepository(this._app);

  final AppDatabase _app;

  Future<List<AppUser>> all() async {
    final rows = await _app.db.query('users', where: 'is_active = 1', orderBy: 'id ASC');
    return rows.map(Mappers.user).toList();
  }

  Future<AppUser?> owner() async {
    final rows = await _app.db.query('users', where: "role = 'owner'", limit: 1);
    return rows.isEmpty ? null : Mappers.user(rows.first);
  }

  /// محاولة الدخول: تعيد المستخدم إن طابق الـPIN أي مستخدم نشط.
  Future<AppUser?> login(String pin) async {
    final users = await all();
    for (final u in users) {
      if (CryptoBox.verifyPin(pin, u.pinHash)) return u;
    }
    return null;
  }

  Future<int> create({required String name, required UserRole role, required String pin}) async {
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      throw ArgumentError('الـPIN يجب أن يكون 4–6 أرقام');
    }
    return _app.db.insert('users', {
      'name': name,
      'role': role.name,
      // 10k iterations في الإنشاء لسرعة الفتح على الأجهزة الضعيفة؛
      // يمكن رفعها لاحقًا مع migration (التجزئة تحمل عدد التكرارات داخلها).
      'pin_hash': CryptoBox.hashPin(pin, iterations: 10000),
      'is_active': 1,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> changePin({required int userId, required String newPin}) async {
    if (!RegExp(r'^\d{4,6}$').hasMatch(newPin)) {
      throw ArgumentError('الـPIN يجب أن يكون 4–6 أرقام');
    }
    await _app.db.update('users', {'pin_hash': CryptoBox.hashPin(newPin, iterations: 10000)},
        where: 'id = ?', whereArgs: [userId]);
  }

  Future<void> setActive(int userId, bool active) async =>
      _app.db.update('users', {'is_active': active ? 1 : 0}, where: 'id = ?', whereArgs: [userId]);

  Future<void> updateRole(int userId, UserRole role) async =>
      _app.db.update('users', {'role': role.name}, where: 'id = ?', whereArgs: [userId]);
}

/// أدوات مساعدة لصيغة JSON (للنسخ الاحتياطي/الاستيراد).
String encodeJson(Object o) => jsonEncode(o);
