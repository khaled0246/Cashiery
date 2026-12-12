/// تفاصيل العميل: الرصيد، كشف الحساب، تسجيل دفعة، واتساب (تذكير مديونية)، تعديل.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/money.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';
import '../printing/whatsapp_service.dart' show WhatsappService;
import 'customer_form_sheet.dart';

class CustomerDetailScreen extends ConsumerStatefulWidget {
  const CustomerDetailScreen({super.key, required this.customerId});
  final int customerId;

  @override
  ConsumerState<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends ConsumerState<CustomerDetailScreen> {
  Customer? _customer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await ref.read(customerRepoProvider).byId(widget.customerId);
    if (mounted) setState(() => _customer = c);
  }

  @override
  Widget build(BuildContext context) {
    final statement = ref.watch(customerStatementProvider(widget.customerId));
    final currency = ref.watch(currencyProvider);
    final settings = ref.watch(storeSettingsProvider).valueOrNull ?? StoreSettings.defaults;
    final c = _customer;

    return Scaffold(
      appBar: AppBar(
        title: Text(c?.name ?? 'العميل'),
        actions: [
          if (c != null)
            IconButton(
              tooltip: 'تعديل',
              onPressed: () async {
                final ok = await showCustomerForm(context, customer: c);
                if (ok) {
                  _load();
                  ref.invalidate(customerStatementProvider(widget.customerId));
                  ref.invalidate(customersProvider);
                }
              },
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: c == null
          ? const LoadingView()
          : RefreshIndicator(
              onRefresh: () async {
                await _load();
                ref.invalidate(customerStatementProvider(widget.customerId));
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                children: [
                  // بطاقة الرصيد
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: c.hasDebt
                            ? [AppColors.danger, const Color(0xFFB33B34)]
                            : [AppColors.primary, AppColors.primaryDark],
                        begin: AlignmentDirectional.topStart,
                        end: AlignmentDirectional.bottomEnd,
                      ),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(c.hasDebt ? 'المديونية الحالية' : (c.balance.isNegative ? 'رصيد دائن (دفعة مقدّمة)' : 'الحساب مسدد'),
                            style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                        const SizedBox(height: 4),
                        Text(
                          Formatters.moneyFromCents(c.balance.cents.abs(), currency: currency),
                          style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            if (c.phone != null)
                              _Chip(icon: Icons.phone_rounded, text: WhatsappServicePhone.format(c.phone!)),
                            if (c.creditLimit.isPositive) ...[
                              const SizedBox(width: 8),
                              _Chip(
                                icon: Icons.shield_outlined,
                                text: 'سقف ${Formatters.moneyFromCents(c.creditLimit.cents, withSymbol: false)}',
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // أزرار الإجراءات
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: c.balance.isPositive ? () => _recordPayment(c) : null,
                          icon: const Icon(Icons.payments_rounded, size: 18),
                          label: const Text('تسجيل دفعة'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF25D366).withOpacity(0.15),
                            foregroundColor: const Color(0xFF128C4A),
                            minimumSize: const Size(0, 54),
                          ),
                          onPressed: c.phone == null ? null : () => _sendReminder(c, settings),
                          icon: const Icon(Icons.chat_rounded, size: 18),
                          label: const Text('تذكير واتساب'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  const SectionTitle(title: 'كشف الحساب', icon: Icons.receipt_long_rounded),
                  statement.when(
                    loading: () => const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
                    error: (e, _) => ErrorState(error: e),
                    data: (entries) {
                      if (entries.isEmpty) {
                        return const _Hint(text: 'لا توجد حركات على الحساب بعد.');
                      }
                      var running = 0;
                      final rows = <Widget>[];
                      for (final e in entries) {
                        running += e.debit.cents - e.credit.cents;
                        rows.add(Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: (e.debit.isPositive ? AppColors.danger : AppColors.success).withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  e.debit.isPositive ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                                  size: 15,
                                  color: e.debit.isPositive ? AppColors.danger : AppColors.success,
                                ),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(e.description.isEmpty ? e.refType : e.description,
                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis),
                                    Text(Formatters.dateTime(e.createdAt),
                                        style: const TextStyle(fontSize: 10, color: Colors.grey)),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '${e.debit.isPositive ? '+' : '-'}${Formatters.moneyFromCents((e.debit.isPositive ? e.debit : e.credit).cents, withSymbol: false)}',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: e.debit.isPositive ? AppColors.danger : AppColors.success,
                                    ),
                                  ),
                                  Text('الرصيد ${Formatters.moneyFromCents(running, withSymbol: false)}',
                                      style: const TextStyle(fontSize: 9.5, color: Colors.grey)),
                                ],
                              ),
                            ],
                          ),
                        ));
                      }
                      return Column(children: rows);
                    },
                  ),
                ],
              ),
            ),
    );
  }

  Future<void> _recordPayment(Customer c) async {
    final controller = TextEditingController(text: (c.balance.cents / 100).toStringAsFixed(2));
    final currency = ref.read(currencyProvider);
    final user = ref.read(currentUserProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل دفعة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('المديونية الحالية: ${Formatters.moneyFromCents(c.balance.cents, currency: currency)}',
                style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              selectAllOnFocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'المبلغ المحصّل',
                suffixText: Formatters.currencySymbols[currency],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              try {
                final amount = Money.parse(controller.text);
                if (amount.cents <= 0) throw ArgumentError('أدخل مبلغًا صحيحًا');
                if (user == null) throw StateError('لا يوجد مستخدم');
                await ref.read(customerRepoProvider).recordPayment(
                      customerId: c.id,
                      amount: amount,
                      user: user,
                      note: 'تحصيل دفعة',
                    );
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                if (ctx.mounted) showSnack(ctx, '$e', error: true);
              }
            },
            child: const Text('تحصيل'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _load();
      ref.invalidate(customerStatementProvider(widget.customerId));
      ref.invalidate(customersProvider);
      ref.invalidate(debtorsProvider);
      ref.invalidate(dashboardProvider);
      if (mounted) showSnack(context, 'تم تسجيل الدفعة ✓', success: true);
    }
  }

  /// تذكير بالمديونية عبر واتساب — مع إمكانية تعديل نص الرسالة قبل الإرسال.
  Future<void> _sendReminder(Customer c, StoreSettings settings) async {
    final defaultText = 'مرحبًا ${c.name} 🌟\n'
        'تذكير ودّي بمديونية مستحقة لمتجر ${settings.storeName}\n'
        'المبلغ المتبقي: ${Formatters.moneyFromCents(c.balance.cents, currency: settings.currency)}\n'
        '${(settings.phone ?? '').isNotEmpty ? 'للاستفسار: ${settings.phone}\n' : ''}'
        'شكرًا لتعاملكم معنا.';
    final controller = TextEditingController(text: defaultText);
    final send = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تذكير بالمديونية'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                maxLines: 7,
                style: const TextStyle(fontSize: 12.5),
                decoration: const InputDecoration(labelText: 'نص الرسالة (قابل للتعديل)'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.phone_rounded, size: 14, color: Colors.grey),
                  const SizedBox(width: 4),
                  Text(WhatsappServicePhone.format(c.phone!), style: const TextStyle(fontSize: 11)),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await ref.read(whatsappServiceProvider).copyToClipboard(controller.text);
              if (ctx.mounted) {
                Navigator.pop(ctx, false);
                showSnack(context, 'تم نسخ الرسالة');
              }
            },
            child: const Text('نسخ'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('إرسال واتساب'),
          ),
        ],
      ),
    );
    if (send != true) return;
    try {
      await ref.read(whatsappServiceProvider).sendDebtReminder(
            customer: c,
            settings: settings,
            overrideMessage: controller.text,
          );
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Chip({required this.icon, required this.text});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: Colors.white.withOpacity(0.18), borderRadius: BorderRadius.circular(20)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: Colors.white),
            const SizedBox(width: 4),
            Text(text, style: const TextStyle(color: Colors.white, fontSize: 11)),
          ],
        ),
      );
}

class _Hint extends StatelessWidget {
  final String text;
  const _Hint({required this.text});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.info.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(Icons.info_outline_rounded, size: 17, color: AppColors.info),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 12))),
          ],
        ),
      );
}

/// مساعد لتنسيق الهاتف للعرض (بدون استيراد خدمة واتساب كاملة).
class WhatsappServicePhone {
  static String format(String phone) => '+${Validators.normalizePhone(phone)}';
}
