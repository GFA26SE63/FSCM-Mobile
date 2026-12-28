import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/id_format.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/delivery_shipment.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/features/common/notifications/notification_bell_button.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';

/// Retailer "Quét QR" tab: scan a carton to receive it. Retailers cannot read
/// warehouse labels (QrLabels.Get is warehouse-only), so the carton is matched
/// to a part in delivery: the demo carton list when the server sends it, the
/// only part in delivery, or the part the retailer picks. The receipt
/// confirmation itself is validated by the server.
class RtScanScreen extends ConsumerStatefulWidget {
  const RtScanScreen({super.key});

  @override
  ConsumerState<RtScanScreen> createState() => _RtScanScreenState();
}

typedef _Part = ({String orderCode, DeliveryShipment shipment});

class _RtScanScreenState extends ConsumerState<RtScanScreen> {
  String _error = '';
  bool _busy = false;
  String? _code;
  List<_Part> _choices = const <_Part>[];
  final MobileScannerController _camera = MobileScannerController();

  @override
  void dispose() {
    unawaited(_camera.dispose());
    super.dispose();
  }

  Future<void> _onScan(String raw) async {
    if (_busy) return;
    final code = raw.trim().toUpperCase();
    final problem = IdFormat.cartonScanError(code);
    if (problem != null) {
      setState(() {
        _choices = const <_Part>[];
        _error = problem;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
      _choices = const <_Part>[];
    });
    try {
      final parts = await _partsInDelivery();
      if (!mounted) return;
      final demo =
          parts.where((p) => p.shipment.demoQrCodes.contains(code)).toList();
      final match = demo.length == 1
          ? demo.single
          : parts.length == 1
              ? parts.single
              : null;
      if (match != null) {
        unawaited(_open(match, code));
        return;
      }
      setState(() {
        _code = code;
        _choices = parts;
        _error = parts.isEmpty
            ? 'Hiện không có đơn nào đang được giao để nhận thùng $code.'
            : '';
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Also inspect delivered/completed orders for replacement deliveries.
  Future<List<_Part>> _partsInDelivery() async {
    final repo = ref.read(orderRepositoryProvider);
    final orders = (await repo.listOrders())
        .orders
        .where((o) =>
            o.status.mayHavePartInDelivery ||
            o.status == OrderStatus.delivered ||
            o.status == OrderStatus.completed)
        .toList();
    final shipments =
        await Future.wait(orders.map((o) => repo.deliveryShipments(o.id)));
    return <_Part>[
      for (var i = 0; i < orders.length; i++)
        for (final s in shipments[i].where((s) => s.canReceive))
          (orderCode: orders[i].code, shipment: s),
    ];
  }

  /// The receipt screen opens its own scanner on top of this tab, so this
  /// camera is released first and resumed on return.
  Future<void> _open(_Part part, String code) async {
    setState(() {
      _choices = const <_Part>[];
      _error = '';
    });
    await _camera.stop();
    if (!mounted) return;
    await context.push(AppRoutes.rtReceive(part.orderCode,
        shipmentId: part.shipment.id, cartonCode: code));
    if (mounted) await _camera.start();
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    return AppScaffold(
      appBar: AppHeader(
        title: const Text('Quét nhận thùng'),
        actions: const <Widget>[NotificationBellButton()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: <Widget>[
          const InfoBanner(
            icon: AppIcons.scan,
            text:
                'Quét mã QR trên thùng hàng để nhận hàng. Thùng đang được giao sẽ mở ngay màn xác nhận nhận hàng của đơn đó.',
          ),
          QrScanView(
            controller: _camera,
            onCode: _onScan,
          ),
          if (_busy) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            const Center(child: CircularProgressIndicator()),
          ],
          if (_error.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            InfoBanner(
                tone: StatusTone.danger, icon: AppIcons.error, text: _error),
          ],
          if (code != null && _choices.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            SectionTitle('Chọn đơn nhận thùng $code'),
            for (final part in _choices)
              AppCard(
                onTap: () => unawaited(_open(part, code)),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(part.orderCode, style: AppText.strong),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                              '${part.shipment.code} · ${part.shipment.warehouseName}',
                              style: AppText.muted),
                        ],
                      ),
                    ),
                    const Icon(AppIcons.next),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
