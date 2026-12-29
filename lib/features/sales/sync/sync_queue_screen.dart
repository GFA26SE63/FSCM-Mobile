import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/offline_order.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/features/sales/orders/widgets/offline_draft_actions.dart';
import 'package:fscm_mobile/features/sales/orders/widgets/price_difference_card.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/status_chip.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/empty_state.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/sync/sync_queue_logic.dart';
import 'package:fscm_mobile/sync/sync_service.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/core/network/network_monitor.dart';

class SyncQueueScreen extends ConsumerWidget {
  const SyncQueueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(offlineQueueProvider);
    final sync = ref.watch(syncServiceProvider);
    final online = ref.watch(networkMonitorProvider).online;
    final entries = queue.valueOrNull ?? const <OfflineOrder>[];
    final counts = SyncQueueLogic.tabCounts(entries);

    return DefaultTabController(
      length: 2,
      child: AppScaffold(
        appBar: AppHeader(
          title: const Text('Bản nháp trên máy'),
          actions: [
            IconButton(
              tooltip: 'Tải lại bản nháp',
              onPressed: () => ref.invalidate(offlineQueueProvider),
              icon: const Icon(AppIcons.refresh),
            ),
          ],
          bottom: TabBar(
            // Whole labels: scroll the tabs where they no longer fit.
            isScrollable: isHugeText(context),
            tabAlignment:
                isHugeText(context) ? TabAlignment.start : TabAlignment.fill,
            indicatorSize: TabBarIndicatorSize.tab,
            tabs: [
              Tab(text: 'Chưa gửi (${counts['todo']! + counts['doing']!})'),
              Tab(text: 'Đã gửi / kết quả (${counts['done']})'),
            ],
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
              child: InfoBanner(
                tone: online ? StatusTone.info : StatusTone.warning,
                icon: online ? AppIcons.info : AppIcons.offline,
                text: online
                    ? 'Chạm vào bản nháp để xem chi tiết hoặc kiểm tra kết quả gửi.'
                    : 'Đang ngoại tuyến. Bản nháp đủ điều kiện sẽ tự gửi khi có mạng trở lại.',
              ),
            ),
            if (sync.lastError != null)
              InfoBanner(text: sync.lastError!, tone: StatusTone.danger),
            Expanded(
              child: AsyncBody<List<OfflineOrder>>(
                value: queue,
                onRetry: () => ref.invalidate(offlineQueueProvider),
                builder: (list) => TabBarView(
                  children: [
                    _DraftList(
                      entries: list
                          .where(
                            (entry) =>
                                entry.status == SyncStatus.pending ||
                                entry.status == SyncStatus.failed ||
                                entry.status == SyncStatus.needsConfirmation ||
                                entry.status == SyncStatus.syncing,
                          )
                          .toList(),
                    ),
                    _DraftList(
                      entries: list
                          .where(
                            (entry) =>
                                entry.status == SyncStatus.synced ||
                                entry.status == SyncStatus.rejected,
                          )
                          .toList(),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DraftList extends StatelessWidget {
  const _DraftList({required this.entries});

  final List<OfflineOrder> entries;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return const EmptyState(
        icon: AppIcons.orders,
        title: 'Không có bản nháp trong mục này.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.lg),
      itemCount: entries.length,
      separatorBuilder: (_, index) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (_, index) => _DraftCard(
        entry: entries[index],
      ),
    );
  }
}

class _DraftCard extends ConsumerWidget {
  const _DraftCard({required this.entry});

  final OfflineOrder entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payload = entry.payload;

    return AppCard(
      margin: EdgeInsets.zero,
      onTap: () => context.push(
        ref.read(currentUserProvider)?.role == UserRole.retailer
            ? AppRoutes.rtOrderDetail(entry.localCode)
            : AppRoutes.salesOrderDetail(entry.localCode),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              Text(entry.localCode, style: AppText.strong),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  StatusChip(
                      label: entry.status.label, tone: entry.status.tone),
                  const Icon(AppIcons.next),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s6),
          Text('${payload.retailerName} · ${payload.retailerCode}',
              style: AppText.bodyMedium),
          Text(AppDates.timeDay(entry.createdAt.toLocal()),
              style: AppText.mutedSmall),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text('${payload.lines.length} sản phẩm · Tạm tính',
                    style: AppText.muted),
              ),
              Text(Money.format(payload.localFinal), style: AppText.strong),
            ],
          ),
          if (entry.serverOrderCode.isNotEmpty)
            Text('Mã máy chủ: ${entry.serverOrderCode}',
                style: AppText.mutedSmall),
          if (entry.status == SyncStatus.synced && entry.finalAmount != null)
            PriceDifferenceCard(
              localAmount: payload.localFinal,
              serverAmount: entry.finalAmount!,
              title: 'Kết quả lúc gửi',
              serverLabel: 'Máy chủ đã trả về',
            ),
          if (entry.status != SyncStatus.synced &&
              entry.status != SyncStatus.rejected)
            const Divider(height: AppSpacing.lg),
          OfflineDraftActions(entry: entry, inList: true),
        ],
      ),
    );
  }
}
