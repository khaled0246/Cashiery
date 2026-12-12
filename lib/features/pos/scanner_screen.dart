/// شاشة المسح — مسح متواصل (كل باركود يُضاف للسلة فورًا)، مع صوت واهتزاز،
/// فلاش، إدخال يدوي، وإضافة سريعة لمنتج غير موجود.
library;

import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:vibration/vibration.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../domain/entities/models.dart';
import '../more/sub/held_carts_screen.dart';
import '../products/product_form_screen.dart';
import 'cart_sheet.dart';

class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({super.key, this.forStock = false, this.onScanned});
  final bool forStock;
  final Future<void> Function(Product)? onScanned;

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
      BarcodeFormat.qrCode,
      BarcodeFormat.itf,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code93,
      BarcodeFormat.codabar,
    ],
  );

  final AudioPlayer _player = AudioPlayer();
  String? _lastCode;
  DateTime _lastTime = DateTime.fromMillisecondsSinceEpoch(0);
  bool _torch = false;
  bool _busy = false;
  int _heldCount = 0;
  Product? _lastAdded;
  int _sessionCount = 0;

  @override
  void initState() {
    super.initState();
    _preloadSound();
    _loadHeldCount();
  }

  Future<void> _loadHeldCount() async {
    try {
      final carts = await ref.read(saleRepoProvider).heldCarts();
      if (mounted) setState(() => _heldCount = carts.length);
    } catch (_) {}
  }

  Future<void> _preloadSound() async {
    try {
      await _player.setSource(AssetSource('sounds/beep.wav'));
    } catch (_) {}
  }

  @override
  void dispose() {
    _controller.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _feedback() async {
    try {
      await _player.stop();
      await _player.resume();
    } catch (_) {}
    try {
      if (await Vibration.hasVibrator() == true) {
        Vibration.vibrate(duration: 45, amplitude: 90);
      }
    } catch (_) {}
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy) return;
    final raw = capture.barcodes
        .map((b) => b.rawValue)
        .whereType<String>()
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .firstOrNull;
    if (raw == null) return;
    // منع التكرار السريع لنفس الكود
    final now = DateTime.now();
    if (raw == _lastCode && now.difference(_lastTime) < const Duration(milliseconds: 1600)) return;
    _lastCode = raw;
    _lastTime = now;
    await handleBarcode(raw);
  }

  /// منطق مشترك: البحث عن المنتج، إضافة، أو فتح شاشة إضافة سريعة.
  Future<void> handleBarcode(String code) async {
    if (_busy) return;
    _busy = true;
    try {
      final repo = ref.read(productRepoProvider);
      final product = await repo.byBarcode(code);
      if (product == null) {
        await _feedback();
        if (!mounted) return;
        await _showNotFound(code);
        return;
      }
      if (widget.forStock) {
        await _feedback();
        await widget.onScanned?.call(product);
        return;
      }
      final added = ref.read(cartProvider.notifier).addProduct(product);
      await _feedback();
      setState(() {
        _lastAdded = product;
        _sessionCount++;
      });
      HapticFeedback.lightImpact();
      if (!added) {
        // المنتج موجود بالسلة — نُظهر تحديث الكمية
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _showNotFound(String code) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.15), shape: BoxShape.circle),
                  child: const Icon(Icons.qr_code_2_rounded, color: AppColors.warning, size: 28),
                ),
                const SizedBox(height: 12),
                const Text('الباركود غير موجود', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text('كود: $code', style: const TextStyle(fontSize: 13, letterSpacing: 1)),
                const SizedBox(height: 6),
                const Text('هل تريد إضافة منتج جديد بهذا الباركود الآن؟', style: TextStyle(fontSize: 12.5)),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('إضافة منتج جديد'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('تجاهل ومتابعة المسح'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result == true && mounted) {
      final created = await Navigator.push<Product>(
        context,
        MaterialPageRoute(builder: (_) => ProductFormScreen(initialBarcode: code)),
      );
      if (created != null && mounted) {
        if (widget.forStock) {
          await widget.onScanned?.call(created);
        } else {
          ref.read(cartProvider.notifier).addProduct(created);
          setState(() {
            _lastAdded = created;
            _sessionCount++;
          });
          await _feedback();
        }
      }
    }
  }

  Future<void> _manualInput() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إدخال باركود يدوي'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(hintText: 'مثال: 6221031000123'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('بحث')),
        ],
      ),
    );
    if (code != null && code.trim().isNotEmpty) {
      await handleBarcode(code.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final settings = ref.watch(storeSettingsProvider).valueOrNull;
    final totals = cart.totalsWith(settings ?? StoreSettings.defaults);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
              errorBuilder: (context, error, child) => _CameraError(error: error),
            ),
          ),
          // إطار المسح
          Center(
            child: IgnorePointer(
              child: Container(
                width: 260,
                height: 180,
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.primary, width: 3),
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            ),
          ),
          // الشريط العلوي
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      _RoundIconButton(
                        icon: Icons.close_rounded,
                        onTap: () => Navigator.pop(context),
                        tooltip: 'إغلاق',
                      ),
                      const Spacer(),
                      if (_sessionCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                          child: Text('تم مسح $_sessionCount',
                              style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                      const Spacer(),
                      if (!widget.forStock)
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            _RoundIconButton(
                              icon: Icons.pause_circle_outline_rounded,
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const HeldCartsScreen()),
                                );
                                _loadHeldCount();
                                if (mounted) setState(() {});
                              },
                              tooltip: 'الفواتير المعلّقة',
                            ),
                            if (_heldCount > 0)
                              Positioned(
                                top: -2,
                                right: -2,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: const BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
                                  child: Text('$_heldCount',
                                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                                ),
                              ),
                          ],
                        ),
                      const SizedBox(width: 8),
                      _RoundIconButton(
                        icon: _torch ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                        onTap: () async {
                          await _controller.toggleTorch();
                          setState(() => _torch = !_torch);
                        },
                        tooltip: 'الفلاش',
                      ),
                      const SizedBox(width: 8),
                      _RoundIconButton(
                        icon: Icons.keyboard_rounded,
                        onTap: _manualInput,
                        tooltip: 'إدخال يدوي',
                      ),
                    ],
                  ),
                ),
                // آخر منتج تمت إضافته
                if (_lastAdded != null)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 12)],
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(_lastAdded!.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                        ),
                        Text(
                          Formatters.moneyFromCents(_lastAdded!.salePrice.cents),
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                        ),
                      ],
                    ),
                  ),
                const Spacer(),
                // شريط السلة السفلي
                if (!widget.forStock)
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: cart.isEmpty
                        ? Container(
                            key: const ValueKey('empty'),
                            margin: const EdgeInsets.all(16),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(14)),
                            child: const Text(
                              'وجّه الكاميرا نحو الباركود — كل منتج يُضاف للسلة تلقائيًا',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white70, fontSize: 12.5),
                            ),
                          )
                        : Container(
                            key: const ValueKey('cart'),
                            margin: const EdgeInsets.all(12),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: AppColors.primary.withOpacity(0.12),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text('${cart.lines.length} صنف',
                                          style: const TextStyle(fontSize: 11, color: AppColors.primary, fontWeight: FontWeight.w700)),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        cart.lines.map((l) => l.product.name).take(2).join(' · '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    Text(
                                      Formatters.moneyFromCents(totals.total.cents),
                                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton(
                                        onPressed: () => showCartSheet(context),
                                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                                        child: const Text('عرض السلة'),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      flex: 2,
                                      child: FilledButton.icon(
                                        onPressed: () {
                                          Navigator.pop(context);
                                          showCartSheet(context);
                                        },
                                        style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                                        icon: const Icon(Icons.point_of_sale_rounded, size: 18),
                                        label: const Text('إتمام البيع'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  const _RoundIconButton({required this.icon, required this.onTap, required this.tooltip});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black45,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(11),
            child: Icon(icon, color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }
}

class _CameraError extends StatelessWidget {
  final MobileScannerException error;
  const _CameraError({required this.error});

  @override
  Widget build(BuildContext context) {
    final message = switch (error.errorCode) {
      MobileScannerErrorCode.permissionDenied =>
        'لم يتم منح صلاحية الكاميرا.\nافتح إعدادات التطبيق وفعّل صلاحية الكاميرا ثم أعد المحاولة.',
      MobileScannerErrorCode.unsupported => 'الكاميرا غير مدعومة على هذا الجهاز.',
      _ => 'تعذّر تشغيل الكاميرا.\nيمكنك استخدام زر الإدخال اليدوي للباركود.',
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_off_rounded, color: Colors.white54, size: 54),
            const SizedBox(height: 14),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.6)),
            const SizedBox(height: 20),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54)),
              onPressed: () => Navigator.pop(context),
              child: const Text('رجوع'),
            ),
          ],
        ),
      ),
    );
  }
}
