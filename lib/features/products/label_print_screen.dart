/// طباعة ملصقات الباركود: اختيار المنتجات + الكمية + مقاس الملصق + طباعة.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';
import '../printing/label_builder.dart';
import '../printing/printer_setup_screen.dart';
import '../printing/thermal_printer_service.dart';

class LabelPrintScreen extends ConsumerStatefulWidget {
  const LabelPrintScreen({super.key, this.initialProductId});
  final int? initialProductId;

  @override
  ConsumerState<LabelPrintScreen> createState() => _LabelPrintScreenState();
}

class _LabelPrintScreenState extends ConsumerState<LabelPrintScreen> {
  final _search = TextEditingController();
  final Map<int, int> _counts = {}; // productId -> copies
  final Map<int, Product> _selected = {};
  LabelSize _size = LabelSize.presets.first;
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialProductId != null) {
      _loadInitial();
    }
  }

  Future<void> _loadInitial() async {
    final p = await ref.read(productRepoProvider).byId(widget.initialProductId!);
    if (p != null) {
      setState(() {
        _selected[p.id] = p;
        _counts[p.id] = 1;
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggle(Product p) {
    setState(() {
      if (_selected.containsKey(p.id)) {
        _selected.remove(p.id);
        _counts.remove(p.id);
      } else {
        _selected[p.id] = p;
        _counts[p.id] = 1;
      }
    });
  }

  Future<void> _print() async {
    if (_selected.isEmpty) {
      showSnack(context, 'اختر منتجًا واحدًا على الأقل', error: true);
      return;
    }
    final printer = ref.read(printerServiceProvider);
    final settings = ref.read(storeSettingsProvider).valueOrNull ?? StoreSettings.defaults;
    setState(() => _printing = true);
    try {
      if (printer.status != PrinterStatus.connected) {
        final ok = await printer.reconnectSaved(id: settings.lastPrinterId, name: settings.lastPrinterName);
        if (!ok) {
          if (mounted) {
            showSnack(context, 'لا توجد طابعة متصلة — افتح إعدادات الطباعة', error: true);
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const PrinterSetupScreen()));
          }
          return;
        }
      }
      final images = await LabelBuilder.renderBatch(
        productsWithCount: Map.fromEntries(_selected.entries.map((e) => MapEntry(e.value, _counts[e.key] ?? 1))),
        size: _size,
        currency: settings.currency,
      );
      await printer.printImages(images: images, paperMm: settings.printerPaperWidth);
      if (mounted) showSnack(context, 'تم إرسال ${images.length} ملصقًا للطابعة ✓', success: true);
    } on PrinterException catch (e) {
      if (mounted) showSnack(context, '${e.message}${e.hint != null ? ' — ${e.hint}' : ''}', error: true);
    } catch (e) {
      if (mounted) showSnack(context, 'فشلت طباعة الملصقات: $e', error: true);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(productListProvider);
    final currency = ref.watch(currencyProvider);
    final totalCopies = _counts.values.fold<int>(0, (a, b) => a + b);

    return Scaffold(
      appBar: AppBar(title: const Text('ملصقات الباركود')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _search,
                    onChanged: (v) => ref.read(productSearchProvider.notifier).state = v,
                    decoration: const InputDecoration(
                      hintText: 'ابحث عن منتج لإضافة ملصق…',
                      prefixIcon: Icon(Icons.search_rounded),
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PrinterSetupScreen())),
                  icon: const Icon(Icons.print_rounded),
                  tooltip: 'إعداد الطابعة',
                ),
              ],
            ),
          ),

          // إعدادات الملصق
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('مقاس الملصق', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: LabelSize.presets
                      .map((s) => ChoiceChip(
                            label: Text(s.name, style: const TextStyle(fontSize: 11.5)),
                            selected: s == _size,
                            onSelected: (_) => setState(() => _size = s),
                          ))
                      .toList(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          Expanded(
            child: async.when(
              loading: () => const LoadingView(),
              error: (e, _) => ErrorState(error: e),
              data: (products) => ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                itemCount: products.length,
                itemBuilder: (ctx, i) {
                  final p = products[i];
                  final selected = _selected.containsKey(p.id);
                  return Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      onTap: () => _toggle(p),
                      leading: Checkbox(
                        value: selected,
                        onChanged: (_) => _toggle(p),
                      ),
                      title: Text(p.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        '${Formatters.moneyFromCents(p.salePrice.cents, currency: currency)} · ${p.effectiveBarcode ?? 'بدون باركود'}',
                        style: const TextStyle(fontSize: 10.5),
                      ),
                      trailing: selected
                          ? SizedBox(
                              width: 96,
                              child: Row(
                                children: [
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.remove_circle_outline_rounded, size: 19),
                                    onPressed: () => setState(() {
                                      final c = _counts[p.id] ?? 1;
                                      if (c <= 1) {
                                        _toggle(p);
                                      } else {
                                        _counts[p.id] = c - 1;
                                      }
                                    }),
                                  ),
                                  Text('${_counts[p.id] ?? 1}', style: const TextStyle(fontWeight: FontWeight.w800)),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.add_circle_outline_rounded, size: 19),
                                    onPressed: () => setState(() => _counts[p.id] = (_counts[p.id] ?? 1) + 1),
                                  ),
                                ],
                              ),
                            )
                          : null,
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            height: 54,
            child: FilledButton.icon(
              onPressed: _printing || _selected.isEmpty ? null : _print,
              icon: _printing
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.print_rounded),
              label: Text('طباعة $totalCopies ملصق (${_selected.length} منتج)'),
            ),
          ),
        ),
      ),
    );
  }
}
