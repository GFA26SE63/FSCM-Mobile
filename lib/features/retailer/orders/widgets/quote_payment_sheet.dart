import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fscm_mobile/shared/widgets/money_text.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/models/sales_order_quote.dart';
import 'package:fscm_mobile/data/repositories/retailer_order_repository.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';

class QuotePaymentSheet extends ConsumerStatefulWidget {
  const QuotePaymentSheet(
      {super.key,
      required this.order,
      required this.quote,
      required this.onConfirm});
  final Order order;
  final SalesOrderQuote quote;
  final Future<void> Function(PaymentMethod) onConfirm;

  @override
  ConsumerState<QuotePaymentSheet> createState() => _QuotePaymentSheetState();
}

class _QuotePaymentSheetState extends ConsumerState<QuotePaymentSheet> {
  PaymentMethod _method = PaymentMethod.prepaid;
  bool _submitting = false;
  String? _error;

  void _select(PaymentMethod method) {
    if (_submitting || _method == method) return;
    setState(() {
      _method = method;
      _error = null;
    });
  }

  Future<void> _confirm() async {
    if (_submitting) return;
    final method = _method;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onConfirm(method);
      if (mounted) Navigator.of(context).pop(method);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = ApiException.describe(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final credit = ref.watch(retailerCreditProvider(widget.order.retailerId));
    final retailer =
        credit.isLoading || credit.hasError ? null : credit.valueOrNull;
    final creditAllowed = retailer != null && retailerCreditAllowed(retailer);
    final sheet = SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
                widget.order.isDeliveryOrder
                    ? 'Xác nhận DO và chọn thanh toán'
                    : 'Chấp nhận báo giá và chọn thanh toán',
                style: AppText.pageTitle),
            if (widget.order.isDeliveryOrder)
              const Text(
                  'Đợt giao này thuộc PO đã xác nhận. Bạn chọn cách thanh toán riêng cho DO này.')
            else if (widget.order.code.startsWith('YC-') ||
                widget.order.code.startsWith('PO-'))
              const Text(
                  'Khi bạn chấp nhận báo giá, hệ thống sẽ phát hành đơn mua (PO), xác nhận đơn bán (SO) và giữ hàng.'),
            const SizedBox(height: AppSpacing.s10),
            // Quote summary (prototype: total + response deadline).
            AppCard(
              margin: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      widget.order.isDeliveryOrder
                          ? '${widget.order.code} · Trước đối soát'
                          : '${widget.order.code} · Báo giá #${widget.quote.revisionNumber}',
                      style: AppText.mutedSmall),
                  MoneyText(widget.quote.totalAmount,
                      style: AppText.display
                          .copyWith(fontSize: 24, color: AppColors.primary)),
                  Text(
                      'Hạn phản hồi ${AppDates.timeDay(widget.quote.expiresAt.toLocal())}',
                      style: AppText.muted),
                ],
              ),
            ),
            const SectionTitle('Chọn hình thức thanh toán'),
            _PaymentOption(
              selected: _method == PaymentMethod.prepaid,
              child: ListTile(
                selected: _method == PaymentMethod.prepaid,
                leading: const Icon(AppIcons.qrCode),
                title: const Text('Trả trước'),
                subtitle: Text(widget.order.isDeliveryOrder
                    ? 'Trả trước qua PayOS để kho chuẩn bị hàng.'
                    : 'Thanh toán đủ để hệ thống phát hành đơn thực hiện.'),
                trailing: Icon(_method == PaymentMethod.prepaid
                    ? AppIcons.radioOn
                    : AppIcons.radioOff),
                onTap:
                    _submitting ? null : () => _select(PaymentMethod.prepaid),
              ),
            ),
            _PaymentOption(
              selected: _method == PaymentMethod.credit,
              child: ListTile(
                enabled: creditAllowed,
                selected: _method == PaymentMethod.credit,
                leading: const Icon(AppIcons.receipt),
                title: const Text('Công nợ'),
                subtitle: Text(credit.isLoading
                    ? 'Đang kiểm tra kỳ hạn được duyệt...'
                    : creditAllowed
                        ? 'Kỳ hạn được duyệt: ${retailer.creditTerm} ngày · Hạn mức được duyệt: ${Money.format(retailer.creditLimit)}'
                        : credit.hasError
                            ? 'Chưa kiểm tra được công nợ. Bạn vẫn có thể chọn trả trước.'
                            : 'Cửa hàng chưa đủ điều kiện công nợ.'),
                trailing: Icon(_method == PaymentMethod.credit
                    ? AppIcons.radioOn
                    : AppIcons.radioOff),
                onTap: creditAllowed && !_submitting
                    ? () => _select(PaymentMethod.credit)
                    : null,
              ),
            ),
            if (credit.hasError)
              TextButton(
                  onPressed: _submitting
                      ? null
                      : () => ref.invalidate(
                          retailerCreditProvider(widget.order.retailerId)),
                  child: const Text('Kiểm tra lại công nợ')),
            InfoBanner(
              text: widget.order.isDeliveryOrder
                  ? _method == PaymentMethod.credit
                      ? 'Công nợ ghi nhận theo hóa đơn của từng DO sau khi bạn xác nhận thực nhận.'
                      : 'Tiền trả trước được đối trừ vào hóa đơn sau khi nhận hàng. Nếu có tiền dư, bạn có thể theo dõi phần chờ đối soát trên DO.'
                  : 'Hiện chỉ hỗ trợ Trả trước hoặc Công nợ, không thu tiền mặt khi giao hàng. Bạn đang chấp nhận báo giá với phương thức thanh toán đã chọn.',
            ),
            const SizedBox(height: AppSpacing.xs),
            if (_error != null)
              Semantics(
                  liveRegion: true,
                  child: InfoBanner(tone: StatusTone.danger, text: _error!)),
            FilledButton(
              onPressed: _submitting ||
                      (_method == PaymentMethod.credit && !creditAllowed)
                  ? null
                  : _confirm,
              child: Text(_submitting
                  ? 'Đang xác nhận...'
                  : widget.order.isDeliveryOrder
                      ? _method == PaymentMethod.credit
                          ? 'Xác nhận DO theo công nợ'
                          : 'Xác nhận DO trả trước'
                      : _method == PaymentMethod.credit
                          ? 'Chấp nhận và chọn công nợ'
                          : 'Chấp nhận và chọn trả trước'),
            ),
            TextButton(
                onPressed:
                    _submitting ? null : () => Navigator.of(context).pop(),
                child: const Text('Quay lại')),
          ],
        ),
      ),
    );
    return PopScope(canPop: !_submitting, child: sheet);
  }
}

/// Option card around a payment-method tile (prototype radio cards).
class _PaymentOption extends StatelessWidget {
  const _PaymentOption({required this.selected, required this.child});

  final bool selected;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.s10),
        // Material (not a coloured DecoratedBox) so the tile's ink is visible.
        child: Material(
          color: selected ? AppColors.primarySoft : AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.controlAll,
            side: BorderSide(
                color: selected ? AppColors.primary : AppColors.border,
                width: selected ? 1.5 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      );
}
