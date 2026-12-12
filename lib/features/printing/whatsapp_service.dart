/// خدمة واتساب:
/// - فتح محادثة العميل عبر wa.me برقم دولي ورسالة جاهزة قابلة للتحرير.
/// - إرسال الفاتورة كـPDF/صورة عبر مشاركة النظام (share_plus) نظرًا لأن
///   واتساب لا يسمح بإرفاق ملف من رابط خارجي.
/// - رسائل تذكير بالمديونية.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/utils/formatters.dart';
import '../../core/utils/validators.dart';
import '../../domain/entities/models.dart';
import 'invoice_document.dart';

enum InvoiceSendMode {
  text, // نص منسق داخل wa.me
  pdf, // ملف PDF عبر المشاركة
  image; // صورة الفاتورة عبر المشاركة

  static InvoiceSendMode fromString(String s) =>
      InvoiceSendMode.values.firstWhere((m) => m.name == s.replaceFirst('whatsapp_', ''), orElse: () => InvoiceSendMode.text);
}

class WhatsappService {
  /// يفتح محادثة واتساب برقم العميل.
  ///
  /// [phone] قد يكون محليًا (0100...) أو دوليًا (+20...). يُطبَّع تلقائيًا.
  /// [message] نص جاهز قابل للتعديل من المستخدم قبل الإرسال.
  Future<bool> openChat({
    required String phone,
    required String message,
    String defaultCountry = '20',
    bool useWhatsappBusiness = false,
  }) async {
    final normalized = Validators.whatsappPhone(phone, defaultCountry: defaultCountry);
    if (normalized.isEmpty) {
      throw WhatsappException('رقم الهاتف غير صالح');
    }
    final base = useWhatsappBusiness ? 'https://wa.me/' : 'https://wa.me/';
    final uri = Uri.parse('$base$normalized?text=${Uri.encodeComponent(message)}');
    // أولًا مخطط whatsapp:// (يفتح التطبيق مباشرة)، ثم wa.me كاحتياطي.
    final appUri = Uri.parse('whatsapp://send?phone=$normalized&text=${Uri.encodeComponent(message)}');
    if (await canLaunchUrl(appUri)) {
      return launchUrl(appUri, mode: LaunchMode.externalApplication);
    }
    if (await canLaunchUrl(uri)) {
      return launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    throw WhatsappException('واتساب غير مثبت على الجهاز',
        hint: 'ثبّت واتساب أو استخدم خيار مشاركة النص من تطبيقات أخرى.');
  }

  /// ينشئ ملف PDF مؤقتًا ويشاركه (يختار المستخدم واتساب من قائمة المشاركة).
  Future<void> shareFile({
    required Uint8List bytes,
    required String filename,
    String? text,
    String? phone,
  }) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: filename.endsWith('.pdf') ? 'application/pdf' : 'image/png')],
      text: text ?? '',
      subject: filename,
    );
  }

  /// يشارك نصًا فقط (احتياطي لو واتساب غير مثبت).
  Future<void> shareText(String text) async {
    await Share.share(text);
  }

  /// نسخ النص للحافظة (بديل سريع).
  Future<void> copyToClipboard(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
  }

  /// يرسل الفاتورة حسب الوضع المختار في الإعدادات.
  Future<InvoiceDeliveryResult> sendInvoice({
    required InvoiceDocument document,
    required InvoiceSendMode mode,
    required Future<Uint8List> Function()? pdfBuilder,
    required Future<Uint8List> Function()? imageBuilder,
    String? overrideMessage,
  }) async {
    final phone = document.invoice.customerPhone ?? '';
    final text = overrideMessage ?? document.toWhatsappText();
    switch (mode) {
      case InvoiceSendMode.text:
        if (phone.isEmpty) {
          await shareText(text);
          return InvoiceDeliveryResult(shared: true, message: 'لا يوجد رقم للعميل — تم فتح المشاركة لإرسال النص.');
        }
        await openChat(
          phone: phone,
          message: text,
          defaultCountry: document.settings.defaultCountryCode,
        );
        return const InvoiceDeliveryResult(shared: true, message: 'تم فتح واتساب');
      case InvoiceSendMode.pdf:
        final bytes = await pdfBuilder!();
        // نجهّز نصًا مختصرًا مع الملف
        await shareFile(
          bytes: bytes,
          filename: '${document.invoice.number}.pdf',
          text: text,
        );
        return const InvoiceDeliveryResult(shared: true, message: 'اختر واتساب من قائمة المشاركة لإرسال PDF');
      case InvoiceSendMode.image:
        final bytes = await imageBuilder!();
        await shareFile(
          bytes: bytes,
          filename: '${document.invoice.number}.png',
          text: text,
        );
        return const InvoiceDeliveryResult(shared: true, message: 'اختر واتساب من قائمة المشاركة لإرسال الصورة');
    }
  }

  /// يرسل تذكير مديونية لعميل.
  Future<void> sendDebtReminder({
    required Customer customer,
    required StoreSettings settings,
    String? overrideMessage,
  }) async {
    if ((customer.phone ?? '').isEmpty) {
      throw WhatsappException('لا يوجد رقم هاتف لهذا العميل');
    }
    final text = overrideMessage ?? InvoiceDocument.debtReminderText(settings: settings, customer: customer);
    await openChat(
      phone: customer.phone!,
      message: text,
      defaultCountry: settings.defaultCountryCode,
    );
  }

  /// تنسيق رقم للعرض.
  static String displayPhone(String? phone) {
    if (phone == null || phone.isEmpty) return '—';
    final n = Validators.normalizePhone(phone);
    return '+$n';
  }

  /// بريد/رسالة المديونية مع المبلغ المنسّق.
  static String debtPreview(Customer c, StoreSettings s) =>
      '${c.name} — ${Formatters.moneyFromCents(c.balance.cents, currency: s.currency)}';
}

class WhatsappException implements Exception {
  final String message;
  final String? hint;
  WhatsappException(this.message, {this.hint});
  @override
  String toString() => message;
}

class InvoiceDeliveryResult {
  final bool shared;
  final String message;
  const InvoiceDeliveryResult({required this.shared, required this.message});
}
