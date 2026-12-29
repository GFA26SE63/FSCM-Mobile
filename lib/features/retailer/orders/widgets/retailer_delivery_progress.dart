import 'package:fscm_mobile/core/utils/numbers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/local/receipt_draft_store.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/data/repositories/loyalty_repository.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/widgets/status_chip.dart';

class RetailerDeliveryProgress extends ConsumerWidget {
  const RetailerDeliveryProgress({super.key, required this.order});
  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (![
      OrderStatus.convertedToPo,
      OrderStatus.picking,
      OrderStatus.issued,
      OrderStatus.delivering,
      OrderStatus.delivered,
      OrderStatus.completed
    ].contains(order.status)) {
      return InfoBanner(
          text: switch (order.status) {
        OrderStatus.allocating =>
          'Yêu cầu đặt hàng đã được tiếp nhận và đang chờ phân bổ.',
        OrderStatus.awaitingAllocationApproval =>
          'Yêu cầu đã có phương án phân bổ. Báo giá sẽ được gửi sau khi duyệt.',
        OrderStatus.paymentPending => order.isDeliveryOrder
            ? 'Đã xác nhận DO. Hoàn tất trả trước để kho bắt đầu soạn hàng.'
            : 'Báo giá đã được chấp nhận. Hoàn tất thanh toán để kho bắt đầu soạn hàng.',
        _ => 'Chưa có phần giao hàng cho trạng thái hiện tại.',
      });
    }
    final value = ref.watch(deliveryShipmentsProvider(order.id));
    final eligible = value.valueOrNull
                ?.any((part) => part.hasReceipt && part.receivedAt != null) ==
            true
        ? ref.watch(complaintTargetsProvider(order.id)).valueOrNull
        : null;
    return value.when(
      data: (shipments) => shipments.isEmpty
          ? const InfoBanner(
              text: 'Chưa có phần giao hàng được tạo. Tải lại để cập nhật.')
          : Column(children: [
              for (final shipment in shipments)
                AppCard(
                    child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        Text(shipment.displayCode, style: AppText.strong),
                        StatusChip(
                            label: shipment.statusLabel,
                            tone: shipment.exceptionReason.isNotEmpty
                                ? StatusTone.warning
                                : shipment.canReceive
                                    ? StatusTone.purple
                                    : StatusTone.info),
                      ],
                    ),
                    if (shipment.totalQuantity > 0) ...[
                      const SizedBox(height: AppSpacing.s10),
                      ClipRRect(
                        borderRadius: AppRadius.pillAll,
                        child: LinearProgressIndicator(
                          minHeight: 8,
                          backgroundColor: AppColors.primarySoft,
                          value: (shipment.receivedQuantity /
                                  shipment.totalQuantity)
                              .clamp(0, 1)
                              .toDouble(),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                    ],
                    KvRow(
                        'Kho',
                        shipment.warehouseName.isEmpty
                            ? shipment.warehouseCode
                            : shipment.warehouseName),
                    KvRow('Đã nhận / tổng',
                        '${formatQuantity(shipment.receivedQuantity)} / ${formatQuantity(shipment.totalQuantity)} thùng'),
                    if (shipment.returnStatus == 'Open')
                      const KvRow('Hàng về', 'Chờ kho kiểm đếm'),
                    if (shipment.effectiveLossStatus.isNotEmpty)
                      KvRow(
                          'Biên bản thất lạc',
                          shipment.effectiveLossStatus == 'Posted'
                              ? 'Đã xác nhận'
                              : 'Chờ xác nhận'),
                    if (shipment.returnStatus == 'Posted' &&
                        shipment.returnSourceKind != 'DeliveryLoss')
                      KvRow('Kho đã nhận lại',
                          '${formatQuantity(shipment.returnedQuantity)} thùng'),
                    if (shipment.onVehicleQuantity case final quantity?
                        when quantity > 0 && shipment.returnStatus.isEmpty)
                      KvRow('Còn trên xe', '${formatQuantity(quantity)} thùng'),
                    if (shipment.missingQuantity case final quantity?
                        when quantity > 0)
                      KvRow('Thất lạc', '${formatQuantity(quantity)} thùng'),
                    if (shipment.scheduledRetryAt case final planned?
                        when shipment.returnStatus.isEmpty)
                      KvRow(
                          'Hẹn giao lại', AppDates.timeDay(planned.toLocal())),
                    if (shipment.retryQuantity case final quantity?)
                      KvRow(
                          'Đang giao lại', '${formatQuantity(quantity)} thùng'),
                    if (shipment.plateNumber.isNotEmpty)
                      KvRow('Biển số xe', shipment.plateNumber),
                    if (shipment.driverName.isNotEmpty)
                      KvRow('Tài xế', shipment.driverName),
                    if (shipment.driverPhone.isNotEmpty)
                      KvRow('Liên hệ', shipment.driverPhone),
                    if (shipment.dispatchedAt != null)
                      KvRow('Bắt đầu giao',
                          AppDates.timeDay(shipment.dispatchedAt!.toLocal())),
                    if (shipment.receivedAt != null)
                      KvRow('Đã nhận lúc',
                          AppDates.timeDay(shipment.receivedAt!.toLocal())),
                    if (shipment.exceptionReason.isNotEmpty)
                      InfoBanner(
                          tone: StatusTone.warning,
                          text: shipment.exceptionReason),
                    if (eligible?.any(
                            (target) => target.shipmentId == shipment.id) ==
                        true)
                      FilledButton(
                        onPressed: () => context.push(AppRoutes.rtComplaintFor(
                          order.code,
                          shipmentId: shipment.id,
                        )),
                        child: const Text('Hỗ trợ cho phần giao này'),
                      ),
                    if (shipment.canReceive)
                      Builder(builder: (context) {
                        final drafted = ref
                                .watch(receiptDraftCountProvider(shipment))
                                .valueOrNull ??
                            0;
                        return Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.sm),
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                await context.push(AppRoutes.rtReceive(order.id,
                                    shipmentId: shipment.id));
                                ref.invalidate(receiptDraftCountProvider);
                              },
                              icon: const Icon(AppIcons.scan),
                              label: Text(drafted > 0
                                  ? 'Đang nhận: $drafted/${formatQuantity(shipment.quantityToReceive)} thùng · Tiếp tục quét'
                                  : 'Chọn phần giao và quét nhận hàng'),
                            ));
                      }),
                  ],
                )),
            ]),
      loading: () => const Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Center(child: CircularProgressIndicator())),
      error: (error, _) =>
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InfoBanner(
            tone: StatusTone.warning, text: ApiException.describe(error)),
        TextButton(
            onPressed: () =>
                ref.invalidate(deliveryShipmentsProvider(order.id)),
            child: const Text('Tải lại tiến độ giao hàng')),
      ]),
    );
  }
}
