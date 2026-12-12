/// شاشة الطباعة: بحث وإقران طابعة بلوتوث، حفظها، إعادة اتصال تلقائي، وطباعة تجريبية.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets.dart';
import 'thermal_printer_service.dart';

class PrinterSetupScreen extends ConsumerStatefulWidget {
  const PrinterSetupScreen({super.key});

  @override
  ConsumerState<PrinterSetupScreen> createState() => _PrinterSetupScreenState();
}

class _PrinterSetupScreenState extends ConsumerState<PrinterSetupScreen> {
  StreamSubscription<List<PrinterDevice>>? _sub;
  List<PrinterDevice> _devices = [];
  bool _scanning = false;
  String? _connectingId;
  String? _error;
  String? _hint;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startScan());
  }

  @override
  void dispose() {
    _sub?.cancel();
    ref.read(printerServiceProvider).stopScan();
    super.dispose();
  }

  Future<void> _startScan() async {
    final printer = ref.read(printerServiceProvider);
    setState(() {
      _scanning = true;
      _error = null;
      _hint = null;
      _devices = [];
    });
    try {
      await _sub?.cancel();
      await printer.checkAvailability();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (!mounted) return;
      _sub = printer.discover(timeout: const Duration(seconds: 10)).listen(
        (devices) {
          if (!mounted) return;
          // الأقوى إشارة أولًا
          final sorted = [...devices]..sort((a, b) => (b.rssi ?? -200).compareTo(a.rssi ?? -200));
          setState(() {
            _devices = sorted;
            _scanning = false;
          });
        },
        onError: (e) {
          if (!mounted) return;
          setState(() {
            _scanning = false;
            _error = e is PrinterException ? e.message : 'تعذّر البحث عن الطابعات';
            _hint = e is PrinterException ? e.hint : null;
          });
        },
      );
      // مؤشر انتهاء المهلة
      Timer(const Duration(seconds: 11), () {
        if (mounted && _scanning) setState(() => _scanning = false);
      });
    } catch (e) {
      setState(() {
        _scanning = false;
        _error = e is PrinterException ? e.message : 'تعذّر بدء البحث';
        _hint = e is PrinterException ? e.hint : null;
      });
    }
  }

  Future<void> _connect(PrinterDevice device) async {
    final printer = ref.read(printerServiceProvider);
    setState(() => _connectingId = device.id);
    try {
      await printer.connect(device);
      await printer.stopScan();
      // حفظ آخر طابعة في الإعدادات
      await ref.read(storeSettingsProvider.notifier).updateSettings((s) => s.copyWith(
            lastPrinterId: device.id,
            lastPrinterName: device.name,
          ));
      if (mounted) {
        setState(() => _connectingId = null);
        showSnack(context, 'تم الاتصال بـ ${device.name} ✓', success: true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _connectingId = null);
        final msg = e is PrinterException ? '${e.message}${e.hint != null ? ' — ${e.hint}' : ''}' : '$e';
        showSnack(context, msg, error: true);
      }
    }
  }

  Future<void> _testPrint() async {
    final printer = ref.read(printerServiceProvider);
    final settings = ref.read(storeSettingsProvider).valueOrNull;
    try {
      await printer.printTest(paperMm: settings?.printerPaperWidth ?? 58);
      if (mounted) showSnack(context, 'تم إرسال صفحة الاختبار ✓ — تحقق من وضوح النص', success: true);
    } on PrinterException catch (e) {
      if (mounted) showSnack(context, '${e.message}${e.hint != null ? ' — ${e.hint}' : ''}', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final printer = ref.watch(printerServiceProvider);
    final settings = ref.watch(storeSettingsProvider).valueOrNull;
    final connected = printer.connectedPrinter;
    final paper = settings?.printerPaperWidth ?? 58;

    return Scaffold(
      appBar: AppBar(
        title: const Text('الطابعة'),
        actions: [
          IconButton(
            tooltip: 'بحث',
            onPressed: _scanning ? null : _startScan,
            icon: _scanning
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // حالة الاتصال
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: (connected != null ? AppColors.success : AppColors.warning).withOpacity(0.1),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Icon(connected != null ? Icons.print_rounded : Icons.print_disabled_rounded,
                    color: connected != null ? AppColors.success : AppColors.warning, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(connected != null ? 'الطابعة متصلة' : 'لا توجد طابعة متصلة',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                      Text(connected?.name ?? 'ابحث واختر طابعتك من القائمة',
                          style: const TextStyle(fontSize: 12.5)),
                    ],
                  ),
                ),
                if (connected != null)
                  IconButton(
                    tooltip: 'قطع الاتصال',
                    onPressed: () async {
                      await printer.disconnect();
                      setState(() {});
                    },
                    icon: const Icon(Icons.link_off_rounded, color: AppColors.danger),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // إعدادات الورق + اختبار
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('مقاس الورق', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 58, label: Text('58mm')),
                    ButtonSegment(value: 80, label: Text('80mm')),
                  ],
                  selected: {paper},
                  onSelectionChanged: (v) => ref
                      .read(storeSettingsProvider.notifier)
                      .updateSettings((s) => s.copyWith(printerPaperWidth: v.first)),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: connected == null ? null : _testPrint,
                        icon: const Icon(Icons.description_outlined, size: 18),
                        label: const Text('طباعة تجريبية'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => ref.read(printerServiceProvider).stopScan(),
                        icon: const Icon(Icons.stop_circle_outlined, size: 18),
                        label: const Text('إيقاف البحث'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'ملاحظة: الفواتير تُطبع كصورة لدعم العربية بشكل كامل — تأكد من وضوح الطباعة مع الطباعة التجريبية.',
                  style: TextStyle(fontSize: 10.5, color: Colors.grey, height: 1.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // الأخطاء
          if (_error != null)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AppColors.danger.withOpacity(0.08), borderRadius: BorderRadius.circular(14)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 18),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_error!, style: const TextStyle(fontSize: 12.5, color: AppColors.danger))),
                    ],
                  ),
                  if (_hint != null) ...[
                    const SizedBox(height: 6),
                    Text(_hint!, style: const TextStyle(fontSize: 11.5, height: 1.5)),
                  ],
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _startScan,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),

          // قائمة الطابعات
          Row(
            children: [
              const Text('الطابعات المكتشفة', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              if (_scanning) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          const SizedBox(height: 8),
          if (_devices.isEmpty && !_scanning)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(Icons.bluetooth_searching_rounded, size: 46, color: Colors.grey),
                  SizedBox(height: 10),
                  Text('لم يتم العثور على طابعات', style: TextStyle(fontWeight: FontWeight.w600)),
                  SizedBox(height: 4),
                  Text(
                    'تأكد أن الطابعة مشغّلة وفي وضع الاقتران، وأن البلوتوث مفعّل، ثم اضغط تحديث.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11.5, color: Colors.grey, height: 1.5),
                  ),
                ],
              ),
            )
          else
            ..._devices.map((d) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    leading: const CircleAvatar(
                      backgroundColor: Color(0x1A1E8E6E),
                      child: Icon(Icons.print_rounded, color: AppColors.primary),
                    ),
                    title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                    subtitle: Text('الإشارة: ${d.rssi ?? '—'} dBm',
                        style: const TextStyle(fontSize: 11)),
                    trailing: _connectingId == d.id
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : TextButton(
                            onPressed: () => _connect(d),
                            child: Text(connected?.id == d.id ? 'متصلة' : 'اتصال'),
                          ),
                  ),
                )),
        ],
      ),
    );
  }
}
