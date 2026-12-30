import 'package:flutter/material.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/retailer_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fscm_mobile/data/repositories/catalog_repository.dart';
import 'package:fscm_mobile/features/sales/products/catalog_sync_button.dart';
import 'package:fscm_mobile/features/sales/retailers/widgets/retailer_order_action.dart';
import 'package:fscm_mobile/features/sales/retailers/widgets/retailer_summary_card.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/empty_state.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';

class RetailerDetailScreen extends ConsumerWidget {
  const RetailerDetailScreen({
    super.key,
    required this.code,
  });

  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(catalogProvider);

    return AppScaffold(
      appBar: AppHeader(
        title: const Text('Chi tiết điểm bán'),
        actions: const [CatalogSyncButton()],
      ),
      body: AsyncBody<CatalogData>(
        value: catalog,
        onRetry: () => ref.invalidate(catalogProvider),
        builder: (data) {
          final retailer = data.retailer(code);

          if (!data.hasSnapshot || retailer == null) {
            return const EmptyState(
              icon: AppIcons.store,
              title: 'Không có điểm bán trong dữ liệu đồng bộ hiện tại',
              message:
                  'Điểm bán có thể chưa được tải hoặc phân công đã thay đổi. '
                  'Hãy cập nhật dữ liệu.',
            );
          }

          return ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              RetailerSummaryCard(retailer: retailer),
              if (retailer.id.isNotEmpty)
                AppCard(child: RetailerImage(id: retailer.id)),
              const SectionTitle('Thông tin điểm bán'),
              AppCard(
                child: Column(
                  children: [
                    KvRow('Mã điểm bán', retailer.code),
                    KvRow(
                      'Địa chỉ',
                      retailer.address.isEmpty
                          ? 'Chưa có địa chỉ'
                          : retailer.address,
                    ),
                    KvRow('Trạng thái', retailer.statusLabel),
                    KvRow(
                      'Công nợ',
                      retailer.creditAllowed
                          ? 'Kỳ hạn ${retailer.creditTerm} ngày'
                          : 'Không mua công nợ',
                    ),
                  ],
                ),
              ),
              const SectionTitle('Đặt hàng'),
              RetailerOrderAction(
                key: ValueKey(retailer.id),
                retailer: retailer,
              ),
            ],
          );
        },
      ),
    );
  }
}
