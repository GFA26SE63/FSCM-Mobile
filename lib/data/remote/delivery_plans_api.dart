import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/core/network/api_client.dart';
import 'package:fscm_mobile/data/models/delivery_billing.dart';
import 'package:fscm_mobile/data/models/delivery_plan.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/repositories/data_version.dart';

final deliveryPlanProvider = FutureProvider.autoDispose
    .family<DeliveryPlanInfo, String>((ref, orderId) async {
  ref.watch(dataVersionProvider);
  final data =
      await ref.watch(apiClientProvider).get('/orders/$orderId/delivery-plan');
  return DeliveryPlanInfo.fromJson(asMap(data));
});

final deliveryBillingProvider = FutureProvider.autoDispose
    .family<DeliveryBilling?, String>((ref, orderId) async {
  ref.watch(dataVersionProvider);
  final data = await ref
      .watch(apiClientProvider)
      .get('/orders/$orderId/delivery-plan/billing');
  return DeliveryBilling.tryParse(data);
});

Future<void> confirmDeliveryPlan(WidgetRef ref, String orderId, int version,
    {String? termsAcknowledgement}) async {
  await ref
      .read(apiClientProvider)
      .post('/orders/$orderId/delivery-plan/confirm', body: {
    'expectedVersion': version,
    if (termsAcknowledgement != null)
      'termsAcknowledgement': termsAcknowledgement
  });
  ref.invalidate(deliveryPlanProvider(orderId));
}
