import 'dart:async' show unawaited;
import 'dart:convert';

import 'package:fscm_mobile/data/local/warehouse_scan_draft_store.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/app_select.dart';
import 'package:fscm_mobile/shared/widgets/warehouse_picker_field.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/status_labels.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:fscm_mobile/core/utils/numbers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/features/warehouse/widgets/wk_widgets.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/widgets/status_chip.dart';
import 'package:uuid/uuid.dart';
import 'factory_carton_count.dart';
import 'factory_requests_screen.dart';
import 'warehouse_documents_api.dart';
import '../returns/replacement_picking_screen.dart';
import '../returns/warehouse_returns_api.dart';
import '../returns/warehouse_returns_screen.dart';

final warehouseOperationErrorProvider = StateProvider.autoDispose<String?>(
  (ref) => null,
);

class WarehouseOperationsScreen extends ConsumerWidget {
  const WarehouseOperationsScreen({super.key});

  /// One-line description of each operation (from WarehouseDocumentOperations).
  static String _summary(WarehouseOperation operation) => switch (operation) {
        WarehouseOperation.factoryReceipt =>
          'Kiểm đếm thùng carton theo phiếu xuất nhà máy.',
        WarehouseOperation.transferReceipt =>
          'Mở phiếu nhập từ phiếu xuất luân chuyển và quét từng thùng.',
        WarehouseOperation.orderIssue =>
          'Quét từng thùng theo lệnh xuất bán hàng rồi ghi sổ PXK.',
        WarehouseOperation.transferIssue =>
          'Quét từng thùng theo lệnh điều chuyển để kho đích nhận hàng.',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    return AppScaffold(
      appBar: AppHeader(title: const Text('Nhập · Xuất kho')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          const InfoBanner(
            icon: AppIcons.scan,
            text: 'Chọn nghiệp vụ để mở chứng từ và quét hàng thực tế.',
          ),
          const SectionTitle('Nhập kho'),
          WkOperationCard(
            icon: AppIcons.delivery,
            title: FactoryRequestsScreen.title,
            summary: 'Mở yêu cầu từ phiếu xuất nhà máy để bắt đầu kiểm đếm.',
            onTap: () => context.push(FactoryRequestsScreen.path),
          ),
          for (final operation in WarehouseOperation.values.take(2))
            WkOperationCard(
              icon: AppIcons.inbound,
              title: operation.title,
              summary: _summary(operation),
              onTap: () => context.push('/wk/documents/${operation.name}'),
            ),
          if (user?.hasPermission('mobile-wk-operations') == true &&
              user?.hasPermission(listWarehouseReturns) == true)
            WkOperationCard(
              icon: AppIcons.warehouseReturn,
              title: 'Nhập trả',
              summary: 'Quét carton, kiểm đếm và ghi sổ hàng trả.',
              onTap: () => context.push(WarehouseReturnsScreen.path),
            ),
          const SectionTitle('Xuất kho'),
          for (final operation in WarehouseOperation.values.skip(2))
            WkOperationCard(
              icon: AppIcons.outbound,
              title: operation.title,
              summary: _summary(operation),
              onTap: () => context.push('/wk/documents/${operation.name}'),
            ),
          if (user?.hasPermission('mobile-wk-picking') == true &&
              user?.hasPermission(listReplacementPicking) == true)
            WkOperationCard(
              icon: AppIcons.product,
              title: 'Soạn hàng bù / đổi',
              summary: 'Quét carton thay thế và bàn giao cho Điều phối.',
              onTap: () => context.push(ReplacementPickingScreen.path),
            ),
        ],
      ),
    );
  }
}

/// Filters of the "Chứng từ kho" list. GET /warehouse-documents returns the
/// keeper's complete scope (no paging), so filtering on the device is exact.
class WarehouseDocumentFilter {
  const WarehouseDocumentFilter({
    this.search = '',
    this.status,
    this.warehouseId,
    this.dates,
  });
  final String search;
  final String? status, warehouseId;

  /// Inclusive range of the document date (createdAt, device local day).
  final DateTimeRange? dates;
  bool get isEmpty =>
      search.trim().isEmpty &&
      status == null &&
      warehouseId == null &&
      dates == null;
}

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

bool _inDates(Object? createdAt, DateTimeRange? dates) {
  if (dates == null) return true;
  final at = DateTime.tryParse(asStr(createdAt));
  if (at == null) return false;
  final day = _day(at.toLocal());
  return !day.isBefore(_day(dates.start)) && !day.isAfter(_day(dates.end));
}

final warehouseDocumentFilterProvider = StateProvider.autoDispose
    .family<WarehouseDocumentFilter, WarehouseOperation>(
  (ref, operation) => const WarehouseDocumentFilter(),
);

List<WarehouseWork> filterWarehouseWorks(
  List<WarehouseWork> works,
  WarehouseDocumentFilter f,
) {
  final q = f.search.trim().toLowerCase();
  return works
      .where(
        (w) =>
            (q.isEmpty ||
                asStr(w.document['code']).toLowerCase().contains(q)) &&
            (f.status == null || w.document['status'] == f.status) &&
            (f.warehouseId == null ||
                w.document['warehouseId'] == f.warehouseId ||
                w.document['destinationWarehouseId'] == f.warehouseId) &&
            _inDates(w.document['createdAt'], f.dates),
      )
      .toList();
}

final warehouseHistoryProvider = StateProvider.autoDispose
    .family<bool, WarehouseOperation>((ref, operation) => false);

class WarehouseDocumentsScreen extends ConsumerWidget {
  const WarehouseDocumentsScreen({
    super.key,
    required this.operation,
    this.initialHistory = false,
  });
  final bool initialHistory;
  final WarehouseOperation operation;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history =
        ref.watch(warehouseHistoryProvider(operation)) || initialHistory;
    final operationError = ref.watch(warehouseOperationErrorProvider);
    final user = ref.watch(currentUserProvider);
    final scope = user?.warehouseIds ?? <String>[];
    final names = ref.watch(warehouseNamesProvider).valueOrNull;
    String warehouseName(Object? id) => warehouseLabel(user, names, id);
    String warehouseOption(String id) {
      final name = warehouseName(id);
      final code =
          user?.warehouseLabels.where((w) => w.id == id).firstOrNull?.code;
      return code == null || code.isEmpty || name == code
          ? name
          : '$code · $name';
    }

    final value = ref.watch(warehouseDocumentsProvider);
    final filter = ref.watch(warehouseDocumentFilterProvider(operation));
    final filterNotifier = ref.read(
      warehouseDocumentFilterProvider(operation).notifier,
    );
    return AppScaffold(
      appBar: AppHeader(title: Text(operation.title)),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(warehouseDocumentsProvider);
          ref.invalidate(factoryRequestsProvider);
          await ref.read(warehouseDocumentsProvider.future);
        },
        child: AsyncBody(
          value: value,
          onRetry: () => ref.invalidate(warehouseDocumentsProvider),
          builder: (all) {
            if (kDebugMode) {
              // TEMPORARY (debug only): why each document is shown or hidden.
              debugPrint(
                '[WK-DOCS] ${operation.name} history=$history '
                'total=${all.length} scope=$scope',
              );
              for (final w in all.where(
                (w) => operation.includes(w.document),
              )) {
                final d = w.document;
                final hasChild = all.any(
                  (c) => c.document['sourceDocumentId'] == w.id,
                );
                final reason = !scope.contains(d['warehouseId'])
                    ? 'HIDDEN: warehouse not in login scope'
                    : (d['kind'] == 'Request' && hasChild)
                        ? 'HIDDEN: request replaced by its child document'
                        : (history ? !w.historic : !w.pending)
                            ? 'HIDDEN: status/kind belongs to the other tab'
                            : 'shown';
                debugPrint(
                  '[WK-DOCS]  ${d['code']} kind=${d['kind']} '
                  'reason=${d['reason']} status=${d['status']} '
                  'warehouse=${d['warehouseId']} '
                  'orders=${w.lines.map((l) => l['orderCode']).toSet()} '
                  'pickingLists=${w.lines.map((l) => l['pickingListId']).toSet()} -> $reason',
                );
              }
            }
            final works = all
                .where(
                  (w) =>
                      operation.includes(w.document) &&
                      (w.document['kind'] != 'Request' ||
                          !all.any(
                            (child) =>
                                child.document['sourceDocumentId'] == w.id,
                          )) &&
                      scope.contains(w.document['warehouseId']) &&
                      (history ? w.historic : w.pending),
                )
                .toList();
            final statuses = {
              for (final w in works) asStr(w.document['status']),
            }.toList();
            // Options come from the current tab, so a stale choice is dropped.
            final activeFilter = WarehouseDocumentFilter(
              search: filter.search,
              status: statuses.contains(filter.status) ? filter.status : null,
              warehouseId: scope.contains(filter.warehouseId)
                  ? filter.warehouseId
                  : null,
              dates: filter.dates,
            );
            final shown = filterWarehouseWorks(works, activeFilter);
            final incoming =
                !history && operation == WarehouseOperation.transferReceipt
                    ? all
                        .where(
                          (w) =>
                              w.document['reason'] == 'Transfer' &&
                              w.document['kind'] == 'Issue' &&
                              w.document['status'] == 'Posted' &&
                              w.transportStatus == 'InTransit' &&
                              scope.contains(
                                w.document['destinationWarehouseId'],
                              ) &&
                              !all.any(
                                (r) => r.document['sourceDocumentId'] == w.id,
                              ),
                        )
                        .toList()
                    : <WarehouseWork>[];
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                if (!initialHistory)
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Cần xử lý')),
                      ButtonSegment(value: true, label: Text('Lịch sử')),
                    ],
                    selected: {history},
                    onSelectionChanged: (v) => ref
                        .read(warehouseHistoryProvider(operation).notifier)
                        .state = v.single,
                  ),
                if (history) ...[
                  const SizedBox(height: AppSpacing.s10),
                  const InfoBanner(
                    icon: AppIcons.history,
                    text: 'Chứng từ trong lịch sử chỉ dùng để tra cứu.',
                  ),
                ],
                if (operationError != null) ...[
                  const SizedBox(height: AppSpacing.s10),
                  InfoBanner(
                    tone: StatusTone.danger,
                    icon: AppIcons.error,
                    text: operationError,
                  ),
                ],
                for (final issue in incoming)
                  WkDocumentCard(
                    color: AppColors.infoSoft,
                    code: 'Hàng đang đến: ${issue.document['code']}',
                    subtitle:
                        'Từ ${warehouseName(issue.document['warehouseId'])} · Đã xuất ${formatQuantity(issue.lines.fold<num>(0, (n, l) => n + (l['quantity'] as num? ?? 0)))} carton\nBấm để mở phiếu nhập & bắt đầu quét carton',
                    onTap: () => context.push(
                      '/wk/document/${issue.id}?mode=transferReceipt',
                    ),
                  ),
                const SectionTitle('Chứng từ kho'),
                if (works.isNotEmpty)
                  _DocumentFilterBar(
                    filter: activeFilter,
                    statuses: statuses,
                    warehouses: [
                      for (final id in scope) (id, warehouseOption(id)),
                    ],
                    onChanged: (f) => filterNotifier.state = f,
                  ),
                if (works.isEmpty)
                  const AppCard(
                    child: Text(
                      'Chưa có chứng từ trong phạm vi kho của bạn.',
                      style: AppText.muted,
                    ),
                  )
                else if (shown.isEmpty)
                  const AppCard(
                    child: Text(
                      'Không có chứng từ khớp bộ lọc.',
                      style: AppText.muted,
                    ),
                  ),
                if (works.isNotEmpty && !activeFilter.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: Text(
                      '${shown.length}/${works.length} chứng từ',
                      style: AppText.mutedSmall,
                    ),
                  ),
                for (final w in shown)
                  WkDocumentCard(
                    code: asStr(w.document['code']),
                    statusLabel: warehouseStatus(w.document['status']),
                    tone: wkStatusTone(w.document['status']),
                    subtitle:
                        '${documentTypeTitle(w.document)} · ${warehouseName(w.document['warehouseId'])}${w.document['destinationWarehouseId'] != null && w.document['destinationWarehouseId'] != w.document['warehouseId'] ? ' → ${warehouseName(w.document['destinationWarehouseId'])}' : ''}',
                    trailingNote:
                        '${formatQuantity(w.lines.fold<num>(0, (n, l) => n + (l['quantity'] as num? ?? 0)))} carton',
                    onTap: () => context.push(
                      '/wk/document/${w.id}?mode=${operation.name}',
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DocumentFilterBar extends StatefulWidget {
  const _DocumentFilterBar({
    required this.filter,
    required this.statuses,
    required this.warehouses,
    required this.onChanged,
  });
  final WarehouseDocumentFilter filter;
  final List<String> statuses;
  final List<(String, String)> warehouses;
  final ValueChanged<WarehouseDocumentFilter> onChanged;
  @override
  State<_DocumentFilterBar> createState() => _DocumentFilterBarState();
}

class _DocumentFilterBarState extends State<_DocumentFilterBar> {
  late final search = TextEditingController(text: widget.filter.search);

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _emit({String? status, String? warehouseId, DateTimeRange? dates}) =>
      widget.onChanged(
        WarehouseDocumentFilter(
          search: search.text,
          status: status,
          warehouseId: warehouseId,
          dates: dates,
        ),
      );

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final f = widget.filter;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: f.dates,
      helpText: 'Ngày lập',
      saveText: 'Lọc',
    );
    if (picked != null) {
      _emit(status: f.status, warehouseId: f.warehouseId, dates: picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.filter;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.sm,
        children: [
          TextField(
            key: const Key('wk-doc-search'),
            controller: search,
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(AppIcons.search),
              hintText: 'Tìm theo mã chứng từ',
            ),
            onChanged: (_) => _emit(
              status: f.status,
              warehouseId: f.warehouseId,
              dates: f.dates,
            ),
          ),
          Row(
            spacing: AppSpacing.sm,
            children: [
              Expanded(
                child: AppSelect<String?>(
                  key: const Key('wk-doc-status'),
                  label: 'Trạng thái',
                  icon: AppIcons.filter,
                  showLabel: true,
                  value: f.status,
                  options: <String?, String>{
                    null: 'Tất cả',
                    for (final st in widget.statuses) st: warehouseStatus(st),
                  },
                  onChanged: (v) => _emit(
                    status: v,
                    warehouseId: f.warehouseId,
                    dates: f.dates,
                  ),
                ),
              ),
              if (widget.warehouses.length > 1)
                Expanded(
                  child: WarehousePickerField(
                    key: const Key('wk-doc-warehouse'),
                    warehouseId: f.warehouseId,
                    warehouses: {
                      for (final (id, name) in widget.warehouses) id: name
                    },
                    onChanged: (v) => _emit(
                        status: f.status,
                        warehouseId: v.isEmpty ? null : v,
                        dates: f.dates),
                  ),
                ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('wk-doc-dates'),
                  icon: const Icon(AppIcons.calendar, size: AppIconSize.medium),
                  label: Text(
                    f.dates == null
                        ? 'Ngày lập: tất cả'
                        : 'Ngày lập: ${AppDates.date(f.dates!.start)} – ${AppDates.date(f.dates!.end)}',
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: _pickDates,
                ),
              ),
              if (f.dates != null)
                IconButton(
                  tooltip: 'Bỏ lọc ngày',
                  icon: const Icon(AppIcons.close),
                  onPressed: () =>
                      _emit(status: f.status, warehouseId: f.warehouseId),
                ),
            ],
          ),
          if (!f.isEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon:
                    const Icon(AppIcons.clearFilter, size: AppIconSize.medium),
                label: const Text('Xóa bộ lọc'),
                onPressed: () {
                  search.clear();
                  widget.onChanged(const WarehouseDocumentFilter());
                },
              ),
            ),
        ],
      ),
    );
  }
}

String documentTypeTitle(Map<String, dynamic> d) {
  final kind = d['kind'];
  final reason = d['reason'];
  if (kind == 'Request' && reason == 'Transfer') return 'Lệnh điều chuyển kho';
  if (kind == 'Issue' && reason == 'Transfer') return 'Phiếu xuất luân chuyển';
  if (kind == 'Receipt' && reason == 'Transfer') {
    return 'Phiếu nhập luân chuyển';
  }
  if (kind == 'Request' && reason == 'Order') return 'Lệnh xuất bán hàng';
  if (kind == 'Issue' && reason == 'Order') return 'Phiếu xuất bán hàng';
  if (kind == 'Receipt' && reason == 'Factory') return 'Phiếu nhập từ nhà máy';
  if (kind == 'Request') return 'Lệnh xuất / điều chuyển';
  if (kind == 'Issue') return 'Phiếu xuất kho';
  if (kind == 'Receipt') return 'Phiếu nhập kho';
  if (kind == 'Picking') return 'Phiếu soạn hàng';
  return asStr(kind);
}

String warehouseStatus(Object? value) => switch (value) {
      'Open' => 'Chờ thực hiện',
      'Prepared' => 'Đã soạn đủ',
      'Posted' => 'Đã ghi sổ',
      'Executed' => 'Đã thực hiện',
      'Fulfilled' => 'Đã thực hiện',
      'Cancelled' => 'Đã hủy',
      _ => unknownStatusLabel,
    };

String receiptDispositionLabel(Object? value) => switch (value) {
      'Accepted' => 'Đạt',
      'Damaged' => 'Hỏng — cách ly',
      'Missing' => 'Thiếu',
      _ => asStr(value),
    };

class WarehouseDocumentScreen extends ConsumerStatefulWidget {
  const WarehouseDocumentScreen({
    super.key,
    required this.id,
    this.mode,
    this.autoScan = false,
  });
  final String? mode;
  final String id;
  final bool autoScan;
  @override
  ConsumerState<WarehouseDocumentScreen> createState() =>
      _WarehouseDocumentScreenState();
}

class _WarehouseDocumentScreenState
    extends ConsumerState<WarehouseDocumentScreen> {
  bool busy = false, camera = false;
  bool transferSupplementCamera = false;
  String? error, notice;
  List<Map<String, dynamic>> reports = [],
      scanHistory = [],
      factorySupplementReports = [];
  Map<String, dynamic>? factoryExpectation;
  String? _countFingerprint, _countRequestId;

  Future<void> _countCartons(WarehouseWork work, Map<String, dynamic> line,
      {Map<String, dynamic>? shortage}) async {
    final lineCode = asStr(line['code'] ?? line['palletCode']);
    final originalLineCode = asStrOrNull(shortage?['palletCode']);
    final api = ref.read(warehouseDocumentsApiProvider);
    final Map<String, List<String>> options;
    try {
      options = await api.factoryReceivingOptions();
    } catch (e) {
      if (mounted) setState(() => error = ApiException.describe(e));
      return;
    }
    if (!mounted) return;
    final draftStore = ref.read(warehouseScanDraftStoreProvider);
    final draftScope = 'factory.${work.id}.$lineCode.${originalLineCode ?? ''}';
    final input = await Navigator.of(context)
        .push<Map<String, dynamic>>(MaterialPageRoute(
      builder: (_) => FactoryCartonCountScreen(
        draftStore: draftStore,
        draftScope: draftScope,
        draftVersion: work.version,
        line: line,
        receivingOptions: options,
        supplement: shortage != null,
        demo: work.demoCartonIds != null,
        legacySupplement: shortage != null && !isFactoryCartonLine(lineCode),
        expectedCodes: () => api.factoryReceiptCartonCodes(
          work.id,
          lineCode,
          originalLineCode: originalLineCode,
        ),
      ),
    ));
    if (input == null || !mounted) return;
    final fingerprint =
        jsonEncode([work.version, lineCode, originalLineCode, input]);
    if (fingerprint != _countFingerprint) {
      _countFingerprint = fingerprint;
      _countRequestId = const Uuid().v4();
    }
    await act(() async {
      if (shortage == null) {
        await api.countFactoryCartons(work, _countRequestId!, input);
      } else {
        await api.receiveFactorySupplement(work, lineCode, {
          ...input,
          'requestId': _countRequestId,
          'originalPalletCode': originalLineCode,
        });
      }
      await draftStore.clear(draftScope);
      if (mounted) {
        setState(() => notice = 'Đã xác nhận số thùng.');
      }
    });
  }

  final transferDrafts = <String, Map<String, dynamic>>{};
  String get _transferScope => 'transfer.${widget.id}';

  void _saveTransferDrafts() {
    final store = ref.read(warehouseScanDraftStoreProvider);
    if (transferDrafts.isEmpty) {
      store.clear(_transferScope);
    } else {
      store.save(_transferScope, 'v1', {'drafts': transferDrafts});
    }
  }

  Future<void> _loadTransferDrafts() async {
    final data = await ref
        .read(warehouseScanDraftStoreProvider)
        .read(_transferScope, 'v1');
    if (!mounted || data == null) return;
    setState(() {
      for (final row in asMap(data['drafts']).entries) {
        transferDrafts.putIfAbsent(row.key, () => asMap(row.value));
      }
    });
  }

  @override
  void initState() {
    super.initState();
    camera = widget.autoScan;
    _loadTransferDrafts();
    loadHistory();
  }

  Future<void> loadHistory() async {
    try {
      final api = ref.read(warehouseDocumentsApiProvider);
      // Scan history is scoped to the document's own warehouse; a destination
      // keeper viewing the source transfer issue would get a 403 here.
      final work = await ref.read(warehouseDocumentProvider(widget.id).future);
      final ids = ref.read(currentUserProvider)?.warehouseIds;
      if (!ownsDocument(ids, work.document) ||
          isIncomingTransfer(widget.mode, work.document, ids)) {
        return;
      }
      final List<Map<String, dynamic>> receiptReports, palletScans;
      if (work.factory) {
        final history = await api.factoryReceiptHistory(widget.id);
        receiptReports = asMapList(history['warehouseReceiptReports']);
        palletScans = asMapList(history['warehousePalletScans']);
      } else {
        final path = '${WarehouseDocumentsApi.base}/${widget.id}';
        receiptReports =
            asMapList(await api.client.get('$path/receipt-reports'));
        palletScans = asMapList(await api.client.get('$path/pallet-scans'));
      }
      final expected = work.factory &&
              asStr(work.document['operationKey'])
                  .startsWith('factory-dispatch:')
          ? await api.factoryCartonExpectation(widget.id)
          : <String, dynamic>{};
      if (mounted) {
        setState(() {
          factoryExpectation = expected;
          reports = receiptReports;
          scanHistory = palletScans;
        });
      }
      if (work.factory &&
          !work.pending &&
          receiptReports.any((row) => asMapList(row['cartons'])
              .any((carton) => carton['disposition'] == 'Missing'))) {
        final linked = await api.factorySupplements(widget.id);
        if (mounted) {
          setState(() => factorySupplementReports = linked);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = ApiException.describe(e));
      }
    }
  }

  Future<void> act(Future<void> Function() action,
      {bool keepCamera = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      if (!keepCamera) camera = false;
      error = null;
      notice = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(() => error = ApiException.describe(e));
        // The banner is off-screen while the camera is up.
        if (keepCamera) {
          showAppSnack(context, ApiException.describe(e), error: true);
        }
      }
    } finally {
      if (mounted) {
        // Every open document screen, not only this one: posting also changes
        // the source request still on the back stack (Fulfilled).
        ref.invalidate(warehouseDocumentProvider);
        ref.invalidate(warehouseDocumentsProvider);
        ref.invalidate(factoryRequestsProvider);
        await loadHistory();
        if (mounted) {
          setState(() => busy = false);
        }
      }
    }
  }

  Future<void> receiveLateTransferCarton(
      WarehouseWork work, Set<String> missing, String code) async {
    setState(() => transferSupplementCamera = false);
    if (!missing.contains(code)) {
      setState(
          () => error = 'Tem này không còn trong số thùng thiếu trên phiếu.');
      return;
    }
    var reason = '';
    var quarantine = false;
    var location = '';
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Nhận bổ sung thùng điều chuyển'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(code),
              TextField(
                maxLength: 300,
                decoration:
                    const InputDecoration(labelText: 'Lý do nhận bổ sung'),
                onChanged: (value) => update(() => reason = value.trim()),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Đưa vào cách ly'),
                value: quarantine,
                onChanged: (value) => update(() => quarantine = value ?? false),
              ),
              if (quarantine)
                TextField(
                  maxLength: 100,
                  decoration:
                      const InputDecoration(labelText: 'Vị trí cách ly'),
                  onChanged: (value) => update(() => location = value.trim()),
                ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Đóng'),
            ),
            FilledButton(
              onPressed: reason.isEmpty || quarantine && location.isEmpty
                  ? null
                  : () => Navigator.of(dialogContext).pop({
                        'cartonCode': code,
                        'reason': reason,
                        if (quarantine) 'quarantineLocation': location,
                      }),
              child: const Text('Ghi sổ bổ sung'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) return;
    await act(() async {
      await ref.read(warehouseDocumentsApiProvider).post(
            work,
            transferSupplement: result,
          );
      if (mounted) {
        setState(() => notice = 'Đã ghi sổ phiếu nhận bổ sung.');
      }
    });
  }

  Future<void> editTransferCarton(Map<String, dynamic> carton) async {
    final code = asStr(carton['cartonId']);
    final damaged = carton['scannedAt'] != null;
    final disposition = damaged ? 'Damaged' : 'Missing';
    final draft = transferDrafts[code];
    final existing = draft?['disposition'] == disposition ? draft : null;
    final form = GlobalKey<FormState>();
    var reason = asStr(existing?['reason']);
    var location = asStr(existing?['quarantineLocation']);
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(damaged ? 'Cách ly thùng hỏng' : 'Xác nhận thiếu thùng'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(code),
              if (!damaged)
                const Text('Sau khi ghi nhận, phiếu sẽ khóa thùng này.'),
              TextFormField(
                initialValue: reason,
                maxLength: 300,
                decoration: const InputDecoration(labelText: 'Lý do'),
                onChanged: (value) => reason = value,
                validator: (value) =>
                    asStr(value).trim().isEmpty ? 'Nhập lý do' : null,
              ),
              if (damaged)
                TextFormField(
                  initialValue: location,
                  maxLength: 100,
                  decoration: const InputDecoration(
                    labelText: 'Vị trí cách ly',
                  ),
                  onChanged: (value) => location = value,
                  validator: (value) => asStr(value).trim().isEmpty
                      ? 'Nhập vị trí cách ly'
                      : null,
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Hủy'),
          ),
          if (existing != null)
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'remove'),
              child: const Text('Bỏ lựa chọn'),
            ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(dialog, 'save');
            },
            child: const Text('Lưu lựa chọn'),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (result == 'remove') {
        transferDrafts.remove(code);
      } else {
        transferDrafts[code] = {
          'cartonCode': code,
          'disposition': disposition,
          'reason': reason.trim(),
          if (damaged) 'quarantineLocation': location.trim(),
        };
      }
    });
    _saveTransferDrafts();
  }

  Future<void> removePickedCarton(WarehouseWork work, List<String> codes,
      {required bool quarantine, bool all = false}) async {
    final form = GlobalKey<FormState>();
    var reason = '';
    var location = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(quarantine
            ? 'Cách ly thùng hỏng'
            : all
                ? 'Xóa lượt quét'
                : 'Xóa thùng đã quét'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(all ? 'Bỏ ${codes.length} thùng đã quét' : codes.single),
            TextFormField(
              maxLength: 300,
              decoration: InputDecoration(
                  labelText: quarantine ? 'Lý do cách ly' : 'Lý do xóa'),
              onChanged: (text) => reason = text.trim(),
              validator: (text) => (text ?? '').trim().isEmpty
                  ? (quarantine ? 'Nhập lý do cách ly' : 'Nhập lý do xóa')
                  : null,
            ),
            if (quarantine)
              TextFormField(
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Vị trí cách ly'),
                onChanged: (text) => location = text.trim(),
                validator: (text) =>
                    (text ?? '').trim().isEmpty ? 'Nhập vị trí cách ly' : null,
              ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState?.validate() == true) {
                Navigator.of(dialog).pop(true);
              }
            },
            child: Text(quarantine ? 'Xác nhận cách ly' : 'Xác nhận xóa'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await act(() async {
      // One request per carton, each with the version the last one returned.
      // A failure stops here; the reload shows what is still on the document.
      final api = ref.read(warehouseDocumentsApiProvider);
      var current = work;
      for (final code in codes) {
        current = await api.removePickedCarton(
            current, code, reason, quarantine ? location : null);
      }
      if (mounted) {
        setState(() => notice = quarantine
            ? 'Đã chuyển thùng vào cách ly.'
            : all
                ? 'Đã xóa lượt quét.'
                : 'Đã xóa thùng đã quét.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(warehouseDocumentProvider(widget.id));
    final user = ref.watch(currentUserProvider);
    final names = ref.watch(warehouseNamesProvider).valueOrNull;
    // Backend only returns sourceDocumentId (Guid); resolve its code from the scoped list.
    final docCodes = {
      for (final x in ref.watch(warehouseDocumentsProvider).valueOrNull ??
          const <WarehouseWork>[])
        x.id: asStr(x.document['code']),
    };
    return AppScaffold(
      appBar: AppHeader(title: const Text('Chứng từ kho')),
      body: AsyncBody(
        value: value,
        onRetry: () => ref.invalidate(warehouseDocumentProvider(widget.id)),
        builder: (w) {
          final d = w.document;
          final own = ownsDocument(user?.warehouseIds, d);
          final transferFailed = w.transportStatus == 'DeliveryFailed';
          final incoming = isIncomingTransfer(
            widget.mode,
            d,
            user?.warehouseIds,
          );
          // Receiving context: the source issue's scans belong to the
          // sending side, even when this keeper also manages that warehouse.
          final showScanWork = own && !incoming;
          final request =
              d['kind'] == 'Request' && d['status'] == 'Open' && own;
          final editable = own && d['status'] == 'Open' && !transferFailed;
          final factoryCartonLines = asMapList(factoryExpectation?['pallets']);
          final byCarton = w.factory;
          final loadingFactoryMode = w.factory &&
              factoryExpectation == null &&
              asStr(d['operationKey']).startsWith('factory-dispatch:');
          final legacyScan = !w.factory;
          final canQuarantinePicked = showScanWork &&
              (d['kind'] == 'Picking' || d['kind'] == 'Issue') &&
              (d['status'] == 'Open' || d['status'] == 'Prepared') &&
              (user?.hasPermission('api:WarehouseDocuments.RemoveCarton') ??
                  false);

          final requiredQuantity = w.lines.fold<num>(
            0,
            (n, l) => n + (l['quantity'] as num? ?? 0),
          );
          final scanned = w.cartons.where((c) => c['scannedAt'] != null).length;
          final transferReceipt =
              d['kind'] == 'Receipt' && d['reason'] == 'Transfer';
          final supplements = {
            for (final row in w.transferSupplements)
              asStr(row['cartonCode']): row,
          };
          final missingTransferCodes = w.cartons
              .where((c) => c['receiptDisposition'] == 'Missing')
              .map((c) => asStr(c['cartonId']))
              .where((code) => !supplements.containsKey(code))
              .toSet();
          String missingTransferLabel(Map<String, dynamic> carton) {
            final supplement = supplements[asStr(carton['cartonId'])];
            final note = carton['receiptReason'];
            if (supplement == null) return 'Thiếu · $note';
            return "Đã nhận bổ sung · ${supplement['receiptCode']} · "
                "${receiptDispositionLabel(supplement['disposition'])} (ban đầu thiếu: $note)";
          }

          final pendingCartons = w.cartons.where(
            (c) => c['receiptDisposition'] == null,
          );
          Map<String, dynamic>? transferDraft(Map<String, dynamic> c) {
            final draft = transferDrafts[asStr(c['cartonId'])];
            return c['receiptDisposition'] == null &&
                    draft?['disposition'] ==
                        (c['scannedAt'] == null ? 'Missing' : 'Damaged')
                ? draft
                : null;
          }

          final cartonExceptions = pendingCartons
              .map(transferDraft)
              .whereType<Map<String, dynamic>>()
              .toList();
          final readyToAccount = pendingCartons
              .where((c) => c['scannedAt'] != null || transferDraft(c) != null)
              .length;
          final canPost = !busy &&
              own &&
              (d['status'] == 'Open' || d['status'] == 'Prepared') &&
              (w.factory
                  ? (byCarton
                      ? (factoryExpectation?['allReceived'] == true)
                      : !loadingFactoryMode && reports.isNotEmpty)
                  : transferReceipt
                      ? readyToAccount > 0
                      : w.cartons.isNotEmpty && scanned == requiredQuantity);
          final list = ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        Text(asStr(d['code']), style: AppText.cardTitle),
                        StatusChip(
                          label: warehouseStatus(d['status']),
                          tone: wkStatusTone(d['status']),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(documentTypeTitle(d), style: AppText.strong),
                    const SizedBox(height: AppSpacing.s10),
                    if (docCodes[asStr(d['sourceDocumentId'])]?.isNotEmpty ==
                        true)
                      KvRow(
                        'Chứng từ nguồn',
                        docCodes[asStr(d['sourceDocumentId'])]!,
                      ),
                    KvRow(
                      'Kho phụ trách',
                      warehouseLabel(user, names, d['warehouseId']),
                    ),
                    if (d['destinationWarehouseId'] != null &&
                        d['destinationWarehouseId'] != d['warehouseId'])
                      KvRow(
                        'Kho đích',
                        warehouseLabel(
                          user,
                          names,
                          d['destinationWarehouseId'],
                        ),
                      ),
                    KvRow('Ngày lập', AppDates.dateTimeText(d['createdAt'])),
                    if (d['postedAt'] != null)
                      KvRow('Ghi sổ', AppDates.dateTimeText(d['postedAt'])),
                    if (d['note'] != null && asStr(d['note']).isNotEmpty)
                      KvRow('Ghi chú', asStr(d['note'])),
                  ],
                ),
              ),
              if (error != null)
                InfoBanner(
                  tone: StatusTone.danger,
                  icon: AppIcons.error,
                  text: error!,
                ),
              if (notice != null)
                InfoBanner(
                  tone: StatusTone.success,
                  icon: AppIcons.success,
                  text: notice!,
                ),
              if (incoming)
                const InfoBanner(
                  text:
                      'Lô hàng này đã được kho gửi xuất đi. Nhấn "Bắt đầu kiểm nhận & quét QR" để mở phiếu nhập kho đích và quét từng carton.',
                ),
              if (request && d['reason'] == 'Transfer')
                const InfoBanner(
                  tone: StatusTone.warning,
                  text:
                      'Đây là Lệnh điều chuyển kho do Admin phát hành. Nhấn "Bắt đầu xuất luân chuyển & quét QR" để bắt đầu soạn và quét carton xuất kho.',
                ),
              if (request && d['reason'] == 'Order')
                const InfoBanner(
                  tone: StatusTone.warning,
                  text:
                      'Đây là Lệnh xuất bán hàng do Admin phát hành từ đơn hàng của Đại lý. Nhấn "Bắt đầu xuất kho & quét QR" để mở phiếu xuất và quét từng carton.',
                ),
              if (d['status'] == 'Posted' && !incoming)
                InfoBanner(
                    text: transferReceipt && missingTransferCodes.isNotEmpty
                        ? 'Phiếu đã ghi sổ. Lịch sử xuất/nhập giữ kết quả kiểm đếm ban đầu. Dùng Nhận bổ sung khi thùng thiếu đến.'
                        : 'Phiếu đã ghi sổ. Đây là lịch sử xuất/nhập, không quét lại.'),
              if (transferReceipt && own && missingTransferCodes.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                            camera = false;
                            transferSupplementCamera =
                                !transferSupplementCamera;
                          }),
                  icon: const Icon(AppIcons.scan),
                  label: const Text('Nhận bổ sung thùng đã báo thiếu'),
                ),
              if (transferSupplementCamera && !busy)
                QrScanView(
                  hint: 'Quét đúng QR của thùng đến muộn',
                  onCode: (code) {
                    if (transferSupplementCamera) {
                      unawaited(receiveLateTransferCarton(
                          w, missingTransferCodes, code));
                    }
                  },
                ),
              if (busy) const LinearProgressIndicator(),
              if (!w.factory ||
                  byCarton ||
                  (reports.any(
                          (row) => isFactoryCartonLine(row['palletCode'])) &&
                      factoryCartonLines.isEmpty))
                const SectionTitle('Hàng trong chứng từ'),
              for (final l in w.factory &&
                      legacyScan &&
                      !reports
                          .any((row) => isFactoryCartonLine(row['palletCode']))
                  ? const <Map<String, dynamic>>[]
                  : w.lines)
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${l['sku']} · ${l['productName']}',
                        style: AppText.strong,
                      ),
                      Text(
                        '${l['batchCode'] ?? l['sourceLotCode'] ?? ''}\nHSD: ${AppDates.dateText(l['expirationDate'])} · ${formatQuantity(l['quantity'])} thùng',
                        style: AppText.bodySmall,
                      ),
                    ],
                  ),
                ),
              if (byCarton) ...[
                const SectionTitle('Kiểm đếm thùng carton'),
                for (final line in factoryCartonLines)
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${line['sku']} · ${line['batchCode']}',
                            style: AppText.strong),
                        Text('${line['cartonCount']} thùng dự kiến'),
                        if (line['received'] == true)
                          Text(
                              'Đạt ${line['acceptedCount']} · Thiếu ${line['missingCount']} · Hỏng ${line['damagedCount']} · Dư ${line['excessCount']}'),
                        if (editable && line['received'] != true)
                          OutlinedButton(
                            onPressed:
                                busy ? null : () => _countCartons(w, line),
                            child: const Text('Kiểm đếm'),
                          ),
                      ],
                    ),
                  ),
              ],
              if (own && factorySupplementReports.isNotEmpty) ...[
                const SectionTitle('Nhận bổ sung theo phiếu thiếu'),
                for (final shortage in factorySupplementReports)
                  if (!isFactoryCartonLine(shortage['palletCode']) &&
                      ((shortage['outstandingReplacementCartonCodes'] ??
                                  shortage['missingCartonCodes']) as List?)
                              ?.isNotEmpty ==
                          true)
                    for (final pallet in {
                      if ((shortage['missingCartonCodes'] as List?)
                              ?.isNotEmpty ==
                          true)
                        asStr(shortage['palletCode']),
                      for (final dispatch
                          in asMapList(shortage['replacementDispatches']))
                        for (final code
                            in (dispatch['palletCodes'] as List?) ?? const [])
                          if (!isFactoryCartonLine(code)) asStr(code),
                    })
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => _countCartons(
                                w,
                                {
                                  'code': pallet,
                                  'batchCode': shortage['batchCode'] ?? pallet,
                                  'cartonCount': ((shortage[
                                              'outstandingReplacementCartonCodes'] ??
                                          shortage[
                                              'missingCartonCodes']) as List)
                                      .length,
                                },
                                shortage: shortage),
                        icon: const Icon(AppIcons.scan),
                        label: const Text('Quét từng thùng nhận bù'),
                      ),
                for (final shortage in factorySupplementReports)
                  for (final dispatch
                      in asMapList(shortage['replacementDispatches']))
                    for (final line in asMapList(dispatch['lines']))
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${dispatch['code']} · ${line['batchCode']}',
                                style: AppText.strong),
                            Text('${line['cartonCount']} thùng xuất bù'),
                            if (asMapList(shortage['supplements']).any(
                                (receipt) =>
                                    receipt['palletCode'] == line['code'] &&
                                    receipt['closedDispatchCartonCount'] !=
                                        null))
                              const Text('Đã đối chiếu')
                            else
                              OutlinedButton(
                                onPressed: busy
                                    ? null
                                    : () => _countCartons(w, line,
                                        shortage: shortage),
                                child: const Text('Kiểm đếm thùng bù'),
                              ),
                          ],
                        ),
                      ),
              ],
              if (legacyScan &&
                  editable &&
                  (d['kind'] == 'Receipt' ||
                      (d['kind'] == 'Picking' || d['kind'] == 'Issue')))
                FilledButton.icon(
                  onPressed:
                      busy ? null : () => setState(() => camera = !camera),
                  icon: const Icon(AppIcons.scan),
                  label: const Text(
                    'Quét carton thực tế',
                  ),
                ),
              // Camera stays open between scans; a code read while one is being
              // saved is ignored (the keeper simply scans it again).
              if (legacyScan && editable && camera)
                QrScanView(
                  allowManual: false,
                  hint: 'Quét QR từng thùng',
                  demoCodes: w.demoCartonIds ?? const <String>[],
                  // Each scan bumps the document version; chain them.
                  onDemoScan: (codes, count) => act(() async {
                    final api = ref.read(warehouseDocumentsApiProvider);
                    var current = w;
                    for (final code in codes) {
                      current = await api.scanCarton(current, code);
                    }
                    if (mounted) {
                      setState(() => notice =
                          'Đã ghi nhận ${codes.length} thùng. Chờ xác nhận ghi sổ.');
                    }
                  }, keepCamera: true),
                  onCode: (code) => act(() async {
                    await ref
                        .read(warehouseDocumentsApiProvider)
                        .scanCarton(w, code);
                    if (mounted) {
                      if (context.mounted) {
                        showAppSnack(context, 'Đã quét $code');
                      }
                      setState(() =>
                          notice = 'Đã ghi nhận thùng. Chờ xác nhận ghi sổ.');
                    }
                  }, keepCamera: true),
                ),
              // Source-side issue progress is not this keeper's receipt progress.
              if (!w.factory && showScanWork)
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Tiến độ quét', style: AppText.strong),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Đã quét $scanned / ${formatQuantity(requiredQuantity)} thùng',
                        style: AppText.bodySmall,
                      ),
                      if (transferReceipt) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Đạt ${w.cartons.where((c) => c['receiptDisposition'] == 'Accepted' || !w.pending && c['receiptDisposition'] == null && c['scannedAt'] != null).length + w.transferSupplements.where((row) => row['disposition'] == 'Accepted').length} · '
                          'Cách ly ${w.cartons.where((c) => c['receiptDisposition'] == 'Damaged').length + w.transferSupplements.where((row) => row['disposition'] == 'Damaged').length} · '
                          'Thiếu ${missingTransferCodes.length} · '
                          'Chờ ghi nhận ${w.pending ? pendingCartons.length : 0}',
                        ),
                      ],
                      const SizedBox(height: AppSpacing.xs),
                      LinearProgressIndicator(
                        value: requiredQuantity > 0
                            ? (scanned / requiredQuantity).clamp(0, 1)
                            : 0,
                      ),
                    ],
                  ),
                ),
              if (canQuarantinePicked && !w.factory && scanned > 0)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => removePickedCarton(
                          w,
                          [
                            for (final c in w.cartons)
                              if (c['scannedAt'] != null) asStr(c['cartonId'])
                          ],
                          quarantine: false,
                          all: true),
                  child: const Text('Xóa lượt quét'),
                ),
              if (showScanWork && !w.factory)
                for (final c in w.cartons)
                  AppCard(
                    child: Row(
                      children: [
                        Icon(
                          c['scannedAt'] == null
                              ? AppIcons.radioOff
                              : AppIcons.success,
                          color: c['scannedAt'] == null
                              ? AppColors.textMuted
                              : AppColors.success,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(asStr(c['cartonId']), style: AppText.strong),
                              Text(
                                  switch (c['receiptDisposition']) {
                                    'Accepted' => 'Đạt · Đã nhập kho',
                                    'Damaged' =>
                                      "Cách ly · ${c['quarantineLocation']} · ${c['receiptReason']}",
                                    'Missing' => missingTransferLabel(c),
                                    _ => c['scannedAt'] == null
                                        ? 'Chưa quét'
                                        : 'Đã quét: ${AppDates.dateTimeText(c['scannedAt'])}',
                                  },
                                  style: AppText.mutedSmall),
                              if (transferReceipt &&
                                  editable &&
                                  c['receiptDisposition'] == null)
                                TextButton(
                                  onPressed:
                                      busy ? null : () => editTransferCarton(c),
                                  child: Text(
                                    transferDraft(c) != null
                                        ? 'Sửa lựa chọn ${c['scannedAt'] != null ? 'cách ly' : 'thiếu'}'
                                        : c['scannedAt'] != null
                                            ? 'Hỏng · cách ly'
                                            : 'Xác nhận thiếu',
                                  ),
                                ),
                              if (canQuarantinePicked && c['scannedAt'] != null)
                                Wrap(children: [
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => removePickedCarton(
                                            w, [asStr(c['cartonId'])],
                                            quarantine: false),
                                    child: const Text('Xóa thùng đã quét'),
                                  ),
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => removePickedCarton(
                                            w, [asStr(c['cartonId'])],
                                            quarantine: true),
                                    child: const Text('Cách ly thùng hỏng'),
                                  ),
                                ]),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              if (transferFailed)
                const InfoBanner(
                  tone: StatusTone.warning,
                  icon: AppIcons.warning,
                  text: 'Giao luân chuyển thất bại. Chờ điều phối giao lại.',
                ),
              if (!transferFailed && own && w.pending && !canPost)
                InfoBanner(
                  tone: StatusTone.warning,
                  icon: AppIcons.warning,
                  text: w.factory
                      ? 'Cần xác nhận số thùng trên từng dòng trước khi ghi sổ phiếu.'
                      : transferReceipt
                          ? 'Quét thùng đã đến hoặc xác nhận thùng thiếu để ghi nhận đợt nhập.'
                          : 'Cần quét đủ ${formatQuantity(requiredQuantity)} thùng (đã quét $scanned/${formatQuantity(requiredQuantity)}) để ghi sổ.',
                ),
              if (scanHistory.isNotEmpty)
                const SectionTitle('Lịch sử kiểm đếm'),
              for (final s in scanHistory)
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Ghi nhận kiểm đếm', style: AppText.strong),
                      Text(
                        '${s['scannedByName']} · ${AppDates.dateTimeText(s['scannedAt'])}',
                        style: AppText.mutedSmall,
                      ),
                    ],
                  ),
                ),
              if (w.factory && reports.isNotEmpty) ...[
                const SectionTitle('Thùng đã kiểm đếm theo lô'),
                for (final batch in reports
                    .map((row) => asStrOrNull(row['batchCode']))
                    .toSet())
                  ExpansionTile(
                    key: ValueKey(batch),
                    title:
                        Text(batch == null ? 'Chưa xác định lô' : 'Lô $batch'),
                    children: [
                      for (final row in reports.where(
                          (row) => asStrOrNull(row['batchCode']) == batch))
                        for (final carton in asMapList(row['cartons']))
                          ListTile(
                            title: Text(asStr(carton['cartonCode'])),
                            subtitle: Text(
                                receiptDispositionLabel(carton['disposition'])),
                          ),
                    ],
                  ),
              ],
            ],
          );
          final showPost = own &&
              !transferFailed &&
              w.pending &&
              (d['kind'] == 'Receipt' ||
                  (d['kind'] == 'Picking' || d['kind'] == 'Issue'));
          final showStart = request || (incoming && !transferFailed);
          if (!showPost && !showStart) return list;
          // Pinned so the main actions stay visible while scrolling long line/carton lists.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: list),
              DecoratedBox(
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.divider)),
                ),
                child: SafeArea(
                  minimum: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppSpacing.sm,
                    children: [
                      if (showStart)
                        FilledButton.icon(
                          icon: const Icon(AppIcons.scan),
                          onPressed: busy
                              ? null
                              : () => act(() async {
                                    final child = await ref
                                        .read(warehouseDocumentsApiProvider)
                                        .child(w.id);
                                    if (context.mounted) {
                                      context.pushReplacement(
                                        '/wk/document/${child.id}?mode=${widget.mode ?? ''}&scan=1',
                                      );
                                    }
                                  }),
                          label: Text(
                            incoming
                                ? 'Bắt đầu kiểm nhận & quét QR'
                                : d['reason'] == 'Transfer'
                                    ? 'Bắt đầu xuất luân chuyển & quét QR'
                                    : 'Bắt đầu xuất kho & quét QR',
                          ),
                        ),
                      if (showPost)
                        FilledButton(
                          onPressed: canPost
                              ? () => act(() async {
                                    final result = await ref
                                        .read(warehouseDocumentsApiProvider)
                                        .post(
                                          w,
                                          cartonExceptions: transferReceipt
                                              ? cartonExceptions
                                              : null,
                                        );
                                    transferDrafts.clear();
                                    _saveTransferDrafts();
                                    if (context.mounted && result.id != w.id) {
                                      context.pushReplacement(
                                        '/wk/document/${result.id}?mode=${widget.mode ?? ''}',
                                      );
                                    } else if (mounted) {
                                      setState(
                                        () => notice = transferReceipt &&
                                                result.pending
                                            ? 'Đã ghi nhận đợt nhập. Các thùng còn chờ có thể được ghi nhận sau.'
                                            : 'Đã ghi sổ chứng từ.',
                                      );
                                    }
                                  })
                              : null,
                          child: Text(
                            d['kind'] == 'Receipt'
                                ? (d['reason'] == 'Transfer'
                                    ? (readyToAccount > 0 &&
                                            readyToAccount <
                                                pendingCartons.length
                                        ? 'Ghi nhận đợt nhập'
                                        : 'Xác nhận nhập kho & ghi sổ PNK')
                                    : 'Hoàn tất phiếu nhập kho')
                                : (d['reason'] == 'Transfer'
                                    ? 'Xác nhận xuất luân chuyển & ghi sổ PXK'
                                    : 'Xác nhận xuất và ghi sổ PXK'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A posted transfer issue opened from "Nhập luân chuyển" by a keeper of its
/// destination warehouse: the receipt has not been opened yet.
bool isIncomingTransfer(
  String? mode,
  Map<String, dynamic> doc,
  List<String>? warehouseIds,
) =>
    mode == 'transferReceipt' &&
    doc['kind'] == 'Issue' &&
    doc['reason'] == 'Transfer' &&
    doc['status'] == 'Posted' &&
    (warehouseIds?.contains(doc['destinationWarehouseId']) ?? false);

/// Whether the document's operating warehouse is in the keeper's scope.
bool ownsDocument(List<String>? warehouseIds, Map<String, dynamic> doc) =>
    warehouseIds?.contains(doc['warehouseId']) ?? false;
