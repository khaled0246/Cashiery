/// ورقة إنشاء مرتجع: اختيار البنود والكميات، إعادة للمخزون، وسداد نقدي/تخفيض آجل.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/money.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';

Future<bool> showReturnSheet(
  BuildContext context, {
  required int saleId,
  Future<void> Function()? onDone,
  /// يُمرَّر دور المستخدم الحالي؛ المرتجع مسموح للمالك والمدير فقط.
  bool allowed = true,
}) async {
  if (!allowed) {
    showSnack(context, 'المرتجعات متاحة للمالك والمدير فقط.', error: true);
    return false;
  }
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => ReturnSheet(saleId: saleId, onDone: onDone),
  );
  return result ?? false;
}

class ReturnSheet extends ConsumerStatefulWidget {
  const ReturnSheet({super.key, required this.saleId, this.onDone});
  final int saleId;
  final Future<void> Function()? onDone;

  @override
  ConsumerState<ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends ConsumerState<ReturnSheet> {
  SaleInvoice? _sale;
  final Map<int, int> _qty = {}; // saleItemId -> milli
  bool _restock = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sale = await ref.read(saleRepoProvider).saleById(widget.saleId);
    if (mounted) setState(() => _sale = sale);
  }

  int _returnedMilli(SaleItem item) {
    // الكمية القابلة للمرتجع = كمية البند (لا نتحقق من مرتجعات سابقة هنا بدقة؛
    // الخادم/المستودع يمنع تجاوز الإجمالي)
    return item.qty.milli;
  }

  Money get _total {
    final sale = _sale;
    if (sale == null) return const Money.zero();
    var sum = 0;
    for (final item in sale.items) {
      final q = _qty[item.id ?? 0] ?? 0;
      if (q <= 0) continue;
      sum += (item.total.cents * q / item.qty.milli).round();
    }
    return Money(sum);
  }

  Future<void> _submit() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    if (_qty.values.every((q) => q <= 0)) {
      showSnack(context, 'اختر كمية لصنف واحد على الأقل', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final ret = await ref.read(saleRepoProvider).createReturn(
            saleId: widget.saleId,
            returnQtyBySaleItemId: Map.fromEntries(_qty.entries.where((e) => e.value > 0)),
            user: user,
            restock: _restock,
          );
      ref.invalidate(dashboardProvider);
      ref.invalidate(productListProvider);
      ref.invalidate(customersProvider);
      await widget.onDone?.call();
      if (mounted) {
        Navigator.pop(context, true);
        showSnack(context, 'تم تسجيل المرتجع ${ret.number} بمبلغ ${Formatters.moneyFromCents(ret.total.cents.abs())}', success: true);
      }
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sale = _sale;
    final currency = ref.watch(currencyProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final total = _total;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkBg : AppColors.lightBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                const Icon(Icons.assignment_return_rounded, color: AppColors.danger),
                const SizedBox(width: 8),
                Text('مرتجع — ${sale?.number ?? ''}', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
              ],
            ),
          ),
          if (sale == null)
            const Padding(padding: EdgeInsets.all(30), child: LoadingView())
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [
                  Text('حدّد الكميات المرتجعة (كل بند على حدة):',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                  const SizedBox(height: 8),
                  ...sale.items.map((item) {
                    final itemId = item.id ?? 0;
                    final q = _qty[itemId] ?? 0;
                    final maxQty = _returnedMilli(item);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.darkSurface : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(item.productName,
                                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                              ),
                              Text(Formatters.moneyFromCents(item.total.cents, currency: currency),
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text('تم بيع: ${Formatters.qty(maxQty)} ${item.unitName}',
                              style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              _StepBtn(
                                icon: Icons.remove_rounded,
                                onTap: () => setState(() => _qty[itemId] = (q - (q >= 1000 ? 1000 : q)).clamp(0, maxQty)),
                              ),
                              Container(
                                width: 70,
                                alignment: Alignment.center,
                                child: Text(Formatters.qty(q), style: const TextStyle(fontWeight: FontWeight.w800)),
                              ),
                              _StepBtn(
                                icon: Icons.add_rounded,
                                onTap: () => setState(() {
                                  final next = q == 0 ? (1000 > maxQty ? maxQty : 1000) : q + 1000;
                                  _qty[itemId] = next.clamp(0, maxQty);
                                }),
                              ),
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: () => setState(() => _qty[itemId] = maxQty),
                                child: const Text('الكل', style: TextStyle(fontSize: 11.5)),
                              ),
                              const Spacer(),
                              if (q > 0)
                                Text(
                                  '${Formatters.moneyFromCents((item.total.cents * q / item.qty.milli).round(), currency: currency)}',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.danger),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _restock,
                    onChanged: (v) => setState(() => _restock = v),
                    title: const Text('إعادة الكميات للمخزون', style: TextStyle(fontSize: 13)),
                    subtitle: const Text('أوقفها إذا كان المنتج تالفًا ولا يصلح للبيع.', style: TextStyle(fontSize: 10.5)),
                  ),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.danger.withOpacity(0.08), borderRadius: BorderRadius.circular(12)),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline_rounded, size: 17, color: AppColors.danger),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            sale.due.isPositive
                                ? 'سيتم أولًا خصم المرتجع من مديونية العميل، والباقي يُرد نقدًا.'
                                : 'سيُسجَّل المرتجع كمبلغ مُرد نقدًا ويُعدّل صافي الربح.',
                            style: const TextStyle(fontSize: 11, height: 1.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (sale != null)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface : Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('إجمالي المرتجع', style: TextStyle(fontSize: 10.5, color: Colors.grey)),
                        Text(Formatters.moneyFromCents(total.cents, currency: currency),
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.danger)),
                      ],
                    ),
                    const Spacer(),
                    SizedBox(
                      height: 50,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                        onPressed: (_saving || total.cents <= 0) ? null : _submit,
                        icon: _saving
                            ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.check_rounded, size: 19),
                        label: const Text('تأكيد المرتجع'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StepBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _StepBtn({required this.icon, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.danger.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: SizedBox(width: 34, height: 34, child: Icon(icon, size: 18, color: AppColors.danger)),
        ),
      );
}
