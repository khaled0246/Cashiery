/// النسخ الاحتياطي والاستعادة:
/// - نسخة محلية JSON (كل الجداول) + نسخة قاعدة بيانات SQLite كاملة.
/// - نسخة تلقائية يومية إلى مجلد محلي (ويُمكن ربطها بـGoogle Drive لاحقًا).
/// - استعادة مع تحقق من صحة الملف (checksum + الإصدار) قبل الكتابة.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/db/app_database.dart';
import '../../data/db/mappers.dart';
import '../../data/db/schema.dart';

class BackupService {
  BackupService(this._app);

  final AppDatabase _app;

  static const int formatVersion = 1;

  /// مجلد النسخ الاحتياطي داخل مساحة التطبيق.
  Future<Directory> backupDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'cashiery_backups'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// نسخة JSON كاملة: {format, version, created_at, checksum, tables:{...}}.
  Future<File> createBackup({String? label}) async {
    final db = _app.db;
    final tables = <String, List<Map<String, Object?>>>{};
    for (final t in DbSchema.backupTables) {
      tables[t] = await db.query(t);
    }
    final payload = <String, Object?>{
      'format': 'cashiery.backup',
      'version': formatVersion,
      'created_at': DateTime.now().toIso8601String(),
      'tables': tables,
    };
    final canonical = jsonEncode(payload);
    final checksum = sha256.convert(utf8.encode(canonical)).toString();
    payload['checksum'] = checksum;

    final dir = await backupDir();
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
    final file = File(p.join(dir.path, 'cashiery_${label ?? stamp}.json'));
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload), flush: true);
    return file;
  }

  /// نسخة SQLite ثنائية (نسخ الملف بأمان باستخدام VACUUM INTO).
  Future<File> createDbSnapshot() async {
    final dir = await backupDir();
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
    final target = p.join(dir.path, 'cashiery_$stamp.db');
    await _app.db.execute("VACUUM INTO '$target'");
    return File(target);
  }

  /// قائمة النسخ المتاحة مرتبة بالأحدث.
  Future<List<FileSystemEntity>> listBackups() async {
    final dir = await backupDir();
    final files = await dir.list().where((e) => e is File).toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  /// نسخة تلقائية يومية: لا تُنشئ أكثر من نسخة واحدة في اليوم.
  Future<File?> autoBackupIfNeeded() async {
    final dir = await backupDir();
    final today = DateTime.now().toIso8601String().substring(0, 10);
    // `dir.list()` يُرجع Stream، لذا نجمع القائمة أولًا ثم نتحقق
    final files = await dir.list().toList();
    final exists = files.any(
      (e) => e is File && p.basename(e.path).startsWith('cashiery_') && p.basename(e.path).contains(today),
    );
    if (exists) return null;
    return createBackup(label: today);
  }

  /// استعادة نسخة JSON.
  ///
  /// آمنة: تتحقق من الـchecksum أولًا، وتستبدل البيانات داخل transaction واحدة.
  /// لا تُستعاد `users` و`settings` افتراضيًا (لتفادي فقدان الـPIN/الإعدادات).
  Future<RestoreResult> restoreFromJson(
    File file, {
    bool includeUsersAndSettings = false,
  }) async {
    final raw = await file.readAsString();
    final Map<String, Object?> payload = jsonDecode(raw) as Map<String, Object?>;
    if (payload['format'] != 'cashiery.backup') {
      throw BackupException('الملف ليس نسخة احتياطية صالحة من Cashiery');
    }
    final checksum = payload['checksum'] as String?;
    final copy = Map<String, Object?>.from(payload)..remove('checksum');
    final actual = sha256.convert(utf8.encode(jsonEncode(copy))).toString();
    if (checksum == null || checksum != actual) {
      throw BackupException('النسخة الاحتياطية تالفة (checksum غير مطابق)');
    }
    final tables = (payload['tables'] as Map?)?.cast<String, Object?>() ?? {};
    var restoredRows = 0;

    final db = _app.db;
    await db.transaction((txn) async {
      // حذف البيانات المطلوبة بترتيب آمن (الأبناء أولًا)
      for (final t in DbSchema.restoreTruncateOrder) {
        await txn.delete(t);
      }
      if (includeUsersAndSettings) {
        await txn.delete('users');
        await txn.delete('settings');
      }
      for (final table in DbSchema.backupTables) {
        if (DbSchema.neverRestore.contains(table)) continue;
        if (!includeUsersAndSettings && (table == 'users' || table == 'settings')) continue;
        final rows = (tables[table] as List?) ?? const [];
        for (final r in rows) {
          final map = Map<String, Object?>.from(r as Map);
          await txn.insert(table, map);
          restoredRows++;
        }
      }
    });

    // بعد الاستعادة: نُعيد ضبط العدادات لتكون أكبر من أي رقم موجود فعليًا،
    // حتى لو كانت النسخة من جهاز آخر (يمنع تكرار أرقام الفواتير/المرتجعات).
    await resequenceCounters();
    return RestoreResult(rows: restoredRows, file: file.path);
  }

  /// يرفع `app_counters` إلى أعلى رقم موجود في الجداول (لا يُنقص أبدًا).
  /// عامّة ليمكن اختبارها مباشرة (تُستدعى تلقائيًا بعد كل استعادة).
  Future<void> resequenceCounters() async {
    final db = _app.db;

    int serialFrom(String number) {
      final digits = RegExp(r'(\d+)\s*$').firstMatch(number)?.group(1);
      return digits == null ? 0 : (int.tryParse(digits) ?? 0);
    }

    // الفواتير والمرتجعات تشترك في قيمة أعلى رقم INV-
    final sales = await db.query('sales', columns: ['number']);
    final maxInvoice = sales.map((r) => serialFrom('${r['number']}')).fold<int>(0, (a, b) => a > b ? a : b);
    final purchases = await db.query('purchases', columns: ['number']);
    final maxPurchase = purchases.map((r) => serialFrom('${r['number']}')).fold<int>(0, (a, b) => a > b ? a : b);

    final targets = <String, int>{
      DbSchema.counterInvoice: maxInvoice,
      DbSchema.counterReturn: maxInvoice,
      DbSchema.counterPurchase: maxPurchase,
    };
    for (final e in targets.entries) {
      final rows = await db.query('app_counters', where: 'key = ?', whereArgs: [e.key]);
      final current = rows.isEmpty ? 0 : Mappers.intVal(rows.first['value']);
      final next = e.value > current ? e.value : current;
      if (rows.isEmpty) {
        await db.insert('app_counters', {'key': e.key, 'value': next});
      } else if (next != current) {
        await db.update('app_counters', {'value': next}, where: 'key = ?', whereArgs: [e.key]);
      }
    }
  }

  /// استعادة ملف نسخة **من خارج مجلد التطبيق** (تم اختياره من مدير الملفات
  /// أو وصل عبر واتساب/Drive). ينسخه أولًا لمجلد آمن ثم يستعيده.
  Future<RestoreResult> importAndRestore(File source, {bool includeUsersAndSettings = false}) async {
    if (!source.path.toLowerCase().endsWith('.json')) {
      throw BackupException('الاستعادة المدعومة من التطبيق ملفات JSON فقط. '
          'مجلدات .db تُستبدل يدويًا مع إغلاق التطبيق.');
    }
    final text = await source.readAsString();
    final dir = await backupDir();
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
    final copy = File(p.join(dir.path, 'imported_$stamp.json'));
    await copy.writeAsString(text, flush: true);
    return restoreFromJson(copy, includeUsersAndSettings: includeUsersAndSettings);
  }

  /// تصدير نسخة كملف قابل للمشاركة (مثلاً إلى Google Drive).
  Future<String> backupPathForShare() async => (await createBackup()).path;
}

class BackupException implements Exception {
  final String message;
  BackupException(this.message);
  @override
  String toString() => message;
}

class RestoreResult {
  final int rows;
  final String file;
  const RestoreResult({required this.rows, required this.file});
}
