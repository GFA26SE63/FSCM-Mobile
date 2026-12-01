import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';

final pickingLotOffersProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, orderId) async {
  final user = ref.watch(currentUserProvider);
  if (user?.hasPermission('api:WarehouseDocuments.ListPickingLotOffers') !=
      true) {
    return [];
  }
  return asMapList(await ref
      .watch(apiClientProvider)
      .get('/warehouse-documents/picking-lot-offers/$orderId'));
});

class PickingLotOffers extends ConsumerWidget {
  const PickingLotOffers({super.key, required this.orderId});
  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offers = ref.watch(pickingLotOffersProvider(orderId));
    return offers.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => TextButton(
        onPressed: () => ref.invalidate(pickingLotOffersProvider(orderId)),
        child: const Text('Tải lại đề xuất đổi lô'),
      ),
      data: (rows) => Column(
        children: [
          for (final row in rows)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Đề xuất đổi lô · ${asStr(row['sku'])}',
                      style: Theme.of(context).textTheme.titleMedium),
                  Text('Lô ${asStr(row['batchCode'])} · '
                      '${asDouble(row['quantity']).toStringAsFixed(0)} thùng'),
                  Text('Hạn dùng ${asStr(row['expirationDate'])} · '
                      '${asDouble(row['lockedAmount']).toStringAsFixed(0)} đ'),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                          onPressed: () => decide(context, ref, row, false),
                          child: const Text('Từ chối')),
                      FilledButton(
                          onPressed: () => decide(context, ref, row, true),
                          child: const Text('Đồng ý đổi lô')),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> decide(BuildContext context, WidgetRef ref,
      Map<String, dynamic> offer, bool accepted) async {
    final client = ref.read(apiClientProvider);
    final decision = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(accepted ? 'Đồng ý đổi lô?' : 'Từ chối đổi lô?'),
        content: Text('Lô ${asStr(offer['batchCode'])}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Quay lại')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Xác nhận')),
        ],
      ),
    );
    if (decision != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await client.post(
        '/warehouse-documents/picking-lot-offers/$orderId/${asStr(offer['id'])}',
        body: {'accepted': accepted},
      );
      if (context.mounted) {
        ref.invalidate(pickingLotOffersProvider(orderId));
        messenger
            .showSnackBar(const SnackBar(content: Text('Đã gửi quyết định.')));
      }
    } catch (error) {
      if (context.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }
}
