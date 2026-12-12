/// شاشة البيع: بحث/مسح سريع + السلة + تعديل الكميات + الخصم والضريبة + الدفع.
/// الهدف: إتمام البيع في أقل من 3 ضغطات بعد المسح.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';
import 'cart_sheet.dart';
import 'checkout_sheet.dart';
import 'scanner_screen.dart';

class PosScreen extends ConsumerStatefulWidget {
  const PosScreen({super.key});

  @override
  ConsumerState<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends ConsumerState<PosScreen> {
  final _searchController = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _searchController.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add(Product p) {
    ref.read(cartProvider.notifier).addProduct(p);
    _searchController.clear();
    ref.read(productSearchProvider.notifier).state = '';
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final settings = ref.watch(storeSettingsProvider).valueOrNull ?? StoreSettings.defaults;
    final totals = cart.totalsWith(settings);
    final async = ref.watch(productListProvider);
    final currency = settings.currency;

    return Column(
      children: [
        // شريط البحث + مسح
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  focusNode: _focus,
                  textInputAction: TextInputAction.search,
                  onChanged: (v) => ref.read(productSearchProvider.notifier).state = v,
                  onSubmitted: (v) async {
                    // لو أُدخل باركود صحيح → أضف المنتج مباشرة
                    final code = v.trim();
                    if (code.isEmpty) return;
                    final direct = await ref.read(productRepoProvider).byBarcode(code);
                    if (direct != null) {
                      _add(direct);
                    } else {
                      final results = await ref.read(productRepoProvider).search(code, limit: 1);
                      if (results.length == 1) _add(results.first);
                    }
                  },
                  decoration: InputDecoration(
                    hintText: 'ابحث بالاسم أو امسح الباركود…',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _searchController.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              ref.read(productSearchProvider.notifier).state = '';
                            },
                          ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // زر المسح الكبير
              SizedBox(
                height: 52,
                width: 56,
                child: FilledButton(
                  style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ScannerScreen())),
                  child: const Icon(Icons.qr_code_scanner_rounded, size: 26),
                ),
              ),
            ],
          ),
        ),

        // شبكة المنتجات
        Expanded(
          child: async.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorState(error: e),
            data: (products) {
              if (products.isEmpty) {
                return EmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: _searchController.text.isEmpty ? 'لا توجد منتجات بعد' : 'لا نتائج مطابقة',
                  subtitle: _searchController.text.isEmpty
                      ? 'أضف منتجاتك لتظهر هنا — أو امسح باركود منتج جديد لإضافته فورًا.'
                      : 'جرّب كلمة أخرى، أو امسح باركود المنتج مباشرة.',
                  actionLabel: _searchController.text.isEmpty ? 'إضافة منتج' : null,
                  onAction: _searchController.text.isEmpty
                      ? () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ScannerScreen()))
                      : null,
                );
              }
              return GridView.builder(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 190,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.5,
                ),
                itemCount: products.length,
                itemBuilder: (ctx, i) {
                  final p = products[i];
                  final inCart = cart.lines.where((l) => l.product.id == p.id).firstOrNull;
                  return _ProductTile(
                    product: p,
                    currency: currency,
                    cartQty: inCart?.qty.milli,
                    onTap: () => _add(p),
                  );
                },
              );
            },
          ),
        ),

        // شريط السلة السفلي
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 14, offset: const Offset(0, -3))],
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                GestureDetector(
                  onTap: cart.isEmpty ? null : () => showCartSheet(context),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Badge(
                      isLabelVisible: !cart.isEmpty,
                      label: Text('${cart.lines.length}'),
                      child: const Icon(Icons.shopping_bag_outlined, color: AppColors.primary),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        cart.isEmpty ? 'السلة فارغة' : '${cart.lines.length} صنف · ${Formatters.qty(totals.itemCount)} وحدة',
                        style: const TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                      Text(
                        Formatters.moneyFromCents(totals.total.cents, currency: currency),
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: cart.isEmpty ? null : () => showCheckoutSheet(context),
                    icon: const Icon(Icons.payments_rounded, size: 19),
                    label: const Text('دفع'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ProductTile extends StatelessWidget {
  final Product product;
  final String currency;
  final int? cartQty;
  final VoidCallback onTap;

  const _ProductTile({
    required this.product,
    required this.currency,
    required this.cartQty,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final out = product.isOutOfStock;
    return Material(
      color: isDark ? AppColors.darkSurface : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.25),
                  ),
                  const Spacer(),
                  Text(
                    Formatters.moneyFromCents(product.salePrice.cents, currency: currency),
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.primary),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(
                        out ? Icons.error_outline_rounded : Icons.inventory_2_outlined,
                        size: 11,
                        color: out ? AppColors.danger : Colors.grey,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        out ? 'نفد' : Formatters.qty(product.stockQty.milli),
                        style: TextStyle(fontSize: 10, color: out ? AppColors.danger : Colors.grey),
                      ),
                      if (product.unit.isFractional) ...[
                        const SizedBox(width: 2),
                        Text(product.unit.arabic, style: const TextStyle(fontSize: 10, color: Colors.grey)),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            if (cartQty != null)
              Positioned(
                top: 6,
                left: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(8)),
                  child: Text(Formatters.qty(cartQty!),
                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
