/// مستودع المصروفات والورديات.
library;

import 'package:sqflite/sqflite.dart';

import '../../core/utils/money.dart';
import '../../domain/entities/models.dart';
import '../../domain/usecases/analytics.dart';
import '../db/app_database.dart';
import '../db/mappers.dart';

class ExpenseRepository {
  ExpenseRepository(this._app);

  final AppDatabase _app;
  Database get _db => _app.db;

  Future<List<ExpenseCategory>> categories() async {
    final rows = await _db.query('expense_categories', orderBy: 'id ASC');
    return rows.map((r) => ExpenseCategory(id: Mappers.intVal(r['id']), name: r['name'] as String)).toList();
  }

  Future<int> create({required int categoryId, required Money amount, required AppUser user, String? note}) async {
    if (!amount.isPositive) throw ArgumentError('المبلغ يجب أن يكون أكبر من صفر');
    return _db.insert('expenses', {
      'category_id': categoryId,
      'amount': amount.cents,
      'note': note,
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'user_id': user.id,
    });
  }

  Future<List<Expense>> inRange(DateTime from, DateTime to) async {
    final rows = await _db.rawQuery('''
      SELECT e.*, c.name AS category_name FROM expenses e
      LEFT JOIN expense_categories c ON c.id = e.category_id
      WHERE e.created_at >= ? AND e.created_at < ?
      ORDER BY e.created_at DESC
    ''', [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch]);
    return rows.map(Mappers.expense).toList();
  }

  Future<Money> totalInRange(DateTime from, DateTime to) async {
    final v = Sqflite.firstIntValue(await _db.rawQuery(
      'SELECT COALESCE(SUM(amount),0) FROM expenses WHERE created_at >= ? AND created_at < ?',
      [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
    ));
    return Money(v ?? 0);
  }
}

class ShiftRepository {
  ShiftRepository(this._app);

  final AppDatabase _app;
  Database get _db => _app.db;

  Future<Shift?> currentOpen() async {
    final rows = await _db.query('shifts', where: 'is_open = 1', orderBy: 'opened_at DESC', limit: 1);
    return rows.isEmpty ? null : Mappers.shift(rows.first);
  }

  Future<Shift> open({required AppUser user, required Money openingCash}) async {
    final existing = await currentOpen();
    if (existing != null) return existing;
    final now = DateTime.now();
    final id = await _db.insert('shifts', {
      'user_id': user.id,
      'user_name': user.name,
      'opened_at': now.millisecondsSinceEpoch,
      'opening_cash': openingCash.cents,
      'is_open': 1,
    });
    return Shift(id: id, userId: user.id, userName: user.name, openedAt: now, openingCash: openingCash);
  }

  /// يقفل الوردية بعد جرد الكاش ويحسب الفرق.
  Future<Shift> close({
    required int shiftId,
    required Money countedCash,
    required Money expectedCash,
    required Money salesCash,
    String? note,
  }) async {
    final difference = countedCash - expectedCash;
    await _db.update('shifts', {
      'closed_at': DateTime.now().millisecondsSinceEpoch,
      'closing_count': countedCash.cents,
      'expected_cash': expectedCash.cents,
      'difference': difference.cents,
      'is_open': 0,
      'note': note,
    }, where: 'id = ?', whereArgs: [shiftId]);
    final rows = await _db.query('shifts', where: 'id = ?', whereArgs: [shiftId]);
    return Mappers.shift(rows.first);
  }

  Future<List<Shift>> history({int limit = 50}) async {
    final rows = await _db.query('shifts', orderBy: 'opened_at DESC', limit: limit);
    return rows.map(Mappers.shift).toList();
  }

  /// الكاش المتوقع داخل الوردية = رصيد افتتاحي + مبيعات نقدية − مصروفات نقدية.
  Future<({Money expected, Money salesCash, Money expenses})> cashSummary(Shift shift, ExpenseRepository expenses) async {
    final sales = await _app.db.rawQuery('''
      SELECT COALESCE(SUM(CASE WHEN is_return = 1 THEN paid
                               WHEN payment_method IN ('cash','partial') THEN paid - change_amount
                               ELSE 0 END), 0) AS cash
      FROM sales WHERE shift_id = ? AND status = 'completed'
    ''', [shift.id]);
    final salesCash = Money(Mappers.intVal(sales.first['cash']));
    final exp = await expenses.totalInRange(shift.openedAt, DateTime.now().add(const Duration(seconds: 1)));
    final expected = shift.openingCash + salesCash - exp;
    return (expected: expected, salesCash: salesCash, expenses: exp);
  }
}

class DashboardRepository {
  DashboardRepository(this._app);

  final AppDatabase _app;

  /// كل البيانات اللازمة للوحة التحكم في استعلامات قليلة.
  Future<DashboardData> load({DateTime? now}) async {
    final n = now ?? DateTime.now();
    final todayStart = DateTime(n.year, n.month, n.day);
    final tomorrow = todayStart.add(const Duration(days: 1));
    final weekStart = todayStart.subtract(Duration(days: todayStart.weekday - 1));
    final monthStart = DateTime(n.year, n.month, 1);
    final yearAgo = todayStart.subtract(const Duration(days: 365));

    final salesRepo = _app.db;
    final invoices = await _loadInvoices(yearAgo, tomorrow);

    final expenseRows = await salesRepo.rawQuery('''
      SELECT e.*, c.name AS category_name FROM expenses e
      LEFT JOIN expense_categories c ON c.id = e.category_id
      WHERE e.created_at >= ?
    ''', [yearAgo.millisecondsSinceEpoch]);
    final expenses = expenseRows.map(Mappers.expense).toList();

    final productRows = await salesRepo.rawQuery(
        'SELECT p.*, c.name AS category_name FROM products p LEFT JOIN categories c ON c.id = p.category_id WHERE p.deleted_at IS NULL AND p.is_active = 1');
    final products = productRows.map(Mappers.product).toList();

    final customerRows = await salesRepo.query('customers', where: 'deleted_at IS NULL');
    final customers = customerRows.map(Mappers.customer).toList();

    final today = Analytics.periodStats(invoices: invoices, expenses: expenses, from: todayStart, to: tomorrow);
    final yesterday = Analytics.periodStats(invoices: invoices, expenses: expenses,
        from: todayStart.subtract(const Duration(days: 1)), to: todayStart);
    final week = Analytics.periodStats(invoices: invoices, expenses: expenses, from: weekStart, to: tomorrow);
    final month = Analytics.periodStats(invoices: invoices, expenses: expenses, from: monthStart, to: tomorrow);

    return DashboardData(
      today: today,
      yesterday: yesterday,
      week: week,
      month: month,
      inventory: Analytics.inventoryValue(products),
      receivables: Analytics.receivables(customers),
      daily: Analytics.dailySeries(invoices: invoices, expenses: expenses,
          from: todayStart.subtract(const Duration(days: 6)), to: todayStart),
      weekly: Analytics.dailySeries(invoices: invoices, expenses: expenses, from: monthStart, to: todayStart),
      topSelling: Analytics.topProducts(invoices: invoices, from: monthStart, to: tomorrow, limit: 5),
      topProfitable: Analytics.topProducts(invoices: invoices, from: monthStart, to: tomorrow, byProfit: true, limit: 5),
      lowStock: products.where((p) => p.isLowStock || p.isOutOfStock).toList()
        ..sort((a, b) => a.stockQty.milli.compareTo(b.stockQty.milli)),
      expiringSoon: products.where((p) => p.isExpiringSoon).toList(),
      recentSales: invoices.where((i) => !i.isReturn).take(5).toList(),
    );
  }

  Future<List<SaleInvoice>> _loadInvoices(DateTime from, DateTime to) async {
    final rows = await _app.db.query('sales',
        where: 'created_at >= ? AND created_at < ?',
        whereArgs: [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch],
        orderBy: 'created_at DESC');
    if (rows.isEmpty) return const [];
    // نجلب بنود الفواتير في النطاق فقط (وليس الجدول كاملًا) للحفاظ على الأداء
    final ids = rows.map((r) => Mappers.intVal(r['id'])).toList();
    final placeholders = List.filled(ids.length, '?').join(',');
    final items = await _app.db.query('sale_items',
        where: 'sale_id IN ($placeholders)', whereArgs: ids);
    final bySale = <int, List<SaleItem>>{};
    for (final r in items) {
      bySale.putIfAbsent(Mappers.intVal(r['sale_id']), () => []).add(Mappers.saleItem(r));
    }
    return rows.map((r) => Mappers.sale(r, items: bySale[Mappers.intVal(r['id'])] ?? const [])).toList();
  }
}

class DashboardData {
  final PeriodStats today;
  final PeriodStats yesterday;
  final PeriodStats week;
  final PeriodStats month;
  final ({Money atCost, Money atSale, int itemCount, int lowStockCount, int outOfStockCount}) inventory;
  final ({Money total, List<Customer> sorted}) receivables;
  final List<DailyPoint> daily;
  final List<DailyPoint> weekly;
  final List<ProductSalesStat> topSelling;
  final List<ProductSalesStat> topProfitable;
  final List<Product> lowStock;
  final List<Product> expiringSoon;
  final List<SaleInvoice> recentSales;

  const DashboardData({
    required this.today,
    required this.yesterday,
    required this.week,
    required this.month,
    required this.inventory,
    required this.receivables,
    required this.daily,
    required this.weekly,
    required this.topSelling,
    required this.topProfitable,
    required this.lowStock,
    required this.expiringSoon,
    required this.recentSales,
  });

  static final DashboardData empty = DashboardData(
    today: PeriodStats.empty,
    yesterday: PeriodStats.empty,
    week: PeriodStats.empty,
    month: PeriodStats.empty,
    inventory: (atCost: Money.zero(), atSale: Money.zero(), itemCount: 0, lowStockCount: 0, outOfStockCount: 0),
    receivables: (total: Money.zero(), sorted: <Customer>[]),
    daily: [],
    weekly: [],
    topSelling: [],
    topProfitable: [],
    lowStock: [],
    expiringSoon: [],
    recentSales: [],
  );
}
