/// باني أوامر ESC/POS — يعتمد على طباعة الرسوم النقطية (Raster) للنص العربي،
/// لأن الطابعات الحرارية لا تدعم أشكال الحروف العربية في Code Page.
///
/// الأوامر المنفَّذة:
///   ESC @        تهيئة الطابعة
///   ESC a n      محاذاة
///   ESC ! n      نمط الخط (عريض/مزدوج)
///   GS v 0       طباعة صورة نقطية (Raster) بسطر واحد لكل عرض
///   FS & ...     وضع اللغة الصينية (تجاهل)
///   GS V m       قطع الورق
///
/// هذه الدوال نقية يمكن اختبارها (تُنتج `Uint8List`).
library;

import 'dart:typed_data';

class EscPosBuilder {
  final BytesBuilder _out = BytesBuilder();
  final int paperWidthDots; // 384 لـ58mm، 576 لـ80mm

  EscPosBuilder({this.paperWidthDots = 384});

  Uint8List build() => _out.toBytes();

  /// تهيئة.
  EscPosBuilder init() {
    _out.add([0x1B, 0x40]);
    return this;
  }

  /// محاذاة: 0 يسار، 1 وسط، 2 يمين.
  EscPosBuilder align(int n) {
    _out.add([0x1B, 0x61, n]);
    return this;
  }

  EscPosBuilder bold(bool on) {
    _out.add([0x1B, 0x45, on ? 1 : 0]);
    return this;
  }

  EscPosBuilder fontSize({bool doubleWidth = false, bool doubleHeight = false}) {
    var n = 0;
    if (doubleWidth) n |= 0x20;
    if (doubleHeight) n |= 0x10;
    _out.add([0x1B, 0x21, n]);
    return this;
  }

  EscPosBuilder lineFeed([int n = 1]) {
    _out.add([0x1B, 0x64, n]);
    return this;
  }

  /// نص ASCII/أرقام مباشرة (للأرقام الإنجليزية فقط).
  EscPosBuilder text(String ascii) {
    _out.add(ascii.codeUnits.map((c) => c > 0x7F ? 0x3F : c).toList());
    return this;
  }

  EscPosBuilder hr({String char = '-'}) {
    text(char * (paperWidthDots ~/ 12));
    lineFeed();
    return this;
  }

  /// طباعة صورة نقطية أحادية اللون.
  ///
  /// [widthPx]/[heightPx] هما أبعاد الصورة، و[threshold] عتبة تحويل الرمادي.
  /// [pixels] صفوف من البايتات (0 = أبيض، 1 = أسود) بطول widthPx لكل صف.
  EscPosBuilder raster(Uint8List pixels, int widthPx, int heightPx, {int threshold = 128}) {
    final bytesPerRow = (widthPx + 7) ~/ 8;
    _out.add([0x1D, 0x76, 0x30, 0x00]);
    _out.add([bytesPerRow & 0xFF, (bytesPerRow >> 8) & 0xFF]);
    _out.add([heightPx & 0xFF, (heightPx >> 8) & 0xFF]);
    final out = Uint8List(bytesPerRow * heightPx);
    for (var y = 0; y < heightPx; y++) {
      for (var x = 0; x < widthPx; x++) {
        final idx = y * widthPx + x;
        if (idx >= pixels.length) continue;
        final p = pixels[idx];
        if (p < threshold) {
          // بايت الصورة: 1 = أسود
          final b = y * bytesPerRow + (x >> 3);
          out[b] |= 0x80 >> (x & 7);
        }
      }
    }
    _out.add(out);
    return this;
  }

  /// صورة جاهزة مُجمَّعة (bit-packed) من واجهة Flutter (RepaintBoundary).
  EscPosBuilder rasterPacked(Uint8List packed, int bytesPerRow, int heightPx) {
    _out.add([0x1D, 0x76, 0x30, 0x00, bytesPerRow & 0xFF, (bytesPerRow >> 8) & 0xFF, heightPx & 0xFF, (heightPx >> 8) & 0xFF]);
    _out.add(packed);
    return this;
  }

  /// قطع الورق (جزئي).
  EscPosBuilder cut() {
    _out.add([0x1D, 0x56, 0x42, 0x00]);
    return this;
  }

  /// فتح درج النقود (ESC p).
  EscPosBuilder openDrawer() {
    _out.add([0x1B, 0x70, 0x00, 0x19, 0xFA]);
    return this;
  }

  /// استعلام حالة الطابعة (الورق/الغطاء) — DLE EOT n.
  static Uint8List statusQuery() => Uint8List.fromList([0x10, 0x04, 0x01]);

  /// اختبار طباعة: نص ASCII + خط + قطع.
  static Uint8List testPage({int paperWidth = 58}) {
    final b = EscPosBuilder(paperWidthDots: paperWidth == 80 ? 576 : 384)
      ..init()
      ..align(1)
      ..fontSize(doubleWidth: true, doubleHeight: true)
      ..text('CASHIERY\n')
      ..fontSize()
      ..lineFeed()
      ..text('Printer test OK\n')
      ..align(0)
      ..hr()
      ..text('58mm / 80mm ESC/POS\n')
      ..hr()
      ..lineFeed(2)
      ..cut();
    return b.build();
  }
}
