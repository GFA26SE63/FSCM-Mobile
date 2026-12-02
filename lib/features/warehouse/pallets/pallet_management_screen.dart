import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/warehouse/widgets/wk_widgets.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'pallet_widgets.dart';
import 'warehouse_pallets_api.dart';

class PalletManagementScreen extends ConsumerStatefulWidget {
  const PalletManagementScreen({super.key});
  @override
  ConsumerState<PalletManagementScreen> createState() =>
      _PalletManagementScreenState();
}

class _PalletManagementScreenState
    extends ConsumerState<PalletManagementScreen> {
  String? warehouseId, error, notice, createdCode;
  WarehousePallet? source, destination;
  List<Map<String, dynamic>> pallets = [];
  final selected = <String>{};
  bool unassigned = false, moveAll = false, busy = false, pendingCreate = false;
  Map<String, dynamic>? pending;

  @override
  void initState() {
    super.initState();
    warehouseId = ref.read(currentUserProvider)?.warehouseIds.firstOrNull;
    loadList();
  }

  Future<void> loadList() async {
    final id = warehouseId;
    if (id == null) return;
    try {
      final rows = await ref.read(warehousePalletsApiProvider).list(id);
      if (mounted && warehouseId == id) setState(() => pallets = rows);
    } catch (e) {
      if (mounted && warehouseId == id) {
        setState(() => error = ApiException.describe(e));
      }
    }
  }

  Future<void> scanPallet(bool from) async {
    final code = await scanPalletCode(
        context, from ? 'Quét pallet nguồn' : 'Quét pallet đích');
    if (code == null || !mounted) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
      if (from) {
        source = null;
        selected.clear();
        moveAll = false;
      } else {
        destination = null;
      }
    });
    try {
      final detail = await ref
          .read(warehousePalletsApiProvider)
          .detail(warehouseId!, code);
      if (!mounted) return;
      setState(() {
        if (detail.code == (from ? destination?.code : source?.code)) {
          error = 'Pallet nguồn và đích phải khác nhau.';
        } else if (from) {
          source = detail;
        } else {
          destination = detail;
        }
      });
    } catch (e) {
      if (mounted) setState(() => error = ApiException.describe(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> scanCarton() async {
    final code =
        await scanPalletCode(context, 'Quét thùng chuyển sang pallet đích');
    if (code == null || !mounted) return;
    setState(() {
      if (!unassigned && !source!.codes.contains(code)) {
        error = 'Thùng $code không thuộc pallet nguồn đã quét.';
      } else if (destination!.codes.contains(code)) {
        error = 'Thùng $code đã thuộc pallet đích.';
      } else if (selected.contains(code)) {
        error = 'Thùng $code đã quét chuyển.';
      } else if (selected.length >= maxPalletCartons) {
        error = 'Mỗi lần chỉ chuyển tối đa $maxPalletCartons thùng.';
      } else {
        selected.add(code);
        error = null;
      }
    });
  }

  Future<void> createTarget() async {
    pendingCreate = true;
    pending = {'operationId': const Uuid().v4(), 'warehouseId': warehouseId};
    await send();
  }

  Future<void> confirmMove() async {
    final count = moveAll ? source!.cartons.length : selected.length;
    final ok = await confirmDialog(context,
        title: 'Chuyển $count thùng?',
        message:
            '${source?.code ?? 'Thùng chưa gán pallet'} → ${destination!.code}.\n'
            'Không thay đổi số lượng tồn kho hoặc thông tin lô.',
        confirmLabel: 'Xác nhận chuyển thùng');
    if (!ok || !mounted) return;
    pendingCreate = false;
    pending = {
      'operationId': const Uuid().v4(),
      'warehouseId': warehouseId,
      'sourceCode': unassigned ? null : source!.code,
      'destinationCode': destination!.code,
      'sourceToken': unassigned ? null : source!.contentToken,
      'destinationToken': destination!.contentToken,
      'cartonCodes': moveAll ? <String>[] : selected.toList(),
      'moveAll': moveAll
    };
    await send();
  }

  Future<void> send() async {
    if (busy || pending == null) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    try {
      final api = ref.read(warehousePalletsApiProvider);
      final result =
          pendingCreate ? await api.create(pending!) : await api.move(pending!);
      if (!mounted) return;
      setState(() {
        if (pendingCreate) {
          destination = null;
          selected.clear();
          createdCode = result.code;
          notice =
              'Đã tạo pallet trống ${result.code}. In, dán nhãn rồi quét pallet đích trước khi di chuyển thùng.';
        } else {
          notice =
              'Đã chuyển thùng sang ${result.code}. Quét lại các pallet cho lần chuyển tiếp theo.';
          source = null;
          destination = null;
          selected.clear();
          moveAll = false;
        }
        pending = null;
      });
      await loadList();
    } catch (e) {
      final uncertain = e is! ApiException ||
          const [
            ApiErrorKind.network,
            ApiErrorKind.timeout,
            ApiErrorKind.server,
            ApiErrorKind.unknown
          ].contains(e.kind);
      if (mounted) {
        setState(() {
          if (!uncertain) pending = null;
          error = uncertain
              ? '${ApiException.describe(e)} Chưa rõ kết quả. Nhấn thử lại để gửi đúng thao tác cũ.'
              : ApiException.describe(e);
          if (e is ApiException && e.kind == ApiErrorKind.conflict) {
            source = null;
            destination = null;
            selected.clear();
            moveAll = false;
            error =
                'Nội dung pallet đã thay đổi. Hãy quét lại pallet nguồn và đích.';
          }
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final scope = user?.warehouseIds ?? <String>[];
    final locked = busy || pending != null;
    final scoped = scope.contains(warehouseId);
    final moveCount = moveAll ? source?.cartons.length ?? 0 : selected.length;
    final canMove = scoped &&
        !locked &&
        destination != null &&
        destination!.contentToken.isNotEmpty &&
        (unassigned || source != null && source!.contentToken.isNotEmpty) &&
        moveCount > 0 &&
        moveCount <= maxPalletCartons;
    return PopScope(
        canPop: !locked,
        child: Scaffold(
            appBar: AppBar(title: const Text('Tách · Gộp pallet')),
            body: ListView(padding: const EdgeInsets.all(16), children: [
              const InfoBanner(
                  text:
                      'Quét pallet nguồn, pallet đích và các thùng cần chuyển. Có thể tạo pallet trống để tách. Mỗi thùng giữ nguyên lô và hạn sử dụng.'),
              if (scope.isEmpty)
                const InfoBanner(text: 'Bạn chưa được phân quyền kho.'),
              if (scope.isNotEmpty)
                DropdownButtonFormField<String>(
                    value: scoped ? warehouseId : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Kho'),
                    items: [
                      for (final id in scope)
                        DropdownMenuItem(
                            value: id,
                            child: Text(warehouseLabel(user, null, id)))
                    ],
                    onChanged: locked
                        ? null
                        : (id) {
                            setState(() {
                              warehouseId = id;
                              source = null;
                              destination = null;
                              selected.clear();
                              moveAll = false;
                              pallets = [];
                              error = null;
                              notice = null;
                              createdCode = null;
                            });
                            loadList();
                          }),
              if (error != null)
                InfoBanner(text: error!, icon: Icons.error_outline),
              if (notice != null) InfoBanner(text: notice!),
              if (busy) const LinearProgressIndicator(),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Thùng chưa gán pallet'),
                  subtitle: const Text(
                      'Dùng cho thùng rời nhận từ luân chuyển hoặc trả hàng.'),
                  value: unassigned,
                  onChanged: locked || !scoped
                      ? null
                      : (v) => setState(() {
                            unassigned = v;
                            source = null;
                            selected.clear();
                            moveAll = false;
                          })),
              if (!unassigned)
                OutlinedButton.icon(
                    key: const Key('scan-source-pallet'),
                    onPressed:
                        locked || !scoped ? null : () => scanPallet(true),
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Quét pallet nguồn')),
              if (source != null) PalletContents(pallet: source!),
              OutlinedButton.icon(
                  key: const Key('scan-target-pallet'),
                  onPressed: locked || !scoped ? null : () => scanPallet(false),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Quét pallet đích')),
              OutlinedButton.icon(
                  key: const Key('create-target-pallet'),
                  onPressed: locked || !scoped ? null : createTarget,
                  icon: const Icon(Icons.add_box_outlined),
                  label: const Text('Tạo pallet đích trống')),
              if (createdCode != null) ...[
                SelectableText('Nhãn pallet mới: $createdCode'),
                const Text(
                    'Mở quản lý pallet trên Portal để in nhãn QR, sau đó dán lên pallet.'),
              ],
              if (destination != null) PalletContents(pallet: destination!),
              if (source != null && !unassigned)
                CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                        'Chuyển toàn bộ ${source!.cartons.length} thùng nguồn'),
                    value: moveAll,
                    onChanged: locked
                        ? null
                        : (v) => setState(() {
                              moveAll = v ?? false;
                              selected.clear();
                            })),
              if (!moveAll)
                OutlinedButton.icon(
                    key: const Key('scan-moving-carton'),
                    onPressed: locked ||
                            !scoped ||
                            destination == null ||
                            (!unassigned && source == null)
                        ? null
                        : scanCarton,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Quét thùng cần chuyển')),
              Wrap(spacing: 8, children: [
                for (final code in selected)
                  InputChip(
                      label: Text(code),
                      onDeleted: locked
                          ? null
                          : () => setState(() => selected.remove(code)))
              ]),
              Text('Chuyển $moveCount thùng'),
              if (moveCount > maxPalletCartons)
                const InfoBanner(
                    text:
                        'Mỗi lần chỉ chuyển tối đa 1000 thùng. Bỏ chọn toàn bộ và quét một nhóm nhỏ hơn.'),
              FilledButton(
                  key: const Key('confirm-pallet-move'),
                  onPressed: canMove ? confirmMove : null,
                  child: const Text('Kiểm tra & chuyển thùng')),
              if (pending != null)
                FilledButton(
                    onPressed: busy ? null : send,
                    child: const Text('Thử lại thao tác pallet')),
              ExpansionTile(
                  title: Text('Pallet trong kho (${pallets.length})'),
                  children: [
                    for (final p in pallets)
                      ListTile(
                          title: Text(asStr(p['code'])),
                          subtitle: Text('${asInt(p['cartonCount'])} thùng')),
                  ]),
            ])));
  }
}
