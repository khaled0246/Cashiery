/// نصوص التطبيق — عربي (افتراضي) وإنجليزي.
/// مفتاح واحد ونصّان، بدون ملفات ARB لتبسيط التشغيل والمراجعة.
library;

class Strings {
  final bool isArabic;
  const Strings(this.isArabic);

  static const Strings ar = Strings(true);
  static const Strings en = Strings(false);

  static Strings of(String languageCode) => languageCode == 'en' ? en : ar;

  String _t(String a, String b) => isArabic ? a : b;

  // عام
  String get appName => _t('كاشيري', 'Cashiery');
  String get save => _t('حفظ', 'Save');
  String get cancel => _t('إلغاء', 'Cancel');
  String get delete => _t('حذف', 'Delete');
  String get edit => _t('تعديل', 'Edit');
  String get add => _t('إضافة', 'Add');
  String get search => _t('بحث', 'Search');
  String get retry => _t('إعادة المحاولة', 'Retry');
  String get close => _t('إغلاق', 'Close');
  String get confirm => _t('تأكيد', 'Confirm');
  String get yes => _t('نعم', 'Yes');
  String get no => _t('لا', 'No');
  String get loading => _t('جارٍ التحميل…', 'Loading…');
  String get currency => _t('العملة', 'Currency');
  String get today => _t('اليوم', 'Today');
  String get week => _t('الأسبوع', 'Week');
  String get month => _t('الشهر', 'Month');
  String get custom => _t('فترة مخصصة', 'Custom');
  String get all => _t('الكل', 'All');

  // التنقل
  String get dashboard => _t('لوحة التحكم', 'Dashboard');
  String get sell => _t('البيع', 'Sell');
  String get products => _t('المنتجات', 'Products');
  String get customers => _t('العملاء', 'Customers');
  String get more => _t('المزيد', 'More');

  // شاشة البيع
  String get cart => _t('السلة', 'Cart');
  String get emptyCart => _t('السلة فارغة', 'Cart is empty');
  String get emptyCartHint => _t('امسح باركود منتج أو ابحث عنه بالاسم لإضافته.', 'Scan a product or search by name to add it.');
  String get scan => _t('مسح', 'Scan');
  String get checkout => _t('الدفع', 'Checkout');
  String get discount => _t('خصم', 'Discount');
  String get tax => _t('ضريبة', 'Tax');
  String get total => _t('الإجمالي', 'Total');
  String get subtotal => _t('المجموع', 'Subtotal');
  String get paid => _t('المدفوع', 'Paid');
  String get change => _t('الباقي', 'Change');
  String get due => _t('المتبقي', 'Due');
  String get credit => _t('آجل', 'Credit');
  String get hold => _t('معلّقة', 'Hold');
  String get checkoutSuccess => _t('تم إتمام البيع بنجاح', 'Sale completed');
  String get printReceipt => _t('طباعة', 'Print');
  String get sendWhatsapp => _t('إرسال واتساب', 'Send WhatsApp');
  String get newSale => _t('بيع جديد', 'New sale');
  String get selectCustomer => _t('اختيار العميل', 'Select customer');
  String get walkIn => _t('عميل نقدي', 'Walk-in');
  String get paymentMethod => _t('طريقة الدفع', 'Payment method');
  String get insufficientStock => _t('الكمية أكبر من المخزون', 'Quantity exceeds stock');
  String get productAdded => _t('تمت الإضافة', 'Added');
  String get barcodeNotFound => _t('الباركود غير موجود', 'Barcode not found');
  String get addNewProduct => _t('إضافة منتج جديد', 'Add new product');

  // لوحة التحكم
  String get sales => _t('المبيعات', 'Sales');
  String get netProfit => _t('صافي الربح', 'Net profit');
  String get inventoryValue => _t('قيمة المخزون', 'Inventory value');
  String get receivables => _t('فلوس عند العملاء', 'Receivables');
  String get lowStock => _t('منتجات تحتاج تعبئة', 'Low stock');
  String get topSelling => _t('الأكثر مبيعًا', 'Top selling');
  String get topProfitable => _t('الأكثر ربحًا', 'Most profitable');
  String get invoices => _t('فواتير', 'invoices');
  String get noData => _t('لا توجد بيانات بعد', 'No data yet');
  String get noDataHint => _t('ابدأ ببيع أول منتج لتظهر لك الأرقام هنا.', 'Make your first sale to see numbers here.');

  // المنتجات
  String get productName => _t('اسم المنتج', 'Product name');
  String get barcode => _t('الباركود', 'Barcode');
  String get category => _t('التصنيف', 'Category');
  String get costPrice => _t('سعر الشراء', 'Cost price');
  String get salePrice => _t('سعر البيع', 'Sale price');
  String get quantity => _t('الكمية', 'Quantity');
  String get unit => _t('الوحدة', 'Unit');
  String get minQty => _t('حد التنبيه', 'Min. alert');
  String get expiry => _t('تاريخ الصلاحية', 'Expiry date');
  String get stock => _t('المخزون', 'Stock');
  String get outOfStock => _t('نفد المخزون', 'Out of stock');
  String get importExcel => _t('استيراد Excel', 'Import Excel');
  String get exportExcel => _t('تصدير Excel', 'Export Excel');
  String get printLabels => _t('طباعة ملصقات باركود', 'Print barcode labels');

  // الطباعة
  String get printer => _t('الطابعة', 'Printer');
  String get connectPrinter => _t('اتصال بطابعة', 'Connect printer');
  String get testPrint => _t('طباعة تجريبية', 'Test print');
  String get paperSize => _t('مقاس الورق', 'Paper size');
  String get printerConnected => _t('الطابعة متصلة', 'Printer connected');
  String get printerDisconnected => _t('الطابعة غير متصلة', 'Printer disconnected');
  String get searchingPrinters => _t('جارٍ البحث عن طابعات…', 'Searching printers…');

  // العملاء
  String get customerName => _t('اسم العميل', 'Customer name');
  String get phone => _t('الهاتف', 'Phone');
  String get creditLimit => _t('سقف الائتمان', 'Credit limit');
  String get statement => _t('كشف حساب', 'Statement');
  String get recordPayment => _t('تسجيل دفعة', 'Record payment');
  String get sendReminder => _t('إرسال تذكير', 'Send reminder');
  String get balance => _t('الرصيد', 'Balance');

  // الإعدادات
  String get settings => _t('الإعدادات', 'Settings');
  String get storeName => _t('اسم المحل', 'Store name');
  String get address => _t('العنوان', 'Address');
  String get language => _t('اللغة', 'Language');
  String get darkMode => _t('الوضع الداكن', 'Dark mode');
  String get backup => _t('النسخ الاحتياطي', 'Backup');
  String get restore => _t('استعادة', 'Restore');
  String get users => _t('المستخدمون', 'Users');
  String get reports => _t('التقارير', 'Reports');
  String get expenses => _t('المصروفات', 'Expenses');
  String get shifts => _t('الورديات', 'Shifts');
  String get supplier => _t('الموردون', 'Suppliers');
  String get returns => _t('المرتجعات', 'Returns');

  // أخطاء
  String get errorGeneric => _t('حدث خطأ غير متوقع', 'Something went wrong');
  String get permissionCamera => _t('بحاجة صلاحية الكاميرا لمسح الباركود', 'Camera permission is needed to scan');
  String get permissionBluetooth => _t('بحاجة صلاحية البلوتوث لطباعة الفواتير', 'Bluetooth permission is needed to print');
  String get noInternetNote => _t('التطبيق يعمل بدون إنترنت', 'Works offline');
}
