import 'package:flutter/material.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';

class FactoryCartonCountDialog extends StatefulWidget {
  const FactoryCartonCountDialog({
    super.key,
    required this.line,
    this.supplement = false,
  });

  final Map<String, dynamic> line;
  final bool supplement;

  @override
  State<FactoryCartonCountDialog> createState() =>
      _FactoryCartonCountDialogState();
}

class _FactoryCartonCountDialogState extends State<FactoryCartonCountDialog> {
  final _form = GlobalKey<FormState>();
  late final _expected = asInt(widget.line['cartonCount']);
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
    final quantity = int.tryParse(_quantity);
    final partial = quantity != null && quantity > 0 && quantity < _expected;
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
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            final codes = partial ? _split(_codes) : <String>[];
            Navigator.pop(context, <String, dynamic>{
              'receivedCount': quantity,
              'reason': needsReason ? _reason.trim() : '',
              if (widget.supplement)
                'cartonCodes': codes
              else ...{
                'lineId': widget.line['palletId'],
                'missingCodes': codes,
                'damagedCodes': damaged,
                'quarantineLocation': damaged.isEmpty ? '' : _location.trim(),
              }
            });
          },
          child: const Text('Xác nhận số thùng'),
        ),
      ],
    );
  }
}
