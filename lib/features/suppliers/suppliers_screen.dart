/// الموردون: قائمة، ديون، سداد، وكشف حساب.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/money.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';

class SuppliersScreen extends ConsumerWidget {
  const SuppliersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(suppliersProvider);
    final currency = ref.watch(currencyProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('الموردون'),
        actions: [
          IconButton(
            onPressed: () async {
              final done = await _addSupplier(context, ref);
              if (done) ref.invalidate(suppliersProvider);
            },
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(suppliersProvider)),
        data: (suppliers) => suppliers.isEmpty
            ? EmptyState(
                icon: Icons.local_shipping_outlined,
                title: 'لا يوجد موردون',
                subtitle: 'أضف موردًا لتسجيل فواتير الشراء وديون الموردين.',
                actionLabel: 'إضافة مورد',
                onAction: () async {
                  final done = await _addSupplier(context, ref);
                  if (done) ref.invalidate(suppliersProvider);
                },
              )
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: suppliers.length,
                itemBuilder: (ctx, i) {
                  final s = suppliers[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      onTap: () => _showSupplierDetail(context, ref, s),
                      leading: const CircleAvatar(
                        backgroundColor: Color(0x1A3D7EBF),
                        child: Icon(Icons.local_shipping_rounded, size: 19, color: AppColors.info),
                      ),
                      title: Text(s.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                      subtitle: Text(s.phone ?? 'بدون رقم', style: const TextStyle(fontSize: 11)),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            Formatters.moneyFromCents(s.balance.cents, currency: currency),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: s.balance.isPositive ? AppColors.danger : AppColors.success,
                            ),
                          ),
                          Text(s.balance.isPositive ? 'مستحق للمورد' : 'لا مستحقات',
                              style: const TextStyle(fontSize: 9.5, color: Colors.grey)),
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Future<bool> _addSupplier(BuildContext context, WidgetRef ref) async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('مورد جديد'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'اسم المورد')),
            const SizedBox(height: 10),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'الهاتف')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              if (name.text.trim().isEmpty) return;
              await ref.read(supplierRepoProvider).create(name.text.trim(), phone: phone.text.trim().isEmpty ? null : phone.text.trim());
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('إضافة'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _showSupplierDetail(BuildContext context, WidgetRef ref, Supplier supplier) async {
    final currency = ref.read(currencyProvider);
    final user = ref.read(currentUserProvider);
    final statement = await ref.read(supplierRepoProvider).statement(supplier.id);

    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (ctx, scroll) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(supplier.name, style: Theme.of(ctx).textTheme.titleLarge),
                  const Spacer(),
                  if (supplier.balance.isPositive)
                    FilledButton.tonal(
                      onPressed: () async {
                        final controller = TextEditingController(text: (supplier.balance.cents / 100).toStringAsFixed(2));
                        final paid = await showDialog<bool>(
                          context: ctx,
                          builder: (dctx) => AlertDialog(
                            title: const Text('سداد للمورد'),
                            content: TextField(
                              controller: controller,
                              autofocus: true,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: InputDecoration(
                                labelText: 'المبلغ',
                                suffixText: Formatters.currencySymbols[currency],
                              ),
                            ),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(dctx, false), child: const Text('إلغاء')),
                              FilledButton(
                                onPressed: () async {
                                  if (user != null) {
                                    await ref.read(supplierRepoProvider).paySupplier(
                                          supplierId: supplier.id,
                                          amount: Money.parse(controller.text),
                                          user: user,
                                          note: 'سداد دفعة',
                                        );
                                  }
                                  if (dctx.mounted) Navigator.pop(dctx, true);
                                },
                                child: const Text('سداد'),
                              ),
                            ],
                          ),
                        );
                        if (paid == true && ctx.mounted) {
                          Navigator.pop(ctx);
                          ref.invalidate(suppliersProvider);
                        }
                      },
                      child: const Text('سداد', style: TextStyle(fontSize: 12)),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text('المستحق: ${Formatters.moneyFromCents(supplier.balance.cents, currency: currency)}',
                  style: const TextStyle(fontSize: 12, color: AppColors.danger)),
              const Divider(height: 20),
              Expanded(
                child: statement.isEmpty
                    ? const EmptyState(icon: Icons.receipt_long_outlined, title: 'لا توجد حركات', subtitle: 'ستظهر هنا فواتير الشراء والمدفوعات.')
                    : ListView.builder(
                        controller: scroll,
                        itemCount: statement.length,
                        itemBuilder: (ctx, i) {
                          final e = statement[i];
                          final supplierOwes = e.credit.isPositive;
                          return ListTile(
                            dense: true,
                            leading: Icon(
                              supplierOwes ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                              size: 17,
                              color: supplierOwes ? AppColors.danger : AppColors.success,
                            ),
                            title: Text(e.description.isEmpty ? e.refType : e.description,
                                style: const TextStyle(fontSize: 12)),
                            subtitle: Text(Formatters.dateTime(e.createdAt), style: const TextStyle(fontSize: 10)),
                            trailing: Text(
                              Formatters.moneyFromCents((supplierOwes ? e.credit : e.debit).cents, withSymbol: false),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: supplierOwes ? AppColors.danger : AppColors.success,
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
