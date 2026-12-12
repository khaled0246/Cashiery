/// ورقة الدفع: طرق الدفع (كاش/محفظة/فيزا/آجل/جزئي)، المدفوع/الباقي، وتحقق نهائي.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/money.dart';
import '../../core/widgets.dart';
import '../../data/repositories/sale_repository.dart';
import '../../domain/entities/models.dart';
import '../../domain/usecases/sale_calculator.dart';
import '../customers/customer_picker_sheet.dart';
import 'receipt_screen.dart';

Future<void> showCheckoutSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const CheckoutSheet(),
  );
}

class CheckoutSheet extends ConsumerStatefulWidget {
  const CheckoutSheet({super.key});

  @override
  ConsumerState<CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends ConsumerState<CheckoutSheet> {
  PaymentMethod _method = PaymentMethod.cash;
  Money? _paid;
  bool _overrideCredit = false;
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final settings = ref.watch(storeSettingsProvider).valueOrNull ?? StoreSettings.defaults;
    final cart = ref.watch(cartProvider);
    // نحسب الإجماليات أولًا لمعرفة المبلغ المدفوع الافتراضي، ثم نعيد الحساب
    // مع تمرير المدفوع حتى يعمل التحقق من الآجل وسقف الائتمان بشكل صحيح.
    final baseTotals = cart.totalsWith(settings);
    final paid = _effectivePaid(baseTotals);
    final totals = cart.totalsWith(settings, paid: paid);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final due = totals.total - paid;
    final change = paid.cents > totals.total.cents ? paid - totals.total : const Money.zero();
    final validation = SaleCalculator.validate(
      totals: totals,
      method: _method,
      customer: cart.customer,
      allowNegativeStock: settings.allowNegativeStock,
      creditOverridden: _overrideCredit,
    );

    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkBg : AppColors.lightBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(width: 44, height: 4, decoration: BoxDecoration(color: Colors.grey.withOpacity(0.4), borderRadius: BorderRadius.circular(4))),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(s.checkout, style: Theme.of(context).textTheme.titleLarge),
                    const Spacer(),
                    Text(
                      Formatters.moneyFromCents(totals.total.cents, currency: settings.currency),
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.primary),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // طرق الدفع
                Text(s.paymentMethod, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: PaymentMethod.values.map((m) {
                    final selected = m == _method;
                    return ChoiceChip(
                      label: Text(m.arabic, style: TextStyle(fontSize: 12.5, fontWeight: selected ? FontWeight.w700 : FontWeight.w400)),
                      selected: selected,
                      selectedColor: AppColors.primary.withOpacity(0.16),
                      avatar: Icon(_methodIcon(m), size: 16, color: selected ? AppColors.primary : Colors.grey),
                      onSelected: (_) => setState(() {
                        _method = m;
                        _paid = null;
                      }),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),

                // العميل (مطلوب للآجل)
                if (_method == PaymentMethod.credit || _method == PaymentMethod.partial)
                  _CustomerSelector(required: _method == PaymentMethod.credit),
                if (_method == PaymentMethod.credit || _method == PaymentMethod.partial) ...[
                  const SizedBox(height: 10),
                ],

                // المبلغ المدفوع
                if (_method != PaymentMethod.credit)
                  _PaidEditor(
                    total: totals.total,
                    paid: paid,
                    currency: settings.currency,
                    onChanged: (v) => setState(() => _paid = v),
                  ),
                const SizedBox(height: 12),

                // ملخص
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkSurface : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      _Row('الإجمالي', Formatters.moneyFromCents(totals.total.cents, currency: settings.currency)),
                      _Row('المدفوع', Formatters.moneyFromCents(_paidToRecord(totals).cents, currency: settings.currency)),
                      if (change.cents > 0) _Row('الباقي للعميل', Formatters.moneyFromCents(change.cents, currency: settings.currency), color: AppColors.info),
                      if (due.isPositive)
                        _Row('يُسجَّل آجلًا', Formatters.moneyFromCents(due.cents, currency: settings.currency), color: AppColors.danger, bold: true),
                    ],
                  ),
                ),

                // أخطاء/تحذيرات
                if (validation.errors.isNotEmpty || validation.warnings.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ...validation.errors.map((e) => _Alert(text: e, color: AppColors.danger, icon: Icons.error_outline_rounded)),
                  ...validation.warnings.map((e) => _Alert(text: e, color: AppColors.warning, icon: Icons.info_outline_rounded)),
                ],
                if (due.isPositive && cart.customer != null && validation.errors.any((e) => e.contains('سقف الائتمان')))
                  TextButton.icon(
                    onPressed: () => setState(() => _overrideCredit = true),
                    icon: const Icon(Icons.lock_open_rounded, size: 16),
                    label: const Text('تجاوز سقف الائتمان (بموافقة المدير)', style: TextStyle(fontSize: 12)),
                  ),

                const SizedBox(height: 14),
                SizedBox(
                  height: 56,
                  child: FilledButton.icon(
                    onPressed: (_saving || !validation.isValid) ? null : () => _completeSale(totals: totals, paid: paid),
                    icon: _saving
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                        : const Icon(Icons.check_circle_rounded, size: 22),
                    label: Text(_method == PaymentMethod.credit ? 'تأكيد البيع الآجل' : 'تأكيد الدفع', style: const TextStyle(fontSize: 16)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Money _effectivePaid(CartTotals totals) {
    if (_method == PaymentMethod.credit) return const Money.zero();
    if (_paid != null) return _paid!;
    return totals.total;
  }

  /// المبلغ الذي يُسجَّل فعليًا مدفوعًا (بدون الزيادة عن الإجمالي).
  Money _paidToRecord(CartTotals totals) =>
      _effectivePaid(totals).min(totals.total);

  IconData _methodIcon(PaymentMethod m) => switch (m) {
        PaymentMethod.cash => Icons.payments_rounded,
        PaymentMethod.wallet => Icons.account_balance_wallet_rounded,
        PaymentMethod.visa => Icons.credit_card_rounded,
        PaymentMethod.credit => Icons.schedule_rounded,
        PaymentMethod.partial => Icons.pie_chart_outline_rounded,
      };

  Future<void> _completeSale({required CartTotals totals, required Money paid}) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    setState(() => _saving = true);
    final cart = ref.read(cartProvider);
    final settings = ref.read(storeSettingsProvider).valueOrNull ?? StoreSettings.defaults;
    try {
      final invoice = await ref.read(saleRepoProvider).createSale(
            totals: totals,
            method: _method,
            user: user,
            customer: cart.customer,
            shiftId: ref.read(currentShiftProvider)?.id,
            paid: _paidToRecord(totals),
            note: cart.note,
          );

      // تحديثات الحالة
      ref.read(cartProvider.notifier).clear();
      ref.invalidate(dashboardProvider);
      ref.invalidate(productListProvider);
      if (cart.customer != null) {
        ref.invalidate(customersProvider);
        ref.invalidate(debtorsProvider);
      }
      if (!mounted) return;
      Navigator.pop(context); // إغلاق شيت الدفع
      // شاشة الإيصال (طباعة/واتساب/بيع جديد)
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ReceiptScreen(invoice: invoice, settings: settings, openDrawer: _method == PaymentMethod.cash),
        ),
      );
    } on SaleException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر إتمام البيع: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  final bool bold;
  const _Row(this.label, this.value, {this.color, this.bold = false});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Text(label, style: TextStyle(fontSize: bold ? 14 : 12.5, fontWeight: bold ? FontWeight.w700 : null)),
            const Spacer(),
            Text(value,
                style: TextStyle(
                  fontSize: bold ? 15 : 12.5,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  color: color,
                )),
          ],
        ),
      );
}

class _Alert extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;
  const _Alert({required this.text, required this.color, required this.icon});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: color.withOpacity(0.09), borderRadius: BorderRadius.circular(10)),
        child: Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: TextStyle(fontSize: 11.5, color: color))),
          ],
        ),
      );
}

/// محرر المبلغ المدفوع مع اقتراحات سريعة (فئات نقدية).
class _PaidEditor extends StatefulWidget {
  final Money total;
  final Money paid;
  final String currency;
  final ValueChanged<Money> onChanged;

  const _PaidEditor({required this.total, required this.paid, required this.currency, required this.onChanged});

  @override
  State<_PaidEditor> createState() => _PaidEditorState();
}

class _PaidEditorState extends State<_PaidEditor> {
  late final TextEditingController _controller =
      TextEditingController(text: (widget.paid.cents / 100).toStringAsFixed(2));

  @override
  void didUpdateWidget(covariant _PaidEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // تحديث الحقل عند تغيير الإجمالي (طريقة دفع مختلفة)
    if (oldWidget.paid != widget.paid && _controller.text != (widget.paid.cents / 100).toStringAsFixed(2)) {
      final parsed = (double.tryParse(_controller.text) ?? 0) * 100;
      if (parsed.round() != widget.paid.cents) {
        _controller.text = (widget.paid.cents / 100).toStringAsFixed(2);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// اقتراح فئات نقدية مصرية شائعة فوق الإجمالي.
  List<Money> get _quickAmounts {
    final t = widget.total.cents;
    final candidates = <int>[];
    for (final note in [5, 10, 20, 50, 100, 200, 500, 1000]) {
      final cents = note * 100;
      if (cents >= t) candidates.add(cents);
      if (candidates.length >= 3) break;
    }
    candidates.add(t); // المبلغ بالضبط
    return candidates.map(Money.new).toSet().toList()..sort();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          decoration: InputDecoration(
            labelText: 'المبلغ المدفوع',
            suffixText: Formatters.currencySymbols[widget.currency] ?? widget.currency,
            prefixIcon: IconButton(
              icon: const Icon(Icons.clear_rounded, size: 18),
              onPressed: () {
                _controller.clear();
                widget.onChanged(const Money.zero());
              },
            ),
          ),
          onChanged: (v) {
            final d = double.tryParse(v) ?? 0;
            widget.onChanged(Money.fromDecimal(d));
          },
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: _quickAmounts
              .map((m) => ActionChip(
                    label: Text(Formatters.moneyFromCents(m.cents, withSymbol: false), style: const TextStyle(fontSize: 12)),
                    onPressed: () {
                      _controller.text = (m.cents / 100).toStringAsFixed(2);
                      widget.onChanged(m);
                    },
                  ))
              .toList(),
        ),
      ],
    );
  }
}

class _CustomerSelector extends ConsumerWidget {
  final bool required;
  const _CustomerSelector({required this.required});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customer = ref.watch(cartProvider).customer;
    return Material(
      color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final picked = await showCustomerPicker(context, allowCreate: true);
          if (picked != null && picked != CustomerPickerSheet.walkIn) {
            ref.read(cartProvider.notifier).setCustomer(picked);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(required && customer == null ? Icons.warning_amber_rounded : Icons.person_rounded,
                  size: 19, color: required && customer == null ? AppColors.warning : AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  customer == null
                      ? (required ? 'اختر العميل (مطلوب للبيع الآجل)' : 'عميل نقدي — اضغط لاختيار عميل')
                      : '${customer.name}${customer.phone != null ? ' · ${customer.phone}' : ''}',
                  style: TextStyle(fontSize: 12.5, fontWeight: customer == null ? FontWeight.w400 : FontWeight.w600),
                ),
              ),
              const Icon(Icons.chevron_left_rounded, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
