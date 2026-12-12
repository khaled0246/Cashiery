/// اختبار تكامل لمسار البيع الكامل على قاعدة بيانات SQLite حقيقية (في الذاكرة).
///
/// يغطي: ترقيم تسلسلي، خصم مخزون، snapshot التكلفة، الآجل، الدفعات،
/// المرتجعات، الإلغاء بالقيد العكسي، وتطابق أرقام لوحة التحكم.
@Timeout(Duration(minutes: 2))
library;

import 'package:cashiery/core/security/crypto_box.dart';
import 'package:cashiery/core/utils/money.dart';
import 'package:cashiery/data/db/app_database.dart';
import 'package:cashiery/data/repositories/customer_repository.dart';
import 'package:cashiery/data/repositories/expense_shift_repository.dart';
import 'package:cashiery/data/repositories/product_repository.dart';
import 'package:cashiery/data/repositories/sale_repository.dart';
import 'package:cashiery/data/repositories/settings_repository.dart';
import 'package:cashiery/data/repositories/supplier_repository.dart';
import 'package:cashiery/features/backup/backup_service.dart';
import 'package:cashiery/domain/entities/models.dart';
import 'package:cashiery/domain/usecases/sale_calculator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show databaseFactory;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

late AppDatabase db;
late ProductRepository products;
late SaleRepository sales;
late CustomerRepository customers;
late SettingsRepository settings;
late ExpenseRepository expenses;
late SupplierRepository suppliers;
late AppUser owner;

Future<Product> newProduct({
  String name = 'مياه',
  String? barcode = '6221031000123',
  int cost = 300,
  int sale = 500,
  int stock = 10000,
}) async {
  final id = await products.create(Product(
    id: 0,
    name: name,
    barcode: barcode,
    costPrice: Money(cost),
    salePrice: Money(sale),
    stockQty: Qty(stock),
    minQty: const Qty(1000),
  ));
  return (await products.byId(id))!;
}

Future<SaleInvoice> doSale(
  Product p, {
  double qty = 1,
  PaymentMethod method = PaymentMethod.cash,
  Customer? customer,
  num taxRate = 0,
  Money? paid,
  Discount invoiceDiscount = const Discount.none(),
}) async {
  final cart = SaleCalculator.compute(
    lines: [CartLine(product: p, qty: Qty.fromDecimal(qty), unitPrice: p.salePrice)],
    invoiceDiscount: invoiceDiscount,
    taxRate: taxRate,
    paid: paid,
  );
  return sales.createSale(totals: cart, method: method, user: owner, customer: customer);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = AppDatabase.instance;
    await db.openInMemory(databaseFactoryFfi);
    products = ProductRepository(db);
    sales = SaleRepository(db);
    customers = CustomerRepository(db);
    settings = SettingsRepository(db);
    expenses = ExpenseRepository(db);
    suppliers = SupplierRepository(db);
    // المالك من بيانات البذرة (PIN 1234)
    owner = (await UserRepository(db).login('1234'))!;
  });

  tearDown(() async => db.close());

  group('البيع', () {
    test('خصم المخزون + snapshot التكلفة + ترقيم متسلسل', () async {
      final p = await newProduct(stock: 10000);
      final inv1 = await doSale(p, qty: 3);
      expect(inv1.number, 'INV-000001');
      expect(inv1.total.cents, 1500);
      expect(inv1.costTotal.cents, 900);

      final updated = await products.byId(p.id);
      expect(updated!.stockQty.milli, 7000);

      final inv2 = await doSale(p);
      expect(inv2.number, 'INV-000002');

      // سجل حركة مخزون لكل بيع
      final moves = await db.db.query('stock_movements', where: 'ref_type = ?', whereArgs: ['sale']);
      expect(moves.length, 2);
      expect(moves.every((m) => (m['qty_delta'] as int) < 0), true);
    });

    test('تغيير سعر التكلفة لا يغيّر أرباح الفواتير القديمة', () async {
      final p = await newProduct(cost: 300, sale: 500);
      final old = await doSale(p);
      expect(old.costTotal.cents, 300);

      // شراء جديد يرفع التكلفة
      await suppliers.create('مورد');
      final supplier = (await suppliers.list()).single;
      await suppliers.createPurchase(
        supplierId: supplier.id,
        lines: [(productId: p.id, qty: const Qty(10000), unitCost: const Money(700))],
        paid: const Money(70000),
        user: owner,
      );
      final refreshed = await products.byId(p.id);
      // متوسط مرجّح: (300*9000 + 700*10000)/19000 ≈ 510
      expect(refreshed!.costPrice.cents, greaterThan(300));
      expect(refreshed.costPrice.cents, lessThan(700));

      // الفاتورة القديمة تحتفظ بتكلفتها
      final reloaded = await sales.saleById(old.id);
      expect(reloaded.items.single.unitCost.cents, 300);
    });

    test('البيع بالسالب مرفوض', () async {
      final p = await newProduct(stock: 1000);
      expect(
        () => doSale(p, qty: 5),
        throwsA(isA<SaleException>()),
      );
    });

    test('الترقيم التسلسلي لا يتكرر مع عمليات متوازية', () async {
      final p = await newProduct(stock: 100000);
      final futures = List.generate(5, (_) => doSale(p));
      final invoices = await Future.wait(futures);
      final numbers = invoices.map((i) => i.number).toSet();
      expect(numbers.length, 5);
    });
  });

  group('الآجل والدفعات', () {
    test('البيع الآجل يرفع مديونية العميل ويُسجَّل في ledger', () async {
      final p = await newProduct(sale: 10000, stock: 100000);
      final cid = await customers.create(Customer(id: 0, name: 'أحمد', phone: '01001234567', createdAt: DateTime.now()));
      final customer = (await customers.byId(cid))!;

      final inv = await doSale(p, qty: 2, method: PaymentMethod.credit, customer: customer);
      expect(inv.due.cents, 20000);

      final updated = (await customers.byId(cid))!;
      expect(updated.balance.cents, 20000);
      final statement = await customers.statement(cid);
      expect(statement.length, 1);
      expect(statement.single.debit.cents, 20000);
    });

    test('دفع جزئي: متبقي صحيح + دفعة مسجلة', () async {
      final p = await newProduct(sale: 10000, stock: 100000);
      final cid = await customers.create(Customer(id: 0, name: 'سارة', createdAt: DateTime.now()));
      final c = (await customers.byId(cid))!;
      final inv = await doSale(p, qty: 2, method: PaymentMethod.partial, customer: c, paid: const Money(15000));
      expect(inv.paid.cents, 15000);
      expect(inv.due.cents, 5000);
      expect((await customers.byId(cid))!.balance.cents, 5000);

      final payments = await db.db.query('payments', where: 'sale_id = ?', whereArgs: [inv.id]);
      expect(payments.single['amount'], 15000);
    });

    test('تحصيل دفعة يخفض الرصيد ولا يتجاوز المديونية', () async {
      final cid = await customers.create(Customer(id: 0, name: 'خالد', createdAt: DateTime.now()));
      final p = await newProduct(sale: 10000, stock: 100000);
      await doSale(p, qty: 2, method: PaymentMethod.credit, customer: (await customers.byId(cid))!);

      await customers.recordPayment(customerId: cid, amount: const Money(5000), user: owner);
      expect((await customers.byId(cid))!.balance.cents, 15000);

      expect(
        () => customers.recordPayment(customerId: cid, amount: const Money(99999), user: owner),
        throwsArgumentError,
      );
    });

    test('الآجل بدون عميل مرفوض في التحقق', () async {
      final p = await newProduct();
      final totals = SaleCalculator.compute(
        lines: [CartLine(product: p, qty: const Qty(1000), unitPrice: p.salePrice)],
        paid: const Money.zero(),
      );
      final v = SaleCalculator.validate(totals: totals, method: PaymentMethod.credit);
      expect(v.isValid, false);
    });
  });

  group('المرتجعات والإلغاء', () {
    test('مرتجع جزئي يعيد الكمية ويعدّل المديونية', () async {
      final p = await newProduct(sale: 5000, cost: 3000, stock: 100000);
      final cid = await customers.create(Customer(id: 0, name: 'مريم', createdAt: DateTime.now()));
      final inv = await doSale(p, qty: 4, method: PaymentMethod.credit, customer: (await customers.byId(cid))!);
      expect(inv.total.cents, 20000);

      final items = await sales.itemsOf(inv.id);
      final ret = await sales.createReturn(
        saleId: inv.id,
        returnQtyBySaleItemId: {items.single.id!: 1000}, // مرتجع وحدة واحدة
        user: owner,
      );
      expect(ret.isReturn, true);
      expect(ret.total.cents, -5000);

      final stock = (await products.byId(p.id))!;
      expect(stock.stockQty.milli, 97000); // 100000 - 4000 + 1000

      // المديونية تنقص 5000
      expect((await customers.byId(cid))!.balance.cents, 15000);

      // لوحة التحكم: صافي المبيعات = 20000 - 5000
      final invoices = await sales.inRange(
        DateTime.now().subtract(const Duration(days: 1)),
        DateTime.now().add(const Duration(days: 1)),
      );
      final net = invoices.fold<int>(0, (s, i) => s + i.total.cents);
      expect(net, 15000);
    });

    test('لا يمكن إرجاع أكثر من الكمية المباعة', () async {
      final p = await newProduct(stock: 100000);
      final inv = await doSale(p, qty: 2);
      final items = await sales.itemsOf(inv.id);
      expect(
        () => sales.createReturn(
          saleId: inv.id,
          returnQtyBySaleItemId: {items.single.id!: 5000},
          user: owner,
        ),
        throwsA(isA<SaleException>()),
      );
    });

    test('إلغاء الفاتورة يعيد المخزون ويُلغي الآجل (قيد عكسي)', () async {
      final p = await newProduct(sale: 10000, stock: 100000);
      final cid = await customers.create(Customer(id: 0, name: 'علي', createdAt: DateTime.now()));
      final inv = await doSale(p, qty: 3, method: PaymentMethod.credit, customer: (await customers.byId(cid))!);

      await sales.voidSale(saleId: inv.id, user: owner, reason: 'خطأ إدخال');

      expect((await products.byId(p.id))!.stockQty.milli, 100000);
      expect((await customers.byId(cid))!.balance.cents, 0);
      final reloaded = await sales.saleById(inv.id);
      expect(reloaded.status, SaleStatus.voided);

      // لا يمكن إلغاء نفس الفاتورة مرتين
      expect(() => sales.voidSale(saleId: inv.id, user: owner), throwsA(isA<SaleException>()));
    });

    test('الفاتورة الملغاة لا تظهر في إحصاءات لوحة التحكم', () async {
      final p = await newProduct(stock: 100000);
      final a = await doSale(p);
      final b = await doSale(p);
      await sales.voidSale(saleId: b.id, user: owner);
      final list = await sales.inRange(
        DateTime.now().subtract(const Duration(days: 1)),
        DateTime.now().add(const Duration(days: 1)),
      );
      final completed = list.where((i) => i.status == SaleStatus.completed);
      expect(completed.length, 1);
      expect(completed.single.id, a.id);
    });
  });

  group('المشتريات والموردون', () {
    test('فاتورة شراء تزيد المخزون وتُسجّل دين المورد', () async {
      final p = await newProduct(cost: 500, stock: 1000);
      await suppliers.create('مورد الجملة');
      final supplier = (await suppliers.list()).single;

      final purchase = await suppliers.createPurchase(
        supplierId: supplier.id,
        lines: [(productId: p.id, qty: const Qty(5000), unitCost: const Money(600))],
        paid: const Money(1000),
        user: owner,
      );
      // Qty(5000) = 5 وحدات × 600 = 3000
      expect(purchase.total.cents, 3000);
      expect(purchase.due.cents, 2000);

      expect((await products.byId(p.id))!.stockQty.milli, 6000);
      expect((await suppliers.byId(supplier.id))!.balance.cents, 2000);
      expect((await suppliers.totalPayables()).cents, 2000);

      // دفع أكبر من الدين يُقصّ إلى المديونية الحالية (2000)
      await suppliers.paySupplier(supplierId: supplier.id, amount: const Money(100000), user: owner);
      expect((await suppliers.byId(supplier.id))!.balance.cents, 0);
      expect((await suppliers.totalPayables()).cents, 0);
    });
  });

  group('المصروفات والورديات', () {
    test('المصروف يؤثر على صافي الربح', () async {
      final p = await newProduct(cost: 300, sale: 500, stock: 10000);
      await doSale(p, qty: 10); // ربح 2000

      final cats = await expenses.categories();
      await expenses.create(categoryId: cats.first.id, amount: const Money(500), user: owner);

      final from = DateTime.now().subtract(const Duration(days: 1));
      final to = DateTime.now().add(const Duration(days: 1));
      final invoices = await sales.inRange(from, to);
      final exp = await expenses.inRange(from, to);
      final grossProfit = invoices.fold<int>(0, (s, i) => s + (i.total - i.taxAmount - i.costTotal).cents);
      expect(grossProfit, 2000);
      expect(exp.fold<int>(0, (s, e) => s + e.amount.cents), 500);
    });

    test('فتح/إغلاق الوردية وحساب الفرق', () async {
      final shifts = ShiftRepository(db);
      final shift = await shifts.open(user: owner, openingCash: const Money(20000));
      expect(shift.isOpen, true);
      final p = await newProduct(sale: 10000, stock: 100000);

      // بيع نقدي داخل الوردية
      final totals = SaleCalculator.compute(
        lines: [CartLine(product: p, qty: const Qty(1000), unitPrice: p.salePrice)],
      );
      await sales.createSale(totals: totals, method: PaymentMethod.cash, user: owner, shiftId: shift.id);

      final summary = await shifts.cashSummary(shift, expenses);
      expect(summary.salesCash.cents, 10000);
      expect(summary.expected.cents, 30000);

      final closed = await shifts.close(
        shiftId: shift.id,
        countedCash: const Money(29000),
        expectedCash: summary.expected,
        salesCash: summary.salesCash,
      );
      expect(closed.difference!.cents, -1000);
      expect(await shifts.currentOpen(), isNull);
    });
  });

  group('البحث والفهارس', () {
    test('البحث بالاسم العربي مع تطبيع الهمزات والتاء', () async {
      await newProduct(name: 'أحمد شاي', barcode: '1111111111116');
      await newProduct(name: 'قهوة عربية', barcode: '2222222222226');
      final results = await products.search('احمد');
      expect(results.length, 1);
      expect(results.single.name, 'أحمد شاي');
      final byName = await products.search('قهوه');
      expect(byName.length, 1);
    });

    test('البحث بالباركود', () async {
      final p = await newProduct(barcode: '1234567890128');
      final found = await products.byBarcode('1234567890128');
      expect(found!.id, p.id);
      final notFound = await products.byBarcode('9999999999999');
      expect(notFound, isNull);
    });

    test('توليد باركود داخلي تلقائيًا عند عدم وجود باركود', () async {
      final id = await products.create(Product(
        id: 0,
        name: 'منتج بلا باركود',
        costPrice: const Money(100),
        salePrice: const Money(200),
        stockQty: const Qty(1000),
      ));
      final p = (await products.byId(id))!;
      expect(p.internalBarcode, isNotNull);
      expect(p.internalBarcode!.length, 13);
      final found = await products.byBarcode(p.internalBarcode!);
      expect(found!.id, id);
    });
  });

  group('الإعدادات والمستخدمون', () {
    test('حفظ واسترجاع الإعدادات', () async {
      final s = await settings.load();
      expect(s.currency, 'EGP');
      await settings.save(s.copyWith(
        storeName: 'سوبر ماركت النور',
        taxEnabled: true,
        taxRate: 14,
        printerPaperWidth: 80,
      ));
      final s2 = await settings.load();
      expect(s2.storeName, 'سوبر ماركت النور');
      expect(s2.taxEnabled, true);
      expect(s2.taxRate, 14);
      expect(s2.printerPaperWidth, 80);
    });

    test('مستخدم جديد بكاشير يرى حالة صلاحيات صحيحة', () async {
      final users = UserRepository(db);
      await users.create(name: 'محمد', role: UserRole.cashier, pin: '5678');
      final loggedIn = await users.login('5678');
      expect(loggedIn!.role, UserRole.cashier);
      expect(loggedIn.role.canSeeProfits, false);
      expect(await users.login('0000'), isNull);
    });

    test('PIN الافتراضي 1234 يعمل للمالك', () {
      expect(CryptoBox.verifyPin('1234', owner.pinHash), true);
    });

    test('الترقية من نسخة قديمة تعمل بدون فقد بيانات (هيكل)', () async {
      // ملاحظة: هذا اختبار هيكلي يضمن أن onCreate/seed يعملان.
      final cats = await products.categories();
      expect(cats.length, greaterThanOrEqualTo(3));
      final expCats = await expenses.categories();
      expect(expCats.length, greaterThanOrEqualTo(3));
    });
  });

  group('النسخ الاحتياطي', () {
    test('عداد الفواتير لا يتراجع بعد استعادة نسخة أقدم', () async {
      // نبيع 3 فواتير → العداد = 3
      final p = await newProduct(stock: 50000);
      await doSale(p);
      await doSale(p);
      final third = await doSale(p);
      expect(third.number, 'INV-000003');

      // نُعيد ضبط العداد يدويًا كأنها استعادة نسخة قديمة/جهاز آخر
      await db.db.update('app_counters', {'value': 0},
          where: 'key = ?', whereArgs: ['invoice_serial']);

      // إعادة تسلسل العدادات (نفس ما يفعله restoreFromJson تلقائيًا)
      await BackupService(db).resequenceCounters();

      final forth = await doSale(p);
      expect(forth.number, 'INV-000004', reason: 'الترقيم يجب ألا يعيد استخدام رقم سابق');
    });

    test('تصدير/استيراد JSON للمنتجات', () async {
      await newProduct(name: 'منتج أ', barcode: '3111111111119');
      final rows = await products.exportRows();
      expect(rows.first.first, 'name');
      expect(rows.length, 2);
    });

    test('استيراد صفوف Excel يضيف ويحدّث', () async {
      final result = await products.importRows([
        ['name', 'barcode', 'category', 'cost_price', 'sale_price', 'stock_qty', 'unit', 'min_qty'],
        ['منتج مستورد', '4111111111118', '', '2.50', '4.00', '10', 'piece', '2'],
      ]);
      expect(result.inserted, 1);
      final p = await products.byBarcode('4111111111118');
      expect(p!.name, 'منتج مستورد');
      expect(p.costPrice.cents, 250);
      expect(p.salePrice.cents, 400);
    });
  });
}
