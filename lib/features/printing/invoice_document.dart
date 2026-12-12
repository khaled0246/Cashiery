/// بناء "وثيقة" الفاتورة: بلوكات إيصال حراري + قالب PDF + نص واتساب.
/// يستخدم مصدر بيانات واحد (SaleInvoice + StoreSettings) لضمان تطابق الأرقام.
library;

import 'package:flutter/painting.dart' show FontWeight, TextAlign;

import '../../core/utils/formatters.dart';
import '../../domain/entities/models.dart';
import 'receipt_renderer.dart';

class InvoiceDocument {
  final SaleInvoice invoice;
  final StoreSettings settings;
  final String cashierName;

  const InvoiceDocument({
    required this.invoice,
    required this.settings,
    this.cashierName = '',
  });

  String _m(int cents) => Formatters.moneyFromCents(cents, withSymbol: false, currency: settings.currency);
  String get _symbol => Formatters.currencySymbols[settings.currency] ?? settings.currency;
  String _q(int milli) => Formatters.qty(milli, trimZeros: true);

  /// أسطر الفاتورة كبلوكات (للطباعة الحرارية).
  List<ReceiptBlock> toThermalBlocks() {
    final b = <ReceiptBlock>[];

    b.add(TextBlock(settings.storeName, fontSize: 15, weight: FontWeight.w800, spaceAfter: 1));
    if (settings.invoiceHeader.trim().isNotEmpty) {
      b.add(TextBlock(settings.invoiceHeader, fontSize: 9.5));
    }
    if ((settings.address ?? '').isNotEmpty) b.add(TextBlock(settings.address!, fontSize: 9));
    if ((settings.phone ?? '').isNotEmpty) b.add(TextBlock('تليفون: ${settings.phone}', fontSize: 9, spaceAfter: 4));
    b.add(const DividerBlock(char: '='));

    b.add(PairBlock('فاتورة: ${invoice.number}', Formatters.date(invoice.createdAt), fontSize: 10));
    b.add(PairBlock('الكاشير: ${invoice.userName}', Formatters.time(invoice.createdAt), fontSize: 10));
    if ((invoice.customerName ?? '').isNotEmpty) {
      b.add(PairBlock('العميل: ${invoice.customerName}', invoice.customerPhone ?? '', fontSize: 10));
    }
    b.add(const DividerBlock());

    // رؤوس الأعمدة
    b.add(const ItemRowBlock(name: 'الصنف', qty: 'كمية', price: 'سعر', total: 'إجمالي', fontSize: 9.5));

    for (final item in invoice.items) {
      b.add(ItemRowBlock(
        name: item.productName,
        qty: _q(item.qty.milli.abs()),
        price: _m(item.unitPrice.cents),
        total: _m(item.total.cents.abs()),
      ));
      final discount = item.total - item.gross;
      if (discount.cents > 0) {
        b.add(TextBlock('(-) خصم بند: ${_m(discount.cents)} $_symbol', fontSize: 9, align: TextAlign.left));
      }
    }
    b.add(const DividerBlock());

    final itemsTotal = invoice.items.fold<int>(0, (s, i) => s + i.total.abs().cents);
    b.add(PairBlock('المجموع', '${_m(itemsTotal)} $_symbol', fontSize: 10.5));
    if (invoice.discountTotal.cents > 0) {
      b.add(PairBlock('الخصم', '${_m(invoice.discountTotal.cents)} $_symbol', fontSize: 10.5));
    }
    if (invoice.taxAmount.cents != 0) {
      b.add(PairBlock('الضريبة (${invoice.taxRate}%)', '${_m(invoice.taxAmount.cents.abs())} $_symbol', fontSize: 10.5));
    }
    b.add(PairBlock('الإجمالي', '${_m(invoice.total.cents.abs())} $_symbol', fontSize: 14, weight: FontWeight.w800, spaceBefore: 3));
    if (invoice.isReturn) {
      b.add(TextBlock('(مبلغ مرتجع)', fontSize: 9));
    }
    b.add(PairBlock('المدفوع', '${_m(invoice.paid.cents.abs())} $_symbol', fontSize: 10.5));
    if (invoice.change.cents > 0) {
      b.add(PairBlock('الباقي', '${_m(invoice.change.cents)} $_symbol', fontSize: 10.5));
    }
    if (invoice.due.cents > 0) {
      b.add(PairBlock('المتبقي (آجل)', '${_m(invoice.due.cents)} $_symbol', fontSize: 11, weight: FontWeight.w800));
    }
    b.add(PairBlock('طريقة الدفع', invoice.paymentMethod.arabic, fontSize: 10));

    b.add(const DividerBlock());
    if (settings.invoiceFooter.trim().isNotEmpty) {
      b.add(TextBlock(settings.invoiceFooter, fontSize: 10.5, weight: FontWeight.w600, spaceBefore: 2));
    }
    b.add(TextBlock(invoice.isReturn ? 'تم إرجاع قيمة المرتجع' : 'شكرًا لزيارتكم', fontSize: 8));
    b.add(TextBlock('Cashiery', fontSize: 8));
    return b;
  }

  /// النص المُرسل على واتساب (قابل للتعديل عبر القالب).
  String toWhatsappText() {
    final total = _m(invoice.total.cents.abs());
    final paid = _m(invoice.paid.cents.abs());
    final due = _m(invoice.due.cents);
    final text = settings.whatsappTemplate
        .replaceAll('{store}', settings.storeName)
        .replaceAll('{customer}', invoice.customerName ?? 'عميلنا العزيز')
        .replaceAll('{invoice}', invoice.number)
        .replaceAll('{total}', '$total $_symbol')
        .replaceAll('{paid}', '$paid $_symbol')
        .replaceAll('{due}', '$due $_symbol')
        .replaceAll('{date}', Formatters.dateTime(invoice.createdAt))
        .replaceAll('\\n', '\n');
    final lines = StringBuffer(text);
    // تفاصيل الأصناف (تظهر في نص واتساب للتوضيح)
    if (invoice.items.isNotEmpty) {
      lines.write('\n\n— تفاصيل الأصناف —');
      for (final i in invoice.items.take(15)) {
        lines.write('\n• ${i.productName} × ${_q(i.qty.milli.abs())} = ${_m(i.total.cents.abs())} $_symbol');
      }
      if (invoice.items.length > 15) lines.write('\n…');
    }
    if ((settings.phone ?? '').isNotEmpty) {
      lines.write('\n\n${settings.storeName} — ${settings.phone}');
    }
    return lines.toString();
  }

  /// تذكير بالمديونية لعميل.
  static String debtReminderText({
    required StoreSettings settings,
    required Customer customer,
  }) {
    final amount = Formatters.moneyFromCents(customer.balance.cents, currency: settings.currency);
    return 'مرحبًا ${customer.name} 🌟\n'
        'تذكير ودّي بمديونية مستحقة لمتجر ${settings.storeName}\n'
        'المبلغ المتبقي: $amount\n'
        '${(settings.phone ?? '').isNotEmpty ? 'للاستفسار: ${settings.phone}' : ''}\n'
        'شكرًا لتعاملكم معنا.';
  }
}
