/// إضافة/تعديل منتج: بيانات كاملة + باركود + توليد داخلي + مخزون افتتاحي + طباعة ملصق.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/barcode_utils.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/money.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';
import 'barcode_preview.dart';
import 'label_print_screen.dart';

class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({super.key, this.productId, this.initialBarcode});
  final int? productId;
  final String? initialBarcode;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _barcode = TextEditingController();
  final _cost = TextEditingController();
  final _sale = TextEditingController();
  final _stock = TextEditingController(text: '0');
  final _minQty = TextEditingController(text: '5');
  final _expiry = TextEditingController();

  int? _categoryId;
  ProductUnit _unit = ProductUnit.piece;
  bool _allowNoStock = false;
  bool _isActive = true;
  bool _loading = false;
  bool _saving = false;
  Product? _existing;
  DateTime? _expiryDate;

  bool get isEdit => widget.productId != null;

  @override
  void initState() {
    super.initState();
    _barcode.text = widget.initialBarcode ?? '';
    if (isEdit) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final p = await ref.read(productRepoProvider).byId(widget.productId!);
    if (p == null) {
      setState(() => _loading = false);
      return;
    }
    _existing = p;
    _name.text = p.name;
    _barcode.text = p.barcode ?? '';
    _cost.text = (p.costPrice.cents / 100).toStringAsFixed(2);
    _sale.text = (p.salePrice.cents / 100).toStringAsFixed(2);
    _stock.text = p.stockQty.asDouble.toString();
    _minQty.text = p.minQty.asDouble.toString();
    _categoryId = p.categoryId;
    _unit = p.unit;
    _allowNoStock = p.allowSellWithoutStock;
    _isActive = p.isActive;
    _expiryDate = p.expiryDate;
    if (p.expiryDate != null) _expiry.text = Formatters.date(p.expiryDate!);
    setState(() => _loading = false);
  }

  @override
  void dispose() {
    for (final c in [_name, _barcode, _cost, _sale, _stock, _minQty, _expiry]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final user = ref.read(currentUserProvider);
    // صلاحية التعديل: المالك/المدير فقط. الكاشير يضيف منتجًا جديدًا سريعًا من شاشة المسح.
    if (isEdit && !(user?.role.canEditProducts ?? false)) {
      showSnack(context, 'لا تملك صلاحية تعديل المنتجات — تواصل مع المالك أو المدير.', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final repo = ref.read(productRepoProvider);
      final product = Product(
        id: widget.productId ?? 0,
        name: _name.text.trim(),
        barcode: _barcode.text.trim().isEmpty ? null : _barcode.text.trim(),
        internalBarcode: _existing?.internalBarcode,
        categoryId: _categoryId,
        costPrice: Money.parse(_cost.text.isEmpty ? '0' : _cost.text),
        salePrice: Money.parse(_sale.text.isEmpty ? '0' : _sale.text),
        stockQty: Qty.fromDecimal(double.tryParse(_stock.text) ?? 0),
        unit: _unit,
        minQty: Qty.fromDecimal(double.tryParse(_minQty.text) ?? 0),
        expiryDate: _expiryDate,
        imagePath: _existing?.imagePath,
        isActive: _isActive,
        allowSellWithoutStock: _allowNoStock,
      );

      if (isEdit) {
        // لو تغيّر المخزون يدويًا يُسجَّل كحركة تسوية
        if (_existing != null && product.stockQty.milli != _existing!.stockQty.milli) {
          final delta = product.stockQty - _existing!.stockQty;
          await repo.adjustStock(
            productId: widget.productId!,
            delta: delta,
            userId: user?.id ?? 0,
            note: 'تعديل يدوي من شاشة المنتج',
          );
        }
        await repo.update(product);
      } else {
        final id = await repo.create(product);
        final created = await repo.byId(id);
        ref.invalidate(productListProvider);
        ref.invalidate(dashboardProvider);
        if (mounted) {
          Navigator.pop(context, created);
          return;
        }
      }
      ref.invalidate(productListProvider);
      ref.invalidate(productByIdProvider(widget.productId ?? 0));
      ref.invalidate(dashboardProvider);
      if (mounted) {
        showSnack(context, isEdit ? 'تم حفظ التعديلات' : 'تمت إضافة المنتج', success: true);
        Navigator.pop(context, product);
      }
    } catch (e) {
      if (mounted) {
        final msg = e.toString().contains('UNIQUE')
            ? 'هذا الباركود مستخدم لمنتج آخر — جرّب باركودًا مختلفًا.'
            : 'تعذّر الحفظ: $e';
        showSnack(context, msg, error: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickExpiry() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiryDate ?? DateTime.now().add(const Duration(days: 180)),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        _expiryDate = picked;
        _expiry.text = Formatters.date(picked);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(storeSettingsProvider).valueOrNull;
    final currency = settings?.currency ?? 'EGP';
    final categories = ref.watch(categoriesProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? 'تعديل منتج' : 'منتج جديد'),
        actions: [
          if (isEdit)
            IconButton(
              tooltip: 'طباعة ملصق',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => LabelPrintScreen(initialProductId: widget.productId)),
              ),
              icon: const Icon(Icons.qr_code_2_rounded),
            ),
          if (isEdit)
            IconButton(
              tooltip: 'حذف',
              onPressed: () async {
                final ok = await confirmDialog(context,
                    title: 'حذف المنتج',
                    message: 'سيُخفى المنتج من القوائم (تبقى الفواتير السابقة سليمة). هل تريد المتابعة؟',
                    danger: true,
                    confirmLabel: 'حذف');
                if (ok) {
                  await ref.read(productRepoProvider).softDelete(widget.productId!);
                  ref.invalidate(productListProvider);
                  if (context.mounted) Navigator.pop(context);
                }
              },
              icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
            ),
        ],
      ),
      body: _loading
          ? const LoadingView()
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                children: [
                  TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'اسم المنتج *', prefixIcon: Icon(Icons.label_outline_rounded)),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'اسم المنتج مطلوب' : null,
                  ),
                  const SizedBox(height: 12),

                  // الباركود
                  TextFormField(
                    controller: _barcode,
                    keyboardType: TextInputType.text,
                    decoration: InputDecoration(
                      labelText: 'الباركود (اتركه فارغًا لتوليد باركود داخلي)',
                      prefixIcon: const Icon(Icons.qr_code_rounded),
                      suffixIcon: _barcode.text.isEmpty
                          ? IconButton(
                              tooltip: 'توليد باركود داخلي',
                              icon: const Icon(Icons.auto_awesome_rounded, size: 19),
                              onPressed: () {
                                final code = BarcodeUtils.suggestInternalBarcode();
                                setState(() => _barcode.text = code);
                              },
                            )
                          : IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () => setState(() => _barcode.clear()),
                            ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  if (_barcode.text.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    BarcodePreview(code: _barcode.text),
                  ],
                  const SizedBox(height: 12),

                  // التصنيف
                  categories.when(
                    loading: () => const LinearProgressIndicator(minHeight: 2),
                    error: (_, __) => const SizedBox(),
                    data: (cats) => DropdownButtonFormField<int?>(
                      value: _categoryId,
                      decoration: const InputDecoration(labelText: 'التصنيف', prefixIcon: Icon(Icons.category_outlined)),
                      items: [
                        const DropdownMenuItem<int?>(value: null, child: Text('بدون تصنيف')),
                        ...cats.map((c) => DropdownMenuItem<int?>(value: c.id, child: Text(c.name))),
                      ],
                      onChanged: (v) => setState(() => _categoryId = v),
                    ),
                  ),
                  const SizedBox(height: 12),

                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _cost,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                          decoration: InputDecoration(
                            labelText: 'سعر الشراء',
                            suffixText: Formatters.currencySymbols[currency],
                            prefixIcon: const Icon(Icons.shopping_cart_outlined),
                          ),
                          validator: (v) => _validateMoney(v),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _sale,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                          decoration: InputDecoration(
                            labelText: 'سعر البيع *',
                            suffixText: Formatters.currencySymbols[currency],
                            prefixIcon: const Icon(Icons.sell_outlined),
                          ),
                          validator: (v) {
                            final err = _validateMoney(v);
                            if (err != null) return err;
                            if ((double.tryParse(v!) ?? 0) <= 0) return 'سعر البيع يجب أن يكون أكبر من صفر';
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // هامش الربح المحسوب
                  if (double.tryParse(_cost.text) != null && double.tryParse(_sale.text) != null)
                    _ProfitHint(
                      cost: Money.fromDecimal(double.tryParse(_cost.text) ?? 0),
                      sale: Money.fromDecimal(double.tryParse(_sale.text) ?? 0),
                      currency: currency,
                    ),
                  const SizedBox(height: 12),

                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _stock,
                          enabled: !isEdit || true,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                          decoration: InputDecoration(
                            labelText: isEdit ? 'المخزون الحالي' : 'المخزون الافتتاحي',
                            prefixIcon: const Icon(Icons.inventory_outlined),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _minQty,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                          decoration: const InputDecoration(
                            labelText: 'حد التنبيه',
                            prefixIcon: Icon(Icons.notification_add_outlined),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  DropdownButtonFormField<ProductUnit>(
                    value: _unit,
                    decoration: const InputDecoration(labelText: 'الوحدة', prefixIcon: Icon(Icons.straighten_rounded)),
                    items: ProductUnit.values
                        .map((u) => DropdownMenuItem(value: u, child: Text(u.arabic)))
                        .toList(),
                    onChanged: (v) => setState(() => _unit = v ?? ProductUnit.piece),
                  ),
                  const SizedBox(height: 12),

                  TextFormField(
                    controller: _expiry,
                    readOnly: true,
                    onTap: _pickExpiry,
                    decoration: InputDecoration(
                      labelText: 'تاريخ الصلاحية (اختياري)',
                      prefixIcon: const Icon(Icons.event_outlined),
                      suffixIcon: _expiry.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () => setState(() {
                                _expiry.clear();
                                _expiryDate = null;
                              }),
                            ),
                    ),
                  ),
                  const SizedBox(height: 8),

                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('السماح بالبيع بدون مخزون', style: TextStyle(fontSize: 13)),
                    subtitle: const Text('استثناء صريح لهذا المنتج فقط', style: TextStyle(fontSize: 11)),
                    value: _allowNoStock,
                    onChanged: (v) => setState(() => _allowNoStock = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('منتج نشط', style: TextStyle(fontSize: 13)),
                    subtitle: const Text('يظهر في شاشة البيع والبحث', style: TextStyle(fontSize: 11)),
                    value: _isActive,
                    onChanged: (v) => setState(() => _isActive = v),
                  ),

                  if (isEdit && _existing != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.darkElevated : const Color(0xFFF0F4F2),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          _InfoLine('الباركود الداخلي', _existing!.internalBarcode ?? '—'),
                          _InfoLine('قيمة المخزون (تكلفة)', Formatters.moneyFromCents(_existing!.stockValueAtCost.cents, currency: currency)),
                          _InfoLine('قيمة المخزون (بيع)', Formatters.moneyFromCents(_existing!.stockValueAtSale.cents, currency: currency)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => LabelPrintScreen(initialProductId: widget.productId)),
                      ),
                      icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                      label: const Text('طباعة ملصق باركود'),
                    ),
                  ],
                ],
              ),
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: SizedBox(
            height: 54,
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.check_rounded),
              label: Text(isEdit ? 'حفظ التعديلات' : 'إضافة المنتج'),
            ),
          ),
        ),
      ),
    );
  }

  String? _validateMoney(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    final d = double.tryParse(v);
    if (d == null) return 'رقم غير صالح';
    if (d < 0) return 'لا يمكن أن يكون سالبًا';
    return null;
  }
}

class _ProfitHint extends StatelessWidget {
  final Money cost;
  final Money sale;
  final String currency;
  const _ProfitHint({required this.cost, required this.sale, required this.currency});

  @override
  Widget build(BuildContext context) {
    final profit = sale - cost;
    final pct = cost.cents == 0 ? 0.0 : (profit.cents / cost.cents) * 100;
    final positive = profit.cents >= 0;
    return Row(
      children: [
        Icon(positive ? Icons.trending_up_rounded : Icons.trending_down_rounded,
            size: 15, color: positive ? AppColors.success : AppColors.danger),
        const SizedBox(width: 5),
        Text(
          'ربح الوحدة: ${Formatters.moneyFromCents(profit.cents, currency: currency)} '
          '(${pct.toStringAsFixed(1)}%)',
          style: TextStyle(fontSize: 11.5, color: positive ? AppColors.success : AppColors.danger),
        ),
      ],
    );
  }
}

class _InfoLine extends StatelessWidget {
  final String label;
  final String value;
  const _InfoLine(this.label, this.value);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Text(label, style: const TextStyle(fontSize: 12)),
            const Spacer(),
            Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ],
        ),
      );
}
