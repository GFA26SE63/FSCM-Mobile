import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/data/models/complaint.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/order.dart';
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
  String? _orderCode, _sku, _labelCode, _shipmentId;
  String _issueType = 'Shortage';
  String _requestType = 'Complaint', _settlement = 'DebtOffset';
  bool _collect = false;
  final _actual = TextEditingController(), _note = TextEditingController();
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
    _actual.dispose();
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

  /// Most cartons one submission may carry for this SKU across its batches.
  int _capacityOf(List<ComplaintTarget> parts) => parts.fold(
      0,
      (sum, t) =>
          sum +
          complaintCapacity(t,
              shortage: _shortage, returnsGoods: _returnsGoods));

  void _refreshAfterSend(Order order) {
    ref.invalidate(complaintsProvider);
    ref.invalidate(complaintTargetsProvider(order.id));
  }

  Future<void> _submit(
      Order order, List<ComplaintTarget> parts, String settlementMethod) async {
    if (_busy) return;
    final entered = int.tryParse(_actual.text.trim()) ?? 0;
    // The retailer picks only the SKU; batches are attached here, one request
    // per batch part because the server binds each request to one allocation.
    final split = splitComplaint(parts, entered,
        shortage: _shortage, returnsGoods: _returnsGoods);
    if (split == null) {
      final capacity = _capacityOf(parts);
      showAppSnack(
          context,
          capacity == 0
              ? (_shortage
                  ? 'Sản phẩm này không có thùng thiếu theo ghi nhận nhận hàng.'
                  : 'Sản phẩm này không còn thùng được yêu cầu.')
              : 'Số thùng không hợp lệ. Tối đa $capacity thùng cho sản phẩm này.',
          error: true);
      return;
    }
    if (_requestType != 'Complaint' && _note.text.trim().isEmpty) {
      showAppSnack(context, 'Vui lòng ghi rõ lý do trả/thu hồi hàng.',
          error: true);
      return;
    }
    setState(() => _busy = true);
    final codes = <String>[];
    var sent = 0, failedImages = 0;
    try {
      for (final part in split) {
        final target = part.target;
        // A Complaint sends the usable count the Backend expects as actualQty.
        final result = await ref.read(loyaltyRepositoryProvider).complain(
            NewComplaint(
                orderCode: order.code,
                sku: target.sku,
                labelCode: target.labelCode,
                actualQty: _requestType == 'Complaint'
                    ? target.expectedQuantity - part.quantity
                    : part.quantity,
                issueType: _issueType,
                note: _note.text.trim(),
                requestType: _requestType,
                settlementMethod: settlementMethod,
                affectedQuantity:
                    _requestType == 'Complaint' ? null : part.quantity,
                requiresCollection:
                    _requestType == 'DamagedCollection' || _collect,
                shipmentId: target.shipmentId,
                allocationId: target.allocationId));
        codes.add(result.code);
        sent += part.quantity;
        // The claim exists once created; images are attached to each request.
        for (final image in _images) {
          try {
            await ref.read(loyaltyRepositoryProvider).addComplaintEvidence(
                result.id, image.file.path,
                bytes: image.bytes, fileName: image.file.name);
          } on ApiException {
            failedImages++;
          }
        }
      }
      _refreshAfterSend(order);
      if (!mounted) return;
      showAppSnack(
          context,
          failedImages == 0
              ? 'Đã gửi yêu cầu ${codes.join(', ')}.'
              : 'Đã gửi yêu cầu ${codes.join(', ')} nhưng $failedImages ảnh chưa tải lên được. Hãy bổ sung ảnh trong danh sách yêu cầu.',
          error: failedImages > 0);
      context.pop();
    } on ApiException catch (e) {
      if (codes.isNotEmpty) _refreshAfterSend(order);
      if (!mounted) return;
      if (codes.isEmpty) {
        showAppSnack(context, e.message, error: true);
      } else {
        // Earlier requests already exist; leave only the unsent cartons to retry.
        _actual.text = '${entered - sent}';
        showAppSnack(
            context,
            'Đã gửi ${codes.join(', ')} ($sent thùng). '
            'Chưa gửi ${entered - sent} thùng: ${e.message}',
            error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Tạo yêu cầu')),
      body: AsyncBody<OrderListResult>(
          value: ref.watch(ordersProvider),
          onRetry: () => ref.invalidate(ordersProvider),
          builder: (result) {
            // The list API returns summaries. Receipt targets supply the actual SKU/batch/shipment.
            final eligible = result.orders
                .where((o) =>
                    o.code.isNotEmpty &&
                    [
                      OrderStatus.issued,
                      OrderStatus.delivering,
                      OrderStatus.delivered,
                      OrderStatus.completed
                    ].contains(o.status))
                .toList();
            final matches = eligible
                .where((o) => o.code == _orderCode || o.id == _orderCode);
            final order = matches.isEmpty ? null : matches.first;
            // The server calculates the split using the collected amount when settling.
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
                                      _actual.clear();
                                      if (v != 'Complaint') {
                                        _issueType = 'Damaged';
                                      }
                                    })),
                        DropdownButtonFormField<String>(
                            isExpanded: true,
                            key: ValueKey(_orderCode),
                            initialValue: order?.code,
                            decoration: const InputDecoration(
                                labelText: 'Đơn đã giao / đang nhận hàng'),
                            items: eligible
                                .map((o) => DropdownMenuItem(
                                    value: o.code, child: Text(o.code)))
                                .toList(),
                            onChanged: _busy
                                ? null
                                : (v) => setState(() {
                                      _orderCode = v;
                                      _shipmentId = null;
                                      _labelCode = null;
                                      _sku = null;
                                      _actual.clear();
                                    })),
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
                                data: (allTargets) {
                                  final shipments = {
                                    for (final target in allTargets)
                                      target.shipmentId: target.shipmentCode
                                  };
                                  final shipmentId = _shipmentId ??
                                      (shipments.length == 1
                                          ? shipments.keys.single
                                          : null);
                                  final targets = shipmentId == null
                                      ? allTargets
                                      : allTargets
                                          .where((target) =>
                                              target.shipmentId == shipmentId)
                                          .toList();
                                  // One choice per SKU; its batch parts are
                                  // attached on submit (see complaint_split).
                                  final skus =
                                      <String, List<ComplaintTarget>>{};
                                  for (final t in targets) {
                                    (skus[t.sku] ??= []).add(t);
                                  }
                                  final sku = _sku ??
                                      (shipmentId != null && targets.isNotEmpty
                                          ? targets.first.sku
                                          : null);
                                  final skuParts = skus[sku];
                                  final chooseLabel = shipmentId != null &&
                                      (skuParts?.any((target) =>
                                              target.isRedelivery) ??
                                          false);
                                  final labels = <String, ComplaintTarget>{
                                    for (final part
                                        in skuParts ?? <ComplaintTarget>[])
                                      part.labelCode: part,
                                  };
                                  final selectedLabel =
                                      labels.containsKey(_labelCode)
                                          ? _labelCode
                                          : labels.length == 1
                                              ? labels.keys.single
                                              : null;
                                  final parts = chooseLabel
                                      ? skuParts
                                          ?.where((target) =>
                                              target.labelCode == selectedLabel)
                                          .toList()
                                      : skuParts;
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
                                        if (shipments.length > 1 &&
                                            (_shipmentId == null ||
                                                widget.initialShipmentId ==
                                                    null))
                                          DropdownButtonFormField<String>(
                                            initialValue: shipmentId,
                                            decoration: const InputDecoration(
                                                labelText: 'Phần giao'),
                                            items: shipments.entries
                                                .map((entry) =>
                                                    DropdownMenuItem(
                                                        value: entry.key,
                                                        child:
                                                            Text(entry.value)))
                                                .toList(),
                                            onChanged: _busy
                                                ? null
                                                : (value) => setState(() {
                                                      _shipmentId = value;
                                                      _sku = null;
                                                      _labelCode = null;
                                                      _actual.clear();
                                                    }),
                                          ),
                                        if (shipments.length < 2 ||
                                            shipmentId != null)
                                          DropdownButtonFormField<String>(
                                              key: ValueKey(
                                                  '${order.id}:$shipmentId:$_sku'),
                                              initialValue:
                                                  skuParts == null ? null : sku,
                                              isExpanded: true,
                                              decoration: const InputDecoration(
                                                  labelText: 'Sản phẩm'),
                                              items: skus.entries
                                                  .map((e) => DropdownMenuItem(
                                                      value: e.key,
                                                      child: Text(
                                                          '${e.key} · ${e.value.first.productName}',
                                                          overflow: TextOverflow
                                                              .ellipsis)))
                                                  .toList(),
                                              onChanged: _busy
                                                  ? null
                                                  : (v) => setState(() {
                                                        _sku = v;
                                                        _labelCode = null;
                                                        _actual.clear();
                                                      })),
                                        if (chooseLabel)
                                          DropdownButtonFormField<String>(
                                            key: ValueKey(
                                                'label:$shipmentId:$sku:$selectedLabel'),
                                            initialValue: selectedLabel,
                                            isExpanded: true,
                                            decoration: const InputDecoration(
                                                labelText: 'Tem thùng'),
                                            items: labels.entries
                                                .map(
                                                    (entry) => DropdownMenuItem(
                                                          value: entry.key,
                                                          child: Text(
                                                              '${entry.key} · ${entry.value.batchCode}',
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis),
                                                        ))
                                                .toList(),
                                            onChanged: _busy
                                                ? null
                                                : (value) => setState(() {
                                                      _labelCode = value;
                                                      _actual.clear();
                                                    }),
                                          ),
                                        if (parts != null &&
                                            parts.isNotEmpty) ...[
                                          InfoBanner(
                                              icon: Icons.inventory_2_outlined,
                                              text: [
                                                parts.first.productName,
                                                'Giao ${parts.fold<int>(0, (n, t) => n + t.expectedQuantity)} thùng'
                                                    '${_shortage ? ' · thiếu ${parts.fold<int>(0, (n, t) => n + shortfallOf(t))} thùng theo ghi nhận nhận hàng' : ''}',
                                                'Tối đa ${_capacityOf(parts)} thùng cho yêu cầu này',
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
                                                          if (_issueType ==
                                                              'Shortage') {
                                                            _collect = false;
                                                          }
                                                        })),
                                          const SectionTitle(
                                              'Phương án mong muốn'),
                                          DropdownButtonFormField<String>(
                                              isExpanded: true,
                                              key: ValueKey(
                                                  'settlement:$_requestType:$effectiveSettlement'),
                                              initialValue: effectiveSettlement,
                                              decoration: const InputDecoration(
                                                  labelText:
                                                      'Phương án mong muốn'),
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
                                                    : (v) => setState(() =>
                                                        _collect = v ?? false)),
                                          const InfoBanner(
                                              text:
                                                  'Khi duyệt, hệ thống giảm khoản chưa thu và tạo phiếu hoàn cho phần đã thu thừa. Yêu cầu nhận trả hoặc thu hồi chờ kho xác nhận.'),
                                          const SectionTitle(
                                              'Số lượng và mô tả'),
                                          TextField(
                                              key: const ValueKey(
                                                  'complaint_affected_quantity'),
                                              controller: _actual,
                                              keyboardType:
                                                  TextInputType.number,
                                              decoration: InputDecoration(
                                                  labelText: _requestType !=
                                                          'Complaint'
                                                      ? 'Số thùng yêu cầu trả / thu hồi'
                                                      : _issueType == 'Damaged'
                                                          ? 'Số thùng bị hỏng'
                                                          : 'Số thùng bị thiếu')),
                                          TextField(
                                              controller: _note,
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
