import 'package:fscm_mobile/core/utils/numbers.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:fscm_mobile/data/local/pod_draft_store.dart';
import 'package:fscm_mobile/data/models/pod_inspection.dart';
import 'package:fscm_mobile/data/remote/complaints_api.dart';
import 'package:fscm_mobile/data/remote/orders_api.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'pod_inspection_dialog.dart';

import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/id_format.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/local/receipt_draft_store.dart';
import 'package:fscm_mobile/data/models/delivery_shipment.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/repositories/data_version.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/data/repositories/loyalty_repository.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';

/// A multi-warehouse order is received one shipment at a time. The retailer
/// explicitly chooses the warehouse part before scanning labels, preventing
/// labels from being submitted to the first Delivering shipment by accident.
final receiptOptionsProvider =
    FutureProvider.autoDispose.family<ReceiptOptions, String>((ref, shipment) {
  ref.watch(currentUserProvider);
  return ref.watch(ordersApiProvider).receiptOptions(shipment);
});

class RtReceiveScreen extends ConsumerStatefulWidget {
  const RtReceiveScreen(
      {super.key,
      required this.code,
      this.initialShipmentId,
      this.initialCartonCode});

  final String code;

  /// Warehouse part tapped on the order; falls back to the first one.
  final String? initialShipmentId;

  /// Carton scanned on the "Quét QR" tab; added once the part's draft loads.
  final String? initialCartonCode;

  @override
  ConsumerState<RtReceiveScreen> createState() => _RtReceiveScreenState();
}

class _RtReceiveScreenState extends ConsumerState<RtReceiveScreen> {
  final Set<String> _scanned = <String>{};
  late String? _selectedShipmentId = widget.initialShipmentId;
  late String? _pendingCartonCode = widget.initialCartonCode;

  /// Keeps one camera session while widgets above it come and go; a rebuilt
  /// scanner starts before the old one releases the camera and fails.
  final GlobalKey _scannerKey = GlobalKey();
  String _error = '';
  bool _busy = false;
  final _camera = MobileScannerController();
  ReceiptOptions? _currentOptions;
  PodDraft? _pod;
  bool _podNeedsReview = false,
      _podConfirmed = false,
      _restoringPod = false,
      _restoreFailed = false;

  @override
  void dispose() {
    unawaited(_camera.dispose());
    super.dispose();
  }

  Order? _result;
  String? _receivedShipmentId;
  String? _outcomeSignature;
  String? _outcomeAttemptId;

  /// Shipment currently on screen; scanned codes are saved as its draft.
  DeliveryShipment? _current;
  String? _draftLoadedFor;
  int _restoredCount = 0;

  /// Codes survive leaving the screen: restore this shipment's draft once.
  void _ensureDraft(DeliveryShipment shipment, {bool pod = false}) {
    _current = shipment;
    if (_draftLoadedFor == shipment.id) return;
    _draftLoadedFor = shipment.id;
    if (pod) _restoringPod = true;
    ref.read(receiptDraftStoreProvider).read(shipment).then((codes) async {
      final draft =
          pod ? await ref.read(podDraftStoreProvider).read(shipment.id) : null;
      if (!mounted || _draftLoadedFor != shipment.id) return;
      final pending = _pendingCartonCode;
      _pendingCartonCode = null;
      if (codes.isNotEmpty || pod) {
        setState(() {
          _pod = draft;
          _podNeedsReview = draft != null &&
              !draft.sent &&
              (draft.body['expectedVersion'] != shipment.version ||
                  draft.codes.length != codes.length ||
                  !draft.codes.toSet().containsAll(codes));
          _scanned.addAll(draft?.sent == true ? draft!.codes : codes);
          _restoringPod = false;
          _restoredCount = codes.length;
        });
      }
      if (pending != null && !_scanned.contains(pending.trim().toUpperCase())) {
        _onScan(pending);
      }
    }).catchError((Object error) {
      if (mounted && _draftLoadedFor == shipment.id) {
        setState(() {
          _restoringPod = false;
          _restoreFailed = true;
          _error =
              'Không đọc được bản nháp kiểm hàng trên máy. Tải lại màn hình để thử lại; chưa gửi POD.';
        });
      }
    });
  }

  void _saveDraft() {
    final shipment = _current;
    if (shipment == null) return;
    unawaited(ref.read(receiptDraftStoreProvider).save(shipment, _scanned));
  }

  void _restart() {
    if (_pod?.sent == true) return;
    final shipment = _current;
    setState(() {
      _scanned.clear();
      _restoredCount = 0;
      _error = '';
      _pod = null;
      _podNeedsReview = false;
    });
    if (shipment != null) {
      unawaited(ref.read(receiptDraftStoreProvider).clear(shipment.id));
      if (_currentOptions?.usesInvoice == true) {
        unawaited(ref.read(podDraftStoreProvider).clear(shipment.id));
      }
    }
  }

  Future<void> _confirmLeave() async {
    if (_pod?.sent == true) {
      setState(() => _scanned.clear());
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final total = _current?.quantityToReceive;
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title:
            const Text('Chưa xác nhận nhận hàng', textAlign: TextAlign.center),
        content: Text(
          total == null
              ? 'Bạn đã quét ${_scanned.length} thùng. Lưu nháp để lần sau quét tiếp từ chỗ đang dừng.'
              : 'Bạn đã quét ${_scanned.length}/${_quantity(total)} thùng. Lưu nháp để lần sau quét tiếp từ chỗ đang dừng.',
          textAlign: TextAlign.center,
          style: AppText.muted.copyWith(height: 1.5),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(
            AppSpacing.xxl, 0, AppSpacing.xxl, AppSpacing.xl),
        actions: <Widget>[
          SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop('keep'),
                  child: const Text('Lưu nháp và thoát'),
                ),
                const SizedBox(height: AppSpacing.s10),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    side: const BorderSide(color: AppColors.dangerBorder),
                  ),
                  onPressed: () => Navigator.of(dialogContext).pop('discard'),
                  child: const Text('Bỏ các thùng đã quét'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    // Codes are saved after every scan, so keeping them needs no extra write.
    if (choice == 'discard') _restart();
    setState(() => _scanned.clear());
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _recordOutcome(
      Order order, DeliveryShipment shipment, bool refuseAll) async {
    if (_busy || _pod?.sent == true || _restoringPod || _restoreFailed) return;
    final accepted = refuseAll ? <String>[] : (_scanned.toList()..sort());
    final form = GlobalKey<FormState>();
    var reason = '';
    final submittedReason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(refuseAll ? 'Từ chối nhận hàng' : 'Chỉ nhận thùng đã quét'),
        content: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(refuseAll
                ? 'Xác nhận bạn không nhận thùng nào trong lần giao này và toàn bộ thùng lần này vẫn trên xe.'
                : 'Xác nhận bạn giữ các thùng đã quét và các thùng còn lại vẫn trên xe.'),
            TextFormField(
              decoration: const InputDecoration(labelText: 'Lý do'),
              maxLength: 500,
              onChanged: (value) => reason = value.trim(),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? 'Nhập lý do' : null,
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  if (form.currentState?.validate() ?? false) {
                    Navigator.of(dialogContext).pop(reason);
                  }
                },
                child: Text(
                    refuseAll ? 'Từ chối nhận' : 'Xác nhận nhận một phần',
                    textAlign: TextAlign.center),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Hủy'),
            ),
          ]),
        ),
      ),
    );
    if (submittedReason == null || !mounted) return;
    final signature = [
      shipment.id,
      shipment.version,
      submittedReason,
      ...accepted
    ].join('\n');
    if (_outcomeSignature != signature) {
      _outcomeSignature = signature;
      _outcomeAttemptId = const Uuid().v4();
    }
    final drafts = ref.read(receiptDraftStoreProvider);
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await ref.read(orderRepositoryProvider).recordDeliveryOutcome(
            shipment,
            attemptId: _outcomeAttemptId!,
            reason: submittedReason,
            acceptedCodes: accepted,
          );
      await drafts.clear(shipment.id);
      if (!mounted) return;
      _scanned.clear();
      ref.invalidate(orderDetailProvider(widget.code));
      ref.invalidate(orderDetailProvider(order.id));
      ref.invalidate(deliveryShipmentsProvider(order.id));
      context.pushReplacement(AppRoutes.rtOrderDetail(order.id));
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm(Order order, DeliveryShipment shipment) async {
    if (_busy) return;
    if (_currentOptions?.usesInvoice == true) {
      await _confirmPod(order, shipment);
      return;
    }
    final scannedCount = _scanned.length;
    if (scannedCount < shipment.quantityToReceive &&
        (shipment.retryQuantity != null ||
            shipment.replacementCaseId.isNotEmpty ||
            shipment.retryOfShipmentId.isNotEmpty)) {
      setState(() =>
          _error = 'Quét đủ thùng còn lại hoặc ghi nhận kết quả giao lần này.');
      return;
    }
    if (scannedCount < shipment.totalQuantity &&
        shipment.retryQuantity == null) {
      final shortBy = shipment.totalQuantity - scannedCount;
      final ok = await confirmDialog(
        context,
        title: 'Phần giao đang thiếu thùng',
        message:
            'Bạn mới quét $scannedCount/${_quantity(shipment.totalQuantity)} thùng '
            '(thiếu ${_quantity(shortBy)} thùng). Hệ thống sẽ ghi nhận số thực nhận '
            'và đánh dấu phần thiếu để đối soát. Tiếp tục xác nhận?',
        confirmLabel: 'Xác nhận nhận thiếu',
        cancelLabel: 'Quét tiếp',
      );
      if (!ok || !mounted) return;
    }
    final receivedQuantities = _receivedQuantitiesFor(shipment);
    final drafts = ref.read(receiptDraftStoreProvider);
    setState(() {
      _busy = true;
      _error = '';
      _pod = null;
      _podNeedsReview = false;
      _restoreFailed = false;
    });
    try {
      final result =
          await ref.read(orderRepositoryProvider).confirmShipmentReceipt(
                order.id,
                shipment,
                labelCodes: _scanned.toList(growable: false),
                receivedQuantities: receivedQuantities,
              );
      await drafts.clear(shipment.id);
      if (!mounted) return;
      ref.invalidate(orderDetailProvider(widget.code));
      ref.invalidate(orderDetailProvider(order.id));
      ref.invalidate(deliveryShipmentsProvider(order.id));
      ref.read(dataVersionProvider.notifier).state++;
      if (mounted) {
        final totalReceived = shipment.retryQuantity != null
            ? shipment.totalQuantity
            : receivedQuantities.values
                .fold<double>(0, (sum, value) => sum + value);
        final missing = (shipment.totalQuantity - totalReceived)
            .clamp(0, shipment.totalQuantity)
            .toDouble();
        setState(() {
          _result = result;
          _receivedShipmentId = shipment.id;
          ref.invalidate(complaintTargetsProvider(order.id));
          _scanned.clear();
          _restoredCount = 0;
          _selectedShipmentId = null;
          _draftLoadedFor = null;
        });
        if (missing > 0) {
          final wantComplain = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('Ghi nhận thiếu hàng'),
              content: Text(
                'Đã ghi nhận nhận ${_quantity(totalReceived)} / ${_quantity(shipment.totalQuantity)} thùng '
                '(thiếu ${_quantity(missing)} thùng).\n\n'
                'Bạn có muốn tạo phiếu khiếu nại ngay không?',
              ),
              actions: stackActions([
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Để sau'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('Tạo khiếu nại ngay'),
                ),
              ]),
            ),
          );
          if (wantComplain == true && mounted) {
            await context.push(AppRoutes.rtComplaintFor(
              order.code,
              shipmentId: shipment.id,
            ));
          }
        }
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editPod(
      DeliveryShipment shipment, ReceiptOptions options) async {
    if (_busy || _pod?.sent == true) return;
    final local = ref.read(podDraftStoreProvider);
    setState(() {
      _busy = true;
      _error = '';
    });
    final camera = MobileScannerController();
    try {
      await _camera.stop();
      if (!mounted) return;
      final draft = await showDialog<PodDraft>(
          context: context,
          barrierDismissible: false,
          builder: (_) => PodInspectionDialog(
              shipment: shipment,
              options: options,
              scanned: Set.of(_scanned),
              draft: _pod,
              camera: camera,
              maxPhotos:
                  ref.read(maxEvidenceImagesProvider).asData?.value ?? 5));
      if (draft == null || !mounted) return;
      setState(() {
        _pod = draft;
        _podNeedsReview = false;
        _scanned
          ..clear()
          ..addAll(draft.codes);
      });
      await local.save(shipment.id, draft);
      await ref.read(receiptDraftStoreProvider).save(shipment, _scanned);
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            'Chưa lưu được bản nháp kiểm hàng. ${ApiException.describe(error)}');
      }
    } finally {
      await camera.dispose();
      if (mounted) {
        setState(() => _busy = false);
        try {
          await _camera.start();
        } catch (_) {
          if (mounted) {
            setState(() => _error =
                'Không mở lại được máy quét. Bạn có thể nhập CID hoặc mở lại màn nhận hàng.');
          }
        }
      }
    }
  }

  Future<void> _confirmPod(Order order, DeliveryShipment shipment) async {
    final options = _currentOptions!;
    var draft = _pod;
    if (_podNeedsReview || _restoreFailed || _restoringPod) return;
    if (draft == null) {
      final checked = options.cartons
          .where((c) => _scanned.contains(c.code))
          .fold<int>(0, (n, c) => n + c.quantity);
      if (checked != shipment.totalQuantity.toInt()) {
        await _editPod(shipment, options);
        if (!mounted || _pod == null) return;
        draft = _pod!;
      } else {
        final codes = _scanned.toList()..sort();
        draft =
            PodDraft(operationKey: const Uuid().v4(), photos: const [], body: {
          'qrCodes': codes,
          'expectedVersion': shipment.version,
          'note': 'Nhà bán lẻ xác nhận nhận đủ hàng đạt.',
          'inspection': {
            'damagedQrCodes': <String>[],
            'goodsCustody': null,
            'reason': ''
          },
          'lines': [
            for (final line in shipment.lines)
              {
                'orderLineId': line.orderLineId,
                'batchId': line.batchId,
                'receivedQuantity': options.cartons
                    .where((c) =>
                        c.lineId == line.orderLineId &&
                        c.batchId == line.batchId &&
                        _scanned.contains(c.code))
                    .fold<int>(0, (n, c) => n + c.quantity),
                'damagedQuantity': 0
              }
          ],
        });
      }
    }
    final local = ref.read(podDraftStoreProvider),
        repo = ref.read(orderRepositoryProvider);
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      if (!draft.sent) {
        final ok = await confirmDialog(context,
            title: 'Xác nhận kết quả kiểm hàng',
            message:
                'Bạn chấp nhận ${draft.accepted} thùng đạt; ${shipment.totalQuantity.toInt() - draft.received} thùng thiếu và ${draft.damaged} thùng hỏng cần xử lý. '
                'Hóa đơn chỉ tính hàng đạt, sau khi DO chốt hết các phần giao.',
            confirmLabel: 'Xác nhận nhận ${draft.accepted} thùng');
        if (!ok || !mounted) return;
      }
      final frozen = draft.sending(true);
      await local.save(shipment.id, frozen);
      if (!mounted) return;
      setState(() => _pod = frozen);
      await repo.confirmPod(shipment.id, frozen);
      // POST succeeded. A later read/cache failure must not be reported as a failed receipt.
      String? cleanupError;
      try {
        await local.clear(shipment.id);
        await ref.read(receiptDraftStoreProvider).clear(shipment.id);
      } catch (_) {
        cleanupError =
            'POD đã được ghi nhận; chưa dọn được bản nháp trên máy. Mở chi tiết DO để đối chiếu.';
      }
      if (!mounted) return;
      ref.invalidate(orderDetailProvider(widget.code));
      ref.invalidate(orderDetailProvider(order.id));
      ref.invalidate(deliveryShipmentsProvider(order.id));
      ref.invalidate(complaintTargetsProvider(order.id));
      ref.invalidate(complaintsProvider);
      ref.read(dataVersionProvider.notifier).state++;
      setState(() {
        _result = order;
        _podConfirmed = true;
        _receivedShipmentId = shipment.id;
        _scanned.clear();
        _pod = null;
        _draftLoadedFor = null;
        _error = cleanupError ?? '';
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
        if ((error.statusCode ?? 0) >= 400 &&
            error.statusCode! < 500 &&
            _pod != null) {
          final editable = _pod!.sending(false);
          setState(() => _pod = editable);
          try {
            await local.save(shipment.id, editable);
          } catch (_) {/* Keep the frozen copy on disk if its update fails. */}
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            'Chưa xác định kết quả xác nhận. Giữ bản nháp và thử lại. ${ApiException.describe(error)}');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _selectShipment(String shipmentId) {
    if (_selectedShipmentId == shipmentId) return;
    // The previous part's codes are already saved as its draft.
    setState(() {
      _selectedShipmentId = shipmentId;
      _scanned.clear();
      _restoredCount = 0;
      _draftLoadedFor = null;
      _error = '';
      _pod = null;
      _podNeedsReview = false;
      _restoringPod = false;
      _restoreFailed = false;
    });
  }

  void _onScan(String raw) {
    if (_busy || _pod?.sent == true || _restoringPod || _restoreFailed) return;
    final code = raw.trim().toUpperCase();
    final problem = IdFormat.cartonScanError(code);
    if (problem != null) {
      setState(() => _error = problem);
      showAppSnack(context, problem, error: true);
      return;
    }
    if (_scanned.contains(code)) {
      // No snack: the camera re-reads a carton still in frame.
      setState(() => _error = 'Mã thùng $code đã được quét.');
      return;
    }
    if (_currentOptions?.usesInvoice == true &&
        !_currentOptions!.cartons.any((c) => c.code == code)) {
      setState(() => _error = 'Thùng $code không thuộc chuyến giao đang nhận.');
      return;
    }
    setState(() {
      _scanned.add(code);
      if (_pod != null) _podNeedsReview = true;
      _error = '';
    });
    _saveDraft();
    showAppSnack(context, 'Đã quét thùng $code (${_scanned.length} thùng).',
        latestDuration: const Duration(seconds: 2));
  }

  Map<String, double> _receivedQuantitiesFor(DeliveryShipment shipment) {
    var remaining = _scanned.length.toDouble();
    final result = <String, double>{};
    for (final line in shipment.lines) {
      final key = '${line.orderLineId}:${line.batchId}';
      final assigned = remaining.clamp(0, line.quantity).toDouble();
      result[key] = assigned;
      remaining -= assigned;
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(maxEvidenceImagesProvider); // read when the POD dialog opens
    final orderValue = ref.watch(orderDetailProvider(widget.code));
    return PopScope(
      canPop: !_busy && (_scanned.isEmpty || _result != null),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) unawaited(_confirmLeave());
      },
      child: AppScaffold(
        // Route param may be the order GUID; show the order code once loaded.
        appBar: AppHeader(
            title: Text((orderValue.valueOrNull?.code.isNotEmpty ?? false)
                ? 'Nhận hàng · ${orderValue.valueOrNull!.code}'
                : 'Nhận hàng')),
        body: AsyncBody<Order>(
          value: orderValue,
          onRetry: () => ref.invalidate(orderDetailProvider(widget.code)),
          builder: (order) {
            if (_result != null) return _done(_result!);
            if (order.isDemandOrder) {
              return ListView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: [
                    const InfoBanner(
                        text:
                            'Mở từng DO trong lịch giao để xác nhận số thùng thực nhận của đợt đó.'),
                    OutlinedButton(
                        onPressed: () => context
                            .pushReplacement(AppRoutes.rtOrderDetail(order.id)),
                        child: const Text('Xem các đợt giao')),
                  ]);
            }
            // Receipt eligibility belongs to the shipment. A replacement can
            // still be Delivering after the original order is completed.
            if (!order.status.mayHavePartInDelivery &&
                order.status != OrderStatus.delivered &&
                order.status != OrderStatus.completed) {
              return _notReady(order);
            }
            final shipmentsValue =
                ref.watch(deliveryShipmentsProvider(order.id));
            return AsyncBody<List<DeliveryShipment>>(
              value: shipmentsValue,
              onRetry: () =>
                  ref.invalidate(deliveryShipmentsProvider(order.id)),
              builder: (allShipments) => _receive(order, allShipments),
            );
          },
        ),
      ),
    );
  }

  Widget _notReady(Order order) => ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: <Widget>[
          InfoBanner(
            icon: AppIcons.info,
            text:
                'Đơn ${order.code} đang ở trạng thái "${order.status.retailerLabel}" nên chưa thể xác nhận nhận hàng.',
          ),
          OutlinedButton(
              onPressed: () => context.pop(), child: const Text('Quay lại')),
        ],
      );

  Widget _receive(Order order, List<DeliveryShipment> allShipments) {
    final shipments = allShipments.where((item) => item.canReceive).toList();
    if (shipments.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: const <Widget>[
          InfoBanner(
            icon: AppIcons.info,
            text: 'Chưa có phần giao nào đang vận chuyển để xác nhận.',
          ),
        ],
      );
    }

    DeliveryShipment selected = shipments.first;
    for (final item in shipments) {
      if (item.id == _selectedShipmentId) selected = item;
    }
    ReceiptOptions? options;
    if (order.isDeliveryOrder &&
        selected.replacementCaseId.isEmpty &&
        selected.retryOfShipmentId.isEmpty &&
        selected.onVehicleQuantity == null) {
      final value = ref.watch(receiptOptionsProvider(selected.id));
      if (value.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      if (value.hasError) {
        return ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              InfoBanner(
                  text: ApiException.describe(value.error!),
                  tone: StatusTone.danger),
              OutlinedButton(
                  onPressed: () =>
                      ref.invalidate(receiptOptionsProvider(selected.id)),
                  child: const Text('Tải lại thông tin kiểm hàng'))
            ]);
      }
      options = value.requireValue;
    }
    _currentOptions = options;
    _ensureDraft(selected, pod: options?.usesInvoice == true);
    final ready = _scanned.isNotEmpty;
    final locked =
        _busy || _restoringPod || _restoreFailed || _pod?.sent == true;

    // Confirm stays pinned under the list so it never needs scrolling to,
    // except at very large text where it would take most of the screen.
    final huge = isHugeText(context);
    final footer = Material(
      color: AppColors.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.sm),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (options?.usesInvoice == true) ...[
                  if (_pod != null)
                    InfoBanner(
                        text: _pod!.sent
                            ? 'Chưa xác định kết quả gửi. Giữ nguyên bản đã gửi và bấm Gửi lại; không tạo lần xác nhận khác.'
                            : _podNeedsReview
                                ? 'Dữ liệu quét đã đổi. Xem lại và lưu kết quả kiểm hàng trước khi xác nhận.'
                                : 'Chấp nhận ${_pod!.accepted} thùng đạt; hỏng ${_pod!.damaged}; thiếu ${selected.totalQuantity.toInt() - _pod!.received}.'),
                  OutlinedButton.icon(
                      onPressed:
                          locked ? null : () => _editPod(selected, options!),
                      icon: const Icon(AppIcons.stocktake),
                      label: Text(_pod == null
                          ? 'Hỗ trợ / Báo thiếu, hỏng'
                          : 'Sửa kết quả kiểm hàng')),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: !(_busy ||
                                _restoringPod ||
                                _restoreFailed ||
                                _podNeedsReview) &&
                            (ready || _pod != null)
                        ? () => _confirm(order, selected)
                        : null,
                    child: Text(_busy
                        ? 'Đang xác nhận...'
                        : _pod?.sent == true
                            ? 'Gửi lại xác nhận POD'
                            : options?.usesInvoice == true
                                ? 'Xác nhận nhận ${_pod?.accepted ?? _scanned.length} thùng'
                                : 'Xác nhận phần giao ${selected.warehouseCode}'),
                  ),
                ),
              ]),
        ),
      ),
    );
    return Column(
      children: <Widget>[
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: <Widget>[
              InfoBanner(
                icon: AppIcons.delivery,
                text: shipments.length == 1
                    ? 'Xác nhận riêng phần giao từ ${selected.warehouseName}.'
                    : 'Đơn có ${shipments.length} phần giao đang tới. Chọn đúng kho trên phiếu giao trước khi quét thùng hàng.',
              ),
              const SectionTitle('1. Chọn phần giao'),
              for (final shipment in shipments)
                // Option card (prototype shipment parts): selected = primary border.
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Material(
                    color: shipment.id == selected.id
                        ? AppColors.primarySoft
                        : AppColors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: AppRadius.controlAll,
                      side: BorderSide(
                          color: shipment.id == selected.id
                              ? AppColors.primary
                              : AppColors.border,
                          width: shipment.id == selected.id ? 1.5 : 1),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: RadioListTile<String>(
                      value: shipment.id,
                      groupValue: selected.id,
                      onChanged: _busy
                          ? null
                          : (value) {
                              if (value != null) _selectShipment(value);
                            },
                      title:
                          Text('${shipment.warehouseName} · ${shipment.code}'),
                      subtitle: Text(
                        '${shipment.warehouseCode} · ${_quantity(shipment.totalQuantity)} sản phẩm · '
                        '${shipment.lines.map((line) => line.sku).toSet().join(', ')}',
                      ),
                    ),
                  ),
                ),
              SectionTitle(
                  '2. Quét mã thùng (CID) của ${selected.warehouseCode}'),
              InfoBanner(
                icon: AppIcons.scan,
                text: selected.retryQuantity == null
                    ? 'Quét mã QR trên từng thùng hàng. Phần giao này có ${_quantity(selected.quantityToReceive)} thùng (nếu thiếu thùng, hệ thống sẽ ghi nhận thực nhận và đánh dấu phần thiếu để đối soát). Mã đã quét được lưu tạm theo từng phần giao cho tới khi xác nhận.'
                    : 'Cần quét ${_quantity(selected.quantityToReceive)} thùng trong lần giao lại. Mã đã quét được lưu tạm cho tới khi xác nhận.',
              ),
              if (_restoredCount > 0) ...<Widget>[
                InfoBanner(
                  icon: AppIcons.restore,
                  text:
                      'Đã khôi phục $_restoredCount/${_quantity(selected.quantityToReceive)} thùng quét trước đó.',
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            final confirmed = await confirmDialog(context,
                                title: 'Quét lại từ đầu?',
                                message:
                                    'Toàn bộ ${_scanned.length} thùng đã quét sẽ bị bỏ.',
                                confirmLabel: 'Xóa');
                            if (confirmed && mounted) _restart();
                          },
                    child: const Text('Quét lại từ đầu'),
                  ),
                ),
              ],
              if (!_restoringPod && !_restoreFailed)
                QrScanView(
                  key: _scannerKey,
                  controller: _camera,
                  hint: 'Quét mã QR trên thùng hàng',
                  onCode: _onScan,
                  demoCodes: selected.demoQrCodes
                      .where((c) => !_scanned.contains(c.trim().toUpperCase()))
                      .toList(growable: false),
                ),
              if (_error.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                InfoBanner(
                  tone: StatusTone.danger,
                  icon: AppIcons.error,
                  text: _error,
                ),
                if (_restoreFailed)
                  OutlinedButton(
                      onPressed: () => setState(() {
                            _restoreFailed = false;
                            _draftLoadedFor = null;
                          }),
                      child: const Text('Thử đọc lại bản nháp')),
              ],
              // Read out after each scan: "x trên y".
              Semantics(
                liveRegion: true,
                child: SectionTitle('Số thùng đã quét (${_scanned.length})'),
              ),
              for (final code in _scanned)
                AppCard(
                  margin: const EdgeInsets.only(bottom: AppSpacing.s6),
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.card, vertical: AppSpacing.s10),
                  child: Row(
                    children: <Widget>[
                      const Icon(AppIcons.success, color: AppColors.success),
                      const SizedBox(width: AppSpacing.s10),
                      Expanded(child: Text(code, style: AppText.strong)),
                      IconButton(
                        tooltip: 'Xóa mã này',
                        onPressed: locked
                            ? null
                            : () async {
                                final confirmed = await confirmDialog(context,
                                    title: 'Xóa thùng đã quét?',
                                    message:
                                        'Thùng $code sẽ bị bỏ khỏi danh sách đã quét.',
                                    confirmLabel: 'Xóa');
                                if (!confirmed || !mounted) return;
                                setState(() {
                                  _scanned.remove(code);
                                  if (_pod != null) _podNeedsReview = true;
                                });
                                _saveDraft();
                              },
                        icon: const Icon(AppIcons.close,
                            size: AppIconSize.medium),
                      ),
                    ],
                  ),
                ),
              if (ready && _scanned.length < selected.quantityToReceive) ...[
                const SizedBox(height: AppSpacing.md),
                OutlinedButton(
                  onPressed: locked
                      ? null
                      : () => _recordOutcome(order, selected, false),
                  child: Text('Chỉ nhận ${_scanned.length} thùng đã quét'),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: AppColors.danger,
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: AppColors.danger),
                ),
                onPressed:
                    locked ? null : () => _recordOutcome(order, selected, true),
                child: Text(selected.retryQuantity != null
                    ? 'Từ chối nhận các thùng giao lại'
                    : 'Từ chối nhận toàn bộ phần giao'),
              ),
              if (huge) footer,
            ],
          ),
        ),
        if (!huge) footer,
      ],
    );
  }

  Widget _done(Order order) {
    final complete = order.status == OrderStatus.delivered ||
        order.status == OrderStatus.completed;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: <Widget>[
        // Success hero (prototype RECEIVED): icon disc + title + message.
        const SizedBox(height: AppSpacing.xl),
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.successSoft,
            ),
            child: const Icon(AppIcons.check,
                size: AppIconSize.emptyState, color: AppColors.success),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        // After a POD the order here is the one from before the send, so the
        // title claims nothing about completion.
        Text(
            '${_podConfirmed ? 'Đã ghi nhận kết quả kiểm hàng' : complete ? 'Đã hoàn tất nhận hàng' : 'Đã xác nhận một phần giao'} của ${order.code}',
            textAlign: TextAlign.center,
            style: AppText.display),
        const SizedBox(height: AppSpacing.sm),
        Text(
          _podConfirmed
              ? 'Đã ghi POD. Hóa đơn được lập sau phần giao cuối của DO. Hồ sơ thiếu/hỏng (nếu có) đã được tạo tại Yêu cầu; không nhập lại.'
              : order.isDeliveryOrder
                  ? complete
                      ? 'Đã ghi nhận số thùng thực nhận của DO. Xem hóa đơn và số tiền đối soát trong chi tiết đợt giao.'
                      : 'Đã ghi nhận số thùng vừa nhận. Hãy xác nhận các phần còn lại khi hàng tới.'
                  : complete
                      ? 'Đã nhận đủ mọi phần giao. Công nợ bắt đầu tính hạn từ ngày nhận đủ hàng.'
                      : 'Đơn vẫn chờ phần giao từ kho còn lại. Hãy xác nhận từng phần khi hàng tới.',
          textAlign: TextAlign.center,
          style: AppText.muted.copyWith(height: 1.5),
        ),
        const SizedBox(height: AppSpacing.xl),
        if (!complete && !_podConfirmed)
          FilledButton(
            onPressed: () => setState(() => _result = null),
            child: const Text('Xác nhận phần giao tiếp theo'),
          ),
        if (!complete && !_podConfirmed) const SizedBox(height: AppSpacing.sm),
        if (_error.isNotEmpty)
          InfoBanner(text: _error, tone: StatusTone.warning),
        OutlinedButton(
          onPressed: () =>
              context.pushReplacement(AppRoutes.rtOrderDetail(order.id)),
          child: Text(
              order.isDeliveryOrder ? 'Xem DO và hóa đơn' : 'Xem đơn hàng'),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (!_podConfirmed)
          OutlinedButton.icon(
            onPressed: () => context.push(AppRoutes.rtComplaintFor(order.code,
                shipmentId: _receivedShipmentId)),
            icon: const Icon(AppIcons.complaint),
            label: const Text('Hàng thiếu / hư hỏng? Gửi khiếu nại'),
          ),
        if (_podConfirmed)
          OutlinedButton.icon(
              onPressed: () => context.push(AppRoutes.rtComplaints),
              icon: const Icon(AppIcons.declaration),
              label: const Text('Xem yêu cầu xử lý từ POD')),
        TextButton(
          onPressed: () => context.push(AppRoutes.rtLoyalty),
          child: const Text('Xem thẻ tích điểm'),
        ),
      ],
    );
  }

  String _quantity(double value) => formatQuantity(value);
}
