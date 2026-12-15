import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/data/models/stocktake.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/data/remote/stocktakes_api.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/warehouse_picker_field.dart';
import 'stocktakes_screen.dart';

class StocktakeCreateScreen extends ConsumerStatefulWidget {
  const StocktakeCreateScreen({super.key});
  @override
  ConsumerState<StocktakeCreateScreen> createState() =>
      _StocktakeCreateScreenState();
}

class _StocktakeCreateScreenState extends ConsumerState<StocktakeCreateScreen> {
  final _attempt = StocktakeCreateAttempt();
  final _note = TextEditingController();
  final _selected = <String>{};
  List<StocktakeWarehouse> _warehouses = [];
  List<StocktakeCandidate> _candidates = [];
  String? _warehouse, _error;
  String _search = '';
  bool _loading = true, _busy = false, _uncertain = false;
  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final warehouses = await ref.read(stocktakesApiProvider).warehouses();
      if (mounted) setState(() => _warehouses = warehouses);
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool get _hasData => _selected.isNotEmpty || _note.text.trim().isNotEmpty;

  Future<bool> _confirmWarehouse(String id) async {
    if (_warehouse == null || id == _warehouse || !_hasData) return true;
    return confirmDialog(
      context,
      title: 'Đổi kho kiểm kê?',
      message: 'Các lô đã chọn và ghi chú sẽ được xóa khi đổi kho.',
      confirmLabel: 'Đổi kho',
      cancelLabel: 'Giữ kho hiện tại',
    );
  }

  Future<void> _chooseWarehouse(String value) async {
    setState(() {
      if (_warehouse != value) {
        if (_warehouse != null) _note.clear();
        _warehouse = value;
        _selected.clear();
        _candidates = [];
        _search = '';
      }
      _loading = true;
      _error = null;
    });
    try {
      final candidates =
          await ref.read(stocktakesApiProvider).candidates(value);
      if (!mounted) return;
      final previous = _selected.length;
      setState(() {
        _candidates = candidates;
        _selected.retainAll(candidates.map((c) => c.batchId));
      });
      final removed = previous - _selected.length;
      if (removed > 0) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text('Đã bỏ chọn $removed lô không còn đủ điều kiện kiểm kê.'),
        ));
      }
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _create() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final payload = _attempt.payload(
          warehouseId: _warehouse ?? '',
          batchIds: _selected.toList(),
          note: _note.text);
      final doc = await ref.read(stocktakesApiProvider).create(payload);
      if (mounted) Navigator.of(context).pop(doc.id);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = stocktakeError(e);
          _uncertain = e is ApiException &&
              const [
                ApiErrorKind.network,
                ApiErrorKind.timeout,
                ApiErrorKind.server,
                ApiErrorKind.unknown
              ].contains(e.kind);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _candidates
        .where((c) => '${c.batchCode} ${c.sku} ${c.productName}'
            .toLowerCase()
            .contains(_search))
        .toList();
    return PopScope(
      canPop: !_busy && !_hasData,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _busy || !_hasData) return;
        final leave = await confirmDialog(
          context,
          title: 'Rời phiếu kiểm kê?',
          message: _uncertain
              ? 'Chưa xác định kết quả tạo. Hãy kiểm tra danh sách trước khi lập phiếu khác.'
              : 'Các lô đã chọn và ghi chú chưa lưu sẽ bị mất.',
          confirmLabel: 'Rời phiếu',
          cancelLabel: 'Ở lại',
        );
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
          appBar: AppBar(title: const Text('Tạo phiếu kiểm kê')),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            const Text(
                'Chọn kho và 1–100 lô. Lưu/gửi phiếu chưa điều chỉnh tồn kho.'),
            if (_uncertain)
              const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                      'Chưa xác định kết quả tạo. Giữ nguyên nội dung và bấm Thử tạo lại. Nếu thoát trang, kiểm tra danh sách trước khi lập phiếu khác.')),
            WarehousePickerField(
              warehouseId: _warehouse,
              label: 'Kho kiểm kê',
              warehouses: {
                for (final w in _warehouses) w.id: '${w.code} · ${w.name}'
              },
              enabled: !_busy && !_loading && !_uncertain,
              allowAll: false,
              confirmChange: _confirmWarehouse,
              onChanged: _chooseWarehouse,
            ),
            TextField(
                controller: _note,
                onChanged: (_) => setState(() {}),
                enabled: !_busy && !_uncertain,
                maxLength: 1000,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Ghi chú')),
            TextField(
                key: ValueKey(_warehouse),
                onChanged: (v) =>
                    setState(() => _search = v.trim().toLowerCase()),
                decoration: const InputDecoration(
                    labelText: 'Tìm lô', prefixIcon: Icon(Icons.search))),
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('Đã chọn ${_selected.length}/100 lô')),
            if (_loading) const Center(child: CircularProgressIndicator()),
            if (!_loading &&
                _warehouse != null &&
                _candidates.isEmpty &&
                _error == null)
              const Text('Không có lô đủ điều kiện kiểm kê.'),
            if (!_loading && _candidates.isNotEmpty && filtered.isEmpty)
              const Text('Không tìm thấy lô khớp với từ khóa.'),
            for (final c in filtered)
              CheckboxListTile(
                  value: _selected.contains(c.batchId),
                  title: Text('${c.batchCode} · ${c.sku}'),
                  subtitle: Text(
                      '${c.productName}\nHSD: ${c.expirationDate}\nVật lý: ${c.physicalQuantity.toStringAsFixed(0)} · Giữ: ${c.reservedQuantity.toStringAsFixed(0)} · Khóa: ${c.lockedQuantity.toStringAsFixed(0)}\n${c.qrTracked ? 'Đếm theo QR' : 'Nhập số thùng'}'),
                  onChanged: _busy ||
                          _loading ||
                          _uncertain ||
                          (!_selected.contains(c.batchId) &&
                              _selected.length >= 100)
                      ? null
                      : (value) => setState(() {
                            if (value == true) {
                              _selected.add(c.batchId);
                            } else {
                              _selected.remove(c.batchId);
                            }
                          })),
            if (_error != null)
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (_error != null && !_busy && !_uncertain)
              TextButton(
                  onPressed: _warehouse == null
                      ? _load
                      : () => _chooseWarehouse(_warehouse!),
                  child: const Text('Tải lại dữ liệu')),
          ]),
          bottomNavigationBar: DecoratedBox(
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.divider)),
            ),
            child: SafeArea(
              minimum: const EdgeInsets.all(AppSpacing.md),
              child: FilledButton(
                  onPressed:
                      _busy || _loading || _selected.isEmpty ? null : _create,
                  child: Text(_busy
                      ? 'Đang tạo...'
                      : _uncertain
                          ? 'Thử tạo lại'
                          : 'Tạo phiếu')),
            ),
          )),
    );
  }
}
