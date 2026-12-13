import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/data/models/delivery_plan.dart';

void main() {
  test(
      'customer acknowledgement carries deadline, cancellation and booking terms',
      () {
    final plan = DeliveryPlanInfo.fromJson({
      'status': 'Approved',
      'version': 4,
      'termsAcknowledgement': 'v4-token',
      'terms': {
        'latestArrivalDate': '2026-12-20',
        'bookingRequired': true,
        'maximumDeliveries': 3
      },
      'proposedCancelledQuantity': 5,
      'cancelledQuantity': 2,
      'demandLines': [
        {'sku': 'SKU001', 'proposedCancelledQuantity': 5}
      ],
      'waves': []
    });
    expect(plan.termsAcknowledgement, 'v4-token');
    expect(plan.terms['latestArrivalDate'], '2026-12-20');
    expect(plan.proposedCancelledQuantity, 5);
    expect(plan.cancelledQuantity, 2);
    expect(plan.demandLines.single['sku'], 'SKU001');
  });
}
