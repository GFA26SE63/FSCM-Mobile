import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/unsaved_guard.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/complaint.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/remote/complaints_api.dart';
import 'package:fscm_mobile/data/repositories/data_version.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/repositories/loyalty_repository.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/features/retailer/complaints/complaint_split.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/search_picker_field.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';

final complaintReasonsProvider =
    FutureProvider.autoDispose<ComplaintReasonTree>(
        (ref) => ref.watch(complaintsApiProvider).reasons());

final complaintOrdersProvider =
    FutureProvider.autoDispose<OrderListResult>((ref) async {
  ref.watch(dataVersionProvider);
  final user = ref.watch(currentUserProvider);
  if (user == null) return const OrderListResult(orders: []);
  return OrderListResult(
      orders: await ref.watch(complaintsApiProvider).eligibleOrders());
});

class ComplaintFormScreen extends ConsumerStatefulWidget {
  const ComplaintFormScreen({
    super.key,
    this.orderCode,
    this.initialShipmentId,
  });
  final String? orderCode;
  final String? initialShipmentId;
  @override
  ConsumerState<ComplaintFormScreen> createState() =>
      _ComplaintFormScreenState();
}

class _ComplaintFormScreenState extends ConsumerState<ComplaintFormScreen> {
  String? _orderCode, _shipmentId, _labelCode;
  final _cartons = <String>{};
  final _enteredQuantities = <String, String>{};
  int _selectionVersion = 0;
  bool _showScanner = false;
  String? _lastScanned;
  String _requestType = 'Complaint';
  String? _reasonCode, _requestedHandling;
  bool _collect = false;
  final _note = TextEditingController();
  bool _busy = false;
  int get _maxImages => ref.read(maxEvidenceImagesProvider).asData?.value ?? 5;

  /// Images picked but not uploaded yet; bytes are kept so they can be previewed on any platform.
  final List<_PickedImage> _images = <_PickedImage>[];
  @override
  void initState() {
    super.initState();
    _orderCode = widget.orderCode;
    _shipmentId = widget.initialShipmentId;
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickImages() async {
    final room = _maxImages - _images.length;
    if (room <= 0) {
      showAppSnack(context,
          'Tối đa $_maxImages ảnh. Hãy xóa bớt ảnh trước khi chọn thêm.',
          error: true);
      return;
    }
    // pickMultiImage rejects a limit below 2, so the last slot uses pickImage.
    final picked = room == 1
        ? [
            await ImagePicker()
                .pickImage(source: ImageSource.gallery, imageQuality: 85)
          ].nonNulls.toList()
        : await ImagePicker().pickMultiImage(imageQuality: 85, limit: room);
    if (picked.isEmpty) return;
    final added = <_PickedImage>[];
    for (final file in picked.take(room)) {
      added.add(_PickedImage(file, await file.readAsBytes()));
    }
    if (!mounted) return;
    setState(() => _images.addAll(added));
  }

  bool get _returnsGoods => _requestType != 'Complaint' || _collect;

  void _selectReason(String? code) {
    _reasonCode = code;
    _requestedHandling = null;
    _collect = _requestType != 'Complaint';
    _clearSelection();
  }

  void _clearSelection() {
    _cartons.clear();
    _enteredQuantities.clear();
    _showScanner = false;
    _lastScanned = null;
    _selectionVersion++;
  }

  int _capacity(ComplaintTarget target, ComplaintReason reason) =>
      complaintCapacity(target,
          shortage: reason.isShortage, returnsGoods: _returnsGoods);

  void _scan(String raw, List<ComplaintTarget> parts, ComplaintReason reason) {
    if (_busy) return;
    final code = raw.trim();
    final matching = parts.where((part) => part.cartonCodes.contains(code));
    if (matching.length != 1) {
      showAppSnack(
          context, 'QR không thuộc phần hàng đủ điều kiện của chuyến giao này.',
          error: true);
      return;
    }
    if (_cartons.contains(code)) {
      showAppSnack(context, 'Thùng này đã được quét.', error: true);
      return;
    }
    final part = matching.single;
    if (_cartons.where(part.cartonCodes.contains).length >=
        _capacity(part, reason)) {
      showAppSnack(context, 'Đã đủ số thùng được yêu cầu cho ${part.sku}.',
          error: true);
      return;
    }
    setState(() {
      _cartons.add(code);
      _lastScanned = code;
    });
    showAppSnack(context, 'Đã quét thành công thùng $code.');
  }

  Future<void> _submit(Order order, List<ComplaintTarget> parts,
      {required ComplaintReason reason,
      required int version,
      required String handling,
      required String settlementMethod}) async {
    if (_busy) return;
    final selection =
        <({ComplaintTarget target, int quantity, List<String> codes})>[];
    for (final target in parts) {
      final entered = _enteredQuantities[target.allocationId]?.trim() ?? '';
      final codes = reason.isShortage
          ? <String>[]
          : _cartons.where(target.cartonCodes.contains).toList()
        ..sort();
      final quantity = (reason.isShortage || target.allowsManualQuantity)
          ? entered.isEmpty
              ? 0
              : int.tryParse(entered)
          : codes.length;
      if (quantity == null ||
          quantity < 0 ||
          quantity > _capacity(target, reason)) {
        showAppSnack(context,
            'Số thùng không hợp lệ cho ${target.sku}. Tối đa ${_capacity(target, reason)} thùng.',
            error: true);
        return;
      }
      if (quantity > 0) {
        selection.add((target: target, quantity: quantity, codes: codes));
      }
    }
    if (selection.isEmpty ||
        (!reason.isShortage &&
            selection.fold<int>(
                    0, (total, line) => total + line.codes.length) !=
                _cartons.length)) {
      showAppSnack(
          context,
          reason.isShortage
              ? 'Nhập số thùng thiếu cần báo.'
              : 'Chọn các thùng đủ điều kiện của chuyến giao.',
          error: true);
      return;
    }
    if (_requestType != 'Complaint' && _note.text.trim().isEmpty) {
      showAppSnack(context, 'Vui lòng ghi rõ lý do trả/thu hồi hàng.',
          error: true);
      return;
    }
    final repository = ref.read(loyaltyRepositoryProvider);
    final note = _note.text.trim();
    setState(() => _busy = true);
    final references = <String>[];
    var sent = 0, failedImages = 0;
    try {
      for (final item in selection) {
        final target = item.target;
        final result = await repository.complain(NewComplaint(
            orderCode: order.code,
            sku: target.sku,
            labelCode: item.codes.isEmpty ? target.labelCode : item.codes.first,
            cartonCodes: item.codes,
            actualQty: _requestType == 'Complaint'
                ? target.expectedQuantity - item.quantity
                : item.quantity,
            issueType: reason.issueType,
            reasonCode: reason.code,
            reasonVersion: version,
            requestedHandling: handling,
            note: note,
            requestType: _requestType,
            settlementMethod: settlementMethod,
            affectedQuantity:
                _requestType == 'Complaint' ? null : item.quantity,
            requiresCollection: _requestType == 'DamagedCollection' || _collect,
            shipmentId: target.shipmentId,
            allocationId: target.allocationId));
        references.add(result.code);
        sent += item.quantity;
        _cartons.removeAll(item.codes);
        _enteredQuantities.remove(target.allocationId);
        for (final image in _images) {
          try {
            await repository.addComplaintEvidence(result.id, image.file.path,
                bytes: image.bytes, fileName: image.file.name);
          } on ApiException {
            failedImages++;
          }
        }
      }
      if (!mounted) return;
      ref.invalidate(complaintsProvider);
      ref.invalidate(complaintOrdersProvider);
      ref.invalidate(complaintTargetsProvider(order.id));
      showAppSnack(
          context,
          failedImages == 0
              ? 'Đã gửi yêu cầu ${references.join(', ')}.'
              : 'Đã gửi yêu cầu ${references.join(', ')} nhưng $failedImages ảnh chưa tải lên được. Hãy bổ sung ảnh trong danh sách yêu cầu.',
          error: failedImages > 0);
      context.pop();
    } on ApiException catch (error) {
      if (!mounted) return;
      if (references.isNotEmpty) {
        ref.invalidate(complaintsProvider);
        ref.invalidate(complaintTargetsProvider(order.id));
        _selectionVersion++;
      }
      if (error.code == 'complaint_reasons_changed') {
        _selectReason(null);
        ref.invalidate(complaintReasonsProvider);
        showAppSnack(
            context,
            '${sent == 0 ? '' : 'Đã gửi ${references.join(', ')} ($sent thùng). '}'
            'Danh sách lý do vừa thay đổi. Vui lòng chọn lại lý do và hình thức xử lý cho phần chưa gửi.',
            error: true);
        return;
      }
      showAppSnack(
          context,
          sent == 0
              ? error.message
              : 'Đã gửi ${references.join(', ')} ($sent thùng). Các thùng chưa gửi vẫn được giữ để thử lại. ${error.message}',
          error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Widget> _affectedFields(
      List<ComplaintTarget> parts, ComplaintReason reason) {
    final quantityTargets = parts.where((part) =>
        (reason.isShortage || part.allowsManualQuantity) &&
        _capacity(part, reason) > 0);
    final canScan = !reason.isShortage &&
        parts.any((part) =>
            part.cartonCodes.isNotEmpty && _capacity(part, reason) > 0);
    if (!canScan && quantityTargets.isEmpty) {
      return [
        InfoBanner(
          text: reason.isShortage
              ? 'Chuyến này không có thùng thiếu đủ điều kiện khiếu nại.'
              : 'Chuyến này không còn thùng đủ điều kiện gửi yêu cầu.',
        ),
      ];
    }
    return [
      for (final part in quantityTargets)
        TextFormField(
          key: ValueKey('quantity:$_selectionVersion:${part.allocationId}'),
          enabled: !_busy,
          initialValue: _enteredQuantities[part.allocationId],
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: reason.isShortage
                ? 'Số thùng thiếu · ${part.sku}'
                : 'Số thùng trên tem gộp · ${part.sku}',
            helperText:
                '${part.productName} · Lô ${part.batchCode} · tối đa ${_capacity(part, reason)}',
            helperMaxLines: 3,
          ),
          onChanged: (value) => _enteredQuantities[part.allocationId] = value,
        ),
      if (canScan) ...[
        OutlinedButton.icon(
          onPressed:
              _busy ? null : () => setState(() => _showScanner = !_showScanner),
          icon: const Icon(AppIcons.scan),
          label: Text(_showScanner ? 'Đóng máy quét' : 'Quét QR thùng'),
        ),
        if (_showScanner && !_busy)
          QrScanView(
              hint: 'Quét QR các thùng thuộc chuyến giao này',
              onCode: (code) => _scan(code, parts, reason)),
        Text('Đã chọn ${_cartons.length} thùng'),
        for (final part in parts)
          for (final code in _cartons.where(part.cartonCodes.contains))
            InputChip(
              label: Text('${part.sku} · $code'),
              onDeleted:
                  _busy ? null : () => setState(() => _cartons.remove(code)),
            ),
      ],
    ];
  }

  List<Widget> _reasonUnavailable(String message) => [
        InfoBanner(text: message, tone: StatusTone.warning),
        TextButton(
          onPressed: () => ref.invalidate(complaintReasonsProvider),
          child: const Text('Thử lại'),
        ),
      ];

  List<Widget> _requestFields(Order order, List<ComplaintTarget> parts) {
    final settlement = switch (order.payment) {
      PaymentMethod.credit => 'DebtOffset',
      PaymentMethod.prepaid => 'CashRefund',
      PaymentMethod.unselected => null,
    };
    if (settlement == null) {
      return const [
        InfoBanner(
          text:
              'Đơn chưa có phương thức thanh toán hợp lệ. Vui lòng chọn đơn khác.',
          tone: StatusTone.warning,
        ),
      ];
    }
    final config = ref.watch(complaintReasonsProvider);
    if (config.isLoading) return const [LinearProgressIndicator()];
    if (config.hasError) {
      return _reasonUnavailable('Không tải được lý do và hình thức xử lý.');
    }
    final tree = config.requireValue;
    final reasons = tree.reasons
        .where((r) =>
            r.requestType == _requestType &&
            r.optionsFor(settlement).isNotEmpty)
        .toList();
    if (reasons.isEmpty) {
      return _reasonUnavailable(
          'Chưa có lý do và hình thức xử lý phù hợp với đơn và loại yêu cầu này.');
    }
    final reason = reasons.length == 1
        ? reasons.single
        : reasons.where((r) => r.code == _reasonCode).firstOrNull;
    final options =
        reason?.optionsFor(settlement) ?? const <ComplaintHandling>[];
    final handling = options.length == 1
        ? options.single
        : options.where((o) => o.code == _requestedHandling).firstOrNull;
    final capacity = reason == null
        ? 0
        : parts.fold<int>(0, (sum, part) => sum + _capacity(part, reason));
    final deadlines = parts
        .map((t) => t.claimDeadline)
        .whereType<DateTime>()
        .toList()
      ..sort();
    return [
      InfoBanner(
        icon: AppIcons.product,
        text: [
          parts.first.shipmentCode,
          'Giao ${parts.fold<int>(0, (n, t) => n + t.expectedQuantity)} thùng'
              '${reason?.isShortage == true ? ' · thiếu ${parts.fold<int>(0, (n, t) => n + shortfallOf(t))} thùng khi nhận hàng' : ''}',
          if (reason != null) 'Tối đa $capacity thùng cho yêu cầu này',
          'Hạn gửi: ${AppDates.timeDay(deadlines.firstOrNull)}',
        ].join('\n'),
      ),
      const SectionTitle('Lý do'),
      DropdownButtonFormField<String>(
        key: ValueKey('reason:${tree.version}:${order.id}:$_requestType'),
        isExpanded: true,
        // Dense fields are one line tall and cut off names that wrap.
        isDense: false,
        itemHeight: null,
        decoration: const InputDecoration(
            contentPadding: EdgeInsets.symmetric(
                horizontal: AppSpacing.card, vertical: AppSpacing.xs)),
        initialValue: reason?.code,
        hint: const Text('Chọn lý do'),
        items: [
          for (final r in reasons)
            DropdownMenuItem(
                value: r.code,
                child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                    child: Text(r.name))),
        ],
        onChanged: _busy
            ? null
            : (code) {
                if (code != reason?.code) setState(() => _selectReason(code));
              },
      ),
      const SectionTitle('Hình thức xử lý mong muốn'),
      DropdownButtonFormField<String>(
        key: ValueKey(
            'handling:${tree.version}:${order.id}:$_requestType:${reason?.code}'),
        isExpanded: true,
        isDense: false,
        itemHeight: null,
        decoration: const InputDecoration(
            contentPadding: EdgeInsets.symmetric(
                horizontal: AppSpacing.card, vertical: AppSpacing.xs)),
        initialValue: handling?.code,
        hint:
            Text(reason == null ? 'Chọn lý do trước' : 'Chọn hình thức xử lý'),
        items: [
          for (final option in options)
            DropdownMenuItem(
                value: option.code,
                child: Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                    child: Text(option.name))),
        ],
        onChanged: _busy || reason == null
            ? null
            : (code) => setState(() => _requestedHandling = code),
      ),
      if (reason != null) ...[
        if (_requestType == 'Return' ||
            _requestType == 'Complaint' && reason.issueType == 'Damaged')
          CheckboxListTile(
            value: _collect,
            title: const Text('Cần công ty đến thu hồi hàng'),
            onChanged: _busy
                ? null
                : (value) => setState(() => _collect = value ?? false),
          ),
        const InfoBanner(
          text:
              'Quản trị viên sẽ duyệt phương án xử lý. Hàng trả hoặc thu hồi cần được kho kiểm nhận.',
        ),
        const SectionTitle('Số lượng và mô tả'),
        if (_lastScanned != null && _cartons.contains(_lastScanned))
          InfoBanner(
            text: 'Đã quét thành công thùng $_lastScanned.',
            tone: StatusTone.success,
            icon: AppIcons.success,
          ),
        ..._affectedFields(parts, reason),
        TextField(
          controller: _note,
          enabled: !_busy,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: _requestType == 'Complaint'
                ? 'Mô tả sự cố'
                : 'Chi tiết lý do (bắt buộc)',
          ),
        ),
        const SectionTitle('Ảnh bằng chứng'),
        if (_images.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
              for (var i = 0; i < _images.length; i++)
                _ImagePreview(
                  bytes: _images[i].bytes,
                  onRemove:
                      _busy ? null : () => setState(() => _images.removeAt(i)),
                ),
            ]),
          ),
        OutlinedButton.icon(
            onPressed:
                _busy || _images.length >= _maxImages ? null : _pickImages,
            icon: const Icon(AppIcons.addPhoto),
            label: Text(_images.isEmpty
                ? 'Thêm ảnh bằng chứng (tối đa $_maxImages)'
                : 'Thêm ảnh · ${_images.length}/$_maxImages')),
        const SizedBox(height: AppSpacing.xs),
        FilledButton(
          onPressed: _busy || handling == null || capacity == 0
              ? null
              : () => _submit(order, parts,
                  reason: reason,
                  version: tree.version,
                  handling: handling.code,
                  settlementMethod: settlement),
          child: Text(_busy ? 'Đang gửi...' : 'Gửi yêu cầu'),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(maxEvidenceImagesProvider); // keeps _maxImages current
    return UnsavedGuard(
        isDirty: () =>
            _cartons.isNotEmpty ||
            _enteredQuantities.isNotEmpty ||
            _images.isNotEmpty ||
            _reasonCode != null ||
            _note.text.trim().isNotEmpty,
        busy: _busy,
        watch: [_note],
        child: AppScaffold(
            appBar: AppHeader(title: const Text('Tạo yêu cầu')),
            body: AsyncBody<OrderListResult>(
                value: ref.watch(complaintOrdersProvider),
                onRetry: () => ref.invalidate(complaintOrdersProvider),
                builder: (result) {
                  // The list API returns summaries. Receipt targets supply the actual SKU/batch/shipment.
                  bool eligibleForComplaint(Order order) =>
                      order.code.isNotEmpty &&
                      const [
                        OrderStatus.issued,
                        OrderStatus.delivering,
                        OrderStatus.delivered,
                        OrderStatus.completed
                      ].contains(order.status);
                  final eligible =
                      result.orders.where(eligibleForComplaint).toList();
                  final matches = eligible.where((order) =>
                      order.code == _orderCode || order.id == _orderCode);
                  final requestedOrder = _orderCode;
                  final linkedOrder = matches.isEmpty && requestedOrder != null
                      ? ref
                          .watch(orderDetailProvider(requestedOrder))
                          .valueOrNull
                      : null;
                  if (linkedOrder != null &&
                      eligibleForComplaint(linkedOrder)) {
                    eligible.insert(0, linkedOrder);
                  }
                  final order = matches.firstOrNull;
                  return ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 32),
                      children: [
                        const SectionTitle('Thông tin yêu cầu'),
                        AppCard(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: AppSpacing.s10,
                                children: [
                              DropdownButtonFormField<String>(
                                  isExpanded: true,
                                  initialValue: _requestType,
                                  decoration: const InputDecoration(
                                      labelText: 'Loại yêu cầu'),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'Complaint',
                                        child: Text('Khiếu nại đơn hàng')),
                                    DropdownMenuItem(
                                        value: 'Return',
                                        child: Text('Trả hàng')),
                                    DropdownMenuItem(
                                        value: 'DamagedCollection',
                                        child: Text('Thu hồi hàng hỏng'))
                                  ],
                                  onChanged: _busy
                                      ? null
                                      : (v) => setState(() {
                                            _requestType = v!;
                                            _selectReason(null);
                                          })),
                              AbsorbPointer(
                                  absorbing: _busy,
                                  child: SearchPickerField<String>(
                                      key: ValueKey(_orderCode),
                                      label: 'Đơn đã giao / đang nhận hàng',
                                      searchHint: 'Tìm theo mã đơn hàng',
                                      options: [
                                        for (final o in eligible) o.code
                                      ],
                                      labelOf: (code) => code,
                                      initialValue: order?.code,
                                      onChanged: (v) => setState(() {
                                            _orderCode = v;
                                            _shipmentId = null;
                                            _labelCode = null;
                                            _selectReason(null);
                                          }))),
                              if (eligible.isEmpty)
                                const Text('Chưa có đơn đã giao để khiếu nại.',
                                    style: AppText.muted),
                            ])),
                        if (order != null) ...[
                          const SectionTitle('Chi tiết yêu cầu'),
                          AppCard(
                              child: ref
                                  .watch(complaintTargetsProvider(order.id))
                                  .when(
                                      loading: () =>
                                          const LinearProgressIndicator(),
                                      error: (e, s) => TextButton(
                                          onPressed: () => ref.invalidate(
                                              complaintTargetsProvider(
                                                  order.id)),
                                          child: const Text(
                                              'Không tải được phần hàng. Thử lại')),
                                      data: (targets) {
                                        final shipments =
                                            <String, List<ComplaintTarget>>{};
                                        for (final target in targets) {
                                          (shipments[target.shipmentId] ??= [])
                                              .add(target);
                                        }
                                        final shipmentId = _shipmentId ??
                                            (shipments.length == 1
                                                ? shipments.keys.single
                                                : null);
                                        final shipmentParts =
                                            shipments[shipmentId];
                                        final labels = {
                                          for (final part in shipmentParts ??
                                              <ComplaintTarget>[])
                                            if (part.isRedelivery)
                                              part.labelCode: part.batchCode
                                        };
                                        final selectedLabel =
                                            labels.containsKey(_labelCode)
                                                ? _labelCode
                                                : labels.length == 1
                                                    ? labels.keys.single
                                                    : null;
                                        final parts = labels.isEmpty
                                            ? shipmentParts
                                            : shipmentParts
                                                ?.where((part) =>
                                                    part.labelCode ==
                                                    selectedLabel)
                                                .toList();
                                        return Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            spacing: AppSpacing.s10,
                                            children: [
                                              if (targets.isEmpty)
                                                const Padding(
                                                    padding: EdgeInsets.all(
                                                        AppSpacing.md),
                                                    child: Text(
                                                        'Không còn phần hàng trong hạn gửi yêu cầu.')),
                                              DropdownButtonFormField<String>(
                                                  key: ValueKey(
                                                      '${order.id}:$shipmentId'),
                                                  initialValue: shipmentParts ==
                                                          null
                                                      ? null
                                                      : shipmentId,
                                                  isExpanded: true,
                                                  decoration:
                                                      const InputDecoration(
                                                          labelText:
                                                              'Chuyến giao'),
                                                  items: shipments.entries
                                                      .map((e) => DropdownMenuItem(
                                                          value: e.key,
                                                          child: Text(
                                                              e.value.first
                                                                  .shipmentCode,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis)))
                                                      .toList(),
                                                  onChanged: _busy
                                                      ? null
                                                      : (v) => setState(() {
                                                            _shipmentId = v;
                                                            _clearSelection();
                                                            _labelCode = null;
                                                          })),
                                              if (labels.isNotEmpty)
                                                DropdownButtonFormField<String>(
                                                  key: ValueKey(
                                                      'label:$shipmentId:$selectedLabel'),
                                                  initialValue: selectedLabel,
                                                  isExpanded: true,
                                                  decoration:
                                                      const InputDecoration(
                                                          labelText:
                                                              'Tem thùng'),
                                                  items: labels.entries
                                                      .map((entry) =>
                                                          DropdownMenuItem(
                                                            value: entry.key,
                                                            child: Text(
                                                                '${entry.key} · ${entry.value}',
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis),
                                                          ))
                                                      .toList(),
                                                  onChanged: _busy
                                                      ? null
                                                      : (value) => setState(() {
                                                            _clearSelection();
                                                            _labelCode = value;
                                                          }),
                                                ),
                                              if (parts != null &&
                                                  parts.isNotEmpty)
                                                ..._requestFields(order, parts),
                                            ]);
                                      })),
                        ],
                      ]);
                })));
  }
}

class _PickedImage {
  const _PickedImage(this.file, this.bytes);
  final XFile file;
  final Uint8List bytes;
}

/// Local preview of a picked image with a remove button.
class _ImagePreview extends StatelessWidget {
  const _ImagePreview({required this.bytes, required this.onRemove});
  final Uint8List bytes;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Stack(children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.memory(bytes, width: 84, height: 84, fit: BoxFit.cover),
        ),
        Positioned(
          top: 2,
          right: 2,
          child: InkWell(
            onTap: onRemove,
            child: Container(
              decoration: const BoxDecoration(
                  color: Colors.black54, shape: BoxShape.circle),
              padding: const EdgeInsets.all(3),
              child: const Icon(AppIcons.close,
                  size: AppIconSize.small, color: Colors.white),
            ),
          ),
        ),
      ]);
}
