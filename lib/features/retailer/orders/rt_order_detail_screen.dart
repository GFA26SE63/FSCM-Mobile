import 'package:flutter/material.dart';
import 'package:fscm_mobile/core/utils/status_labels.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/timeline_entry.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/remote/quotes_api.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/data/repositories/loyalty_repository.dart';
import 'package:fscm_mobile/data/repositories/retailer_order_repository.dart';
import 'package:fscm_mobile/data/repositories/retailer_orders_controller.dart';
import 'package:fscm_mobile/features/retailer/orders/widgets/retailer_delivery_progress.dart';
import 'package:fscm_mobile/features/retailer/orders/widgets/backorder_stop_offers.dart';
import 'package:fscm_mobile/features/retailer/orders/widgets/picking_lot_offers.dart';
import 'package:fscm_mobile/features/retailer/orders/widgets/retailer_prepaid_payment.dart';
import 'package:fscm_mobile/features/retailer/orders/widgets/retailer_quote_panel.dart';
import 'package:fscm_mobile/features/sales/orders/widgets/sales_order_cancel_button.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/allocation_retry_button.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/widgets/order_widgets.dart';
import 'package:fscm_mobile/shared/widgets/delivery_demand_view.dart';
import 'package:fscm_mobile/shared/widgets/delivery_billing_view.dart';
import 'package:fscm_mobile/data/remote/delivery_plans_api.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';
import 'package:fscm_mobile/shared/widgets/timeline_list.dart';

class RtOrderDetailScreen extends ConsumerWidget {
  const RtOrderDetailScreen({super.key, required this.code});
  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(orderDetailProvider(code));
    Future<void> refresh() async {
      final orderId = value.valueOrNull?.id;
      if (orderId != null && orderId.isNotEmpty) {
        ref.invalidate(deliveryPlanProvider(orderId));
        ref.invalidate(deliveryBillingProvider(orderId));
        ref.invalidate(orderQuotesProvider(orderId));
        ref.invalidate(pickingLotOffersProvider(orderId));
        ref.invalidate(backorderStopOffersProvider(orderId));
        ref.invalidate(deliveryShipmentsProvider(orderId));
        ref.invalidate(complaintTargetsProvider(orderId));
      }
      final retailerId = value.valueOrNull?.retailerId;
      if (retailerId != null && retailerId.isNotEmpty) {
        ref.invalidate(retailerCreditProvider(retailerId));
      }
      ref.invalidate(ordersProvider);
      ref.invalidate(retailerOrdersProvider);
      ref.invalidate(orderDetailProvider(code));
      await ref.read(orderDetailProvider(code).future);
    }

    return AppScaffold(
      appBar: AppHeader(
        leading: BackButton(
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.rtOrders);
            }
          },
        ),
        title: Text(value.valueOrNull?.code ?? 'Chi tiết đơn hàng'),
        actions: [
          IconButton(
            tooltip: 'Tải lại đơn hàng',
            onPressed: () {
              refresh().catchError((Object _) {});
            },
            icon: const Icon(AppIcons.refresh),
          )
        ],
      ),
      body: AsyncBody<Order>(
        value: value,
        onRetry: () => ref.invalidate(orderDetailProvider(code)),
        builder: (order) => order.isDemandOrder
            ? DeliveryDemandView(order: order)
            : RefreshIndicator(
                onRefresh: () async {
                  try {
                    await refresh();
                  } catch (_) {/* Rendered by AsyncBody. */}
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: [
                    // Header card (prototype: code + status chip, store, order time).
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
                                child: Text(order.code,
                                    style: AppText.display
                                        .copyWith(color: AppColors.text)),
                              ),
                              OrderStatusChip(order, showProgressStage: true),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text('${order.retailerName} · ${order.retailerCode}',
                              style: AppText.muted),
                          Text(
                              'Đặt lúc ${AppDates.timeDay(order.serverReceivedAt ?? order.createdAt)} (giờ VN)',
                              style: AppText.mutedSmall),
                        ],
                      ),
                    ),
                    if (order.isDeliveryOrder)
                      DeliveryOrderBilling(
                          orderId: order.id, waveId: order.deliveryWaveId),
                    if (order.status.isRejectedOrCancelled)
                      InfoBanner(
                          tone: StatusTone.danger,
                          icon: AppIcons.blocked,
                          title: order.isDeliveryOrder
                              ? order.status.deliveryLabel
                              : order.status.retailerLabel,
                          text: order.rejectReason.isEmpty
                              ? 'Đơn đã kết thúc với trạng thái trên.'
                              : order.rejectReason),
                    if (order.isDeliveryOrder && order.awaitingStaffReview)
                      const InfoBanner(
                          text:
                              'Đang chờ duyệt lô và giá trước khi xác nhận DO.')
                    else if (order.status == OrderStatus.quoted ||
                        (!order.isDeliveryOrder &&
                            order.code.startsWith('SO-')))
                      RetailerQuotePanel(key: ValueKey(order.id), order: order),
                    AllocationRetryButton(order: order),
                    SalesOrderCancelButton(order: order),
                    PickingLotOffers(orderId: order.id),
                    BackorderStopOffers(
                      orderId: order.id,
                      onDecision: () => refresh().catchError((Object _) {}),
                    ),
                    if (order.canPayOnline)
                      RetailerPrepaidPayment(
                          key: ValueKey(order.id), order: order),
                    if (order.hasDelivery) DeliveryInfoCard(order),
                    if (order.pointsEarned > 0 &&
                        (order.status == OrderStatus.delivered ||
                            order.status == OrderStatus.completed))
                      InfoBanner(
                          tone: StatusTone.success,
                          icon: AppIcons.loyalty,
                          title:
                              '+${order.pointsEarned} điểm ${order.pointsPending ? 'đang chờ cộng' : 'đã cộng'}',
                          text: order.pointsPending
                              ? 'Điểm được cộng khi thanh toán đủ.'
                              : 'Điểm đã vào tài khoản của bạn.'),
                    const SectionTitle('Sản phẩm'),
                    OrderLinesCard(order,
                        showBatchSource: false,
                        showBatches: !order.status.isRejectedOrCancelled),
                    const SectionTitle('Khuyến mãi áp dụng'),
                    AppliedPromoCard(order.appliedPromos,
                        emptyText: 'Không có khuyến mãi.'),
                    const SizedBox(height: AppSpacing.s10),
                    if (order.finalPricePendingAllocation)
                      const InfoBanner(
                          text:
                              'Giá đang là dự kiến; giá chính thức được chốt theo kết quả phân bổ.'),
                    TotalsCard(
                        total: order.total,
                        discount: order.discount,
                        finalLabel: order.isDeliveryOrder
                            ? 'Giá trị DO trước đối soát'
                            : 'Thành tiền'),
                    SectionTitle(order.isDeliveryOrder
                        ? 'Thanh toán khi xác nhận DO'
                        : 'Thanh toán'),
                    AppCard(
                        child: Column(children: [
                      KvRow('Hình thức',
                          order.payment.labelWithTerm(order.creditTerm)),
                      if (order.payment == PaymentMethod.credit &&
                          order.dueDate != null)
                        KvRow('Hạn thanh toán', AppDates.date(order.dueDate)),
                      KvRow(
                          'Trạng thái',
                          order.payment == PaymentMethod.unselected
                              ? order.isDeliveryOrder
                                  ? 'Chọn khi xác nhận DO'
                                  : 'Chọn khi chấp nhận báo giá'
                              : order.isDeliveryOrder &&
                                      order.payment == PaymentMethod.credit
                                  ? 'Theo hóa đơn thực nhận'
                                  : order.paid
                                      ? 'Đã thanh toán${order.paidAt == null ? '' : ' ${AppDates.timeDay(order.paidAt!.toLocal())}'}'
                                      : 'Chưa thanh toán'),
                    ])),
                    const SectionTitle('Tiến độ phân bổ / giao hàng'),
                    if (order.allocationState.isNotEmpty)
                      AppCard(
                          child: Column(children: [
                        KvRow('Phân bổ',
                            allocationStateLabel(order.allocationState)),
                        // The run result is null until an allocation run exists.
                        KvRow('Kết quả',
                            allocationResultLabel(order.allocationResult)),
                      ])),
                    RetailerDeliveryProgress(order: order),
                    const SectionTitle('Tiến trình'),
                    if (order.timeline.isEmpty)
                      const InfoBanner(
                          text: 'Chưa có sự kiện tiến trình được trả về.')
                    else
                      AppCard(
                          child: TimelineList(
                              retailerOrderTimeline(order.timeline))),
                    if (order.status.mayHavePartInDelivery)
                      Builder(builder: (context) {
                        final parts = ref
                            .watch(complaintTargetsProvider(order.id))
                            .valueOrNull
                            ?.map((target) => target.shipmentId)
                            .toSet();
                        if (parts == null || parts.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        return OutlinedButton.icon(
                          onPressed: () => context.push(
                              AppRoutes.rtComplaintFor(order.code,
                                  shipmentId:
                                      parts.length == 1 ? parts.single : null)),
                          icon: const Icon(AppIcons.complaint),
                          label: const Text('Tạo yêu cầu theo đơn'),
                        );
                      }),
                  ],
                ),
              ),
      ),
    );
  }
}
