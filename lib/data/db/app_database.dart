/// إدارة فتح قاعدة البيانات وتهيئتها (SQL خام + sqflite).
///
/// منفصل عن واجهة Flutter ليمكن اختباره على `sqflite_common_ffi` في CI.
library;

import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'schema.dart';
import 'seed.dart';

class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  Database? _db;

  Database get db {
    final d = _db;
    if (d == null) throw StateError('قاعدة البيانات غير مفتوحة — نادِ AppDatabase.instance.open() أولًا.');
    return d;
  }

  bool get isOpen => _db != null;

  /// فتح قاعدة البيانات على المسار الافتراضي (المحمّل أو ملف محدد للاختبار).
  Future<void> open({String? path, DatabaseFactory? factory}) async {
    if (_db != null) return;
    final f = factory ?? databaseFactory;
    final dbPath = path ??
        p.join(await getDatabasesPath(), 'cashiery.db');
    _db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: DbSchema.version,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
        onOpen: _onOpen,
      ),
    );
  }

  /// إغلاق (مفيد في الاختبارات).
  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  /// قاعدة بيانات في الذاكرة للاختبارات والمسارات السريعة.
  Future<void> openInMemory(DatabaseFactory factory) async {
    await close();
    _db = await factory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: DbSchema.version,
        onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
  }

  Future<void> _onOpen(Database db) async {
    // تحسين الأداء: WAL لأداء كتابة/قراءة أفضل على الأجهزة.
    try {
      await db.execute('PRAGMA journal_mode = WAL');
      await db.execute('PRAGMA synchronous = NORMAL');
      await db.execute('PRAGMA temp_store = MEMORY');
      await db.execute('PRAGMA cache_size = -8000');
    } catch (_) {
      // في الذاكرة قد لا يدعم WAL — نتجاهل
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    final batch = db.batch();
    for (final stmt in DbSchema.createStatements) {
      batch.execute(stmt);
    }
    await batch.commit(noResult: true);
    await SeedData.run(db);
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // هيكل للترقيات القادمة — كل ترقية في خطوة مستقلة ومحمية.
    // مثال:
    // if (oldVersion < 2) { await db.execute('ALTER TABLE ...'); }
    await _onOpen(db);
  }

  /// تنفيذ عملية كتابة داخل transaction واحدة.
  Future<T> transaction<T>(Future<T> Function(Transaction txn) action) async {
    return db.transaction(action);
  }
}
