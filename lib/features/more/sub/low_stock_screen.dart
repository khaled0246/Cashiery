/// النواقص: منتجات نفدت أو تحت حد التنبيه + قيمة المخزون + استلام سريع.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets.dart';
import '../../../domain/entities/models.dart';
import '../../../domain/usecases/analytics.dart';
import '../../products/stock_management_screen.dart';

class LowStockScreen extends ConsumerWidget {
  const LowStockScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(lowStockProductsProvider);
    final currency = ref.watch(currencyProvider);
    final all = ref.watch(productListProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('المخزون والنواقص'),
        actions: [
          IconButton(
            tooltip: 'إدارة المخزون والجرد',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const StockManagementScreen()),
            ),
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(lowStockProductsProvider)),
        data: (products) {
          final inv = all.valueOrNull == null ? null : Analytics.inventoryValue(all.valueOrNull!);
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (inv != null)
                Row(
                  children: [
                    Expanded(
                      child: StatCard(
                        label: 'قيمة المخزون بالتكلفة',
                        value: Formatters.moneyFromCents(inv.atCost.cents, currency: currency),
                        icon: Icons.inventory_2_rounded,
                        compact: true,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: StatCard(
                        label: 'نفد من المخزون',
                        value: '${inv.outOfStockCount}',
                        icon: Icons.remove_shopping_cart_rounded,
                        compact: true,
                        color: AppColors.danger,
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 12),
              SectionTitle(
                title: 'منتجات تحتاج تعبئة (${products.length})',
                icon: Icons.warning_amber_rounded,
              ),
              if (products.isEmpty)
                const EmptyState(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'المخزون بحالة جيدة',
                  subtitle: 'لا توجد منتجات تحت حد التنبيه حاليًا.',
                )
              else
                ...products.map((p) => _LowTile(product: p, currency: currency)),
            ],
          );
        },
      ),
    );
  }
}

class _LowTile extends StatelessWidget {
  final Product product;
  final String currency;
  const _LowTile({required this.product, required this.currency});

  @override
  Widget build(BuildContext context) {
    final out = product.isOutOfStock;
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const StockManagementScreen()),
        ),
        leading: CircleAvatar(
          radius: 18,
          backgroundColor: (out ? AppColors.danger : AppColors.warning).withOpacity(0.14),
          child: Icon(out ? Icons.error_outline_rounded : Icons.inventory_2_outlined,
              size: 18, color: out ? AppColors.danger : AppColors.warning),
        ),
        title: Text(product.name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        subtitle: Text(
          'المتاح ${Formatters.qty(product.stockQty.milli)} ${product.unit.arabic} · الحد ${Formatters.qty(product.minQty.milli)}',
          style: const TextStyle(fontSize: 10.5),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Tag(text: out ? 'نفد' : 'منخفض', color: out ? AppColors.danger : AppColors.warning),
            const SizedBox(height: 2),
            Text(Formatters.moneyFromCents(product.salePrice.cents, withSymbol: false),
                style: const TextStyle(fontSize: 10, color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}
