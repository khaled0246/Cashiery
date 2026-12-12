/// معاينة الباركود على الشاشة (Code128 / EAN13 بحسب صيغة الكود).
library;

import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';

class BarcodePreview extends StatelessWidget {
  final String code;
  final double height;

  const BarcodePreview({super.key, required this.code, this.height = 64});

  @override
  Widget build(BuildContext context) {
    final isNumeric13 = RegExp(r'^\d{13}$').hasMatch(code);
    final isNumeric8 = RegExp(r'^\d{8}$').hasMatch(code);
    final type = isNumeric13
        ? Barcode.ean13()
        : isNumeric8
            ? Barcode.ean8()
            : Barcode.code128();

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.withOpacity(0.25)),
      ),
      child: Column(
        children: [
          SizedBox(
            height: height,
            child: BarcodeWidget(
              barcode: type,
              data: code,
              drawText: true,
              style: const TextStyle(fontSize: 11, color: Colors.black, fontWeight: FontWeight.w600),
              errorBuilder: (ctx, err) => Center(
                child: Text('باركود غير صالح لهذه الصيغة: $err',
                    style: const TextStyle(fontSize: 10, color: Colors.red), textAlign: TextAlign.center),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
