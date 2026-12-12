/// شاشة العملاء: قائمة + مديونيات + بحث + إضافة سريعة.
library;

import 'package:characters/characters.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';
import 'customer_detail_screen.dart';
import 'customer_form_sheet.dart';

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(customersProvider);
    final debtors = ref.watch(debtorsProvider);
    final currency = ref.watch(currencyProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: (v) => ref.read(customerQueryProvider.notifier).state = v,
                  decoration: const InputDecoration(
                    hintText: 'ابحث بالاسم أو الهاتف…',
                    prefixIcon: Icon(Icons.search_rounded),
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 52,
                height: 50,
                child: FilledButton(
                  style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () async {
                    final done = await showCustomerForm(context);
                    if (done) ref.invalidate(customersProvider);
                  },
                  child: const Icon(Icons.person_add_alt_1_rounded, size: 22),
                ),
              ),
            ],
          ),
        ),

        // إجمالي المديونيات
        debtors.maybeWhen(
          data: (list) {
            final total = list.fold<int>(0, (s, c) => s + c.balance.cents);
            if (total == 0) return const SizedBox.shrink();
            return Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.danger.withOpacity(0.08),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(Icons.account_balance_wallet_rounded, color: AppColors.danger, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('إجمالي المديونيات', style: TextStyle(fontSize: 11.5)),
                        Text(Formatters.moneyFromCents(total, currency: currency),
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      ],
                    ),
                  ),
                  Tag(text: '${list.length} عميل', color: AppColors.danger),
                ],
              ),
            );
          },
          orElse: () => const SizedBox.shrink(),
        ),

        Expanded(
          child: async.when(
            loading: () => const LoadingView(),
            error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(customersProvider)),
            data: (customers) {
              if (customers.isEmpty) {
                return EmptyState(
                  icon: Icons.people_outline_rounded,
                  title: _search.text.isEmpty ? 'لا يوجد عملاء بعد' : 'لا نتائج',
                  subtitle: _search.text.isEmpty
                      ? 'أضف عميلًا لتسجيل الفواتير الآجلة والمتابعة والتحصيل عبر واتساب.'
                      : 'جرّب كلمة بحث أخرى.',
                  actionLabel: _search.text.isEmpty ? 'إضافة عميل' : null,
                  onAction: _search.text.isEmpty
                      ? () async {
                          final done = await showCustomerForm(context);
                          if (done) ref.invalidate(customersProvider);
                        }
                      : null,
                );
              }
              return RefreshIndicator(
                onRefresh: () async => ref.invalidate(customersProvider),
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  itemCount: customers.length,
                  itemBuilder: (ctx, i) {
                    final c = customers[i];
                    return _CustomerTile(customer: c, currency: currency);
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CustomerTile extends ConsumerWidget {
  final Customer customer;
  final String currency;

  const _CustomerTile({required this.customer, required this.currency});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => CustomerDetailScreen(customerId: customer.id)),
          );
          ref.invalidate(customersProvider);
          ref.invalidate(debtorsProvider);
        },
        leading: CircleAvatar(
          radius: 20,
          backgroundColor: (customer.hasDebt ? AppColors.danger : AppColors.primary).withOpacity(0.12),
          child: Text(
            customer.name.trim().isEmpty ? '?' : customer.name.trim().characters.first,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: customer.hasDebt ? AppColors.danger : AppColors.primary,
            ),
          ),
        ),
        title: Text(customer.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
        subtitle: Text(
          customer.phone ?? 'بدون رقم',
          style: const TextStyle(fontSize: 11),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              Formatters.moneyFromCents(customer.balance.cents, currency: currency),
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: customer.hasDebt ? AppColors.danger : AppColors.success,
              ),
            ),
            Text(
              customer.balance.isNegative
                  ? 'رصيد دائن'
                  : customer.hasDebt
                      ? 'مديونية'
                      : 'مسدد',
              style: const TextStyle(fontSize: 10, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}
