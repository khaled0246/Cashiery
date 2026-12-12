/// التقارير: مبيعات/أرباح، مخزون، عملاء، مصروفات — مع تصدير PDF وExcel.
library;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets.dart';
import '../../data/repositories/excel_service.dart';
import '../../domain/entities/models.dart';
import '../../domain/usecases/analytics.dart';
import '../printing/invoice_pdf_service.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final range = ref.watch(reportRangeProvider);
    final s = ref.watch(stringsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.reports),
        bottom: TabBar(
          onTap: (i) => setState(() => _tab = i),
          tabs: const [
            Tab(text: 'المبيعات'),
            Tab(text: 'الأرباح'),
            Tab(text: 'المخزون'),
            Tab(text: 'العملاء'),
            Tab(text: 'المصروفات'),
          ],
        ),
      ),
      body: Column(
        children: [
          // اختيار الفترة
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    style: ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 11.5)),
                    ),
                    segments: const [
                      ButtonSegment(value: 0, label: Text('اليوم')),
                      ButtonSegment(value: 1, label: Text('الأسبوع')),
                      ButtonSegment(value: 2, label: Text('الشهر')),
                    ],
                    selected: {_rangeIndex(range)},
                    onSelectionChanged: (v) {
                      final r = switch (v.first) {
                        0 => ReportRange.today(),
                        1 => ReportRange.thisWeek(),
                        _ => ReportRange.thisMonth(),
                      };
                      ref.read(reportRangeProvider.notifier).state = r;
                    },
                  ),
                ),
                IconButton(
                  tooltip: 'فترة مخصصة',
                  onPressed: () => _pickCustomRange(context),
                  icon: const Icon(Icons.date_range_rounded, size: 20),
                ),
              ],
            ),
          ),
          Text(
            '${Formatters.date(range.from)} — ${Formatters.date(range.to.subtract(const Duration(days: 1)))}',
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: const [
                _SalesTab(),
                _ProfitsTab(),
                _InventoryTab(),
                _CustomersTab(),
                _ExpensesTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  int _rangeIndex(ReportRange r) {
    final days = r.to.difference(r.from).inDays;
    if (days <= 1) return 0;
    if (days <= 7) return 1;
    return 2;
  }

  Future<void> _pickCustomRange(BuildContext context) async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      initialDateRange: DateTimeRange(
        start: ref.read(reportRangeProvider).from,
        end: ref.read(reportRangeProvider).to.subtract(const Duration(days: 1)),
      ),
    );
    if (picked != null) {
      ref.read(reportRangeProvider.notifier).state = ReportRange(
        DateTime(picked.start.year, picked.start.month, picked.start.day),
        DateTime(picked.end.year, picked.end.month, picked.end.day).add(const Duration(days: 1)),
      );
    }
  }
}

class _SalesTab extends ConsumerWidget {
  const _SalesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final invoices = ref.watch(reportInvoicesProvider);
    final expenses = ref.watch(reportExpensesProvider);
    final range = ref.watch(reportRangeProvider);
    final currency = ref.watch(currencyProvider);
    final settings = ref.watch(storeSettingsProvider).valueOrNull ?? StoreSettings.defaults;

    return invoices.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorState(error: e),
      data: (list) {
        final stats = Analytics.periodStats(
          invoices: list,
          expenses: expenses.valueOrNull ?? [],
          from: range.from,
          to: range.to,
        );
        final completed = list.where((i) => i.status == SaleStatus.completed).toList();
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Row(
              children: [
                Expanded(child: StatCard(label: 'إجمالي المبيعات', value: Formatters.moneyFromCents(stats.sales.cents, currency: currency), icon: Icons.trending_up_rounded, compact: true)),
                const SizedBox(width: 8),
                Expanded(child: StatCard(label: 'عدد الفواتير', value: '${stats.invoiceCount}', icon: Icons.receipt_rounded, compact: true, color: AppColors.info)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: StatCard(label: 'متوسط الفاتورة', value: Formatters.moneyFromCents(stats.averageInvoice.cents, currency: currency), icon: Icons.calculate_rounded, compact: true, color: AppColors.accent)),
                const SizedBox(width: 8),
                Expanded(child: StatCard(label: 'المرتجعات', value: Formatters.moneyFromCents(stats.returns.cents, currency: currency), icon: Icons.assignment_return_rounded, compact: true, color: AppColors.danger)),
              ],
            ),
            const SizedBox(height: 14),
            _ExportButtons(
              onPdf: () async {
                final bytes = await PdfService.salesReportPdf(
                  invoices: list,
                  expenses: expenses.valueOrNull ?? [],
                  from: range.from,
                  to: range.to,
                  settings: settings,
                );
                await PdfService.sharePdf(bytes, 'sales_report.pdf');
              },
              onExcel: () async {
                final rows = <List<String>>[
                  ['number', 'date', 'customer', 'items', 'total', 'tax', 'discount', 'paid', 'due', 'method', 'status'],
                  ...completed.map((i) => [
                        i.number,
                        Formatters.dateTime(i.createdAt),
                        i.customerName ?? '',
                        '${i.items.length}',
                        (i.total.cents / 100).toString(),
                        (i.taxAmount.cents / 100).toString(),
                        (i.discountTotal.cents / 100).toString(),
                        (i.paid.cents / 100).toString(),
                        (i.due.cents / 100).toString(),
                        i.paymentMethod.arabic,
                        i.status.arabic,
                      ]),
                ];
                final bytes = ExcelService.buildWorkbook(sheetName: 'sales', rows: rows);
                await ExcelService.saveAndShare(bytes, 'sales_report.xlsx');
              },
            ),
            const SizedBox(height: 14),
            const SectionTitle(title: 'الفواتير', icon: Icons.receipt_long_rounded),
            if (completed.isEmpty)
              const EmptyState(icon: Icons.receipt_long_outlined, title: 'لا توجد مبيعات في هذه الفترة', subtitle: 'جرّب فترة أخرى.')
            else
              ...completed.take(50).map((i) => Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      title: Text('${i.number} · ${i.paymentMethod.arabic}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        '${Formatters.dateTime(i.createdAt)}${i.customerName != null ? ' · ${i.customerName}' : ''}',
                        style: const TextStyle(fontSize: 10),
                      ),
                      trailing: Text(
                        Formatters.moneyFromCents(i.total.cents, currency: currency),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: i.isReturn ? AppColors.danger : null,
                        ),
                      ),
                    ),
                  )),
          ],
        );
      },
    );
  }
}

class _ProfitsTab extends ConsumerWidget {
  const _ProfitsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canSee = ref.watch(canSeeProfitsProvider);
    final invoices = ref.watch(reportInvoicesProvider);
    final expenses = ref.watch(reportExpensesProvider);
    final range = ref.watch(reportRangeProvider);
    final currency = ref.watch(currencyProvider);

    if (!canSee) {
      return const EmptyState(
        icon: Icons.lock_outline_rounded,
        title: 'غير متاح للكاشير',
        subtitle: 'تقارير الأرباح متاحة للمالك والمدير فقط.',
      );
    }

    return invoices.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorState(error: e),
      data: (list) {
        final exp = expenses.valueOrNull ?? [];
        final stats = Analytics.periodStats(invoices: list, expenses: exp, from: range.from, to: range.to);
        final points = Analytics.dailySeries(invoices: list, expenses: exp, from: range.from, to: range.to);
        final top = Analytics.topProducts(invoices: list, from: range.from, to: range.to, byProfit: true, limit: 8);
        final margin = stats.sales.cents == 0 ? 0.0 : stats.netProfit.cents * 100 / stats.sales.cents;

        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [AppColors.success, Color(0xFF1E6E41)]),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('صافي الربح', style: TextStyle(color: Colors.white70, fontSize: 12)),
                  Text(Formatters.moneyFromCents(stats.netProfit.cents, currency: currency),
                      style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  Text('هامش الربح: ${margin.toStringAsFixed(1)}% · بعد المصروفات والخصومات',
                      style: const TextStyle(color: Colors.white70, fontSize: 11)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _BreakdownCard(stats: stats, currency: currency),
            const SizedBox(height: 14),
            const SectionTitle(title: 'الربح اليومي', icon: Icons.show_chart_rounded),
            SizedBox(
              height: 160,
              child: points.isEmpty
                  ? const Center(child: Text('لا بيانات', style: TextStyle(fontSize: 12)))
                  : LineChart(
                      LineChartData(
                        gridData: const FlGridData(show: true, drawVerticalLine: false),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              interval: (points.length / 5).clamp(1, 100),
                              getTitlesWidget: (v, m) {
                                final i = v.toInt();
                                if (i < 0 || i >= points.length) return const SizedBox.shrink();
                                return Text(Formatters.monthDay(points[i].day), style: const TextStyle(fontSize: 9));
                              },
                            ),
                          ),
                        ),
                        lineBarsData: [
                          LineChartBarData(
                            spots: [
                              for (var i = 0; i < points.length; i++)
                                FlSpot(i.toDouble(), points[i].profit.asDouble),
                            ],
                            isCurved: true,
                            color: AppColors.success,
                            barWidth: 2.5,
                            dotData: const FlDotData(show: false),
                            belowBarData: BarAreaData(show: true, color: AppColors.success.withOpacity(0.15)),
                          ),
                        ],
                      ),
                    ),
            ),
            const SizedBox(height: 14),
            const SectionTitle(title: 'أعلى المنتجات ربحًا', icon: Icons.workspace_premium_rounded),
            if (top.isEmpty)
              const Padding(padding: EdgeInsets.all(16), child: Center(child: Text('لا بيانات', style: TextStyle(fontSize: 12))))
            else
              ...top.map((p) => Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      title: Text(p.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      subtitle: Text('الكمية المباعة: ${Formatters.qty(p.qtySold.milli)}',
                          style: const TextStyle(fontSize: 10)),
                      trailing: Text(
                        Formatters.moneyFromCents(p.profit.cents, currency: currency),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.success),
                      ),
                    ),
                  )),
          ],
        );
      },
    );
  }
}

class _BreakdownCard extends StatelessWidget {
  final PeriodStats stats;
  final String currency;
  const _BreakdownCard({required this.stats, required this.currency});

  @override
  Widget build(BuildContext context) {
    Widget row(String l, String v, {Color? color, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Text(l, style: TextStyle(fontSize: bold ? 13.5 : 12, fontWeight: bold ? FontWeight.w700 : null)),
              const Spacer(),
              Text(v,
                  style: TextStyle(
                      fontSize: bold ? 14 : 12,
                      fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                      color: color)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          row('المبيعات (بدون ضريبة)', Formatters.moneyFromCents(stats.sales.cents, currency: currency)),
          row('تكلفة البضاعة المباعة', '- ${Formatters.moneyFromCents(stats.cost.cents, currency: currency)}'),
          row('الخصومات', '- ${Formatters.moneyFromCents(stats.discounts.cents, currency: currency)}', color: AppColors.accent),
          row('المصروفات', '- ${Formatters.moneyFromCents(stats.expenses.cents, currency: currency)}', color: AppColors.danger),
          row('الضريبة المحصلة', Formatters.moneyFromCents(stats.tax.cents, currency: currency), color: AppColors.info),
          const Divider(height: 14),
          row('صافي الربح', Formatters.moneyFromCents(stats.netProfit.cents, currency: currency), color: AppColors.success, bold: true),
        ],
      ),
    );
  }
}

class _InventoryTab extends ConsumerWidget {
  const _InventoryTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final future = ref.watch(productRepoProvider).list(limit: 100000);
    return FutureBuilder(
      future: future,
      builder: (context, snap) {
        if (!snap.hasData) return const LoadingView();
        final products = snap.data!;
        final currency = ref.watch(currencyProvider);
        final settings = ref.watch(storeSettingsProvider).valueOrNull ?? StoreSettings.defaults;
        final inv = Analytics.inventoryValue(products);
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Row(
              children: [
                Expanded(child: StatCard(label: 'قيمة المخزون (تكلفة)', value: Formatters.moneyFromCents(inv.atCost.cents, currency: currency), icon: Icons.inventory_rounded, compact: true, color: AppColors.primary)),
                const SizedBox(width: 8),
                Expanded(child: StatCard(label: 'قيمة المخزون (بيع)', value: Formatters.moneyFromCents(inv.atSale.cents, currency: currency), icon: Icons.sell_rounded, compact: true, color: AppColors.accent)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: StatCard(label: 'منتجات', value: '${inv.itemCount}', icon: Icons.widgets_rounded, compact: true, color: AppColors.info)),
                const SizedBox(width: 8),
                Expanded(child: StatCard(label: 'نواقص/نفد', value: '${inv.lowStockCount + inv.outOfStockCount}', icon: Icons.warning_amber_rounded, compact: true, color: AppColors.warning)),
              ],
            ),
            const SizedBox(height: 12),
            _ExportButtons(
              onPdf: () async {
                final bytes = await PdfService.inventoryReportPdf(products: products, settings: settings);
                await PdfService.sharePdf(bytes, 'inventory_report.pdf');
              },
              onExcel: () async {
                final rows = await ref.read(productRepoProvider).exportRows();
                final bytes = ExcelService.buildWorkbook(sheetName: 'inventory', rows: rows);
                await ExcelService.saveAndShare(bytes, 'inventory.xlsx');
              },
            ),
          ],
        );
      },
    );
  }
}

class _CustomersTab extends ConsumerWidget {
  const _CustomersTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(customersProvider);
    final currency = ref.watch(currencyProvider);
    final settings = ref.watch(storeSettingsProvider).valueOrNull ?? StoreSettings.defaults;

    return async.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorState(error: e),
      data: (customers) {
        final r = Analytics.receivables(customers);
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            StatCard(
              label: 'إجمالي المديونيات',
              value: Formatters.moneyFromCents(r.total.cents, currency: currency),
              icon: Icons.account_balance_wallet_rounded,
              color: AppColors.danger,
            ),
            const SizedBox(height: 12),
            _ExportButtons(
              onPdf: () async {
                final bytes = await PdfService.customersReportPdf(customers: customers, settings: settings);
                await PdfService.sharePdf(bytes, 'customers_report.pdf');
              },
              onExcel: () async {
                final rows = <List<String>>[
                  ['name', 'phone', 'balance', 'credit_limit'],
                  ...r.sorted.map((c) => [c.name, c.phone ?? '', (c.balance.cents / 100).toString(), (c.creditLimit.cents / 100).toString()]),
                ];
                final bytes = ExcelService.buildWorkbook(sheetName: 'customers', rows: rows);
                await ExcelService.saveAndShare(bytes, 'customers.xlsx');
              },
            ),
            const SizedBox(height: 12),
            if (r.sorted.isEmpty)
              const EmptyState(icon: Icons.check_circle_outline_rounded, title: 'لا مديونيات', subtitle: 'كل الحسابات مسددة.')
            else
              ...r.sorted.map((c) => Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      title: Text(c.name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      subtitle: Text(c.phone ?? '', style: const TextStyle(fontSize: 10)),
                      trailing: Text(
                        Formatters.moneyFromCents(c.balance.cents, currency: currency),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.danger),
                      ),
                    ),
                  )),
          ],
        );
      },
    );
  }
}

class _ExpensesTab extends ConsumerWidget {
  const _ExpensesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(reportExpensesProvider);
    final currency = ref.watch(currencyProvider);

    return async.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorState(error: e),
      data: (expenses) {
        final byCategory = <String, int>{};
        for (final e in expenses) {
          byCategory[e.categoryName] = (byCategory[e.categoryName] ?? 0) + e.amount.cents;
        }
        final total = expenses.fold<int>(0, (s, e) => s + e.amount.cents);
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            StatCard(
              label: 'إجمالي مصروفات الفترة',
              value: Formatters.moneyFromCents(total, currency: currency),
              icon: Icons.receipt_long_rounded,
              color: AppColors.danger,
            ),
            const SizedBox(height: 12),
            if (byCategory.isEmpty)
              const EmptyState(icon: Icons.receipt_long_outlined, title: 'لا مصروفات', subtitle: 'لم يُسجَّل أي مصروف في هذه الفترة.')
            else ...[
              const SectionTitle(title: 'حسب التصنيف', icon: Icons.pie_chart_outline_rounded),
              ...byCategory.entries.map((e) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(e.key, style: const TextStyle(fontSize: 12)),
                            const Spacer(),
                            Text(Formatters.moneyFromCents(e.value, currency: currency),
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          ],
                        ),
                        const SizedBox(height: 3),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: total == 0 ? 0 : e.value / total,
                            minHeight: 6,
                            backgroundColor: Colors.grey.withOpacity(0.15),
                          ),
                        ),
                      ],
                    ),
                  )),
            ],
          ],
        );
      },
    );
  }
}

class _ExportButtons extends StatelessWidget {
  final Future<void> Function() onPdf;
  final Future<void> Function() onExcel;

  const _ExportButtons({required this.onPdf, required this.onExcel});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () async {
              try {
                await onPdf();
              } catch (e) {
                if (context.mounted) showSnack(context, 'تعذّر إنشاء PDF: $e', error: true);
              }
            },
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
            label: const Text('تصدير PDF', style: TextStyle(fontSize: 12.5)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () async {
              try {
                await onExcel();
              } catch (e) {
                if (context.mounted) showSnack(context, 'تعذّر إنشاء Excel: $e', error: true);
              }
            },
            icon: const Icon(Icons.table_chart_outlined, size: 17),
            label: const Text('تصدير Excel', style: TextStyle(fontSize: 12.5)),
          ),
        ),
      ],
    );
  }
}
