import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/network/network_monitor.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/models/offline_order.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/repositories/catalog_repository.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/features/sales/orders/draft_edit_screen.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';

class ShortageOrderActions extends ConsumerStatefulWidget {
  const ShortageOrderActions({super.key, required this.order});
  final Order order;
  @override
  ConsumerState<ShortageOrderActions> createState() =>
      _ShortageOrderActionsState();
}

class _ShortageOrderActionsState extends ConsumerState<ShortageOrderActions> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (widget.order.status != OrderStatus.outOfStock ||
        widget.order.isLocalQueued ||
        user?.id != widget.order.createdByUserId ||
        !canManageOrderDrafts(user) ||
        user?.hasPermission('api:Orders.ReviseShortage') != true) {
      return const SizedBox.shrink();
    }
    return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: OutlinedButton.icon(
          onPressed:
              _busy || !ref.watch(networkMonitorProvider).online ? null : _edit,
          icon: const Icon(AppIcons.edit),
          label: Text(
              _busy ? 'Đang kiểm tra đơn...' : 'Điều chỉnh giỏ đơn thiếu hàng'),
        ));
  }

  Future<void> _edit() async {
    final owner = ref.read(currentUserProvider)?.id;
    setState(() => _busy = true);
    try {
      final order =
          await ref.read(orderRepositoryProvider).getOrder(widget.order.id);
      final catalog = await ref.read(catalogProvider.future);
      if (!mounted || ref.read(currentUserProvider)?.id != owner) return;
      if (order.status != OrderStatus.outOfStock ||
          order.createdByUserId != owner) {
        throw const ApiException(
            kind: ApiErrorKind.conflict,
            message: 'Trạng thái đơn đã thay đổi. Hãy tải lại.');
      }
      final now = DateTime.now();
      final lines = order.lines
          .map((line) => CartLine(
                productId: catalog.product(line.sku)?.id ?? '',
                sku: line.sku,
                qty: line.qty,
              ))
          .toList();
      final payload = OfflineOrderPayload(
        clientRequestId: const Uuid().v4(),
        offlineCode: order.code,
        retailerId: order.retailerId,
        retailerCode: order.retailerCode,
        retailerName: order.retailerName,
        createdAt: now,
        lines: lines,
        localTotal: order.total,
        localDiscount: order.discount,
        revisionOrderId: order.id,
        revisionExpectedVersion: order.version,
      );
      final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => DraftEditScreen(
              entry: OfflineOrder(
                  clientRequestId: payload.clientRequestId,
                  payload: payload,
                  status: SyncStatus.pending,
                  createdAt: now),
              serverOrder: order)));
      if (saved == true &&
          mounted &&
          ref.read(currentUserProvider)?.id == owner) {
        showAppSnack(context,
            'Bản điều chỉnh lưu trong mục Bản nháp. Mở và bấm Gửi khi đã kiểm tra.');
      }
    } catch (error) {
      if (mounted) {
        showAppSnack(context, ApiException.describe(error), error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
