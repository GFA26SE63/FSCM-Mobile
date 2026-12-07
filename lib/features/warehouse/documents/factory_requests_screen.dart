import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/warehouse/widgets/wk_widgets.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'warehouse_documents_api.dart';

class FactoryRequestsScreen extends ConsumerStatefulWidget {
  const FactoryRequestsScreen({super.key, this.requestKey});

  static const path = '/wk/factory-requests';
  static const title = 'Yêu cầu nhận hàng từ nhà máy';
  final String? requestKey;

  @override
  ConsumerState<FactoryRequestsScreen> createState() =>
      _FactoryRequestsScreenState();
}

class _FactoryRequestsScreenState extends ConsumerState<FactoryRequestsScreen> {
  String _search = '';
  String? get requestKey => widget.requestKey;

  List<Map<String, dynamic>> _visibleRows(List<Map<String, dynamic>> rows) {
    final query = _search.trim().toLowerCase();
    final result = rows.where((row) {
      final fields = [
        _requestCode(row),
        for (final pallet in asMapList(row['pallets'])) ...[
          asStr(pallet['palletCode']),
          asStr(pallet['sku']),
          asStr(pallet['productName']),
        ],
      ];
      return fields.any((value) => value.toLowerCase().contains(query));
    }).toList();
    result.sort((a, b) {
      final first = DateTime.tryParse(asStr(a['dispatchedAt']));
      final second = DateTime.tryParse(asStr(b['dispatchedAt']));
      if (first != null && second != null) {
        final byDate = second.compareTo(first);
        if (byDate != 0) return byDate;
      } else if (first != null) {
        return -1;
      } else if (second != null) {
        return 1;
      }
      return _requestCode(a).compareTo(_requestCode(b));
    });
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final names = ref.watch(warehouseNamesProvider).valueOrNull;
    final user = ref.watch(currentUserProvider);
    return Scaffold(
      appBar: AppBar(title: const Text(FactoryRequestsScreen.title)),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(factoryRequestsProvider.future),
        child: AsyncBody(
          value: ref.watch(factoryRequestsProvider),
          onRetry: () => ref.invalidate(factoryRequestsProvider),
          builder: (rows) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              if (requestKey == null) ...[
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Tìm yêu cầu nhận hàng',
                    hintText: 'Mã phiếu, pallet, SKU, tên sản phẩm',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) => setState(() => _search = value),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (rows.isEmpty)
                  const InfoBanner(text: 'Không có yêu cầu chờ nhận.'),
                if (rows.isNotEmpty && _visibleRows(rows).isEmpty)
                  const InfoBanner(text: 'Không có yêu cầu phù hợp tìm kiếm.'),
                for (final row in _visibleRows(rows))
                  WkDocumentCard(
                    code: _requestCode(row),
                    statusLabel: asStrOrNull(row['receiptDocumentId']) == null
                        ? 'Chờ kiểm đếm'
                        : 'Đang kiểm đếm',
                    subtitle:
                        '${_cartonCount(row)} thùng carton · ${warehouseLabel(user, names, row['destinationWarehouseId'])}',
                    onTap: () => context.push(
                        '${FactoryRequestsScreen.path}/${Uri.encodeComponent(asStr(row['key']))}'),
                  ),
              ] else ...[
                if (!rows.any((row) => row['key'] == requestKey))
                  const InfoBanner(
                      text:
                          'Yêu cầu đã được xử lý hoặc không còn trong phạm vi kho.'),
                for (final row in rows.where((row) => row['key'] == requestKey))
                  _FactoryRequestDetail(
                    request: row,
                    warehouse: warehouseLabel(
                        user, names, row['destinationWarehouseId']),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _requestCode(Map<String, dynamic> row) =>
    asStrOrNull(row['dispatchCode']) ??
    asMapList(row['pallets']).map((p) => asStr(p['palletCode'])).join(', ');

int _cartonCount(Map<String, dynamic> row) => asMapList(row['pallets'])
    .fold(0, (count, line) => count + asInt(line['cartonCount']));

class _FactoryRequestDetail extends ConsumerStatefulWidget {
  const _FactoryRequestDetail({required this.request, required this.warehouse});

  final Map<String, dynamic> request;
  final String warehouse;

  @override
  ConsumerState<_FactoryRequestDetail> createState() =>
      _FactoryRequestDetailState();
}

class _FactoryRequestDetailState extends ConsumerState<_FactoryRequestDetail> {
  bool _busy = false;
  String? _error;

  Future<void> _open() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final receiptId = asStrOrNull(widget.request['receiptDocumentId']) ??
          (await ref
                  .read(warehouseDocumentsApiProvider)
                  .prepareFactoryRequest(widget.request))
              .id;
      if (!mounted) return;
      ref.invalidate(warehouseDocumentsProvider);
      final byCarton = asMapList(widget.request['pallets'])
          .any((line) => isFactoryCartonLine(line['palletCode']));
      await context.push(
          '/wk/document/$receiptId?mode=factoryReceipt&scan=${byCarton ? 0 : 1}');
      if (mounted) ref.invalidate(factoryRequestsProvider);
    } catch (e) {
      if (mounted) setState(() => _error = ApiException.describe(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.request;
    final pallets = asMapList(row['pallets']);
    final opened = asStrOrNull(row['receiptDocumentId']) != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        child: Column(children: [
          KvRow('Phiếu xuất nhà máy', _requestCode(row)),
          KvRow('Kho nhận', widget.warehouse),
          KvRow('Giờ xuất', AppDates.dateTimeText(row['dispatchedAt'])),
          KvRow(
              'Xe / tài xế',
              [row['vehicleNumber'], row['driverName']]
                  .whereType<String>()
                  .where((value) => value.isNotEmpty)
                  .join(' · ')),
          for (final pallet in pallets)
            KvRow(
                asStr(isFactoryCartonLine(pallet['palletCode'])
                    ? pallet['batchCode']
                    : pallet['palletCode']),
                '${pallet['sku']} · ${pallet['cartonCount']} thùng'),
        ]),
      ),
      if (_error case final error?) InfoBanner(text: error),
      FilledButton(
        onPressed: _busy || (pallets.isEmpty && !opened) ? null : _open,
        child: Text(opened ? 'Tiếp tục kiểm đếm' : 'Bắt đầu kiểm đếm'),
      ),
    ]);
  }
}
