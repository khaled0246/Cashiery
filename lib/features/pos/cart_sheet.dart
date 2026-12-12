/// ورقة السلة: تعديل الكميات/الأسعار/الخصومات، اختيار عميل، خصم فاتورة، حفظ معلّقة.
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
import '../../domain/usecases/sale_calculator.dart';
import '../customers/customer_picker_sheet.dart';
import 'checkout_sheet.dart';

/// يظهر السلة كـbottom sheet.
Future<void> showCartSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const CartSheet(),
  );
}

class CartSheet extends ConsumerStatefulWidget {
  const CartSheet({super.key});

  @override
  ConsumerState<CartSheet> createState() => _CartSheetState();
}

class _CartSheetState extends ConsumerState<CartSheet> {
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final settings = ref.watch(storeSettingsProvider).valueOrNull ?? StoreSettings.defaults;
    final cart = ref.watch(cartProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      builder: (ctx, scroll) => Container(
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkBg : AppColors.lightBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        // إعادة حساب الإجماليات هنا لأن builder يُنفَّذ خارج نطاق build العلوي
        child: Builder(builder: (ctx) {
          final totals = cart.totalsWith(settings);
          return Column(
          children: [
            // مقبض + العنوان
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Column(
                children: [
                  Container(width: 44, height: 4, decoration: BoxDecoration(color: Colors.grey.withOpacity(0.4), borderRadius: BorderRadius.circular(4))),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(s.cart, style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(width: 8),
                      if (!cart.isEmpty)
                        Tag(text: '${cart.lines.length} صنف', color: AppColors.primary),
                      const Spacer(),
                      if (!cart.isEmpty)
                        TextButton.icon(
                          onPressed: () async {
                            final ok = await confirmDialog(context, title: 'إفراغ السلة', message: 'هل تريد حذف كل الأصناف؟', danger: true, confirmLabel: 'إفراغ');
                            if (ok) ref.read(cartProvider.notifier).clear();
                          },
                          icon: const Icon(Icons.delete_outline_rounded, size: 17),
                          label: const Text('إفراغ', style: TextStyle(fontSize: 12)),
                        ),
                    ],
                  ),
                ],
              ),
            ),

            if (cart.isEmpty)
              const Expanded(
                child: EmptyState(
                  icon: Icons.shopping_bag_outlined,
                  title: 'السلة فارغة',
                  subtitle: 'امسح باركود منتج أو ابحث عنه بالاسم لإضافته.',
                ),
              ),
            else
              Expanded(
                child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  children: [
                    // العميل
                    _CustomerBar(),
                    const SizedBox(height: 8),
                    ...cart.lines.map((line) => _CartLineTile(line: line, settings: settings)),
                    const SizedBox(height: 6),
                    _TotalsCard(totals: totals, settings: settings),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _holdCart(context, ref, totals),
                            icon: const Icon(Icons.pause_circle_outline_rounded, size: 18),
                            label: Text(s.hold),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _editInvoiceDiscount(context, ref, totals),
                            icon: const Icon(Icons.percent_rounded, size: 18),
                            label: const Text('خصم الفاتورة'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),

            // شريط الدفع
            if (!cart.isEmpty)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface : Colors.white,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                ),
                child: SafeArea(
                  top: false,
                  child: Row(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.total, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          Text(
                            Formatters.moneyFromCents(totals.total.cents, currency: settings.currency),
                            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                      const Spacer(),
                      SizedBox(
                        height: 52,
                        child: FilledButton.icon(
                          onPressed: () {
                            // نغلق السلة أولًا ثم نفتح الدفع — نستخدم ctx الخاص بالـbuilder
                            final navigator = Navigator.of(ctx);
                            navigator.pop();
                            showCheckoutSheet(ctx);
                          },
                          icon: const Icon(Icons.payments_rounded, size: 20),
                          label: Text(s.checkout),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  Future<void> _editInvoiceDiscount(BuildContext context, WidgetRef ref, CartTotals totals) async {
    final cart = ref.read(cartProvider);
    final controller = TextEditingController();
    var type = cart.invoiceDiscount.type;
    final cap = _discountCap(ref);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('خصم على الفاتورة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<DiscountType>(
                segments: const [
                  ButtonSegment(value: DiscountType.amount, label: Text('مبلغ'), icon: Icon(Icons.payments_outlined, size: 16)),
                  ButtonSegment(value: DiscountType.percent, label: Text('نسبة %'), icon: Icon(Icons.percent_rounded, size: 16)),
                ],
                selected: {type},
                onSelectionChanged: (v) => setState(() => type = v.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: type == DiscountType.amount ? 'المبلغ' : 'النسبة %',
                  suffixText: type == DiscountType.amount ? (Formatters.currencySymbols[ref.read(currencyProvider)] ?? '') : '%',
                ),
              ),
              const SizedBox(height: 6),
              Text('قبل الخصم: ${Formatters.moneyFromCents(totals.itemsNet.cents)}', style: const TextStyle(fontSize: 11)),
              const SizedBox(height: 4),
              Text(
                'الحد المسموح لدورك: ${_maxDiscountLabel(cap)}',
                style: const TextStyle(fontSize: 10.5, color: Colors.grey),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                ref.read(cartProvider.notifier).setInvoiceDiscount(const Discount.none());
                Navigator.pop(ctx);
              },
              child: const Text('إزالة الخصم'),
            ),
            FilledButton(
              onPressed: () {
                final v = double.tryParse(controller.text.replaceAll(',', '.')) ?? 0;
                var d = type == DiscountType.amount
                    ? Discount.amount((v * 100).round())
                    : Discount.percent(v);
                // تطبيق سقف الخصم الخاص بالدور (كاشير 10% / مدير 30% / مالك 100%)
                final amount = d.resolvedAmount(totals.itemsNet);
                final allowed = _allowedAmount(totals.itemsNet, cap);
                if (amount.cents > allowed.cents) {
                  d = Discount.amount(allowed.cents);
                }
                ref.read(cartProvider.notifier).setInvoiceDiscount(d);
                Navigator.pop(ctx);
              },
              child: const Text('تطبيق'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _holdCart(BuildContext context, WidgetRef ref, CartTotals totals) async {
    final cart = ref.read(cartProvider);
    if (cart.isEmpty) return;
    try {
      await ref.read(saleRepoProvider).holdCart(
            label: 'معلّقة ${Formatters.time(DateTime.now())}',
            customerId: cart.customer?.id,
            total: totals.total,
            itemsJson: cart.lines
                .map((l) => <String, Object?>{
                      'product_id': l.product.id,
                      'name': l.product.name,
                      'qty': l.qty.milli,
                      'unit_price': l.unitPrice.cents,
                      'discount_type': l.discount.type.name,
                      'discount_value': l.discount.value,
                    })
                .toList(),
          );
      ref.read(cartProvider.notifier).clear();
      if (context.mounted) {
        Navigator.pop(context);
        showSnack(context, 'تم حفظ الفاتورة كمعلّقة — يمكنك استرجاعها من شاشة البيع', success: true);
      }
    } catch (e) {
      if (context.mounted) showSnack(context, 'تعذّر حفظ الفاتورة: $e', error: true);
    }
  }
}

class _CustomerBar extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customer = ref.watch(cartProvider).customer;
    return Material(
      color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          final picked = await showCustomerPicker(context);
          if (picked != null) {
            ref.read(cartProvider.notifier).setCustomer(picked == CustomerPickerSheet.walkIn ? null : picked);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(customer == null ? Icons.person_outline_rounded : Icons.person_rounded,
                  size: 20, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  customer?.name ?? 'عميل نقدي — اختر عميلًا للبيع الآجل',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: customer == null ? FontWeight.w400 : FontWeight.w700,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (customer != null && customer.balance.isPositive)
                Tag(text: 'مديونية ${Formatters.moneyFromCents(customer.balance.cents, withSymbol: false)}', color: AppColors.danger),
              const Icon(Icons.chevron_left_rounded, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartLineTile extends ConsumerWidget {
  final CartLine line;
  final StoreSettings settings;

  const _CartLineTile({required this.line, required this.settings});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final unit = line.product.unit;
    final step = unit.isFractional ? 250 : 1000;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(line.product.name,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(
                      '${Formatters.moneyFromCents(line.unitPrice.cents, withSymbol: false)} × ${Formatters.qty(line.qty.milli)} ${unit.arabic}',
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                    if (line.discount.value != 0)
                      Text(
                        'خصم: ${line.discount.type == DiscountType.percent ? '${line.discount.percentValue}%' : Formatters.moneyFromCents(line.discount.value, withSymbol: false)}',
                        style: const TextStyle(fontSize: 10.5, color: AppColors.accent),
                      ),
                  ],
                ),
              ),
              Text(
                Formatters.moneyFromCents(line.netTotal.cents, withSymbol: false),
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              // أزرار الكمية
              _MiniIconButton(
                icon: Icons.remove_rounded,
                onTap: () => ref.read(cartProvider.notifier).increment(line.product.id, deltaMilli: -step),
              ),
              Container(
                width: 62,
                height: 34,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.withOpacity(0.35)),
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: GestureDetector(
                  onTap: () => _editQty(context, ref),
                  child: Text(Formatters.qty(line.qty.milli),
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                ),
              ),
              _MiniIconButton(
                icon: Icons.add_rounded,
                onTap: () => ref.read(cartProvider.notifier).increment(line.product.id, deltaMilli: step),
              ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'سعر الوحدة',
                icon: const Icon(Icons.sell_outlined, size: 18),
                onPressed: () => _editPrice(context, ref),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'خصم الصنف',
                icon: const Icon(Icons.percent_rounded, size: 18),
                onPressed: () => _editLineDiscount(context, ref),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'حذف',
                icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.danger),
                onPressed: () => ref.read(cartProvider.notifier).removeProduct(line.product.id),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _editQty(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController(text: line.qty.asDouble.toString());
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('كمية ${line.product.name}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: InputDecoration(suffixText: line.product.unit.arabic),
          onSubmitted: (x) => Navigator.pop(ctx, double.tryParse(x)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(controller.text)),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (v != null && v > 0) {
      ref.read(cartProvider.notifier).setQty(line.product.id, Qty.fromDecimal(v));
    }
  }

  Future<void> _editPrice(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController(text: (line.unitPrice.cents / 100).toString());
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل سعر البيع'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(suffixText: Formatters.currencySymbols[settings.currency]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(controller.text)),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (v != null && v >= 0) {
      ref.read(cartProvider.notifier).setUnitPrice(line.product.id, Money.fromDecimal(v));
    }
  }

  Future<void> _editLineDiscount(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    var type = DiscountType.percent;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text('خصم ${line.product.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<DiscountType>(
                segments: const [
                  ButtonSegment(value: DiscountType.amount, label: Text('مبلغ')),
                  ButtonSegment(value: DiscountType.percent, label: Text('نسبة %')),
                ],
                selected: {type},
                onSelectionChanged: (v) => setState(() => type = v.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: type == DiscountType.percent ? 'النسبة %' : 'المبلغ'),
              ),
              const SizedBox(height: 6),
              Text(
                'الحد المسموح لدورك: ${_maxDiscountLabel(_discountCap(ref))}',
                style: const TextStyle(fontSize: 10.5, color: Colors.grey),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                ref.read(cartProvider.notifier).setLineDiscount(line.product.id, const Discount.none());
                Navigator.pop(ctx);
              },
              child: const Text('إزالة'),
            ),
            FilledButton(
              onPressed: () {
                final v = double.tryParse(controller.text) ?? 0;
                var d = type == DiscountType.amount ? Discount.amount((v * 100).round()) : Discount.percent(v);
                // نفس سقف الخصم يُطبَّق على البند
                final cap = _discountCap(ref);
                final amount = d.resolvedAmount(line.gross);
                final allowed = _allowedAmount(line.gross, cap);
                if (amount.cents > allowed.cents) d = Discount.amount(allowed.cents);
                ref.read(cartProvider.notifier).setLineDiscount(line.product.id, d);
                Navigator.pop(ctx);
              },
              child: const Text('تطبيق'),
            ),
          ],
        ),
      ),
    );
  }
}

/// سقف الخصم (%) بحسب دور المستخدم — كاشير 10%، مدير 30%، مالك 100%.
num _discountCap(WidgetRef ref) {
  final user = ref.read(currentUserProvider);
  return user?.role.maxDiscountPercent ?? 100;
}

/// أقصى مبلغ خصم مسموح على أساس معيّن.
Money _allowedAmount(Money base, num capPercent) =>
    capPercent >= 100 ? base : Discount.percent(capPercent).resolvedAmount(base);

String _maxDiscountLabel(num capPercent) =>
    capPercent >= 100 ? 'بدون حد' : '${Formatters.qty((capPercent * 10).round())}%';

class _MiniIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _MiniIconButton({required this.icon, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primary.withOpacity(0.1),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: SizedBox(width: 34, height: 34, child: Icon(icon, size: 18, color: AppColors.primary)),
      ),
    );
  }
}

class _TotalsCard extends ConsumerWidget {
  final CartTotals totals;
  final StoreSettings settings;

  const _TotalsCard({required this.totals, required this.settings});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Widget row(String label, String value, {bool bold = false, Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Text(label, style: TextStyle(fontSize: bold ? 14.5 : 12.5, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
              const Spacer(),
              Text(value,
                  style: TextStyle(
                    fontSize: bold ? 16 : 12.5,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                    color: color,
                  )),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          row('المجموع', Formatters.moneyFromCents(totals.itemsGross.cents, currency: settings.currency)),
          if (totals.itemsDiscount.cents > 0)
            row('خصم الأصناف', '- ${Formatters.moneyFromCents(totals.itemsDiscount.cents, currency: settings.currency)}', color: AppColors.accent),
          if (totals.invoiceDiscount.cents > 0)
            row('خصم الفاتورة', '- ${Formatters.moneyFromCents(totals.invoiceDiscount.cents, currency: settings.currency)}', color: AppColors.accent),
          if (settings.taxEnabled && totals.tax.cents > 0)
            row('الضريبة (${settings.taxRate}%)', Formatters.moneyFromCents(totals.tax.cents, currency: settings.currency)),
          const Divider(height: 16),
          row('الإجمالي', Formatters.moneyFromCents(totals.total.cents, currency: settings.currency), bold: true, color: AppColors.primary),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(settings.taxEnabled ? 'تطبيق الضريبة (${settings.taxRate}%)' : 'الضريبة غير مفعّلة في الإعدادات',
                style: const TextStyle(fontSize: 11.5)),
            value: ref.watch(cartProvider).taxEnabled && settings.taxEnabled,
            onChanged: settings.taxEnabled
                ? (v) => ref.read(cartProvider.notifier).setTaxEnabled(v)
                : null,
          ),
        ],
      ),
    );
  }
}
