import 'package:cashiery/data/db/schema.dart';
import 'package:flutter_test/flutter_test.dart';

/// اختبار «اتساق الاستعادة»: أي جدول يُستعاد يجب أن يكون له ترتيب تفريغ،
/// وألا يُستعاد `app_counters` (حماية ترقيم الفواتير).
void main() {
  test('كل جدول يُستعاد له ترتيب تفريغ (بعد التحقق من الأب/الابن)', () {
    // users/settings تُحذف ضمن مسار منفصل (اختياري) عند includeUsersAndSettings
    const conditionalTables = {'users', 'settings'};
    for (final t in DbSchema.backupTables) {
      if (DbSchema.neverRestore.contains(t)) continue;
      if (conditionalTables.contains(t)) continue;
      expect(
        DbSchema.restoreTruncateOrder.contains(t),
        true,
        reason: 'الجدول $t موجود في backupTables لكنه غير مذكور في restoreTruncateOrder',
      );
    }
  });

  test('العدّادات لا تُحذف ولا تُستعاد أبدًا', () {
    expect(DbSchema.backupTables.contains('app_counters'), false);
    expect(DbSchema.neverRestore, contains('app_counters'));
    expect(DbSchema.restoreTruncateOrder.contains('app_counters'), false);
  });

  test('جوهر البيانات موجود في النسخة الاحتياطية', () {
    for (final t in ['products', 'sales', 'sale_items', 'customers', 'suppliers', 'payments', 'expenses']) {
      expect(DbSchema.backupTables, contains(t), reason: 'الجدول $t يجب أن يُنسخ');
    }
  });

  test('لا تكرار في قوائم النسخ/التفريغ', () {
    expect(DbSchema.backupTables.toSet().length, DbSchema.backupTables.length);
    expect(DbSchema.restoreTruncateOrder.toSet().length, DbSchema.restoreTruncateOrder.length);
  });
}
