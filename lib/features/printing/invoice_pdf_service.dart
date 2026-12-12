/// توليد فاتورة PDF (عربية RTL) للمشاركة على واتساب أو الطباعة،
/// وتقارير PDF (مبيعات/أرباح/مخزون/عملاء/مصروفات).
library;

import 'dart:typed_data';

import 'package:flutter/services.dart' show ByteData, rootBundle;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/utils/formatters.dart';
import '../../domain/entities/models.dart';
import '../../domain/usecases/analytics.dart';
import 'invoice_document.dart';

class PdfService {
  static pw.Font? _regular;
  static pw.Font? _bold;

  /// تحميل خط Tajawal المضمَّن مع التطبيق (assets) — يعمل بدون إنترنت،
  /// ويضمن تشكيل العربية بشكل صحيح داخل PDF.
  static Future<void> _ensureFonts() async {
    if (_regular != null && _bold != null) return;
    _regular = pw.Font.ttf(await _loadAsset('assets/fonts/Tajawal-Regular.ttf'));
    _bold = pw.Font.ttf(await _loadAsset('assets/fonts/Tajawal-Bold.ttf'));
  }

  static Future<ByteData> _loadAsset(String path) async {
    final data = await rootBundle.load(path);
    return data;
  }

  static pw.ThemeData get _theme => pw.ThemeData.withFont(base: _regular, bold: _bold);

  static String _m(int cents, String currency) => Formatters.moneyFromCents(cents, currency: currency);
  static String _q(int milli) => Formatters.qty(milli);

  /// فاتورة PDF كاملة.
  static Future<Uint8List> invoicePdf(InvoiceDocument doc) async {
    await _ensureFonts();
    final inv = doc.invoice;
    final s = doc.settings;
    final pdf = pw.Document(title: 'فاتورة ${inv.number}', theme: _theme);

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(20),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            // رأس
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Text(s.storeName, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
                  if ((s.address ?? '').isNotEmpty) pw.Text(s.address!, style: const pw.TextStyle(fontSize: 9)),
                  if ((s.phone ?? '').isNotEmpty) pw.Text('ت: ${s.phone}', style: const pw.TextStyle(fontSize: 9)),
                ]),
                pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
                  pw.Text('فاتورة ${inv.isReturn ? 'مرتجع' : 'بيع'}', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                  pw.Text('رقم: ${inv.number}', style: const pw.TextStyle(fontSize: 10)),
                  pw.Text(Formatters.dateTime(inv.createdAt), style: const pw.TextStyle(fontSize: 9)),
                ]),
              ],
            ),
            pw.SizedBox(height: 8),
            pw.Divider(),
            pw.SizedBox(height: 4),
            if ((inv.customerName ?? '').isNotEmpty)
              pw.Text('العميل: ${inv.customerName}  ${inv.customerPhone ?? ''}', style: const pw.TextStyle(fontSize: 10)),
            pw.Text('الكاشير: ${inv.userName}', style: const pw.TextStyle(fontSize: 10)),
            pw.SizedBox(height: 8),

            // جدول البنود
            pw.TableHelper.fromTextArray(
              headers: ['الصنف', 'الكمية', 'السعر', 'الإجمالي'],
              data: inv.items
                  .map((i) => [
                        i.productName,
                        _q(i.qty.milli.abs()),
                        _m(i.unitPrice.cents, s.currency),
                        _m(i.total.cents.abs(), s.currency),
                      ])
                  .toList(),
              headerStyle: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
              cellStyle: const pw.TextStyle(fontSize: 9.5),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
              cellAlignment: pw.Alignment.centerRight,
              headerAlignment: pw.Alignment.centerRight,
              border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
            ),
            pw.SizedBox(height: 10),

            // الإجماليات
            pw.Align(
              alignment: pw.Alignment.centerLeft,
              child: pw.SizedBox(
                width: 220,
                child: pw.Column(children: [
                  _row('المجموع', _m(inv.itemsSubtotal.cents, s.currency)),
                  if (inv.discountTotal.cents > 0) _row('الخصم', '- ${_m(inv.discountTotal.cents, s.currency)}'),
                  if (inv.taxAmount.cents != 0) _row('الضريبة', _m(inv.taxAmount.cents, s.currency)),
                  pw.Divider(),
                  _row('الإجمالي', _m(inv.total.cents.abs(), s.currency), bold: true),
                  _row('المدفوع', _m(inv.paid.cents.abs(), s.currency)),
                  if (inv.change.cents > 0) _row('الباقي', _m(inv.change.cents, s.currency)),
                  if (inv.due.cents > 0) _row('المتبقي (آجل)', _m(inv.due.cents, s.currency), bold: true),
                ]),
              ),
            ),
            pw.Spacer(),
            pw.Center(
              child: pw.Column(children: [
                pw.Text(s.invoiceFooter, style: const pw.TextStyle(fontSize: 10)),
                pw.SizedBox(height: 4),
                pw.Text('Cashiery', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
              ]),
            ),
          ],
        ),
      ),
    );
    return pdf.save();
  }

  static pw.Widget _row(String label, String value, {bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(label, style: pw.TextStyle(fontSize: 10, fontWeight: bold ? pw.FontWeight.bold : null)),
            pw.Text(value, style: pw.TextStyle(fontSize: 10, fontWeight: bold ? pw.FontWeight.bold : null)),
          ],
        ),
      );

  /// تقرير عام: عنوان + ملخص أرقام + جدول + إجماليات.
  static Future<Uint8List> reportPdf({
    required String title,
    required StoreSettings settings,
    required List<({String label, String value})> summary,
    required List<String> headers,
    required List<List<String>> rows,
    required DateTime from,
    required DateTime to,
    String? footerNote,
  }) async {
    await _ensureFonts();
    final pdf = pw.Document(title: title, theme: _theme);
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(24),
        header: (ctx) => pw.Column(children: [
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text(settings.storeName, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
            pw.Text(Formatters.dateTime(DateTime.now()), style: const pw.TextStyle(fontSize: 9)),
          ]),
          pw.SizedBox(height: 2),
          pw.Text(title, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.Text('من ${Formatters.date(from)} إلى ${Formatters.date(to)}', style: const pw.TextStyle(fontSize: 9)),
          pw.SizedBox(height: 4),
          pw.Divider(),
        ]),
        footer: (ctx) => pw.Center(
          child: pw.Text(
            'صفحة ${ctx.pageNumber} من ${ctx.pagesCount} — تم إنشاؤه بواسطة Cashiery',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          ),
        ),
        build: (ctx) => [
          pw.Wrap(
            spacing: 8,
            runSpacing: 8,
            children: summary
                .map((e) => pw.Container(
                      width: 160,
                      padding: const pw.EdgeInsets.all(8),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: PdfColors.grey400),
                        borderRadius: pw.BorderRadius.circular(6),
                      ),
                      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                        pw.Text(e.label, style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                        pw.SizedBox(height: 2),
                        pw.Text(e.value, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                      ]),
                    ))
                .toList(),
          ),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: rows,
            headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            cellAlignment: pw.Alignment.centerRight,
            headerAlignment: pw.Alignment.centerRight,
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.3),
          ),
          if ((footerNote ?? '').isNotEmpty) pw.SizedBox(height: 10),
          if ((footerNote ?? '').isNotEmpty) pw.Text(footerNote!, style: const pw.TextStyle(fontSize: 9)),
        ],
      ),
    );
    return pdf.save();
  }

  /// تقرير المبيعات/الأرباح لفترة.
  static Future<Uint8List> salesReportPdf({
    required List<SaleInvoice> invoices,
    required List<Expense> expenses,
    required DateTime from,
    required DateTime to,
    required StoreSettings settings,
  }) async {
    final stats = Analytics.periodStats(invoices: invoices, expenses: expenses, from: from, to: to);
    final cur = settings.currency;
    return reportPdf(
      title: 'تقرير المبيعات والأرباح',
      settings: settings,
      from: from,
      to: to,
      summary: [
        (label: 'إجمالي المبيعات', value: _m(stats.sales.cents, cur)),
        (label: 'تكلفة البضاعة', value: _m(stats.cost.cents, cur)),
        (label: 'الخصومات', value: _m(stats.discounts.cents, cur)),
        (label: 'الضريبة', value: _m(stats.tax.cents, cur)),
        (label: 'المصروفات', value: _m(stats.expenses.cents, cur)),
        (label: 'صافي الربح', value: _m(stats.netProfit.cents, cur)),
        (label: 'عدد الفواتير', value: '${stats.invoiceCount}'),
        (label: 'متوسط الفاتورة', value: _m(stats.averageInvoice.cents, cur)),
      ],
      headers: ['التاريخ', 'الفاتورة', 'الإجمالي', 'الضريبة', 'المدفوع', 'المتبقي', 'طريقة الدفع'],
      rows: invoices
          .where((i) => i.status == SaleStatus.completed)
          .map((i) => [
                Formatters.dateTime(i.createdAt),
                i.number,
                _m(i.total.cents, cur),
                _m(i.taxAmount.cents, cur),
                _m(i.paid.cents, cur),
                _m(i.due.cents, cur),
                i.paymentMethod.arabic,
              ])
          .toList(),
    );
  }

  /// تقرير المخزون.
  static Future<Uint8List> inventoryReportPdf({
    required List<Product> products,
    required StoreSettings settings,
  }) async {
    final cur = settings.currency;
    final inv = Analytics.inventoryValue(products);
    return reportPdf(
      title: 'تقرير المخزون',
      settings: settings,
      from: DateTime.now().subtract(const Duration(days: 1)),
      to: DateTime.now(),
      summary: [
        (label: 'عدد المنتجات', value: '${inv.itemCount}'),
        (label: 'قيمة التكلفة', value: _m(inv.atCost.cents, cur)),
        (label: 'قيمة البيع', value: _m(inv.atSale.cents, cur)),
        (label: 'مخزون منخفض', value: '${inv.lowStockCount}'),
        (label: 'نفد المخزون', value: '${inv.outOfStockCount}'),
      ],
      headers: ['المنتج', 'الباركود', 'الكمية', 'الوحدة', 'التكلفة', 'سعر البيع', 'قيمة التكلفة'],
      rows: products
          .map((p) => [
                p.name,
                p.effectiveBarcode ?? '',
                _q(p.stockQty.milli),
                p.unit.arabic,
                _m(p.costPrice.cents, cur),
                _m(p.salePrice.cents, cur),
                _m(p.stockValueAtCost.cents, cur),
              ])
          .toList(),
    );
  }

  /// تقرير العملاء (المديونيات).
  static Future<Uint8List> customersReportPdf({
    required List<Customer> customers,
    required StoreSettings settings,
  }) async {
    final cur = settings.currency;
    final r = Analytics.receivables(customers);
    return reportPdf(
      title: 'تقرير العملاء والمديونيات',
      settings: settings,
      from: DateTime.now().subtract(const Duration(days: 1)),
      to: DateTime.now(),
      summary: [
        (label: 'إجمالي المديونية', value: _m(r.total.cents, cur)),
        (label: 'عدد المدينين', value: '${r.sorted.length}'),
      ],
      headers: ['العميل', 'الهاتف', 'المديونية', 'سقف الائتمان'],
      rows: r.sorted
          .map((c) => [c.name, c.phone ?? '', _m(c.balance.cents, cur), _m(c.creditLimit.cents, cur)])
          .toList(),
    );
  }

  /// مشاركة/طباعة PDF عبر نظام المشاركة.
  static Future<void> sharePdf(Uint8List bytes, String filename) async {
    await Printing.sharePdf(bytes: bytes, filename: filename);
  }
}
