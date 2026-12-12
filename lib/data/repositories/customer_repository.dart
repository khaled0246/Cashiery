/// مستودع العملاء: بيانات، مديونيات، كشف حساب، دفعات، سقف ائتمان.
library;

import 'package:sqflite/sqflite.dart';

import '../../core/utils/money.dart';
import '../../domain/entities/models.dart';
import '../../domain/usecases/credit_ledger.dart';
import '../db/app_database.dart';
import '../db/mappers.dart';

class CustomerRepository {
  CustomerRepository(this._app);

  final AppDatabase _app;
  Database get _db => _app.db;

  Future<List<Customer>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return list();
    final rows = await _db.query(
      'customers',
      where: "deleted_at IS NULL AND (name LIKE ? OR phone LIKE ?)",
      whereArgs: ['%$q%', '%$q%'],
      orderBy: 'balance_cache DESC, name ASC',
      limit: 100,
    );
    return rows.map(Mappers.customer).toList();
  }

  Future<List<Customer>> list({bool debtorsOnly = false}) async {
    final rows = await _db.query(
      'customers',
      where: debtorsOnly ? 'deleted_at IS NULL AND balance_cache > 0' : 'deleted_at IS NULL',
      orderBy: 'balance_cache DESC, name ASC',
    );
    return rows.map(Mappers.customer).toList();
  }

  Future<Customer?> byId(int id) async {
    final rows = await _db.query('customers', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Mappers.customer(rows.first);
  }

  Future<Customer?> byPhone(String phone) async {
    final rows = await _db.query('customers', where: 'phone = ? AND deleted_at IS NULL', whereArgs: [phone], limit: 1);
    return rows.isEmpty ? null : Mappers.customer(rows.first);
  }

  Future<int> create(Customer c) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _db.insert('customers', {
      'name': c.name,
      'phone': c.phone,
      'credit_limit': c.creditLimit.cents,
      'balance_cache': c.balance.cents,
      'notes': c.notes,
      'created_at': now,
    });
  }

  Future<void> update(Customer c) async {
    await _db.update(
      'customers',
      {'name': c.name, 'phone': c.phone, 'credit_limit': c.creditLimit.cents, 'notes': c.notes},
      where: 'id = ?',
      whereArgs: [c.id],
    );
  }

  Future<void> softDelete(int id) async {
    await _db.update('customers', {'deleted_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?', whereArgs: [id]);
  }

  /// تسجيل دفعة من عميل (تُخزَّن في payments + journal + تُحدّث الرصيد).
  /// [isDeposit] يسمح بدفعة مقدّمة أكبر من المديونية (تصبح رصيدًا دائنًا).
  Future<Customer> recordPayment({
    required int customerId,
    required Money amount,
    required AppUser user,
    String method = 'cash',
    String note = '',
    bool isDeposit = false,
    int? shiftId,
  }) async {
    if (amount.cents <= 0) throw ArgumentError('المبلغ يجب أن يكون أكبر من صفر');
    return _db.transaction((txn) async {
      final rows = await txn.query('customers', where: 'id = ?', whereArgs: [customerId]);
      if (rows.isEmpty) throw StateError('العميل غير موجود');
      final current = Mappers.customer(rows.first);
      if (!isDeposit && amount.cents > current.balance.cents) {
        throw ArgumentError('المبلغ أكبر من المديونية الحالية (${(current.balance.cents / 100).toStringAsFixed(2)})');
      }
      await txn.insert('payments', {
        'customer_id': customerId,
        'method': method,
        'amount': amount.cents,
        'note': note,
        'created_at': DateTime.now().millisecondsSinceEpoch,
        'user_id': user.id,
      });
      await txn.insert('journal_entries', {
        'party_type': 'customer',
        'party_id': customerId,
        'debit': 0,
        'credit': amount.cents,
        'ref_type': 'payment',
        'description': note.isEmpty ? 'تحصيل دفعة' : note,
        'created_at': DateTime.now().millisecondsSinceEpoch,
        'user_id': user.id,
      });
      final balance = CreditPolicy.newBalance(
        current: current.balance,
        debit: const Money.zero(),
        credit: amount,
      );
      await txn.update('customers', {'balance_cache': balance.cents},
          where: 'id = ?', whereArgs: [customerId]);
      return current.copyWith(balance: balance);
    });
  }

  /// كشف حساب (قيود غير قابلة للحذف).
  Future<List<JournalEntry>> statement(int customerId) async {
    final rows = await _db.query(
      'journal_entries',
      where: 'party_type = ? AND party_id = ?',
      whereArgs: ['customer', customerId],
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(Mappers.journal).toList();
  }

  /// العملاء الأعلى مديونية.
  Future<List<Customer>> topDebtors({int limit = 10}) async {
    final rows = await _db.query('customers',
        where: 'deleted_at IS NULL AND balance_cache > 0',
        orderBy: 'balance_cache DESC',
        limit: limit);
    return rows.map(Mappers.customer).toList();
  }

  Future<Money> totalReceivables() async {
    final v = Sqflite.firstIntValue(await _db.rawQuery(
        'SELECT COALESCE(SUM(balance_cache),0) FROM customers WHERE deleted_at IS NULL AND balance_cache > 0'));
    return Money(v ?? 0);
  }
}
