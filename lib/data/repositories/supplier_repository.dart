/// مستودع الموردين والمشتريات.
/// فاتورة الشراء: تزيد المخزون وتحدّث سعر التكلفة بمتوسط مرجّح، وتسجّل دين المورد.
library;

import 'package:sqflite/sqflite.dart';

import '../../core/utils/money.dart';
import '../../domain/entities/models.dart';
import '../../domain/usecases/inventory_policy.dart';
import '../db/app_database.dart';
import '../db/mappers.dart';

class SupplierRepository {
  SupplierRepository(this._app);

  final AppDatabase _app;
  Database get _db => _app.db;

  Future<List<Supplier>> list() async {
    final rows = await _db.query('suppliers', where: 'deleted_at IS NULL', orderBy: 'name ASC');
    return rows.map(Mappers.supplier).toList();
  }

  Future<Supplier?> byId(int id) async {
    final rows = await _db.query('suppliers', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Mappers.supplier(rows.first);
  }

  Future<int> create(String name, {String? phone}) async => _db.insert('suppliers', {
        'name': name,
        'phone': phone,
        'balance_cache': 0,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });

  Future<void> update(Supplier s) async => _db.update(
        'suppliers',
        {'name': s.name, 'phone': s.phone},
        where: 'id = ?',
        whereArgs: [s.id],
      );

  /// إنشاء فاتورة شراء.
  ///
  /// [lines] (منتج، كمية، سعر وحدة). تُحدّث الكميات والتكلفة، وتُسجَّل ديون المورد
  /// عند عدم السداد الكامل. كل ذلك في transaction واحدة.
  Future<Purchase> createPurchase({
    required int supplierId,
    required List<({int productId, Qty qty, Money unitCost})> lines,
    required Money paid,
    required AppUser user,
    String? note,
  }) async {
    if (lines.isEmpty) throw ArgumentError('أضف بندًا واحدًا على الأقل');
    final now = DateTime.now();
    return _db.transaction((txn) async {
      final supRows = await txn.query('suppliers', where: 'id = ?', whereArgs: [supplierId]);
      if (supRows.isEmpty) throw StateError('المورد غير موجود');

      var total = 0;
      for (final l in lines) {
        total += l.qty.timesUnitPrice(l.unitCost).cents;
      }
      final totalMoney = Money(total);
      final paidClamped = paid.cents > total ? totalMoney : paid;
      final due = totalMoney - paidClamped;

      final serial = await _nextCounter(txn, 'purchase_serial');
      final number = 'PUR-${serial.toString().padLeft(6, '0')}';

      final purchaseId = await txn.insert('purchases', {
        'number': number,
        'supplier_id': supplierId,
        'total': total,
        'paid': paidClamped.cents,
        'due': due.cents,
        'note': note,
        'created_at': now.millisecondsSinceEpoch,
        'user_id': user.id,
      });

      final items = <PurchaseItem>[];
      for (final l in lines) {
        final pRows = await txn.query('products', where: 'id = ?', whereArgs: [l.productId]);
        if (pRows.isEmpty) throw StateError('المنتج غير موجود');
        final product = Mappers.product(pRows.first);

        final newCost = InventoryPolicy.weightedAverageCost(
          currentCost: product.costPrice,
          currentQty: product.stockQty,
          incomingQty: l.qty,
          incomingUnitCost: l.unitCost,
        );
        final lineTotal = l.qty.timesUnitPrice(l.unitCost);

        await txn.update(
          'products',
          {
            'stock_qty': product.stockQty.milli + l.qty.milli,
            'cost_price': newCost.cents,
            'updated_at': now.millisecondsSinceEpoch,
          },
          where: 'id = ?',
          whereArgs: [l.productId],
        );
        await txn.insert('stock_movements', {
          'product_id': l.productId,
          'qty_delta': l.qty.milli,
          'unit_cost': l.unitCost.cents,
          'reason': MovementReason.purchase.name,
          'ref_type': 'purchase',
          'ref_id': purchaseId,
          'created_at': now.millisecondsSinceEpoch,
          'user_id': user.id,
        });
        await txn.insert('purchase_items', {
          'purchase_id': purchaseId,
          'product_id': l.productId,
          'product_name': product.name,
          'qty': l.qty.milli,
          'unit_cost': l.unitCost.cents,
          'total': lineTotal.cents,
        });
        items.add(PurchaseItem(
          productId: l.productId,
          productName: product.name,
          qty: l.qty,
          unitCost: l.unitCost,
          total: lineTotal,
        ));
      }

      // دين المورد
      if (due.isPositive) {
        await txn.insert('journal_entries', {
          'party_type': 'supplier',
          'party_id': supplierId,
          'debit': 0,
          'credit': due.cents, // دائن: مستحق للمورد
          'ref_type': 'purchase',
          'ref_id': purchaseId,
          'description': 'فاتورة شراء $number',
          'created_at': now.millisecondsSinceEpoch,
          'user_id': user.id,
        });
        await _recalcSupplierBalance(txn, supplierId);
      }

      return Purchase(
        id: purchaseId,
        number: number,
        supplierId: supplierId,
        supplierName: supRows.first['name'] as String,
        items: items,
        total: totalMoney,
        paid: paidClamped,
        due: due,
        createdAt: now,
      );
    });
  }

  /// سداد دفعة لمورد.
  Future<void> paySupplier({
    required int supplierId,
    required Money amount,
    required AppUser user,
    String? note,
  }) async {
    if (!amount.isPositive) throw ArgumentError('المبلغ يجب أن يكون أكبر من صفر');
    await _db.transaction((txn) async {
      // لا نسمح بدفع أكثر من المديونية الحالية: نُقصّ المبلغ إليها
      // (يمنع رصيدًا سالبًا غير منطقي في كشف المورد).
      final curRows = await txn.query('suppliers', columns: ['balance_cache'], where: 'id = ?', whereArgs: [supplierId]);
      if (curRows.isEmpty) throw StateError('المورد غير موجود');
      final owed = Money(Mappers.intVal(curRows.first['balance_cache']));
      if (!owed.isPositive) {
        throw ArgumentError('لا توجد مديونية مستحقة لهذا المورد');
      }
      final pay = amount.min(owed);
      await txn.insert('payments', {
        'supplier_id': supplierId,
        'method': 'cash',
        'amount': pay.cents,
        'note': note,
        'created_at': DateTime.now().millisecondsSinceEpoch,
        'user_id': user.id,
      });
      await txn.insert('journal_entries', {
        'party_type': 'supplier',
        'party_id': supplierId,
        'debit': pay.cents,
        'credit': 0,
        'ref_type': 'payment',
        'description': note ?? 'سداد للمورد',
        'created_at': DateTime.now().millisecondsSinceEpoch,
        'user_id': user.id,
      });
      await _recalcSupplierBalance(txn, supplierId);
    });
  }

  Future<List<JournalEntry>> statement(int supplierId) async {
    final rows = await _db.query('journal_entries',
        where: 'party_type = ? AND party_id = ?',
        whereArgs: ['supplier', supplierId],
        orderBy: 'created_at ASC, id ASC');
    return rows.map(Mappers.journal).toList();
  }

  Future<List<Purchase>> purchases({int limit = 100}) async {
    final rows = await _db.query('purchases', orderBy: 'created_at DESC', limit: limit);
    final out = <Purchase>[];
    for (final r in rows) {
      final items = await _db.query('purchase_items', where: 'purchase_id = ?', whereArgs: [r['id']]);
      final sup = await _db.query('suppliers', columns: ['name'], where: 'id = ?', whereArgs: [r['supplier_id']]);
      out.add(Purchase(
        id: Mappers.intVal(r['id']),
        number: r['number'] as String,
        supplierId: Mappers.intVal(r['supplier_id']),
        supplierName: sup.isEmpty ? '' : sup.first['name'] as String,
        items: items
            .map((i) => PurchaseItem(
                  productId: Mappers.intVal(i['product_id']),
                  productName: i['product_name'] as String,
                  qty: Qty(Mappers.intVal(i['qty'])),
                  unitCost: Money(Mappers.intVal(i['unit_cost'])),
                  total: Money(Mappers.intVal(i['total'])),
                ))
            .toList(),
        total: Money(Mappers.intVal(r['total'])),
        paid: Money(Mappers.intVal(r['paid'])),
        due: Money(Mappers.intVal(r['due'])),
        createdAt: Mappers.date(r['created_at']),
      ));
    }
    return out;
  }

  Future<Money> totalPayables() async {
    final v = Sqflite.firstIntValue(await _db.rawQuery(
        "SELECT COALESCE(SUM(credit - debit),0) FROM journal_entries WHERE party_type='supplier'"));
    return Money(v ?? 0);
  }

  Future<int> _nextCounter(Transaction txn, String key) async {
    final rows = await txn.query('app_counters', where: 'key = ?', whereArgs: [key]);
    final next = rows.isEmpty ? 1 : Mappers.intVal(rows.first['value']) + 1;
    if (rows.isEmpty) {
      await txn.insert('app_counters', {'key': key, 'value': next});
    } else {
      await txn.update('app_counters', {'value': next}, where: 'key = ?', whereArgs: [key]);
    }
    return next;
  }

  Future<void> _recalcSupplierBalance(Transaction txn, int supplierId) async {
    final rows = await txn.rawQuery(
      'SELECT COALESCE(SUM(credit),0) - COALESCE(SUM(debit),0) AS bal FROM journal_entries WHERE party_type = ? AND party_id = ?',
      ['supplier', supplierId],
    );
    await txn.update('suppliers', {'balance_cache': Mappers.intVal(rows.first['bal'])},
        where: 'id = ?', whereArgs: [supplierId]);
  }
}
