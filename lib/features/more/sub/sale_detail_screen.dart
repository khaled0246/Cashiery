/// تفاصيل الفاتورة: البنود، الأرقام، إعادة طباعة، إرسال واتساب، إلغاء، ومرتجع.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets.dart';
import '../../../domain/entities/models.dart';
import '../../pos/receipt_screen.dart';
import '../../printing/invoice_document.dart';
import '../../printing/invoice_pdf_service.dart';
import '../../returns/return_sheet.dart';

class SaleDetailScreen extends ConsumerStatefulWidget {
  const SaleDetailScreen({super.key, required this.saleId});
  final int saleId;

  @override
  ConsumerState<SaleDetailScreen> createState() => _SaleDetailScreenState();
}

class _SaleDetailScreenState extends ConsumerState<SaleDetailScreen> {
  SaleInvoice? _invoice;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final inv = await ref.read(saleRepoProvider).saleById(widget.saleId);
      if (mounted) setState(() => _invoice = inv);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final settings = ref.watch(storeSettingsProvider).valueOrNull ?? StoreSettings.defaults;
    final user = ref.watch(currentUserProvider);
    final inv = _invoice;

    return Scaffold(
      appBar: AppBar(
        title: Text(inv == null ? 'الفاتورة' : 'فاتورة ${inv.number}'),
        actions: [
          if (inv != null && inv.status == SaleStatus.completed && !inv.isReturn) ...[
            IconButton(
              tooltip: user?.role.canVoidSales == true ? 'إلغاء الفاتورة' : 'الإلغاء متاح للمالك والمدير فقط',
              onPressed: user?.role.canVoidSales == true ? () => _void(inv) : null,
              icon: Icon(Icons.block_rounded,
                  color: user?.role.canVoidSales == true ? AppColors.danger : Colors.grey),
            ),
          ],
        ],
      ),
      body: inv == null
          ? (_error != null ? ErrorState(error: _error!, onRetry: _load) : const LoadingView())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
              children: [
                if (inv.status == SaleStatus.voided)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(color: Colors.grey.withOpacity(0.15), borderRadius: BorderRadius.circular(12)),
                    child: const Row(
                      children: [
                        Icon(Icons.block_rounded, color: Colors.grey, size: 18),
                        SizedBox(width: 8),
                        Expanded(child: Text('هذه الفاتورة ملغاة — أُعيد المخزون وأُلغي أي مبلغ آجل.', style: TextStyle(fontSize: 12))),
                      ],
                    ),
                  ),
                _HeaderCard(invoice: inv, currency: currency),
                const SizedBox(height: 12),
                const SectionTitle(title: 'الأصناف', icon: Icons.list_alt_rounded),
                ...inv.items.map((item) => _ItemRow(item: item, currency: currency, showCost: user?.role.canSeeProfits ?? false)),
                const SizedBox(height: 12),
                _TotalsCard(invoice: inv, currency: currency, showCost: user?.role.canSeeProfits ?? false),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ReceiptScreen(invoice: inv, settings: settings),
                          ),
                        ),
                        icon: const Icon(Icons.print_rounded, size: 18),
                        label: const Text('طباعة / واتساب'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            final bytes = await PdfService.invoicePdf(
                              InvoiceDocument(invoice: inv, settings: settings),
                            );
                            await PdfService.sharePdf(bytes, '${inv.number}.pdf');
                          } catch (e) {
                            if (context.mounted) showSnack(context, 'تعذّر: $e', error: true);
                          }
                        },
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                        label: const Text('PDF'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (inv.status == SaleStatus.completed && !inv.isReturn)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: user?.role.canVoidSales == true ? AppColors.danger : Colors.grey,
                    ),
                    // المرتجع يتطلب صلاحية الإلغاء (مالك/مدير)
                    onPressed: user?.role.canVoidSales == true
                        ? () async {
                            final ok = await showReturnSheet(context, saleId: inv.id, onDone: _load);
                            if (ok) ref.invalidate(dashboardProvider);
                          }
                        : null,
                    icon: const Icon(Icons.assignment_return_rounded, size: 18),
                    label: const Text('عمل مرتجع'),
                  ),
                if ((inv.customerPhone ?? '').isNotEmpty && !inv.isReturn) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF128C4A)),
                    onPressed: () async {
                      try {
                        await ref.read(whatsappServiceProvider).openChat(
                              phone: inv.customerPhone!,
                              message: InvoiceDocument(invoice: inv, settings: settings).toWhatsappText(),
                              defaultCountry: settings.defaultCountryCode,
                            );
                      } catch (e) {
                        if (context.mounted) showSnack(context, '$e', error: true);
                      }
                    },
                    icon: const Icon(Icons.chat_rounded, size: 18),
                    label: const Text('إرسال نسخة للعميل'),
                  ),
                ],
              ],
            ),
    );
  }

  Future<void> _void(SaleInvoice inv) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final ok = await confirmDialog(
      context,
      title: 'إلغاء الفاتورة ${inv.number}',
      message: 'سيُعاد المخزون وتُلغى أي مبالغ آجلة. لا يمكن التراجع — يُسجَّل القيد في سجل التدقيق.',
      confirmLabel: 'إلغاء الفاتورة',
      danger: true,
    );
    if (!ok) return;
    try {
      await ref.read(saleRepoProvider).voidSale(saleId: inv.id, user: user);
      await _load();
      ref.invalidate(dashboardProvider);
      ref.invalidate(productListProvider);
      ref.invalidate(customersProvider);
      if (mounted) showSnack(context, 'تم إلغاء الفاتورة وإرجاع المخزون', success: true);
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }
}

class _HeaderCard extends StatelessWidget {
  final SaleInvoice invoice;
  final String currency;
  const _HeaderCard({required this.invoice, required this.currency});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(Formatters.moneyFromCents(invoice.total.cents, currency: currency),
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  Text(Formatters.dateTime(invoice.createdAt), style: const TextStyle(fontSize: 11, color: Colors.grey)),
                ],
              ),
              const Spacer(),
              Tag(
                text: invoice.status.arabic,
                color: invoice.status == SaleStatus.completed
                    ? (invoice.isReturn ? AppColors.danger : AppColors.success)
                    : Colors.grey,
                icon: invoice.status == SaleStatus.completed ? Icons.check_circle_outline_rounded : Icons.block_rounded,
              ),
            ],
          ),
          const Divider(height: 20),
          _Line('الكاشير', invoice.userName),
          if (invoice.customerName != null) _Line('العميل', invoice.customerName!),
          _Line('طريقة الدفع', invoice.paymentMethod.arabic),
          if (invoice.originalSaleId != null) _Line('مرتجع من', 'فاتورة #${invoice.originalSaleId}'),
          if ((invoice.note ?? '').isNotEmpty) _Line('ملاحظات', invoice.note!),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final String label;
  final String value;
  const _Line(this.label, this.value);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Text(label, style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
            const Spacer(),
            Flexible(
              child: Text(value,
                  textAlign: TextAlign.end,
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      );
}

class _ItemRow extends StatelessWidget {
  final SaleItem item;
  final String currency;
  final bool showCost;
  const _ItemRow({required this.item, required this.currency, required this.showCost});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.productName, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                Text(
                  '${Formatters.qty(item.qty.milli.abs())} ${item.unitName} × ${Formatters.moneyFromCents(item.unitPrice.cents, withSymbol: false)}',
                  style: const TextStyle(fontSize: 10.5, color: Colors.grey),
                ),
                if (showCost)
                  Text(
                    'تكلفة الوحدة المحفوظة: ${Formatters.moneyFromCents(item.unitCost.cents, withSymbol: false)} · '
                    'ربح: ${Formatters.moneyFromCents((item.total - item.costTotal).cents, withSymbol: false)}',
                    style: const TextStyle(fontSize: 9.5, color: AppColors.success),
                  ),
              ],
            ),
          ),
          Text(
            Formatters.moneyFromCents(item.total.cents, currency: currency),
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _TotalsCard extends StatelessWidget {
  final SaleInvoice invoice;
  final String currency;
  final bool showCost;

  const _TotalsCard({required this.invoice, required this.currency, required this.showCost});

  @override
  Widget build(BuildContext context) {
    Widget row(String l, String v, {bool bold = false, Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Text(l, style: TextStyle(fontSize: bold ? 14 : 12, fontWeight: bold ? FontWeight.w700 : null)),
              const Spacer(),
              Text(v,
                  style: TextStyle(
                    fontSize: bold ? 15 : 12,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                    color: color,
                  )),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          row('المجموع', Formatters.moneyFromCents(invoice.itemsSubtotal.cents, currency: currency)),
          if (invoice.discountTotal.cents > 0)
            row('الخصومات', Formatters.moneyFromCents(invoice.discountTotal.cents, currency: currency), color: AppColors.accent),
          if (invoice.taxAmount.cents > 0)
            row('الضريبة (${invoice.taxRate}%)', Formatters.moneyFromCents(invoice.taxAmount.cents, currency: currency)),
          const Divider(height: 14),
          row('الإجمالي', Formatters.moneyFromCents(invoice.total.cents, currency: currency), bold: true),
          row('المدفوع', Formatters.moneyFromCents(invoice.paid.cents, currency: currency)),
          if (invoice.change.cents > 0) row('الباقي', Formatters.moneyFromCents(invoice.change.cents, currency: currency)),
          if (invoice.due.cents > 0)
            row('المتبقي (آجل)', Formatters.moneyFromCents(invoice.due.cents, currency: currency), color: AppColors.danger, bold: true),
          if (showCost) ...[
            const Divider(height: 14),
            row('تكلفة البضاعة', Formatters.moneyFromCents(invoice.costTotal.cents, currency: currency)),
            row('صافي الربح', Formatters.moneyFromCents(invoice.grossProfit.cents, currency: currency),
                color: AppColors.success, bold: true),
          ],
        ],
      ),
    );
  }
}
