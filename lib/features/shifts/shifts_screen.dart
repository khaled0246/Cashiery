/// الورديات: فتح وردية برصيد افتتاحي، متابعة الكاش المتوقع، وإغلاق بجرد الكاش والفرق.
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

class ShiftsScreen extends ConsumerStatefulWidget {
  const ShiftsScreen({super.key});

  @override
  ConsumerState<ShiftsScreen> createState() => _ShiftsScreenState();
}

class _ShiftsScreenState extends ConsumerState<ShiftsScreen> {
  ({Money expected, Money salesCash, Money expenses})? _cash;

  @override
  void initState() {
    super.initState();
    _loadCash();
  }

  Future<void> _loadCash() async {
    final shift = ref.read(currentShiftProvider);
    if (shift == null) return;
    final summary = await ref.read(shiftRepoProvider).cashSummary(shift, ref.read(expenseRepoProvider));
    if (mounted) setState(() => _cash = summary);
  }

  Future<void> _openShift() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final controller = TextEditingController(text: '0');
    final currency = ref.read(currencyProvider);
    final opened = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('فتح وردية'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('أدخل رصيد النقدية الافتتاحي في الدرج:', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: InputDecoration(labelText: 'الرصيد الافتتاحي', suffixText: Formatters.currencySymbols[currency]),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              final amount = Money.fromDecimal(double.tryParse(controller.text) ?? 0);
              final shift = await ref.read(shiftRepoProvider).open(user: user, openingCash: amount);
              ref.read(currentShiftProvider.notifier).state = shift;
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('فتح الوردية'),
          ),
        ],
      ),
    );
    if (opened == true) {
      await _loadCash();
      if (mounted) showSnack(context, 'تم فتح الوردية ✓', success: true);
    }
  }

  Future<void> _closeShift(Shift shift) async {
    final currency = ref.read(currencyProvider);
    final cash = _cash ?? (expected: shift.openingCash, salesCash: const Money.zero(), expenses: const Money.zero());
    final controller = TextEditingController(text: (cash.expected.cents / 100).toStringAsFixed(2));

    final closed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final counted = Money.fromDecimal(double.tryParse(controller.text) ?? 0);
          final diff = counted - cash.expected;
          return AlertDialog(
            title: const Text('إغلاق الوردية'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _row('الرصيد الافتتاحي', Formatters.moneyFromCents(shift.openingCash.cents, currency: currency)),
                _row('مبيعات نقدية', Formatters.moneyFromCents(cash.salesCash.cents, currency: currency)),
                _row('مصروفات نقدية', '- ${Formatters.moneyFromCents(cash.expenses.cents, currency: currency)}'),
                const Divider(),
                _row('المتوقع في الدرج', Formatters.moneyFromCents(cash.expected.cents, currency: currency), bold: true),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: InputDecoration(labelText: 'الكاش الفعلي بالجرد', suffixText: Formatters.currencySymbols[currency]),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(
                      diff.isZero ? Icons.check_circle_rounded : (diff.isPositive ? Icons.add_circle_outline_rounded : Icons.remove_circle_outline_rounded),
                      size: 17,
                      color: diff.isZero ? AppColors.success : (diff.isPositive ? AppColors.info : AppColors.danger),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        diff.isZero
                            ? 'الدرج مطابق تمامًا ✓'
                            : 'الفرق: ${Formatters.moneyFromCents(diff.cents, currency: currency)} ${diff.isPositive ? '(زيادة)' : '(عجز)'}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: diff.isZero ? AppColors.success : (diff.isPositive ? AppColors.info : AppColors.danger),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () async {
                  await ref.read(shiftRepoProvider).close(
                        shiftId: shift.id,
                        countedCash: counted,
                        expectedCash: cash.expected,
                        salesCash: cash.salesCash,
                        note: diff.isZero ? null : 'فرق الجرد: ${(diff.cents / 100).toStringAsFixed(2)}',
                      );
                  ref.read(currentShiftProvider.notifier).state = null;
                  ref.invalidate(shiftsProvider);
                  if (ctx.mounted) Navigator.pop(ctx, true);
                },
                child: const Text('إغلاق الوردية'),
              ),
            ],
          );
        },
      ),
    );
    if (closed == true) {
      setState(() => _cash = null);
      if (mounted) showSnack(context, 'تم إغلاق الوردية وتسجيل الجرد ✓', success: true);
    }
  }

  /// تسجيل مصروف نقدي من داخل الوردية (يُخصم تلقائيًا من «المتوقع في الدرج»).
  Future<void> _addExpense() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final currency = ref.read(currencyProvider);
    final categories = await ref.read(expenseRepoProvider).categories();
    if (!mounted) return;
    if (categories.isEmpty) {
      showSnack(context, 'لا توجد تصنيفات مصروفات', error: true);
      return;
    }
    final amount = TextEditingController();
    final note = TextEditingController();
    var categoryId = categories.first.id;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('مصروف نقدي من الدرج'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                value: categoryId,
                decoration: const InputDecoration(labelText: 'التصنيف'),
                items: categories.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
                onChanged: (v) => setState(() => categoryId = v ?? categoryId),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: InputDecoration(
                  labelText: 'المبلغ',
                  suffixText: Formatters.currencySymbols[currency],
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: note,
                decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                try {
                  final m = Money.parse(amount.text);
                  if (!m.isPositive) throw ArgumentError('أدخل مبلغًا صحيحًا');
                  await ref.read(expenseRepoProvider).create(
                        categoryId: categoryId,
                        amount: m,
                        user: user,
                        note: note.text.trim().isEmpty ? null : note.text.trim(),
                      );
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) showSnack(ctx, '$e', error: true);
                }
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await _loadCash();
      ref.invalidate(dashboardProvider);
      ref.invalidate(reportExpensesProvider);
      if (mounted) showSnack(context, 'تم تسجيل المصروف وخصمه من الدرج ✓', success: true);
    }
  }

  Widget _row(String label, String value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Text(label, style: TextStyle(fontSize: bold ? 13 : 11.5, fontWeight: bold ? FontWeight.w700 : null)),
            const Spacer(),
            Text(value, style: TextStyle(fontSize: bold ? 13 : 11.5, fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final shift = ref.watch(currentShiftProvider);
    final history = ref.watch(shiftsProvider);
    final currency = ref.watch(currencyProvider);
    final shiftStats = ref.watch(shiftSummaryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('الورديات')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (shift == null)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.1), borderRadius: BorderRadius.circular(18)),
              child: Column(
                children: [
                  const Icon(Icons.schedule_rounded, size: 44, color: AppColors.warning),
                  const SizedBox(height: 10),
                  const Text('لا توجد وردية مفتوحة', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 4),
                  const Text('افتح وردية لتتبع الكاش والمبيعات بدقة، وجرد الدرج عند الإغلاق.',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _openShift,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('فتح وردية جديدة'),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryDark]),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.schedule_rounded, color: Colors.white, size: 20),
                      const SizedBox(width: 6),
                      const Text('وردية مفتوحة', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Text(
                        'من ${Formatters.time(shift.openedAt)}',
                        style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _Mini(label: 'الافتتاحي', value: Formatters.moneyFromCents(shift.openingCash.cents, withSymbol: false)),
                      const SizedBox(width: 20),
                      if (_cash != null) ...[
                        _Mini(label: 'مبيعات نقدية', value: Formatters.moneyFromCents(_cash!.salesCash.cents, withSymbol: false)),
                        const SizedBox(width: 20),
                        _Mini(label: 'المتوقع بالدرج', value: Formatters.moneyFromCents(_cash!.expected.cents, withSymbol: false)),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      // مصروف نقدي من الدرج (إيجار عربة، نقل، …) يُخصم من المتوقع فورًا
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white38),
                          ),
                          onPressed: _addExpense,
                          icon: const Icon(Icons.payments_outlined, size: 18),
                          label: const Text('مصروف نقدي'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: Colors.white.withOpacity(0.18)),
                          onPressed: () => _closeShift(shift),
                          icon: const Icon(Icons.lock_outline_rounded, size: 18),
                          label: const Text('إغلاق الوردية'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            shiftStats.when(
              data: (stats) => Row(
                children: [
                  Expanded(child: StatCard(label: 'عدد الفواتير', value: '${stats.count}', icon: Icons.receipt_long_rounded, compact: true)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatCard(
                      label: 'إجمالي المبيعات',
                      value: Formatters.moneyFromCents(stats.total.cents, currency: currency),
                      icon: Icons.trending_up_rounded,
                      compact: true,
                    ),
                  ),
                ],
              ),
              loading: () => const SizedBox(),
              error: (_, __) => const SizedBox(),
            ),
          ],
          const SizedBox(height: 20),
          const SectionTitle(title: 'سجل الورديات', icon: Icons.history_rounded),
          history.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => ErrorState(error: e),
            data: (shifts) => shifts.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: Text('لا يوجد سجل بعد', style: TextStyle(fontSize: 12, color: Colors.grey))),
                  )
                : Column(
                    children: shifts.map((s) {
                      final diff = s.difference?.cents ?? 0;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          title: Text('${s.userName} · ${Formatters.dateTime(s.openedAt)}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            s.isOpen
                                ? 'مفتوحة — رصيد ${Formatters.moneyFromCents(s.openingCash.cents, withSymbol: false)}'
                                : 'مغلقة ${s.closedAt != null ? Formatters.time(s.closedAt!) : ''} · '
                                    'متوقع ${Formatters.moneyFromCents(s.expectedCash?.cents ?? 0, withSymbol: false)} · '
                                    'جرد ${Formatters.moneyFromCents(s.closingCount?.cents ?? 0, withSymbol: false)}',
                            style: const TextStyle(fontSize: 10),
                          ),
                          trailing: s.isOpen
                              ? const Tag(text: 'مفتوحة', color: AppColors.success)
                              : Tag(
                                  text: diff == 0 ? 'مطابق' : (diff > 0 ? '+${diff ~/ 100}' : '${diff ~/ 100}'),
                                  color: diff == 0 ? AppColors.success : (diff > 0 ? AppColors.info : AppColors.danger),
                                ),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Mini extends StatelessWidget {
  final String label;
  final String value;
  const _Mini({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10)),
          Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
        ],
      );
}
