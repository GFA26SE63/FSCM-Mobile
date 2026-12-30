import 'package:flutter/material.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/data/models/performance.dart';
import 'package:fscm_mobile/features/sales/kpi/widgets/kpi_parts.dart';
import 'package:fscm_mobile/features/sales/kpi/widgets/report_body.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';

class SalesRankingContent extends StatelessWidget {
  const SalesRankingContent(
      {super.key, required this.report, required this.userId});
  final PerformanceReport<RankingEntry> report;
  final String userId;

  @override
  Widget build(BuildContext context) {
    final entries = report.entries;
    final mine = entries.where((entry) => entry.salesUserId == userId);
    // Ranks are per group, so a podium only makes sense for a single group.
    // Three columns do not fit large text; fall back to plain rows then.
    final podium = entries.length >= 3 &&
        entries.map((e) => e.salesGroupId).toSet().length == 1 &&
        MediaQuery.textScalerOf(context).scale(10) <= 13;
    final rest = podium ? entries.skip(3) : entries;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (mine.isEmpty)
        const AppCard(
            child: Text('Bạn chưa có thứ hạng được ghi nhận trong kỳ này.')),
      for (final entry in mine)
        AppCard(
            color: AppColors.primarySoft,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Vị trí của bạn · ${entry.group}: #${entry.rank}',
                  style: AppText.strong),
              Text(
                  '${Money.format(entry.recognizedRevenue)} · ${entry.orderCount} đơn',
                  style: AppText.mutedSmall),
            ])),
      const SectionTitle('Bảng xếp hạng nhân viên bán hàng'),
      const Text('Theo doanh thu ghi nhận sau khuyến mãi và điều chỉnh.',
          style: AppText.mutedSmall),
      const SizedBox(height: AppSpacing.sm),
      if (entries.isEmpty)
        const Text('Chưa có dữ liệu xếp hạng trong phạm vi được cấp quyền.'),
      if (podium)
        AppCard(
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          // Second, first, third.
          for (final i in const [1, 0, 2])
            Expanded(
                child: _PodiumPlace(entries[i],
                    mine: entries[i].salesUserId == userId)),
        ])),
      if (rest.isNotEmpty)
        KpiRowsCard(rows: [
          for (final entry in rest)
            _RankRow(
              rank: entry.rank,
              highlight: entry.salesUserId == userId,
              title:
                  '${entry.name}${entry.salesUserId == userId ? ' (bạn)' : ''}',
              subtitle: '${entry.group} · ${entry.orderCount} đơn',
              value: Money.format(entry.recognizedRevenue),
            ),
        ]),
    ]);
  }
}

class ProductRankingContent extends StatelessWidget {
  const ProductRankingContent({super.key, required this.report});
  final PerformanceReport<ProductRanking> report;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Sản phẩm bán chạy'),
          const Text(
              'Sản phẩm trong nhóm được cấp quyền; không phải chỉ riêng đơn của bạn.',
              style: AppText.mutedSmall),
          const SizedBox(height: AppSpacing.sm),
          if (report.entries.isEmpty)
            const AppCard(
                child: Text('Chưa có sản phẩm được ghi nhận trong kỳ này.'))
          else
            KpiRowsCard(rows: [
              for (final entry in report.entries)
                _RankRow(
                  rank: entry.rank,
                  title: entry.name,
                  subtitle:
                      '${entry.sku} · ${reportValue(entry.quantity)} ${entry.unit == 'carton' ? 'thùng' : entry.unit}',
                  value: Money.format(entry.adjustedNetRevenue),
                ),
            ]),
        ],
      );
}

/// The amount sits under the name so it never squeezes it on narrow screens.
class _RankRow extends StatelessWidget {
  const _RankRow(
      {required this.rank,
      required this.title,
      required this.subtitle,
      required this.value,
      this.highlight = false});
  final int rank;
  final String title, subtitle, value;
  final bool highlight;

  @override
  Widget build(BuildContext context) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        RankBadge(rank, highlight: highlight),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: AppText.cardTitle),
            Text(subtitle, style: AppText.mutedSmall),
            Text(value, style: AppText.strong),
          ]),
        ),
      ]);
}

class _PodiumPlace extends StatelessWidget {
  const _PodiumPlace(this.entry, {required this.mine});
  final RankingEntry entry;
  final bool mine;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(
            left: AppSpacing.xxs,
            right: AppSpacing.xxs,
            bottom: entry.rank == 1 ? AppSpacing.lg : 0),
        child: Column(children: [
          RankBadge(entry.rank, highlight: mine),
          const SizedBox(height: AppSpacing.s6),
          Text('${entry.name}${mine ? ' (bạn)' : ''}',
              textAlign: TextAlign.center, style: AppText.label),
          FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(Money.format(entry.recognizedRevenue),
                  style: AppText.caption)),
          Text('${entry.orderCount} đơn', style: AppText.mutedSmall),
        ]),
      );
}
