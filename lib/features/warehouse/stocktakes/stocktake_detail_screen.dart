import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/data/models/stocktake.dart';
import 'package:fscm_mobile/data/remote/stocktakes_api.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';
import 'stocktake_counts.dart';
import 'stocktakes_screen.dart';

class StocktakeDetailScreen extends ConsumerStatefulWidget {
  const StocktakeDetailScreen({super.key, required this.stocktakeId});
  final String stocktakeId;
  @override
  ConsumerState<StocktakeDetailScreen> createState() =>
      _StocktakeDetailScreenState();
}

class _StocktakeDetailScreenState extends ConsumerState<StocktakeDetailScreen> {
  Stocktake? _doc;
  StocktakeCounts? _counts;
  final _quantities = <String, TextEditingController>{};
  final _reasons = <String, TextEditingController>{};
  String? _error;
  bool _busy = false, _loading = true, _blocked = false;
  bool _can(String action) =>
      ref.read(currentUserProvider)?.hasPermission('api:Stocktakes.$action') ==
      true;
  bool get _editable =>
      _doc?.status == 'Draft' &&
      _can('SaveCounts') &&
      !_busy &&
      !_blocked &&
      _doc?.stale == false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  void _disposeFields() {
    for (final controller in [..._quantities.values, ..._reasons.values]) {
      controller.dispose();
    }
    _quantities.clear();
    _reasons.clear();
  }

  @override
  void dispose() {
    _disposeFields();
    super.dispose();
  }

  void _accept(Stocktake doc) {
    _disposeFields();
    _doc = doc;
    _counts = StocktakeCounts(doc.lines);
    _blocked = false;
    for (final line in doc.lines) {
      _quantities[line.id] =
          TextEditingController(text: _counts!.edits[line.id]!.quantity);
      _reasons[line.id] = TextEditingController(text: line.reason);
    }
  }

  Future<bool> _confirm(String title, String message, String button) async =>
      await showDialog<bool>(
          context: context,
          builder: (c) =>
              AlertDialog(title: Text(title), content: Text(message), actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Quay lại')),
                FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(button)),
              ])) ??
      false;
  Future<void> _load() async {
    if (!mounted || _busy) return;
    if (_counts?.dirty == true &&
        !await _confirm(
            'Bỏ kết quả chưa lưu?',
            'Tải lại phiếu sẽ thay kết quả đang nhập bằng dữ liệu đã lưu trên máy chủ.',
            'Tải lại')) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (!_can('Get')) {
        throw const FormatException(
            'Bạn chưa được cấp quyền xem phiếu kiểm kê.');
      }
      final doc = await ref.read(stocktakesApiProvider).get(widget.stocktakeId);
      if (mounted) setState(() => _accept(doc));
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _failed(Object e) {
    _error = e is ApiException ? e.message : stocktakeError(e);
    // The write may have reached the server. Reload before another write.
    if (e is ApiException &&
        const [
          ApiErrorKind.conflict,
          ApiErrorKind.network,
          ApiErrorKind.timeout,
          ApiErrorKind.server,
          ApiErrorKind.unknown
        ].contains(e.kind)) {
      _blocked = true;
    }
  }

  Future<void> _save() async {
    if (!_editable) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await ref
          .read(stocktakesApiProvider)
          .save(_doc!.id, _doc!.version, _counts!.payload());
      if (mounted) setState(() => _accept(saved));
    } catch (e) {
      if (mounted) setState(() => _failed(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _action(String action) async {
    if (_busy || _blocked) return;
    final submit = action == 'submit';
    final title = submit
        ? 'Gửi duyệt kiểm kê?'
        : action == 'refresh'
            ? 'Chốt lại tồn và đếm lại?'
            : 'Hủy phiếu kiểm kê?';
    final message = submit
        ? 'Gửi kết quả đã lưu cho Admin xét duyệt trên Portal. Tồn kho chưa thay đổi.'
        : action == 'refresh'
            ? 'Tất cả số đếm, lý do và lựa chọn QR sẽ bị xóa. Phiếu trở về Nháp; cần đếm lại mọi lô.'
            : 'Phiếu sẽ kết thúc và không điều chỉnh tồn. Kết quả chưa lưu sẽ bị bỏ.';
    final button = submit
        ? 'Xác nhận gửi duyệt'
        : action == 'refresh'
            ? 'Xác nhận kiểm đếm lại'
            : 'Xác nhận hủy phiếu';
    try {
      if (submit) _counts!.payload(complete: true);
    } catch (e) {
      setState(() => _error = stocktakeError(e));
      return;
    }
    if (!await _confirm(title, message, button) || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      var doc = _doc!;
      if (submit && _counts!.dirty) {
        if (!_can('SaveCounts')) {
          throw const FormatException('Cần lưu kết quả trước khi gửi duyệt.');
        }
        doc = await ref
            .read(stocktakesApiProvider)
            .save(doc.id, doc.version, _counts!.payload(complete: true));
        if (!mounted) return;
        setState(() => _accept(doc));
      }
      final updated = await ref
          .read(stocktakesApiProvider)
          .action(doc.id, action, doc.version);
      if (mounted) setState(() => _accept(updated));
    } catch (e) {
      if (mounted) setState(() => _failed(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _scanCode(String code) {
    try {
      _counts!.scan(code);
      setState(() => _error = null);
    } catch (e) {
      setState(() => _error = stocktakeError(e));
    }
  }

  Future<void> _scanner() async {
    await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (c) => SafeArea(
            child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                    16, 16, 16, MediaQuery.viewInsetsOf(c).bottom + 16),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Quét QR kiểm kê'),
                  QrScanView(onCode: (code) {
                    if (mounted && _editable) {
                      Navigator.pop(c);
                      _scanCode(code);
                    }
                  }),
                ]))));
  }

  Future<void> _leave() async {
    if (_busy) return;
    if (_counts?.dirty == true &&
        !await _confirm(
            'Rời phiếu kiểm kê?',
            'Kết quả chưa lưu sẽ bị mất. Quay lại để lưu trước khi rời phiếu.',
            'Bỏ kết quả và rời phiếu')) {
      return;
    }
    if (mounted) {
      setState(() => _counts?.dirty = false);
      Navigator.of(context).pop();
    }
  }

  Widget _line(StocktakeLine line) {
    final edit = _counts!.edits[line.id]!;
    String actual;
    try {
      actual = _counts!.actual(line)?.toStringAsFixed(0) ?? 'Chưa đếm';
    } catch (_) {
      actual = 'Không hợp lệ';
    }
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${line.batchCode} · ${line.sku}',
                  style: Theme.of(context).textTheme.titleMedium),
              Text('${line.productName}\nHSD: ${line.expirationDate}'),
              Text(
                  'Tồn vật lý: ${line.systemQuantity.toStringAsFixed(0)} · Giữ: ${line.reservedQuantity.toStringAsFixed(0)} · Khóa: ${line.lockedQuantity.toStringAsFixed(0)}'),
              const SizedBox(height: 12),
              if (!line.qrTracked)
                TextFormField(
                    key: ValueKey('quantity-${line.id}'),
                    controller: _quantities[line.id],
                    enabled: _editable,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Thực đếm (thùng nguyên)',
                        helperText: 'Để trống = chưa đếm; 0 = không có hàng'),
                    onChanged: (v) =>
                        setState(() => _counts!.setQuantity(line.id, v))),
              if (line.qrTracked) ...[
                Text('Thực đếm: $actual thùng · ${edit.labelIds.length} QR'),
                if (_editable)
                  Wrap(spacing: 8, children: [
                    TextButton(
                        onPressed: () =>
                            setState(() => _counts!.confirmZero(line.id)),
                        child: const Text('Xác nhận 0 thùng')),
                    TextButton(
                        onPressed: () =>
                            setState(() => _counts!.clearCount(line.id)),
                        child: const Text('Bỏ xác nhận đếm')),
                  ]),
                ExpansionTile(
                    title: Text('Danh sách QR (${line.labels.length})'),
                    children: [
                      for (final label in line.labels)
                        CheckboxListTile(
                            title: Text(label.qrCode),
                            subtitle: Text(
                                '${label.quantity.toStringAsFixed(0)} thùng · ${label.status}${label.recoverable ? ' · Có thể khôi phục' : ''}'),
                            value: edit.labelIds.contains(label.id),
                            onChanged: !_editable
                                ? null
                                : (v) => setState(() => _counts!.toggleLabel(
                                    line.id, label.id, v == true))),
                    ]),
              ],
              TextFormField(
                  controller: _reasons[line.id],
                  enabled: _editable,
                  maxLength: 1000,
                  minLines: 1,
                  maxLines: 3,
                  decoration:
                      const InputDecoration(labelText: 'Lý do chênh lệch'),
                  onChanged: (v) =>
                      setState(() => _counts!.setReason(line.id, v))),
            ])));
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(currentUserProvider);
    final doc = _doc;
    return PopScope(
        canPop: !_busy && _counts?.dirty != true,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _leave();
        },
        child: AppScaffold(
          appBar:
              AppHeader(title: Text(doc?.code ?? 'Phiếu kiểm kê'), actions: [
            IconButton(
                tooltip: 'Tải lại phiếu',
                onPressed: _busy || _loading ? null : _load,
                icon: const Icon(AppIcons.refresh))
          ]),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : LayoutBuilder(
                  builder: (context, constraints) => Column(children: [
                        if (_error != null || _blocked || doc == null)
                          ConstrainedBox(
                              constraints: BoxConstraints(
                                  maxHeight: constraints.maxHeight * .3),
                              child: SingleChildScrollView(
                                  child: Column(children: [
                                if (_error != null)
                                  Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Text(_error!,
                                          style: TextStyle(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .error))),
                                if (_blocked || doc == null)
                                  TextButton(
                                      onPressed: _busy ? null : _load,
                                      child: const Text('Tải lại phiếu')),
                              ]))),
                        Expanded(
                            child: ListView(
                                padding: const EdgeInsets.all(16),
                                children: [
                              if (doc != null) ...[
                                Text(
                                    '${doc.warehouseName} · ${doc.statusLabel}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                                Text(
                                    'Chụp tồn lúc: ${doc.snapshotAt}\nNgười lập: ${doc.createdByName}'),
                                if (doc.note.isNotEmpty)
                                  Text('Ghi chú: ${doc.note}'),
                                if (doc.reviewNote.isNotEmpty)
                                  Text('Ý kiến xét duyệt: ${doc.reviewNote}'),
                                const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 12),
                                    child: Text(
                                        'Đếm tồn vật lý, gồm hàng giữ/khóa. Admin xét duyệt trên Portal; chỉ duyệt mới thay đổi tồn.')),
                                if (doc.stale)
                                  const Text(
                                      'Tồn kho đã thay đổi. Chốt lại tồn và kiểm đếm lại tất cả lô.'),
                                if (doc.status == 'Rejected')
                                  const Text(
                                      'Phiếu bị từ chối. Làm mới và kiểm đếm lại trước khi lưu/gửi.'),
                                if (_editable &&
                                    doc.lines.any((l) => l.qrTracked))
                                  OutlinedButton.icon(
                                      onPressed: _scanner,
                                      icon: const Icon(AppIcons.scan),
                                      label: const Text('Quét / nhập QR')),
                                for (final line in doc.lines) _line(line),
                              ],
                            ])),
                        if (doc != null)
                          ConstrainedBox(
                              constraints: BoxConstraints(
                                  maxHeight: constraints.maxHeight * .4),
                              child: SingleChildScrollView(
                                  child: SafeArea(
                                      top: false,
                                      child: Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              alignment: WrapAlignment.center,
                                              children: [
                                                if (doc.status == 'Draft' &&
                                                    _can('SaveCounts'))
                                                  FilledButton(
                                                      onPressed: _editable
                                                          ? _save
                                                          : null,
                                                      child: const Text(
                                                          'Lưu kiểm đếm')),
                                                if (doc.status == 'Draft' &&
                                                    _can('Submit'))
                                                  FilledButton(
                                                      onPressed: _busy ||
                                                              _blocked ||
                                                              doc.stale
                                                          ? null
                                                          : () =>
                                                              _action('submit'),
                                                      child: const Text(
                                                          'Gửi duyệt')),
                                                if (doc.live && _can('Refresh'))
                                                  OutlinedButton(
                                                      onPressed:
                                                          _busy || _blocked
                                                              ? null
                                                              : () => _action(
                                                                  'refresh'),
                                                      child: const Text(
                                                          'Làm mới và kiểm đếm lại')),
                                                if (doc.live && _can('Cancel'))
                                                  TextButton(
                                                      onPressed: _busy ||
                                                              _blocked
                                                          ? null
                                                          : () =>
                                                              _action('cancel'),
                                                      child: const Text(
                                                          'Hủy phiếu')),
                                                if (_busy)
                                                  const SizedBox(
                                                      width: 20,
                                                      height: 20,
                                                      child:
                                                          CircularProgressIndicator(
                                                              strokeWidth: 2)),
                                              ]))))),
                      ])),
        ));
  }
}
