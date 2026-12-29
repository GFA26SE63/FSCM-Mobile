import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/app_select.dart';
import 'package:fscm_mobile/shared/widgets/warehouse_picker_field.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:fscm_mobile/core/utils/numbers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/features/warehouse/widgets/wk_widgets.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';
import 'factory_requests_screen.dart';
import 'warehouse_documents_api.dart';
import '../returns/replacement_picking_screen.dart';
import '../returns/warehouse_returns_api.dart';
import '../returns/warehouse_returns_screen.dart';
import 'warehouse_document_labels.dart';

// The list is the entry point; importers get the detail screen with it.
export 'warehouse_document_labels.dart';
export 'warehouse_document_screen.dart';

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
                    // The tick costs the room the label needs.
                    showSelectedIcon: !isHugeText(context),
                    segments: const [
                      ButtonSegment(
                          value: false,
                          label: FittedBox(
                              fit: BoxFit.scaleDown, child: Text('Cần xử lý'))),
                      ButtonSegment(
                          value: true,
                          label: FittedBox(
                              fit: BoxFit.scaleDown, child: Text('Lịch sử'))),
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
    final filters = <Widget>[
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
    ];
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
          // Folded at very large text, where they would push every document
          // off the screen.
          if (isHugeText(context))
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Bộ lọc'),
              initiallyExpanded: !f.isEmpty,
              children: filters,
            )
          else
            ...filters,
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
