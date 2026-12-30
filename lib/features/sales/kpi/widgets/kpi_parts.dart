import 'package:flutter/material.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';

/// Progress towards a target; turns green once the target is reached.
class KpiBar extends StatelessWidget {
  const KpiBar(this.ratio, {super.key});
  final num ratio;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: AppRadius.pillAll,
        child: LinearProgressIndicator(
          minHeight: 8,
          backgroundColor: AppColors.primarySoft,
          color: ratio >= 1 ? AppColors.success : AppColors.primary,
          value: ratio.clamp(0, 1).toDouble(),
        ),
      );
}

/// Label above value, used side by side inside a [Wrap].
class KpiStat extends StatelessWidget {
  const KpiStat(this.label, this.value, {super.key});
  final String label, value;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppText.mutedSmall),
          Text(value, style: AppText.strong),
        ],
      );
}

/// Round rank badge: the first three places and the current user stand out.
class RankBadge extends StatelessWidget {
  const RankBadge(this.rank, {super.key, this.highlight = false});
  final int rank;
  final bool highlight;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        padding: const EdgeInsets.all(AppSpacing.xs),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: highlight
              ? AppColors.primary
              : rank <= 3
                  ? AppColors.warningSoft
                  : AppColors.surfaceAlt,
        ),
        child: Text('$rank',
            style: AppText.caption.copyWith(
                color: highlight
                    ? AppColors.onPrimary
                    : rank <= 3
                        ? AppColors.warning
                        : AppColors.textMuted)),
      );
}

/// One card holding several rows separated by dividers.
class KpiRowsCard extends StatelessWidget {
  const KpiRowsCard({super.key, required this.rows});
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => AppCard(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0)
              const Divider(height: AppSpacing.xl, color: AppColors.divider),
            row,
          ],
        ]),
      );
}
