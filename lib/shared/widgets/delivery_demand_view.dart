import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/data/models/delivery_plan.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/data/repositories/retailer_orders_controller.dart';
import 'package:fscm_mobile/data/remote/delivery_plans_api.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';

class DeliveryDemandView extends ConsumerStatefulWidget {
  const DeliveryDemandView(
      {super.key, required this.order, this.retailer = true});
  final Order order;
  final bool retailer;
  @override
  ConsumerState<DeliveryDemandView> createState() => _DeliveryDemandViewState();
}

class _DeliveryDemandViewState extends ConsumerState<DeliveryDemandView> {
  bool _busy = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final value = ref.watch(deliveryPlanProvider(order.id));
    const labels = {
      'Queued': 'Chờ giờ chốt tiếp theo',
      'Withdrawn': 'SO đã rút',
      'Cancelled': 'SO đã hủy',
      'AwaitingPlanning': 'Chờ lập lịch giao',
      'AwaitingApproval': 'Chờ Admin/Operator duyệt lịch',
      'Approved': 'Lịch giao chờ bạn xác nhận',
      'Confirmed': 'Đã xác nhận lịch giao',
      'Completed': 'SO đã hoàn tất'
    };
    return AsyncBody<DeliveryPlanInfo>(
        value: value,
        onRetry: () => ref.invalidate(deliveryPlanProvider(order.id)),
        builder: (plan) => RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(deliveryPlanProvider(order.id));
              await ref.read(deliveryPlanProvider(order.id).future);
            },
            child: ListView(
                padding: const EdgeInsets.all(16),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  Text(order.code,
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(labels[plan.status] ?? plan.status),
                  Text(
                      'Đặt ${plan.orderedQuantity} thùng · Đã nhận ${plan.receivedQuantity} · Còn ${plan.remainingQuantity}'),
                  const SizedBox(height: 12),
                  const InfoBanner(
                      text:
                          'Lịch sản xuất là dự kiến. Khi có lô thực tế, bạn sẽ xác nhận giá HSD và thanh toán trọn khoản phải thu của từng DO.'),
                  if (plan.status == 'Queued')
                    InfoBanner(
                        text:
                            'Đơn đang chờ giờ chốt ${plan.cutoffAt == null ? 'tiếp theo' : AppDates.timeDay(plan.cutoffAt)} (giờ Việt Nam). Chưa phân bổ tồn kho hoặc cam kết lịch giao.'),
                  if (plan.impactReason.isNotEmpty)
                    InfoBanner(
                        title: 'Kế hoạch nguồn hàng thay đổi',
                        text:
                            '${plan.impactReason}. ${plan.status == 'AwaitingApproval' ? 'Chờ nhân viên duyệt lại trước khi gửi bạn xác nhận lại.' : plan.requiresReconfirmation ? 'Bạn cần xác nhận lại lịch giao sau khi được duyệt.' : 'Vui lòng kiểm tra lịch giao hiện tại.'} Các DO và giá đã chốt được giữ nguyên.'),
                  if (_error != null)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(_error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error))),
                  if (widget.retailer && plan.status == 'Approved')
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: FilledButton(
                            onPressed: _busy ? null : () => _confirm(plan),
                            child: Text(_busy
                                ? 'Đang xác nhận…'
                                : plan.requiresReconfirmation
                                    ? 'Xác nhận lại lịch giao'
                                    : 'Đồng ý lịch giao dự kiến'))),
                  if (widget.retailer && plan.canWithdraw)
                    OutlinedButton(
                        onPressed: _busy ? null : _withdraw,
                        child: const Text('Rút SO tổng')),
                  for (final wave in plan.waves)
                    Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: AppCard(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(
                                  'Đợt ${wave.sequence} · ${wave.deliveryDate == null ? 'Chờ xác định lịch' : AppDates.date(wave.deliveryDate)}',
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              Text(wave.warehouseCode.isEmpty
                                  ? 'Chưa có kho nguồn'
                                  : wave.warehouseCode),
                              for (final line in wave.lines)
                                Text(
                                    '${asStr(line['sku'])}: ${asInt(line['quantity'])} thùng · ${line['sourceKind'] == 'Production' ? 'Kế hoạch sản xuất' : line['sourceKind'] == 'Inventory' ? 'Tồn kho' : 'Chờ nguồn'}'),
                              if (wave.executionOrderId.isEmpty &&
                                  wave.lines.any((line) =>
                                      line['sourceKind'] == 'Production'))
                                const Text(
                                    'Chờ sản xuất nhập kho và đối soát thành tồn kho thực tế trước khi chuẩn bị DO.'),
                              if (wave.officialAmount != null)
                                Text(
                                    'Giá trị DO: ${Money.format(wave.officialAmount!)}'),
                              Text(wave.executionStatus == 'AwaitingStaffReview'
                                  ? 'Chờ Admin/Operator duyệt lô và giá'
                                  : wave.documentCode.isEmpty
                                      ? 'Chưa chốt lô và giá'
                                      : wave.paymentStatus == 'Paid'
                                          ? 'Đã thanh toán đủ DO'
                                          : 'Mở DO để xem báo giá, thanh toán và giao hàng'),
                              if (wave.documentCode.isNotEmpty)
                                OutlinedButton(
                                    onPressed: () => context.push(
                                        widget.retailer
                                            ? AppRoutes.rtOrderDetail(
                                                wave.documentCode)
                                            : AppRoutes.salesOrderDetail(
                                                wave.documentCode)),
                                    child: Text('Mở ${wave.documentCode}')),
                            ]))),
                  if (plan.waves.isEmpty)
                    Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(['Withdrawn', 'Cancelled']
                                .contains(plan.status)
                            ? 'SO đã rút; các đợt chưa thực hiện đã hủy.'
                            : plan.status == 'Queued'
                                ? 'Phương án giao được lập khi đến giờ chốt.'
                                : 'Phương án giao sẽ hiển thị sau khi được duyệt.')),
                ])));
  }

  Future<void> _withdraw() async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Rút SO tổng?'),
              content: const Text(
                  'Hủy các đợt giao chưa thực hiện. Chỉ có thể rút SO trước khi có DO đang thực hiện.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Quay lại')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Rút SO tổng'))
              ],
            ));
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final current =
          Order.fromJson(asMap(await api.get('/orders/${widget.order.id}')));
      await api.post('/orders/${widget.order.id}/cancel', body: {
        'expectedVersion': current.version,
        'reason': 'Retailer rút SO tổng trước khi có DO đang thực hiện.',
      });
      ref.invalidate(orderDetailProvider(widget.order.code));
      ref.invalidate(ordersProvider);
      ref.invalidate(retailerOrdersProvider);
    } catch (error) {
      if (mounted) setState(() => _error = ApiException.describe(error));
    } finally {
      ref.invalidate(deliveryPlanProvider(widget.order.id));
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm(DeliveryPlanInfo plan) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await confirmDeliveryPlan(ref, widget.order.id, plan.version);
    } catch (error) {
      if (mounted) setState(() => _error = ApiException.describe(error));
      ref.invalidate(deliveryPlanProvider(widget.order.id));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
