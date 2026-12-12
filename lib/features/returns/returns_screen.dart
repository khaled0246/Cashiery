/// المرتجعات: اختيار فاتورة أصلية (بالرقم أو من آخر الفواتير) ثم مرتجع كامل/جزئي.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';
import 'return_sheet.dart';

class ReturnsScreen extends ConsumerStatefulWidget {
  const ReturnsScreen({super.key});

  @override
  ConsumerState<ReturnsScreen> createState() => _ReturnsScreenState();
}

class _ReturnsScreenState extends ConsumerState<ReturnsScreen> {
  final _number = TextEditingController();
  List<SaleInvoice> _recent = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await ref.read(saleRepoProvider).inRange(
          DateTime.now().subtract(const Duration(days: 120)),
          DateTime.now().add(const Duration(days: 1)),
        );
    if (mounted) {
      setState(() {
        _recent = list.where((i) => !i.isReturn && i.status == SaleStatus.completed).toList();
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _findByNumber() async {
    final q = _number.text.trim();
    if (q.isEmpty) return;
    final match = _recent.firstWhere(
      (i) => i.number.toLowerCase() == q.toLowerCase() || i.number.toLowerCase() == 'inv-${q.padLeft(6, '0')}',
      orElse: () => _recent.firstWhere((i) => i.number.contains(q), orElse: () => throw StateError('')),
    );
    if (match.id > 0) {
      await _openReturn(match);
    }
  }

  Future<void> _openReturn(SaleInvoice inv) async {
    final allowed = ref.read(currentUserProvider)?.role.canVoidSales ?? false;
    final done = await showReturnSheet(context, saleId: inv.id, onDone: _load, allowed: allowed);
    if (done) ref.invalidate(dashboardProvider);
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('المرتجعات')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _number,
                    onSubmitted: (_) => _findByNumber(),
                    decoration: const InputDecoration(
                      hintText: 'أدخل رقم الفاتورة (مثال: 12 أو INV-000012)',
                      prefixIcon: Icon(Icons.tag_rounded),
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 50,
                  width: 52,
                  child: FilledButton(
                    style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () async {
                      try {
                        await _findByNumber();
                      } catch (_) {
                        if (mounted) showSnack(context, 'لم يتم العثور على فاتورة بهذا الرقم', error: true);
                      }
                    },
                    child: const Icon(Icons.search_rounded),
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Text('آخر الفواتير القابلة للمرتجع', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const LoadingView()
                : _recent.isEmpty
                    ? const EmptyState(
                        icon: Icons.assignment_return_outlined,
                        title: 'لا توجد فواتير للمرتجع',
                        subtitle: 'ستظهر هنا كل الفواتير المكتملة في آخر 120 يومًا.',
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: _recent.length,
                        itemBuilder: (ctx, i) {
                          final inv = _recent[i];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 6),
                            child: ListTile(
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              onTap: () => _openReturn(inv),
                              leading: const CircleAvatar(
                                backgroundColor: Color(0x1AD5534B),
                                child: Icon(Icons.assignment_return_rounded, size: 18, color: AppColors.danger),
                              ),
                              title: Text(inv.number, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                              subtitle: Text(
                                '${Formatters.dateTime(inv.createdAt)}${inv.customerName != null ? ' · ${inv.customerName}' : ''}',
                                style: const TextStyle(fontSize: 10.5),
                              ),
                              trailing: Text(
                                Formatters.moneyFromCents(inv.total.cents, currency: currency),
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
