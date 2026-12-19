import 'package:flutter/material.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/features/warehouse/widgets/carton_scanner.dart';
import 'package:fscm_mobile/data/local/warehouse_scan_draft_store.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';

class FactoryCartonCountDialog extends StatefulWidget {
  const FactoryCartonCountDialog({
    super.key,
    required this.line,
    this.supplement = false,
    this.expectedCodes,
    this.legacySupplement = false,
    this.receivingOptions,
    this.draftStore,
    this.draftScope,
    this.draftVersion,
  });

  /// Where the scanned cartons are cached so a closed dialog resumes.
  final WarehouseScanDraftStore? draftStore;
  final String? draftScope;
  final Object? draftVersion;

  final Map<String, dynamic> line;
  final bool supplement;
  final bool legacySupplement;
  final Future<List<String>> Function()? expectedCodes;

  /// Configured picklists (`locations`, `discrepancyReasons`) for factory
  /// receipts and supplements.
  final Map<String, List<String>>? receivingOptions;

  @override
  State<FactoryCartonCountDialog> createState() =>
      _FactoryCartonCountDialogState();
}

class _FactoryCartonCountDialogState extends State<FactoryCartonCountDialog> {
  final _form = GlobalKey<FormState>();
  late final _expected = asInt(widget.line['cartonCount']);
  final _scanned = <String>[];
  // Scanned carton -> {reason, location} for cartons sent to quarantine.
  final _quarantined = <String, Map<String, String>>{};
  static const _pageSize = 10;
  int _page = 0;
  Map<String, String>? _expectedCodes;
  bool _checking = false;
  String? _scanError;

  @override
  void initState() {
    super.initState();
    final store = widget.draftStore, scope = widget.draftScope;
    if (store == null || scope == null) return;
    store.read(scope, widget.draftVersion).then((data) {
      if (!mounted || data == null || _scanned.isNotEmpty) return;
      setState(() {
        _scanned.addAll((data['scanned'] as List).cast<String>());
        for (final e in asMap(data['quarantined']).entries) {
          _quarantined[e.key] = {
            for (final f in asMap(e.value).entries) f.key: asStr(f.value)
          };
        }
      });
    });
  }

  void _persist() {
    final store = widget.draftStore, scope = widget.draftScope;
    if (store == null || scope == null) return;
    if (_scanned.isEmpty) {
      store.clear(scope);
    } else {
      store.save(scope, widget.draftVersion,
          {'scanned': _scanned, 'quarantined': _quarantined});
    }
  }

  Future<void> _toggleQuarantine(String code, bool on) async {
    if (!on) {
      setState(() => _quarantined.remove(code));
      return _persist();
    }
    final form = GlobalKey<FormState>();
    var reason = '', location = '';
    final reasons = _picklist('discrepancyReasons');
    final locations = _picklist('locations');
    Widget field(String label, List<String>? items, int max,
            ValueChanged<String> set) =>
        items != null
            ? DropdownButtonFormField<String>(
                isExpanded: true,
                decoration: InputDecoration(labelText: label),
                items: [
                  for (final i in items)
                    DropdownMenuItem(value: i, child: Text(i))
                ],
                onChanged: (v) => set(v ?? ''),
                validator: (v) => (v ?? '').isEmpty ? 'Chọn $label' : null)
            : TextFormField(
                maxLength: max,
                decoration: InputDecoration(labelText: label),
                onChanged: set,
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Nhập $label' : null);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Cách ly thùng'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(code),
            field('Lý do cách ly', reasons, 300, (v) => reason = v),
            field('Vị trí cách ly', locations, 100, (v) => location = v),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Hủy')),
          FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) Navigator.pop(dialog, true);
              },
              child: const Text('Cách ly')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _quarantined[code] = {
          'reason': reason.trim(),
          'location': location.trim()
        });
    _persist();
  }

  Future<void> _scanCarton() async {
    final code = await scanCartonCode(context, 'Quét mã thùng carton');
    if (!mounted || code == null || widget.expectedCodes == null) return;
    if (!RegExp(r'^CID-[^\s,;]+$', caseSensitive: false)
        .hasMatch(code.trim())) {
      setState(() => _scanError = 'Hãy quét tem QR thùng carton (CID).');
      return;
    }
    setState(() {
      _checking = true;
      _scanError = null;
    });
    try {
      _expectedCodes ??= {
        for (final expected in await widget.expectedCodes!())
          expected.toUpperCase(): expected,
      };
      if (!mounted) return;
      final match = _expectedCodes![code.trim().toUpperCase()];
      final isNew = match != null && !_scanned.contains(match);
      setState(() {
        if (match == null) {
          _scanError = 'Thùng không thuộc dòng lô đang nhận hoặc đã được nhập.';
        } else if (!_scanned.contains(match)) {
          _scanned.add(match);
          _page = (_scanned.length - 1) ~/ _pageSize;
        }
      });
      _persist();
      if (isNew) {
        final summary = [
          'Đã quét $match',
          asStr(widget.line['sku']),
          asStr(widget.line['batchCode'])
        ].where((value) => value.isNotEmpty).join(' · ');
        showAppSnack(context, summary,
            latestDuration: const Duration(seconds: 5));
      }
    } catch (error) {
      if (mounted) setState(() => _scanError = ApiException.describe(error));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  String _quantity = '',
      _codes = '',
      _damaged = '',
      _reason = '',
      _location = '';

  List<String>? _picklist(String key) => widget.receivingOptions?[key];

  Widget _pick(String label, String key, ValueChanged<String> onPicked) {
    final items = _picklist(key) ?? const <String>[];
    return DropdownButtonFormField<String>(
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final item in items)
          DropdownMenuItem(value: item, child: Text(item)),
      ],
      onChanged: (value) => onPicked(value ?? ''),
      validator: (value) => (value ?? '').isEmpty ? 'Chọn $label' : null,
    );
  }

  List<String> _split(String codes) => codes
      .trim()
      .split(RegExp(r'[\s,;]+'))
      .where((code) => code.isNotEmpty)
      .toList();

  @override
  Widget build(BuildContext context) {
    final scanning = _scanned.isNotEmpty;
    final quantity = scanning ? _scanned.length : int.tryParse(_quantity);
    final partial =
        !scanning && quantity != null && quantity > 0 && quantity < _expected;
    final damaged =
        !widget.supplement && !scanning && quantity != null && quantity > 0
            ? _split(_damaged)
            : <String>[];
    final discrepancy =
        quantity != null && quantity != _expected || damaged.isNotEmpty;
    final needsReason = discrepancy || widget.supplement;
    return AlertDialog(
      title: Text(
          widget.supplement ? 'Kiểm đếm hàng bù' : 'Kiểm đếm thùng carton'),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.sm,
            children: [
              Text('${widget.line['batchCode']} · $_expected thùng dự kiến'),
              if (widget.expectedCodes != null)
                OutlinedButton.icon(
                  onPressed: _checking ? null : _scanCarton,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Quét QR thùng carton'),
                ),
              if (_scanError case final message?)
                Text(message,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              if (scanning) ...[
                Text('Đã quét ${_scanned.length} thùng',
                    style: Theme.of(context).textTheme.titleSmall),
                for (final code
                    in _scanned.skip(_page * _pageSize).take(_pageSize))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(code),
                    subtitle: _quarantined[code] == null
                        ? null
                        : Text(
                            '${_quarantined[code]!['location']} · ${_quarantined[code]!['reason']}'),
                    trailing: widget.supplement
                        ? null
                        : Row(mainAxisSize: MainAxisSize.min, children: [
                            const Text('Cách ly'),
                            Checkbox(
                              value: _quarantined.containsKey(code),
                              onChanged: _checking
                                  ? null
                                  : (v) => _toggleQuarantine(code, v == true),
                            ),
                          ]),
                  ),
                if (_scanned.length > _pageSize)
                  Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                            onPressed: _page > 0
                                ? () => setState(() => _page--)
                                : null,
                            icon: const Icon(Icons.chevron_left)),
                        Text(
                            'Trang ${_page + 1}/${(_scanned.length / _pageSize).ceil()}'),
                        IconButton(
                            onPressed: (_page + 1) * _pageSize < _scanned.length
                                ? () => setState(() => _page++)
                                : null,
                            icon: const Icon(Icons.chevron_right)),
                      ]),
                TextButton(
                  onPressed: _checking
                      ? null
                      : () {
                          setState(() {
                            _scanned.clear();
                            _quarantined.clear();
                            _page = 0;
                          });
                          _persist();
                        },
                  child: const Text('Xóa lượt quét'),
                ),
              ],
              if (!scanning && !widget.legacySupplement)
                TextFormField(
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                      labelText: widget.supplement
                          ? 'Số thùng đạt'
                          : 'Số thùng thực nhận'),
                  onChanged: (value) => setState(() => _quantity = value),
                  validator: (value) {
                    final count = int.tryParse(value ?? '');
                    final limit = widget.supplement ? _expected : 9999;
                    return count == null || count < 0 || count > limit
                        ? 'Nhập số nguyên từ 0 đến $limit'
                        : null;
                  },
                ),
              if (partial)
                TextFormField(
                  maxLines: 2,
                  decoration: InputDecoration(
                      labelText: widget.supplement
                          ? 'Mã $quantity thùng đạt'
                          : 'Mã ${_expected - quantity} thùng thiếu'),
                  onChanged: (value) => _codes = value,
                  validator: (value) => _split(value ?? '').length !=
                          (widget.supplement ? quantity : _expected - quantity)
                      ? 'Số mã thùng phải khớp số lượng'
                      : null,
                ),
              if (!widget.supplement &&
                  !scanning &&
                  quantity != null &&
                  quantity > 0)
                TextFormField(
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: 'Mã thùng hỏng (nếu có)'),
                  onChanged: (value) => setState(() => _damaged = value),
                ),
              if (damaged.isNotEmpty)
                _pick('Vị trí cách ly', 'locations',
                    (value) => _location = value),
              if (needsReason && _picklist('discrepancyReasons') != null)
                _pick('Lý do chênh lệch', 'discrepancyReasons',
                    (value) => _reason = value)
              else if (needsReason)
                TextFormField(
                  maxLength: 300,
                  decoration:
                      const InputDecoration(labelText: 'Lý do đối chiếu'),
                  onChanged: (value) => _reason = value,
                  validator: (value) =>
                      (value ?? '').trim().isEmpty ? 'Nhập lý do' : null,
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
        FilledButton(
          onPressed: _checking || (widget.legacySupplement && !scanning)
              ? null
              : () {
                  if (!_form.currentState!.validate()) return;
                  final codes = scanning
                      ? List<String>.of(_scanned)
                      : partial
                          ? _split(_codes)
                          : <String>[];
                  Navigator.pop(context, <String, dynamic>{
                    if (!widget.legacySupplement) 'receivedCount': quantity,
                    'reason': needsReason ? _reason.trim() : '',
                    if (widget.supplement)
                      'cartonCodes': codes
                    else ...{
                      'lineId': widget.line['palletId'],
                      if (scanning)
                        'receivedCodes': codes
                      else
                        'missingCodes': codes,
                      'damagedCodes': damaged,
                      if (scanning && _quarantined.isNotEmpty)
                        'damagedCartons': [
                          for (final e in _quarantined.entries)
                            {
                              'cartonCode': e.key,
                              'disposition': 'Damaged',
                              'reason': e.value['reason'],
                              'quarantineLocation': e.value['location'],
                            }
                        ],
                      'quarantineLocation':
                          damaged.isEmpty ? '' : _location.trim(),
                    }
                  });
                },
          child: const Text('Xác nhận số thùng'),
        ),
      ],
    );
  }
}
