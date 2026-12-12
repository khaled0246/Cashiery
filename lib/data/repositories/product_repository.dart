/// مستودع المنتجات: بحث سريع مُفهرَس، مسح باركود، إدارة، استيراد/تصدير Excel.
library;

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/utils/barcode_utils.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/models.dart';
import '../db/app_database.dart';
import '../db/mappers.dart';

class ProductRepository {
  ProductRepository(this._app);

  final AppDatabase _app;

  Database get _db => _app.db;

  /// بحث بالاسم/الباركود — يعيد أول 50 نتيجة مرتبة بالأقرب مطابقة.
  /// يستفيد من فهرس `name_norm` و`barcode`.
  Future<List<Product>> search(String query, {int limit = 50, int? categoryId}) async {
    final q = query.trim();
    if (q.isEmpty) {
      return list(limit: limit, categoryId: categoryId);
    }
    final norm = Mappers.normalizeArabic(q);
    final rows = await _db.rawQuery(
      '''
      SELECT p.*, c.name AS category_name FROM products p
      LEFT JOIN categories c ON c.id = p.category_id
      WHERE p.deleted_at IS NULL AND p.is_active = 1
        AND (? IS NULL OR p.category_id = ?)
        AND (p.barcode = ? OR p.internal_barcode = ? 
             OR p.name_norm LIKE ? || '%' OR p.name_norm LIKE '%' || ? || '%')
      ORDER BY
        CASE WHEN p.barcode = ? OR p.internal_barcode = ? THEN 0
             WHEN p.name_norm LIKE ? || '%' THEN 1 ELSE 2 END,
        p.name_norm
      LIMIT ?
      ''',
      [categoryId, categoryId, q, q, norm, norm, q, q, norm, limit],
    );
    return rows.map(Mappers.product).toList();
  }

  Future<List<Product>> list({
    int limit = 500,
    int offset = 0,
    int? categoryId,
    bool lowStockOnly = false,
    bool includeInactive = false,
  }) async {
    final where = <String>['p.deleted_at IS NULL'];
    final args = <Object?>[];
    if (!includeInactive) where.add('p.is_active = 1');
    if (categoryId != null) {
      where.add('p.category_id = ?');
      args.add(categoryId);
    }
    if (lowStockOnly) {
      where.add('p.stock_qty <= p.min_qty');
    }
    final rows = await _db.rawQuery(
      '''SELECT p.*, c.name AS category_name FROM products p
         LEFT JOIN categories c ON c.id = p.category_id
         WHERE ${where.join(' AND ')}
         ORDER BY ${lowStockOnly ? 'p.stock_qty ASC' : 'p.name_norm ASC'}
         LIMIT ? OFFSET ?''',
      [...args, limit, offset],
    );
    return rows.map(Mappers.product).toList();
  }

  Future<Product?> byId(int id) async {
    final rows = await _db.rawQuery(
      '''SELECT p.*, c.name AS category_name FROM products p
         LEFT JOIN categories c ON c.id = p.category_id
         WHERE p.id = ? LIMIT 1''',
      [id],
    );
    return rows.isEmpty ? null : Mappers.product(rows.first);
  }

  /// بحث سريع جدًا بالباركود (فهرس UNIQUE) — يُستخدم عند المسح.
  Future<Product?> byBarcode(String barcode) async {
    final code = barcode.trim();
    if (code.isEmpty) return null;
    final rows = await _db.rawQuery(
      '''SELECT p.*, c.name AS category_name FROM products p
         LEFT JOIN categories c ON c.id = p.category_id
         WHERE (p.barcode = ? OR p.internal_barcode = ?) AND p.deleted_at IS NULL
         LIMIT 1''',
      [code, code],
    );
    return rows.isEmpty ? null : Mappers.product(rows.first);
  }

  /// إضافة منتج. يولّد باركودًا داخليًا تلقائيًا عند عدم وجود باركود.
  /// يعيد معرّف المنتج الجديد.
  Future<int> create(Product product) async {
    return _db.transaction((txn) async {
      String? internal = product.internalBarcode;
      if ((product.barcode ?? '').trim().isEmpty && internal == null) {
        internal = await _nextInternalBarcode(txn);
      }
      final row = Mappers.productRow(
        name: product.name,
        barcode: _nullable(product.barcode),
        internalBarcode: internal,
        categoryId: product.categoryId,
        costPrice: product.costPrice.cents,
        salePrice: product.salePrice.cents,
        stockQty: product.stockQty.milli,
        unit: product.unit.name,
        minQty: product.minQty.milli,
        expiryDate: product.expiryDate?.millisecondsSinceEpoch,
        imagePath: product.imagePath,
        isActive: product.isActive,
        allowSellWithoutStock: product.allowSellWithoutStock,
      );
      final id = await txn.insert('products', row);
      if (product.stockQty.milli != 0) {
        // رصيد افتتاحي مُسجَّل في سجل المخزون
        await txn.insert('stock_movements', {
          'product_id': id,
          'qty_delta': product.stockQty.milli,
          'unit_cost': product.costPrice.cents,
          'reason': 'opening',
          'ref_type': 'product',
          'ref_id': id,
          'created_at': DateTime.now().millisecondsSinceEpoch,
          'user_id': 0,
        });
      }
      return id;
    });
  }

  Future<int> update(Product product) async {
    final row = Mappers.productRow(
      name: product.name,
      barcode: _nullable(product.barcode),
      internalBarcode: _nullable(product.internalBarcode),
      categoryId: product.categoryId,
      costPrice: product.costPrice.cents,
      salePrice: product.salePrice.cents,
      stockQty: product.stockQty.milli,
      unit: product.unit.name,
      minQty: product.minQty.milli,
      expiryDate: product.expiryDate?.millisecondsSinceEpoch,
      imagePath: product.imagePath,
      isActive: product.isActive,
      allowSellWithoutStock: product.allowSellWithoutStock,
    );
    row['created_at'] = null; // لا نلمس تاريخ الإنشاء
    row.remove('created_at');
    row['updated_at'] = DateTime.now().millisecondsSinceEpoch;
    return _db.update('products', row, where: 'id = ?', whereArgs: [product.id]);
  }

  /// حذف ناعم (soft delete) — يحافظ على صحة الفواتير التاريخية.
  Future<void> softDelete(int id) async {
    await _db.update(
      'products',
      {'deleted_at': DateTime.now().millisecondsSinceEpoch, 'is_active': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// تسوية مخزون (جرد): يسجّل حركة الفرق ويحدّث الكمية.
  Future<void> adjustStock({
    required int productId,
    required Qty delta,
    required int userId,
    String reason = 'adjustment',
    String? note,
  }) async {
    await _db.transaction((txn) async {
      final rows = await txn.query('products', columns: ['stock_qty', 'cost_price'], where: 'id = ?', whereArgs: [productId]);
      if (rows.isEmpty) throw StateError('المنتج غير موجود');
      final current = Mappers.intVal(rows.first['stock_qty']);
      await txn.update(
        'products',
        {'stock_qty': current + delta.milli, 'updated_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [productId],
      );
      await txn.insert('stock_movements', {
        'product_id': productId,
        'qty_delta': delta.milli,
        'unit_cost': Mappers.intVal(rows.first['cost_price']),
        'reason': reason,
        'note': note,
        'created_at': DateTime.now().millisecondsSinceEpoch,
        'user_id': userId,
      });
    });
  }

  Future<List<Category>> categories() async {
    final rows = await _db.query('categories', orderBy: 'sort_order ASC, name ASC');
    return rows
        .map((r) => Category(
              id: Mappers.intVal(r['id']),
              name: r['name'] as String,
              sortOrder: Mappers.intVal(r['sort_order']),
            ))
        .toList();
  }

  Future<int> count() async =>
      Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM products WHERE deleted_at IS NULL')) ?? 0;

  Future<int> createCategory(String name) async =>
      _db.insert('categories', {'name': name, 'sort_order': 999});

  // ------------------------------------------------------------- استيراد/تصدير
  /// بيانات تصدير Excel: قائمة صفوف (header + rows).
  Future<List<List<String>>> exportRows() async {
    final products = await list(limit: 100000, includeInactive: true);
    return [
      ['name', 'barcode', 'category', 'cost_price', 'sale_price', 'stock_qty', 'unit', 'min_qty'],
      for (final p in products)
        [
          p.name,
          p.barcode ?? p.internalBarcode ?? '',
          p.categoryName ?? '',
          (p.costPrice.cents / 100).toString(),
          (p.salePrice.cents / 100).toString(),
          p.stockQty.asDouble.toString(),
          p.unit.name,
          p.minQty.asDouble.toString(),
        ],
    ];
  }

  /// استيراد صفوف (مع مراعاة الترقيم الصحيح عند فشل صف).
  Future<({int inserted, int updated, List<String> errors})> importRows(List<List<String>> rows) async {
    var inserted = 0, updated = 0;
    final errors = <String>[];
    if (rows.isEmpty) return (inserted: 0, updated: 0, errors: ['الملف فارغ']);
    // تخطي صف العناوين
    final start = rows.first.any((c) => c.toLowerCase() == 'name') ? 1 : 0;
    for (var i = start; i < rows.length; i++) {
      final r = rows[i];
      if (r.isEmpty || r.first.trim().isEmpty) continue;
      try {
        final name = r[0].trim();
        final barcode = r.length > 1 && r[1].trim().isNotEmpty ? r[1].trim() : null;
        final cost = Money.parse(r.length > 3 ? r[3] : '0');
        final sale = Money.parse(r.length > 4 ? r[4] : '0');
        final stock = r.length > 5 ? (double.tryParse(r[5]) ?? 0) : 0;
        final unit = r.length > 6 ? ProductUnit.fromName(r[6].trim()) : ProductUnit.piece;
        final minQty = r.length > 7 ? (double.tryParse(r[7]) ?? 0) : 0;
        final existing = barcode != null ? await byBarcode(barcode) : null;
        if (existing != null) {
          await update(existing.copyWith(
            name: name,
            costPrice: cost,
            salePrice: sale,
            stockQty: Qty.fromDecimal(stock),
            unit: unit,
            minQty: Qty.fromDecimal(minQty),
          ));
          updated++;
        } else {
          await create(Product(
            id: 0,
            name: name,
            barcode: barcode,
            costPrice: cost,
            salePrice: sale,
            stockQty: Qty.fromDecimal(stock),
            unit: unit,
            minQty: Qty.fromDecimal(minQty),
          ));
          inserted++;
        }
      } catch (e) {
        errors.add('السطر ${i + 1}: $e');
      }
    }
    return (inserted: inserted, updated: updated, errors: errors);
  }

  /// كتالوج JSON للنسخ الاحتياطي السريع (يُستخدم داخل BackupService).
  Future<String> exportJson() async {
    final rows = await _db.query('products');
    return jsonEncode(rows);
  }

  Future<String> _nextInternalBarcode(DatabaseExecutor txn) async {
    final rows = await txn.query('app_counters', where: 'key = ?', whereArgs: ['internal_barcode']);
    var seq = rows.isEmpty ? 1000 : Mappers.intVal(rows.first['value']) + 1;
    // تجنّب التصادم مع باركود موجود
    while (true) {
      final code = BarcodeUtils.internalBarcodeFromSequence(seq);
      final clash = await txn.query('products', columns: ['id'],
          where: 'internal_barcode = ? OR barcode = ?', whereArgs: [code, code], limit: 1);
      if (clash.isEmpty) {
        if (rows.isEmpty) {
          await txn.insert('app_counters', {'key': 'internal_barcode', 'value': seq});
        } else {
          await txn.update('app_counters', {'value': seq}, where: 'key = ?', whereArgs: ['internal_barcode']);
        }
        return code;
      }
      seq++;
    }
  }

  String? _nullable(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();
}
