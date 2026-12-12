/// بناء ملصقات الباركود كصور نقطية جاهزة للطباعة.
///
/// يدعم المقاسات الشائعة: 40×30، 50×25، 50×40، 58×40 (مم).
/// يحتوي الملصق: اسم المنتج + السعر + الباركود كرسوم حقيقية + النص.
library;

import 'dart:ui' as ui;

import 'package:barcode/barcode.dart';
import 'package:flutter/material.dart';

import '../../core/utils/barcode_utils.dart';
import '../../core/utils/formatters.dart';
import '../../domain/entities/models.dart';
import 'receipt_renderer.dart';

class LabelSize {
  final String name;
  final double widthMm;
  final double heightMm;

  const LabelSize(this.name, this.widthMm, this.heightMm);

  static const List<LabelSize> presets = [
    LabelSize('40×30 مم', 40, 30),
    LabelSize('50×25 مم', 50, 25),
    LabelSize('50×40 مم', 50, 40),
    LabelSize('58×40 مم', 58, 40),
  ];

  /// النقاط عند 203dpi ≈ 8 نقاط/مم.
  int get widthDots => (widthMm * 8).round();
  int get heightDots => (heightMm * 8).round();
}

class LabelBuilder {
  /// يرسم ملصقًا واحدًا كصورة نقطية (اسم + سعر + باركود).
  static Future<RasterResult> render({
    required Product product,
    required LabelSize size,
    required String currency,
    bool showBarcode = true,
    bool showPrice = true,
  }) async {
    final code = product.effectiveBarcode ?? BarcodeUtils.internalBarcodeForProduct(product.id);
    final blocks = <ReceiptBlock>[
      TextBlock(product.name, fontSize: 10, weight: FontWeight.w700, spaceAfter: 1),
      if (showPrice)
        TextBlock(
          Formatters.moneyFromCents(product.salePrice.cents, currency: currency),
          fontSize: 15,
          weight: FontWeight.w700,
          spaceAfter: 2,
        ),
      if (showBarcode) ImageBlock(await _barcodeImage(code, width: 120), width: size.widthDots * 0.7, spaceBefore: 1, spaceAfter: 1),
      TextBlock(code, fontSize: 9, spaceAfter: 0),
    ];
    return ReceiptRenderer.renderAsync(blocks, widthPx: size.widthDots, padding: 6);
  }

  /// توليد ملصقات منتجات متعددة بعدد النسخ.
  static Future<List<RasterResult>> renderBatch({
    required Map<Product, int> productsWithCount,
    required LabelSize size,
    required String currency,
  }) async {
    final out = <RasterResult>[];
    final cache = <String, ui.Image>{};
    for (final entry in productsWithCount.entries) {
      final code = entry.key.effectiveBarcode ?? BarcodeUtils.internalBarcodeForProduct(entry.key.id);
      if (!cache.containsKey(code)) {
        cache[code] = await _barcodeImage(code, width: size.widthDots * 0.7);
      }
      final image = cache[code]!;
      for (var i = 0; i < entry.value; i++) {
        out.add(await ReceiptRenderer.renderAsync(
          [
            TextBlock(entry.key.name, fontSize: 10, weight: FontWeight.w700, spaceAfter: 1),
            TextBlock(Formatters.moneyFromCents(entry.key.salePrice.cents, currency: currency),
                fontSize: 15, weight: FontWeight.w700, spaceAfter: 2),
            ImageBlock(image, width: image.width.toDouble(), spaceBefore: 1, spaceAfter: 1),
            TextBlock(code, fontSize: 9, spaceAfter: 0),
          ],
          widthPx: size.widthDots,
          padding: 6,
        ));
      }
    }
    for (final img in cache.values) {
      img.dispose();
    }
    return out;
  }

  /// يرسم الباركود إلى ui.Image (Code128 مع fallback إلى QR).
  /// نسخة غير متزامنة لأن `toImage` مطلوب لضمان اكتمال الرسم.
  static Future<ui.Image> _barcodeImage(String data, {double width = 120}) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const height = 90.0;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width, height),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    BarcodePainter(data: data, width: width, height: height).paint(canvas, Size(width, height));
    final picture = recorder.endRecording();
    final image = await picture.toImage(width.round(), height.round());
    picture.dispose();
    return image;
  }

  /// بيانات SVG للباركود (للعرض على الشاشة أو مشاركة).
  static String barcodeSvg(String data, {double width = 200, double height = 60}) {
    try {
      return Barcode.code128().toSvg(data, width: width, height: height, drawText: true);
    } catch (_) {
      return '';
    }
  }
}

/// رسام باركود بسيط: يستخدم `barcode` package لبناء الأشرطة ثم يرسمها
/// مباشرة على Canvas (بدون ودجات) — مناسب لتوليد صورة للطابعة الحرارية.
class BarcodePainter {
  final String data;
  final double width;
  final double height;

  BarcodePainter({required this.data, required this.width, required this.height});

  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF000000);
    try {
      final bc = _pickBarcode();
      // make() يُرجع أشرطة سوداء/بيضاء بنسب من العرض/الارتفاع
      for (final el in bc.make(data, width: size.width, height: size.height)) {
        if (el is BarcodeBar && el.black) {
          canvas.drawRect(
            Rect.fromLTWH(el.left, el.top, el.width, el.height),
            paint,
          );
        }
      }
    } catch (_) {
      // احتياطي: مستطيل أسود حتى لا تفشل الطباعة بصمت
      canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), paint);
    }
  }

  /// Code128 لمعظم الأكواد، مع QR للأكواد غير المدعومة (عربية/رموز).
  Barcode _pickBarcode() {
    final code128 = Barcode.code128();
    if (code128.isValid(data)) return code128;
    return Barcode.qrCode();
  }
}
