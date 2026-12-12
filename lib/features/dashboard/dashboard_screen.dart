/// لوحة التحكم: المبيعات، صافي الربح، المخزون، الفلوس عند العملاء، النواقص، والرسوم البيانية.
library;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/money.dart';
import '../../core/widgets.dart';
import '../../domain/entities/models.dart';
import '../../domain/usecases/analytics.dart';
import '../customers/customer_detail_screen.dart';
import '../more/sub/low_stock_screen.dart';
import '../more/sub/reports_screen.dart';
import '../more/sub/sale_detail_screen.dart';
import '../pos/scanner_screen.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final canSeeProfits = ref.watch(canSeeProfitsProvider);
    final async = ref.watch(dashboardProvider);
    final currency = ref.watch(currencyProvider);

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(dashboardProvider),
      child: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorState(error: e, onRetry: () => ref.invalidate(dashboardProvider)),
        data: (data) {
          final change = percentChange(data.today.sales.cents, data.yesterday.sales.cents);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: [
              // شريط سريع
              Row(
                children: [
                  Expanded(
                    child: _QuickAction(
                      icon: Icons.qr_code_scanner_rounded,
                      label: 'مسح وبيع',
                      color: AppColors.primary,
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ScannerScreen())),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickAction(
                      icon: Icons.receipt_long_rounded,
                      label: s.reports,
                      color: AppColors.info,
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportsScreen())),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickAction(
                      icon: Icons.warning_amber_rounded,
                      label: 'النواقص',
                      color: AppColors.warning,
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LowStockScreen())),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // مبيعات اليوم
              _TodayHero(today: data.today, change: change, showProfit: canSeeProfits, currency: currency),
              const SizedBox(height: 12),

              // شبكة الإحصاءات
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.65,
                children: [
                  StatCard(
                    label: 'مبيعات الشهر',
                    value: Formatters.moneyFromCents(data.month.sales.cents, currency: currency),
                    icon: Icons.trending_up_rounded,
                    color: AppColors.info,
                    subtitle: '${data.month.invoiceCount} ${s.invoices}',
                  ),
                  StatCard(
                    label: canSeeProfits ? 'ربح الشهر' : 'مبيعات الأسبوع',
                    value: Formatters.moneyFromCents(
                      canSeeProfits ? data.month.netProfit.cents : data.week.sales.cents,
                      currency: currency,
                    ),
                    icon: canSeeProfits ? Icons.savings_rounded : Icons.date_range_rounded,
                    color: canSeeProfits ? AppColors.success : AppColors.info,
                    subtitle: canSeeProfits ? 'بعد المصروفات والخصومات' : '${data.week.invoiceCount} ${s.invoices}',
                  ),
                  StatCard(
                    label: s.inventoryValue,
                    value: Formatters.moneyFromCents(data.inventory.atCost.cents, currency: currency),
                    icon: Icons.inventory_2_rounded,
                    color: AppColors.accent,
                    subtitle: 'بسعر البيع: ${Formatters.moneyFromCents(data.inventory.atSale.cents, currency: currency)}',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LowStockScreen())),
                  ),
                  StatCard(
                    label: s.receivables,
                    value: Formatters.moneyFromCents(data.receivables.total.cents, currency: currency),
                    icon: Icons.account_balance_wallet_rounded,
                    color: AppColors.danger,
                    subtitle: '${data.receivables.sorted.length} عميل مدين',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const _DebtorsPage())),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // الرسم البياني
              _SalesChartCard(points: data.daily, currency: currency, showProfit: canSeeProfits),
              const SizedBox(height: 18),

              // الأكثر مبيعًا
              if (data.topSelling.isNotEmpty) ...[
                const SectionTitle(title: 'الأكثر مبيعًا (هذا الشهر)', icon: Icons.local_fire_department_rounded),
                _TopProductsCard(items: data.topSelling, currency: currency, showProfit: false),
                const SizedBox(height: 18),
              ],
              if (canSeeProfits && data.topProfitable.isNotEmpty) ...[
                const SectionTitle(title: 'الأكثر ربحًا (هذا الشهر)', icon: Icons.workspace_premium_rounded),
                _TopProductsCard(items: data.topProfitable, currency: currency, showProfit: true),
                const SizedBox(height: 18),
              ],

              // النواقص
              SectionTitle(
                title: '${s.lowStock} (${data.lowStock.length})',
                icon: Icons.inventory_rounded,
                trailing: 'عرض الكل',
                onTrailingTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LowStockScreen())),
              ),
              if (data.lowStock.isEmpty)
                _HintCard(
                  icon: Icons.check_circle_outline_rounded,
                  color: AppColors.success,
                  text: 'المخزون بحالة جيدة — لا توجد منتجات تحتاج تعبئة.',
                )
              else
                ...data.lowStock.take(4).map((p) => _LowStockTile(product: p, currency: currency)),
              const SizedBox(height: 18),

              // آخر الفواتير
              SectionTitle(title: 'آخر الفواتير', icon: Icons.receipt_rounded),
              if (data.recentSales.isEmpty)
                const _HintCard(
                  icon: Icons.receipt_long_outlined,
                  color: AppColors.info,
                  text: 'لا توجد فواتير بعد — أول عملية بيع ستظهر هنا فورًا.',
                )
              else
                ...data.recentSales.map((inv) => _RecentSaleTile(invoice: inv, currency: currency)),
            ],
          );
        },
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickAction({required this.icon, required this.label, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: isDark ? color.withOpacity(0.18) : color.withOpacity(0.1),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 5),
              Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
            ],
          ),
        ),
      ),
    );
  }
}

class _TodayHero extends StatelessWidget {
  final PeriodStats today;
  final double change;
  final bool showProfit;
  final String currency;

  const _TodayHero({required this.today, required this.change, required this.showProfit, required this.currency});

  @override
  Widget build(BuildContext context) {
    final positive = change >= 0;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, AppColors.primaryDark],
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.today_rounded, color: Colors.white70, size: 18),
              const SizedBox(width: 6),
              const Text('مبيعات اليوم', style: TextStyle(color: Colors.white70, fontSize: 13)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    Icon(positive ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                        color: Colors.white, size: 13),
                    Text(' ${change.abs().toStringAsFixed(0)}%',
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              Formatters.moneyFromCents(today.sales.cents, currency: currency),
              style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _HeroMini(label: 'فواتير', value: '${today.invoiceCount}'),
              const SizedBox(width: 18),
              if (showProfit) _HeroMini(label: 'ربح اليوم', value: Formatters.moneyFromCents(today.netProfit.cents, currency: currency)),
              if (!showProfit) _HeroMini(label: 'متوسط الفاتورة', value: Formatters.moneyFromCents(today.averageInvoice.cents, currency: currency)),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroMini extends StatelessWidget {
  final String label;
  final String value;
  const _HeroMini({required this.label, required this.value});
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 11)),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
      ],
    );
  }
}

class _SalesChartCard extends StatelessWidget {
  final List<DailyPoint> points;
  final String currency;
  final bool showProfit;

  const _SalesChartCard({required this.points, required this.currency, required this.showProfit});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final maxY = points.fold<double>(0, (m, p) => [m, p.sales.asDouble, p.profit.asDouble].reduce((a, b) => a > b ? a : b));
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 6),
            child: Row(
              children: [
                const Text('آخر 7 أيام', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                const Spacer(),
                _LegendDot(color: AppColors.primary, label: 'مبيعات'),
                if (showProfit) ...[
                  const SizedBox(width: 10),
                  _LegendDot(color: AppColors.accent, label: 'ربح'),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 168,
            child: points.isEmpty
                ? const Center(child: Text('لا توجد بيانات', style: TextStyle(fontSize: 12)))
                : BarChart(
                    BarChartData(
                      maxY: maxY == 0 ? 100 : maxY * 1.2,
                      alignment: BarChartAlignment.spaceAround,
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: maxY == 0 ? 25 : maxY / 3,
                        getDrawingHorizontalLine: (v) => FlLine(
                          color: isDark ? Colors.white10 : Colors.black12,
                          strokeWidth: 1,
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (v, meta) {
                              final i = v.toInt();
                              if (i < 0 || i >= points.length) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(Formatters.monthDay(points[i].day), style: const TextStyle(fontSize: 9.5)),
                              );
                            },
                          ),
                        ),
                      ),
                      barTouchData: BarTouchData(
                        touchTooltipData: BarTouchTooltipData(
                          getTooltipItem: (group, groupIndex, rod, rodIndex) => BarTooltipItem(
                            '${Formatters.moneyFromCents((rod.toY * 100).round(), currency: currency)}',
                            const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      barGroups: [
                        for (var i = 0; i < points.length; i++)
                          BarChartGroupData(x: i, barsSpace: 2, barRods: [
                            BarChartRodData(
                              toY: points[i].sales.asDouble,
                              color: AppColors.primary,
                              width: 10,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                            ),
                            if (showProfit)
                              BarChartRodData(
                                toY: points[i].profit.asDouble,
                                color: AppColors.accent,
                                width: 5,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                              ),
                          ]),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});
  @override
  Widget build(BuildContext context) => Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 10.5)),
      ]);
}

class _TopProductsCard extends StatelessWidget {
  final List<ProductSalesStat> items;
  final String currency;
  final bool showProfit;

  const _TopProductsCard({required this.items, required this.currency, required this.showProfit});

  @override
  Widget build(BuildContext context) {
    final max = items.fold<double>(0, (m, i) => [m, i.qtySold.asDouble, i.profit.asDouble].reduce((a, b) => a > b ? a : b));
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (final i in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: Text(i.name, style: const TextStyle(fontSize: 12.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: max == 0 ? 0 : ((showProfit ? i.profit.asDouble : i.qtySold.asDouble) / max).clamp(0.02, 1),
                        minHeight: 7,
                        backgroundColor: Colors.grey.withOpacity(0.15),
                        color: showProfit ? AppColors.accent : AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    showProfit
                        ? Formatters.moneyFromCents(i.profit.cents, withSymbol: false)
                        : Formatters.qty(i.qtySold.milli),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _LowStockTile extends ConsumerWidget {
  final Product product;
  final String currency;
  const _LowStockTile({required this.product, required this.currency});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final out = product.isOutOfStock;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        dense: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        leading: CircleAvatar(
          radius: 18,
          backgroundColor: (out ? AppColors.danger : AppColors.warning).withOpacity(0.14),
          child: Icon(out ? Icons.remove_shopping_cart_rounded : Icons.inventory_2_outlined,
              size: 18, color: out ? AppColors.danger : AppColors.warning),
        ),
        title: Text(product.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
        subtitle: Text(
          'المتاح: ${Formatters.qty(product.stockQty.milli)} ${product.unit.arabic} · حد التنبيه: ${Formatters.qty(product.minQty.milli)}',
          style: const TextStyle(fontSize: 11),
        ),
        trailing: Tag(
          text: out ? 'نفد' : 'منخفض',
          color: out ? AppColors.danger : AppColors.warning,
        ),
      ),
    );
  }
}

class _RecentSaleTile extends StatelessWidget {
  final SaleInvoice invoice;
  final String currency;
  const _RecentSaleTile({required this.invoice, required this.currency});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => SaleDetailScreen(saleId: invoice.id)),
        ),
        leading: CircleAvatar(
          backgroundColor: (invoice.isReturn ? AppColors.danger : AppColors.primary).withOpacity(0.13),
          child: Icon(invoice.isReturn ? Icons.assignment_return_rounded : Icons.receipt_rounded,
              size: 19, color: invoice.isReturn ? AppColors.danger : AppColors.primary),
        ),
        title: Text('${invoice.number} · ${invoice.userName}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        subtitle: Text(
          '${Formatters.dateTime(invoice.createdAt)} · ${invoice.paymentMethod.arabic}'
          '${invoice.due.isPositive ? ' · آجل' : ''}',
          style: const TextStyle(fontSize: 11),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              Formatters.moneyFromCents(invoice.total.cents, currency: currency),
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: invoice.isReturn ? AppColors.danger : null,
              ),
            ),
            if (invoice.due.isPositive)
              Text('متبقي ${Formatters.moneyFromCents(invoice.due.cents, withSymbol: false)}',
                  style: const TextStyle(fontSize: 10, color: AppColors.danger)),
          ],
        ),
      ),
    );
  }
}

class _HintCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  const _HintCard({required this.icon, required this.color, required this.text});
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(0.09),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5))),
        ],
      ),
    );
  }
}

/// صفحة المدينين (الأعلى مديونية).
class _DebtorsPage extends ConsumerWidget {
  const _DebtorsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(debtorsProvider);
    final currency = ref.watch(currencyProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('العملاء المدينون')),
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorState(error: e),
        data: (customers) => customers.isEmpty
            ? const EmptyState(
                icon: Icons.check_circle_outline_rounded,
                title: 'لا توجد مديونيات',
                subtitle: 'كل الفواتير الآجلة مسددة. أحسنت!',
              )
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: customers.length,
                itemBuilder: (ctx, i) {
                  final c = customers[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => CustomerDetailScreen(customerId: c.id)),
                      ),
                      title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(c.phone ?? 'بدون رقم هاتف', style: const TextStyle(fontSize: 11)),
                      trailing: Text(
                        Formatters.moneyFromCents(c.balance.cents, currency: currency),
                        style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.danger),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
