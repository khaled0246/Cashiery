/// تبويب "المزيد": بوابة لكل الوحدات (مشتريات، مرتجعات، مصروفات، ورديات،
/// تقارير، مستخدمون، إعدادات، نسخ احتياطي، وردية الحالة).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';
import '../backup/backup_screen.dart';
import '../expenses/expenses_screen.dart';
import '../printing/printer_setup_screen.dart';
import '../returns/returns_screen.dart';
import '../settings/settings_screen.dart';
import '../settings/users_screen.dart';
import '../shifts/shifts_screen.dart';
import '../suppliers/purchases_screen.dart';
import '../suppliers/suppliers_screen.dart';
import 'sub/held_carts_screen.dart';
import 'sub/low_stock_screen.dart';
import 'sub/reports_screen.dart';
import 'sub/sales_history_screen.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final shift = ref.watch(currentShiftProvider);
    final settings = ref.watch(storeSettingsProvider).valueOrNull;

    final items = <_MoreItem>[
      _MoreItem(
        icon: Icons.history_rounded,
        color: AppColors.primary,
        title: 'سجل المبيعات',
        subtitle: 'الفواتير، الإلغاء، والطباعة مرة أخرى',
        screen: const SalesHistoryScreen(),
      ),
      _MoreItem(
        icon: Icons.assignment_return_rounded,
        color: AppColors.danger,
        title: 'المرتجعات',
        subtitle: 'مرتجع كامل أو جزئي مع إعادة المخزون',
        screen: const ReturnsScreen(),
      ),
      _MoreItem(
        icon: Icons.inventory_rounded,
        color: AppColors.warning,
        title: 'المخزون والنواقص',
        subtitle: 'جرد، تنبيهات، وقيمة المخزون',
        screen: const LowStockScreen(),
      ),
      _MoreItem(
        icon: Icons.shopping_cart_rounded,
        color: AppColors.info,
        title: 'المشتريات',
        subtitle: 'فواتير شراء تُحدّث التكلفة والمخزون',
        screen: const PurchasesScreen(),
      ),
      _MoreItem(
        icon: Icons.local_shipping_rounded,
        color: AppColors.info,
        title: 'الموردون',
        subtitle: 'الديون والمدفوعات',
        screen: const SuppliersScreen(),
      ),
      _MoreItem(
        icon: Icons.receipt_long_rounded,
        color: const Color(0xFF8A6BBE),
        title: 'المصروفات',
        subtitle: 'تسجيل وإدارة مصروفات المحل',
        screen: const ExpensesScreen(),
      ),
      _MoreItem(
        icon: Icons.schedule_rounded,
        color: const Color(0xFF5B8DEF),
        title: 'الورديات',
        subtitle: shift != null ? 'وردية مفتوحة من ${Formatters.time(shift.openedAt)}' : 'فتح / إغلاق وردية',
        screen: const ShiftsScreen(),
        badge: shift != null ? 'مفتوحة' : null,
      ),
      _MoreItem(
        icon: Icons.bar_chart_rounded,
        color: AppColors.success,
        title: 'التقارير',
        subtitle: 'مبيعات، أرباح، مخزون، عملاء — PDF/Excel',
        screen: const ReportsScreen(),
      ),
      _MoreItem(
        icon: Icons.pause_circle_outline_rounded,
        color: AppColors.accent,
        title: 'الفواتير المعلّقة',
        subtitle: 'استرجاع فاتورة محفوظة',
        screen: const HeldCartsScreen(),
      ),
      _MoreItem(
        icon: Icons.print_rounded,
        color: AppColors.primary,
        title: 'الطابعة',
        subtitle: settings?.lastPrinterName ?? 'بحث وربط طابعة بلوتوث',
        screen: const PrinterSetupScreen(),
      ),
      if (user?.role.canManageUsers ?? false)
        _MoreItem(
          icon: Icons.group_rounded,
          color: const Color(0xFF8A6BBE),
          title: 'المستخدمون والصلاحيات',
          subtitle: 'مالك، مدير، كاشير',
          screen: const UsersScreen(),
        ),
      _MoreItem(
        icon: Icons.settings_rounded,
        color: Colors.blueGrey,
        title: 'الإعدادات',
        subtitle: 'بيانات المحل، الضريبة، قالب الفاتورة',
        screen: const SettingsScreen(),
      ),
      _MoreItem(
        icon: Icons.cloud_upload_rounded,
        color: AppColors.success,
        title: 'النسخ الاحتياطي',
        subtitle: 'نسخ واستعادة البيانات',
        screen: const BackupScreen(),
      ),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        // حالة الوردية
        _ShiftBanner(shift: shift),
        const SizedBox(height: 14),
        ...items.map((it) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _MenuTile(item: it),
            )),
        const SizedBox(height: 10),
        Center(
          child: Text('Cashiery v1.0 · يعمل بدون إنترنت',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11)),
        ),
      ],
    );
  }
}

class _MoreItem {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final Widget screen;
  final String? badge;
  _MoreItem({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.screen,
    this.badge,
  });
}

class _MenuTile extends StatelessWidget {
  final _MoreItem item;
  const _MenuTile({required this.item});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: isDark ? AppColors.darkSurface : Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => item.screen)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: item.color.withOpacity(0.12), borderRadius: BorderRadius.circular(11)),
                child: Icon(item.icon, color: item.color, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(item.title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                        if (item.badge != null) ...[
                          const SizedBox(width: 6),
                          Tag(text: item.badge!, color: AppColors.success),
                        ],
                      ],
                    ),
                    Text(item.subtitle, style: const TextStyle(fontSize: 11, color: Colors.grey),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const Icon(Icons.chevron_left_rounded, size: 18, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShiftBanner extends ConsumerWidget {
  final Shift? shift;
  const _ShiftBanner({required this.shift});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (shift == null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.1), borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            const Icon(Icons.schedule_rounded, color: AppColors.warning, size: 26),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('لا توجد وردية مفتوحة', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                  Text('افتح وردية لتتبع الكاش بدقة', style: TextStyle(fontSize: 11.5)),
                ],
              ),
            ),
            FilledButton.tonal(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 12)),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShiftsScreen())),
              child: const Text('فتح وردية', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      );
    }
    final user = ref.watch(currentUserProvider);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppColors.primary, AppColors.primaryDark]),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.schedule_rounded, color: Colors.white, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('وردية مفتوحة — ${shift!.userName}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13.5)),
                Text(
                  'بدأت ${Formatters.time(shift!.openedAt)} · رصيد افتتاحي ${Formatters.moneyFromCents(shift!.openingCash.cents, withSymbol: false)}',
                  style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                ),
              ],
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShiftsScreen())),
            child: Text(user?.role.name == 'cashier' ? 'تفاصيل' : 'إغلاق', style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
