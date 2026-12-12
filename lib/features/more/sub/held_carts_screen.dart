/// الفواتير المعلّقة: استرجاع سلة محفوظة إلى شاشة البيع.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets.dart';
import '../../../domain/entities/models.dart';

class HeldCartsScreen extends ConsumerStatefulWidget {
  const HeldCartsScreen({super.key});

  @override
  ConsumerState<HeldCartsScreen> createState() => _HeldCartsScreenState();
}

class _HeldCartsScreenState extends ConsumerState<HeldCartsScreen> {
  List<Map<String, Object?>> _carts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final carts = await ref.read(saleRepoProvider).heldCarts();
    if (mounted) {
      setState(() {
        _carts = carts;
        _loading = false;
      });
    }
  }

  Future<void> _restore(Map<String, Object?> cart) async {
    final items = (jsonDecode(cart['items_json'] as String) as List).cast<Map<String, dynamic>>();
    final repo = ref.read(productRepoProvider);
    final notifier = ref.read(cartProvider.notifier);
    notifier.clear();
    var restored = 0;
    for (final raw in items) {
      final product = await repo.byId(raw['product_id'] as int);
      if (product == null) continue;
      final line = CartLine(
        product: product,
        qty: Qty(raw['qty'] as int),
        unitPrice: Money(raw['unit_price'] as int),
        discount: Discount.fromRaw(raw['discount_type'] as String? ?? 'amount', raw['discount_value'] as int? ?? 0),
      );
      // نضيف ثم نضبط الكمية/السعر بدقة
      notifier.addProduct(product, qty: line.qty, unitPrice: line.unitPrice);
      if (line.discount.value != 0) notifier.setLineDiscount(product.id, line.discount);
      restored++;
    }
    if (cart['customer_id'] != null) {
      final customer = await ref.read(customerRepoProvider).byId(cart['customer_id'] as int);
      if (customer != null) notifier.setCustomer(customer);
    }
    await ref.read(saleRepoProvider).deleteHeldCart(cart['id'] as int);
    await _load();
    if (mounted) {
      Navigator.pop(context);
      showSnack(context, 'تم استرجاع $restored صنف إلى السلة — اذهب لشاشة البيع', success: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('الفواتير المعلّقة')),
      body: _loading
          ? const LoadingView()
          : _carts.isEmpty
              ? const EmptyState(
                  icon: Icons.pause_circle_outline_rounded,
                  title: 'لا توجد فواتير معلّقة',
                  subtitle: 'احفظ السلة من شاشة البيع لاستكمالها لاحقًا (مثلًا لو نسي العميل شيئًا).',
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _carts.length,
                  itemBuilder: (ctx, i) {
                    final c = _carts[i];
                    final total = Money(c['total'] as int? ?? 0);
                    final created = DateTime.fromMillisecondsSinceEpoch(c['created_at'] as int);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        leading: const CircleAvatar(
                          backgroundColor: Color(0x1AE0A33E),
                          child: Icon(Icons.pause_rounded, color: AppColors.accent, size: 19),
                        ),
                        title: Text((c['label'] as String?) ?? 'فاتورة معلّقة',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          '${Formatters.dateTime(created)} · ${Formatters.moneyFromCents(total.cents, currency: currency)}',
                          style: const TextStyle(fontSize: 10.5),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'استرجاع',
                              onPressed: () => _restore(c),
                              icon: const Icon(Icons.play_arrow_rounded, color: AppColors.primary),
                            ),
                            IconButton(
                              tooltip: 'حذف',
                              onPressed: () async {
                                await ref.read(saleRepoProvider).deleteHeldCart(c['id'] as int);
                                await _load();
                              },
                              icon: const Icon(Icons.delete_outline_rounded, size: 19, color: AppColors.danger),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
