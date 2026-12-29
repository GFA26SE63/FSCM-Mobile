import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fscm_mobile/shared/widgets/money_text.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/core/utils/clock.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/data/models/receivable.dart';
import 'package:fscm_mobile/data/repositories/finance_repository.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/chip_filter_bar.dart';
import 'package:fscm_mobile/shared/widgets/empty_state.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/status_chip.dart';

enum _DebtFilter { all, overdue, unpaid, paid }

/// "Công nợ điểm bán": my retailers' credit orders with an overdue filter.
class DebtsScreen extends ConsumerStatefulWidget {
  const DebtsScreen({super.key});

  @override
  ConsumerState<DebtsScreen> createState() => _DebtsScreenState();
}

class _DebtsScreenState extends ConsumerState<DebtsScreen> {
  _DebtFilter _filter = _DebtFilter.all;

  bool _match(Receivable r) {
    switch (_filter) {
      case _DebtFilter.all:
        return true;
      case _DebtFilter.overdue:
        return r.isOverdue;
      case _DebtFilter.unpaid:
        return !r.isPaid && !r.isOverdue;
      case _DebtFilter.paid:
        return r.isPaid;
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(receivablesProvider);
    return AppScaffold(
      appBar: AppHeader(title: const Text('Công nợ điểm bán')),
      body: Column(
        children: <Widget>[
          Container(
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(bottom: BorderSide(color: AppColors.divider)),
              ),
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.s10),
              child: ChipFilterBar<_DebtFilter>(
                options: const <ChipOption<_DebtFilter>>[
                  ChipOption<_DebtFilter>(_DebtFilter.all, 'Tất cả'),
                  ChipOption<_DebtFilter>(_DebtFilter.overdue, 'Quá hạn'),
                  ChipOption<_DebtFilter>(_DebtFilter.unpaid, 'Chưa đến hạn'),
                  ChipOption<_DebtFilter>(_DebtFilter.paid, 'Đã thu'),
                ],
                selected: _filter,
                onSelected: (v) => setState(() => _filter = v),
              )),
          Expanded(
            child: AsyncBody<List<Receivable>>(
              value: value,
              onRetry: () => ref.invalidate(receivablesProvider),
              builder: (all) {
                final open = all
                    .where((r) => !r.isPaid)
                    .fold<int>(0, (s, r) => s + r.outstandingAmount);
                final list = all.where(_match).toList();
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(receivablesProvider),
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    children: <Widget>[
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Text('Tổng còn phải thu',
                                style: AppText.muted),
                            const SizedBox(height: AppSpacing.xs),
                            MoneyText(open,
                                style: AppText.display.copyWith(
                                    fontSize: 24,
                                    color: open > 0
                                        ? AppColors.danger
                                        : AppColors.text)),
                          ],
                        ),
                      ),
                      if (isHugeText(context))
                        const ExpansionTile(
                          title: Text('Cách thu nợ'),
                          children: <Widget>[InfoBanner(text: _rule)],
                        )
                      else
                        const InfoBanner(text: _rule),
                      if (list.isEmpty) const SizedBox(height: 40),
                      if (list.isEmpty)
                        const EmptyState(
                            title: 'Không có khoản công nợ phù hợp.'),
                      for (final r in list) _tile(context, r),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  static const String _rule =
      'Hạn trả = ngày giao + kỳ hạn của điểm bán (7 / 14 / 30 ngày). Sales theo dõi và nhắc điểm bán thanh toán qua PayOS hoặc chuyển khoản; nhân viên vận hành xác nhận chuyển khoản trên Portal.';

  Widget _tile(BuildContext context, Receivable r) {
    final daysLate = r.daysOverdue(AppClock.now());
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: <Widget>[
              Text(r.retailerName, style: AppText.strong),
              StatusChip(label: r.status.label, tone: r.status.tone),
            ],
          ),
          Text(
              '${r.orderCode} · giao ${AppDates.date(r.deliveredAt)} · hạn ${AppDates.date(r.dueDate)}',
              style: AppText.mutedSmall),
          const SizedBox(height: AppSpacing.s10),
          KvRow(r.isPaid ? 'Đã thu' : 'Hiện cần thu',
              Money.format(r.isPaid ? r.amount : r.outstandingAmount),
              bold: true),
          if (r.isOverdue)
            Text('Quá hạn $daysLate ngày',
                style: AppText.cardTitle.copyWith(color: AppColors.danger)),
        ],
      ),
    );
  }
}
