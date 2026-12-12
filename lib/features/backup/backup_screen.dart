/// النسخ الاحتياطي: إنشاء نسخة، الاستعادة، ونسخة SQLite كاملة، ومشاركة الملف.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets.dart';

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  List<FileSystemEntity> _files = [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final files = await ref.read(backupServiceProvider).listBackups();
    if (mounted) {
      setState(() {
        _files = files;
        _loading = false;
      });
    }
  }

  Future<void> _createBackup() async {
    setState(() => _busy = true);
    try {
      final file = await ref.read(backupServiceProvider).createBackup();
      await _load();
      if (mounted) {
        showSnack(context, 'تم إنشاء نسخة احتياطية: ${p.basename(file.path)}', success: true);
      }
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر إنشاء النسخة: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createSnapshot() async {
    setState(() => _busy = true);
    try {
      final file = await ref.read(backupServiceProvider).createDbSnapshot();
      await _load();
      if (mounted) showSnack(context, 'تم إنشاء نسخة قاعدة بيانات: ${p.basename(file.path)}', success: true);
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore(File file) async {
    final json = file.path.endsWith('.json');
    final ok = await confirmDialog(
      context,
      title: 'استعادة النسخة الاحتياطية',
      message: 'سيتم استبدال البيانات الحالية ببيانات ${p.basename(file.path)}.\n'
          '${json ? 'لن تُستعاد المستخدمون والإعدادات حفاظًا على الـPIN.' : 'نسخة قاعدة بيانات كاملة — تتضمن كل شيء.'}\n\nهل أنت متأكد؟',
      confirmLabel: 'استعادة',
      danger: true,
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      if (json) {
        final result = await ref.read(backupServiceProvider).restoreFromJson(file);
        if (mounted) {
          showSnack(context, 'تمت استعادة ${result.rows} سجل ✓', success: true);
        }
      } else {
        showSnack(context, 'لاستعادة نسخة .db: أغلق التطبيق واستبدل الملف من مدير الملفات.', error: true);
      }
      ref.invalidate(productListProvider);
      ref.invalidate(dashboardProvider);
      ref.invalidate(customersProvider);
      ref.invalidate(suppliersProvider);
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّرت الاستعادة: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// اختيار ملف JSON من التخزين ثم استعادته (بعد تأكيد صريح).
  Future<void> _importBackup() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    final path = picked?.files.single.path;
    if (path == null) return;
    final ok = await confirmDialog(
      context,
      title: 'استعادة من ملف',
      message: 'سيتم استبدال بيانات المنتجات/الفواتير/العملاء ببيانات الملف:\n'
          '${p.basename(path)}\n\n'
          'لن تُستعاد المستخدمون والإعدادات حفاظًا على الـPIN. هل أنت متأكد؟',
      confirmLabel: 'استعادة',
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      final result = await ref.read(backupServiceProvider).importAndRestore(File(path));
      ref.invalidate(productListProvider);
      ref.invalidate(dashboardProvider);
      ref.invalidate(customersProvider);
      ref.invalidate(suppliersProvider);
      await _load();
      if (mounted) showSnack(context, 'تمت استعادة ${result.rows} سجل ✓', success: true);
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّرت الاستعادة: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('النسخ الاحتياطي')),
      body: _loading
          ? const LoadingView()
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.shield_rounded, color: AppColors.primary, size: 20),
                          SizedBox(width: 8),
                          Text('حماية بياناتك', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                        ],
                      ),
                      SizedBox(height: 6),
                      Text(
                        'بياناتك محفوظة على جهازك بدون إنترنت. أنشئ نسخة احتياطية دوريًا '
                        '(ملف JSON أو SQLite) واحفظها على Google Drive أو أرسلها لنفسك.',
                        style: TextStyle(fontSize: 11.5, height: 1.6),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _createBackup,
                        icon: _busy
                            ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.backup_rounded, size: 18),
                        label: const Text('نسخة JSON'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _createSnapshot,
                        icon: const Icon(Icons.storage_rounded, size: 18),
                        label: const Text('نسخة .db'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // استعادة نسخة جاءت من جهاز آخر (Drive/واتساب/كابل)
                OutlinedButton.icon(
                  onPressed: _busy ? null : _importBackup,
                  icon: const Icon(Icons.file_open_rounded, size: 18),
                  label: const Text('استعادة من ملف…'),
                ),
                const SizedBox(height: 18),
                const SectionTitle(title: 'النسخ المتاحة', icon: Icons.folder_rounded),
                if (_files.isEmpty)
                  const EmptyState(
                    icon: Icons.folder_off_outlined,
                    title: 'لا توجد نسخ بعد',
                    subtitle: 'اضغط "نسخة JSON" لإنشاء أول نسخة احتياطية.',
                  )
                else
                  ..._files.map((f) {
                    final file = f as File;
                    final stat = file.statSync();
                    final isJson = file.path.endsWith('.json');
                    return Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        dense: true,
                        leading: Icon(
                          isJson ? Icons.description_rounded : Icons.storage_rounded,
                          color: isJson ? AppColors.info : AppColors.primary,
                        ),
                        title: Text(p.basename(file.path), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          '${Formatters.dateTime(stat.modified)} · ${(stat.size / 1024).toStringAsFixed(1)} KB',
                          style: const TextStyle(fontSize: 10),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'مشاركة / حفظ سحابي',
                              icon: const Icon(Icons.share_rounded, size: 18),
                              onPressed: () => Share.shareXFiles([XFile(file.path)], subject: p.basename(file.path)),
                            ),
                            IconButton(
                              tooltip: 'استعادة',
                              icon: const Icon(Icons.restore_rounded, size: 18, color: AppColors.danger),
                              onPressed: () => _restore(file),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                const SizedBox(height: 12),
                const Text(
                  'ملاحظة: الاستعادة من JSON تُبقي المستخدمين والإعدادات الحالية كما هي. '
                  'نسخة .db الكاملة تُستعاد يدويًا عبر استبدال الملف عند إغلاق التطبيق.',
                  style: TextStyle(fontSize: 10.5, color: Colors.grey, height: 1.6),
                ),
              ],
            ),
    );
  }
}
