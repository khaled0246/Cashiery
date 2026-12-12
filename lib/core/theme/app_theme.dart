/// الثيم والألوان — تصميم هادئ وعصري، خط Tajawal، دعم الوضع الداكن.
library;

import 'package:flutter/material.dart';

class AppColors {
  // أخضر هادئ أساسي (يناسب تطبيق بيع/محاسبة)
  static const Color primary = Color(0xFF1E8E6E);
  static const Color primaryDark = Color(0xFF116B52);
  static const Color primaryLight = Color(0xFFE3F4EF);
  static const Color accent = Color(0xFFE0A33E);
  static const Color danger = Color(0xFFD5534B);
  static const Color warning = Color(0xFFE08C2C);
  static const Color success = Color(0xFF2E9E5B);
  static const Color info = Color(0xFF3D7EBF);

  static const Color lightBg = Color(0xFFF6F7F9);
  static const Color lightSurface = Colors.white;
  static const Color darkBg = Color(0xFF121517);
  static const Color darkSurface = Color(0xFF1B2023);
  static const Color darkElevated = Color(0xFF232A2E);

  static const Color textLight = Color(0xFF1B2621);
  static const Color textMutedLight = Color(0xFF6B7A74);
  static const Color textDark = Color(0xFFEAF1EE);
  static const Color textMutedDark = Color(0xFF9BAAA4);
}

class AppTheme {
  static const String fontFamily = 'Tajawal';

  static ThemeData light() => _base(Brightness.light);
  static ThemeData dark() => _base(Brightness.dark);

  static ThemeData _base(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: brightness,
      primary: isDark ? const Color(0xFF4FD1A5) : AppColors.primary,
      secondary: AppColors.accent,
      error: AppColors.danger,
      surface: isDark ? AppColors.darkSurface : AppColors.lightSurface,
    );

    final textTheme = TextTheme(
      displaySmall: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700, color: isDark ? AppColors.textDark : AppColors.textLight),
      headlineMedium: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700, fontSize: 24, color: isDark ? AppColors.textDark : AppColors.textLight),
      titleLarge: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700, fontSize: 19, color: isDark ? AppColors.textDark : AppColors.textLight),
      titleMedium: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600, fontSize: 16, color: isDark ? AppColors.textDark : AppColors.textLight),
      bodyLarge: TextStyle(fontFamily: fontFamily, fontSize: 15, color: isDark ? AppColors.textDark : AppColors.textLight),
      bodyMedium: TextStyle(fontFamily: fontFamily, fontSize: 13.5, color: isDark ? AppColors.textDark : AppColors.textLight),
      bodySmall: TextStyle(fontFamily: fontFamily, fontSize: 12, color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight),
      labelLarge: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600, fontSize: 15, color: isDark ? AppColors.textDark : AppColors.textLight),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      textTheme: textTheme,
      cardTheme: CardThemeData(
        elevation: 0,
        color: isDark ? AppColors.darkSurface : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        margin: EdgeInsets.zero,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
        foregroundColor: isDark ? AppColors.textDark : AppColors.textLight,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontWeight: FontWeight.w700,
          fontSize: 19,
          color: isDark ? AppColors.textDark : AppColors.textLight,
        ),
      ),
      // أزرار كبيرة مناسبة للاستخدام بيد واحدة
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 54),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700, fontSize: 16),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(64, 54),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700, fontSize: 16),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? AppColors.darkElevated : const Color(0xFFF0F2F4),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.danger, width: 1.2),
        ),
        hintStyle: TextStyle(fontFamily: fontFamily, color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight),
        labelStyle: TextStyle(fontFamily: fontFamily, color: isDark ? AppColors.textMutedDark : AppColors.textMutedLight),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        labelStyle: TextStyle(fontFamily: fontFamily, fontSize: 13),
      ),
      dividerTheme: DividerThemeData(color: isDark ? Colors.white12 : const Color(0xFFE6E9EC), thickness: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        contentTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 14),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
        indicatorColor: scheme.primary.withOpacity(0.14),
        labelTextStyle: WidgetStatePropertyAll(TextStyle(fontFamily: fontFamily, fontSize: 12, fontWeight: FontWeight.w600)),
        height: 68,
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700, fontSize: 18, color: isDark ? AppColors.textDark : AppColors.textLight),
        contentTextStyle: TextStyle(fontFamily: fontFamily, fontSize: 14, color: isDark ? AppColors.textDark : AppColors.textLight),
      ),
    );
  }
}

/// مسافات موحدة.
class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
}
