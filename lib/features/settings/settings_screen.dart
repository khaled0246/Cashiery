/// الإعدادات: بيانات المحل، العملة، الضريبة، قالب الفاتورة، واتساب، المظهر، الطباعة.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';
import '../printing/printer_setup_screen.dart';
import 'users_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _dirty = false;
  late StoreSettings _draft;

  final _storeName = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _taxRate = TextEditingController();
  final _footer = TextEditingController();
  final _header = TextEditingController();
  final _whatsappTemplate = TextEditingController();
  final _countryCode = TextEditingController();

  bool _initialized = false;

  void _initialize(StoreSettings s) {
    if (_initialized) return;
    _draft = s;
    _storeName.text = s.storeName;
    _address.text = s.address ?? '';
    _phone.text = s.phone ?? '';
    _taxRate.text = s.taxRate.toString();
    _footer.text = s.invoiceFooter;
    _header.text = s.invoiceHeader;
    _whatsappTemplate.text = s.whatsappTemplate;
    _countryCode.text = s.defaultCountryCode;
    _initialized = true;
  }

  @override
  void dispose() {
    for (final c in [_storeName, _address, _phone, _taxRate, _footer, _header, _whatsappTemplate, _countryCode]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final updated = _draft.copyWith(
      storeName: _storeName.text.trim().isEmpty ? 'متجري' : _storeName.text.trim(),
      address: _address.text.trim(),
      phone: _phone.text.trim(),
      taxRate: double.tryParse(_taxRate.text) ?? 0,
      invoiceFooter: _footer.text.trim(),
      invoiceHeader: _header.text.trim(),
      whatsappTemplate: _whatsappTemplate.text,
      defaultCountryCode: _countryCode.text.trim().replaceAll('+', ''),
    );
    await ref.read(storeSettingsProvider.notifier).updateSettings((_) => updated);
    if (mounted) {
      setState(() => _dirty = false);
      showSnack(context, 'تم حفظ الإعدادات ✓', success: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(storeSettingsProvider);
    final currency = ref.watch(currencyProvider);
    final user = ref.watch(currentUserProvider);
    final settings = s.valueOrNull;

    if (settings == null) {
      return const Scaffold(body: LoadingView());
    }
    _initialize(settings);

    return Scaffold(
      appBar: AppBar(
        title: const Text('الإعدادات'),
        actions: [
          if (_dirty)
            TextButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('حفظ'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 100),
        children: [
          const SectionTitle(title: 'بيانات المحل', icon: Icons.storefront_rounded),
          TextField(
            controller: _storeName,
            onChanged: (_) => setState(() => _dirty = true),
            decoration: const InputDecoration(labelText: 'اسم المحل (يظهر في الفاتورة)', prefixIcon: Icon(Icons.store_rounded)),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            onChanged: (_) => setState(() => _dirty = true),
            decoration: const InputDecoration(labelText: 'هاتف المحل', prefixIcon: Icon(Icons.phone_rounded)),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _address,
            maxLines: 2,
            onChanged: (_) => setState(() => _dirty = true),
            decoration: const InputDecoration(labelText: 'العنوان', prefixIcon: Icon(Icons.location_on_outlined)),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _countryCode,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() => _dirty = true),
            decoration: const InputDecoration(
              labelText: 'كود الدولة الافتراضي (واتساب)',
              prefixIcon: Icon(Icons.public_rounded),
              hintText: '20 لمصر',
            ),
          ),
          const SizedBox(height: 20),

          const SectionTitle(title: 'العملة والضريبة', icon: Icons.calculate_rounded),
          DropdownButtonFormField<String>(
            value: settings.currency,
            decoration: const InputDecoration(labelText: 'العملة', prefixIcon: Icon(Icons.payments_rounded)),
            items: Formatters.currencySymbols.entries
                .map((e) => DropdownMenuItem(value: e.key, child: Text('${e.key} — ${e.value}')))
                .toList(),
            onChanged: (v) {
              if (v == null) return;
              setState(() => _dirty = true);
              ref.read(storeSettingsProvider.notifier).updateSettings((x) => x.copyWith(currency: v));
              setState(() => _draft = _draft.copyWith(currency: v));
            },
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('تفعيل الضريبة', style: TextStyle(fontSize: 13.5)),
            subtitle: const Text('تُحسب على كل فاتورة بيع', style: TextStyle(fontSize: 11)),
            value: settings.taxEnabled,
            onChanged: (v) {
              setState(() => _dirty = true);
              ref.read(storeSettingsProvider.notifier).updateSettings((x) => x.copyWith(taxEnabled: v));
              setState(() => _draft = _draft.copyWith(taxEnabled: v));
            },
          ),
          if (settings.taxEnabled) ...[
            TextField(
              controller: _taxRate,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() => _dirty = true),
              decoration: const InputDecoration(labelText: 'نسبة الضريبة %', prefixIcon: Icon(Icons.percent_rounded)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('الأسعار شاملة الضريبة', style: TextStyle(fontSize: 13.5)),
              subtitle: const Text('تُستخرج الضريبة من السعر المعروض', style: TextStyle(fontSize: 11)),
              value: settings.taxInclusive,
              onChanged: (v) {
                setState(() => _dirty = true);
                ref.read(storeSettingsProvider.notifier).updateSettings((x) => x.copyWith(taxInclusive: v));
              },
            ),
          ],
          const SizedBox(height: 14),

          const SectionTitle(title: 'قالب الفاتورة', icon: Icons.receipt_rounded),
          TextField(
            controller: _header,
            maxLines: 2,
            onChanged: (_) => setState(() => _dirty = true),
            decoration: const InputDecoration(labelText: 'سطر أعلى الفاتورة (اختياري)', prefixIcon: Icon(Icons.format_align_center_rounded)),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _footer,
            maxLines: 2,
            onChanged: (_) => setState(() => _dirty = true),
            decoration: const InputDecoration(labelText: 'عبارة ختامية', prefixIcon: Icon(Icons.favorite_border_rounded)),
          ),
          const SizedBox(height: 10),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('الطابعة', style: TextStyle(fontSize: 13.5)),
            subtitle: Text(
              settings.lastPrinterName ?? 'لم يتم ربط طابعة — مقاس الورق ${settings.printerPaperWidth}mm',
              style: const TextStyle(fontSize: 11),
            ),
            trailing: const Icon(Icons.chevron_left_rounded, size: 18),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PrinterSetupScreen())),
          ),
          const SizedBox(height: 14),

          const SectionTitle(title: 'واتساب', icon: Icons.chat_rounded),
          DropdownButtonFormField<String>(
            value: settings.invoiceSendMode,
            decoration: const InputDecoration(labelText: 'طريقة إرسال الفاتورة'),
            items: const [
              DropdownMenuItem(value: 'whatsapp_text', child: Text('نص منسق في واتساب')),
              DropdownMenuItem(value: 'whatsapp_pdf', child: Text('ملف PDF (عبر المشاركة)')),
              DropdownMenuItem(value: 'whatsapp_image', child: Text('صورة الفاتورة (عبر المشاركة)')),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() => _dirty = true);
              ref.read(storeSettingsProvider.notifier).updateSettings((x) => x.copyWith(invoiceSendMode: v));
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _whatsappTemplate,
            maxLines: 6,
            style: const TextStyle(fontSize: 12),
            onChanged: (_) => setState(() => _dirty = true),
            decoration: const InputDecoration(
              labelText: 'نص رسالة واتساب',
              helperText: 'متغيرات: {store} {customer} {invoice} {total} {paid} {due} {date}',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: 14),

          const SectionTitle(title: 'المظهر واللغة', icon: Icons.palette_outlined),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'ar', label: Text('العربية')),
              ButtonSegment(value: 'en', label: Text('English')),
            ],
            selected: {settings.language},
            onSelectionChanged: (v) {
              ref.read(storeSettingsProvider.notifier).updateSettings((x) => x.copyWith(language: v.first));
            },
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'light', label: Text('فاتح'), icon: Icon(Icons.light_mode_rounded, size: 15)),
              ButtonSegment(value: 'dark', label: Text('داكن'), icon: Icon(Icons.dark_mode_rounded, size: 15)),
              ButtonSegment(value: 'system', label: Text('النظام'), icon: Icon(Icons.settings_suggest_rounded, size: 15)),
            ],
            selected: {settings.themeMode},
            onSelectionChanged: (v) {
              ref.read(storeSettingsProvider.notifier).updateSettings((x) => x.copyWith(themeMode: v.first));
            },
          ),
          const SizedBox(height: 14),

          const SectionTitle(title: 'المخزون والبيع', icon: Icons.inventory_rounded),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('السماح بالبيع بالسالب', style: TextStyle(fontSize: 13.5)),
            subtitle: const Text('غير مستحسن — يسمح بالبيع بدون مخزون لكل المنتجات', style: TextStyle(fontSize: 11)),
            value: settings.allowNegativeStock,
            onChanged: (v) {
              ref.read(storeSettingsProvider.notifier).updateSettings((x) => x.copyWith(allowNegativeStock: v));
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('تشفير البيانات الحساسة', style: TextStyle(fontSize: 13.5)),
            subtitle: const Text('تشفير أرقام الهواتف والملاحظات', style: TextStyle(fontSize: 11)),
            value: settings.encryptSensitive,
            onChanged: (v) {
              ref.read(storeSettingsProvider.notifier).updateSettings((x) => x.copyWith(encryptSensitive: v));
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('نسخة احتياطية يومية تلقائية', style: TextStyle(fontSize: 13.5)),
            subtitle: const Text('نسخة محلية عند فتح التطبيق مرة يوميًا', style: TextStyle(fontSize: 11)),
            value: settings.autoBackup,
            onChanged: (v) {
              ref.read(storeSettingsProvider.notifier).updateSettings((x) => x.copyWith(autoBackup: v));
            },
          ),

          if (user?.role.canManageUsers ?? false) ...[
            const SizedBox(height: 14),
            const SectionTitle(title: 'الإدارة', icon: Icons.admin_panel_settings_outlined),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.group_rounded),
              title: const Text('المستخدمون والصلاحيات', style: TextStyle(fontSize: 13.5)),
              trailing: const Icon(Icons.chevron_left_rounded, size: 18),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const UsersScreen())),
            ),
          ],

          const SizedBox(height: 24),
          SizedBox(
            height: 54,
            child: FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save_rounded),
              label: const Text('حفظ الإعدادات'),
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text('Cashiery · العملة الحالية: $currency',
                style: const TextStyle(fontSize: 11, color: Colors.grey)),
          ),
        ],
      ),
    );
  }
}
