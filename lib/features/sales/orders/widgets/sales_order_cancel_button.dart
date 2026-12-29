import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/core/auth/user_role.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/repositories/data_version.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';

class SalesOrderCancelButton extends ConsumerStatefulWidget {
  const SalesOrderCancelButton({super.key, required this.order});

  final Order order;

  @override
  ConsumerState<SalesOrderCancelButton> createState() =>
      _SalesOrderCancelButtonState();
}

class _SalesOrderCancelButtonState
    extends ConsumerState<SalesOrderCancelButton> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final user = ref.watch(currentUserProvider);
    final shortage = order.status == OrderStatus.outOfStock;
    final canCancel = user?.hasPermission('api:Orders.Cancel') == true &&
        order.id.isNotEmpty &&
        !order.isLocalQueued &&
        (order.status == OrderStatus.allocating ||
            // Backend lets a non-Sales owner withdraw until quote issuance.
            (order.status == OrderStatus.awaitingAllocationApproval &&
                user?.role != UserRole.sales) ||
            (shortage &&
                user?.role == UserRole.sales &&
                order.createdByUserId == user?.id));
    if (!canCancel) return const SizedBox.shrink();

    return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.danger,
            side: const BorderSide(color: AppColors.dangerBorder, width: 1.5),
          ),
          onPressed: _busy ? null : _cancel,
          icon: const Icon(AppIcons.cancel),
          label: Text(_busy ? 'Đang hủy...' : 'Hủy đơn'),
        ));
  }

  Future<void> _cancel() async {
    if (_busy) return;
    setState(() => _busy = true);
    final order = widget.order;
    final owner = ref.read(currentUserProvider)?.id;
    final repository = ref.read(orderRepositoryProvider);
    try {
      final confirmed = await confirmDialog(
        context,
        title: 'Hủy đơn ${order.code}?',
        message: order.status == OrderStatus.outOfStock
            ? 'Đơn không đủ hàng để phân bổ. Hủy toàn bộ đơn này? '
                'Bạn có thể tạo đơn mới với số lượng phù hợp; '
                'lịch sử đơn cũ vẫn được giữ.'
            : 'Bạn muốn gửi yêu cầu hủy đơn hàng này?',
        confirmLabel: 'Hủy đơn',
        cancelLabel: 'Không',
        danger: true,
      );
      if (!mounted ||
          !confirmed ||
          ref.read(currentUserProvider)?.id != owner) {
        return;
      }

      await repository.cancel(order.id, order.version);
      if (!mounted || ref.read(currentUserProvider)?.id != owner) return;
      ref.read(dataVersionProvider.notifier).state++;
      ref.invalidate(orderDetailProvider(order.code));
      ref.invalidate(orderDetailProvider(order.id));
    } on ApiException catch (error) {
      if (mounted && ref.read(currentUserProvider)?.id == owner) {
        // A timeout does not prove cancellation. Keep the current order and
        // refresh its server state; the backend safely accepts cancellation replay.
        ref.invalidate(orderDetailProvider(order.code));
        ref.invalidate(orderDetailProvider(order.id));
        showAppSnack(
            context,
            error.isNetwork
                ? 'Chưa xác nhận được kết quả hủy. Tải lại khi có mạng để kiểm tra.'
                : error.message,
            error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
