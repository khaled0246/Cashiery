/// تحويل صفوف قاعدة البيانات ↔ كيانات المجال.
/// الأعمدة INTEGER بالقروش/الملي-وحدات، والتواريخ بالـepoch ms.
library;

import '../../core/utils/money.dart';
import '../../domain/entities/models.dart';

class Mappers {
  static DateTime date(dynamic v) =>
      DateTime.fromMillisecondsSinceEpoch((v as num?)?.toInt() ?? 0);
  static DateTime? dateOrNull(dynamic v) =>
      v == null ? null : DateTime.fromMillisecondsSinceEpoch((v as num).toInt());
  static String? text(dynamic v) => v as String?;
  static int intVal(dynamic v) => (v as num?)?.toInt() ?? 0;
  static num numVal(dynamic v) => (v as num?) ?? 0;
  static bool boolVal(dynamic v) => intVal(v) == 1;

  // ------------------------------------------------------------------ product
  static Product product(Map<String, Object?> r) => Product(
        id: intVal(r['id']),
        name: r['name'] as String,
        barcode: text(r['barcode']),
        internalBarcode: text(r['internal_barcode']),
        categoryId: r['category_id'] as int?,
        categoryName: r['category_name'] as String?,
        costPrice: Money(intVal(r['cost_price'])),
        salePrice: Money(intVal(r['sale_price'])),
        stockQty: Qty(intVal(r['stock_qty'])),
        unit: ProductUnit.fromName(r['unit'] as String? ?? 'piece'),
        minQty: Qty(intVal(r['min_qty'])),
        expiryDate: dateOrNull(r['expiry_date']),
        imagePath: text(r['image_path']),
        isActive: boolVal(r['is_active']),
        allowSellWithoutStock: boolVal(r['allow_sell_without_stock']),
        deletedAt: dateOrNull(r['deleted_at']),
      );

  // ----------------------------------------------------------------- customer
  static Customer customer(Map<String, Object?> r) => Customer(
        id: intVal(r['id']),
        name: r['name'] as String,
        phone: text(r['phone']),
        creditLimit: Money(intVal(r['credit_limit'])),
        balance: Money(intVal(r['balance_cache'])),
        notes: text(r['notes']),
        createdAt: date(r['created_at']),
      );

  static Supplier supplier(Map<String, Object?> r) => Supplier(
        id: intVal(r['id']),
        name: r['name'] as String,
        phone: text(r['phone']),
        balance: Money(intVal(r['balance_cache'])),
        createdAt: date(r['created_at']),
      );

  // --------------------------------------------------------------------- sale
  static SaleItem saleItem(Map<String, Object?> r) => SaleItem(
        id: intVal(r['id']),
        productId: intVal(r['product_id']),
        productName: r['product_name'] as String,
        unitName: (r['unit_name'] as String?) ?? '',
        qty: Qty(intVal(r['qty'])),
        unitPrice: Money(intVal(r['unit_price'])),
        unitCost: Money(intVal(r['unit_cost'])),
        discount: Discount.fromRaw((r['discount_type'] as String?) ?? 'amount', intVal(r['discount_value'])),
        total: Money(intVal(r['total'])),
      );

  static SaleInvoice sale(Map<String, Object?> r, {List<SaleItem> items = const []}) => SaleInvoice(
        id: intVal(r['id']),
        number: r['number'] as String,
        customerId: r['customer_id'] as int?,
        customerName: r['customer_name'] as String?,
        customerPhone: r['customer_phone'] as String?,
        userId: intVal(r['user_id']),
        userName: (r['user_name'] as String?) ?? '',
        shiftId: r['shift_id'] as int?,
        items: items,
        itemsSubtotal: Money(intVal(r['subtotal'])),
        invoiceDiscount: Discount.amount(intVal(r['invoice_discount'])),
        discountTotal: Money(intVal(r['discount_total'])),
        taxAmount: Money(intVal(r['tax_amount'])),
        taxRate: numVal(r['tax_rate']),
        total: Money(intVal(r['total'])),
        paid: Money(intVal(r['paid'])),
        change: Money(intVal(r['change_amount'])),
        due: Money(intVal(r['due'])),
        costTotal: Money(intVal(r['cost_total'])),
        paymentMethod: PaymentMethod.fromName(r['payment_method'] as String? ?? 'cash'),
        status: SaleStatus.values.firstWhere(
          (s) => s.name == (r['status'] as String? ?? 'completed'),
          orElse: () => SaleStatus.completed,
        ),
        createdAt: date(r['created_at']),
        note: text(r['note']),
        originalSaleId: r['original_sale_id'] as int?,
        isReturn: boolVal(r['is_return']),
      );

  static Expense expense(Map<String, Object?> r) => Expense(
        id: intVal(r['id']),
        categoryId: intVal(r['category_id']),
        categoryName: (r['category_name'] as String?) ?? '',
        amount: Money(intVal(r['amount'])),
        note: text(r['note']),
        createdAt: date(r['created_at']),
        userId: intVal(r['user_id']),
      );

  static Shift shift(Map<String, Object?> r) => Shift(
        id: intVal(r['id']),
        userId: intVal(r['user_id']),
        userName: (r['user_name'] as String?) ?? '',
        openedAt: date(r['opened_at']),
        closedAt: dateOrNull(r['closed_at']),
        openingCash: Money(intVal(r['opening_cash'])),
        closingCount: r['closing_count'] == null ? null : Money(intVal(r['closing_count'])),
        expectedCash: r['expected_cash'] == null ? null : Money(intVal(r['expected_cash'])),
        difference: r['difference'] == null ? null : Money(intVal(r['difference'])),
        note: text(r['note']),
        isOpen: boolVal(r['is_open']),
      );

  static AppUser user(Map<String, Object?> r) => AppUser(
        id: intVal(r['id']),
        name: r['name'] as String,
        role: UserRole.fromName(r['role'] as String? ?? 'cashier'),
        pinHash: r['pin_hash'] as String,
        isActive: boolVal(r['is_active']),
        createdAt: date(r['created_at']),
      );

  static JournalEntry journal(Map<String, Object?> r) => JournalEntry(
        id: intVal(r['id']),
        party: (r['party_type'] as String) == 'supplier' ? LedgerParty.supplier : LedgerParty.customer,
        partyId: intVal(r['party_id']),
        debit: Money(intVal(r['debit'])),
        credit: Money(intVal(r['credit'])),
        refType: (r['ref_type'] as String?) ?? '',
        refId: r['ref_id'] as int?,
        description: (r['description'] as String?) ?? '',
        createdAt: date(r['created_at']),
        userId: intVal(r['user_id']),
      );

  // ------------------------------------------------------------------ helpers
  static Map<String, Object?> productRow({
    required String name,
    String? barcode,
    String? internalBarcode,
    int? categoryId,
    required int costPrice,
    required int salePrice,
    required int stockQty,
    required String unit,
    required int minQty,
    int? expiryDate,
    String? imagePath,
    bool isActive = true,
    bool allowSellWithoutStock = false,
    int? deletedAt,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return {
      'name': name,
      'name_norm': normalizeArabic(name),
      'barcode': barcode,
      'internal_barcode': internalBarcode,
      'category_id': categoryId,
      'cost_price': costPrice,
      'sale_price': salePrice,
      'stock_qty': stockQty,
      'unit': unit,
      'min_qty': minQty,
      'expiry_date': expiryDate,
      'image_path': imagePath,
      'is_active': isActive ? 1 : 0,
      'allow_sell_without_stock': allowSellWithoutStock ? 1 : 0,
      'created_at': now,
      'updated_at': now,
      'deleted_at': deletedAt,
    };
  }

  /// تطبيع النص العربي للبحث السريع: إزالة التشكيل، توحيد الألف والياء والتاء المربوطة، lowercase.
  static String normalizeArabic(String input) {
    var s = input.trim().toLowerCase();
    // تشكيل
    s = s.replaceAll(RegExp(r'[\u064B-\u0652\u0670\u0640]'), '');
    // الألف
    s = s.replaceAll(RegExp(r'[أإآٱ]'), 'ا');
    // الياء
    s = s.replaceAll('ى', 'ي');
    // التاء المربوطة
    s = s.replaceAll('ة', 'ه');
    // الأرقام العربية
    const ar = '٠١٢٣٤٥٦٧٨٩';
    for (var i = 0; i < 10; i++) {
      s = s.replaceAll(ar[i], '$i');
    }
    s = s.replaceAll(RegExp(r'\s+'), ' ');
    return s;
  }
}
