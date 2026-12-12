import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/models/delivery_plan.dart';

void main() {
  test(
      'demand SO and delivery order retain document links through serialization',
      () {
    final demand = Order.fromJson({'id': 'so', 'isDemandOrder': true});
    expect(demand.isDemandOrder, isTrue);
    expect(Order.fromJson(demand.toJson()).isDemandOrder, isTrue);
    final delivery = Order.fromJson({'id': 'do', 'parentSalesOrderId': 'so'});
    expect(delivery.copyWith().parentSalesOrderId, 'so');
  });
  test('forecast wave has no invented amount or ready execution link', () {
    final plan = DeliveryPlanInfo.fromJson({
      'status': 'Approved',
      'version': 3,
      'orderedQuantity': 100,
      'receivedQuantity': 40,
      'remainingQuantity': 60,
      'waves': [
        {
          'id': 'w',
          'sequence': 2,
          'lines': [
            {'sku': 'SKU1', 'quantity': 60, 'sourceKind': 'Production'}
          ]
        }
      ],
    });
    expect(plan.version, 3);
    expect(plan.waves.single.officialAmount, isNull);
    expect(plan.waves.single.documentCode, isEmpty);
    expect(plan.remainingQuantity, 60);
  });
}
