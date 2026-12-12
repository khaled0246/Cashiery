/// استيراد/تصدير Excel (xlsx) للمنتجات والعملاء، وقوالب جاهزة.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class ExcelService {
  /// بناء ملف xlsx من صفوف نصية.
  static Uint8List buildWorkbook({required String sheetName, required List<List<String>> rows}) {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();
    if (defaultSheet != null && defaultSheet != sheetName) {
      excel.rename(defaultSheet, sheetName);
    }
    final sheet = excel[sheetName];
    for (final row in rows) {
      sheet.appendRow(row.map<CellValue>((c) {
        // محاولة إدخال الأرقام كأرقام لتسهيل الفرز في Excel
        final n = num.tryParse(c);
        return n != null ? DoubleCellValue(n.toDouble()) : TextCellValue(c);
      }).toList());
    }
    final bytes = excel.save();
    return Uint8List.fromList(bytes ?? const []);
  }

  /// اختيار ملف xlsx/CSV من الجهاز وقراءته كصفوف نصية.
  static Future<List<List<String>>?> pickAndRead() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls', 'csv'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) return null;

    // CSV بسيط
    if ((file.extension ?? '').toLowerCase() == 'csv') {
      final text = String.fromCharCodes(bytes);
      return text.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).map((l) => l.split(',')).toList();
    }

    final excel = Excel.decodeBytes(bytes);
    final rows = <List<String>>[];
    for (final table in excel.tables.keys) {
      for (final row in excel.tables[table]!.rows) {
        rows.add(row.map((c) => c?.value?.toString() ?? '').toList());
      }
      break; // الورقة الأولى فقط
    }
    return rows;
  }

  /// حفظ ملف في مجلد مؤقت ومشاركته.
  static Future<void> saveAndShare(Uint8List bytes, String filename) async {
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/$filename';
    await FileWriter.write(path, bytes); // اكتب أولًا ثم شارك
    await Share.shareXFiles(
      [XFile(path, mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')],
      subject: filename,
    );
  }

  /// قالب استيراد المنتجات (للتنزيل).
  static Uint8List productTemplate() => buildWorkbook(sheetName: 'products', rows: [
        ['name', 'barcode', 'category', 'cost_price', 'sale_price', 'stock_qty', 'unit', 'min_qty'],
        ['مياه معدنية 600مل', '6221031000123', 'مشروبات', '3.00', '5.00', '100', 'piece', '10'],
        ['شيبسي كبير', '6221031000451', 'أغذية', '6.00', '10.00', '50', 'piece', '5'],
      ]);
}

/// كتابة ملفات بسيطة (بدون اعتماد إضافي).
class FileWriter {
  static Future<void> write(String path, List<int> bytes) async {
    final f = File(path);
    await f.writeAsBytes(bytes, flush: true);
  }
}
