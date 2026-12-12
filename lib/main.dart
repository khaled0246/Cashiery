import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/providers.dart';
import 'data/db/app_database.dart';
import 'domain/entities/models.dart';

/// نقطة الدخول.
///
/// ملاحظة أداء: نفتح قاعدة البيانات قبل runApp حتى لا تظهر شاشة بيضاء،
/// ونتعامل مع أي خطأ بفتح التطبيق على شاشة إرشاد.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  // تهيئة قاعدة البيانات (Offline-First).
  // استخدم فتحًا محميًا: لا تُسقط التطبيق لو فشل الإقلاع
  try {
    await AppDatabase.instance.open();
  } catch (e) {
    // في حال فشل الفتح (مثلاً ملف تالف) نعرض رسالة إرشاد بدل شاشة بيضاء.
    runApp(_FatalErrorApp(error: '$e'));
    return;
  }

  // نسخة احتياطية تلقائية يومية (لو مفعّلة) — لا تعطّل الإقلاع.
  final container = ProviderContainer();
  try {
    final settings = await container.read(settingsRepoProvider).load();
    if (settings.autoBackup) {
      // لا ننتظر طويلًا: ننفّذها في الخلفية بعد أول إطار.
      Future<void>(() async {
        try {
          await container.read(backupServiceProvider).autoBackupIfNeeded();
        } catch (_) {}
      });
    }
    // الوردية المفتوحة (إن وُجدت)
    final shift = await container.read(shiftRepoProvider).currentOpen();
    if (shift != null) container.read(currentShiftProvider.notifier).state = shift;
  } catch (_) {
    // تجاهل: التطبيق يجب أن يفتح دائمًا
  }

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const CashieryApp(),
    ),
  );
}

/// أدوات تشخيصية: يُستخدم في الدعم الفني/testing.
class AppDiagnostics {
  static bool get isReady => AppDatabase.instance.isOpen;
  static UserRole? lastRole;
}

/// شاشة خطأ قاتل عند تعذّر فتح قاعدة البيانات.
class _FatalErrorApp extends StatelessWidget {
  const _FatalErrorApp({required this.error});
  final String error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.storage_rounded, size: 56, color: Colors.red),
                  const SizedBox(height: 12),
                  const Text('تعذّر فتح قاعدة البيانات', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text(error, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                  const SizedBox(height: 12),
                  const Text('جرّب إعادة تثبيت التطبيق أو استعادة نسخة احتياطية.',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
