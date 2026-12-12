/// إضافة/تعديل عميل (bottom sheet).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/money.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';

Future<bool> showCustomerForm(BuildContext context, {Customer? customer}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => CustomerFormSheet(customer: customer),
  );
  return result ?? false;
}

class CustomerFormSheet extends ConsumerStatefulWidget {
  const CustomerFormSheet({super.key, this.customer});
  final Customer? customer;

  @override
  ConsumerState<CustomerFormSheet> createState() => _CustomerFormSheetState();
}

class _CustomerFormSheetState extends ConsumerState<CustomerFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.customer?.name ?? '');
  late final _phone = TextEditingController(text: widget.customer?.phone ?? '');
  late final _creditLimit = TextEditingController(
    text: widget.customer == null ? '' : (widget.customer!.creditLimit.cents / 100).toStringAsFixed(2),
  );
  late final _notes = TextEditingController(text: widget.customer?.notes ?? '');
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _phone, _creditLimit, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final repo = ref.read(customerRepoProvider);
      final phone = _phone.text.trim();
      final credit = _creditLimit.text.trim().isEmpty ? const Money.zero() : Money.parse(_creditLimit.text);
      if (widget.customer == null) {
        await repo.create(Customer(
          id: 0,
          name: _name.text.trim(),
          phone: phone.isEmpty ? null : Validators.normalizePhone(phone, defaultCountry: ref.read(storeSettingsProvider).valueOrNull?.defaultCountryCode ?? '20'),
          creditLimit: credit,
          notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
          createdAt: DateTime.now(),
        ));
      } else {
        await repo.update(widget.customer!.copyWith(
          name: _name.text.trim(),
          phone: phone.isEmpty ? null : phone,
          creditLimit: credit,
          notes: _notes.text.trim(),
        ));
      }
      ref.invalidate(customersProvider);
      ref.invalidate(debtorsProvider);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showSnack(context, 'تعذّر الحفظ: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(widget.customer == null ? 'عميل جديد' : 'تعديل العميل',
                        style: Theme.of(context).textTheme.titleLarge),
                    const Spacer(),
                    IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _name,
                  autofocus: widget.customer == null,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'اسم العميل *', prefixIcon: Icon(Icons.person_outline_rounded)),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'اسم العميل مطلوب' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف (لواتساب)',
                    prefixIcon: Icon(Icons.phone_outlined),
                    hintText: '01001234567',
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return null;
                    if (!Validators.isEgyptianMobile(v)) return 'رقم غير صحيح — مثال: 01001234567';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _creditLimit,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'سقف الائتمان (0 = بدون حد)',
                    prefixIcon: const Icon(Icons.shield_outlined),
                    suffixText: Formatters.currencySymbols[currency],
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'ملاحظات', prefixIcon: Icon(Icons.notes_rounded)),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  height: 54,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.check_rounded),
                    label: const Text('حفظ'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
