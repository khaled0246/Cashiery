/// شاشة ما بعد البيع: طباعة، إرسال واتساب، معاينة الفاتورة، وبيع جديد.
/// هذا هو المسار السريع: المسح → الدفع → (طباعة/واتساب) في أقل من 3 ضغطات.
library;

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';
import '../printing/invoice_pdf_service.dart';
import '../printing/printer_setup_screen.dart';
import '../printing/receipt_renderer.dart';
import '../printing/thermal_printer_service.dart';
import '../printing/whatsapp_service.dart';
import '../printing/invoice_document.dart';

class ReceiptScreen extends ConsumerStatefulWidget {
  const ReceiptScreen({
    super.key,
    required this.invoice,
    required this.settings,
    this.openDrawer = false,
  });

  final SaleInvoice invoice;
  final StoreSettings settings;
  final bool openDrawer;

  @override
  ConsumerState<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends ConsumerState<ReceiptScreen> {
  bool _printing = false;
  InvoiceSendMode _sendMode = InvoiceSendMode.text;

  @override
  void initState() {
    super.initState();
    _sendMode = InvoiceSendMode.fromString(widget.settings.invoiceSendMode);
    // محاولة إعادة الاتصال بالطابعة المحفوظة في الخلفية (بدون إزعاج المستخدم)
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final printer = ref.read(printerServiceProvider);
      if (printer.status != PrinterStatus.connected && widget.settings.lastPrinterId != null) {
        await printer.reconnectSaved(id: widget.settings.lastPrinterId, name: widget.settings.lastPrinterName);
        if (mounted) setState(() {});
      }
    });
  }

  InvoiceDocument get _document => InvoiceDocument(
        invoice: widget.invoice,
        settings: widget.settings,
      );

  Future<void> _print() async {
    final printer = ref.read(printerServiceProvider);
    setState(() => _printing = true);
    try {
      if (printer.status != PrinterStatus.connected) {
        final ok = await printer.reconnectSaved(
          id: widget.settings.lastPrinterId,
          name: widget.settings.lastPrinterName,
        );
        if (!ok) {
          if (!mounted) return;
          final goConnect = await confirmDialog(context,
              title: 'لا توجد طابعة متصلة',
              message: 'هل تريد فتح شاشة البحث عن طابعة بلوتوث وربطها الآن؟',
              confirmLabel: 'بحث عن طابعة');
          if (goConnect && mounted) {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const PrinterSetupScreen()));
            if (mounted) setState(() {});
          }
          return;
        }
      }
      await printer.printInvoice(
        document: _document,
        paperMm: widget.settings.printerPaperWidth,
        openCashDrawer: widget.openDrawer,
      );
      ref.invalidate(dashboardProvider);
      if (mounted) showSnack(context, 'تم إرسال الفاتورة للطابعة ✓', success: true);
    } on PrinterException catch (e) {
      if (mounted) {
        showSnack(context, '${e.message}${e.hint != null ? ' — ${e.hint}' : ''}', error: true);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'خطأ في الطباعة: $e', error: true);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _sendWhatsapp() async {
    final whatsapp = ref.read(whatsappServiceProvider);
    try {
      await whatsapp.sendInvoice(
        document: _document,
        mode: _sendMode,
        pdfBuilder: () => PdfService.invoicePdf(_document),
        imageBuilder: () => _invoiceImagePng(),
        overrideMessage: null,
      );
    } catch (e) {
      if (mounted) showSnack(context, '$e', error: true);
    }
  }

  /// يبني صورة الفاتورة كـPNG للمشاركة على واتساب.
  Future<Uint8List> _invoiceImagePng() async {
    final raster = await ReceiptRenderer.renderAsync(
      _document.toThermalBlocks(),
      widthPx: ReceiptRenderer.paperDots(widget.settings.printerPaperWidth),
    );
    // تحويل بكسلات أحادية إلى PNG
    final rgba = Uint8List(raster.width * raster.height * 4);
    for (var i = 0; i < raster.width * raster.height; i++) {
      final v = raster.pixels[i] == 0 ? 255 : 0;
      rgba[i * 4] = v;
      rgba[i * 4 + 1] = v;
      rgba[i * 4 + 2] = v;
      rgba[i * 4 + 3] = 255;
    }
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(rgba, raster.width, raster.height, ui.PixelFormat.rgba8888, completer.complete);
    final image = await completer.future;
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  @override
  Widget build(BuildContext context) {
    final inv = widget.invoice;
    final s = ref.watch(stringsProvider);
    final currency = widget.settings.currency;

    return Scaffold(
      appBar: AppBar(
        title: Text('فاتورة ${inv.number}'),
        automaticallyImplyLeading: false,
        actions: [
          TextButton.icon(
            onPressed: () {
              Navigator.pop(context);
            },
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('بيع جديد'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 120),
        children: [
          // بانر نجاح
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.success.withOpacity(0.1),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 34),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('تم إتمام البيع بنجاح', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      Text(
                        '${Formatters.moneyFromCents(inv.total.cents, currency: currency)} · ${inv.items.length} صنف',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (inv.due.isPositive) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AppColors.danger.withOpacity(0.09), borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  const Icon(Icons.schedule_rounded, color: AppColors.danger, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'متبقي على ${inv.customerName ?? 'العميل'}: ${Formatters.moneyFromCents(inv.due.cents, currency: currency)} — '
                      'يمكنك إرسال تذكير من كشف حساب العميل.',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),

          // أزرار الطباعة / واتساب
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 92,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                    onPressed: _printing ? null : _print,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (_printing)
                          const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                        else
                          const Icon(Icons.print_rounded, size: 26),
                        const SizedBox(height: 6),
                        const Text('طباعة', style: TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 92,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                    onPressed: _sendWhatsapp,
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.chat_rounded, size: 26),
                        SizedBox(height: 6),
                        Text('واتساب', style: TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // اختيار طريقة الإرسال
          SegmentedButton<InvoiceSendMode>(
            segments: const [
              ButtonSegment(value: InvoiceSendMode.text, label: Text('نص', style: TextStyle(fontSize: 11.5)), icon: Icon(Icons.notes_rounded, size: 15)),
              ButtonSegment(value: InvoiceSendMode.pdf, label: Text('PDF', style: TextStyle(fontSize: 11.5)), icon: Icon(Icons.picture_as_pdf_rounded, size: 15)),
              ButtonSegment(value: InvoiceSendMode.image, label: Text('صورة', style: TextStyle(fontSize: 11.5)), icon: Icon(Icons.image_rounded, size: 15)),
            ],
            selected: {_sendMode},
            onSelectionChanged: (v) => setState(() => _sendMode = v.first),
          ),
          const SizedBox(height: 4),
          Text(
            _sendMode == InvoiceSendMode.text
                ? 'يفتح محادثة واتساب بالنص (يحتاج إنترنت).'
                : 'سيتم فتح قائمة المشاركة — اختر واتساب لإرسال الملف.',
            style: const TextStyle(fontSize: 10.5, color: Colors.grey),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),

          // معاينة الفاتورة
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : Colors.white,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Text(widget.settings.storeName,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ),
                if ((widget.settings.address ?? '').isNotEmpty)
                  Center(child: Text(widget.settings.address!, style: const TextStyle(fontSize: 11))),
                const Divider(height: 18),
                _PreviewRow('رقم الفاتورة', inv.number),
                _PreviewRow('التاريخ', Formatters.dateTime(inv.createdAt)),
                _PreviewRow('الكاشير', inv.userName),
                if (inv.customerName != null) _PreviewRow('العميل', inv.customerName!),
                _PreviewRow('طريقة الدفع', inv.paymentMethod.arabic),
                const Divider(height: 18),
                ...inv.items.map((i) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text('${i.productName} × ${Formatters.qty(i.qty.milli)}',
                                style: const TextStyle(fontSize: 12.5)),
                          ),
                          Text(
                            Formatters.moneyFromCents(i.total.cents, currency: currency),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    )),
                const Divider(height: 18),
                if (inv.discountTotal.cents > 0)
                  _PreviewRow('الخصم', Formatters.moneyFromCents(inv.discountTotal.cents, currency: currency)),
                if (inv.taxAmount.cents > 0)
                  _PreviewRow('الضريبة', Formatters.moneyFromCents(inv.taxAmount.cents, currency: currency)),
                _PreviewRow('الإجمالي', Formatters.moneyFromCents(inv.total.cents, currency: currency), bold: true),
                _PreviewRow('المدفوع', Formatters.moneyFromCents(inv.paid.cents, currency: currency)),
                if (inv.change.cents > 0)
                  _PreviewRow('الباقي', Formatters.moneyFromCents(inv.change.cents, currency: currency)),
                if (inv.due.cents > 0)
                  _PreviewRow('المتبقي', Formatters.moneyFromCents(inv.due.cents, currency: currency), color: AppColors.danger),
                const SizedBox(height: 8),
                Center(
                  child: Text(widget.settings.invoiceFooter,
                      style: const TextStyle(fontSize: 11.5), textAlign: TextAlign.center),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      final bytes = await PdfService.invoicePdf(_document);
                      await PdfService.sharePdf(bytes, '${inv.number}.pdf');
                    } catch (e) {
                      if (context.mounted) showSnack(context, 'تعذّر إنشاء PDF: $e', error: true);
                    }
                  },
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: const Text('مشاركة PDF'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(s.newSale),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;
  final Color? color;

  const _PreviewRow(this.label, this.value, {this.bold = false, this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        children: [
          Text(label, style: TextStyle(fontSize: bold ? 14 : 12, fontWeight: bold ? FontWeight.w700 : null)),
          const Spacer(),
          Text(value,
              style: TextStyle(
                fontSize: bold ? 15 : 12,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                color: color,
              )),
        ],
      ),
    );
  }
}
