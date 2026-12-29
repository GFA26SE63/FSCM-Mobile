import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/delivery_plan.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/data/repositories/retailer_orders_controller.dart';
import 'package:fscm_mobile/data/repositories/home_summary_repository.dart';
import 'package:fscm_mobile/data/remote/delivery_plans_api.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/widgets/status_chip.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/delivery_billing_view.dart';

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
  int? _acknowledgedVersion;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final value = ref.watch(deliveryPlanProvider(order.id));
    // Backend decides who may cancel (ApiPermissionCatalog Orders.Cancel).
    final canCancel =
        ref.watch(currentUserProvider)?.hasPermission('api:Orders.Cancel') ==
            true;
    // Only the retailer confirms the plan; Sales reads the same page.
    final who = widget.retailer ? 'bạn' : 'điểm bán';
    final labels = {
      'Queued': 'Chờ giờ chốt tiếp theo',
      'Withdrawn': 'SO đã rút',
      'Cancelled': 'SO đã hủy',
      'AwaitingPlanning': 'Chờ lập lịch giao',
      'AwaitingApproval': 'Chờ Admin/Operator duyệt lịch',
      'Approved': 'Lịch giao chờ $who xác nhận',
      'Confirmed': 'Đã xác nhận lịch giao',
      'Completed': 'Kế hoạch giao đã đóng'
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
                  if (plan.billing case final billing?)
                    DeliveryBillingSummary(billing: billing, waves: plan.waves)
                  else
                    InfoBanner(
                        text:
                            'Lịch sản xuất là dự kiến. Khi có lô thực tế, $who sẽ xác nhận giá HSD và thanh toán trọn khoản phải thu của từng DO.'),
                  if (plan.status == 'Queued')
                    InfoBanner(
                        text:
                            'Đơn đang chờ giờ chốt ${plan.cutoffAt == null ? 'tiếp theo' : AppDates.timeDay(plan.cutoffAt)} (giờ Việt Nam). Chưa phân bổ tồn kho hoặc cam kết lịch giao.'),
                  if (plan.impactReason.isNotEmpty)
                    InfoBanner(
                        title: 'Kế hoạch nguồn hàng thay đổi',
                        text:
                            '${plan.impactReason}. ${plan.status == 'AwaitingApproval' ? plan.customerConfirmationValid ? 'Chỉ cần duyệt nội bộ; xác nhận của $who vẫn còn hiệu lực.' : 'Chờ nhân viên duyệt trước khi gửi $who xác nhận.' : plan.requiresReconfirmation ? 'Lịch giao cần $who xác nhận lại sau khi được duyệt.' : 'Vui lòng kiểm tra lịch giao hiện tại.'} Các DO và giá đã chốt được giữ nguyên.'),
                  if (plan.terms.isNotEmpty)
                    InfoBanner(
                        title: 'Điều kiện giao hàng',
                        text:
                            'Hạn nhận / xử lý phần thiếu: ${asStr(plan.terms['latestArrivalDate']).isEmpty ? 'Chưa đặt' : AppDates.dateText(plan.terms['latestArrivalDate'])}. '
                            'MOQ ${asInt(plan.terms['minimumDeliveryCartons'])} thùng/đợt; tối đa ${asInt(plan.terms['maximumDeliveries'])} đợt. '
                            '${plan.terms['bookingRequired'] == true ? 'Bắt buộc booking.' : 'Không bắt buộc booking.'} '
                            '${plan.terms['customerPickup'] == true ? 'Tự lấy tại kho; đổi kho cần xác nhận lại.' : 'Giao đến retailer.'} '
                            '${plan.terms['expiryAction'] == 'AutoCancel' ? 'Quá hạn: hủy phần chưa lập DO theo thỏa thuận.' : 'Quá hạn: nhả giữ hàng, điều phối xử lý.'}'),
                  if (plan.cancelledQuantity > 0)
                    Text('Đã hủy ${plan.cancelledQuantity} thùng.'),
                  if (plan.proposedCancelledQuantity > 0)
                    InfoBanner(
                        title: 'Đề xuất hủy (chưa hủy)',
                        text: plan.demandLines
                            .where((l) =>
                                asInt(l['proposedCancelledQuantity']) > 0)
                            .map((l) =>
                                '${asStr(l['sku'])}: ${asInt(l['proposedCancelledQuantity'])} thùng')
                            .join(' · ')),
                  if (widget.retailer &&
                      plan.canConfirm &&
                      plan.requiresAcknowledgement)
                    CheckboxListTile(
                        value: _acknowledgedVersion == plan.version,
                        onChanged: _busy
                            ? null
                            : (value) => setState(() => _acknowledgedVersion =
                                value == true ? plan.version : null),
                        title: Text(plan.billing == null
                            ? 'Tôi đã xem lịch, điều kiện giao và phần đề xuất hủy.'
                            : 'Tôi đã xem giá trần từng SKU, quy tắc tính tiền theo thực nhận, lịch giao và các điều kiện áp dụng.')),
                  if (_error != null)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(_error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error))),
                  if (widget.retailer && plan.canConfirm)
                    Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: FilledButton(
                            onPressed: _busy ||
                                    (plan.requiresAcknowledgement &&
                                        _acknowledgedVersion != plan.version)
                                ? null
                                : () => _confirm(plan),
                            child: Text(_busy
                                ? 'Đang xác nhận…'
                                : plan.billing != null
                                    ? plan.requiresReconfirmation
                                        ? 'Xác nhận lại báo giá và lịch giao'
                                        : 'Xác nhận báo giá và lịch giao'
                                    : plan.requiresReconfirmation
                                        ? 'Xác nhận lại lịch giao'
                                        : 'Đồng ý lịch giao dự kiến'))),
                  if (widget.retailer && canCancel && plan.canWithdraw)
                    OutlinedButton(
                        onPressed: _busy ? null : _withdraw,
                        child: const Text('Hủy yêu cầu')),
                  for (final wave in plan.waves)
                    _waveCard(wave, plan.billing != null),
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

  Widget _waveCard(DeliveryWaveInfo wave, bool billing) {
    final opens = wave.documentCode.isNotEmpty;
    final status = OrderStatus.values
        .where((s) => s.code == wave.executionStatus)
        .firstOrNull;
    final note = wave.executionStatus == 'AwaitingStaffReview'
        ? null
        : !opens
            ? (billing ? 'Chưa lập DO' : 'Chưa chốt lô và giá')
            : status == null
                ? 'Mở DO để xem chi tiết đợt giao'
                : null;
    final chip = wave.executionStatus == 'AwaitingStaffReview'
        ? 'Chờ duyệt lô và giá'
        : opens
            ? status?.deliveryLabel
            : null;
    return Semantics(
        button: opens,
        child: AppCard(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(12),
            onTap: opens
                ? () => context.push(widget.retailer
                    ? AppRoutes.rtOrderDetail(wave.documentCode)
                    : AppRoutes.salesOrderDetail(wave.documentCode))
                : null,
            child: Row(children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Row(children: [
                      Expanded(
                          child: Text(
                              'Đợt ${wave.sequence} · ${wave.deliveryDate == null ? 'Chờ xác định lịch' : AppDates.date(wave.deliveryDate)}',
                              style: AppText.strong)),
                      if (chip != null) ...[
                        const SizedBox(width: 8),
                        StatusChip(
                            label: chip,
                            tone: status?.retailerTone ?? StatusTone.warning),
                      ],
                    ]),
                    const SizedBox(height: 4),
                    if (opens) Text(wave.documentCode, style: AppText.muted),
                    Text(
                        wave.warehouseCode.isEmpty
                            ? 'Chưa có kho nguồn'
                            : wave.warehouseCode,
                        style: AppText.muted),
                    for (final line in wave.lines)
                      Text(
                          '${asStr(line['sku'])}: ${asInt(line['quantity'])} thùng · ${line['sourceKind'] == 'Production' ? 'Kế hoạch sản xuất' : line['sourceKind'] == 'Inventory' ? 'Tồn kho' : 'Chờ nguồn'}'),
                    if (wave.executionOrderId.isEmpty &&
                        wave.lines
                            .any((line) => line['sourceKind'] == 'Production'))
                      const Text(
                          'Chờ sản xuất nhập kho và đối soát thành tồn kho thực tế trước khi chuẩn bị DO.'),
                    if (wave.booking['status'] == 'Confirmed')
                      Text(
                          'Booking: ${asStr(wave.booking['reference'])} · ${AppDates.timeDay(asDate(wave.booking['slotStart']))} – ${AppDates.timeDay(asDate(wave.booking['slotEnd']))} (giờ Việt Nam)'),
                    if (note != null) Text(note, style: AppText.muted),
                  ])),
              if (opens) ...[
                const SizedBox(width: 8),
                const Icon(AppIcons.next, color: AppColors.textMuted),
              ],
            ])));
  }

  Future<void> _withdraw() async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Hủy yêu cầu?'),
              content: const Text(
                  'Hủy các đợt giao chưa thực hiện. Chỉ có thể hủy trước khi có DO đang thực hiện.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Quay lại')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Hủy yêu cầu'))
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
      ref.invalidate(retailerTodoProvider);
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
      await confirmDeliveryPlan(ref, widget.order.id, plan.version,
          termsAcknowledgement: plan.termsAcknowledgement.isEmpty
              ? null
              : plan.termsAcknowledgement);
      if (mounted && plan.billing != null) {
        ref.invalidate(ordersProvider);
        ref.invalidate(retailerOrdersProvider);
        ref.invalidate(retailerTodoProvider);
      }
    } catch (error) {
      if (mounted) setState(() => _error = ApiException.describe(error));
      ref.invalidate(deliveryPlanProvider(widget.order.id));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
