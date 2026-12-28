import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/features/common/notifications/notification_bell_button.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_api.dart';
import 'package:fscm_mobile/features/warehouse/documents/factory_requests_screen.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_screen.dart';
import 'package:fscm_mobile/features/warehouse/widgets/wk_widgets.dart';
import 'package:fscm_mobile/features/warehouse/returns/replacement_picking_screen.dart';
import 'package:fscm_mobile/features/warehouse/returns/warehouse_returns_api.dart';
import 'package:fscm_mobile/features/warehouse/returns/warehouse_returns_screen.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';

class WkHomeScreen extends ConsumerWidget {
  const WkHomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final documents = ref.watch(warehouseDocumentsProvider);
    final arrivals = ref.watch(factoryArrivalsProvider);
    final scope = user?.warehouseIds ?? <String>[];
    return AppScaffold(
      appBar: AppHeader(
          titleSpacing: AppSpacing.lg,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Công việc kho',
                  style: AppText.pageTitle.copyWith(color: AppColors.text)),
              if ((user?.scopeText ?? '').isNotEmpty)
                Text(user!.scopeText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.mutedSmall),
            ],
          ),
          actions: const [NotificationBellButton()]),
      body: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(warehouseDocumentsProvider);
            ref.invalidate(factoryRequestsProvider);
            await ref.read(warehouseDocumentsProvider.future);
          },
          child: AsyncBody(
              value: documents,
              onRetry: () => ref.invalidate(warehouseDocumentsProvider),
              builder: (all) {
                final pending = all
                    .where((w) =>
                        w.pending &&
                        scope.contains(w.document['warehouseId']) &&
                        (w.document['kind'] != 'Request' ||
                            !all.any((child) =>
                                child.document['sourceDocumentId'] == w.id)))
                    .toList();
                final incoming = all
                    .where((w) =>
                        w.document['reason'] == 'Transfer' &&
                        w.document['kind'] == 'Issue' &&
                        w.document['status'] == 'Posted' &&
                        scope.contains(w.document['destinationWarehouseId']) &&
                        !all.any((r) => r.document['sourceDocumentId'] == w.id))
                    .length;
                final cartonCount = arrivals.valueOrNull?.fold<int>(
                    0, (total, line) => total + asInt(line['cartonCount']));
                return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    children: [
                      Text('Xin chào, ${user?.fullName ?? ''}',
                          style:
                              AppText.display.copyWith(color: AppColors.text)),
                      const SizedBox(height: AppSpacing.md),
                      // Activity summary from the data already loaded above.
                      _summary(context, <Widget>[
                        WkStatCard(
                            label: 'Cần xử lý',
                            value: '${pending.length}',
                            color: AppColors.primary),
                        WkStatCard(
                            label: 'Thùng chờ nhập',
                            value: cartonCount == null ? '—' : '$cartonCount'),
                        WkStatCard(
                            label: 'Chuyến đang đến',
                            value: '$incoming',
                            color: AppColors.info),
                      ]),
                      const SectionTitle('Chọn nghiệp vụ'),
                      if (user?.hasPermission('stocktakes') == true)
                        WkOperationCard(
                            icon: AppIcons.stocktake,
                            title: 'Kiểm kê & đối soát kho',
                            summary:
                                'Đếm tồn thực tế, quét QR và gửi kết quả duyệt.',
                            onTap: () => context.push(AppRoutes.wkStocktakes)),
                      WkOperationCard(
                          icon: AppIcons.delivery,
                          title: FactoryRequestsScreen.title,
                          summary: cartonCount == null
                              ? 'Xem các phiếu xuất nhà máy chờ kiểm đếm.'
                              : '$cartonCount thùng chờ nhập',
                          onTap: () =>
                              context.push(FactoryRequestsScreen.path)),
                      for (final operation in WarehouseOperation.values)
                        WkOperationCard(
                            icon: operation.index < 2
                                ? AppIcons.inbound
                                : AppIcons.outbound,
                            title: operation.title,
                            summary: operation ==
                                    WarehouseOperation.factoryReceipt
                                ? '${pending.where((w) => operation.includes(w.document)).length} phiếu nhập đang kiểm đếm'
                                : operation ==
                                        WarehouseOperation.transferReceipt
                                    ? '$incoming chuyến chờ mở PNK · ${pending.where((w) => operation.includes(w.document)).length} phiếu đang xử lý'
                                    : '${pending.where((w) => operation.includes(w.document)).length} yêu cầu / PXK cần xử lý',
                            onTap: () => context
                                .push('/wk/documents/${operation.name}')),
                      if (user?.hasPermission('mobile-wk-operations') == true &&
                          user?.hasPermission(listWarehouseReturns) == true)
                        WkOperationCard(
                          icon: AppIcons.warehouseReturn,
                          title: 'Nhập trả',
                          summary: 'Quét carton, kiểm đếm và ghi sổ hàng trả.',
                          onTap: () =>
                              context.push(WarehouseReturnsScreen.path),
                        ),
                      if (user?.hasPermission('mobile-wk-picking') == true &&
                          user?.hasPermission(listReplacementPicking) == true)
                        WkOperationCard(
                          icon: AppIcons.product,
                          title: 'Soạn hàng bù / đổi',
                          summary:
                              'Quét carton thay thế và bàn giao cho Điều phối.',
                          onTap: () =>
                              context.push(ReplacementPickingScreen.path),
                        ),
                      const SectionTitle('Chứng từ cần xử lý'),
                      if (pending.isEmpty)
                        const AppCard(
                            child: Text('Không có chứng từ đang chờ xử lý.',
                                style: AppText.muted)),
                      for (final w in pending.take(5))
                        WkDocumentCard(
                            code: asStr(w.document['code']),
                            statusLabel: warehouseStatus(w.document['status']),
                            tone: wkStatusTone(w.document['status']),
                            subtitle: w.document['kind'] == 'Request'
                                ? (w.document['reason'] == 'Transfer'
                                    ? 'Lệnh điều chuyển · Bấm để bắt đầu xuất'
                                    : 'Lệnh xuất đơn · Bấm để bắt đầu xuất')
                                : w.document['kind'] == 'Receipt'
                                    ? (w.document['reason'] == 'Transfer'
                                        ? 'Phiếu nhập luân chuyển đang xử lý'
                                        : 'Phiếu nhập từ nhà máy đang xử lý')
                                    : (w.document['reason'] == 'Transfer'
                                        ? 'Phiếu xuất luân chuyển đang xử lý'
                                        : 'Phiếu xuất bán hàng đang xử lý'),
                            onTap: () => context.push('/wk/document/${w.id}')),
                      const SizedBox(height: AppSpacing.md),
                      // Owner decision pending (Baseline: no QR button on the
                      // Warehouse home): kept exactly as it was.
                      OutlinedButton.icon(
                          onPressed: () =>
                              context.push(AppRoutes.wkLabelLookup),
                          icon: const Icon(AppIcons.search),
                          label: const Text('Tra cứu QR')),
                      const SizedBox(height: AppSpacing.md),
                      if (isHugeText(context))
                        const ExpansionTile(
                          title: Text('Hướng dẫn quy trình'),
                          children: <Widget>[InfoBanner(text: _guidance)],
                        )
                      else
                        const InfoBanner(text: _guidance),
                    ]);
              })),
    );
  }

  static const String _guidance =
      'Đơn bán hàng và điều chuyển kho do Admin phát hành lệnh trước. Mở lệnh để bắt đầu xuất; chỉ ghi sổ sau khi quét đủ hàng.';

  /// Three number cards: side by side, or stacked at very large text.
  Widget _summary(BuildContext context, List<Widget> cards) {
    // One TalkBack stop per card: label then number.
    final read = [for (final card in cards) MergeSemantics(child: card)];
    if (isHugeText(context)) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final card in read)
          Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.s10),
              child: card),
      ]);
    }
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < read.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: AppSpacing.s10),
          Expanded(child: read[i]),
        ],
      ]),
    );
  }
}
