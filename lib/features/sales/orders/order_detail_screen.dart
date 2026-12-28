import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/offline_order.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/models/timeline_entry.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/features/sales/orders/widgets/price_difference_card.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/delivery_demand_view.dart';
import 'package:fscm_mobile/shared/widgets/delivery_billing_view.dart';
import 'package:fscm_mobile/data/remote/delivery_plans_api.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/allocation_retry_button.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/widgets/order_widgets.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';
import 'package:fscm_mobile/shared/widgets/timeline_list.dart';
import 'package:fscm_mobile/features/sales/orders/widgets/offline_draft_actions.dart';
import 'package:fscm_mobile/features/sales/orders/widgets/sales_order_cancel_button.dart';
import 'widgets/shortage_order_actions.dart';

class SalesOrderDetailScreen extends ConsumerWidget {
  const SalesOrderDetailScreen({
    super.key,
    required this.code,
  });

  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(orderDetailProvider(code));
    final queue = ref.watch(offlineQueueProvider);

    return AppScaffold(
      appBar: AppHeader(
        // Route param may be the order GUID; show the order code once loaded.
        title: Text(
          (value.valueOrNull?.code.isNotEmpty ?? false)
              ? value.valueOrNull!.code
              : 'Chi tiết đơn hàng',
        ),
        actions: [
          IconButton(
            tooltip: 'Tải lại',
            onPressed: () {
              final order = value.valueOrNull;
              if (order != null) {
                ref.invalidate(deliveryPlanProvider(order.id));
                ref.invalidate(deliveryBillingProvider(order.id));
              }
              ref.invalidate(orderDetailProvider(code));
              ref.invalidate(offlineQueueProvider);
            },
            icon: const Icon(AppIcons.refresh),
          ),
        ],
      ),
      body: AsyncBody<Order>(
        value: value,
        onRetry: () {
          ref.invalidate(orderDetailProvider(code));
          ref.invalidate(offlineQueueProvider);
        },
        builder: (order) {
          if (order.isDemandOrder) {
            return DeliveryDemandView(order: order, retailer: false);
          }
          final entries = queue.valueOrNull ?? const <OfflineOrder>[];

          final matches = entries.where(
            (entry) =>
                (order.offlineCode.isNotEmpty &&
                    entry.localCode == order.offlineCode) ||
                (order.code.isNotEmpty &&
                    entry.serverOrderCode == order.code) ||
                entry.localCode == code,
          );

          return _Detail(
            order: order,
            entry: matches.isEmpty ? null : matches.first,
          );
        },
      ),
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail({
    required this.order,
    required this.entry,
  });

  final Order order;
  final OfflineOrder? entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final localQueued = order.isLocalQueued;
    // Order detail only carries createdByUserId; the name is known only when
    // the creator is the signed-in user (or the order came from this device).
    // Sales only reads orders it created (Backend OrderStore scope), so a
    // creator matching the signed-in user is labelled with that user's role.
    final me = ref.watch(currentUserProvider);
    final mine = me != null &&
        (order.createdByUserId == me.id || entry != null || localQueued);
    final creatorName = order.createdByName.isNotEmpty
        ? order.createdByName
        : mine
            ? me.fullName
            : '';
    final creator = creatorName.isEmpty
        ? ''
        : mine
            ? '${me.role == UserRole.retailer ? 'Nhà bán lẻ' : 'Nhân viên bán hàng'}'
                ' · $creatorName'
            : creatorName;
    final hasStoredQuote = entry?.payload.localQuote != null;

    final localAmount = order.localFinal ??
        (entry?.status == SyncStatus.synced ? entry?.payload.localFinal : null);

    final estimatedAt = entry?.payload.estimatedAt;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        // Header card (prototype: code + status chip, created at / by).
        AppCard(
          margin: const EdgeInsets.only(bottom: AppSpacing.s10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  // Shrinks instead of breaking the code in the middle.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(order.displayCode,
                        style: AppText.display.copyWith(color: AppColors.text)),
                  ),
                  OrderStatusChip(order),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Tạo lúc ${AppDates.timeDay(order.createdAt.toLocal())}'
                '${creator.isEmpty ? '' : ' · $creator'}',
                style: AppText.mutedSmall,
              ),
            ],
          ),
        ),
        const SectionTitle('Điểm bán'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(order.retailerName, style: AppText.cardTitle),
              if (order.retailerCode.isNotEmpty)
                Text('Mã ${order.retailerCode}', style: AppText.muted),
            ],
          ),
        ),
        AllocationRetryButton(order: order),
        if (order.syncStatus == SyncStatus.synced && entry?.serverOrder != null)
          const InfoBanner(
            text: 'Đang xem kết quả đã lưu lúc gửi. '
                'Tải lại khi có mạng để cập nhật tiến trình đơn.',
          ),
        if (order.isDeliveryOrder)
          DeliveryOrderBilling(orderId: order.id, waveId: order.deliveryWaveId),
        if (order.status.isRejectedOrCancelled)
          InfoBanner(
            tone: StatusTone.danger,
            icon: AppIcons.blocked,
            title: order.status == OrderStatus.outOfStock
                ? 'Đơn chưa đủ hàng'
                : 'Lý do từ chối',
            text: order.rejectReason.isEmpty
                ? order.status == OrderStatus.outOfStock
                    ? 'Máy chủ chưa phân bổ đủ hàng cho đơn này.'
                    : 'Hệ thống từ chối đơn hàng.'
                : order.rejectReason,
          ),
        if (order.isOffline && order.status == OrderStatus.outOfStock)
          const InfoBanner(
            text: 'Đơn đã gửi lên máy chủ nhưng chưa đủ hàng để lập báo giá. '
                'Bạn có thể hủy đơn và tạo đơn mới sau khi trao đổi với điểm bán.',
          ),
        if (order.syncStatus?.isUnsent == true)
          const InfoBanner(
            icon: AppIcons.download,
            text: 'Đơn đang lưu trên máy. Giá và khuyến mãi là bản '
                'tạm tính lúc lưu, không phải báo giá cuối. '
                'Máy chủ sẽ tính lại khi nhận đơn.',
          ),
        if (localQueued && !hasStoredQuote)
          const InfoBanner(
            tone: StatusTone.warning,
            text: 'Đơn cũ chỉ còn số tiền tạm tính đã lưu, không có '
                'bản giá chi tiết từng dòng. Ứng dụng không dùng '
                'danh mục sản phẩm mới để thay thế giá ban đầu.',
          ),
        if (!localQueued && localAmount != null)
          PriceDifferenceCard(
            localAmount: localAmount,
            serverAmount: order.finalAmount,
            title: 'Đối chiếu với bản ngoại tuyến',
            serverLabel: 'Giá hệ thống hiện tại',
          ),
        if (entry?.status == SyncStatus.synced && entry?.finalAmount != null)
          PriceDifferenceCard(
            localAmount: entry!.payload.localFinal,
            serverAmount: entry!.finalAmount!,
            title: 'Đối chiếu tại thời điểm gửi',
            serverLabel: 'Kết quả máy chủ lúc gửi',
          ),
        if (!localQueued && order.changeReason.isNotEmpty)
          InfoBanner(text: order.changeReason),
        if (order.hasDelivery) DeliveryInfoCard(order),
        if (!localQueued || hasStoredQuote) ...[
          const SectionTitle('Sản phẩm'),
          OrderLinesCard(
            order,
            showBatches: !order.status.isRejectedOrCancelled,
          ),
          const SectionTitle('Khuyến mãi áp dụng'),
          AppliedPromoCard(
            order.appliedPromos,
            emptyText: 'Không có khuyến mãi.',
          ),
          const SizedBox(height: AppSpacing.s10),
          if (localQueued)
            const InfoBanner(
              text: 'Các khoản tiền bên dưới là tạm tính đã lưu trên máy.',
            ),
          TotalsCard(
            finalLabel: order.isDeliveryOrder
                ? 'Giá trị DO trước đối soát'
                : 'Thành tiền',
            total: order.total,
            discount: order.discount,
          ),
        ] else
          AppCard(
            child: KvRow(
              'Số tiền tạm tính đã lưu',
              Money.format(order.localFinal ?? order.finalAmount),
            ),
          ),
        const SectionTitle('Thông tin đơn'),
        AppCard(
          child: Column(
            children: [
              KvRow(
                'Thanh toán',
                order.payment.labelWithTerm(order.creditTerm),
              ),
              if (entry != null) KvRow('Trạng thái gửi', entry!.status.label),
              KvRow(
                'Người tạo',
                creator.isEmpty ? '—' : creator,
              ),
              KvRow(
                'Kênh tạo',
                order.isOffline ? 'Ngoại tuyến (OFF)' : 'Trực tuyến',
              ),
              if (order.offlineCode.isNotEmpty)
                KvRow('Mã tạm trên máy', order.offlineCode)
              else if (entry != null)
                KvRow('Mã tạm trên máy', entry!.localCode),
              if (entry?.serverOrderCode.isNotEmpty == true)
                KvRow('Mã đơn máy chủ', entry!.serverOrderCode)
              else if (order.code.isNotEmpty)
                KvRow('Mã đơn máy chủ', order.code),
              if (order.syncMode.isNotEmpty)
                KvRow('Cách đồng bộ', order.syncMode)
              else if (entry?.syncMode.isNotEmpty == true)
                KvRow('Cách đồng bộ', entry!.syncMode),
            ],
          ),
        ),
        const SectionTitle('Thời gian'),
        AppCard(
          child: Column(
            children: [
              KvRow(
                order.isLocalQueued
                    ? 'Lưu nháp lúc (giờ VN)'
                    : 'Tạo đơn lúc (giờ VN)',
                AppDates.timeDay(order.createdAt),
              ),
              if (order.serverReceivedAt != null)
                KvRow(
                  'Máy chủ nhận đơn lúc (giờ VN)',
                  AppDates.timeDay(order.serverReceivedAt),
                ),
              if (estimatedAt != null)
                KvRow(
                  'Tạm tính trên máy lúc',
                  AppDates.timeDay(estimatedAt.toLocal()),
                ),
              if (order.syncedAt != null)
                KvRow(
                  'Đồng bộ lúc',
                  AppDates.timeDay(order.syncedAt!.toLocal()),
                )
              else if (entry?.syncedAt != null)
                KvRow(
                  'Đồng bộ lúc',
                  AppDates.timeDay(entry!.syncedAt!.toLocal()),
                ),
            ],
          ),
        ),
        if (order.timeline.isNotEmpty) ...[
          const SectionTitle('Tiến trình'),
          AppCard(
            child: TimelineList(retailerOrderTimeline(order.timeline)),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        if (entry != null)
          OfflineDraftActions(
            entry: entry!,
            onDeleted: () => context.pop(),
          ),
        ShortageOrderActions(order: order),
        SalesOrderCancelButton(order: order),
      ],
    );
  }
}
