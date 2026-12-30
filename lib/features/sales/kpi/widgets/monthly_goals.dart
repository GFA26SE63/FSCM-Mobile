import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/features/sales/kpi/widgets/kpi_parts.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/core/utils/clock.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/sales/kpi/widgets/report_body.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';

final _monthlyGoals = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, month) async {
  ref.watch(currentUserProvider);
  final json = await ref.watch(apiClientProvider).get(
    '/reports/monthly-sales-kpis',
    query: {'month': month},
  ) as List<dynamic>;
  return json.cast<Map<String, dynamic>>();
});

class MonthlyGoals extends ConsumerStatefulWidget {
  const MonthlyGoals({super.key});

  @override
  ConsumerState<MonthlyGoals> createState() => _MonthlyGoalsState();
}

class _MonthlyGoalsState extends ConsumerState<MonthlyGoals> {
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final vietnam = AppClock.now().toUtc().add(const Duration(hours: 7));
    _month = DateTime.utc(vietnam.year, vietnam.month);
  }

  Future<void> _pickMonth() async {
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _MonthSheet(selected: _month),
    );
    if (picked != null && mounted) setState(() => _month = picked);
  }

  List<Widget> _progress(Object? value) => value is! num
      ? const []
      : [
          const SizedBox(height: AppSpacing.sm),
          KpiBar(value),
          const SizedBox(height: AppSpacing.xs),
          Text('Đạt ${reportPercent(value)}', style: AppText.label),
        ];

  @override
  Widget build(BuildContext context) {
    final period = _month.toIso8601String().substring(0, 10);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, AppSpacing.md, AppSpacing.sm, 0),
        child: Row(children: [
          Expanded(
            child: AppCard(
              margin: EdgeInsets.zero,
              padding: EdgeInsets.zero,
              child: Row(children: [
                IconButton(
                  tooltip: 'Tháng trước',
                  onPressed: () => setState(() {
                    _month = DateTime.utc(_month.year, _month.month - 1);
                  }),
                  icon: const Icon(AppIcons.previous),
                ),
                Expanded(
                  child: TextButton(
                    onPressed: _pickMonth,
                    child: Text('Tháng ${_month.month}/${_month.year} ▾',
                        textAlign: TextAlign.center,
                        style: AppText.sectionTitle),
                  ),
                ),
                IconButton(
                  tooltip: 'Tháng sau',
                  onPressed: () => setState(() {
                    _month = DateTime.utc(_month.year, _month.month + 1);
                  }),
                  icon: const Icon(AppIcons.next),
                ),
              ]),
            ),
          ),
          IconButton(
            tooltip: 'Tải lại',
            onPressed: () => ref.invalidate(_monthlyGoals(period)),
            icon: const Icon(AppIcons.refresh),
          ),
        ]),
      ),
      Expanded(
        child: ReportBody<List<Map<String, dynamic>>>(
          value: ref.watch(_monthlyGoals(period)),
          showReload: false,
          reload: () async {
            ref.invalidate(_monthlyGoals(period));
            await ref.read(_monthlyGoals(period).future);
          },
          // ReportBody already scrolls; a second ListView has no bounded height.
          builder: (rows) => Column(
            children: [
              if (rows.isEmpty)
                const ListTile(title: Text('Chưa có dữ liệu cho tháng này.')),
              for (final row in rows)
                AppCard(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(row['groupName'] as String,
                          style: AppText.sectionTitle),
                      const SizedBox(height: AppSpacing.md),
                      const Text('Doanh số', style: AppText.mutedSmall),
                      Text(Money.format(row['revenue'] as num),
                          style: AppText.display),
                      ..._progress(row['revenueAttainment']),
                      Text(
                          'Chỉ tiêu: ${row['revenueTarget'] is num ? Money.format(row['revenueTarget'] as num) : 'Chưa giao'}',
                          style: AppText.mutedSmall),
                      const Divider(
                          height: AppSpacing.xxl, color: AppColors.divider),
                      KpiStat(
                          'Điểm bán được duyệt',
                          '${row['approvedRetailers']} / '
                              '${row['approvedRetailerTarget'] ?? 'Chưa giao'}'),
                      ..._progress(row['referralAttainment']),
                      Text(
                          'Điểm bán đã gửi duyệt: ${row['submittedRetailers']}',
                          style: AppText.mutedSmall),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ]);
  }
}

/// Year stepper over a 12-month grid; pops with the chosen month.
class _MonthSheet extends StatefulWidget {
  const _MonthSheet({required this.selected});
  final DateTime selected;

  @override
  State<_MonthSheet> createState() => _MonthSheetState();
}

class _MonthSheetState extends State<_MonthSheet> {
  late int _year = widget.selected.year;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              IconButton(
                tooltip: 'Năm trước',
                onPressed: () => setState(() => _year--),
                icon: const Icon(AppIcons.previous),
              ),
              Expanded(
                child: Text('Năm $_year',
                    textAlign: TextAlign.center, style: AppText.sectionTitle),
              ),
              IconButton(
                tooltip: 'Năm sau',
                onPressed: () => setState(() => _year++),
                icon: const Icon(AppIcons.next),
              ),
            ]),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              alignment: WrapAlignment.center,
              children: [
                for (var month = 1; month <= 12; month++)
                  ChoiceChip(
                    label: Text('Tháng $month'),
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    // The fill colour marks the selection; a tick wraps the grid.
                    showCheckmark: false,
                    selectedColor: AppColors.primary,
                    labelStyle: _year == widget.selected.year &&
                            month == widget.selected.month
                        ? AppText.label.copyWith(color: AppColors.onPrimary)
                        : AppText.label,
                    selected: _year == widget.selected.year &&
                        month == widget.selected.month,
                    onSelected: (_) =>
                        Navigator.pop(context, DateTime.utc(_year, month)),
                  ),
              ],
            ),
          ]),
        ),
      );
}
