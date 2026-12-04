import 'package:flutter/material.dart';
import 'package:fscm_mobile/data/models/order_availability.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:intl/intl.dart';

class OrderMlorShortfallScreen extends StatelessWidget {
  const OrderMlorShortfallScreen({super.key, required this.products});

  final List<({String sku, String name, AvailabilityMlorShortfall shortfall})>
      products;

  @override
  Widget build(BuildContext context) {
    final hours = NumberFormat('0.00', 'vi_VN');
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Sản phẩm không đạt MLOR')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Giỏ hàng đã được giữ nguyên. Quay lại giỏ để điều chỉnh số lượng '
            'trước khi gửi lại.',
          ),
          const SizedBox(height: 12),
          for (final product in products)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(product.sku, style: text.labelLarge),
                  Text(product.name, style: text.titleMedium),
                  const SizedBox(height: 8),
                  Text(
                    'MLOR yêu cầu: '
                    '${hours.format(product.shortfall.requiredShelfLifeHours)} giờ',
                  ),
                  Text(
                    'Hạn dùng còn lại cao nhất trong các lô bị loại do MLOR '
                    'tại thời điểm giao dự kiến: '
                    '${hours.format(product.shortfall.bestRejectedShelfLifeHours)} giờ',
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
