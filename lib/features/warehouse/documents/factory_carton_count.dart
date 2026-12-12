import 'package:flutter/material.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/features/warehouse/pallets/pallet_widgets.dart';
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
  });

  final Map<String, dynamic> line;
  final bool supplement;
  final bool legacySupplement;
  final Future<List<String>> Function()? expectedCodes;

  @override
  State<FactoryCartonCountDialog> createState() =>
      _FactoryCartonCountDialogState();
}

class _FactoryCartonCountDialogState extends State<FactoryCartonCountDialog> {
  final _form = GlobalKey<FormState>();
  late final _expected = asInt(widget.line['cartonCount']);
  final _scanned = <String>[];
  Map<String, String>? _expectedCodes;
  bool _checking = false;
  String? _scanError;

  Future<void> _scanCarton() async {
    final code = await scanPalletCode(context, 'Quét mã thùng carton');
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
        }
      });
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
    final damaged = !widget.supplement && quantity != null && quantity > 0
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
                ExpansionTile(
                  title: Text('Đã quét ${_scanned.length} thùng'),
                  children: [
                    for (final code in _scanned) ListTile(title: Text(code))
                  ],
                ),
                TextButton(
                  onPressed: _checking ? null : () => setState(_scanned.clear),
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
              if (!widget.supplement && quantity != null && quantity > 0)
                TextFormField(
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: 'Mã thùng hỏng (nếu có)'),
                  onChanged: (value) => setState(() => _damaged = value),
                ),
              if (damaged.isNotEmpty)
                TextFormField(
                  maxLength: 100,
                  decoration:
                      const InputDecoration(labelText: 'Vị trí cách ly'),
                  onChanged: (value) => _location = value,
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Nhập vị trí cách ly'
                      : null,
                ),
              if (needsReason)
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
