import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/providers.dart';
import 'core/theme/app_theme.dart';
import 'domain/entities/models.dart';
import 'features/auth/login_screen.dart';
import 'features/home/home_shell.dart';

/// جذر التطبيق: RTL افتراضي، عربي/إنجليزي، وضع داكن.
class CashieryApp extends ConsumerWidget {
  const CashieryApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(storeSettingsProvider).valueOrNull ?? StoreSettings.defaults;
    final themeMode = ref.watch(themeModeProvider);
    final isArabic = settings.language != 'en';

    return MaterialApp(
      title: 'Cashiery',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      locale: Locale(settings.language),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        // فرض RTL للعربية، وضبط ارتفاع سطر النص لتحسين القراءة العربية
        return Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: MediaQuery.of(context).textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 1.3),
            ),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
      home: const _RootGate(),
    );
  }
}

/// توجيه أولي: شاشة الدخول ثم الهيكل الرئيسي.
class _RootGate extends ConsumerWidget {
  const _RootGate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) {
      return const LoginScreen();
    }
    return const HomeShell();
  }
}
