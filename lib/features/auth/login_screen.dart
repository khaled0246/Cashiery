/// شاشة الدخول بـPIN — مع لوحة أرقام كبيرة، رسائل واضحة، ومنع المحاولات المتكررة.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _pin = StringBuffer();
  bool _busy = false;
  String? _error;
  int _failedAttempts = 0;
  DateTime? _lockedUntil;
  Timer? _lockTimer;

  static const int maxPinLength = 6;

  void _onDigit(String d) {
    if (_busy) return;
    if (_lockedUntil != null && DateTime.now().isBefore(_lockedUntil!)) return;
    setState(() {
      _error = null;
      if (_pin.length < maxPinLength) _pin.write(d);
    });
    if (_pin.length == maxPinLength) {
      // عند الوصول للحد الأقصى نتحقق فورًا (بدون انتظار زر التأكيد)
      _tryLogin(force: true);
    } else if (_pin.length == 4) {
      // نحاول التحقق عند 4 أرقام، لكن نسمح بمواصلة الإدخال لو كان الـPIN أطول
      _tryLogin(minLength: 4);
    }
  }

  void _onBackspace() {
    if (_pin.isEmpty) return;
    setState(() {
      final s = _pin.toString();
      _pin.clear();
      _pin.write(s.substring(0, s.length - 1));
      _error = null;
    });
  }

  Future<void> _tryLogin({int? minLength, bool force = false}) async {
    if (_busy) return;
    final pin = _pin.toString();
    if (pin.length < (minLength ?? 4)) return;
    setState(() => _busy = true);
    try {
      final user = await ref.read(userRepoProvider).login(pin);
      if (user == null) {
        // لو الـPIN المحتمل 4 أرقام لكن المستخدم قد يكون له PIN أطول،
        // نبقى صامتين أثناء الكتابة ونجرّب مرة أخرى عند الوصول للحد الأقصى
        // أو عند ضغط "تأكيد" صراحةً.
        if (!force && pin.length < maxPinLength) {
          setState(() => _busy = false);
          return;
        }
        _handleFailure();
        return;
      }
      ref.read(currentUserProvider.notifier).state = user;
    } catch (e) {
      setState(() {
        _busy = false;
        _error = 'تعذّر تسجيل الدخول، حاول مرة أخرى';
      });
    }
  }

  void _handleFailure() {
    _failedAttempts++;
    final lockSeconds = _failedAttempts >= 5 ? 60 : (_failedAttempts >= 3 ? 15 : 0);
    setState(() {
      _busy = false;
      _pin.clear();
      _error = lockSeconds > 0
          ? 'تم إدخال PIN خطأ عدة مرات — انتظر $lockSeconds ثانية'
          : 'PIN غير صحيح، حاول مرة أخرى (${(5 - _failedAttempts).clamp(1, 5)} محاولات متبقية)';
    });
    if (lockSeconds > 0) {
      _lockedUntil = DateTime.now().add(Duration(seconds: lockSeconds));
      _lockTimer?.cancel();
      _lockTimer = Timer(Duration(seconds: lockSeconds + 1), () {
        if (mounted) setState(() => _lockedUntil = null);
      });
    }
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    super.dispose();
  }

  bool get _locked => _lockedUntil != null && DateTime.now().isBefore(_lockedUntil!);

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final settings = ref.watch(storeSettingsProvider).valueOrNull;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // الشعار
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [AppColors.primary, AppColors.primaryDark],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: const Icon(Icons.storefront_rounded, color: Colors.white, size: 46),
                  ),
                  const SizedBox(height: 16),
                  Text(settings?.storeName ?? 'كاشيري',
                      style: Theme.of(context).textTheme.headlineMedium, textAlign: TextAlign.center),
                  const SizedBox(height: 4),
                  Text('أدخل رمز الدخول للمتابعة', style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 28),

                  // نقاط الـPIN
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(
                      // نعرض 4 نقاط افتراضيًا (طول الـPIN الشائع) ونزيدها تدريجيًا حتى 6
                      _pin.length > 4 ? _pin.length : 4,
                      (i) => AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _pin.length
                              ? Theme.of(context).colorScheme.primary
                              : (isDark ? Colors.white12 : const Color(0xFFE0E5E8)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 24,
                    child: _error == null
                        ? null
                        : Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 13), textAlign: TextAlign.center),
                  ),
                  const SizedBox(height: 12),

                  // لوحة الأرقام
                  Opacity(
                    opacity: _locked ? 0.4 : 1,
                    child: AbsorbPointer(
                      absorbing: _locked || _busy,
                      child: _PinPad(onDigit: _onDigit, onBackspace: _onBackspace),
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: (_busy || _locked) ? null : () => _tryLogin(force: true),
                    child: _busy
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                        : Text(s.confirm),
                  ),
                  const SizedBox(height: 12),
                  Text('الافتراضي للمالك الجديد: 1234 — يمكن تغييره من الإعدادات',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
                      textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinPad extends StatelessWidget {
  const _PinPad({required this.onDigit, required this.onBackspace});

  final void Function(String) onDigit;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: row
                  .map((d) => Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: _PinKey(label: d, onTap: () => onDigit(d)),
                        ),
                      ))
                  .toList(),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              const Expanded(child: SizedBox()),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: _PinKey(label: '0', onTap: () => onDigit('0')),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: SizedBox(
                    height: 64,
                    child: TextButton(
                      onPressed: onBackspace,
                      child: const Icon(Icons.backspace_outlined),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PinKey extends StatelessWidget {
  const _PinKey({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: isDark ? AppColors.darkElevated : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: SizedBox(
          height: 64,
          child: Center(
            child: Text(label, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: isDark ? Colors.white : Colors.black87)),
          ),
        ),
      ),
    );
  }
}
