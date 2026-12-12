/// سجل المبيعات: فواتير مع بحث، تفاصيل، إعادة طباعة، إلغاء، ومرتجع.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets.dart';
import '../../../domain/entities/models.dart';
import 'sale_detail_screen.dart';

class SalesHistoryScreen extends ConsumerStatefulWidget {
  const SalesHistoryScreen({super.key});

  @override
  ConsumerState<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends ConsumerState<SalesHistoryScreen> {
  final _search = TextEditingController();
  List<SaleInvoice> _all = [];
  String _filter = 'all';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final invoices = await ref.read(saleRepoProvider).inRange(
          DateTime.now().subtract(const Duration(days: 365)),
          DateTime.now().add(const Duration(days: 1)),
        );
    if (mounted) {
      setState(() {
        _all = invoices;
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<SaleInvoice> get _filtered {
    final q = _search.text.trim().toLowerCase();
    return _all.where((i) {
      final matchesFilter = switch (_filter) {
        'sales' => !i.isReturn,
        'returns' => i.isReturn,
        'credit' => i.due.isPositive,
        'voided' => i.status == SaleStatus.voided,
        _ => true,
      };
      if (!matchesFilter) return false;
      if (q.isEmpty) return true;
      return i.number.toLowerCase().contains(q) ||
          (i.customerName ?? '').toLowerCase().contains(q) ||
          (i.customerPhone ?? '').contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final items = _filtered;
    final total = items.where((i) => i.status == SaleStatus.completed).fold<int>(0, (s, i) => s + i.total.cents);

    return Scaffold(
      appBar: AppBar(title: const Text('سجل المبيعات')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'ابحث برقم الفاتورة أو العميل…',
                prefixIcon: Icon(Icons.search_rounded),
                contentPadding: EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final f in [
                  ('all', 'الكل'),
                  ('sales', 'مبيعات'),
                  ('returns', 'مرتجعات'),
                  ('credit', 'آجل'),
                  ('voided', 'ملغاة'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: FilterChip(
                      label: Text(f.$2, style: const TextStyle(fontSize: 11.5)),
                      selected: _filter == f.$1,
                      onSelected: (_) => setState(() => _filter = f.$1),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Row(
              children: [
                Text('${items.length} فاتورة', style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
                const Spacer(),
                Text('الصافي: ${Formatters.moneyFromCents(total, currency: currency)}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const LoadingView()
                : RefreshIndicator(
                    onRefresh: _load,
                    child: items.isEmpty
                        ? const EmptyState(
                            icon: Icons.receipt_long_outlined,
                            title: 'لا توجد فواتير',
                            subtitle: 'كل عملية بيع تُسجَّل هنا تلقائيًا.',
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: items.length,
                            itemBuilder: (ctx, i) => _InvoiceTile(
                              invoice: items[i],
                              currency: currency,
                              onChanged: _load,
                            ),
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _InvoiceTile extends ConsumerWidget {
  final SaleInvoice invoice;
  final String currency;
  final Future<void> Function() onChanged;

  const _InvoiceTile({required this.invoice, required this.currency, required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final voided = invoice.status == SaleStatus.voided;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        onTap: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => SaleDetailScreen(saleId: invoice.id)));
          onChanged();
        },
        leading: CircleAvatar(
          radius: 19,
          backgroundColor: (voided
                  ? Colors.grey
                  : invoice.isReturn
                      ? AppColors.danger
                      : AppColors.primary)
              .withOpacity(0.13),
          child: Icon(
            voided
                ? Icons.block_rounded
                : invoice.isReturn
                    ? Icons.assignment_return_rounded
                    : Icons.receipt_rounded,
            size: 18,
            color: voided
                ? Colors.grey
                : invoice.isReturn
                    ? AppColors.danger
                    : AppColors.primary,
          ),
        ),
        title: Row(
          children: [
            Text(invoice.number, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
            const SizedBox(width: 6),
            if (invoice.isReturn) const Tag(text: 'مرتجع', color: AppColors.danger),
            if (voided) const Tag(text: 'ملغاة', color: Colors.grey),
          ],
        ),
        subtitle: Text(
          '${Formatters.dateTime(invoice.createdAt)}${invoice.customerName != null ? ' · ${invoice.customerName}' : ''}',
          style: const TextStyle(fontSize: 10.5),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              Formatters.moneyFromCents(invoice.total.cents, currency: currency),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: voided ? Colors.grey : (invoice.isReturn ? AppColors.danger : null),
                decoration: voided ? TextDecoration.lineThrough : null,
              ),
            ),
            Text(invoice.paymentMethod.arabic, style: const TextStyle(fontSize: 9.5, color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}
