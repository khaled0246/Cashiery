/// مزوّدات Riverpod: طبقة الحقن (DI) + حالة التطبيق + مزوّدات البيانات.
///
/// قرار: استخدام `Provider` بسيط بدون codegen لتقليل زمن compile وسهولة المراجعة.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db/app_database.dart';
import '../data/repositories/customer_repository.dart';
import '../data/repositories/excel_service.dart';
import '../data/repositories/expense_shift_repository.dart';
import '../data/repositories/product_repository.dart';
import '../data/repositories/sale_repository.dart';
import '../data/repositories/settings_repository.dart';
import '../data/repositories/supplier_repository.dart';
import '../domain/entities/models.dart';
import '../domain/usecases/sale_calculator.dart';
import '../features/backup/backup_service.dart';
import '../features/printing/thermal_printer_service.dart';
import '../features/printing/whatsapp_service.dart';
import 'constants/strings.dart';
import 'utils/money.dart';

// ---------------------------------------------------------------------------
// البنية التحتية
// ---------------------------------------------------------------------------

final databaseProvider = Provider<AppDatabase>((ref) => AppDatabase.instance);

final productRepoProvider = Provider<ProductRepository>((ref) => ProductRepository(ref.watch(databaseProvider)));
final saleRepoProvider = Provider<SaleRepository>((ref) => SaleRepository(ref.watch(databaseProvider)));
final customerRepoProvider = Provider<CustomerRepository>((ref) => CustomerRepository(ref.watch(databaseProvider)));
final supplierRepoProvider = Provider<SupplierRepository>((ref) => SupplierRepository(ref.watch(databaseProvider)));
final expenseRepoProvider = Provider<ExpenseRepository>((ref) => ExpenseRepository(ref.watch(databaseProvider)));
final shiftRepoProvider = Provider<ShiftRepository>((ref) => ShiftRepository(ref.watch(databaseProvider)));
final dashboardRepoProvider = Provider<DashboardRepository>((ref) => DashboardRepository(ref.watch(databaseProvider)));
final settingsRepoProvider = Provider<SettingsRepository>((ref) => SettingsRepository(ref.watch(databaseProvider)));
final userRepoProvider = Provider<UserRepository>((ref) => UserRepository(ref.watch(databaseProvider)));
final backupServiceProvider = Provider<BackupService>((ref) => BackupService(ref.watch(databaseProvider)));
final printerServiceProvider = Provider<ThermalPrinterService>((ref) {
  final s = ThermalPrinterService();
  ref.onDispose(s.disconnect);
  return s;
});
final excelServiceProvider = Provider<ExcelService>((ref) => ExcelService());
final whatsappServiceProvider = Provider<WhatsappService>((ref) => WhatsappService());

// ---------------------------------------------------------------------------
// الإعدادات
// ---------------------------------------------------------------------------

/// إعدادات المتجر — AsyncValue لأنها تُقرأ من قاعدة البيانات.
final storeSettingsProvider =
    AsyncNotifierProvider<StoreSettingsNotifier, StoreSettings>(StoreSettingsNotifier.new);

class StoreSettingsNotifier extends AsyncNotifier<StoreSettings> {
  @override
  Future<StoreSettings> build() => ref.watch(settingsRepoProvider).load();

  /// تعديل الإعدادات وحفظها ثم تحديث الحالة.
  /// الاسم `mutate` مختلف عن `AsyncNotifier.update` الموروث عن قصد، لذا ننادي
  /// الدالة باسم `updateSettings` من الشاشات.
  Future<void> updateSettings(StoreSettings Function(StoreSettings) mutate) async {
    final current = state.valueOrNull ?? StoreSettings.defaults;
    final next = mutate(current);
    await ref.read(settingsRepoProvider).save(next);
    state = AsyncData(next);
  }
}

/// نصوص التطبيق حسب اللغة المختارة.
final stringsProvider = Provider<Strings>((ref) {
  final lang = ref.watch(storeSettingsProvider).valueOrNull?.language ?? 'ar';
  return Strings.of(lang);
});

/// الوضع الداكن.
final themeModeProvider = Provider<ThemeMode>((ref) {
  final s = ref.watch(storeSettingsProvider).valueOrNull;
  return switch (s?.themeMode) {
    'dark' => ThemeMode.dark,
    'light' => ThemeMode.light,
    _ => ThemeMode.system,
  };
});

final currencyProvider = Provider<String>((ref) =>
    ref.watch(storeSettingsProvider).valueOrNull?.currency ?? 'EGP');

// ---------------------------------------------------------------------------
// الجلسة والوردية
// ---------------------------------------------------------------------------

/// المستخدم الحالي (null = شاشة PIN).
final currentUserProvider = StateProvider<AppUser?>((ref) => null);

/// الوردية المفتوحة.
final currentShiftProvider = StateProvider<Shift?>((ref) => null);

/// الصلاحيات المشتقة.
final canSeeProfitsProvider =
    Provider<bool>((ref) => ref.watch(currentUserProvider)?.role.canSeeProfits ?? false);

// ---------------------------------------------------------------------------
// المنتجات
// ---------------------------------------------------------------------------

final productSearchProvider = StateProvider<String>((ref) => '');
final selectedCategoryProvider = StateProvider<int?>((ref) => null);

/// نتائج البحث في المنتجات (تتحدّث مع نص البحث والتصنيف).
final productListProvider = FutureProvider.autoDispose<List<Product>>((ref) async {
  final query = ref.watch(productSearchProvider);
  final categoryId = ref.watch(selectedCategoryProvider);
  return ref.watch(productRepoProvider).search(query, categoryId: categoryId, limit: 80);
});

final categoriesProvider = FutureProvider<List<Category>>((ref) =>
    ref.watch(productRepoProvider).categories());

final lowStockProductsProvider = FutureProvider<List<Product>>((ref) =>
    ref.watch(productRepoProvider).list(lowStockOnly: true, limit: 200));

/// منتج محدد (للتفاصيل/التعديل).
final productByIdProvider = FutureProvider.family<Product?, int>((ref, id) =>
    ref.watch(productRepoProvider).byId(id));

// ---------------------------------------------------------------------------
// السلة (Sale Controller)
// ---------------------------------------------------------------------------

class CartState {
  final List<CartLine> lines;
  final Discount invoiceDiscount;
  final bool taxEnabled;
  final Customer? customer;
  final String? note;
  final String? lastScannedBarcode;

  const CartState({
    this.lines = const [],
    this.invoiceDiscount = const Discount.none(),
    this.taxEnabled = true,
    this.customer,
    this.note,
    this.lastScannedBarcode,
  });

  CartState copyWith({
    List<CartLine>? lines,
    Discount? invoiceDiscount,
    bool? taxEnabled,
    Customer? customer,
    bool clearCustomer = false,
    String? note,
    String? lastScannedBarcode,
  }) =>
      CartState(
        lines: lines ?? this.lines,
        invoiceDiscount: invoiceDiscount ?? this.invoiceDiscount,
        taxEnabled: taxEnabled ?? this.taxEnabled,
        customer: clearCustomer ? null : (customer ?? this.customer),
        note: note ?? this.note,
        lastScannedBarcode: lastScannedBarcode ?? this.lastScannedBarcode,
      );

  bool get isEmpty => lines.isEmpty;

  /// إجماليات محسوبة عبر محرّك الحساب الموحّد.
  /// [paid] يُمرَّر للتحقق من الآجل/الجزئي (خصم المدفوع لحساب المتبقي).
  CartTotals totals({num taxRate = 0, bool taxInclusive = false, Money? paid}) => SaleCalculator.compute(
        lines: lines,
        invoiceDiscount: invoiceDiscount,
        taxRate: taxEnabled ? taxRate : 0,
        taxEnabled: taxEnabled,
        taxInclusive: taxInclusive,
        paid: paid,
      );

  /// يحسب إجماليات بمعطيات الإعدادات الحالية.
  CartTotals totalsWith(StoreSettings settings, {Money? paid}) => totals(
        taxRate: settings.taxRate,
        taxInclusive: settings.taxInclusive,
        paid: paid,
      );
}

final cartProvider = NotifierProvider<CartNotifier, CartState>(CartNotifier.new);

class CartNotifier extends Notifier<CartState> {
  @override
  CartState build() => const CartState();

  /// يضيف منتجًا (أو يزيد كميته إن موجودًا). يعيد true للمنتجات المضافة حديثًا.
  bool addProduct(Product product, {Qty? qty, Money? unitPrice}) {
    final addQty = qty ?? const Qty(1000);
    final existingIndex = state.lines.indexWhere((l) => l.product.id == product.id);
    if (existingIndex >= 0) {
      final lines = [...state.lines];
      final line = lines[existingIndex];
      lines[existingIndex] = line.copyWith(qty: line.qty + addQty);
      state = state.copyWith(lines: lines);
      return false;
    }
    state = state.copyWith(lines: [
      ...state.lines,
      CartLine(
        product: product,
        qty: addQty,
        unitPrice: unitPrice ?? product.salePrice,
      ),
    ]);
    return true;
  }

  void setQty(int productId, Qty qty) {
    if (qty.milli <= 0) {
      removeProduct(productId);
      return;
    }
    state = state.copyWith(lines: [
      for (final l in state.lines)
        if (l.product.id == productId) l.copyWith(qty: qty) else l,
    ]);
  }

  void increment(int productId, {int deltaMilli = 1000}) {
    final line = state.lines.firstWhere((l) => l.product.id == productId);
    setQty(productId, line.qty + Qty(deltaMilli));
  }

  void setUnitPrice(int productId, Money price) {
    state = state.copyWith(lines: [
      for (final l in state.lines)
        if (l.product.id == productId) l.copyWith(unitPrice: price) else l,
    ]);
  }

  void setLineDiscount(int productId, Discount discount) {
    state = state.copyWith(lines: [
      for (final l in state.lines)
        if (l.product.id == productId) l.copyWith(discount: discount) else l,
    ]);
  }

  void removeProduct(int productId) {
    state = state.copyWith(lines: state.lines.where((l) => l.product.id != productId).toList());
  }

  void setInvoiceDiscount(Discount d) => state = state.copyWith(invoiceDiscount: d);

  void setTaxEnabled(bool enabled) => state = state.copyWith(taxEnabled: enabled);

  void setCustomer(Customer? c) =>
      state = state.copyWith(customer: c, clearCustomer: c == null);

  void setNote(String note) => state = state.copyWith(note: note);

  void clear() => state = const CartState();

  /// استبدال المنتجات في السلة بكميات محدثة (بعد تحديث المخزون).
  Future<void> refreshProducts(ProductRepository repo) async {
    final ids = state.lines.map((l) => l.product.id).toSet();
    final updated = <CartLine>[];
    for (final l in state.lines) {
      final p = await repo.byId(l.product.id);
      if (p != null) {
        updated.add(CartLine(product: p, qty: l.qty, unitPrice: l.unitPrice, discount: l.discount));
      }
    }
    if (updated.length != ids.length) return;
    state = state.copyWith(lines: updated);
  }
}

// ---------------------------------------------------------------------------
// العملاء والموردون
// ---------------------------------------------------------------------------

final customerQueryProvider = StateProvider<String>((ref) => '');
final customersProvider = FutureProvider.autoDispose<List<Customer>>((ref) =>
    ref.watch(customerRepoProvider).search(ref.watch(customerQueryProvider)));
final debtorsProvider = FutureProvider.autoDispose<List<Customer>>((ref) =>
    ref.watch(customerRepoProvider).list(debtorsOnly: true));
final customerStatementProvider = FutureProvider.family<List<JournalEntry>, int>((ref, id) =>
    ref.watch(customerRepoProvider).statement(id));

final suppliersProvider = FutureProvider.autoDispose<List<Supplier>>((ref) =>
    ref.watch(supplierRepoProvider).list());

// ---------------------------------------------------------------------------
// لوحة التحكم والتقارير
// ---------------------------------------------------------------------------

final dashboardProvider = FutureProvider.autoDispose<DashboardData>((ref) =>
    ref.watch(dashboardRepoProvider).load());

/// نطاق فترة التقارير.
class ReportRange {
  final DateTime from;
  final DateTime to;
  const ReportRange(this.from, this.to);

  static ReportRange today() {
    final n = DateTime.now();
    final start = DateTime(n.year, n.month, n.day);
    return ReportRange(start, start.add(const Duration(days: 1)));
  }

  static ReportRange thisWeek() {
    final n = DateTime.now();
    final start = DateTime(n.year, n.month, n.day).subtract(Duration(days: n.weekday - 1));
    return ReportRange(start, start.add(const Duration(days: 7)));
  }

  static ReportRange thisMonth() {
    final n = DateTime.now();
    return ReportRange(DateTime(n.year, n.month, 1), DateTime(n.year, n.month + 1, 1));
  }
}

final reportRangeProvider = StateProvider<ReportRange>((ref) => ReportRange.today());

final reportInvoicesProvider = FutureProvider.autoDispose<List<SaleInvoice>>((ref) {
  final r = ref.watch(reportRangeProvider);
  return ref.watch(saleRepoProvider).inRange(r.from, r.to);
});

final reportExpensesProvider = FutureProvider.autoDispose<List<Expense>>((ref) {
  final r = ref.watch(reportRangeProvider);
  return ref.watch(expenseRepoProvider).inRange(r.from, r.to);
});

final expenseCategoriesProvider = FutureProvider.autoDispose<List<ExpenseCategory>>((ref) =>
    ref.watch(expenseRepoProvider).categories());

final shiftsProvider = FutureProvider.autoDispose<List<Shift>>((ref) =>
    ref.watch(shiftRepoProvider).history());

final usersProvider = FutureProvider.autoDispose<List<AppUser>>((ref) =>
    ref.watch(userRepoProvider).all());

/// ملخص فواتير الوردية المفتوحة (عدد/كاش/إجمالي).
final shiftSummaryProvider = FutureProvider.autoDispose<({int count, Money cash, Money total})>((ref) async {
  final shift = ref.watch(currentShiftProvider);
  if (shift == null) return (count: 0, cash: const Money.zero(), total: const Money.zero());
  return ref.watch(saleRepoProvider).shiftSummary(shift.id);
});
