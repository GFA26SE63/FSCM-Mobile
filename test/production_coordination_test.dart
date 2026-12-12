import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/data/models/delivery_plan.dart';

void main() {
  test('queued impact retains cutoff and reconfirmation details', () {
    final plan = DeliveryPlanInfo.fromJson({
      'status': 'Queued',
      'cutoffAt': '2026-12-12T06:00:00Z',
      'plannedAt': '2026-12-12T02:00:00Z',
      'impactReason': 'Production reduced',
      'requiresReconfirmation': true,
      'waves': [],
    });
    expect(plan.cutoffAt, DateTime.utc(2026, 12, 12, 6));
    expect(plan.plannedAt, DateTime.utc(2026, 12, 12, 2));
    expect(plan.impactReason, 'Production reduced');
    expect(plan.requiresReconfirmation, isTrue);
    expect(plan.canWithdraw, isTrue);
  });
  test('forecast is never physical stock and explicit server denial wins', () {
    final stock = DeliveryWaveInfo.fromJson({
      'lines': [
        {'sourceKind': 'Inventory'}
      ]
    });
    final denied = DeliveryWaveInfo.fromJson({
      'canPrepare': false,
      'lines': [
        {'sourceKind': 'Inventory'}
      ]
    });
    final future = DeliveryWaveInfo.fromJson({
      'lines': [
        {'sourceKind': 'Production'}
      ]
    });
    expect(stock.canPrepare, isTrue);
    expect(denied.canPrepare, isFalse);
    expect(future.canPrepare, isFalse);
    expect(DeliveryPlanInfo.fromJson({}).requiresReconfirmation, isFalse);
  });
  test(
      'active execution blocks parent withdrawal while cancelled child allows it',
      () {
    DeliveryPlanInfo plan(String status) => DeliveryPlanInfo.fromJson({
          'status': 'Confirmed',
          'waves': [
            {'executionOrderId': 'do', 'executionStatus': status}
          ]
        });
    expect(plan('Quoted').canWithdraw, isFalse);
    expect(plan('Withdrawn').canWithdraw, isTrue);
    expect(DeliveryPlanInfo.fromJson({'status': 'Completed'}).canWithdraw,
        isFalse);
  });
}
