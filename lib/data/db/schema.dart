/// مخطط قاعدة البيانات (SQLite) — نسخة 1.
///
/// قرارات تصميمية:
/// - كل المبالغ بـINTEGER (قروش) وكل الكميات بـINTEGER (milli-units).
/// - لا حذف للحركات المالية: تُستخدم قيود عكسية + سجل تدقيق.
/// - snapshot للاسم وسعر التكلفة داخل بنود الفاتورة لتبقى الأرباح التاريخية صحيحة.
/// - فهارس صريحة لدعم 50,000 منتج وبحث سريع.
library;

class DbSchema {
  static const int version = 1;

  static const List<String> createStatements = [
    // ------------------------------------------------------------------ users
    '''
    CREATE TABLE users (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      role TEXT NOT NULL DEFAULT 'cashier',
      pin_hash TEXT NOT NULL,
      is_active INTEGER NOT NULL DEFAULT 1,
      created_at INTEGER NOT NULL
    )''',

    // --------------------------------------------------------------- settings
    '''
    CREATE TABLE settings (
      key TEXT PRIMARY KEY,
      value TEXT
    )''',

    // ------------------------------------------------------------- categories
    '''
    CREATE TABLE categories (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      sort_order INTEGER NOT NULL DEFAULT 0
    )''',

    // --------------------------------------------------------------- products
    '''
    CREATE TABLE products (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      name_norm TEXT NOT NULL,
      barcode TEXT,
      internal_barcode TEXT,
      category_id INTEGER REFERENCES categories(id) ON DELETE SET NULL,
      cost_price INTEGER NOT NULL DEFAULT 0,
      sale_price INTEGER NOT NULL DEFAULT 0,
      stock_qty INTEGER NOT NULL DEFAULT 0,
      unit TEXT NOT NULL DEFAULT 'piece',
      min_qty INTEGER NOT NULL DEFAULT 0,
      expiry_date INTEGER,
      image_path TEXT,
      is_active INTEGER NOT NULL DEFAULT 1,
      allow_sell_without_stock INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL,
      deleted_at INTEGER
    )''',
    'CREATE UNIQUE INDEX idx_products_barcode ON products(barcode) WHERE barcode IS NOT NULL',
    'CREATE UNIQUE INDEX idx_products_internal ON products(internal_barcode) WHERE internal_barcode IS NOT NULL',
    'CREATE INDEX idx_products_name_norm ON products(name_norm)',
    'CREATE INDEX idx_products_category ON products(category_id)',
    'CREATE INDEX idx_products_active ON products(is_active, deleted_at)',

    // --------------------------------------------------------- stock movements
    '''
    CREATE TABLE stock_movements (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      product_id INTEGER NOT NULL REFERENCES products(id),
      qty_delta INTEGER NOT NULL,
      unit_cost INTEGER NOT NULL DEFAULT 0,
      reason TEXT NOT NULL,
      ref_type TEXT,
      ref_id INTEGER,
      note TEXT,
      created_at INTEGER NOT NULL,
      user_id INTEGER NOT NULL DEFAULT 0
    )''',
    'CREATE INDEX idx_movements_product ON stock_movements(product_id, created_at)',
    'CREATE INDEX idx_movements_created ON stock_movements(created_at)',

    // -------------------------------------------------------------- customers
    '''
    CREATE TABLE customers (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      phone TEXT,
      credit_limit INTEGER NOT NULL DEFAULT 0,
      balance_cache INTEGER NOT NULL DEFAULT 0,
      notes TEXT,
      created_at INTEGER NOT NULL,
      deleted_at INTEGER
    )''',
    'CREATE INDEX idx_customers_phone ON customers(phone)',

    // -------------------------------------------------------------- suppliers
    '''
    CREATE TABLE suppliers (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      phone TEXT,
      balance_cache INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL,
      deleted_at INTEGER
    )''',

    // ------------------------------------------------------------------ sales
    '''
    CREATE TABLE sales (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      number TEXT NOT NULL UNIQUE,
      customer_id INTEGER REFERENCES customers(id),
      user_id INTEGER NOT NULL,
      user_name TEXT NOT NULL,
      shift_id INTEGER REFERENCES shifts(id),
      subtotal INTEGER NOT NULL DEFAULT 0,
      items_discount INTEGER NOT NULL DEFAULT 0,
      invoice_discount INTEGER NOT NULL DEFAULT 0,
      discount_total INTEGER NOT NULL DEFAULT 0,
      tax_amount INTEGER NOT NULL DEFAULT 0,
      tax_rate REAL NOT NULL DEFAULT 0,
      total INTEGER NOT NULL DEFAULT 0,
      paid INTEGER NOT NULL DEFAULT 0,
      change_amount INTEGER NOT NULL DEFAULT 0,
      due INTEGER NOT NULL DEFAULT 0,
      cost_total INTEGER NOT NULL DEFAULT 0,
      payment_method TEXT NOT NULL DEFAULT 'cash',
      status TEXT NOT NULL DEFAULT 'completed',
      is_return INTEGER NOT NULL DEFAULT 0,
      original_sale_id INTEGER,
      note TEXT,
      created_at INTEGER NOT NULL
    )''',
    'CREATE INDEX idx_sales_created ON sales(created_at)',
    'CREATE INDEX idx_sales_customer ON sales(customer_id)',
    'CREATE INDEX idx_sales_status ON sales(status)',
    'CREATE INDEX idx_sales_shift ON sales(shift_id)',
    'CREATE INDEX idx_sales_original ON sales(original_sale_id)',

    // ------------------------------------------------------------- sale items
    '''
    CREATE TABLE sale_items (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sale_id INTEGER NOT NULL REFERENCES sales(id) ON DELETE CASCADE,
      product_id INTEGER NOT NULL,
      product_name TEXT NOT NULL,
      unit_name TEXT NOT NULL DEFAULT 'قطعة',
      qty INTEGER NOT NULL,
      unit_price INTEGER NOT NULL,
      unit_cost INTEGER NOT NULL DEFAULT 0,
      discount_type TEXT NOT NULL DEFAULT 'amount',
      discount_value INTEGER NOT NULL DEFAULT 0,
      discount_amount INTEGER NOT NULL DEFAULT 0,
      total INTEGER NOT NULL
    )''',
    'CREATE INDEX idx_sale_items_sale ON sale_items(sale_id)',
    'CREATE INDEX idx_sale_items_product ON sale_items(product_id)',

    // ---------------------------------------------------------- payments/ledger
    '''
    CREATE TABLE payments (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sale_id INTEGER REFERENCES sales(id),
      customer_id INTEGER REFERENCES customers(id),
      supplier_id INTEGER REFERENCES suppliers(id),
      method TEXT NOT NULL DEFAULT 'cash',
      amount INTEGER NOT NULL,
      note TEXT,
      created_at INTEGER NOT NULL,
      user_id INTEGER NOT NULL DEFAULT 0
    )''',
    'CREATE INDEX idx_payments_customer ON payments(customer_id)',
    'CREATE INDEX idx_payments_sale ON payments(sale_id)',
    'CREATE INDEX idx_payments_created ON payments(created_at)',

    '''
    CREATE TABLE journal_entries (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      party_type TEXT NOT NULL,
      party_id INTEGER NOT NULL,
      debit INTEGER NOT NULL DEFAULT 0,
      credit INTEGER NOT NULL DEFAULT 0,
      ref_type TEXT NOT NULL,
      ref_id INTEGER,
      description TEXT NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL,
      user_id INTEGER NOT NULL DEFAULT 0
    )''',
    'CREATE INDEX idx_journal_party ON journal_entries(party_type, party_id, created_at)',

    // -------------------------------------------------------------- purchases
    '''
    CREATE TABLE purchases (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      number TEXT NOT NULL UNIQUE,
      supplier_id INTEGER NOT NULL REFERENCES suppliers(id),
      total INTEGER NOT NULL DEFAULT 0,
      paid INTEGER NOT NULL DEFAULT 0,
      due INTEGER NOT NULL DEFAULT 0,
      note TEXT,
      created_at INTEGER NOT NULL,
      user_id INTEGER NOT NULL DEFAULT 0
    )''',
    '''
    CREATE TABLE purchase_items (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      purchase_id INTEGER NOT NULL REFERENCES purchases(id) ON DELETE CASCADE,
      product_id INTEGER NOT NULL,
      product_name TEXT NOT NULL,
      qty INTEGER NOT NULL,
      unit_cost INTEGER NOT NULL,
      total INTEGER NOT NULL
    )''',
    'CREATE INDEX idx_purchase_items_purchase ON purchase_items(purchase_id)',

    // ---------------------------------------------------------------- expenses
    '''
    CREATE TABLE expense_categories (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL
    )''',
    '''
    CREATE TABLE expenses (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      category_id INTEGER NOT NULL REFERENCES expense_categories(id),
      amount INTEGER NOT NULL,
      note TEXT,
      created_at INTEGER NOT NULL,
      user_id INTEGER NOT NULL DEFAULT 0
    )''',
    'CREATE INDEX idx_expenses_created ON expenses(created_at)',

    // ------------------------------------------------------------------ shifts
    '''
    CREATE TABLE shifts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id INTEGER NOT NULL,
      user_name TEXT NOT NULL,
      opened_at INTEGER NOT NULL,
      closed_at INTEGER,
      opening_cash INTEGER NOT NULL DEFAULT 0,
      closing_count INTEGER,
      expected_cash INTEGER,
      difference INTEGER,
      note TEXT,
      is_open INTEGER NOT NULL DEFAULT 1
    )''',
    'CREATE INDEX idx_shifts_open ON shifts(is_open)',

    // -------------------------------------------------------------- audit log
    '''
    CREATE TABLE audit_log (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      entity TEXT NOT NULL,
      entity_id INTEGER,
      action TEXT NOT NULL,
      payload TEXT,
      user_id INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL
    )''',

    // ------------------------------------------------------------- counters
    '''
    CREATE TABLE app_counters (
      key TEXT PRIMARY KEY,
      value INTEGER NOT NULL DEFAULT 0
    )''',

    // -------------------------------------------------------------- held carts
    '''
    CREATE TABLE held_carts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      label TEXT,
      customer_id INTEGER,
      items_json TEXT NOT NULL,
      total INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL
    )''',
  ];

  /// جداول التصدير في النسخ الاحتياطي (بعد جداول الآباء).
  static const List<String> backupTables = [
    'users',
    'settings',
    'categories',
    'products',
    'customers',
    'suppliers',
    'sales',
    'sale_items',
    'payments',
    'journal_entries',
    'purchases',
    'purchase_items',
    'expense_categories',
    'expenses',
    'shifts',
    'stock_movements',
    'audit_log',
    'held_carts',
    // app_counters لا يُستعاد: الترقيم التسلسلي يجب ألا يتراجع أبدًا (يمنع تكرار أرقام الفواتير)
  ];

  /// جداول تُفرَّغ عند الاستعادة (الأبناء أولًا).
  static const List<String> restoreTruncateOrder = [
    'sale_items', 'sales', 'payments', 'purchase_items', 'purchases',
    'stock_movements', 'journal_entries', 'expenses', 'held_carts', 'audit_log',
    'products', 'customers', 'suppliers', 'categories', 'expense_categories', 'shifts',
  ];

  /// جداول لا تُحذف ولا تُستعاد من النسخة (حماية سلسلة الأرقام والعدادات).
  static const List<String> neverRestore = ['app_counters'];

  /// مفاتيح الـcounters المستخدمة.
  static const String counterInvoice = 'invoice_serial';
  static const String counterReturn = 'return_serial';
  static const String counterPurchase = 'purchase_serial';
}
