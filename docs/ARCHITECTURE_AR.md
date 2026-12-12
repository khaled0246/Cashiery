# خطة معمارية — Cashiery (النسخة المطبَّقة)

> تطبيق كاشير موبايل (Flutter / Android أولاً) يعمل **بدون إنترنت** بالكامل.
> هذه الوثيقة تصف **الكود الموجود فعليًا** في المستودع، لا خطة مستقبلية.
> كل قرار معماري مذكور مع سببه.

---

## 1. نظرة عامة

**Clean Architecture** بثلاث طبقات، واتجاه اعتماد واحد (`presentation → domain ← data`):

```
┌────────────────────────────────────────────────────────────┐
│  Presentation (Flutter widgets + Riverpod providers)       │
│  features/*/…  ← لا تعرف شيئًا عن SQL                   │
└───────────────▲────────────────────────────────────────────┘
                │ يقرأ/ينادي
┌───────────────┴────────────────────────────────────────────┐
│  Domain  (Dart خالص، بدون Flutter، مُختبَر بالكامل)          │
│  entities/models.dart · usecases/{sale_calculator,          │
│  credit_ledger, inventory_policy, analytics}               │
└───────────────▲────────────────────────────────────────────┘
                │ تُنفِّذ المستودعات (repositories)
┌───────────────┴────────────────────────────────────────────┐
│  Data  (sqflite + SQL يدوي · ESC/POS · PDF · Backup · Excel)│
└────────────────────────────────────────────────────────────┘
```

**لماذا الحسابات في Domain خالص؟**
لأن الربح/الخصم/الضريبة/الآجل هي قلب تطبيق POS، فيجب أن تكون:
- مُختبَرة `flutter test` بدون محاكي ولا قاعدة بيانات.
- **حتمية**: `int` (قروش) لا `double`.
- مصدرًا واحدًا للحقيقة للشاشة والفاتورة والتقارير.

القيم المالية تُغلَّف في `Money(cents)` والمخزون في `Qty(milli)` (3 منازل عشرية للوزن).
`Money.fromDecimal` / `Qty.fromDecimal` تستخدم `±epsilon` قبل `round()` لتفادي أخطاء الفاصلة العائمة،
و`Money.parse` يطبّع الأرقام العربية الهندية (`٠١٢٣٤٥٦٧٨٩`) والفواصل (`٬` `٫`).

---

## 2. هيكل المجلدات (كما هو في المستودع)

```
lib/
├── main.dart                       # Bootstrap:فتح DB (try/catch) → ProviderScope → App
├── app.dart                        # MaterialApp + RTL + Theme + l10n + بوابة الدخول
├── core/
│   ├── providers.dart              # كل الـRiverpod providers + CartState + money/qty
│   ├── widgets.dart                # عناصر مشتركة (Tag, AmountText, EmptyState, showSnack …)
│   ├── constants/strings.dart      # نصوص وثوابت
│   ├── security/crypto_box.dart    # PBKDF2-HMAC-SHA256 (PIN) + AES للحقول الحساسة
│   ├── theme/app_theme.dart        # ألوان العلامة، الثيم الفاتح/الداكن، أنماط الحقول
│   └── utils/                      # money, formatters, barcode_utils, validators
├── domain/
│   ├── entities/models.dart        # Product, SaleInvoice, SaleItem, Customer, Supplier,
│   │                               # Shift, Expense, PurchaseInvoice, StoreSettings, User …
│   └── usecases/
│       ├── sale_calculator.dart    # حساب الإجمالي/الضريبة/الخصم/المدفوع/المتبقي
│       ├── credit_ledger.dart      # سقف الائتمان + تطبيق الدفعات
│       ├── inventory_policy.dart   # المتوسط المرجّح للتكلفة + تحقق الكميات
│       └── analytics.dart          # PeriodStats, dailySeries, topProducts,
│                                   # inventoryValue, receivables, expectedCashForShift
├── data/
│   ├── db/
│   │   ├── app_database.dart       # Singleton: open/close، PRAGMA، معاملات
│   │   ├── schema.dart             # DbSchema.version + CREATE TABLE/INDEX + counters
│   │   ├── mappers.dart            # Row ⇄ Entity (مكان واحد لكل تحويل)
│   │   └── seed.dart               # بيانات أولية: مالك، تصنيفات، إعدادات افتراضية
│   └── repositories/
│       ├── user_repository.dart    # login PIN، إنشاء، تغيير PIN/الدور/التفعيل
│       ├── product_repository.dart # بحث/باركود/CRUD/حذف ناعم/تعديل مخزون/Excel
│       ├── sale_repository.dart    # إنشاء بيع في transaction، إلغاء، مرتجع، معلّقة، ملخص وردية
│       ├── customer_repository.dart# أرصدة، كشف حساب، دفعات، سقف ائتمان
│       ├── supplier_repository.dart# موردون، مشتريات، دفعات، كشف حساب
│       ├── expense_shift_repository.dart # مصروفات + ورديات + تحميل فواتير فترة
│       ├── settings_repository.dart# StoreSettings (key/value) + كاش
│       ├── backup_service.dart     # JSON snapshot + استعادة + نسخة ملف DB
│       └── excel_service.dart      # تصدير/استيراد XLSX + مشاركة الملف
├── features/
│   ├── auth/login_screen.dart      # PIN لوحة أرقام، تأكيد، قفل بعد 5 محاولات
│   ├── home/home_shell.dart        # BottomNavigationBar: لوحة · بيع · منتجات · عملاء · المزيد
│   ├── dashboard/                  # KPIs + رسم أعمدة (fl_chart)
│   ├── pos/                        # pos_screen, cart_sheet, checkout_sheet,
│   │                               # scanner_screen, receipt_screen
│   ├── products/                   # products, product_form, stock_management,
│   │                               # barcode_preview, label_print_screen
│   ├── customers/                  # customers, customer_form_sheet,
│   │                               # customer_detail_screen, customer_picker_sheet
│   ├── suppliers/                  # suppliers_screen, purchases_screen
│   ├── returns/                    # returns_screen + return_sheet
│   ├── expenses/                   # expenses_screen
│   ├── shifts/                     # shifts_screen (فتح/إغلاق + تسوية كاش)
│   ├── printing/                   # thermal_printer_service, esc_pos_builder,
│   │                               # receipt_renderer, label_builder,
│   │                               # invoice_pdf_service, invoice_document,
│   │                               # whatsapp_service, printer_setup_screen
│   ├── reports/reports_screen.dart # تبويبات: مبيعات/أرباح/مخزون/عملاء + PDF/Excel
│   ├── settings/                   # settings_screen + users_screen
│   ├── backup/                     # backup_screen (+ backup_service في data)
│   └── more/                       # more_screen + sub/{sales_history, sale_detail,
│                                   # held_carts, low_stock, reports(export)}
test/
├── domain/                         # money, sale_calculator, credit, barcode, analytics
└── integration/                    # sale_flow على sqflite_common_ffi
```

---

## 3. قاعدة البيانات: `sqflite` + SQL يدوي

**قرار:** لا `drift` ولا `build_runner`. السبب: صفر codegen، بناء أسرع، وSQL مقروء للمراجعة
والتصحيح؛ والثمن (لا type-safety مولَّد) نُعوّضه بـ`mappers.dart` كمكان وحيد للتحويل Row ⇄ Entity.

- `DbSchema.version = 1`؛ الترقية المستقبلية تُضاف في `_onUpgrade` بـ`ALTER TABLE`.
- عند الفتح: `PRAGMA foreign_keys = ON` + `journal_mode=WAL` + `synchronous=NORMAL`.
- كل التواريخ `INTEGER` = `millisecondsSinceEpoch`، وكل المبالغ `INTEGER` = قروش.

| الجدول | الغرض | حقول جوهرية |
|---|---|---|
| `users` | مستخدمون وصلاحيات | id, name, role(owner/manager/cashier), pin_hash, pin_salt, is_active |
| `settings` | إعدادات المحل (key/value) | key, value |
| `categories` | تصنيفات | id, name, sort_order |
| `products` | المنتجات | id, name, name_norm, barcode(unique), internal_barcode(unique), category_id, cost_price, sale_price, stock_qty, unit, min_qty, is_weighted, expiry_date, image_path, is_active, deleted_at |
| `stock_movements` | سجل مخزون غير قابل للحذف | id, product_id, qty_delta, unit_cost, reason(sale/purchase/returnIn/adjustment/opening), ref_type, ref_id, created_at, user_id |
| `customers` | العملاء | id, name, phone, credit_limit, notes, balance_cache |
| `suppliers` | الموردون | id, name, phone, balance_cache |
| `sales` | الفواتير | id, number(unique), customer_id, user_id, user_name, shift_id, subtotal, items_discount, invoice_discount, discount_total, tax_amount, tax_rate, total, paid, change_amount, due, cost_total, payment_method, status(completed/held/void), is_return, original_sale_id, note, created_at |
| `sale_items` | بنود الفاتورة | id, sale_id, product_id, name_snapshot, qty, unit_price, **unit_cost (snapshot)**, line_discount, total |
| `payments` | دفعات | id, sale_id, customer_id, method, amount, created_at, user_id |
| `journal_entries` | دفتر أستاذ الأطراف (بديل credit_ledger) | id, party_type(customer/supplier), party_id, debit, credit, ref_type, ref_id, description, created_at, user_id |
| `purchases` / `purchase_items` | فواتير الشراء | … + تحديث المتوسط المرجّح للتكلفة |
| `expense_categories` / `expenses` | المصروفات | id, category_id, amount, note, created_at, user_id |
| `shifts` | الورديات | id, user_id, opened_at, closed_at, opening_cash, closing_count, expected_cash, difference, is_open, note |
| `held_carts` | فواتير معلّقة | id, label, customer_id, items_json, total, created_at |
| `audit_log` | تعديلات/إلغاءات | id, entity, entity_id, action, payload, user_id, created_at |
| `app_counters` | تسلسل الأرقام | key (invoice_serial/return_serial/purchase_serial), value |

> **ملاحظة تنفيذية:** المرتجعات ليست جدولًا مستقلًا؛ هي فاتورة `sales` بـ`status=completed`
> و`is_return = 1` مع `original_sale_id` يشير للفاتورة الأصلية، وبنودها بكميات موجبة مع `sale_id`
> الخاص بالمرتجع وقيد عكسي في `stock_movements(reason=returnIn)`. هذا يبسّط تقارير الفترة
> (مبيعات − مرتجعات) ويُبقي الـledger قابلاً للتتبع.

**الفهارس المنفَّذة فعليًا** (`schema.dart`): فريد على `products.barcode`/`internal_barcode`
(مع `WHERE … IS NOT NULL` للسماح بالقيم الفارغة)، `products.name_norm`, `products.category_id`,
`products(is_active, deleted_at)`, `sales(created_at|customer_id|status|shift_id|original_sale_id)`,
`sale_items(sale_id|product_id)`, `stock_movements(product_id, created_at)`, `payments(customer_id|sale_id|created_at)`,
`journal_entries(party_type, party_id, created_at)`, `expenses(created_at)`, `shifts(is_open)`, `customers(phone)`.

- البحث النصي: على `name_norm` (حروف صغيرة، بدون تشكيل) بـ`LIKE %q%` مع `LIMIT`، وتُرتَّب نتائج البادئة أولًا.
- لوحة التحكم/التقارير تُجمَّع بـ`SUM/COUNT` في SQL لا في Dart عند الإمكان، وتُحمَّل بنود الفواتير
  **داخل النطاق الزمني فقط** (`sale_items WHERE sale_id IN (…)`) للحفاظ على الأداء مع آلاف الفواتير.

---

## 4. الشاشات (Navigation)

```
Fatal DB error (إن فشل الفتح) → شاشة عربية للخطأ
Splash → PIN Login
   └─ Shell (BottomNav 5): لوحة التحكم · البيع · المنتجات · العملاء · المزيد
        ├─ لوحة التحكم: مبيعات/ربح/مخزون/آجل/نواقص + رسم أعمدة
        ├─ البيع: بحث/مسح → السلة → دفع (كاش/محفظة/فيزا/آجل/جزئي) → إيصال
        │     ├─ الماسح: مسح متواصل، فلاش، إدخال يدوي، إضافة منتج سريع، عدد المعلّقة
        │     ├─ اختيار العميل · تعليق/استرجاع · خصم صنف/فاتورة · ضريبة
        │     └─ بعد الدفع: طباعة حرارية · PDF · واتساب
        ├─ المنتجات: قائمة + بحث + مسح → تعديل · مخزون · باركود · ملصقات · Excel
        ├─ العملاء: قائمة + مديونيات + كشف حساب + دفعة + تذكير واتساب
        └─ المزيد: سجل المبيعات · المرتجعات · المخزون والنواقص · المشتريات · الموردون
                   · المصروفات · الورديات · التقارير · المعلّقة · الطابعة
                   · المستخدمون (للمالك/المدير) · الإعدادات · النسخ الاحتياطي
```

واجهة RTL، أزرار كبيرة، مسار البيع بعد المسح: مسح → السلة → «دفع» → «تأكيد» (≤3 ضغطات).

---

## 5. تدفّق البيع (Sale Transaction)

كل ما يلي داخل **transaction واحدة**:

1. توليد `invoice_number` من `app_counters` (`UPDATE … RETURNING`-style داخل نفس المعاملة) → لا تكرار أوفلاين.
2. لكل بند: `InventoryPolicy.canTake` (إلا إذا `allowNegativeStock=true`)،
   و**حفظ `unit_cost` snapshot** من التكلفة الحالية (لحساب ربح دقيق لاحقًا).
3. إنقاص `stock_qty` + `stock_movements(reason=sale, qty=-n)`.
4. آجل/جزئي: `journal_entries` (مدين على العميل) + تحديث `customers.balance_cache`.
5. `payments` للسداد الفوري.
6. `sales` / `sale_items` مع `cost_total` و`gross_profit`.
7. أي تعديل لاحق (مرتجع/إلغاء) = **قيد عكسي** + `audit_log` — لا حذف.

### المعادلات المرجعية (في `SaleCalculator`)

```
line_gross      = unit_price × qty
line_discount   = مبلغ أو نسبة (مقرّبة قرش)          → Discount.resolvedAmount
line_net        = line_gross − line_discount
invoice_sub     = Σ line_net
invoice_discount= مبلغ أو نسبة على الإجمالي بعد خصم البنود
taxable         = invoice_sub − invoice_discount
invoice_tax     = taxable × tax_rate                 (شامل/غير شامل حسب الإعداد)
total           = taxable + invoice_tax
due (آجل)       = total − paid
gross_profit    = Σ ((unit_price − unit_cost) × qty) − discount_total
net_profit      = gross_profit − expenses − returns
```

> **افتراضات موثّقة:** الضريبة تُحسب **بعد** الخصم؛ الوزن 3 منازل؛ العملة الافتراضية EGP؛
> البيع بالسالب مغلق افتراضيًا؛ اسم المنتج والتكلفة يُحفظان snapshot داخل الفاتورة؛
> فواتير `void` مستثناة، والمرتجعات تُحسب سالبة عند تاريخ المرتجع.

---

## 6. الطباعة (ESC/POS + العربية)

- النص العربي لا يُطبع كـcode page (مشاكل RTL) → **نرسم الإيصال كصورة أحادية اللون**
  بـ`PictureRecorder`/`TextPainter` (`receipt_renderer.dart`) ثم ESC/POS raster (`GS v 0`, `esc_pos_builder.dart`)
  بمقياس 1:1: 58mm = 384 dots، 80mm = 576 dots.
- البلوتوث عبر `flutter_blue_plus` **1.32.x** (`connect(timeout:, mtu: 512)`)، مع
  `reconnectSaved` يتصل بآخر طابعة عند فتح الشاشة، `printTest`, و`PrinterException` برسائل عربية + تلميح.
- الملصقات: `label_builder.dart` يولّد باركود Code128/QR كصورة **بشكل async** (`picture.toImage`)
  ثم يُرسم على الورق؛ ملصق EAN-13 داخلي (بادئة 200–299) للمنتج بدون باركود.
- PDF: `invoice_pdf_service.dart` يحمّل خط Tajawal من `assets/fonts/` (بدون شبكة)، و`PdfService`
  يبني تقارير المبيعات/المخزون/العملاء ثم `Printing.sharePdf`.

## 7. واتساب

- `wa.me/<رقم دولي>?text=…` عبر `url_launcher`؛ تطبيع الأرقام عبر `Validators.normalizePhone(phone, defaultCountry:)`
  (+20 افتراضيًا) و`isEgyptianMobile`.
- لإرسال PDF/صورة: `share_plus` بمشاركة الملف → اختيار واتساب من الـshare sheet.
- قوالب رسالة قابلة للتعديل في الإعدادات.

## 8. الأمان

- PIN: `PBKDF2-HMAC-SHA256` مع salt عشوائي في `crypto_box.dart` — لا يُخزَّن كنص أبدًا.
- حقول حساسة (هاتف/ملاحظات العميل) تُشفَّر عند التفعيل (`CryptoBox.encryptField/decryptField`).
- نسخ احتياطي JSON مع checksum + استعادة متحقّقة قبل الكتابة.
- عند الاستعادة تُعاد **تسلسل العدادات** (`resequenceCounters`) لتكون أكبر من أي رقم فاتورة موجود،
  و`app_counters` لا يُستعاد أبدًا — فلا تتكرر أرقام الفواتير حتى لو جاءت النسخة من جهاز آخر.
- الاستعادة من ملف خارجي (`استعادة من ملف…`) مدعومة لملفات JSON فقط؛ نسخة `.db` تُستبدل يدويًا
  مع إغلاق التطبيق (لأنها تتطلب إعادة فتح قاعدة البيانات).

## 9. الاختبارات

- `test/domain/money_test.dart` — `Money`/`Qty`، التقريب، تحليل الأرقام العربية.
- `test/domain/sale_calculator_test.dart` — الضريبة، الخصم (نسبة/مبلغ)، الآجل، الجزئي.
- `test/domain/analytics_test.dart` — الفترة، صافي الربح، السلسلة اليومية، أفضل المنتجات، المديونيات.
- `test/domain/utils_test.dart` — الباركود الداخلي، الهواتف، الصيغ، التحقق.
- `test/domain/roles_test.dart` — صلاحيات كل دور + سقف الخصم والحساب الناتج عنه.
- `test/integration/sale_flow_test.dart` — مسح → سلة → دفع → خصم مخزون → قيد آجل → ترقيم متسلسل،
  على `sqflite_common_ffi` (بدون محاكي).

## 10. الصلاحيات (Roles & Guards)

| القدرة | مالك | مدير | كاشير |
|---|---|---|---|
| رؤية الأرباح وأسعار الشراء (`canSeeProfits`) | ✅ | ✅ | ❌ |
| إلغاء فاتورة / عمل مرتجع (`canVoidSales`) | ✅ | ✅ | ❌ |
| تعديل منتج قائم (`canEditProducts`) | ✅ | ✅ | ❌ |
| إضافة منتج سريع من شاشة المسح | ✅ | ✅ | ✅ |
| إدارة المستخدمين (`canManageUsers`) | ✅ | ❌ | ❌ |
| سقف الخصم على الفاتورة/البند | بلا حد | 30% | 10% |

- السقف مُنفَّذ في `cart_sheet.dart` (`_discountCap/_allowedAmount`) ويظهر نصيًّا داخل نافذة الخصم،
  وأي مبلغ أعلى يُقصّ إلى السقف قبل `setInvoiceDiscount` / `setLineDiscount`.
- الحمايات موزّعة في: `product_form_screen` (تعديل)، `sale_detail_screen` + `return_sheet` + `returns_screen` (إلغاء/مرتجع)،
  `home_shell`/`more_screen` (إخفاء المستخدمين عن غير المالك)، و`users_screen` (منع تعطيل حسابك الحالي).
- اختباراتها في `test/domain/roles_test.dart`.

## 11. أيقونة التطبيق وشاشة الإقلاع

- الأيقونة مرسومة داخل المستودع (بدون أدوات خارجية): `mipmap-*/ic_launcher.png` (48→192px)،
  ونسخة تكيفية `mipmap-anydpi-v26/ic_launcher.xml` بخلفية `@color/ic_launcher_background` (= `#1E8E6E`)
  وطبقة أمامية `ic_launcher_foreground.png`، و`ic_launcher_round.png` للأجهزة الأقدم.
- شاشة الإقلاع: `drawable/launch_background.xml` أبيض + الشعار، و`drawable-night/` أسود + الشعار.
- لتغييرها لاحقًا: استبدل ملفات `mipmap-*` فقط؛ لا حاجة لتعديل أي كود Dart.

> **حدود معروفة:** التطبيق لم يُشغَّل على جهاز فعلي داخل بيئة التطوير (لا Flutter SDK هناك)؛
> أول خطوة عندك: `flutter pub get` ثم `flutter analyze` ثم `flutter test` ثم `flutter run`.
> لا مزامنة سحابية بالتصميم — النسخ الاحتياطي ملف/مشاركة فقط.
