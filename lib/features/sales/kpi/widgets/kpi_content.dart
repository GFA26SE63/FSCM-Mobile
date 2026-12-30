import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/data/models/performance.dart';
import 'package:fscm_mobile/features/sales/kpi/widgets/kpi_parts.dart';
import 'package:fscm_mobile/features/sales/kpi/widgets/report_body.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';

class KpiContent extends StatelessWidget {
  const KpiContent({super.key, required this.report});
  final SalesKpi report;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (report.entries.isEmpty)
            const AppCard(
                child: Text('Chưa có dữ liệu KPI của bạn trong kỳ này.')),
          for (final entry in report.entries) ...[
            _Hero(entry: entry),
            if (entry.metrics.isNotEmpty) ...[
              const SectionTitle('Chỉ số KPI'),
              KpiRowsCard(rows: [
                for (final metric in entry.metrics)
                  KpiMetricRow(metric: metric),
              ]),
            ],
            RetailerRevenueList(orders: entry.orders),
            ContributingOrders(orders: entry.orders),
          ],
          Text(
              'Cấu hình #${report.configurationVersion} · hiệu lực '
              '${report.configurationEffectiveFrom}',
              style: AppText.mutedSmall),
        ],
      );
}

class _Hero extends StatelessWidget {
  const _Hero({required this.entry});
  final SalesKpiEntry entry;

  @override
  Widget build(BuildContext context) => AppCard(
        color: AppColors.primarySoft,
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(entry.groupName, style: AppText.label),
          const SizedBox(height: AppSpacing.sm),
          Text(reportPercent(entry.overallCompletionRate),
              style: AppText.display
                  .copyWith(fontSize: 36, color: AppColors.primaryDark)),
          const Text('Hoàn thành tổng thể', style: AppText.mutedSmall),
          const SizedBox(height: AppSpacing.s10),
          KpiBar(entry.overallCompletionRate),
          const SizedBox(height: AppSpacing.md),
          Wrap(spacing: AppSpacing.xxl, runSpacing: AppSpacing.sm, children: [
            KpiStat(
                'Doanh thu ghi nhận', Money.format(entry.recognizedRevenue)),
            KpiStat('Số đơn đóng góp', '${entry.orders.length}'),
          ]),
        ]),
      );
}

class KpiMetricRow extends StatelessWidget {
  const KpiMetricRow({super.key, required this.metric});
  final KpiMetric metric;

  String _amount(num value) => metric.unit == 'ratio'
      ? reportPercent(value)
      : '${reportValue(value)} ${switch (metric.unit) {
          'order' => 'đơn',
          'retailer' => 'điểm bán',
          _ => metric.unit,
        }}';

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(metric.name, style: AppText.cardTitle)),
          const SizedBox(width: AppSpacing.sm),
          Text(reportPercent(metric.completionRate), style: AppText.strong),
        ]),
        const SizedBox(height: AppSpacing.sm),
        KpiBar(metric.completionRate),
        const SizedBox(height: AppSpacing.sm),
        Wrap(spacing: AppSpacing.xxl, runSpacing: AppSpacing.sm, children: [
          KpiStat('Thực đạt', _amount(metric.actual)),
          KpiStat(
              metric.code == 'promotionRevenueRatio'
                  ? 'Ngưỡng tối đa'
                  : 'Mục tiêu',
              _amount(metric.target)),
        ]),
      ]);
}

/// Collapsed by default so long lists do not bury the KPI figures.
class _Section extends StatelessWidget {
  const _Section(
      {required this.title, required this.count, required this.children});
  final String title, count;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AppCard(
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          title: Text(title, style: AppText.sectionTitle),
          subtitle: Text(count, style: AppText.mutedSmall),
          children: children,
        ),
      );
}

/// Keeps the existing retailer breakdown, using the server's contributing orders.
class RetailerRevenueList extends StatelessWidget {
  const RetailerRevenueList({super.key, required this.orders});
  final List<KpiOrder> orders;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<KpiOrder>>{};
    for (final order in orders) {
      groups.putIfAbsent(order.retailerId, () => []).add(order);
    }
    num sum(List<KpiOrder> rows, num Function(KpiOrder) of) =>
        rows.fold<num>(0, (total, order) => total + of(order));
    return _Section(
        title: 'Theo điểm bán',
        count: groups.isEmpty
            ? 'Không có đơn phù hợp.'
            : '${groups.length} điểm bán',
        children: [
          for (final rows in groups.values)
            ListTile(
              title: Text(rows.first.retailerName, style: AppText.strong),
              subtitle: Text(
                  '${rows.first.retailerCode} · ${rows.length} đơn\n'
                  'Trước khuyến mãi ${Money.format(sum(rows, (o) => o.revenueBeforePromotion))}\n'
                  'Khuyến mãi ${Money.minus(sum(rows, (o) => o.promotionAmount))}\n'
                  'Sau khuyến mãi ${Money.format(sum(rows, (o) => o.revenueAfterPromotion))}\n'
                  'Doanh thu ghi nhận ${Money.format(sum(rows, (o) => o.recognizedRevenue))}',
                  style: AppText.mutedSmall),
            ),
        ]);
  }
}

class ContributingOrders extends StatelessWidget {
  const ContributingOrders({super.key, required this.orders});
  final List<KpiOrder> orders;

  @override
  Widget build(BuildContext context) => _Section(
          title: 'Đơn hàng đóng góp',
          count: orders.isEmpty
              ? 'Chưa có đơn hàng được ghi nhận.'
              : '${orders.length} đơn',
          children: [
            for (final order in orders)
              ListTile(
                onTap: () => context.push(AppRoutes.salesOrderDetail(order.id)),
                title: Text(order.code, style: AppText.strong),
                subtitle: Text(
                    '${order.retailerName} · ${order.retailerCode}\n'
                    'Ghi nhận ${order.recognitionDate}: ${Money.format(order.recognizedRevenue)}\n'
                    'Trước khuyến mãi ${Money.format(order.revenueBeforePromotion)}\n'
                    'Khuyến mãi ${Money.minus(order.promotionAmount)}\n'
                    'Sau khuyến mãi ${Money.format(order.revenueAfterPromotion)}\n'
                    'Điều chỉnh được duyệt ${Money.format(order.adjustment)}',
                    style: AppText.mutedSmall),
                trailing: const Icon(AppIcons.next),
              ),
          ]);
}
