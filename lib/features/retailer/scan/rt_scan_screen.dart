import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/id_format.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/label_info.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/data/repositories/warehouse_repository.dart';
import 'package:fscm_mobile/features/common/notifications/notification_bell_button.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';
import 'package:fscm_mobile/shared/widgets/status_chip.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';

/// Retailer "Quét QR" tab: scan a carton to receive it. A carton of a part
/// in delivery opens receipt confirmation with that carton already counted;
/// any other carton only shows why it cannot be received now.
class RtScanScreen extends ConsumerStatefulWidget {
  const RtScanScreen({super.key});

  @override
  ConsumerState<RtScanScreen> createState() => _RtScanScreenState();
}

class _RtScanScreenState extends ConsumerState<RtScanScreen> {
  String _error = '';
  LabelInfo? _label;

  Future<void> _onScan(String raw) async {
    final code = raw.trim().toUpperCase();
    final problem = IdFormat.cartonScanError(code);
    if (problem != null) {
      setState(() {
        _label = null;
        _error = problem;
      });
      return;
    }
    try {
      final label = await ref.read(warehouseRepositoryProvider).label(code);
      if (label.orderCode.isNotEmpty) {
        try {
          final order =
              await ref.read(orderRepositoryProvider).getOrder(label.orderCode);
          // A carton in transit belongs to a dispatched part, even if other warehouses of the
          // order have not shipped yet (baseline 3.9, 27/11).
          if (order.status.mayHavePartInDelivery &&
              label.status == LabelStatus.inTransit) {
            final shipmentId = await _shipmentOf(order.id, label);
            if (!mounted) return;
            setState(() {
              _label = null;
              _error = '';
            });
            unawaited(context.push(AppRoutes.rtReceive(label.orderCode,
                shipmentId: shipmentId, cartonCode: code)));
            return;
          }
        } on ApiException {
          // Order unreadable: fall through and show the carton only.
        }
      }
      if (!mounted) return;
      setState(() {
        _label = label;
        _error = label.orderCode.isEmpty
            ? 'Tem $code chưa gắn với đơn hàng nào của bạn.'
            : 'Thùng $code không thuộc phần giao đang vận chuyển nên chưa thể nhận.';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _label = null;
        _error = e.statusCode == 403 || e.statusCode == 404
            ? 'Tem $code không thuộc đơn hàng của bạn.'
            : e.message;
      });
    }
  }

  /// Part in delivery that carries this carton: the only one, or the one from
  /// the label's warehouse. Null lets the retailer pick the part themselves.
  Future<String?> _shipmentOf(String orderId, LabelInfo label) async {
    try {
      final parts = (await ref.read(deliveryShipmentsProvider(orderId).future))
          .where((s) => s.canReceive)
          .toList();
      if (parts.length == 1) return parts.single.id;
      final matches = parts
          .where((s) =>
              label.warehouseName.isNotEmpty &&
              (s.warehouseName == label.warehouseName ||
                  s.warehouseCode == label.warehouseName))
          .toList();
      return matches.length == 1 ? matches.single.id : null;
    } on ApiException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _label;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quét nhận thùng'),
        actions: const <Widget>[NotificationBellButton()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: <Widget>[
          const InfoBanner(
            icon: Icons.qr_code_scanner,
            text:
                'Quét mã QR trên thùng hàng để nhận hàng. Thùng đang được giao sẽ mở ngay màn xác nhận nhận hàng của đơn đó.',
          ),
          QrScanView(
            onCode: _onScan,
          ),
          if (_error.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            InfoBanner(
                tone: StatusTone.danger,
                icon: Icons.error_outline,
                text: _error),
          ],
          if (l != null && l.orderCode.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            const SectionTitle('Thùng chưa thể nhận'),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: <Widget>[
                      Text(l.code,
                          style: AppText.strong.copyWith(fontSize: 16)),
                      StatusChip(label: l.status.label, tone: l.status.tone),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  KvRow('Sản phẩm', '${l.sku} · ${l.name}'),
                  KvRow('Số lượng', '${l.qty} thùng'),
                  KvRow('HSD', AppDates.date(l.expiry)),
                  KvRow('Thuộc đơn', l.orderCode, bold: true),
                  const SizedBox(height: AppSpacing.sm),
                  OutlinedButton(
                    onPressed: () =>
                        context.push(AppRoutes.rtOrderDetail(l.orderCode)),
                    child: const Text('Xem đơn hàng'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
