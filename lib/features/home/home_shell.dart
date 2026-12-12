/// الهيكل الرئيسي: شريط تنقل سفلي (5 تبويبات) + حفظ الحالة بين التبويبات.
library;

import 'package:characters/characters.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../customers/customers_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../more/more_screen.dart';
import '../pos/pos_screen.dart';
import '../products/products_screen.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;

  final _screens = const [
    DashboardScreen(),
    PosScreen(),
    ProductsScreen(),
    CustomersScreen(),
    MoreScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final user = ref.watch(currentUserProvider);
    final cartCount = ref.watch(cartProvider).lines.length;

    return Scaffold(
      body: IndexedStack(index: _index, children: _screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.dashboard_outlined),
            selectedIcon: const Icon(Icons.dashboard_rounded),
            label: s.dashboard,
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: cartCount > 0,
              label: Text('$cartCount'),
              child: const Icon(Icons.point_of_sale_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: cartCount > 0,
              label: Text('$cartCount'),
              child: const Icon(Icons.point_of_sale_rounded),
            ),
            label: s.sell,
          ),
          NavigationDestination(
            icon: const Icon(Icons.inventory_2_outlined),
            selectedIcon: const Icon(Icons.inventory_2_rounded),
            label: s.products,
          ),
          NavigationDestination(
            icon: const Icon(Icons.people_outline_rounded),
            selectedIcon: const Icon(Icons.people_rounded),
            label: s.customers,
          ),
          NavigationDestination(
            icon: const Icon(Icons.more_horiz_rounded),
            selectedIcon: const Icon(Icons.more_horiz_rounded),
            label: s.more,
          ),
        ],
      ),
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.storefront_rounded, size: 20, color: AppColors.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                ref.watch(storeSettingsProvider).valueOrNull?.storeName ?? s.appName,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          if (user != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: PopupMenuButton<String>(
                tooltip: 'الحساب',
                onSelected: (v) {
                  if (v == 'logout') {
                    ref.read(currentUserProvider.notifier).state = null;
                  } else if (v == 'settings') {
                    setState(() => _index = 4);
                  }
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem(
                    enabled: false,
                    child: Text('${user.name} · ${user.role.arabicLabel}',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(value: 'settings', child: Text('الإعدادات')),
                  const PopupMenuItem(value: 'logout', child: Text('تسجيل الخروج')),
                ],
                child: CircleAvatar(
                  radius: 17,
                  backgroundColor: AppColors.primary.withOpacity(0.15),
                  child: Text(
                    user.name.trim().isEmpty ? '?' : user.name.trim().characters.first,
                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
