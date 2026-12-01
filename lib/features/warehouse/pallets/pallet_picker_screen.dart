import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_api.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'pallet_widgets.dart';
import 'warehouse_pallets_api.dart';

class PalletPickerScreen extends ConsumerStatefulWidget {
  const PalletPickerScreen({super.key, required this.work});
  final WarehouseWork work;
  @override
  ConsumerState<PalletPickerScreen> createState() => _PalletPickerScreenState();
}

class _PalletPickerScreenState extends ConsumerState<PalletPickerScreen> {
  WarehousePallet? pallet;
  late WarehouseWork work = widget.work;
  final quantity = TextEditingController();
  final retained = <String>{};
  bool negative = false, busy = false;
  String? error;
  Map<String, dynamic>? pending;
  @override
  void dispose() {
    quantity.dispose();
    super.dispose();
  }

  Future<void> scanPallet() async {
    final code = await scanPalletCode(context, 'Quét pallet lấy hàng');
    if (code == null || !mounted) return;
    setState(() {
      busy = true;
      error = null;
      pallet = null;
      retained.clear();
    });
    try {
      final next = await ref
          .read(warehousePalletsApiProvider)
          .pickingPreview(work.id, code);
      if (mounted) setState(() => pallet = next);
    } catch (e) {
      if (mounted) setState(() => error = ApiException.describe(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> scanRetained() async {
    final code = await scanPalletCode(context, 'Quét thùng giữ lại');
    if (code == null || !mounted) return;
    setState(() {
      if (!pallet!.codes.contains(code)) {
        error = 'Thùng $code không thuộc pallet đã quét.';
      } else if (!retained.add(code)) {
        error = 'Thùng $code đã quét giữ lại.';
      } else {
        error = null;
      }
    });
  }

  Future<void> submit(PalletPickSelection selection) async {
    final ok = await confirmDialog(context,
        title: 'Xác nhận lấy hàng từ ${pallet!.code}?',
        message: 'Lấy ${selection.pickedCodes.length} thùng; giữ lại '
            '${pallet!.cartons.length - selection.pickedCodes.length} thùng.\n'
            'Tồn kho chỉ trừ khi ghi sổ phiếu xuất.',
        confirmLabel: 'Xác nhận lấy hàng');
    if (!ok || !mounted) return;
    pending = selection.payload(
        operationId: const Uuid().v4(), expectedVersion: work.version);
    await send();
  }

  Future<void> send() async {
    if (busy || pending == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result =
          await ref.read(warehousePalletsApiProvider).pick(work.id, pending!);
      pending = null;
      ref.invalidate(warehouseDocumentProvider(work.id));
      ref.invalidate(warehouseDocumentsProvider);
      if (mounted) Navigator.of(context).pop(result);
    } catch (e) {
      final uncertain = e is! ApiException ||
          const [
            ApiErrorKind.network,
            ApiErrorKind.timeout,
            ApiErrorKind.server,
            ApiErrorKind.unknown
          ].contains(e.kind);
      if (!uncertain) pending = null;
      if (mounted) {
        setState(() {
          error = uncertain
              ? '${ApiException.describe(e)} Chưa rõ kết quả. Nhấn thử lại để gửi đúng thao tác cũ.'
              : ApiException.describe(e);
          if (e is ApiException && e.kind == ApiErrorKind.conflict) {
            pallet = null;
            retained.clear();
            error =
                'Nội dung pallet hoặc chứng từ đã thay đổi. Hãy quét lại pallet.';
          }
        });
      }
      if (e is ApiException && e.kind == ApiErrorKind.conflict) {
        try {
          work = await ref.read(warehouseDocumentsApiProvider).get(work.id);
        } catch (_) {/* The next preview remains server-validated. */}
        ref.invalidate(warehouseDocumentProvider(work.id));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = busy || pending != null;
    final selection = pallet == null
        ? null
        : PalletPickSelection(
            pallet: pallet!,
            negative: negative,
            quantity: int.tryParse(quantity.text.trim()),
            retained: retained);
    final editable = work.document['status'] == 'Open' &&
        const ['Order', 'Transfer'].contains(work.document['reason']) &&
        const ['Picking', 'Issue'].contains(work.document['kind']);
    return PopScope(
        canPop: !locked,
        child: Scaffold(
            appBar: AppBar(title: const Text('Lấy hàng theo pallet')),
            body: ListView(padding: const EdgeInsets.all(16), children: [
              const InfoBanner(
                  text:
                      'Quét pallet để xem thùng thực tế. Chọn lấy toàn bộ hoặc quét từng thùng giữ lại khi lấy một phần.'),
              if (error != null)
                InfoBanner(text: error!, icon: Icons.error_outline),
              if (busy) const LinearProgressIndicator(),
              if (!editable)
                const InfoBanner(text: 'Chứng từ không còn mở để lấy hàng.'),
              OutlinedButton.icon(
                  key: const Key('scan-picking-pallet'),
                  onPressed: locked || !editable ? null : scanPallet,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Quét pallet lấy hàng')),
              if (pallet != null) ...[
                SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Lấy toàn bộ')),
                      ButtonSegment(value: true, label: Text('Lấy một phần')),
                    ],
                    selected: {
                      negative
                    },
                    onSelectionChanged: locked
                        ? null
                        : (v) => setState(() {
                              negative = v.single;
                              retained.clear();
                              error = null;
                            })),
                if (negative) ...[
                  const SizedBox(height: 12),
                  TextField(
                      key: const Key('pallet-pick-quantity'),
                      controller: quantity,
                      enabled: !locked,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Số thùng lấy'),
                      onChanged: (_) => setState(() {})),
                  OutlinedButton.icon(
                      key: const Key('scan-retained-carton'),
                      onPressed: locked ? null : scanRetained,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('Quét thùng giữ lại')),
                  Wrap(spacing: 8, children: [
                    for (final code in retained)
                      InputChip(
                          label: Text(code),
                          onDeleted: locked
                              ? null
                              : () => setState(() => retained.remove(code)))
                  ]),
                ],
                Text(
                    'Lấy ${selection!.pickedCodes.length} · Giữ lại ${negative ? retained.length : 0} / ${pallet!.cartons.length} thùng'),
                if (selection.validation != null) Text(selection.validation!),
                PalletContents(
                    pallet: pallet!, retained: negative ? retained : const {}),
                FilledButton(
                    key: const Key('confirm-pallet-pick'),
                    onPressed:
                        locked || !editable || selection.validation != null
                            ? null
                            : () => submit(selection),
                    child: const Text('Kiểm tra & xác nhận')),
              ],
              if (pending != null)
                FilledButton(
                    onPressed: busy ? null : send,
                    child: const Text('Thử lại thao tác lấy hàng')),
            ])));
  }
}
