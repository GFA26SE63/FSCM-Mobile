import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';

final backorderStopOffersProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, orderId) async {
  final user = ref.watch(currentUserProvider);
  if (user?.hasPermission('api:WarehouseDocuments.ListBackorderStops') !=
      true) {
    return [];
  }
  return asMapList(await ref
      .watch(apiClientProvider)
      .get('/warehouse-documents/backorder-stop-offers/$orderId'));
});

class BackorderStopOffers extends ConsumerWidget {
  const BackorderStopOffers(
      {super.key, required this.orderId, required this.onDecision});

  final String orderId;
  final VoidCallback onDecision;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offers = ref.watch(backorderStopOffersProvider(orderId));
    final canDecide = ref
            .watch(currentUserProvider)
            ?.hasPermission('api:WarehouseDocuments.DecideBackorderStop') ??
        false;
    return offers.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => TextButton(
        onPressed: () => ref.invalidate(backorderStopOffersProvider(orderId)),
        child: const Text('Tải lại đề nghị dừng giao bù'),
      ),
      data: (rows) => Column(
        children: [
          for (final offer in rows)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Đề nghị dừng giao bù',
                      style: Theme.of(context).textTheme.titleMedium),
                  Text('${asStr(offer['documentCode'])} · Kho '
                      '${asStr(offer['warehouseCode'])}'),
                  for (final line in asMapList(offer['lines']))
                    Text('${asStr(line['sku'])} · '
                        '${asDouble(line['quantity']).toStringAsFixed(0)} thùng · '
                        '${_money(asDouble(line['lockedAmount']))}'),
                  Text(asStr(offer['reason'])),
                  if (canDecide)
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => _decide(context, ref, offer, false),
                          child: const Text('Tiếp tục chờ'),
                        ),
                        FilledButton(
                          onPressed: () => _decide(context, ref, offer, true),
                          child: const Text('Đồng ý dừng giao bù'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _decide(BuildContext context, WidgetRef ref,
      Map<String, dynamic> offer, bool accepted) async {
    final client = ref.read(apiClientProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(accepted ? 'Dừng giao bù?' : 'Tiếp tục chờ giao bù?'),
        content: Text(accepted
            ? 'Kho sẽ dừng giao các thùng trên đề nghị. Hệ thống sẽ giảm phần chưa thu hoặc lập phiếu hoàn phần tiền đã thu.'
            : 'Kho sẽ giữ các thùng chưa giao để tiếp tục giao bù.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Xác nhận'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      final decision = asMap(await client.post(
        '/warehouse-documents/backorder-stop-offers/$orderId/${asStr(offer['id'])}',
        body: {'accepted': accepted},
      ));
      if (!context.mounted) return;
      ref.invalidate(backorderStopOffersProvider(orderId));
      onDecision();
      final reduction = asDouble(decision['debtOffset']);
      final refund = asDouble(decision['refund']);
      showAppSnack(
        context,
        accepted
            ? 'Đã dừng giao bù. Giảm công nợ ${_money(reduction)}. '
                'Chờ hoàn ${_money(refund)}.'
            : 'Đã xác nhận tiếp tục chờ giao bù.',
      );
    } catch (error) {
      if (context.mounted) {
        showAppSnack(context, error.toString(), error: true);
      }
    }
  }

  String _money(double amount) =>
      '${amount.toStringAsFixed(amount == amount.round() ? 0 : 2)} đ';
}
