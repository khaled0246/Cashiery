/// اختيار عميل سريع (لشاشة البيع) مع إضافة عميل جديد أو عميل نقدي.
library;

import 'package:characters/characters.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';
import 'customer_form_sheet.dart';

Future<Customer?> showCustomerPicker(BuildContext context, {bool allowCreate = true}) {
  return showModalBottomSheet<Customer>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => CustomerPickerSheet(allowCreate: allowCreate),
  );
}

class CustomerPickerSheet extends ConsumerStatefulWidget {
  const CustomerPickerSheet({super.key, this.allowCreate = true});
  final bool allowCreate;

  /// قيمة خاصة تُعاد عند اختيار "عميل نقدي".
  static final Customer walkIn = Customer(id: -1, name: 'عميل نقدي', createdAt: DateTime(2000));

  @override
  ConsumerState<CustomerPickerSheet> createState() => _CustomerPickerSheetState();
}

class _CustomerPickerSheetState extends ConsumerState<CustomerPickerSheet> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(customersProvider);
    final currency = ref.watch(currencyProvider);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      builder: (ctx, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Text('اختيار العميل', style: Theme.of(context).textTheme.titleLarge),
                const Spacer(),
                if (widget.allowCreate)
                  TextButton.icon(
                    onPressed: () async {
                      final ok = await showCustomerForm(context);
                      if (ok) {
                        ref.invalidate(customersProvider);
                        setState(() {});
                      }
                    },
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                    label: const Text('جديد'),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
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
          const SizedBox(height: 8),
          ListTile(
            leading: const CircleAvatar(
              backgroundColor: Color(0x1A6B7A74),
              child: Icon(Icons.payments_outlined, size: 19),
            ),
            title: const Text('عميل نقدي', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
            subtitle: const Text('بدون تسجيل بيانات', style: TextStyle(fontSize: 11)),
            onTap: () => Navigator.pop(context, CustomerPickerSheet.walkIn),
          ),
          const Divider(height: 1),
          Expanded(
            child: async.when(
              loading: () => const LoadingView(),
              error: (e, _) => ErrorState(error: e),
              data: (customers) => customers.isEmpty
                  ? EmptyState(
                      icon: Icons.people_outline_rounded,
                      title: 'لا يوجد عملاء',
                      subtitle: widget.allowCreate ? 'أضف عميلًا لتسجيل الفواتير الآجلة.' : null,
                      actionLabel: widget.allowCreate ? 'إضافة عميل' : null,
                      onAction: () async {
                        final ok = await showCustomerForm(context);
                        if (ok) ref.invalidate(customersProvider);
                      },
                    )
                  : ListView.builder(
                      controller: scroll,
                      itemCount: customers.length,
                      itemBuilder: (ctx, i) {
                        final c = customers[i];
                        return ListTile(
                          onTap: () => Navigator.pop(context, c),
                          leading: CircleAvatar(
                            radius: 18,
                            backgroundColor: (c.hasDebt ? AppColors.danger : AppColors.primary).withOpacity(0.12),
                            child: Text(
                              c.name.trim().isEmpty ? '?' : c.name.trim().characters.first,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                                color: c.hasDebt ? AppColors.danger : AppColors.primary,
                              ),
                            ),
                          ),
                          title: Text(c.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                          subtitle: Text(c.phone ?? 'بدون رقم', style: const TextStyle(fontSize: 11)),
                          trailing: c.balance.isPositive
                              ? Text(
                                  Formatters.moneyFromCents(c.balance.cents, currency: currency),
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.danger),
                                )
                              : const Icon(Icons.chevron_left_rounded, size: 16),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
