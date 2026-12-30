import 'package:flutter/material.dart';
import 'package:fscm_mobile/data/models/order_availability.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:intl/intl.dart';

class OrderAllocationIssueScreen extends StatelessWidget {
  const OrderAllocationIssueScreen({
    super.key,
    this.products = const [],
    this.failure,
    this.orderCode,
  });

  final List<({ProductAvailability stock, String name, int requested})>
      products;
  final String? failure;
  final String? orderCode;

  @override
  Widget build(BuildContext context) {
    final hours = NumberFormat('0.00', 'vi_VN');
    final quantity = NumberFormat.decimalPattern('vi_VN');
    final text = Theme.of(context).textTheme;

    return AppScaffold(
      appBar: AppHeader(title: const Text('Không thể phân bổ đơn hàng')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            orderCode == null
                ? 'Bước kiểm tra trước khi gửi đơn chưa đạt. Giỏ hàng đã được giữ nguyên.'
                : 'Đơn $orderCode đã được ghi nhận nhưng phân bổ chưa thành công.',
          ),
          const SizedBox(height: 12),
          if (failure != null) AppCard(child: Text(failure!)),
          for (final product in products)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(product.stock.sku, style: text.labelLarge),
                  Text(product.name, style: text.titleMedium),
                  const SizedBox(height: 8),
                  Text('Đặt ${quantity.format(product.requested)} thùng · '
                      'Đủ điều kiện ${quantity.format(product.stock.quantity)} thùng'),
                  for (final reason in {
                    for (final warehouse in product.stock.warehouses)
                      if (warehouse.unavailableReason != null &&
                          (warehouse.unavailableReason != 'BelowMlor' ||
                              product.stock.mlorShortfall == null))
                        warehouse.reasonLabel,
                  })
                    Text(reason),
                  if (product.stock.mlorShortfall case final shortfall?) ...[
                    const Text('Hạn dùng khi giao không đạt mức tối thiểu.'),
                    Text('Hạn dùng tối thiểu yêu cầu: '
                        '${hours.format(shortfall.requiredShelfLifeHours)} giờ'),
                    Text('Hạn dùng còn lại cao nhất khi giao trong các lô bị '
                        'loại do chưa đạt: '
                        '${hours.format(shortfall.bestRejectedShelfLifeHours)} giờ'),
                  ] else if (product.stock.warehouses.every(
                      (warehouse) => warehouse.unavailableReason == null))
                    const Text('Số lượng đủ điều kiện thấp hơn số lượng đặt.'),
                ],
              ),
            ),
          if (orderCode != null)
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Xem chi tiết đơn'),
            ),
        ],
      ),
    );
  }
}
