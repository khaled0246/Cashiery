/// مستودع البيع — كل عملية بيع تُنفَّذ داخل transaction واحدة:
/// ترقيم تسلسلي → بنود الفاتورة (snapshot التكلفة) → خصم المخزون → سجل الحركات
/// → الدفعات → قيود الآجل → تحديث أرصدة العملاء.
library;

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../core/utils/money.dart';
import '../../domain/entities/models.dart';
import '../../domain/usecases/sale_calculator.dart';
import '../db/app_database.dart';
import '../db/mappers.dart';

class SaleRepository {
  SaleRepository(this._app);

  final AppDatabase _app;
  Database get _db => _app.db;

  /// يحفظ فاتورة بيع مكتملة ويعيدها مع رقمها.
  ///
  /// كل خطوة داخل نفس الـtransaction — أي فشل يتراجع عن الكل.
  Future<SaleInvoice> createSale({
    required CartTotals totals,
    required PaymentMethod method,
    required AppUser user,
    Customer? customer,
    int? shiftId,
    Money? paid,
    String? note,
    bool restockOnReturn = true,
  }) async {
    final items = SaleCalculator.buildSaleItems(totals);
    final now = DateTime.now();
    // نعتمد المبلغ المُحصَّل المحسوب في السلة (يدعم الدفع الجزئي)،
    // والآجل افتراضيًا بدون دفع. `paid` الصريح يتقدّم على الاثنين.
    final paidAmount = paid ?? (method == PaymentMethod.credit ? const Money.zero() : totals.paid);
    final change = paidAmount.cents > totals.total.cents ? paidAmount - totals.total : const Money.zero();
    final due = totals.total - (paidAmount - change);
    final dueClamped = due.isNegative ? const Money.zero() : due;

    return _db.transaction((txn) async {
      // 1) الترقيم التسلسلي الذري (counter داخل نفس الـtransaction)
      final serial = await _nextCounter(txn, 'invoice_serial');
      final number = 'INV-${serial.toString().padLeft(6, '0')}';

      // 2) تحقق نهائي من المخزون داخل الـtransaction (لتجنّب سباقات الكتابة)
      for (final item in items) {
        final rows = await txn.query('products',
            columns: ['stock_qty', 'allow_sell_without_stock'], where: 'id = ?', whereArgs: [item.productId]);
        if (rows.isEmpty) throw StateError('المنتج "${item.productName}" غير موجود');
        final available = Mappers.intVal(rows.first['stock_qty']);
        final allow = Mappers.boolVal(rows.first['allow_sell_without_stock']);
        if (!allow && item.qty.milli > available) {
          throw SaleException('الكمية المطلوبة من "${item.productName}" غير متوفرة في المخزون ($available).');
        }
      }

      // 3) رأس الفاتورة
      final saleId = await txn.insert('sales', {
        'number': number,
        'customer_id': customer?.id,
        'user_id': user.id,
        'user_name': user.name,
        'shift_id': shiftId,
        'subtotal': totals.itemsNet.cents,
        'items_discount': totals.itemsDiscount.cents,
        'invoice_discount': totals.invoiceDiscount.cents,
        'discount_total': totals.totalDiscount.cents,
        'tax_amount': totals.tax.cents,
        'tax_rate': totals.taxRate,
        'total': totals.total.cents,
        'paid': (paidAmount - change).cents,
        'change_amount': change.cents,
        'due': dueClamped.cents,
        'cost_total': totals.cost.cents,
        'payment_method': method.name,
        'status': SaleStatus.completed.name,
        'is_return': 0,
        'note': note,
        'created_at': now.millisecondsSinceEpoch,
      });

      // 4) البنود + سجل المخزون + خصم الكميات
      for (final item in items) {
        await txn.insert('sale_items', {
          'sale_id': saleId,
          'product_id': item.productId,
          'product_name': item.productName,
          'unit_name': item.unitName,
          'qty': item.qty.milli,
          'unit_price': item.unitPrice.cents,
          'unit_cost': item.unitCost.cents, // snapshot للتكلفة
          'discount_type': item.discount.type.name,
          'discount_value': item.discount.value,
          'discount_amount': item.discount.type == DiscountType.amount
              ? item.discount.value
              : item.gross.percentage(item.discount.percentValue).cents,
          'total': item.total.cents,
        });
        await _applyStockDelta(
          txn,
          productId: item.productId,
          delta: Qty(-item.qty.milli),
          unitCost: item.unitCost.cents,
          reason: MovementReason.sale.name,
          refType: 'sale',
          refId: saleId,
          userId: user.id,
        );
      }

      // 5) الدفعات
      if (paidAmount.cents > 0) {
        await txn.insert('payments', {
          'sale_id': saleId,
          'customer_id': customer?.id,
          'method': method == PaymentMethod.partial ? 'cash' : method.name,
          'amount': (paidAmount - change).cents,
          'created_at': now.millisecondsSinceEpoch,
          'user_id': user.id,
        });
      }

      // 6) قيد الآجل + تحديث رصيد العميل
      if (dueClamped.isPositive && customer != null) {
        await txn.insert('journal_entries', {
          'party_type': 'customer',
          'party_id': customer.id,
          'debit': dueClamped.cents,
          'credit': 0,
          'ref_type': 'sale',
          'ref_id': saleId,
          'description': 'فاتورة رقم $number',
          'created_at': now.millisecondsSinceEpoch,
          'user_id': user.id,
        });
        await _recalcCustomerBalance(txn, customer.id);
      }

      // 7) سجل تدقيق
      await txn.insert('audit_log', {
        'entity': 'sale',
        'entity_id': saleId,
        'action': 'create',
        'payload': jsonEncode({'number': number, 'total': totals.total.cents}),
        'user_id': user.id,
        'created_at': now.millisecondsSinceEpoch,
      });

      return SaleInvoice(
        id: saleId,
        number: number,
        customerId: customer?.id,
        customerName: customer?.name,
        customerPhone: customer?.phone,
        userId: user.id,
        userName: user.name,
        shiftId: shiftId,
        items: items,
        invoiceDiscount: Discount.none(),
        itemsSubtotal: totals.itemsNet,
        discountTotal: totals.totalDiscount,
        taxAmount: totals.tax,
        taxRate: totals.taxRate,
        total: totals.total,
        paid: paidAmount - change,
        change: change,
        due: dueClamped,
        costTotal: totals.cost,
        paymentMethod: method,
        createdAt: now,
      );
    });
  }

  /// فاتورة معلّقة (تُحفظ دون خصم مخزون، وتُسترجع في شاشة البيع).
  Future<int> holdCart({String? label, int? customerId, required List<Map<String, Object?>> itemsJson, required Money total}) =>
      _db.insert('held_carts', {
        'label': label,
        'customer_id': customerId,
        'items_json': jsonEncode(itemsJson),
        'total': total.cents,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });

  Future<List<Map<String, Object?>>> heldCarts() =>
      _db.query('held_carts', orderBy: 'created_at DESC');

  Future<void> deleteHeldCart(int id) => _db.delete('held_carts', where: 'id = ?', whereArgs: [id]);

  /// إلغاء فاتورة (قيد عكسي): يعيد المخزون، يلغي الآجل، ويعلّمها ملغاة.
  Future<void> voidSale({required int saleId, required AppUser user, String? reason}) async {
    await _db.transaction((txn) async {
      final rows = await txn.query('sales', where: 'id = ?', whereArgs: [saleId]);
      if (rows.isEmpty) throw StateError('الفاتورة غير موجودة');
      final sale = Mappers.sale(rows.first);
      if (sale.status == SaleStatus.voided) throw SaleException('الفاتورة ملغاة بالفعل');
      if (sale.isReturn) throw SaleException('لا يمكن إلغاء مرتجع من هنا');

      final items = await txn.query('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
      for (final r in items) {
        final item = Mappers.saleItem(r);
        // إعادة الكمية (قيد عكسي)
        await _applyStockDelta(
          txn,
          productId: item.productId,
          delta: item.qty,
          unitCost: item.unitCost.cents,
          reason: MovementReason.returnIn.name,
          refType: 'sale_void',
          refId: saleId,
          userId: user.id,
        );
      }
      // عكس المديونية
      if (sale.due.isPositive && sale.customerId != null) {
        await txn.insert('journal_entries', {
          'party_type': 'customer',
          'party_id': sale.customerId,
          'debit': 0,
          'credit': sale.due.cents,
          'ref_type': 'sale_void',
          'ref_id': saleId,
          'description': 'إلغاء فاتورة ${sale.number}',
          'created_at': DateTime.now().millisecondsSinceEpoch,
          'user_id': user.id,
        });
        await _recalcCustomerBalance(txn, sale.customerId!);
      }
      await txn.update(
        'sales',
        {'status': SaleStatus.voided.name, 'note': '${sale.note ?? ''}\nإلغاء: ${reason ?? ''}'.trim()},
        where: 'id = ?',
        whereArgs: [saleId],
      );
      await txn.insert('audit_log', {
        'entity': 'sale',
        'entity_id': saleId,
        'action': 'void',
        'payload': jsonEncode({'reason': reason}),
        'user_id': user.id,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  /// مرتجع كامل أو جزئي: يعيد المخزون، ينشئ فاتورة مرتجع (مبلغ سالب)، ويعدل حساب العميل.
  ///
  /// [returnQty] بنود المرتجع بالكميات (أقل من أو يساوي كمية الفاتورة الأصلية).
  Future<SaleInvoice> createReturn({
    required int saleId,
    required Map<int, int> returnQtyBySaleItemId, // saleItemId -> qty milli
    required AppUser user,
    bool restock = true,
    bool refundCash = true,
    String? note,
  }) async {
    final now = DateTime.now();
    return _db.transaction((txn) async {
      final saleRows = await txn.query('sales', where: 'id = ?', whereArgs: [saleId]);
      if (saleRows.isEmpty) throw StateError('الفاتورة غير موجودة');
      final sale = Mappers.sale(saleRows.first);
      if (sale.status == SaleStatus.voided) throw SaleException('لا يمكن عمل مرتجع لفاتورة ملغاة');

      // التحقق من الكميات المرتجعة سابقًا
      final previous = await _previouslyReturned(txn, saleId);
      final itemRows = await txn.query('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);

      final returnItems = <SaleItem>[];
      var totalCents = 0, costCents = 0;
      for (final r in itemRows) {
        final item = Mappers.saleItem(r);
        final requested = returnQtyBySaleItemId[item.id] ?? 0;
        if (requested <= 0) continue;
        final already = previous[item.id] ?? 0;
        final remaining = item.qty.milli - already;
        if (requested > remaining) {
          throw SaleException('الكمية المرتجعة من "${item.productName}" أكبر من المتاح ($remaining).');
        }
        // المبلغ المرتجع نسبيًا (نسبة الكمية × إجمالي البند)
        final portion = (requested / item.qty.milli);
        final lineTotal = Money((item.total.cents * portion).round());
        final lineCost = Money((item.costTotal.cents * portion).round());
        returnItems.add(SaleItem(
          productId: item.productId,
          productName: item.productName,
          qty: Qty(requested),
          unitPrice: item.unitPrice,
          unitCost: item.unitCost,
          discount: item.discount,
          total: lineTotal,
          unitName: item.unitName,
        ));
        totalCents += lineTotal.cents;
        costCents += lineCost.cents;
      }
      if (returnItems.isEmpty) throw SaleException('اختر بندًا واحدًا على الأقل للمرتجع.');

      final serial = await _nextCounter(txn, 'return_serial');
      final number = 'RET-${serial.toString().padLeft(6, '0')}';
      final refund = Money(totalCents);
      // في حالة الآجل: نخفض المديونية أولًا؛ المتبقي يُرد نقدًا.
      var creditApplied = const Money.zero();
      if (sale.customerId != null && sale.due.isPositive && refundCash) {
        creditApplied = refund.min(sale.due);
        await txn.insert('journal_entries', {
          'party_type': 'customer',
          'party_id': sale.customerId,
          'debit': 0,
          'credit': creditApplied.cents,
          'ref_type': 'return',
          'ref_id': saleId,
          'description': 'مرتجع $number',
          'created_at': now.millisecondsSinceEpoch,
          'user_id': user.id,
        });
        await _recalcCustomerBalance(txn, sale.customerId!);
      }

      final returnId = await txn.insert('sales', {
        'number': number,
        'customer_id': sale.customerId,
        'user_id': user.id,
        'user_name': user.name,
        'shift_id': sale.shiftId,
        'subtotal': -totalCents,
        'items_discount': 0,
        'invoice_discount': 0,
        'discount_total': 0,
        'tax_amount': 0,
        'tax_rate': 0,
        'total': -totalCents,
        'paid': -(refund - creditApplied).cents,
        'change_amount': 0,
        'due': 0,
        'cost_total': -costCents,
        'payment_method': 'cash',
        'status': SaleStatus.completed.name,
        'is_return': 1,
        'original_sale_id': saleId,
        'note': note,
        'created_at': now.millisecondsSinceEpoch,
      });

      for (final item in returnItems) {
        await txn.insert('sale_items', {
          'sale_id': returnId,
          'product_id': item.productId,
          'product_name': item.productName,
          'unit_name': item.unitName,
          'qty': -item.qty.milli,
          'unit_price': item.unitPrice.cents,
          'unit_cost': item.unitCost.cents,
          'discount_type': 'amount',
          'discount_value': 0,
          'discount_amount': 0,
          'total': -item.total.cents,
        });
        if (restock) {
          await _applyStockDelta(
            txn,
            productId: item.productId,
            delta: item.qty,
            unitCost: item.unitCost.cents,
            reason: MovementReason.returnIn.name,
            refType: 'return',
            refId: returnId,
            userId: user.id,
          );
        }
      }

      await txn.insert('audit_log', {
        'entity': 'sale',
        'entity_id': returnId,
        'action': 'return',
        'payload': jsonEncode({'original': saleId, 'total': totalCents}),
        'user_id': user.id,
        'created_at': now.millisecondsSinceEpoch,
      });

      return SaleInvoice(
        id: returnId,
        number: number,
        customerId: sale.customerId,
        customerName: sale.customerName,
        userId: user.id,
        userName: user.name,
        shiftId: sale.shiftId,
        items: returnItems,
        itemsSubtotal: Money(-totalCents),
        discountTotal: const Money.zero(),
        taxAmount: const Money.zero(),
        total: Money(-totalCents),
        paid: Money(-(refund - creditApplied).cents),
        due: const Money.zero(),
        costTotal: Money(-costCents),
        paymentMethod: PaymentMethod.cash,
        createdAt: now,
        originalSaleId: saleId,
        isReturn: true,
      );
    });
  }

  Future<Map<int, int>> _previouslyReturned(Transaction txn, int saleId) async {
    // لكل بند في الفاتورة الأصلية: إجمالي الكميات المرتجعة سابقًا من نفس المنتج
    final rows = await txn.rawQuery('''
      SELECT si.id AS sale_item_id, COALESCE(SUM(ABS(ri.qty)), 0) AS returned
      FROM sale_items si
      LEFT JOIN sales r
             ON r.original_sale_id = si.sale_id AND r.is_return = 1 AND r.status = 'completed'
      LEFT JOIN sale_items ri
             ON ri.sale_id = r.id AND ri.product_id = si.product_id
      WHERE si.sale_id = ?
      GROUP BY si.id
    ''', [saleId]);
    final map = <int, int>{};
    for (final r in rows) {
      map[Mappers.intVal(r['sale_item_id'])] = Mappers.intVal(r['returned']);
    }
    return map;
  }

  // ------------------------------------------------------------------ queries
  Future<SaleInvoice> saleById(int id) async {
    final rows = await _db.query('sales', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) throw StateError('الفاتورة غير موجودة');
    final items = await _db.query('sale_items', where: 'sale_id = ?', whereArgs: [id]);
    return Mappers.sale(rows.first, items: items.map(Mappers.saleItem).toList());
  }

  Future<List<SaleItem>> itemsOf(int saleId) async {
    final items = await _db.query('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
    return items.map(Mappers.saleItem).toList();
  }

  /// فواتير في نطاق زمني (للتقارير). تشمل المرتجعات.
  Future<List<SaleInvoice>> inRange(DateTime from, DateTime to, {bool includeItems = true}) async {
    final rows = await _db.query(
      'sales',
      where: 'created_at >= ? AND created_at < ?',
      whereArgs: [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
      orderBy: 'created_at DESC',
    );
    final ids = rows.map((r) => Mappers.intVal(r['id'])).toList();
    final itemsBySale = <int, List<SaleItem>>{};
    if (includeItems && ids.isNotEmpty) {
      final placeholders = List.filled(ids.length, '?').join(',');
      final itemRows = await _db.query('sale_items', where: 'sale_id IN ($placeholders)', whereArgs: ids);
      for (final r in itemRows) {
        final item = Mappers.saleItem(r);
        itemsBySale.putIfAbsent(Mappers.intVal(r['sale_id']), () => []).add(item);
      }
    }
    return rows
        .map((r) => Mappers.sale(r, items: itemsBySale[Mappers.intVal(r['id'])] ?? const []))
        .toList();
  }

  Future<List<SaleInvoice>> recent({int limit = 20}) async {
    final to = DateTime.now().add(const Duration(days: 1));
    final from = DateTime.now().subtract(const Duration(days: 3650));
    final all = await inRange(from, to);
    return all.take(limit).toList();
  }

  Future<List<SaleInvoice>> byCustomer(int customerId, {int limit = 100}) async {
    final rows = await _db.query('sales',
        where: 'customer_id = ?', whereArgs: [customerId], orderBy: 'created_at DESC', limit: limit);
    return Future.wait(rows.map((r) => saleById(Mappers.intVal(r['id']))));
  }

  /// إحصاء الوردية: عدد الفواتير وقيمة المبيعات النقدية.
  Future<({int count, Money cash, Money total})> shiftSummary(int shiftId) async {
    final rows = await _db.rawQuery('''
      SELECT COUNT(*) AS c, 
             COALESCE(SUM(CASE WHEN is_return=1 THEN paid ELSE (CASE WHEN payment_method='credit' THEN 0 ELSE paid - change_amount END) END),0) AS cash,
             COALESCE(SUM(total),0) AS total
      FROM sales WHERE shift_id = ? AND status='completed'
    ''', [shiftId]);
    final r = rows.first;
    return (
      count: Mappers.intVal(r['c']),
      cash: Money(Mappers.intVal(r['cash'])),
      total: Money(Mappers.intVal(r['total'])),
    );
  }

  // ---------------------------------------------------------------- helpers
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

  Future<void> _applyStockDelta(
    Transaction txn, {
    required int productId,
    required Qty delta,
    required int unitCost,
    required String reason,
    required String refType,
    required int refId,
    required int userId,
  }) async {
    if (delta.milli == 0) return;
    await txn.rawUpdate(
      'UPDATE products SET stock_qty = stock_qty + ?, updated_at = ? WHERE id = ?',
      [delta.milli, DateTime.now().millisecondsSinceEpoch, productId],
    );
    await txn.insert('stock_movements', {
      'product_id': productId,
      'qty_delta': delta.milli,
      'unit_cost': unitCost,
      'reason': reason,
      'ref_type': refType,
      'ref_id': refId,
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'user_id': userId,
    });
  }

  Future<void> _recalcCustomerBalance(Transaction txn, int customerId) async {
    final rows = await txn.rawQuery(
      'SELECT COALESCE(SUM(debit),0) - COALESCE(SUM(credit),0) AS bal FROM journal_entries WHERE party_type = ? AND party_id = ?',
      ['customer', customerId],
    );
    await txn.update('customers', {'balance_cache': Mappers.intVal(rows.first['bal'])},
        where: 'id = ?', whereArgs: [customerId]);
  }
}

/// استثناء أعمال مفهوم للمستخدم (رسالة عربية جاهزة للعرض).
class SaleException implements Exception {
  final String message;
  SaleException(this.message);
  @override
  String toString() => message;
}
