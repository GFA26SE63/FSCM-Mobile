import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/network/network_monitor.dart';
import 'package:fscm_mobile/core/utils/clock.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/offline_order.dart';
import 'package:fscm_mobile/data/repositories/data_version.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/features/sales/orders/draft_edit_screen.dart';
import 'package:fscm_mobile/features/sales/orders/widgets/offline_condition_review.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/sync/sync_queue_logic.dart';
import 'package:fscm_mobile/sync/sync_service.dart';

class OfflineDraftActions extends ConsumerWidget {
  const OfflineDraftActions({
    super.key,
    required this.entry,
    this.onDeleted,
    this.inList = false,
  });

  final OfflineOrder entry;
  final VoidCallback? onDeleted;
  final bool inList;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncServiceProvider);
    final online = ref.watch(networkMonitorProvider).online;

    final editable = SyncQueueLogic.canEdit(entry);
    final sendable = SyncQueueLogic.canSend(
      entry,
      AppClock.now(),
    );
    final completed = entry.status == SyncStatus.synced ||
        entry.status == SyncStatus.rejected;

    if (completed) {
      return entry.error.isEmpty
          ? const SizedBox.shrink()
          : Text(
              entry.error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            );
    }

    final needsConfirmation = entry.status == SyncStatus.needsConfirmation;
    final canConfirm = needsConfirmation && entry.conditionConflict != null;

    final actions = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (entry.error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              entry.error,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        if (canConfirm)
          OfflineConditionReview(conflict: entry.conditionConflict!),
        if (!online && !inList)
          const InfoBanner(
            tone: StatusTone.warning,
            icon: Icons.cloud_off_outlined,
            text: 'Khi có mạng trở lại, bấm Gửi đơn để gửi bản nháp.',
          ),
        if (entry.status == SyncStatus.syncing && !sendable)
          const Padding(
            padding: EdgeInsets.only(top: AppSpacing.s6),
            child: Text(
              'Lần gửi trước chưa có kết quả. Nếu ứng dụng bị ngắt, '
              'chờ 2 phút rồi tải lại để thử gửi cùng yêu cầu.',
            ),
          ),
        if (!editable)
          const Padding(
            padding: EdgeInsets.only(top: AppSpacing.s6),
            child: Text(
              'Yêu cầu đã bắt đầu gửi. Chưa được sửa nội dung '
              'cho tới khi xác định kết quả từ máy chủ.',
            ),
          ),
        if (online || editable)
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (online)
                FilledButton.icon(
                  onPressed: sync.busy || (!sendable && !canConfirm)
                      ? null
                      : () => _send(context, ref),
                  icon: const Icon(Icons.send_outlined),
                  label: Text(
                    sync.phase == SyncPhase.pushing
                        ? 'Đang gửi...'
                        : needsConfirmation
                            ? 'Xem và xác nhận điều kiện'
                            : entry.lastAttemptAt == null
                                ? 'Gửi đơn'
                                : 'Kiểm tra kết quả / gửi lại',
                  ),
                ),
              if (editable) ...[
                if (online)
                  OutlinedButton.icon(
                    onPressed: sync.busy ? null : () => _edit(context),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Sửa'),
                  )
                else
                  FilledButton.icon(
                    onPressed: sync.busy ? null : () => _edit(context),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Sửa bản nháp'),
                  ),
                PopupMenuButton<String>(
                  enabled: !sync.busy,
                  tooltip: 'Thao tác bản nháp',
                  onSelected: (_) => _delete(context, ref),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        'Xóa bản nháp',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
      ],
    );
    return inList ? actions : AppCard(child: actions);
  }

  void _edit(BuildContext context) {
    Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => DraftEditScreen(entry: entry)),
    );
  }

  Future<void> _send(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final service = ref.read(syncServiceProvider.notifier);
    final conflict = entry.status == SyncStatus.needsConfirmation
        ? entry.conditionConflict
        : null;
    final confirmed = conflict != null
        ? await showModalBottomSheet<bool>(
              context: context,
              isScrollControlled: true,
              builder: (_) => OfflineConditionReviewSheet(
                localCode: entry.localCode,
                conflict: conflict,
              ),
            ) ==
            true
        : await confirmDialog(
            context,
            title: 'Gửi ${entry.localCode}?',
            message: 'Gửi riêng bản nháp này lên hệ thống. '
                'Máy chủ sẽ kiểm tra lại giá, hạn sử dụng tối thiểu và phạm vi điểm bán.',
            confirmLabel: 'Gửi',
          );

    if (!context.mounted || !confirmed) {
      return;
    }

    final sent = await service.sendDraft(
      entry.clientRequestId,
      confirmedConditions: conflict,
    );

    if (!context.mounted) {
      return;
    }

    final state = ref.read(syncServiceProvider);

    showAppSnack(
      context,
      sent
          ? state.lastSummary ?? 'Đã gửi bản nháp.'
          : state.lastError ??
              state.lastSummary ??
              'Chưa gửi được. Bản nháp vẫn được giữ.',
      error: !sent && state.lastError != null,
    );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final repository = ref.read(orderRepositoryProvider);

    final confirmed = await confirmDialog(
      context,
      title: 'Xóa bản nháp?',
      message: 'Xóa ${entry.localCode} khỏi máy. '
          'Chỉ bản nháp chưa từng gửi mới được xóa.',
      confirmLabel: 'Xóa',
    );

    if (!context.mounted || !confirmed) {
      return;
    }

    try {
      await repository.removeFromQueue(entry.clientRequestId);

      if (!context.mounted) {
        return;
      }

      ref.read(dataVersionProvider.notifier).state++;
      showAppSnack(context, 'Đã xóa bản nháp.');
      onDeleted?.call();
    } catch (error) {
      if (context.mounted) {
        showAppSnack(
          context,
          ApiException.describe(error),
          error: true,
        );
      }
    }
  }
}
