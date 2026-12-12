/// محرك رسم الإيصالات إلى صورة نقطية.
///
/// لماذا صورة وليس نص ESC/POS؟
/// الطابعات الحرارية 58/80mm تستخدم Code Pages لا تدعم أشكال الحروف العربية
/// المتصلة ولا الاتجاه RTL. لذلك نرسم الإيصال بالكامل بمحرك نصوص Flutter
/// (TextPainter: تشكيل عربي + RTL + خط Tajawal) ثم نرسله كصورة Raster.
///
/// التصميم: وثيقة مبنية من "بلوكات" (سطر نص، سطر جدول، فاصل، صورة/باركود)
/// => ارتفاع معروف مسبقًا => رسم حتمي => بكسلات أحادية اللون جاهزة لـESC/POS.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// بلوك داخل الإيصال.
sealed class ReceiptBlock {
  const ReceiptBlock();
}

class TextBlock extends ReceiptBlock {
  final String text;
  final double fontSize;
  final FontWeight weight;
  final TextAlign align;
  final double spaceBefore;
  final double spaceAfter;

  const TextBlock(
    this.text, {
    this.fontSize = 11,
    this.weight = FontWeight.w400,
    this.align = TextAlign.center,
    this.spaceBefore = 0,
    this.spaceAfter = 2,
  });
}

/// سطر بعمودين: يمين + يسار (مناسب للعربية RTL).
class PairBlock extends ReceiptBlock {
  final String right;
  final String left;
  final double fontSize;
  final FontWeight weight;
  final double spaceBefore;
  final double spaceAfter;

  const PairBlock(
    this.right,
    this.left, {
    this.fontSize = 11,
    this.weight = FontWeight.w400,
    this.spaceBefore = 0,
    this.spaceAfter = 2,
  });
}

/// سطر صنف داخل الفاتورة: اسم | كمية | سعر | إجمالي.
class ItemRowBlock extends ReceiptBlock {
  final String name;
  final String qty;
  final String price;
  final String total;
  final double fontSize;

  const ItemRowBlock({
    required this.name,
    required this.qty,
    required this.price,
    required this.total,
    this.fontSize = 10.5,
  });
}

class DividerBlock extends ReceiptBlock {
  final String char;
  final double spaceBefore;
  final double spaceAfter;

  const DividerBlock({this.char = '-', this.spaceBefore = 3, this.spaceAfter = 3});
}

/// صورة نقطية جاهزة (شعار المتجر أو باركود ملصق).
class ImageBlock extends ReceiptBlock {
  final ui.Image image;
  final double width;
  final double spaceBefore;
  final double spaceAfter;

  const ImageBlock(this.image, {this.width = 120, this.spaceBefore = 4, this.spaceAfter = 4});
}

/// نتيجة الرسم: بكسلات بترتيب صفوف (كل بكسل بايت: 255 أسود، 0 أبيض).
class RasterResult {
  final Uint8List pixels;
  final int width;
  final int height;

  const RasterResult(this.pixels, this.width, this.height);
}

class ReceiptRenderer {
  /// عرض الورق بالنقاط (dots) كما تفهمها الطابعة.
  static int paperDots(int paperMm) => paperMm >= 80 ? 576 : 384;

  /// الفونتين المستخدم (Tajawal من assets). التحميل يتم في [loadFont].
  static const String fontFamily = 'Tajawal';

  /// النسخة غير المتزامنة (المستخدمة فعليًا) — ترجع البكسلات.
  static Future<RasterResult> renderAsync(
    List<ReceiptBlock> blocks, {
    required int widthPx,
    double padding = 8,
    double scale = 1.0,
    double threshold = 160,
  }) async {
    final (picture, w, h) = _draw(blocks, widthPx: widthPx, padding: padding, scale: scale);
    final image = await picture.toImage(w, h);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final raw = data!.buffer.asUint8List();
    final out = Uint8List(w * h);
    for (var i = 0; i < w * h; i++) {
      final a = raw[i * 4 + 3];
      if (a == 0) {
        out[i] = 0;
        continue;
      }
      final r = raw[i * 4], g = raw[i * 4 + 1], b = raw[i * 4 + 2];
      final lum = 0.299 * r + 0.587 * g + 0.114 * b;
      out[i] = lum < threshold ? 255 : 0;
    }
    image.dispose();
    picture.dispose();
    return RasterResult(out, w, h);
  }

  /// رسم داخلي مشترك يعيد Picture + الأبعاد.
  static (ui.Picture, int, int) _draw(
    List<ReceiptBlock> blocks, {
    required int widthPx,
    double padding = 8,
    double scale = 1.0,
  }) {
    final innerWidth = (widthPx - padding * 2) / scale;
    final measured = <_Measured>[];
    var totalHeight = padding * 2 / scale;

    TextPainter tp(String text, double size, FontWeight weight, TextAlign align,
        {double maxWidth = double.infinity}) {
      return TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: size,
            fontWeight: weight,
            color: Colors.black,
            height: 1.22,
          ),
        ),
        textDirection: TextDirection.rtl,
        textAlign: align,
      )..layout(maxWidth: maxWidth);
    }

    for (final b in blocks) {
      switch (b) {
        case final TextBlock t:
          final p = tp(t.text, t.fontSize, t.weight, t.align, maxWidth: innerWidth);
          final h = t.spaceBefore + p.height + t.spaceAfter;
          measured.add(_Measured(b, h, [p]));
          totalHeight += h;
        case final PairBlock p2:
          final right = tp(p2.right, p2.fontSize, p2.weight, TextAlign.right, maxWidth: innerWidth * 0.70);
          final left = tp(p2.left, p2.fontSize, p2.weight, TextAlign.left, maxWidth: innerWidth * 0.28);
          final h = p2.spaceBefore + (right.height > left.height ? right.height : left.height) + p2.spaceAfter;
          measured.add(_Measured(p2, h, [right, left]));
          totalHeight += h;
        case final ItemRowBlock it:
          final name = tp(it.name, it.fontSize, FontWeight.w700, TextAlign.right, maxWidth: innerWidth * 0.46);
          final qty = tp(it.qty, it.fontSize, FontWeight.w400, TextAlign.center, maxWidth: innerWidth * 0.12);
          final price = tp(it.price, it.fontSize, FontWeight.w400, TextAlign.center, maxWidth: innerWidth * 0.20);
          final total = tp(it.total, it.fontSize, FontWeight.w700, TextAlign.left, maxWidth: innerWidth * 0.22);
          final h = name.height + 4;
          measured.add(_Measured(it, h, [name, qty, price, total]));
          totalHeight += h;
        case final DividerBlock d:
          final h = d.spaceBefore + 7 + d.spaceAfter;
          measured.add(_Measured(d, h, []));
          totalHeight += h;
        case final ImageBlock ib:
          final drawH = ib.image.height * (ib.width / ib.image.width);
          final h = ib.spaceBefore + drawH + ib.spaceAfter;
          measured.add(_Measured(ib, h, []));
          totalHeight += h;
      }
    }

    final w = (widthPx * scale).round();
    final h = (totalHeight * scale).ceil();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
    canvas.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = Colors.white);
    canvas.save();
    canvas.scale(scale);

    final logicalWidth = widthPx / scale;
    final contentWidth = logicalWidth - padding * 2;
    var y = padding;
    for (final m in measured) {
      switch (m.block) {
        case final TextBlock t:
          y += t.spaceBefore;
          m.painters.first.paint(canvas, Offset(padding, y));
          y += m.painters.first.height + t.spaceAfter;
        case final PairBlock _:
          y += (m.block as PairBlock).spaceBefore;
          m.painters[0].paint(canvas, Offset(padding, y));
          m.painters[1].paint(canvas, Offset(padding + contentWidth - contentWidth * 0.28, y));
          y += m.height;
        case ItemRowBlock():
          m.painters[0].paint(canvas, Offset(padding, y));
          m.painters[1].paint(canvas, Offset(padding + contentWidth * 0.46, y));
          m.painters[2].paint(canvas, Offset(padding + contentWidth * 0.56, y));
          m.painters[3].paint(canvas, Offset(padding + contentWidth * 0.77, y));
          y += m.height;
          // خط فاصل باهت أسفل الصنف
          canvas.drawRect(
            Rect.fromLTWH(padding, y - 2, contentWidth, 0.6),
            Paint()..color = const Color(0xFFDDDDDD),
          );
        case DividerBlock d:
          y += d.spaceBefore;
          canvas.drawRect(Rect.fromLTWH(padding, y + 2, contentWidth, 0.8), Paint()..color = Colors.black87);
          y += 7 + d.spaceAfter;
        case final ImageBlock ib:
          y += ib.spaceBefore;
          final drawH = ib.image.height * (ib.width / ib.image.width);
          canvas.drawImageRect(
            ib.image,
            Rect.fromLTWH(0, 0, ib.image.width.toDouble(), ib.image.height.toDouble()),
            Rect.fromLTWH((logicalWidth - ib.width) / 2, y, ib.width, drawH),
            Paint(),
          );
          y += drawH + ib.spaceAfter;
      }
    }
    canvas.restore();
    return (recorder.endRecording(), w, h);
  }

  /// يحوّل نتيجة Raster إلى صيغة ESC/POS (bit-packed، 1 = نقطة سوداء).
  static ({Uint8List packed, int bytesPerRow, int height}) packForEscPos(RasterResult r) {
    final bytesPerRow = (r.width + 7) ~/ 8;
    final packed = Uint8List(bytesPerRow * r.height);
    for (var y = 0; y < r.height; y++) {
      for (var x = 0; x < r.width; x++) {
        if (r.pixels[y * r.width + x] > 0) {
          packed[y * bytesPerRow + (x >> 3)] |= 0x80 >> (x & 7);
        }
      }
    }
    return (packed: packed, bytesPerRow: bytesPerRow, height: r.height);
  }
}

class _Measured {
  final ReceiptBlock block;
  final double height;
  final List<TextPainter> painters;
  _Measured(this.block, this.height, this.painters);
}
