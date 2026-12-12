/// إدارة المخزون: مسح/بحث للجرد، استلام مخزون، تسوية، تنبيهات النواقص، تصدير Excel.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/money.dart';
import '../../core/widgets.dart';
import '../../data/repositories/excel_service.dart';
import '../../domain/entities/models.dart';
import '../../domain/usecases/inventory_policy.dart';
import '../pos/scanner_screen.dart';

class StockManagementScreen extends ConsumerStatefulWidget {
  const StockManagementScreen({super.key});

  @override
  ConsumerState<StockManagementScreen> createState() => _StockManagementScreenState();
}

class _StockManagementScreenState extends ConsumerState<StockManagementScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final _search = TextEditingController();

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(productListProvider);
    final low = ref.watch(lowStockProductsProvider);
    final currency = ref.watch(currencyProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('المخزون والجرد'),
        actions: [
          IconButton(
            tooltip: 'مسح باركود',
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ScannerScreen(
                    forStock: true,
                    onScanned: (p) async {
                      if (mounted) _showStockActions(context, p);
                    },
                  ),
                ),
              );
            },
            icon: const Icon(Icons.qr_code_scanner_rounded),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'export') {
                final rows = await ref.read(productRepoProvider).exportRows();
                final bytes = ExcelService.buildWorkbook(sheetName: 'inventory', rows: rows);
                await ExcelService.saveAndShare(bytes, 'cashiery_inventory.xlsx');
              } else if (v == 'import') {
                await _import(context);
              } else if (v == 'template') {
                final bytes = ExcelService.productTemplate();
                await ExcelService.saveAndShare(bytes, 'cashiery_template.xlsx');
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'import', child: Text('استيراد منتجات من Excel')),
              PopupMenuItem(value: 'export', child: Text('تصدير المخزون إلى Excel')),
              PopupMenuItem(value: 'template', child: Text('تنزيل قالب Excel')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'كل المنتجات'),
            Tab(text: 'النواقص'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  controller: _search,
                  onChanged: (v) => ref.read(productSearchProvider.notifier).state = v,
                  decoration: const InputDecoration(
                    hintText: 'ابحث عن منتج لجرد الكمية…',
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
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    itemCount: products.length,
                    itemBuilder: (ctx, i) {
                      final p = products[i];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          onTap: () => _showStockActions(context, p),
                          title: Text(p.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            '${p.effectiveBarcode ?? '—'} · ${p.unit.arabic}',
                            style: const TextStyle(fontSize: 10.5),
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                Formatters.qty(p.stockQty.milli),
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: p.isOutOfStock
                                      ? AppColors.danger
                                      : p.isLowStock
                                          ? AppColors.warning
                                          : null,
                                ),
                              ),
                              Text('قيمة: ${Formatters.moneyFromCents(p.stockValueAtCost.cents, currency: currency)}',
                                  style: const TextStyle(fontSize: 9.5, color: Colors.grey)),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
          low.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorState(error: e),
            data: (products) => products.isEmpty
                ? const EmptyState(
                    icon: Icons.check_circle_outline_rounded,
                    title: 'لا توجد نواقص',
                    subtitle: 'كل المنتجات فوق حد التنبيه.',
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: products.length,
                    itemBuilder: (ctx, i) {
                      final p = products[i];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          onTap: () => _showStockActions(context, p),
                          leading: CircleAvatar(
                            radius: 17,
                            backgroundColor: (p.isOutOfStock ? AppColors.danger : AppColors.warning).withOpacity(0.14),
                            child: Icon(p.isOutOfStock ? Icons.remove_shopping_cart_rounded : Icons.inventory_2_outlined,
                                size: 17, color: p.isOutOfStock ? AppColors.danger : AppColors.warning),
                          ),
                          title: Text(p.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            'المتاح ${Formatters.qty(p.stockQty.milli)} · الحد ${Formatters.qty(p.minQty.milli)}',
                            style: const TextStyle(fontSize: 10.5),
                          ),
                          trailing: FilledButton.tonal(
                            style: FilledButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 10)),
                            onPressed: () => _receiveStock(context, p),
                            child: const Text('استلام', style: TextStyle(fontSize: 11.5)),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _showStockActions(BuildContext context, Product product) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(product.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 4),
              Text('المخزون الحالي: ${Formatters.qty(product.stockQty.milli)} ${product.unit.arabic}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
              Text('الحالة: ${InventoryPolicy.stockLabel(product)}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 14),
              BigActionButton(
                label: 'استلام مخزون (شراء)',
                icon: Icons.add_box_outlined,
                onPressed: () {
                  Navigator.pop(ctx);
                  _receiveStock(context, product);
                },
              ),
              const SizedBox(height: 8),
              BigActionButton(
                label: 'تسوية بالجرد الفعلي',
                icon: Icons.fact_check_outlined,
                filled: false,
                onPressed: () {
                  Navigator.pop(ctx);
                  _adjust(context, product);
                },
              ),
              const SizedBox(height: 8),
              BigActionButton(
                label: 'تسجيل تالف',
                icon: Icons.delete_sweep_outlined,
                filled: false,
                color: AppColors.danger,
                onPressed: () {
                  Navigator.pop(ctx);
                  _damage(context, product);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _receiveStock(BuildContext context, Product product) async {
    final qty = TextEditingController();
    final cost = TextEditingController(text: (product.costPrice.cents / 100).toStringAsFixed(2));
    final user = ref.read(currentUserProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('استلام مخزون — ${product.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: qty,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'الكمية المستلمة', suffixText: product.unit.arabic),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: cost,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'سعر التكلفة للوحدة', suffixText: Formatters.currencySymbols[ref.read(currencyProvider)]),
            ),
            const SizedBox(height: 8),
            Text(
              'سيُحدَّث متوسط التكلفة تلقائيًا. استخدم شاشة المشتريات لتسجيل فاتورة مورد كاملة.',
              style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600, height: 1.5),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              final q = double.tryParse(qty.text) ?? 0;
              final c = Money.parse(cost.text.isEmpty ? '0' : cost.text);
              if (q > 0) {
                await ref.read(productRepoProvider).adjustStock(
                      productId: product.id,
                      delta: Qty.fromDecimal(q),
                      userId: user?.id ?? 0,
                      reason: MovementReason.purchase.name,
                      note: 'استلام سريع — تكلفة الوحدة $c',
                    );
                if (c.isPositive) {
                  final repo = ref.read(productRepoProvider);
                  final updated = await repo.byId(product.id);
                  if (updated != null) {
                    await repo.update(updated.copyWith(costPrice: c));
                  }
                }
              }
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('استلام'),
          ),
        ],
      ),
    );
    if (ok == true) {
      ref.invalidate(productListProvider);
      ref.invalidate(lowStockProductsProvider);
      ref.invalidate(dashboardProvider);
      if (context.mounted) showSnack(context, 'تم تحديث المخزون', success: true);
    }
  }

  Future<void> _adjust(BuildContext context, Product product) async {
    final controller = TextEditingController(text: product.stockQty.asDouble.toString());
    final user = ref.read(currentUserProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('جرد — ${product.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('الكمية المسجلة: ${Formatters.qty(product.stockQty.milli)} ${product.unit.arabic}',
                style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'الكمية الفعلية بالجرد', suffixText: product.unit.arabic),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              final counted = Qty.fromDecimal(double.tryParse(controller.text) ?? 0);
              final delta = InventoryPolicy.adjustmentDelta(product, counted);
              if (delta.milli != 0) {
                await ref.read(productRepoProvider).adjustStock(
                      productId: product.id,
                      delta: delta,
                      userId: user?.id ?? 0,
                      note: 'جرد فعلي',
                    );
              }
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('تسوية'),
          ),
        ],
      ),
    );
    if (ok == true) {
      ref.invalidate(productListProvider);
      ref.invalidate(lowStockProductsProvider);
      if (context.mounted) showSnack(context, 'تم تسجيل التسوية', success: true);
    }
  }

  Future<void> _damage(BuildContext context, Product product) async {
    final controller = TextEditingController();
    final user = ref.read(currentUserProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تالف — ${product.name}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: 'الكمية التالفة', suffixText: product.unit.arabic),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () async {
              final q = double.tryParse(controller.text) ?? 0;
              if (q > 0) {
                await ref.read(productRepoProvider).adjustStock(
                      productId: product.id,
                      delta: -Qty.fromDecimal(q),
                      userId: user?.id ?? 0,
                      reason: MovementReason.damage.name,
                      note: 'تالف',
                    );
              }
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('تسجيل'),
          ),
        ],
      ),
    );
    if (ok == true) {
      ref.invalidate(productListProvider);
      if (context.mounted) showSnack(context, 'تم تسجيل التالف', success: true);
    }
  }

  Future<void> _import(BuildContext context) async {
    try {
      final rows = await ExcelService.pickAndRead();
      if (rows == null) return;
      final result = await ref.read(productRepoProvider).importRows(rows);
      ref.invalidate(productListProvider);
      ref.invalidate(dashboardProvider);
      if (context.mounted) {
        showSnack(
          context,
          'تم الاستيراد: ${result.inserted} جديد · ${result.updated} محدَّث'
          '${result.errors.isEmpty ? '' : ' · ${result.errors.length} سطر به أخطاء'}',
          success: result.errors.isEmpty,
          error: result.errors.isNotEmpty,
        );
      }
    } catch (e) {
      if (context.mounted) showSnack(context, 'تعذّر الاستيراد: $e', error: true);
    }
  }
}
