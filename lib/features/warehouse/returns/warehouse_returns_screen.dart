import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_api.dart';
import 'package:fscm_mobile/features/warehouse/widgets/carton_scanner.dart';
import 'package:fscm_mobile/features/warehouse/widgets/wk_widgets.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/empty_state.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';
import 'package:go_router/go_router.dart';
import 'warehouse_returns_api.dart';

class WarehouseReturnsScreen extends ConsumerWidget {
  const WarehouseReturnsScreen({super.key});
  static const path = '/wk/returns';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    return AppScaffold(
      appBar: AppHeader(title: const Text('Nhập trả')),
      body: user?.hasPermission(listWarehouseReturns) != true
          ? const Center(child: Text('Bạn chưa có quyền xem phiếu nhập trả.'))
          : AsyncBody(
              value: ref.watch(warehouseReturnsProvider),
              onRetry: () => ref.invalidate(warehouseReturnsProvider),
              builder: (receipts) {
                final names = ref.watch(warehouseNamesProvider).valueOrNull;
                return RefreshIndicator(
                  onRefresh: () => ref.refresh(warehouseReturnsProvider.future),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    children: [
                      if (receipts.isEmpty)
                        const EmptyState(
                          icon: AppIcons.declaration,
                          title: 'Chưa có phiếu nhập trả',
                        ),
                      for (final receipt in receipts)
                        WkDocumentCard(
                          code: receipt.code,
                          statusLabel: receipt.statusLabel,
                          tone: receipt.editable || receipt.awaiting
                              ? StatusTone.warning
                              : StatusTone.success,
                          subtitle:
                              '${warehouseLabel(user, names, receipt.warehouseId)} · '
                              '${_quantity(receipt)}',
                          trailingNote: receipt.isSupplement
                              ? 'Bổ sung lần ${receipt.supplementNumber} cho ${receipt.originalCode}'
                              : receipt.supplements.isEmpty
                                  ? null
                                  : 'Phiếu bổ sung: ${receipt.supplements.map((row) => row.code).join(', ')}',
                          onTap: () => context
                              .push('$path/${Uri.encodeComponent(receipt.id)}'),
                        ),
                    ],
                  ),
                );
              }),
    );
  }
}

String _quantity(WarehouseReturn receipt) => [
      '${receipt.recorded ? 'Đã nhận' : 'Thực nhận'} '
          '${receipt.counted}/${receipt.expectedQuantity} thùng',
      if (receipt.recorded && receipt.missing > 0)
        'thiếu ${receipt.missing} thùng',
    ].join(' · ');

class WarehouseReturnDetailScreen extends ConsumerStatefulWidget {
  const WarehouseReturnDetailScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<WarehouseReturnDetailScreen> createState() =>
      _ReturnDetailState();
}

class _ReturnDetailState extends ConsumerState<WarehouseReturnDetailScreen> {
  bool _busy = false;
  String? _error;
  WarehouseReturn? _updated;

  Future<bool> _update(Future<WarehouseReturn> Function() operation) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await operation();
      if (!mounted) return false;
      setState(() => _updated = result);
      return true;
    } catch (error) {
      if (mounted) setState(() => _error = ApiException.describe(error));
      return false;
    } finally {
      if (mounted) {
        ref.invalidate(warehouseReturnsProvider);
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openSupplement(WarehouseReturn receipt) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final supplement =
          await ref.read(warehouseReturnsApiProvider).openSupplement(receipt);
      if (!mounted) return;
      // The next screen reads the same list, so load the new receipt first.
      ref.invalidate(warehouseReturnsProvider);
      await ref.read(warehouseReturnsProvider.future);
      if (mounted) _open(supplement.id);
    } catch (error) {
      if (mounted) setState(() => _error = ApiException.describe(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open(String id) =>
      context.push('${WarehouseReturnsScreen.path}/${Uri.encodeComponent(id)}');

  Future<void> _scan(WarehouseReturn receipt) async {
    final code = await scanCartonCode(context, 'Quét mã carton hàng trả');
    if (!mounted || code == null) return;
    final carton = receipt.cartons
        .where((carton) =>
            carton.qrCode.toUpperCase() == code.trim().toUpperCase())
        .firstOrNull;
    if (carton == null || carton.posted) {
      setState(() => _error = carton == null
          ? 'Mã carton không thuộc phiếu này.'
          : 'Carton này đã được ghi sổ.');
      return;
    }
    await _inspect(receipt, carton);
  }

  Future<void> _inspect(WarehouseReturn receipt, ReturnCarton carton) async {
    final options = await _reasonOptions();
    if (!mounted || options == null) return;
    final input = await showDialog<_Inspection>(
      context: context,
      builder: (context) => _InspectionDialog(
          carton: carton, allowPartial: receipt.isClaim, options: options),
    );
    if (!mounted || input == null) return;
    final api = ref.read(warehouseReturnsApiProvider);
    await _update(() => api.inspect(receipt,
        qrCode: carton.qrCode,
        disposition: input.disposition,
        quantity: input.quantity,
        quarantineQuantity: input.quarantine,
        note: input.note,
        location: input.location));
  }

  Future<void> _post(WarehouseReturn receipt, String previousReason) async {
    final options = await _reasonOptions();
    if (!mounted || options == null) return;
    final input = await showDialog<_Posting>(
      context: context,
      builder: (context) => _PostDialog(
          receipt: receipt,
          previousReason: previousReason,
          reasons: options['discrepancyReasons'] ?? []),
    );
    if (!mounted || input == null) return;
    final api = ref.read(warehouseReturnsApiProvider);
    final posted = await _update(() => api.post(receipt, reason: input.reason));
    if (!mounted || !posted || !receipt.isSupplement) return;
    showAppSnack(context, 'Đã ghi sổ phiếu bổ sung.');
    if (context.canPop()) context.pop();
  }

  Future<Map<String, List<String>>?> _reasonOptions() async {
    try {
      return await ref
          .read(warehouseDocumentsApiProvider)
          .factoryReceivingOptions(forReturns: true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
      return null;
    }
  }

  Widget _receiptLink(String title, String id, String subtitle) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(AppIcons.next),
        onTap: _busy ? null : () => _open(id),
      );

  /// Links between an original receipt and its supplements, both ways.
  List<Widget> _related(
      WarehouseReturn receipt, List<WarehouseReturn> receipts) {
    String describe(String id) {
      final row = receipts.where((row) => row.id == id).firstOrNull;
      if (row == null) return 'Xem phiếu';
      if (!row.recorded) return 'Đang kiểm, chưa ghi sổ';
      return [
        _quantity(row),
        if (row.firstPostedAt != null) AppDates.timeDay(row.firstPostedAt!),
      ].join(' · ');
    }

    if (receipt.isSupplement) {
      return [
        const SectionTitle('Phiếu gốc'),
        _receiptLink(receipt.originalCode, receipt.originalId,
            describe(receipt.originalId)),
      ];
    }
    return [
      if (receipt.supplements.isNotEmpty)
        const SectionTitle('Phiếu nhận bổ sung'),
      for (final row in receipt.supplements)
        _receiptLink('Bổ sung lần ${row.number} · ${row.code}', row.receiptId,
            describe(row.receiptId)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    return AppScaffold(
      appBar: AppHeader(
          title: Text(ref
                      .watch(warehouseReturnsProvider)
                      .valueOrNull
                      ?.any((row) => row.id == widget.id && row.isSupplement) ==
                  true
              ? 'Nhận bổ sung'
              : 'Chi tiết phiếu nhập trả')),
      body: user?.hasPermission(listWarehouseReturns) != true
          ? const Center(child: Text('Bạn chưa có quyền xem phiếu nhập trả.'))
          : AsyncBody(
              value: ref.watch(warehouseReturnsProvider),
              onRetry: () => ref.invalidate(warehouseReturnsProvider),
              builder: (receipts) {
                final latest =
                    receipts.where((row) => row.id == widget.id).firstOrNull;
                if (latest == null) {
                  return const EmptyState(
                    icon: AppIcons.declaration,
                    title: 'Không tìm thấy phiếu nhập trả',
                  );
                }
                final result = _updated;
                final receipt =
                    result != null && result.version > latest.version
                        ? result
                        : latest;
                final mayInspect = receipt.editable &&
                    user!.hasPermission(inspectWarehouseReturn);
                final mayPost = receipt.editable &&
                    user!.hasPermission(postWarehouseReturn);
                final maySupplement = receipt.awaiting &&
                    user!.hasPermission(openReturnSupplement) &&
                    user.hasPermission(postWarehouseReturn);
                final original = receipts
                    .where((row) => row.id == receipt.originalId)
                    .firstOrNull;
                final previousReason = original?.supplements
                        .where((row) => row.posted)
                        .lastOrNull
                        ?.discrepancyReason ??
                    original?.discrepancyReason ??
                    '';
                final mayClose = receipt.isSupplement
                    ? receipt.counted > 0
                    : receipt.isClaim ||
                        receipt.cartons
                            .every((carton) => carton.disposition != null);
                return RefreshIndicator(
                  onRefresh: () => ref.refresh(warehouseReturnsProvider.future),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    children: [
                      Text(receipt.code,
                          style: Theme.of(context).textTheme.titleLarge),
                      Text(receipt.statusLabel),
                      if (receipt.isSupplement) ...[
                        Text(
                            'Bổ sung lần ${receipt.supplementNumber} cho phiếu gốc ${receipt.originalCode}'),
                      ],
                      Text(_quantity(receipt)),
                      if (receipt.recorded && receipt.firstPostedAt != null)
                        Text(
                            'Ghi sổ lúc ${AppDates.timeDay(receipt.firstPostedAt!)}'),
                      if (receipt.recorded &&
                          receipt.missing > 0 &&
                          receipt.discrepancyReason.isNotEmpty)
                        Text('Lý do thiếu: ${receipt.discrepancyReason}'),
                      if (receipt.editable && receipt.retryAt != null)
                        Text(
                            'Hẹn thu hồi lại ${AppDates.timeDay(receipt.retryAt)}'),
                      if (_error != null)
                        Text(_error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                      if (_busy) const LinearProgressIndicator(),
                      if (mayInspect)
                        FilledButton.icon(
                          onPressed: _busy ? null : () => _scan(receipt),
                          icon: const Icon(AppIcons.scan),
                          label: const Text('Quét carton'),
                        ),
                      if (mayPost)
                        OutlinedButton(
                          onPressed: _busy || !mayClose
                              ? null
                              : () => _post(receipt, previousReason),
                          child: Text(receipt.isSupplement
                              ? 'Ghi sổ phiếu bổ sung (${receipt.counted} thùng)'
                              : 'Ghi sổ hàng về'),
                        ),
                      if (receipt.closureReason.isNotEmpty)
                        Text('Lý do chốt thu hồi: ${receipt.closureReason}'),
                      if (receipt.awaiting) ...[
                        const SizedBox(height: AppSpacing.md),
                        InfoBanner(
                            tone: StatusTone.warning,
                            text:
                                'Còn ${receipt.remaining} thùng chờ nhận bổ sung. Yêu cầu chỉ được xử lý tiếp khi kho nhận đủ hàng. Không thu hồi thêm được thì báo quản trị viên chốt thu hồi trên Portal.'),
                      ],
                      if (maySupplement)
                        FilledButton.icon(
                          onPressed:
                              _busy ? null : () => _openSupplement(receipt),
                          icon: const Icon(AppIcons.scan),
                          label: Text(
                              receipt.supplements.any((row) => !row.posted)
                                  ? 'Tiếp tục nhận bổ sung'
                                  : 'Nhận bổ sung hàng thu hồi'),
                        ),
                      ..._related(receipt, receipts),
                      SectionTitle(receipt.isSupplement && receipt.editable
                          ? 'Carton còn thiếu'
                          : 'Carton theo phiếu'),
                      for (final carton in receipt.cartons)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(carton.qrCode),
                          subtitle: Text('${carton.statusLabel} · '
                              '${carton.counted}/${carton.quantity} thùng'
                              '${carton.location.isEmpty ? '' : ' · ${carton.location}'}'),
                          trailing: mayInspect && !carton.posted
                              ? const Icon(AppIcons.edit)
                              : null,
                          onTap: mayInspect && !carton.posted && !_busy
                              ? () => _inspect(receipt, carton)
                              : null,
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

typedef _Inspection = ({
  String disposition,
  int? quantity,
  int? quarantine,
  String? note,
  String? location,
});

class _InspectionDialog extends StatefulWidget {
  const _InspectionDialog(
      {required this.carton,
      required this.allowPartial,
      required this.options});
  final ReturnCarton carton;
  final bool allowPartial;
  final Map<String, List<String>> options;

  @override
  State<_InspectionDialog> createState() => _InspectionDialogState();
}

class _InspectionDialogState extends State<_InspectionDialog> {
  final _form = GlobalKey<FormState>();
  late String? _disposition = widget.carton.quantity == 1 &&
          widget.carton.disposition == 'Accepted' &&
          widget.carton.quarantineQuantity == 1
      ? 'Quarantined'
      : switch (widget.carton.disposition) {
          'Accepted' => 'Accepted',
          'Quarantined' => 'Quarantined',
          null => 'Accepted',
          _ => null,
        };
  late final _quantity = TextEditingController(
      text: widget.carton.inspectedQuantity != null &&
              widget.carton.inspectedQuantity! > 0
          ? widget.carton.inspectedQuantity.toString()
          : widget.carton.quantity.toString());
  late final _quarantine = TextEditingController(
      text: widget.carton.quarantineQuantity == 0
          ? ''
          : '${widget.carton.quarantineQuantity}');
  late final _note = TextEditingController(text: widget.carton.note);
  late final _location = TextEditingController(text: widget.carton.location);

  bool get _partial => widget.allowPartial;
  bool get _canSplit => widget.allowPartial && widget.carton.quantity > 1;
  bool get _mixed =>
      _canSplit &&
      _disposition == 'Accepted' &&
      (int.tryParse(_quarantine.text) ?? 0) > 0;
  bool get _requiresLocation => _disposition == 'Quarantined' || _mixed;
  int get _actual => int.tryParse(_quantity.text) ?? widget.carton.quantity;

  @override
  void dispose() {
    for (final controller in [_quantity, _quarantine, _note, _location]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.carton.qrCode),
        content: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.lg,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _disposition,
                    isExpanded: true,
                    itemHeight: null,
                    hint: const Text('Chọn kết quả kiểm đếm'),
                    decoration:
                        const InputDecoration(labelText: 'Kết quả kiểm đếm'),
                    items: const [
                      DropdownMenuItem(
                          value: 'Accepted', child: Text('Đạt, nhập tồn')),
                      DropdownMenuItem(
                          value: 'Quarantined', child: Text('Cách ly')),
                    ],
                    onChanged: (value) => setState(() {
                      _disposition = value!;
                    }),
                    validator: (value) =>
                        value == null ? 'Chọn kết quả kiểm đếm' : null,
                  ),
                  if (_partial)
                    TextFormField(
                      controller: _quantity,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Thùng thực nhận'),
                      validator: (value) {
                        final parsed = int.tryParse(value ?? '');
                        return parsed == null ||
                                parsed < 1 ||
                                parsed > widget.carton.quantity
                            ? 'Nhập từ 1 đến ${widget.carton.quantity} thùng'
                            : null;
                      },
                    ),
                  if (_canSplit && _disposition == 'Accepted')
                    TextFormField(
                      controller: _quarantine,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Trong đó cách ly'),
                      onChanged: (_) => setState(() {}),
                      validator: (value) {
                        if (value == null || value.isEmpty) return null;
                        final parsed = int.tryParse(value);
                        return parsed == null || parsed < 0 || parsed > _actual
                            ? 'Không vượt số thùng thực nhận'
                            : null;
                      },
                    ),
                  if (_disposition != 'Accepted' || _mixed)
                    _ReturnReasonPicker(
                        label: 'Lý do',
                        controller: _note,
                        options: widget.options[_requiresLocation
                                ? 'quarantineReasons'
                                : 'discrepancyReasons'] ??
                            []),
                  if (_requiresLocation)
                    _ReturnReasonPicker(
                        label: 'Vị trí cách ly',
                        controller: _location,
                        options: widget.options['locations'] ?? []),
                ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Hủy')),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop<_Inspection>(context, (
                disposition: _disposition!,
                quantity: _partial ? _actual : null,
                quarantine: _mixed ? int.parse(_quarantine.text) : null,
                note: _disposition != 'Accepted' || _mixed
                    ? _note.text.trim()
                    : null,
                location: _requiresLocation ? _location.text.trim() : null,
              ));
            },
            child: const Text('Lưu carton'),
          ),
        ],
      );
}

typedef _Posting = ({String? reason});

class _ReturnReasonPicker extends StatelessWidget {
  const _ReturnReasonPicker({
    required this.label,
    required this.controller,
    required this.options,
  });
  final String label;
  final TextEditingController controller;
  final List<String> options;

  @override
  Widget build(BuildContext context) {
    final previous = controller.text;
    final values = {...options, if (previous.isNotEmpty) previous};
    return DropdownButtonFormField<String>(
      key: ValueKey('$label:${options.join('|')}'),
      initialValue: previous.isEmpty ? null : previous,
      isExpanded: true,
      // Dense fields are one line tall and cut off reasons that wrap.
      isDense: false,
      itemHeight: null,
      decoration: InputDecoration(
          labelText: label,
          contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.card, vertical: AppSpacing.xs),
          helperText: options.isEmpty
              ? 'Chưa có mục đang dùng. Liên hệ quản trị viên cấu hình.'
              : null),
      items: values
          .map((value) => DropdownMenuItem(
              value: value,
              enabled: options.contains(value),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Text(value),
              )))
          .toList(),
      onChanged: (value) => controller.text = value ?? '',
      validator: (value) =>
          options.contains(value) ? null : 'Chọn $label đang dùng',
    );
  }
}

class _PostDialog extends StatefulWidget {
  const _PostDialog(
      {required this.receipt,
      required this.previousReason,
      required this.reasons});
  final WarehouseReturn receipt;
  final String previousReason;
  final List<String> reasons;

  @override
  State<_PostDialog> createState() => _PostDialogState();
}

class _PostDialogState extends State<_PostDialog> {
  final _form = GlobalKey<FormState>();
  late final _reason = TextEditingController(
      text: widget.reasons.contains(widget.previousReason)
          ? widget.previousReason
          : '');

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final receipt = widget.receipt;
    final short = receipt.counted < receipt.expectedQuantity;
    return AlertDialog(
      title: const Text('Ghi sổ hàng về'),
      content: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.lg,
                children: [
                  Text(
                      'Thực nhận ${receipt.counted}/${receipt.expectedQuantity} thùng.'),
                  if (short)
                    _ReturnReasonPicker(
                      controller: _reason,
                      options: widget.reasons,
                      label: receipt.isSupplement
                          ? 'Lý do vẫn còn thiếu'
                          : 'Lý do chênh lệch',
                    ),
                  if (short && receipt.isClaim)
                    Text(receipt.counted > 0
                        ? 'Còn thiếu ${receipt.remaining} thùng. Phiếu vẫn chờ nhận bổ sung.'
                        : 'Chưa nhận thùng nào. Ghi sổ 0 thùng khi khách không trả hàng để quản trị viên chốt thu hồi.'),
                ]),
          )),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('Hủy')),
        FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop<_Posting>(
                  context, (reason: short ? _reason.text.trim() : null,));
            },
            child: const Text('Xác nhận ghi sổ')),
      ],
    );
  }
}
