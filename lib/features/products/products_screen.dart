/// شاشة المنتجات: بحث فوري، تصفية بالتصنيف، مسح باركود، حالة المخزون، وإجراءات سريعة.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';
import '../pos/scanner_screen.dart';
import 'product_form_screen.dart';
import 'stock_management_screen.dart';

class ProductsScreen extends ConsumerStatefulWidget {
  const ProductsScreen({super.key});

  @override
  ConsumerState<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends ConsumerState<ProductsScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(productListProvider);
    final categories = ref.watch(categoriesProvider);
    final settings = ref.watch(storeSettingsProvider).valueOrNull;
    final selectedCategory = ref.watch(selectedCategoryProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: (v) => ref.read(productSearchProvider.notifier).state = v,
                  decoration: InputDecoration(
                    hintText: 'ابحث في المنتجات…',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _search.clear();
                              ref.read(productSearchProvider.notifier).state = '';
                            },
                          ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 52,
                height: 50,
                child: FilledButton(
                  style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ProductScannerScreen()),
                  ),
                  child: const Icon(Icons.qr_code_scanner_rounded, size: 24),
                ),
              ),
            ],
          ),
        ),

        // تصنيفات
        categories.maybeWhen(
          data: (cats) => SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: FilterChip(
                    label: const Text('الكل'),
                    selected: selectedCategory == null,
                    onSelected: (_) => ref.read(selectedCategoryProvider.notifier).state = null,
                  ),
                ),
                ...cats.map((c) => Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: FilterChip(
                        label: Text(c.name),
                        selected: selectedCategory == c.id,
                        onSelected: (_) => ref.read(selectedCategoryProvider.notifier).state =
                            selectedCategory == c.id ? null : c.id,
                      ),
                    )),
              ],
            ),
          ),
          orElse: () => const SizedBox(height: 42),
        ),

        // إجراءات
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const StockManagementScreen()),
                  ),
                  icon: const Icon(Icons.inventory_2_outlined, size: 17),
                  label: const Text('المخزون والجرد', style: TextStyle(fontSize: 12.5)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () async {
                    final created = await Navigator.push<Product>(
                      context,
                      MaterialPageRoute(builder: (_) => const ProductFormScreen()),
                    );
                    if (created != null) ref.invalidate(productListProvider);
                  },
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('منتج جديد', style: TextStyle(fontSize: 12.5)),
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: async.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(productListProvider)),
            data: (products) {
              if (products.isEmpty) {
                return EmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: _search.text.isEmpty ? 'لا توجد منتجات بعد' : 'لا نتائج',
                  subtitle: _search.text.isEmpty
                      ? 'أضف منتجك الأول، أو استوردها من ملف Excel لتوفير الوقت.'
                      : 'جرّب كلمة بحث أخرى.',
                  actionLabel: _search.text.isEmpty ? 'إضافة منتج' : null,
                  onAction: _search.text.isEmpty
                      ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProductFormScreen()))
                      : null,
                );
              }
              return RefreshIndicator(
                onRefresh: () async => ref.invalidate(productListProvider),
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  itemCount: products.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (ctx, i) => _ProductRow(
                    product: products[i],
                    currency: settings?.currency ?? 'EGP',
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ProductRow extends ConsumerWidget {
  final Product product;
  final String currency;
  const _ProductRow({required this.product, required this.currency});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final status = product.isOutOfStock
        ? (text: 'نفد', color: AppColors.danger)
        : product.isLowStock
            ? (text: 'منخفض', color: AppColors.warning)
            : (text: 'متوفر', color: AppColors.success);

    return Material(
      color: isDark ? AppColors.darkSurface : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => ProductFormScreen(productId: product.id)),
          );
          ref.invalidate(productListProvider);
          ref.invalidate(productByIdProvider(product.id));
        },
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.09),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: product.imagePath != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(11),
                        child: Image.network(product.imagePath!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported_outlined, size: 20)),
                      )
                    : const Icon(Icons.inventory_2_outlined, color: AppColors.primary, size: 21),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(product.name,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Text(
                          Formatters.moneyFromCents(product.salePrice.cents, currency: currency),
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.primary),
                        ),
                        const SizedBox(width: 8),
                        if (product.categoryName != null)
                          Flexible(
                            child: Text(product.categoryName!,
                                style: const TextStyle(fontSize: 10.5, color: Colors.grey),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'مخزون: ${Formatters.qty(product.stockQty.milli)} ${product.unit.arabic} · ${product.effectiveBarcode ?? 'بدون باركود'}',
                      style: const TextStyle(fontSize: 10.5, color: Colors.grey),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Tag(text: status.text, color: status.color),
                  const SizedBox(height: 4),
                  const Icon(Icons.chevron_left_rounded, size: 16, color: Colors.grey),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ماسح مخصص للمنتجات (للبحث بالباركود أو استلام مخزون).
class ProductScannerScreen extends ConsumerWidget {
  const ProductScannerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // ScannerScreen يوفر واجهته الكاملة (كاميرا + شريط علوي)
    return ScannerScreen(
      forStock: true,
      onScanned: (product) async {
        await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ProductFormScreen(productId: product.id)),
        );
        ref.invalidate(productListProvider);
      },
    );
  }
}
