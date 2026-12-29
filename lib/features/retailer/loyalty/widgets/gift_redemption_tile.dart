import 'package:flutter/material.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/data/models/loyalty.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/status_chip.dart';

class GiftRedemptionTile extends StatelessWidget {
  const GiftRedemptionTile(
      {super.key,
      required this.request,
      this.highlight = false,
      this.onConfirmReceipt,
      this.busy = false});
  final GiftRedemption request;
  final bool highlight;
  final VoidCallback? onConfirmReceipt;
  final bool busy;

  void _showDetails(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Chi tiết yêu cầu đổi quà'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(request.giftName, style: AppText.strong),
              Text('Mã quà: ${request.giftCode}'),
              const SizedBox(height: AppSpacing.sm),
              StatusChip(
                  label: request.status.label, tone: request.status.tone),
              Text('Ngày yêu cầu: ${AppDates.timeDay(request.requestedAt)}'),
              Text(request.quantity == null
                  ? 'Chưa có dữ liệu số lượng'
                  : 'Số lượng: ${request.quantity} quà${request.quantityIsEstimated ? ' (ước tính từ dữ liệu cũ)' : ''}'),
              Text('Tổng điểm: ${request.points} điểm'),
              if (request.status == GiftRequestStatus.delivered) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(onConfirmReceipt == null
                    ? 'Tài khoản hiện chưa có quyền xác nhận nhận quà. Vui lòng liên hệ quản trị viên.'
                    : 'Chỉ xác nhận khi bạn đã nhận đủ quà thực tế.'),
              ],
            ],
          ),
        ),
        actions: stackActions([
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Đóng')),
          if (request.status == GiftRequestStatus.delivered)
            FilledButton(
              onPressed: busy || onConfirmReceipt == null
                  ? null
                  : () {
                      Navigator.of(dialogContext).pop();
                      onConfirmReceipt!();
                    },
              child: const Text('Xác nhận đã nhận quà'),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AppCard(
      onTap: () => _showDetails(context),
      color: highlight ? AppColors.primarySoft : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(request.giftName, style: AppText.strong),
              StatusChip(
                  label: request.status.label, tone: request.status.tone),
              const Icon(AppIcons.next),
            ]),
        const SizedBox(height: AppSpacing.s6),
        Text(AppDates.timeDay(request.requestedAt)),
        Text(request.quantity == null
            ? 'Chưa có dữ liệu số lượng'
            : '${request.quantity} quà${request.quantityIsEstimated ? ' (ước tính từ dữ liệu cũ)' : ''}'),
        Text('Tổng ${request.points} điểm'),
        if (request.status == GiftRequestStatus.delivered) ...[
          const SizedBox(height: AppSpacing.sm),
          FilledButton.icon(
              onPressed: busy ? null : onConfirmReceipt,
              icon: const Icon(AppIcons.success),
              label: const Text('Xác nhận đã nhận quà')),
          if (onConfirmReceipt == null)
            const Text(
                'Tài khoản hiện chưa có quyền xác nhận nhận quà. Vui lòng liên hệ quản trị viên.',
                style: AppText.mutedSmall),
        ],
      ]));
}
