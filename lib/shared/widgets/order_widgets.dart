import 'package:flutter/material.dart';

import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/models/price_quote.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/batch_price_breakdown.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/widgets/status_chip.dart';

/// Chip for an order: sync state while the order is only on the device,
/// otherwise the order status.
class OrderStatusChip extends StatelessWidget {
  const OrderStatusChip(this.order,
      {super.key, this.showProgressStage = false});

  final Order order;

  /// Show the same stage label and color as the order progress presentation.
  final bool showProgressStage;

  @override
  Widget build(BuildContext context) {
    final sync = order.syncStatus;

    if (sync == SyncStatus.rejected) {
      return const StatusChip(
        label: 'Gửi đơn bị từ chối',
        tone: StatusTone.danger,
      );
    }

    if (sync != null && sync != SyncStatus.synced) {
      return StatusChip(
        label: sync.label,
        tone: sync.tone,
      );
    }

    if (order.isDemandOrder && order.fulfillmentLabel != null) {
      return StatusChip(
          label: order.fulfillmentLabel!,
          tone: switch (order.fulfillmentStatus) {
            'Delivered' || 'Completed' => StatusTone.success,
            'ShortClosed' || 'PartiallyDelivered' => StatusTone.warning,
            'Cancelled' => StatusTone.neutral,
            'Delivering' => StatusTone.purple,
            _ => StatusTone.info,
          });
    }
    if (order.isDeliveryOrder && order.awaitingStaffReview) {
      return const StatusChip(
          label: 'Chờ duyệt lô và giá', tone: StatusTone.info);
    }
    if (order.isDeliveryOrder) {
      return StatusChip(
          label: order.status.deliveryLabel, tone: order.status.tone);
    }
    return StatusChip(
      label:
          showProgressStage ? order.status.retailerLabel : order.status.label,
      tone: showProgressStage ? order.status.retailerTone : order.status.tone,
    );
  }
}

/// Lines of an order with product names, prices, discounts and (optional)
/// the batches/labels allocated by the FEFO engine.
class OrderLinesCard extends StatelessWidget {
  const OrderLinesCard(this.order,
      {super.key, this.showBatches = false, this.showBatchSource = true});

  final Order order;
  final bool showBatches;
  final bool showBatchSource;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (var i = 0; i < order.lines.length; i++) ...<Widget>[
            if (i > 0) const Divider(height: 20),
            _line(order.lines[i]),
          ],
        ],
      ),
    );
  }

  Widget _line(OrderLine line) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${line.sku} · ${line.name}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          '${line.qty} thùng × ${Money.format(line.unitPrice)}'
          ' = ${Money.format(line.base)}',
          style: const TextStyle(color: AppColors.textMuted),
        ),
        if (line.discount > 0) ...[
          const SizedBox(height: 6),
          // Total savings = persisted line discount (promotion + HSD), shown
          // as money so it is not mistaken for the promotion's own rate.
          StatusChip(
            label: 'Tiết kiệm ${Money.format(line.discount)}',
            tone: StatusTone.success,
          ),
          if (line.promoName.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      line.promoName,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  // Promotion-specific rate (ordinaryPromotion.discountPercent).
                  if ((line.promoPct ?? 0) > 0)
                    Text(
                      ' · KM ${_pct(line.promoPct!)}%',
                      style: const TextStyle(
                        color: AppColors.success,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
        ],
        if (showBatches)
          BatchPriceBreakdown(
              batches: line.batches, showSource: showBatchSource),
      ],
    );
  }

  static String _pct(double v) =>
      (v == v.roundToDouble() ? v.round().toString() : v.toString())
          .replaceAll('.', ',');
}

/// "Khuyến mãi áp dụng" summary: one row per promotion.
class AppliedPromoCard extends StatelessWidget {
  const AppliedPromoCard(this.promos,
      {super.key, this.emptyText = 'Không có khuyến mãi.'});

  final List<AppliedPromo> promos;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: promos.isEmpty
          ? Text(emptyText, style: const TextStyle(color: AppColors.textMuted))
          : Column(
              children: <Widget>[
                for (final p in promos)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                p.name.isEmpty ? 'Khuyến mãi' : p.name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                              if (p.typeLabel.isNotEmpty)
                                Text(
                                  p.typeLabel,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              Text(
                                p.detail,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          Money.minus(p.amount),
                          style: const TextStyle(
                            color: AppColors.success,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Tổng tiền hàng / Tổng giảm / Thành tiền.
class TotalsCard extends StatelessWidget {
  const TotalsCard({
    super.key,
    required this.total,
    required this.discount,
    this.finalLabel = 'Thành tiền',
  });

  final int total;
  final int discount;
  final String finalLabel;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        children: <Widget>[
          KvRow('Tổng tiền hàng', Money.format(total)),
          KvRow('Tổng giảm', Money.minus(discount),
              valueColor: AppColors.success),
          const Divider(height: 16),
          KvRow(finalLabel, Money.format(total - discount), bold: true),
        ],
      ),
    );
  }
}

/// Vehicle plate + driver snapshot of a dispatched order.
class DeliveryInfoCard extends StatelessWidget {
  const DeliveryInfoCard(this.order, {super.key});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final purple = AppColors.tone(StatusTone.purple);
    return AppCard(
      color: purple.background,
      child: Row(
        children: <Widget>[
          Icon(AppIcons.delivery, color: purple.foreground),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('Đang giao',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text('Xe ${order.vehiclePlate} · ${order.driverName}'),
                if (order.driverPhone.isNotEmpty)
                  Text('SĐT ${order.driverPhone}'),
                if (order.departedAt != null)
                  Text(
                    'Xuất phát ${AppDates.time(order.departedAt)}',
                    style: const TextStyle(color: AppColors.textMuted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
