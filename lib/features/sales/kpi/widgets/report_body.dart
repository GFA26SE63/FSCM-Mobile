import 'package:fscm_mobile/core/utils/numbers.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/data/models/performance.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';

class ReportBody<T> extends StatelessWidget {
  const ReportBody(
      {super.key,
      required this.value,
      required this.reload,
      required this.builder,
      this.header,
      this.showReload = true});
  final AsyncValue<T> value;
  final Future<void> Function() reload;
  final Widget Function(T) builder;

  /// False when the screen offers its own reload button.
  final bool showReload;

  /// Shown beside the reload button.
  final Widget Function(T)? header;

  Future<void> _reload() async {
    try {
      await reload();
    } catch (_) {
      // The provider error is rendered by AsyncBody, never as an empty report.
    }
  }

  @override
  Widget build(BuildContext context) => AsyncBody<T>(
      value: value,
      onRetry: () {
        unawaited(_reload());
      },
      builder: (data) => RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                if (showReload)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: header?.call(data) ?? const SizedBox()),
                    IconButton(
                        tooltip: 'Tải lại',
                        onPressed: value.isLoading ? null : _reload,
                        icon: const Icon(AppIcons.refresh)),
                  ]),
                builder(data),
              ],
            ),
          ));
}

class ReportHeader<T> extends StatelessWidget {
  const ReportHeader({super.key, required this.report});
  final PerformanceReport<T> report;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              '${AppDates.dateText(report.fromDate)} – ${AppDates.dateText(report.toDate)}',
              style: AppText.label),
          Text(
              '${report.scope == 'OwnGroup' || report.scope == 'Group' ? 'Nhóm được cấp quyền' : report.scope}'
              ' · tải lúc ${AppDates.timeDay(report.loadedAt)} (giờ Việt Nam)',
              style: AppText.mutedSmall),
        ]),
      );
}

String reportValue(num value) => formatQuantity(value);
String reportPercent(num ratio) =>
    '${(ratio * 100).toStringAsFixed(1).replaceAll('.', ',')}%';
