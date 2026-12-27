import 'package:flutter/material.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/data/local/warehouse_scan_draft_store.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';

class FactoryCartonCountScreen extends StatefulWidget {
  const FactoryCartonCountScreen({
    super.key,
    required this.line,
    this.supplement = false,
    this.demo = false,
    this.expectedCodes,
    this.legacySupplement = false,
    this.receivingOptions,
    this.draftStore,
    this.draftScope,
    this.draftVersion,
  });

  /// Where the scanned cartons are cached so a closed screen resumes.
  final WarehouseScanDraftStore? draftStore;
  final String? draftScope;
  final Object? draftVersion;

  final Map<String, dynamic> line;
  final bool supplement;

  /// The admin demo fast-scan switch is on.
  final bool demo;
  final bool legacySupplement;
  final Future<List<String>> Function()? expectedCodes;

  /// Configured picklists (`locations`, `discrepancyReasons`) for factory
  /// receipts and supplements.
  final Map<String, List<String>>? receivingOptions;

  @override
  State<FactoryCartonCountScreen> createState() =>
      _FactoryCartonCountScreenState();
}

class _FactoryCartonCountScreenState extends State<FactoryCartonCountScreen> {
  final _form = GlobalKey<FormState>();
  late final _expected = asInt(widget.line['cartonCount']);
  final _scanned = <String>[];
  // Scanned carton -> {reason, location} for cartons sent to quarantine.
  final _quarantined = <String, Map<String, String>>{};
  static const _pageSize = 10;
  int _page = 0;
  Map<String, String>? _expectedCodes;
  bool _checking = false;
  Future<void>? _restore;

  @override
  void initState() {
    super.initState();
    final store = widget.draftStore, scope = widget.draftScope;
    if (store == null || scope == null) return;
    _restore = store.read(scope, widget.draftVersion).then((data) {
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
                  // A null value lets a picked choice be cleared.
                  const DropdownMenuItem(child: Text('— Không chọn —')),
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
          child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpacing.lg,
              children: [
                Text(code),
                field('Lý do cách ly', reasons, 300, (v) => reason = v),
                field('Vị trí cách ly', locations, 100, (v) => location = v),
              ]),
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: Column(spacing: AppSpacing.sm, children: [
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                    onPressed: () {
                      if (form.currentState!.validate()) {
                        Navigator.pop(dialog, true);
                      }
                    },
                    child: const Text('Cách ly')),
              ),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('Hủy')),
              ),
            ]),
          ),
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

  /// Demo fast scan: adds the first [count] expected cartons not yet scanned.
  Future<void> _onDemoScan(int count) async {
    setState(() => _checking = true);
    try {
      await _restore;
      final expected = await _loadExpectedCodes();
      if (!mounted) return;
      setState(() {
        _scanned.addAll(expected.values
            .where((code) => !_scanned.contains(code))
            .take(count));
        if (_scanned.isNotEmpty) _page = (_scanned.length - 1) ~/ _pageSize;
      });
      _persist();
    } catch (error) {
      if (mounted) {
        showAppSnack(context, ApiException.describe(error), error: true);
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<Map<String, String>> _loadExpectedCodes() async => _expectedCodes ??= {
        for (final code in await widget.expectedCodes!())
          code.toUpperCase(): code,
      };

  Future<void> _onCode(String raw) async {
    // The camera keeps running under the quarantine dialog and dropdowns.
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final code = raw.trim();
    if (!RegExp(r'^CID-[^\s,;]+$', caseSensitive: false).hasMatch(code)) {
      showAppSnack(context, 'Hãy quét tem QR thùng carton (CID).', error: true);
      return;
    }
    setState(() => _checking = true);
    try {
      // A scan before the draft is restored would overwrite it.
      await _restore;
      final expected = await _loadExpectedCodes();
      if (!mounted) return;
      final match = expected[code.toUpperCase()];
      if (match == null) {
        showAppSnack(
            context, 'Thùng không thuộc dòng lô đang nhận hoặc đã được nhập.',
            error: true);
      } else if (_scanned.contains(match)) {
        showAppSnack(context, 'Thùng $match đã được quét.', error: true);
      } else {
        setState(() {
          _scanned.add(match);
          _page = (_scanned.length - 1) ~/ _pageSize;
        });
        _persist();
        final summary = [
          'Đã quét $match',
          asStr(widget.line['sku']),
          asStr(widget.line['batchCode'])
        ].where((value) => value.isNotEmpty).join(' · ');
        showAppSnack(context, summary,
            latestDuration: const Duration(seconds: 5));
      }
    } catch (error) {
      if (mounted) {
        showAppSnack(context, ApiException.describe(error), error: true);
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _remove(String code) async {
    final confirmed = await confirmDialog(context,
        title: 'Xóa thùng đã quét?',
        message: 'Thùng $code sẽ bị bỏ khỏi danh sách đã quét.',
        confirmLabel: 'Xóa');
    if (!confirmed || !mounted) return;
    setState(() {
      _scanned.remove(code);
      _quarantined.remove(code);
      // The last page may have just emptied.
      if (_page > 0 && _page * _pageSize >= _scanned.length) _page--;
    });
    _persist();
  }

  String _reason = '';

  List<String>? _picklist(String key) => widget.receivingOptions?[key];

  Widget _pick(String label, String key, ValueChanged<String> onPicked,
      {bool required = true}) {
    final items = _picklist(key) ?? const <String>[];
    return DropdownButtonFormField<String>(
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        // A null value lets a picked choice be cleared.
        const DropdownMenuItem(child: Text('— Không chọn —')),
        for (final item in items)
          DropdownMenuItem(value: item, child: Text(item)),
      ],
      onChanged: (value) => onPicked(value ?? ''),
      validator: (value) =>
          required && (value ?? '').isEmpty ? 'Chọn $label' : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scanning = _scanned.isNotEmpty;
    final discrepancy = _scanned.length != _expected;
    // A supplement's reason is optional, as on the web; the server still needs one.
    final reason = discrepancy ? _reason.trim() : '';
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.supplement
              ? 'Kiểm đếm hàng bù'
              : 'Kiểm đếm thùng carton')),
      // Not a ListView: scrolling must not dispose the camera.
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.sm,
            children: [
              Text('${widget.line['batchCode']} · $_expected thùng dự kiến'),
              if (widget.expectedCodes != null)
                QrScanView(
                  hint: 'Quét mã thùng carton',
                  onCode: _onCode,
                  demoCount: widget.demo && _expected > _scanned.length
                      ? _expected - _scanned.length
                      : null,
                  onDemoScan: (_, count) => _onDemoScan(count),
                ),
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
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (!widget.supplement) ...[
                        const Text('Cách ly'),
                        Checkbox(
                          value: _quarantined.containsKey(code),
                          onChanged: _checking
                              ? null
                              : (v) => _toggleQuarantine(code, v == true),
                        ),
                      ],
                      IconButton(
                        tooltip: 'Xóa thùng $code',
                        onPressed: _checking ? null : () => _remove(code),
                        icon: const Icon(AppIcons.delete),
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
                            icon: const Icon(AppIcons.previous)),
                        Text(
                            'Trang ${_page + 1}/${(_scanned.length / _pageSize).ceil()}'),
                        IconButton(
                            onPressed: (_page + 1) * _pageSize < _scanned.length
                                ? () => setState(() => _page++)
                                : null,
                            icon: const Icon(AppIcons.next)),
                      ]),
                TextButton(
                  onPressed: _checking
                      ? null
                      : () async {
                          final confirmed = await confirmDialog(context,
                              title: 'Xóa lượt quét?',
                              message:
                                  'Toàn bộ ${_scanned.length} thùng đã quét sẽ bị bỏ.',
                              confirmLabel: 'Xóa');
                          if (!confirmed || !mounted) return;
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
              if (discrepancy && _picklist('discrepancyReasons') != null)
                _pick(
                    widget.supplement ? 'Lý do đối chiếu' : 'Lý do chênh lệch',
                    'discrepancyReasons',
                    (value) => _reason = value,
                    required: !widget.supplement)
              else if (discrepancy)
                TextFormField(
                  maxLength: 300,
                  decoration:
                      const InputDecoration(labelText: 'Lý do đối chiếu'),
                  onChanged: (value) => _reason = value,
                  validator: (value) =>
                      !widget.supplement && (value ?? '').trim().isEmpty
                          ? 'Nhập lý do'
                          : null,
                ),
            ],
          ),
        ),
      ),
      // Pinned so a long scan list never pushes it off screen.
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        child: SafeArea(
          minimum: const EdgeInsets.all(AppSpacing.md),
          child: FilledButton(
            onPressed: _checking || (widget.legacySupplement && !scanning)
                ? null
                : () async {
                    if (!_form.currentState!.validate()) return;
                    if (!scanning &&
                        !await confirmDialog(context,
                            title: 'Thiếu cả lô?',
                            message:
                                'Chưa quét thùng nào. Ghi nhận thiếu toàn bộ $_expected thùng?')) {
                      return;
                    }
                    if (!context.mounted) return;
                    final codes = List<String>.of(_scanned);
                    Navigator.pop(context, <String, dynamic>{
                      if (!widget.legacySupplement)
                        'receivedCount': codes.length,
                      'reason': widget.supplement && reason.isEmpty
                          ? 'Nhận bổ sung từ nhà máy'
                          : reason,
                      if (widget.supplement)
                        'cartonCodes': codes
                      else ...{
                        'lineId': widget.line['palletId'],
                        // The server marks every carton missing on a zero count.
                        if (scanning)
                          'receivedCodes': codes
                        else
                          'missingCodes': <String>[],
                        'damagedCodes': <String>[],
                        if (_quarantined.isNotEmpty)
                          'damagedCartons': [
                            for (final e in _quarantined.entries)
                              {
                                'cartonCode': e.key,
                                'disposition': 'Damaged',
                                'reason': e.value['reason'],
                                'quarantineLocation': e.value['location'],
                              }
                          ],
                        'quarantineLocation': '',
                      }
                    });
                  },
            child: const Text('Xác nhận'),
          ),
        ),
      ),
    );
  }
}
