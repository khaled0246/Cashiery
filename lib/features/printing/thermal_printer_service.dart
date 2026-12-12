/// خدمة الطباعة على طابعة بلوتوث حرارية (ESC/POS).
///
/// - يدعم BLE و Classic SPP (Android) عبر flutter_blue_plus.
/// - يبحث/يقترن، يحفظ آخر طابعة، ويعيد الاتصال تلقائيًا.
/// - يطبع الفاتورة كصورة Raster (دعم عربي كامل) بمقاس 58/80mm.
/// - يعالج أخطاء الصلاحيات (Android 12+: BLUETOOTH_SCAN/CONNECT) والانفصال.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'esc_pos_builder.dart';
import 'invoice_document.dart';
import 'receipt_renderer.dart';

/// طابعة مكتشَفة.
class PrinterDevice {
  final BluetoothDevice device;
  final String name;
  final int? rssi;
  final bool isBonded;

  const PrinterDevice({
    required this.device,
    required this.name,
    this.rssi,
    this.isBonded = false,
  });

  String get id => device.remoteId.str;
}

enum PrinterStatus { idle, connecting, connected, printing, disconnected, error }

/// أخطاء الطباعة مع رسائل عربية واضحة.
class PrinterException implements Exception {
  final String message;
  final String? hint;
  PrinterException(this.message, {this.hint});
  @override
  String toString() => message;
}

class ThermalPrinterService {
  ThermalPrinterService();

  BluetoothDevice? _device;
  BluetoothCharacteristic? _writeChar;
  int _paperMm = 58;

  PrinterStatus status = PrinterStatus.disconnected;
  String? lastError;
  PrinterDevice? connectedPrinter;

  /// مفتاح حفظ آخر طابعة في الإعدادات.
  static const String settingsKeyId = 'last_printer_id';
  static const String settingsKeyName = 'last_printer_name';

  /// خدمة الكتابة المعتادة في طابعات ESC/POS — تُجرَّب بالترتيب.
  /// (Guid ليس const، لذلك القائمة غير ثابتة.)
  static final List<Guid> _preferredServiceUuids = [
    Guid('000018f0-0000-1000-8000-00805f9b34fb'),
    Guid('0000ff00-0000-1000-8000-00805f9b34fb'),
    Guid('0000ffe0-0000-1000-8000-00805f9b34fb'),
    Guid('e7810a71-73ae-499d-8c15-faa9aef0c3f2'),
  ];

  /// فحص صلاحية البلوتوث وإرجاع رسالة واضحة عند المشكلة.
  /// (اسم مختصر لتجنّب تعارض مع أسماء مشابهة في الإضافات.)
  Future<void> checkAvailability() async {
    if (!await FlutterBluePlus.isSupported) {
      throw PrinterException('البلوتوث غير مدعوم على هذا الجهاز');
    }
    final state = await FlutterBluePlus.adapterState.first;
    if (state == BluetoothAdapterState.off) {
      throw PrinterException('البلوتوث مغلق', hint: 'افتح البلوتوث من إعدادات الهاتف ثم حاول مرة أخرى.');
    }
    if (state == BluetoothAdapterState.unauthorized) {
      throw PrinterException('بحاجة صلاحية البلوتوث',
          hint: 'فعّل صلاحيات "الأجهزة القريبة" (BLUETOOTH_SCAN/CONNECT) لهذا التطبيق من إعدادات النظام.');
    }
  }

  /// بحث عن الطابعات المتاحة (لها اسم) مع RSSI.
  /// بث نتائج البحث عن الطابعات (ينتهي تلقائيًا بعد [timeout]).
  Stream<List<PrinterDevice>> discover({Duration timeout = const Duration(seconds: 8)}) async* {
    await checkAvailability();
    await FlutterBluePlus.startScan(timeout: timeout, withServices: const []);
    yield* FlutterBluePlus.scanResults.map((results) {
      // نُزيل التكرار داخل كل دفعة نتائج (كل جهاز مرة واحدة)
      final seen = <String>{};
      return results
          .where((r) => r.device.platformName.isNotEmpty)
          .where((r) => seen.add(r.device.remoteId.str))
          .map((r) => PrinterDevice(
                device: r.device,
                name: r.device.platformName,
                rssi: r.rssi,
                isBonded: false,
              ))
          .toList();
    });
  }

  Future<void> stopScan() => FlutterBluePlus.stopScan();

  /// الاتصال بطابعة وإيجاد خاصية الكتابة.
  Future<void> connect(PrinterDevice printer) async {
    status = PrinterStatus.connecting;
    lastError = null;
    try {
      await checkAvailability();
      // mtu: 512 هو الأنسب لطابعات ESC/POS (حزم أكبر = طباعة أسرع للصور).
      await printer.device.connect(
        timeout: const Duration(seconds: 15),
        mtu: 512,
      );
      final services = await printer.device.discoverServices();
      BluetoothCharacteristic? writable;
      for (final s in services) {
        final preferred = _preferredServiceUuids.contains(s.uuid);
        for (final c in s.characteristics) {
          final canWrite = c.properties.write || c.properties.writeWithoutResponse;
          if (!canWrite) continue;
          if (preferred) {
            writable = c;
            break;
          }
          writable ??= c;
        }
        if (writable != null && preferred) break;
      }
      if (writable == null) {
        throw PrinterException('لم يتم العثور على قناة بيانات للطابعة',
            hint: 'تأكد أن الطابعة متوافقة مع ESC/POS 58mm أو 80mm.');
      }
      _writeChar = writable;
      _device = printer.device;
      connectedPrinter = printer;
      status = PrinterStatus.connected;
    } catch (e) {
      status = PrinterStatus.error;
      lastError = e is PrinterException ? e.message : 'تعذّر الاتصال بالطابعة';
      if (e is PrinterException) rethrow;
      throw PrinterException('تعذّر الاتصال بالطابعة',
          hint: 'اقترن بالطابعة من إعدادات البلوتوث أولًا، وتأكد أنها ليست متصلة بهاتف آخر.');
    }
  }

  /// إعادة الاتصال تلقائيًا بآخر طابعة محفوظة.
  Future<bool> reconnectSaved({required String? id, required String? name}) async {
    if (id == null || id.isEmpty) return false;
    final device = BluetoothDevice.fromId(id);
    final label = (name == null || name.isEmpty)
        ? (device.platformName.isEmpty ? 'طابعة محفوظة' : device.platformName)
        : name;
    final printer = PrinterDevice(device: device, name: label);
    try {
      await connect(printer);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> disconnect() async {
    try {
      await _device?.disconnect();
    } catch (_) {}
    _device = null;
    _writeChar = null;
    connectedPrinter = null;
    status = PrinterStatus.disconnected;
  }

  /// يرسل بايتات على دفعات (الطابعات الصغيرة لا تقبل حزمة ضخمة واحدة).
  Future<void> _write(Uint8List data, {int chunkSize = 160}) async {
    final ch = _writeChar;
    if (ch == null || _device == null) {
      throw PrinterException('لا توجد طابعة متصلة', hint: 'اتصل بالطابعة أولًا من شاشة الطباعة.');
    }
    if (!_device!.isConnected) {
      throw PrinterException('الطابعة مفصولة', hint: 'أعد تشغيل الطابعة أو أعد الاتصال.');
    }
    for (var i = 0; i < data.length; i += chunkSize) {
      final end = (i + chunkSize < data.length) ? i + chunkSize : data.length;
      final chunk = Uint8List.sublistView(data, i, end);
      try {
        await ch.write(chunk, withoutResponse: ch.properties.writeWithoutResponse);
      } catch (e) {
        throw PrinterException('فشل إرسال البيانات للطابعة', hint: 'تأكد من الورق ومن تباعد الهاتف عن الطابعة.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 12));
    }
  }

  /// طباعة تجريبية (نص ASCII + قطع).
  Future<void> printTest({int paperMm = 58}) async {
    status = PrinterStatus.printing;
    await _write(EscPosBuilder.testPage(paperWidth: paperMm));
    status = PrinterStatus.connected;
  }

  /// يطبع الفاتورة كاملة كصورة (دعم عربي).
  ///
  /// [openCashDrawer] يفتح درج النقود بعد الطباعة (للدفع النقدي).
  Future<void> printInvoice({
    required InvoiceDocument document,
    int paperMm = 58,
    bool openCashDrawer = false,
    bool cut = true,
  }) async {
    status = PrinterStatus.printing;
    lastError = null;
    try {
      final width = ReceiptRenderer.paperDots(paperMm);
      final raster = await ReceiptRenderer.renderAsync(
        document.toThermalBlocks(),
        widthPx: width,
        scale: 1.0,
      );
      final packed = ReceiptRenderer.packForEscPos(raster);

      final builder = EscPosBuilder(paperWidthDots: width)
        ..init()
        ..align(1);
      // تغذية قبل الطباعة لإبعاد بداية الورق عن حافة الرأس الحراري
      builder.lineFeed(1);
      builder.rasterPacked(packed.packed, packed.bytesPerRow, packed.height);
      builder.lineFeed(3);
      if (cut) builder.cut();
      if (openCashDrawer) builder.openDrawer();
      await _write(builder.build());
      status = PrinterStatus.connected;
      _paperMm = paperMm;
    } on PrinterException {
      status = PrinterStatus.error;
      rethrow;
    } catch (e) {
      status = PrinterStatus.error;
      lastError = '$e';
      throw PrinterException('فشلت الطباعة', hint: 'جرّب الطباعة التجريبية، وتأكد من الورق والاتصال.');
    }
  }

  /// طباعة ملصقات باركود (صورة لكل ملصق).
  Future<void> printImages({required List<RasterResult> images, int paperMm = 58}) async {
    status = PrinterStatus.printing;
    final width = ReceiptRenderer.paperDots(paperMm);
    final builder = EscPosBuilder(paperWidthDots: width)..init()..align(1);
    for (final img in images) {
      final packed = ReceiptRenderer.packForEscPos(img);
      builder.rasterPacked(packed.packed, packed.bytesPerRow, packed.height);
      builder.lineFeed(2);
    }
    builder.cut();
    await _write(builder.build());
    status = PrinterStatus.connected;
  }

  int get paperMm => _paperMm;
}
