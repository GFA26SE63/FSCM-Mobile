import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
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
  String _issueType = 'Shortage';
  String _requestType = 'Complaint', _settlement = 'DebtOffset';
  bool _collect = false;
  final _note = TextEditingController();
  bool _busy = false;
  static const int _maxImages = 5;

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
    final picked =
        await ImagePicker().pickMultiImage(imageQuality: 85, limit: room);
    if (picked.isEmpty) return;
    final added = <_PickedImage>[];
    for (final file in picked.take(room)) {
      added.add(_PickedImage(file, await file.readAsBytes()));
    }
    if (!mounted) return;
    setState(() => _images.addAll(added));
  }

  bool get _shortage => _requestType == 'Complaint' && _issueType == 'Shortage';
  bool get _returnsGoods => _requestType != 'Complaint' || _collect;

  void _clearSelection() {
    _cartons.clear();
    _enteredQuantities.clear();
    _showScanner = false;
    _lastScanned = null;
    _selectionVersion++;
  }

  int _capacity(ComplaintTarget target) => complaintCapacity(target,
      shortage: _shortage, returnsGoods: _returnsGoods);

  void _scan(String raw, List<ComplaintTarget> parts) {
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
    if (_cartons.where(part.cartonCodes.contains).length >= _capacity(part)) {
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

  Future<void> _submit(
      Order order, List<ComplaintTarget> parts, String settlementMethod) async {
    if (_busy) return;
    final selection =
        <({ComplaintTarget target, int quantity, List<String> codes})>[];
    for (final target in parts) {
      final entered = _enteredQuantities[target.allocationId]?.trim() ?? '';
      final codes = _shortage
          ? <String>[]
          : _cartons.where(target.cartonCodes.contains).toList()
        ..sort();
      final quantity = (_shortage || target.allowsManualQuantity)
          ? entered.isEmpty
              ? 0
              : int.tryParse(entered)
          : codes.length;
      if (quantity == null || quantity < 0 || quantity > _capacity(target)) {
        showAppSnack(context,
            'Số thùng không hợp lệ cho ${target.sku}. Tối đa ${_capacity(target)} thùng.',
            error: true);
        return;
      }
      if (quantity > 0) {
        selection.add((target: target, quantity: quantity, codes: codes));
      }
    }
    if (selection.isEmpty ||
        (!_shortage &&
            selection.fold<int>(
                    0, (total, line) => total + line.codes.length) !=
                _cartons.length)) {
      showAppSnack(
          context,
          _shortage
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
            issueType: _issueType,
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
        _selectionVersion++;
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

  List<Widget> _affectedFields(List<ComplaintTarget> parts) {
    final quantityTargets = parts.where((part) =>
        (_shortage || part.allowsManualQuantity) && _capacity(part) > 0);
    final canScan = !_shortage &&
        parts.any((part) => part.cartonCodes.isNotEmpty && _capacity(part) > 0);
    if (!canScan && quantityTargets.isEmpty) {
      return [
        InfoBanner(
          text: _shortage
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
            labelText: _shortage
                ? 'Số thùng thiếu · ${part.sku}'
                : 'Số thùng trên tem gộp · ${part.sku}',
            helperText:
                '${part.productName} · Lô ${part.batchCode} · tối đa ${_capacity(part)}',
            helperMaxLines: 3,
          ),
          onChanged: (value) => _enteredQuantities[part.allocationId] = value,
        ),
      if (canScan) ...[
        OutlinedButton.icon(
          onPressed:
              _busy ? null : () => setState(() => _showScanner = !_showScanner),
          icon: const Icon(Icons.qr_code_scanner),
          label: Text(_showScanner ? 'Đóng máy quét' : 'Quét QR thùng'),
        ),
        if (_showScanner && !_busy)
          QrScanView(
              hint: 'Quét QR các thùng thuộc chuyến giao này',
              onCode: (code) => _scan(code, parts)),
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

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Tạo yêu cầu')),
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
            final eligible = result.orders.where(eligibleForComplaint).toList();
            final matches = eligible.where(
                (order) => order.code == _orderCode || order.id == _orderCode);
            final requestedOrder = _orderCode;
            final linkedOrder = matches.isEmpty && requestedOrder != null
                ? ref.watch(orderDetailProvider(requestedOrder)).valueOrNull
                : null;
            if (linkedOrder != null && eligibleForComplaint(linkedOrder)) {
              eligible.insert(0, linkedOrder);
            }
            final order = matches.firstOrNull;
            final lockedSettlement = order == null
                ? null
                : order.payment == PaymentMethod.prepaid
                    ? 'CashRefund'
                    : order.payment == PaymentMethod.credit
                        ? 'DebtOffset'
                        : null;
            final effectiveSettlement = lockedSettlement ?? _settlement;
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
                                  value: 'Return', child: Text('Trả hàng')),
                              DropdownMenuItem(
                                  value: 'DamagedCollection',
                                  child: Text('Thu hồi hàng hỏng'))
                            ],
                            onChanged: _busy
                                ? null
                                : (v) => setState(() {
                                      _requestType = v!;
                                      _collect = v != 'Complaint';
                                      _settlement = 'DebtOffset';
                                      _clearSelection();
                                      if (v != 'Complaint') {
                                        _issueType = 'Damaged';
                                      }
                                    })),
                        AbsorbPointer(
                            absorbing: _busy,
                            child: SearchPickerField<String>(
                                key: ValueKey(_orderCode),
                                label: 'Đơn đã giao / đang nhận hàng',
                                searchHint: 'Tìm theo mã đơn hàng',
                                options: [for (final o in eligible) o.code],
                                labelOf: (code) => code,
                                initialValue: order?.code,
                                onChanged: (v) => setState(() {
                                      _orderCode = v;
                                      _shipmentId = null;
                                      _labelCode = null;
                                      _clearSelection();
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
                                loading: () => const LinearProgressIndicator(),
                                error: (e, s) => TextButton(
                                    onPressed: () => ref.invalidate(
                                        complaintTargetsProvider(order.id)),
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
                                  final shipmentParts = shipments[shipmentId];
                                  final labels = {
                                    for (final part
                                        in shipmentParts ?? <ComplaintTarget>[])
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
                                              part.labelCode == selectedLabel)
                                          .toList();
                                  final deadlines = parts
                                      ?.map((t) => t.claimDeadline)
                                      .whereType<DateTime>()
                                      .toList()
                                    ?..sort();
                                  return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      spacing: AppSpacing.s10,
                                      children: [
                                        if (targets.isEmpty)
                                          const Padding(
                                              padding:
                                                  EdgeInsets.all(AppSpacing.md),
                                              child: Text(
                                                  'Không còn phần hàng trong hạn gửi yêu cầu.')),
                                        DropdownButtonFormField<String>(
                                            key: ValueKey(
                                                '${order.id}:$shipmentId'),
                                            initialValue: shipmentParts == null
                                                ? null
                                                : shipmentId,
                                            isExpanded: true,
                                            decoration: const InputDecoration(
                                                labelText: 'Chuyến giao'),
                                            items: shipments.entries
                                                .map((e) => DropdownMenuItem(
                                                    value: e.key,
                                                    child: Text(
                                                        e.value.first
                                                            .shipmentCode,
                                                        overflow: TextOverflow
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
                                            decoration: const InputDecoration(
                                                labelText: 'Tem thùng'),
                                            items: labels.entries
                                                .map(
                                                    (entry) => DropdownMenuItem(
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
                                            parts.isNotEmpty) ...[
                                          InfoBanner(
                                              icon: Icons.inventory_2_outlined,
                                              text: [
                                                parts.first.shipmentCode,
                                                'Giao ${parts.fold<int>(0, (n, t) => n + t.expectedQuantity)} thùng'
                                                    '${_shortage ? ' · thiếu ${parts.fold<int>(0, (n, t) => n + shortfallOf(t))} thùng theo ghi nhận nhận hàng' : ''}',
                                                'Tối đa ${parts.fold<int>(0, (sum, part) => sum + _capacity(part))} thùng cho yêu cầu này',
                                                'Hạn gửi: ${AppDates.timeDay(deadlines == null || deadlines.isEmpty ? null : deadlines.first)}',
                                              ].join('\n')),
                                          if (_requestType == 'Complaint')
                                            const SectionTitle('Lý do'),
                                          if (_requestType == 'Complaint')
                                            DropdownButtonFormField<String>(
                                                isExpanded: true,
                                                initialValue: _issueType,
                                                items: const [
                                                  DropdownMenuItem(
                                                      value: 'Shortage',
                                                      child:
                                                          Text('Thiếu hàng')),
                                                  DropdownMenuItem(
                                                      value: 'Damaged',
                                                      child: Text(
                                                          'Hàng hỏng / không sử dụng được'))
                                                ],
                                                onChanged: _busy
                                                    ? null
                                                    : (v) => setState(() {
                                                          _issueType =
                                                              v ?? 'Shortage';
                                                          _clearSelection();
                                                          if (_issueType ==
                                                              'Shortage') {
                                                            _collect = false;
                                                          }
                                                        })),
                                          const SectionTitle(
                                              'Hình thức bồi hoàn tài chính'),
                                          DropdownButtonFormField<String>(
                                              isExpanded: true,
                                              key: ValueKey(
                                                  'settlement:$_requestType:$effectiveSettlement'),
                                              initialValue: effectiveSettlement,
                                              decoration: const InputDecoration(
                                                  labelText:
                                                      'Theo thanh toán của đơn'),
                                              items: [
                                                const DropdownMenuItem(
                                                    value: 'DebtOffset',
                                                    child: Text(
                                                        'Cấn trừ công nợ')),
                                                const DropdownMenuItem(
                                                    value: 'CashRefund',
                                                    child: Text('Hoàn tiền')),
                                              ],
                                              onChanged: _busy ||
                                                      lockedSettlement != null
                                                  ? null
                                                  : (v) => setState(
                                                      () => _settlement = v!)),
                                          if (_requestType == 'Return' ||
                                              _requestType == 'Complaint' &&
                                                  _issueType == 'Damaged')
                                            CheckboxListTile(
                                                value: _collect,
                                                title: const Text(
                                                    'Cần công ty đến thu hồi hàng'),
                                                onChanged: _busy
                                                    ? null
                                                    : (v) => setState(() {
                                                          _collect = v ?? false;
                                                        })),
                                          const InfoBanner(
                                              text:
                                                  'Admin xét duyệt phương án xử lý, gồm đổi hàng hoặc bồi hoàn tài chính. Nếu bồi hoàn, hệ thống cấn trừ khoản chưa thu và lập phiếu hoàn phần đã thu thừa. Hàng trả hoặc thu hồi chờ kho kiểm nhận.'),
                                          const SectionTitle(
                                              'Số lượng và mô tả'),
                                          if (_lastScanned != null &&
                                              _cartons.contains(_lastScanned))
                                            InfoBanner(
                                              text:
                                                  'Đã quét thành công thùng $_lastScanned.',
                                              tone: StatusTone.success,
                                              icon: Icons.check_circle_outline,
                                            ),
                                          ..._affectedFields(parts),
                                          TextField(
                                              controller: _note,
                                              enabled: !_busy,
                                              maxLines: 3,
                                              decoration: const InputDecoration(
                                                  labelText:
                                                      'Mô tả thiếu / hư hỏng')),
                                          const SectionTitle('Ảnh bằng chứng'),
                                          if (_images.isNotEmpty)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                  top: AppSpacing.sm),
                                              child: Wrap(
                                                  spacing: 8,
                                                  runSpacing: 8,
                                                  children: <Widget>[
                                                    for (var i = 0;
                                                        i < _images.length;
                                                        i++)
                                                      _ImagePreview(
                                                        bytes: _images[i].bytes,
                                                        onRemove: _busy
                                                            ? null
                                                            : () => setState(
                                                                () => _images
                                                                    .removeAt(
                                                                        i)),
                                                      ),
                                                  ]),
                                            ),
                                          OutlinedButton.icon(
                                              onPressed: _busy ||
                                                      _images.length >=
                                                          _maxImages
                                                  ? null
                                                  : _pickImages,
                                              icon: const Icon(
                                                  Icons.add_a_photo_outlined),
                                              label: Text(_images.isEmpty
                                                  ? 'Thêm ảnh bằng chứng (tối đa $_maxImages)'
                                                  : 'Thêm ảnh · ${_images.length}/$_maxImages')),
                                          const SizedBox(height: AppSpacing.xs),
                                          FilledButton(
                                              onPressed: _busy
                                                  ? null
                                                  : () => _submit(order, parts,
                                                      effectiveSettlement),
                                              child: Text(_busy
                                                  ? 'Đang gửi...'
                                                  : 'Gửi yêu cầu')),
                                        ],
                                      ]);
                                })),
                  ],
                ]);
          }));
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
              child: const Icon(Icons.close, size: 16, color: Colors.white),
            ),
          ),
        ),
      ]);
}
