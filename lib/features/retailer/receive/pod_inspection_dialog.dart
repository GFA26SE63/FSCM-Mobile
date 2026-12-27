import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:uuid/uuid.dart';
import 'package:fscm_mobile/data/models/delivery_shipment.dart';
import 'package:fscm_mobile/data/models/pod_inspection.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';

class PodInspectionDialog extends StatefulWidget {
  const PodInspectionDialog(
      {super.key,
      required this.shipment,
      required this.options,
      required this.scanned,
      required this.camera,
      this.draft,
      this.maxPhotos = 5});
  final int maxPhotos;
  final DeliveryShipment shipment;
  final ReceiptOptions options;
  final Set<String> scanned;
  final MobileScannerController camera;
  final PodDraft? draft;
  @override
  State<PodInspectionDialog> createState() => _PodInspectionDialogState();
}

class _PodInspectionDialogState extends State<PodInspectionDialog> {
  final _reason = TextEditingController();
  final _missing = <String, TextEditingController>{};
  final _damaged = <String>{}, _present = <String>{};
  final _photos = <PodPhoto>[];
  String _kind = 'Both';
  String? _custody, _error, _lastScan;
  bool _scanner = false, _busy = false;
  Iterable<String> get _skus => widget.shipment.lines.map((l) => l.sku).toSet();
  int expected(String sku) => widget.options.cartons
      .where((c) => c.sku == sku)
      .fold(0, (n, c) => n + c.quantity);
  int received(String sku) => widget.options.cartons
      .where((c) => c.sku == sku && _present.contains(c.code))
      .fold(0, (n, c) => n + c.quantity);

  @override
  void initState() {
    super.initState();
    _present.addAll(widget.scanned);
    _damaged
        .addAll((widget.draft?.damagedCodes ?? []).where(_present.contains));
    _photos.addAll(widget.draft?.photos ?? []);
    _reason.text = widget.draft?.reason ?? '';
    _custody = widget.draft?.custody;
    for (final sku in _skus) {
      _missing[sku] =
          TextEditingController(text: '${expected(sku) - received(sku)}');
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    for (final c in _missing.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _scan(String raw) {
    final code = raw.trim().toUpperCase();
    final matches = widget.options.cartons.where((c) => c.code == code);
    if (matches.length != 1 || matches.single.quantity != 1) {
      setState(
          () => _error = 'CID phải thuộc chuyến này và tương ứng một thùng.');
      return;
    }
    if (_damaged.contains(code)) {
      setState(() => _error = 'Thùng này đã được đánh dấu hỏng.');
      return;
    }
    setState(() {
      _damaged.add(code);
      _present.add(code);
      _lastScan = code;
      _error = null;
      final sku = matches.single.sku;
      _missing[sku]!.text = '${expected(sku) - received(sku)}';
      if (_kind == 'Shortage') _kind = 'Both';
    });
  }

  Future<void> _pick() async {
    setState(() => _busy = true);
    try {
      final room = widget.maxPhotos - _photos.length;
      // pickMultiImage rejects a limit below 2, so the last slot uses pickImage.
      final files = room == 1
          ? [
              await ImagePicker().pickImage(
                  source: ImageSource.gallery, imageQuality: 75, maxWidth: 1600)
            ].nonNulls.toList()
          : await ImagePicker()
              .pickMultiImage(limit: room, imageQuality: 75, maxWidth: 1600);
      final added = <PodPhoto>[];
      for (final file in files.take(room)) {
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
          throw const FormatException(
              'Mỗi ảnh phải có dữ liệu và không quá 10 MB.');
        }
        final name = file.name.toLowerCase();
        final type = file.mimeType ??
            (name.endsWith('.png')
                ? 'image/png'
                : name.endsWith('.webp')
                    ? 'image/webp'
                    : 'image/jpeg');
        added.add(PodPhoto(file.name, type, bytes));
      }
      // The server caps one POD upload at 53 MB, whatever the photo count.
      final total =
          [..._photos, ...added].fold(0, (n, p) => n + p.bytes.length);
      if (total > 50 * 1024 * 1024) {
        if (mounted) {
          setState(() => _error = 'Tổng dung lượng ảnh không được quá 50 MB.');
        }
        return;
      }
      if (mounted) setState(() => _photos.addAll(added));
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Chưa chọn được ảnh. Dùng JPG, PNG hoặc WebP, tối đa 10 MB/ảnh.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save() {
    String? problem;
    for (final sku in _skus) {
      final value = int.tryParse(_missing[sku]!.text.trim());
      if (value == null ||
          value < 0 ||
          value != expected(sku) - received(sku)) {
        problem =
            '$sku: số thiếu phải khớp phần chưa quét. Quét đủ thùng thực có ở màn nhận hàng trước khi lưu.';
        break;
      }
    }
    final missing = _skus.fold<int>(0, (n, s) => n + expected(s) - received(s));
    if (_kind == 'Damaged' && missing > 0) {
      problem =
          'Vẫn còn thùng chưa quét. Chọn Cả hai nếu thực tế có thiếu, hoặc quay lại quét tiếp.';
    }
    if (_kind == 'Shortage' && _damaged.isNotEmpty) {
      problem = 'Chọn Cả hai để giữ thông tin thùng hỏng.';
    }
    if (_damaged.isNotEmpty && (_custody == null || _photos.isEmpty)) {
      problem =
          'Hàng hỏng cần chọn nơi giữ hàng và ít nhất một ảnh bằng chứng.';
    }
    if ((missing > 0 || _damaged.isNotEmpty) && _reason.text.trim().isEmpty) {
      problem = 'Nhập lý do / tình trạng hàng.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final codes = _present.toList()..sort();
    final damaged = _damaged.toList()..sort();
    Navigator.pop(
        context,
        PodDraft(
            operationKey: const Uuid().v4(),
            photos: List.of(_photos),
            body: {
              'qrCodes': codes,
              'expectedVersion': widget.shipment.version,
              'note': 'Nhà bán lẻ xác nhận kết quả kiểm hàng POD.',
              'inspection': {
                'damagedQrCodes': damaged,
                'goodsCustody': _damaged.isEmpty ? null : _custody,
                'reason': _reason.text.trim()
              },
              'lines': [
                for (final line in widget.shipment.lines)
                  {
                    'orderLineId': line.orderLineId,
                    'batchId': line.batchId,
                    'receivedQuantity': widget.options.cartons
                        .where((c) =>
                            c.lineId == line.orderLineId &&
                            c.batchId == line.batchId &&
                            _present.contains(c.code))
                        .fold<int>(0, (n, c) => n + c.quantity),
                    'damagedQuantity': widget.options.cartons
                        .where((c) =>
                            c.lineId == line.orderLineId &&
                            c.batchId == line.batchId &&
                            _damaged.contains(c.code))
                        .fold<int>(0, (n, c) => n + c.quantity),
                  }
              ],
            }));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.all(12),
        title: const Text('Kiểm hàng POD'),
        content: SizedBox(
            width: 520,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(widget.shipment.code),
                  const InfoBanner(
                      text:
                          'Lưu kết quả chỉ lưu bản nháp trên máy. Xem lại số đạt rồi xác nhận ở màn nhận hàng.'),
                  DropdownButtonFormField<String>(
                      initialValue: _kind,
                      isExpanded: true,
                      decoration:
                          const InputDecoration(labelText: 'Loại vấn đề'),
                      items: const [
                        DropdownMenuItem(
                            value: 'Shortage', child: Text('Thiếu hàng')),
                        DropdownMenuItem(
                            value: 'Damaged', child: Text('Hàng hỏng')),
                        DropdownMenuItem(value: 'Both', child: Text('Cả hai'))
                      ],
                      onChanged:
                          _busy ? null : (v) => setState(() => _kind = v!)),
                  for (final sku in _skus)
                    Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: TextField(
                            controller: _missing[sku],
                            enabled: !_busy,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                                labelText: '$sku · Số thùng thiếu',
                                helperText:
                                    'Dự kiến ${expected(sku)}, đã kiểm ${received(sku)} thùng. Không quét thùng vắng mặt.'))),
                  if (_kind != 'Shortage') ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () => setState(() => _scanner = !_scanner),
                        icon: const Icon(AppIcons.scan),
                        label: Text(_scanner
                            ? 'Đóng máy quét hàng hỏng'
                            : 'Quét CID hàng hỏng')),
                    if (_scanner)
                      QrScanView(
                          controller: widget.camera,
                          onCode: _scan,
                          hint: 'Quét CID thùng hỏng',
                          height: 200),
                    DropdownButtonFormField<String>(
                        key: ValueKey(_damaged.join(',')),
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'QR khó đọc: chọn CID đúng chuyến'),
                        items: [
                          for (final c in widget.options.cartons.where((c) =>
                              c.quantity == 1 && !_damaged.contains(c.code)))
                            DropdownMenuItem(
                                value: c.code,
                                child: Text('${c.sku} · ${c.code}',
                                    overflow: TextOverflow.ellipsis))
                        ],
                        onChanged: _busy
                            ? null
                            : (v) {
                                if (v != null) _scan(v);
                              }),
                  ],
                  if (_lastScan != null)
                    InfoBanner(
                        text: 'Đã ghi nhận thùng hỏng $_lastScan.',
                        tone: StatusTone.success),
                  for (final c in _damaged)
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(c),
                        subtitle: const Text('Hỏng, từ chối chấp nhận'),
                        trailing: IconButton(
                            tooltip: 'Bỏ đánh dấu hỏng',
                            onPressed: _busy
                                ? null
                                : () => setState(() {
                                      _damaged.remove(c);
                                      _lastScan = null;
                                    }),
                            icon: const Icon(AppIcons.close))),
                  if (_damaged.isNotEmpty)
                    DropdownButtonFormField<String>(
                        initialValue: _custody,
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Nơi giữ hàng hỏng'),
                        items: const [
                          DropdownMenuItem(
                              value: 'Driver', child: Text('Bên giao mang về')),
                          DropdownMenuItem(
                              value: 'Retailer',
                              child: Text('Tạm giữ tại nhà bán lẻ'))
                        ],
                        onChanged:
                            _busy ? null : (v) => setState(() => _custody = v)),
                  TextField(
                      controller: _reason,
                      enabled: !_busy,
                      maxLength: 1000,
                      maxLines: 3,
                      decoration: const InputDecoration(
                          labelText: 'Lý do / tình trạng hàng')),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (var i = 0; i < _photos.length; i++)
                      Stack(children: [
                        Image.memory(_photos[i].bytes,
                            width: 90, height: 90, fit: BoxFit.cover),
                        Positioned(
                            right: 0,
                            child: IconButton.filledTonal(
                                tooltip: 'Bỏ ảnh',
                                onPressed: _busy
                                    ? null
                                    : () => setState(() => _photos.removeAt(i)),
                                icon: const Icon(AppIcons.close,
                                    size: AppIconSize.medium)))
                      ])
                  ]),
                  OutlinedButton.icon(
                      onPressed: _busy || _photos.length >= widget.maxPhotos
                          ? null
                          : _pick,
                      icon: const Icon(AppIcons.pickImage),
                      label: Text(
                          'Thêm ảnh (${_photos.length}/${widget.maxPhotos})')),
                  if (_error != null)
                    InfoBanner(text: _error!, tone: StatusTone.danger),
                ])),
        actions: [
          TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('Quay lại')),
          FilledButton(
              onPressed: _busy ? null : _save,
              child: const Text('Lưu kết quả kiểm hàng'))
        ],
      );
}
