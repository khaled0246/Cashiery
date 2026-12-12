/// المستخدمون والصلاحيات: مالك/مدير/كاشير، دخول بـPIN، تعطيل/تفعيل.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';

class UsersScreen extends ConsumerWidget {
  const UsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(usersProvider);
    final me = ref.watch(currentUserProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('المستخدمون'),
        actions: [
          IconButton(
            tooltip: 'مستخدم جديد',
            onPressed: () async {
              final done = await _addUser(context, ref);
              if (done) ref.invalidate(usersProvider);
            },
            icon: const Icon(Icons.person_add_alt_1_rounded),
          ),
        ],
      ),
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(usersProvider)),
        data: (users) => ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AppColors.info.withOpacity(0.08), borderRadius: BorderRadius.circular(14)),
              child: const Row(
                children: [
                  Icon(Icons.info_outline_rounded, color: AppColors.info, size: 18),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'الكاشير لا يرى الأرباح ولا أسعار الشراء ولا التقارير المالية. '
                      'يمكن تغيير الـPIN في أي وقت من هنا.',
                      style: TextStyle(fontSize: 11.5, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ...users.map((u) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    leading: CircleAvatar(
                      backgroundColor: _roleColor(u.role).withOpacity(0.14),
                      child: Icon(_roleIcon(u.role), color: _roleColor(u.role), size: 19),
                    ),
                    title: Row(
                      children: [
                        Text(u.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                        const SizedBox(width: 6),
                        if (me?.id == u.id) const Tag(text: 'أنت', color: AppColors.info),
                      ],
                    ),
                    subtitle: Text(
                      '${u.role.arabicLabel} · أُنشئ ${Formatters.date(u.createdAt)}',
                      style: const TextStyle(fontSize: 10.5),
                    ),
                    trailing: Wrap(
                      children: [
                        IconButton(
                          tooltip: 'تغيير الـPIN',
                          icon: const Icon(Icons.password_rounded, size: 19),
                          onPressed: () async {
                            final done = await _changePin(context, ref, u);
                            if (done && context.mounted) showSnack(context, 'تم تغيير الـPIN ✓', success: true);
                          },
                        ),
                        PopupMenuButton<String>(
                          onSelected: (v) async {
                            final repo = ref.read(userRepoProvider);
                            if (v == 'cashier') await repo.updateRole(u.id, UserRole.cashier);
                            if (v == 'manager') await repo.updateRole(u.id, UserRole.manager);
                            if (v == 'owner') await repo.updateRole(u.id, UserRole.owner);
                            if (v == 'disable') await repo.setActive(u.id, !u.isActive);
                            ref.invalidate(usersProvider);
                          },
                          itemBuilder: (_) => [
                            if (u.role != UserRole.owner) const PopupMenuItem(value: 'owner', child: Text('تعيين كمالك')),
                            if (u.role != UserRole.manager) const PopupMenuItem(value: 'manager', child: Text('تعيين كمدير')),
                            if (u.role != UserRole.cashier) const PopupMenuItem(value: 'cashier', child: Text('تعيين ككاشير')),
                            // لا يمكن تعطيل حسابك الحالي (تجنّب قفل نفسك خارج التطبيق)
                            if (me?.id != u.id) const PopupMenuDivider(),
                            if (me?.id != u.id)
                              PopupMenuItem(
                                value: 'disable',
                                child: Text(u.isActive ? 'تعطيل الحساب' : 'تفعيل الحساب'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                )),
          ],
        ),
      ),
    );
  }

  Color _roleColor(UserRole r) => switch (r) {
        UserRole.owner => AppColors.primary,
        UserRole.manager => AppColors.info,
        UserRole.cashier => AppColors.accent,
      };

  IconData _roleIcon(UserRole r) => switch (r) {
        UserRole.owner => Icons.workspace_premium_rounded,
        UserRole.manager => Icons.manage_accounts_rounded,
        UserRole.cashier => Icons.point_of_sale_rounded,
      };

  Future<bool> _addUser(BuildContext context, WidgetRef ref) async {
    final name = TextEditingController();
    final pin = TextEditingController();
    var role = UserRole.cashier;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('مستخدم جديد'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'الاسم')),
              const SizedBox(height: 10),
              TextField(
                controller: pin,
                keyboardType: TextInputType.number,
                maxLength: 6,
                obscureText: true,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'PIN (4–6 أرقام)', counterText: ''),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<UserRole>(
                value: role,
                decoration: const InputDecoration(labelText: 'الصلاحية'),
                items: UserRole.values.map((r) => DropdownMenuItem(value: r, child: Text(r.arabicLabel))).toList(),
                onChanged: (v) => setState(() => role = v ?? role),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                try {
                  if (name.text.trim().isEmpty) throw ArgumentError('الاسم مطلوب');
                  await ref.read(userRepoProvider).create(name: name.text.trim(), role: role, pin: pin.text);
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) showSnack(ctx, '$e', error: true);
                }
              },
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
    return ok ?? false;
  }

  Future<bool> _changePin(BuildContext context, WidgetRef ref, AppUser user) async {
    final pin = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('PIN جديد — ${user.name}'),
        content: TextField(
          controller: pin,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          obscureText: true,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(labelText: 'PIN جديد (4–6 أرقام)', counterText: ''),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              try {
                await ref.read(userRepoProvider).changePin(userId: user.id, newPin: pin.text);
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                if (ctx.mounted) showSnack(ctx, '$e', error: true);
              }
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }
}
