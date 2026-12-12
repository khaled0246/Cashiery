/// كيانات المجال (Domain Entities) — Dart خالص بدون أي اعتماد على Flutter/SQLite.
/// جميع المبالغ بـ[int cents] والكميات بـ[int milli] لضمان الدقة.
library;

import '../../core/utils/money.dart';

// ---------------------------------------------------------------------------
// الصلاحيات والمستخدمون
// ---------------------------------------------------------------------------

/// أدوار المستخدمين. الكاشير لا يرى الأرباح أو أسعار الشراء.
enum UserRole {
  owner,
  manager,
  cashier;

  String get arabicLabel => switch (this) {
        UserRole.owner => 'المالك',
        UserRole.manager => 'مدير',
        UserRole.cashier => 'كاشير',
      };

  /// هل يُسمح بعرض الأرباح وتكاليف الشراء والتقارير المالية؟
  bool get canSeeProfits => this == UserRole.owner || this == UserRole.manager;

  /// هل يُسمح بإدارة المستخدمين والإعدادات الحساسة؟
  bool get canManageUsers => this == UserRole.owner;

  /// هل يُسمح بإلغاء/مرتجع الفواتير؟
  bool get canVoidSales => this != UserRole.cashier;

  /// تعديل المنتجات (سعر/تكلفة/بيانات): للمالك والمدير.
  /// الكاشير يستطيع فقط **إضافة** منتج جديد سريعًا من شاشة المسح (مسح → منتج غير موجود).
  bool get canEditProducts => this != UserRole.cashier;

  /// أقصى نسبة خصم يسمح بها الدور (بالنسبة المئوية). الكاشير محدود لحماية هامش الربح.
  num get maxDiscountPercent => switch (this) {
        UserRole.owner => 100,
        UserRole.manager => 30,
        UserRole.cashier => 10,
      };

  static UserRole fromName(String name) =>
      UserRole.values.firstWhere((r) => r.name == name, orElse: () => UserRole.cashier);
}

class AppUser {
  final int id;
  final String name;
  final UserRole role;
  final String pinHash; // PBKDF2
  final bool isActive;
  final DateTime createdAt;

  const AppUser({
    required this.id,
    required this.name,
    required this.role,
    required this.pinHash,
    this.isActive = true,
    required this.createdAt,
  });

  AppUser copyWith({String? name, UserRole? role, String? pinHash, bool? isActive}) => AppUser(
        id: id,
        name: name ?? this.name,
        role: role ?? this.role,
        pinHash: pinHash ?? this.pinHash,
        isActive: isActive ?? this.isActive,
        createdAt: createdAt,
      );
}

// ---------------------------------------------------------------------------
// المنتجات
// ---------------------------------------------------------------------------

enum ProductUnit {
  piece,
  kg,
  gram,
  liter,
  meter,
  box,
  pack;

  String get arabic => switch (this) {
        ProductUnit.piece => 'قطعة',
        ProductUnit.kg => 'كجم',
        ProductUnit.gram => 'جرام',
        ProductUnit.liter => 'لتر',
        ProductUnit.meter => 'متر',
        ProductUnit.box => 'علبة',
        ProductUnit.pack => 'باكت',
      };

  /// الوحدات الكسرية (وزن/سوائل) تقبل كميات عشرية.
  bool get isFractional =>
      this == ProductUnit.kg || this == ProductUnit.gram || this == ProductUnit.liter || this == ProductUnit.meter;

  static ProductUnit fromName(String n) =>
      ProductUnit.values.firstWhere((u) => u.name == n, orElse: () => ProductUnit.piece);
}

class Category {
  final int id;
  final String name;
  final int sortOrder;

  const Category({required this.id, required this.name, this.sortOrder = 0});
}

class Product {
  final int id;
  final String name;
  final String? barcode;
  final String? internalBarcode;
  final int? categoryId;
  final String? categoryName; // للعرض فقط (join)
  final Money costPrice; // سعر الشراء الحالي (متوسط مرجح)
  final Money salePrice;
  final Qty stockQty;
  final ProductUnit unit;
  final Qty minQty; // حد أدنى للتنبيه
  final DateTime? expiryDate;
  final String? imagePath;
  final bool isActive;
  final bool allowSellWithoutStock; // استثناء صريح لمنتج معيّن
  final DateTime? deletedAt;

  const Product({
    required this.id,
    required this.name,
    this.barcode,
    this.internalBarcode,
    this.categoryId,
    this.categoryName,
    required this.costPrice,
    required this.salePrice,
    required this.stockQty,
    this.unit = ProductUnit.piece,
    this.minQty = const Qty(0),
    this.expiryDate,
    this.imagePath,
    this.isActive = true,
    this.allowSellWithoutStock = false,
    this.deletedAt,
  });

  /// الباركود الفعّال للبحث (مصنعي أو داخلي).
  String? get effectiveBarcode => barcode ?? internalBarcode;

  /// هل المنتج قارب على النفاد؟
  bool get isLowStock => stockQty.milli <= minQty.milli && minQty.milli > 0;

  /// هل المنتج نافد؟
  bool get isOutOfStock => stockQty.milli <= 0;

  /// الربح المتوقع للوحدة.
  Money get unitProfit => salePrice - costPrice;

  /// نسبة ربح الوحدة (فارغة عند تكلفة صفر).
  double get marginPercent =>
      costPrice.cents == 0 ? 0 : (unitProfit.cents / costPrice.cents) * 100;

  /// قيمة المخزون بسعر التكلفة.
  Money get stockValueAtCost =>
      Money((costPrice.cents * stockQty.milli / 1000.0).round());

  /// قيمة المخزون بسعر البيع.
  Money get stockValueAtSale =>
      Money((salePrice.cents * stockQty.milli / 1000.0).round());

  bool get isExpiringSoon => expiryDate != null && expiryDate!.difference(DateTime.now()).inDays <= 30;

  Product copyWith({
    String? name,
    String? barcode,
    String? internalBarcode,
    int? categoryId,
    Money? costPrice,
    Money? salePrice,
    Qty? stockQty,
    ProductUnit? unit,
    Qty? minQty,
    DateTime? expiryDate,
    String? imagePath,
    bool? isActive,
    bool? allowSellWithoutStock,
    DateTime? deletedAt,
  }) =>
      Product(
        id: id,
        name: name ?? this.name,
        barcode: barcode ?? this.barcode,
        internalBarcode: internalBarcode ?? this.internalBarcode,
        categoryId: categoryId ?? this.categoryId,
        categoryName: categoryName,
        costPrice: costPrice ?? this.costPrice,
        salePrice: salePrice ?? this.salePrice,
        stockQty: stockQty ?? this.stockQty,
        unit: unit ?? this.unit,
        minQty: minQty ?? this.minQty,
        expiryDate: expiryDate ?? this.expiryDate,
        imagePath: imagePath ?? this.imagePath,
        isActive: isActive ?? this.isActive,
        allowSellWithoutStock: allowSellWithoutStock ?? this.allowSellWithoutStock,
        deletedAt: deletedAt ?? this.deletedAt,
      );
}

// ---------------------------------------------------------------------------
// العملاء والموردون
// ---------------------------------------------------------------------------

class Customer {
  final int id;
  final String name;
  final String? phone;
  final Money creditLimit;

  /// الرصيد الحالي (موجب = مديونية على العميل).
  final Money balance;
  final String? notes;
  final DateTime createdAt;

  const Customer({
    required this.id,
    required this.name,
    this.phone,
    this.creditLimit = const Money(0),
    this.balance = const Money.zero(),
    this.notes,
    required this.createdAt,
  });

  bool get hasDebt => balance.isPositive;
  bool get isOverLimit => creditLimit.isPositive && balance.cents > creditLimit.cents;

  Customer copyWith({String? name, String? phone, Money? creditLimit, Money? balance, String? notes}) =>
      Customer(
        id: id,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        creditLimit: creditLimit ?? this.creditLimit,
        balance: balance ?? this.balance,
        notes: notes ?? this.notes,
        createdAt: createdAt,
      );
}

class Supplier {
  final int id;
  final String name;
  final String? phone;
  final Money balance; // موجب = مستحق للمورد
  final DateTime createdAt;

  const Supplier({
    required this.id,
    required this.name,
    this.phone,
    this.balance = const Money.zero(),
    required this.createdAt,
  });

  Supplier copyWith({String? name, String? phone, Money? balance}) =>
      Supplier(id: id, name: name ?? this.name, phone: phone ?? this.phone, balance: balance ?? this.balance, createdAt: createdAt);
}

// ---------------------------------------------------------------------------
// الفواتير والمبيعات
// ---------------------------------------------------------------------------

enum PaymentMethod {
  cash,
  wallet,
  visa,
  credit, // آجل كامل
  partial; // دفع جزئي

  String get arabic => switch (this) {
        PaymentMethod.cash => 'كاش',
        PaymentMethod.wallet => 'محفظة',
        PaymentMethod.visa => 'فيزا',
        PaymentMethod.credit => 'آجل',
        PaymentMethod.partial => 'دفع جزئي',
      };

  bool get isImmediate => this == PaymentMethod.cash || this == PaymentMethod.wallet || this == PaymentMethod.visa;

  static PaymentMethod fromName(String n) =>
      PaymentMethod.values.firstWhere((p) => p.name == n, orElse: () => PaymentMethod.cash);
}

enum SaleStatus {
  completed,
  held,
  voided;

  String get arabic => switch (this) {
        SaleStatus.completed => 'مكتملة',
        SaleStatus.held => 'معلّقة',
        SaleStatus.voided => 'ملغاة',
      };
}

/// نوع الخصم: مبلغ ثابت أو نسبة مئوية.
enum DiscountType { amount, percent }

/// خصم مُدخل من المستخدم؛ يُحل إلى مبلغ نهائي عبر [resolvedAmount].
class Discount {
  final DiscountType type;
  final int value; // amount: cents | percent: 0..100 (يمكن كسور مثل 12.5 -> مخزّن ×10)

  const Discount.amount(int cents)
      : type = DiscountType.amount,
        value = cents;
  /// خصم بنسبة مئوية — ليس `const` لأن النسبة تُخزَّن ×10 كعدد صحيح.
  Discount.percent(num percent)
      : type = DiscountType.percent,
        value = (percent * 10).round();
  const Discount.none()
      : type = DiscountType.amount,
        value = 0;

  bool get isEmpty => value == 0;

  /// نسبة الخصم كرقم عشري (مثال 12.5).
  double get percentValue => value / 10.0;

  /// المبلغ الناتج عن الخصم على أساس معيّن.
  Money resolvedAmount(Money base) {
    if (type == DiscountType.amount) return Money(value).min(base);
    return base.percentage(percentValue);
  }

  static Discount fromRaw(String type, int value) =>
      type == 'percent' ? Discount.percent(value / 10.0) : Discount.amount(value);
}

/// بند سلة الإنشاء (قبل الدفع).
class CartLine {
  final Product product;
  final Qty qty;
  final Money unitPrice; // قابل للتعديل (بيع بسعر مختلف)
  final Discount discount;

  const CartLine({
    required this.product,
    required this.qty,
    required this.unitPrice,
    this.discount = const Discount.none(),
  });

  /// سعر التكلفة الذي سيُحفظ snapshot داخل الفاتورة.
  Money get unitCost => product.costPrice;

  Money get gross => qty.timesUnitPrice(unitPrice);
  Money get discountAmount => discount.resolvedAmount(gross);
  Money get netTotal => gross - discountAmount;
  Money get costTotal => Money((unitCost.cents * qty.milli / 1000.0).round());
  Money get profit => netTotal - costTotal;

  CartLine copyWith({Qty? qty, Money? unitPrice, Discount? discount}) => CartLine(
        product: product,
        qty: qty ?? this.qty,
        unitPrice: unitPrice ?? this.unitPrice,
        discount: discount ?? this.discount,
      );
}

/// بند فاتورة محفوظ (بعد الدفع) — يحتفظ بـsnapshot للاسم والتكلفة.
class SaleItem {
  final int? id;
  final int productId;
  final String productName;
  final Qty qty;
  final Money unitPrice;
  final Money unitCost; // snapshot وقت البيع
  final Discount discount;
  final Money total; // بعد خصم البند
  final String unitName;

  const SaleItem({
    this.id,
    required this.productId,
    required this.productName,
    required this.qty,
    required this.unitPrice,
    required this.unitCost,
    required this.discount,
    required this.total,
    this.unitName = 'قطعة',
  });

  Money get gross => qty.timesUnitPrice(unitPrice);
  Money get costTotal => Money((unitCost.cents * qty.milli / 1000.0).round());
  Money get profit => total - costTotal;

  SaleItem copyWith({int? id}) => SaleItem(
        id: id,
        productId: productId,
        productName: productName,
        qty: qty,
        unitPrice: unitPrice,
        unitCost: unitCost,
        discount: discount,
        total: total,
        unitName: unitName,
      );
}

/// فاتورة بيع كاملة.
class SaleInvoice {
  final int id;
  final String number;
  final int? customerId;
  final String? customerName;
  final String? customerPhone;
  final int userId;
  final String userName;
  final int? shiftId;
  final List<SaleItem> items;
  final Discount invoiceDiscount;
  final Money itemsSubtotal; // بعد خصومات البنود
  final Money discountTotal; // خصومات البنود + خصم الفاتورة
  final Money taxAmount;
  final num taxRate;
  final Money total;
  final Money paid;
  final Money change;
  final Money due; // المتبقي (آجل)
  final Money costTotal;
  final PaymentMethod paymentMethod;
  final SaleStatus status;
  final DateTime createdAt;
  final String? note;
  final int? originalSaleId; // للمرتجعات المرتبطة
  final bool isReturn;

  const SaleInvoice({
    required this.id,
    required this.number,
    this.customerId,
    this.customerName,
    this.customerPhone,
    required this.userId,
    required this.userName,
    this.shiftId,
    required this.items,
    this.invoiceDiscount = const Discount.none(),
    required this.itemsSubtotal,
    required this.discountTotal,
    required this.taxAmount,
    this.taxRate = 0,
    required this.total,
    required this.paid,
    this.change = const Money.zero(),
    required this.due,
    required this.costTotal,
    this.paymentMethod = PaymentMethod.cash,
    this.status = SaleStatus.completed,
    required this.createdAt,
    this.note,
    this.originalSaleId,
    this.isReturn = false,
  });

  /// صافي ربح الفاتورة (قبل المصروفات).
  Money get grossProfit => total - taxAmount - costTotal;

  /// هامش الربح كنسبة من الإجمالي.
  double get profitPercent => total.cents == 0 ? 0 : (grossProfit.cents / total.cents) * 100;

  int get itemCount => items.fold<int>(0, (s, i) => s + i.qty.milli);

  SaleInvoice copyWith({SaleStatus? status, Money? paid, Money? due, List<SaleItem>? items}) => SaleInvoice(
        id: id,
        number: number,
        customerId: customerId,
        customerName: customerName,
        customerPhone: customerPhone,
        userId: userId,
        userName: userName,
        shiftId: shiftId,
        items: items ?? this.items,
        invoiceDiscount: invoiceDiscount,
        itemsSubtotal: itemsSubtotal,
        discountTotal: discountTotal,
        taxAmount: taxAmount,
        taxRate: taxRate,
        total: total,
        paid: paid ?? this.paid,
        change: change,
        due: due ?? this.due,
        costTotal: costTotal,
        paymentMethod: paymentMethod,
        status: status ?? this.status,
        createdAt: createdAt,
        note: note,
        originalSaleId: originalSaleId,
        isReturn: isReturn,
      );
}

// ---------------------------------------------------------------------------
// المشتريات، المرتجعات، المصروفات، الورديات، السجل المالي
// ---------------------------------------------------------------------------

class PurchaseItem {
  final int productId;
  final String productName;
  final Qty qty;
  final Money unitCost;
  final Money total;

  const PurchaseItem({
    required this.productId,
    required this.productName,
    required this.qty,
    required this.unitCost,
    required this.total,
  });
}

class Purchase {
  final int id;
  final String number;
  final int supplierId;
  final String supplierName;
  final List<PurchaseItem> items;
  final Money total;
  final Money paid;
  final Money due;
  final DateTime createdAt;

  const Purchase({
    required this.id,
    required this.number,
    required this.supplierId,
    required this.supplierName,
    required this.items,
    required this.total,
    required this.paid,
    required this.due,
    required this.createdAt,
  });
}

class ReturnInvoice {
  final int id;
  final String number;
  final int originalSaleId;
  final String? originalSaleNumber;
  final int? customerId;
  final List<SaleItem> items;
  final Money total;
  final Money refunded;
  final bool restock;
  final DateTime createdAt;

  const ReturnInvoice({
    required this.id,
    required this.number,
    required this.originalSaleId,
    this.originalSaleNumber,
    this.customerId,
    required this.items,
    required this.total,
    required this.refunded,
    this.restock = true,
    required this.createdAt,
  });
}

class ExpenseCategory {
  final int id;
  final String name;

  const ExpenseCategory({required this.id, required this.name});
}

class Expense {
  final int id;
  final int categoryId;
  final String categoryName;
  final Money amount;
  final String? note;
  final DateTime createdAt;
  final int userId;

  const Expense({
    required this.id,
    required this.categoryId,
    required this.categoryName,
    required this.amount,
    this.note,
    required this.createdAt,
    required this.userId,
  });
}

enum MovementReason {
  sale,
  purchase,
  returnIn,
  adjustment,
  opening,
  damage;

  String get arabic => switch (this) {
        MovementReason.sale => 'بيع',
        MovementReason.purchase => 'شراء',
        MovementReason.returnIn => 'مرتجع',
        MovementReason.adjustment => 'تسوية جرد',
        MovementReason.opening => 'رصيد افتتاحي',
        MovementReason.damage => 'تالف',
      };
}

class StockMovement {
  final int id;
  final int productId;
  final Qty qtyDelta;
  final Money unitCost;
  final MovementReason reason;
  final String? refType;
  final int? refId;
  final DateTime createdAt;
  final int userId;

  const StockMovement({
    required this.id,
    required this.productId,
    required this.qtyDelta,
    required this.unitCost,
    required this.reason,
    this.refType,
    this.refId,
    required this.createdAt,
    required this.userId,
  });
}

/// نوع الحساب في السجل المالي: عميل أم مورد.
enum LedgerParty { customer, supplier }

class JournalEntry {
  final int id;
  final LedgerParty party;
  final int partyId;
  final Money debit; // مدين (يزيد ما على العميل)
  final Money credit; // دائن (دفعة/تخفيض)
  final String refType; // sale, payment, return, purchase, opening
  final int? refId;
  final String description;
  final DateTime createdAt;
  final int userId;

  const JournalEntry({
    required this.id,
    required this.party,
    required this.partyId,
    this.debit = const Money.zero(),
    this.credit = const Money.zero(),
    required this.refType,
    this.refId,
    this.description = '',
    required this.createdAt,
    required this.userId,
  });

  Money get signed => debit - credit;
}

class Shift {
  final int id;
  final int userId;
  final String userName;
  final DateTime openedAt;
  final DateTime? closedAt;
  final Money openingCash;
  final Money? closingCount;
  final Money? expectedCash;
  final Money? difference;
  final String? note;
  final bool isOpen;

  const Shift({
    required this.id,
    required this.userId,
    required this.userName,
    required this.openedAt,
    this.closedAt,
    required this.openingCash,
    this.closingCount,
    this.expectedCash,
    this.difference,
    this.note,
    this.isOpen = true,
  });
}

// ---------------------------------------------------------------------------
// الإعدادات
// ---------------------------------------------------------------------------

class StoreSettings {
  final String storeName;
  final String? logoPath;
  final String? address;
  final String? phone;
  final String currency;
  final num taxRate; // %
  final bool taxEnabled;
  final bool taxInclusive;
  final bool allowNegativeStock;
  final String invoiceFooter;
  final String invoiceHeader;
  final int printerPaperWidth; // 58 أو 80
  final String? lastPrinterId;
  final String? lastPrinterName;
  final String invoiceSendMode; // whatsapp_text | whatsapp_pdf | whatsapp_image
  final String whatsappTemplate;
  final String defaultCountryCode; // 20
  final String language; // ar | en
  final String themeMode; // light | dark | system
  final bool encryptSensitive;
  final int lowStockThreshold;
  final bool autoBackup;
  final String? backupFolder;
  final String businessType;

  const StoreSettings({
    this.storeName = 'متجر كاشيري',
    this.logoPath,
    this.address,
    this.phone,
    this.currency = 'EGP',
    this.taxRate = 0,
    this.taxEnabled = false,
    this.taxInclusive = false,
    this.allowNegativeStock = false,
    this.invoiceFooter = 'شكرًا لتعاملكم معنا 🌟',
    this.invoiceHeader = '',
    this.printerPaperWidth = 58,
    this.lastPrinterId,
    this.lastPrinterName,
    this.invoiceSendMode = 'whatsapp_text',
    this.whatsappTemplate =
        'مرحبًا {customer}، شكرًا لتعاملكم مع {store}.\nفاتورة رقم {invoice}\nالإجمالي: {total}\nالمدفوع: {paid}\nالمتبقي: {due}\n{date}',
    this.defaultCountryCode = '20',
    this.language = 'ar',
    this.themeMode = 'system',
    this.encryptSensitive = true,
    this.lowStockThreshold = 5,
    this.autoBackup = false,
    this.backupFolder,
    this.businessType = 'retail',
  });

  static const StoreSettings defaults = StoreSettings();

  StoreSettings copyWith({
    String? storeName,
    String? logoPath,
    String? address,
    String? phone,
    String? currency,
    num? taxRate,
    bool? taxEnabled,
    bool? taxInclusive,
    bool? allowNegativeStock,
    String? invoiceFooter,
    String? invoiceHeader,
    int? printerPaperWidth,
    String? lastPrinterId,
    String? lastPrinterName,
    String? invoiceSendMode,
    String? whatsappTemplate,
    String? defaultCountryCode,
    String? language,
    String? themeMode,
    bool? encryptSensitive,
    int? lowStockThreshold,
    bool? autoBackup,
    String? backupFolder,
    String? businessType,
  }) =>
      StoreSettings(
        storeName: storeName ?? this.storeName,
        logoPath: logoPath ?? this.logoPath,
        address: address ?? this.address,
        phone: phone ?? this.phone,
        currency: currency ?? this.currency,
        taxRate: taxRate ?? this.taxRate,
        taxEnabled: taxEnabled ?? this.taxEnabled,
        taxInclusive: taxInclusive ?? this.taxInclusive,
        allowNegativeStock: allowNegativeStock ?? this.allowNegativeStock,
        invoiceFooter: invoiceFooter ?? this.invoiceFooter,
        invoiceHeader: invoiceHeader ?? this.invoiceHeader,
        printerPaperWidth: printerPaperWidth ?? this.printerPaperWidth,
        lastPrinterId: lastPrinterId ?? this.lastPrinterId,
        lastPrinterName: lastPrinterName ?? this.lastPrinterName,
        invoiceSendMode: invoiceSendMode ?? this.invoiceSendMode,
        whatsappTemplate: whatsappTemplate ?? this.whatsappTemplate,
        defaultCountryCode: defaultCountryCode ?? this.defaultCountryCode,
        language: language ?? this.language,
        themeMode: themeMode ?? this.themeMode,
        encryptSensitive: encryptSensitive ?? this.encryptSensitive,
        lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
        autoBackup: autoBackup ?? this.autoBackup,
        backupFolder: backupFolder ?? this.backupFolder,
        businessType: businessType ?? this.businessType,
      );
}
