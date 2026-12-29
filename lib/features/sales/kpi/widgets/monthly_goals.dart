import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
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

  String _attainment(Object? value) =>
      value is num ? ' · ${(value * 100).toStringAsFixed(1)}%' : '';

  @override
  Widget build(BuildContext context) {
    final period = _month.toIso8601String().substring(0, 10);
    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(
          tooltip: 'Tháng trước',
          onPressed: () => setState(() {
            _month = DateTime.utc(_month.year, _month.month - 1);
          }),
          icon: const Icon(AppIcons.previous),
        ),
        Text('Tháng ${_month.month}/${_month.year}'),
        IconButton(
          tooltip: 'Tháng sau',
          onPressed: () => setState(() {
            _month = DateTime.utc(_month.year, _month.month + 1);
          }),
          icon: const Icon(AppIcons.next),
        ),
      ]),
      Expanded(
        child: ReportBody<List<Map<String, dynamic>>>(
          value: ref.watch(_monthlyGoals(period)),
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(row['groupName'] as String,
                          style: AppText.sectionTitle),
                      const SizedBox(height: AppSpacing.sm),
                      KvRow('Doanh số', Money.format(row['revenue'] as num),
                          bold: true),
                      KvRow(
                          'Chỉ tiêu',
                          '${row['revenueTarget'] is num ? Money.format(row['revenueTarget'] as num) : 'Chưa giao'}'
                              '${_attainment(row['revenueAttainment'])}'),
                      KvRow('Điểm bán đã gửi duyệt',
                          '${row['submittedRetailers']}'),
                      KvRow(
                          'Điểm bán được duyệt',
                          '${row['approvedRetailers']} / '
                              '${row['approvedRetailerTarget'] ?? 'Chưa giao'}'
                              '${_attainment(row['referralAttainment'])}'),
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
