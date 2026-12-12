/// فواتير الشراء: اختيار مورد + بنود (منتج/كمية/تكلفة) → تُحدّث المخزون ومتوسط التكلفة.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/money.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';
import 'suppliers_screen.dart';

class PurchasesScreen extends ConsumerStatefulWidget {
  const PurchasesScreen({super.key});

  @override
  ConsumerState<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchaseLineDraft {
  final Product product;
  Qty qty;
  Money unitCost;
  _PurchaseLineDraft(this.product, this.qty, this.unitCost);
}

class _PurchasesScreenState extends ConsumerState<PurchasesScreen> {
  final List<_PurchaseLineDraft> _lines = [];
  Supplier? _supplier;
  bool _saving = false;
  /// null = مدفوع بالكامل (السلوك الافتراضي)
  Money? _paidOverride;
  final _paidController = TextEditingController();

  Money get _paid => _paidOverride?.min(_total) ?? _total;

  @override
  void dispose() {
    _paidController.dispose();
    super.dispose();
  }

  Future<void> _editPaid() async {
    final currency = ref.read(currencyProvider);
    _paidController.text = (_paid.cents / 100).toStringAsFixed(2);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('المبلغ المدفوع للمورد'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('إجمالي الفاتورة: ${Formatters.moneyFromCents(_total.cents, currency: currency)}',
                style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            TextField(
              controller: _paidController,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: InputDecoration(
                labelText: 'المدفوع الآن',
                suffixText: Formatters.currencySymbols[currency],
                helperText: 'الباقي يُسجَّل دينًا على المورد',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              setState(() {
                _paidOverride = null;
                _paidController.text = (_total.cents / 100).toStringAsFixed(2);
              });
              Navigator.pop(ctx);
            },
            child: const Text('مدفوع بالكامل'),
          ),
          FilledButton(
            onPressed: () {
              setState(() => _paidOverride = Money.fromDecimal(double.tryParse(_paidController.text) ?? 0));
              Navigator.pop(ctx);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  Money get _total => Money(_lines.fold<int>(0, (s, l) => s + l.qty.timesUnitPrice(l.unitCost).cents));

  Future<void> _pickProduct() async {
    final product = await showModalBottomSheet<Product>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _ProductPicker(),
    );
    if (product == null) return;
    setState(() {
      final existing = _lines.where((l) => l.product.id == product.id).firstOrNull;
      if (existing != null) {
        existing.qty = existing.qty + const Qty(1000);
      } else {
        _lines.add(_PurchaseLineDraft(product, const Qty(1000), product.costPrice));
      }
    });
  }

  Future<void> _pickSupplier() async {
    final suppliers = await ref.read(supplierRepoProvider).list();
    if (!mounted) return;
    if (suppliers.isEmpty) {
      showSnack(context, 'أضف موردًا أولًا من شاشة الموردين', error: true);
      await Navigator.push(context, MaterialPageRoute(builder: (_) => const SuppliersScreen()));
      return;
    }
    final picked = await showModalBottomSheet<Supplier>(
      context: context,
      builder: (ctx) => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('اختر المورد', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          ),
          ...suppliers.map((s) => ListTile(
                onTap: () => Navigator.pop(ctx, s),
                leading: const Icon(Icons.local_shipping_rounded),
                title: Text(s.name),
                subtitle: Text(s.phone ?? ''),
              )),
        ],
      ),
    );
    if (picked != null) setState(() => _supplier = picked);
  }

  Future<void> _save() async {
    if (_supplier == null) {
      showSnack(context, 'اختر المورد أولًا', error: true);
      return;
    }
    if (_lines.isEmpty) {
      showSnack(context, 'أضف بندًا واحدًا على الأقل', error: true);
      return;
    }
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    setState(() => _saving = true);
    try {
      final purchase = await ref.read(supplierRepoProvider).createPurchase(
            supplierId: _supplier!.id,
            lines: _lines.map((l) => (productId: l.product.id, qty: l.qty, unitCost: l.unitCost)).toList(),
            paid: _paid,
            user: user,
          );
      ref.invalidate(productListProvider);
      ref.invalidate(suppliersProvider);
      ref.invalidate(dashboardProvider);
      if (mounted) {
        showSnack(context, 'تم تسجيل فاتورة شراء ${purchase.number} بمبلغ ${Formatters.moneyFromCents(purchase.total.cents)}', success: true);
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر الحفظ: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(title: const Text('فاتورة شراء جديدة')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 100),
        children: [
          // المورد
          Material(
            color: isDark ? AppColors.darkSurface : Colors.white,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _pickSupplier,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Icon(Icons.local_shipping_outlined, color: AppColors.info),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(_supplier?.name ?? 'اختر المورد',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: _supplier == null ? FontWeight.w400 : FontWeight.w700,
                          )),
                    ),
                    const Icon(Icons.chevron_left_rounded, size: 18),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // البنود
          ..._lines.asMap().entries.map((e) {
            final i = e.key;
            final line = e.value;
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface : Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(line.product.name,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close_rounded, size: 17, color: AppColors.danger),
                        onPressed: () => setState(() => _lines.removeAt(i)),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _NumField(
                          label: 'الكمية',
                          initial: line.qty.asDouble.toString(),
                          suffix: line.product.unit.arabic,
                          onChanged: (v) => setState(() => line.qty = Qty.fromDecimal(v)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _NumField(
                          label: 'تكلفة الوحدة',
                          initial: (line.unitCost.cents / 100).toStringAsFixed(2),
                          suffix: Formatters.currencySymbols[currency] ?? currency,
                          onChanged: (v) => setState(() => line.unitCost = Money.fromDecimal(v)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        'الإجمالي: ${Formatters.moneyFromCents(line.qty.timesUnitPrice(line.unitCost).cents, currency: currency)}',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
          OutlinedButton.icon(
            onPressed: _pickProduct,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('إضافة منتج'),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    const Text('إجمالي الفاتورة', style: TextStyle(fontWeight: FontWeight.w700)),
                    const Spacer(),
                    Text(Formatters.moneyFromCents(_total.cents, currency: currency),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: AppColors.primary)),
                  ],
                ),
                const Divider(height: 18),
                Row(
                  children: [
                    const Text('المدفوع الآن', style: TextStyle(fontSize: 12.5)),
                    const Spacer(),
                    Text(Formatters.moneyFromCents(_paid.cents, currency: currency),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.success)),
                    const SizedBox(width: 6),
                    TextButton.icon(
                      onPressed: _editPaid,
                      icon: const Icon(Icons.edit_outlined, size: 15),
                      label: const Text('تعديل', style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
                if ((_total - _paid).isPositive)
                  Row(
                    children: [
                      const Text('المتبقي (دين للمورد)', style: TextStyle(fontSize: 12.5)),
                      const Spacer(),
                      Text(
                        Formatters.moneyFromCents((_total - _paid).cents, currency: currency),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.danger),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'ملاحظة: تحديث المخزون فوري، وسعر التكلفة يُحدَّث بمتوسط مرجّح، والباقي غير المدفوع يُسجَّل دينًا على المورد.',
            style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600, height: 1.5),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            height: 54,
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.check_rounded),
              label: const Text('حفظ فاتورة الشراء'),
            ),
          ),
        ),
      ),
    );
  }
}

class _NumField extends StatefulWidget {
  final String label;
  final String initial;
  final String suffix;
  final ValueChanged<double> onChanged;
  const _NumField({required this.label, required this.initial, required this.suffix, required this.onChanged});

  @override
  State<_NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<_NumField> {
  late final _c = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        decoration: InputDecoration(labelText: widget.label, suffixText: widget.suffix, contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12)),
        onChanged: (v) => widget.onChanged(double.tryParse(v) ?? 0),
      );
}

class _ProductPicker extends ConsumerStatefulWidget {
  const _ProductPicker();
  @override
  ConsumerState<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends ConsumerState<_ProductPicker> {
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final async = ref.watch(productListProvider);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      builder: (ctx, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _search,
              onChanged: (v) => ref.read(productSearchProvider.notifier).state = v,
              decoration: const InputDecoration(
                hintText: 'ابحث عن منتج…',
                prefixIcon: Icon(Icons.search_rounded),
                contentPadding: EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          Expanded(
            child: async.when(
              loading: () => const LoadingView(),
              error: (e, _) => ErrorState(error: e),
              data: (products) => ListView.builder(
                controller: scroll,
                itemCount: products.length,
                itemBuilder: (ctx, i) {
                  final p = products[i];
                  return ListTile(
                    dense: true,
                    onTap: () => Navigator.pop(ctx, p),
                    title: Text(p.name, style: const TextStyle(fontSize: 13)),
                    subtitle: Text('آخر تكلفة: ${Formatters.moneyFromCents(p.costPrice.cents, currency: currency)}',
                        style: const TextStyle(fontSize: 10.5)),
                    trailing: Text('مخزون ${Formatters.qty(p.stockQty.milli)}',
                        style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
