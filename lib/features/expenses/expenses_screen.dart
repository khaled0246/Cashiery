/// المصروفات: تسجيل يومي بتصنيف، قائمة بالفترة، وإجمالي.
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

class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  DateTime _from = DateTime.now().subtract(const Duration(days: 30));
  DateTime _to = DateTime.now().add(const Duration(days: 1));
  List<Expense> _expenses = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await ref.read(expenseRepoProvider).inRange(_from, _to);
    if (mounted) {
      setState(() {
        _expenses = list;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final total = _expenses.fold<int>(0, (s, e) => s + e.amount.cents);

    return Scaffold(
      appBar: AppBar(
        title: const Text('المصروفات'),
        actions: [
          IconButton(
            tooltip: 'تسجيل مصروف',
            onPressed: _addExpense,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF8A6BBE), Color(0xFF6A4C9C)]),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const Icon(Icons.receipt_long_rounded, color: Colors.white, size: 28),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('إجمالي المصروفات (30 يومًا)', style: TextStyle(color: Colors.white70, fontSize: 11.5)),
                    Text(Formatters.moneyFromCents(total, currency: currency),
                        style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                  ],
                ),
                const Spacer(),
                Text('${_expenses.length} مصروف', style: const TextStyle(color: Colors.white70, fontSize: 11)),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const LoadingView()
                : _expenses.isEmpty
                    ? EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'لا توجد مصروفات مسجلة',
                        subtitle: 'سجّل مصروفات المحل (إيجار، كهرباء، رواتب) لمعرفة صافي ربحك الحقيقي.',
                        actionLabel: 'تسجيل مصروف',
                        onAction: _addExpense,
                      )
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          itemCount: _expenses.length,
                          itemBuilder: (ctx, i) {
                            final e = _expenses[i];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 6),
                              child: ListTile(
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                leading: const CircleAvatar(
                                  backgroundColor: Color(0x1A8A6BBE),
                                  child: Icon(Icons.payments_outlined, size: 18, color: Color(0xFF8A6BBE)),
                                ),
                                title: Text(e.categoryName, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                                subtitle: Text(
                                  '${Formatters.dateTime(e.createdAt)}${(e.note ?? '').isNotEmpty ? ' · ${e.note}' : ''}',
                                  style: const TextStyle(fontSize: 10.5),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Text(
                                  Formatters.moneyFromCents(e.amount.cents, currency: currency),
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.danger),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addExpense,
        icon: const Icon(Icons.add_rounded),
        label: const Text('مصروف'),
      ),
    );
  }

  Future<void> _addExpense() async {
    final user = ref.read(currentUserProvider);
    final currency = ref.read(currencyProvider);
    if (user == null) return;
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
          title: const Text('تسجيل مصروف'),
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
      await _load();
      ref.invalidate(dashboardProvider);
      ref.invalidate(reportExpensesProvider);
      if (mounted) showSnack(context, 'تم تسجيل المصروف ✓', success: true);
    }
  }
}
