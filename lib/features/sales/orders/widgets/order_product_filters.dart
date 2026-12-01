import 'package:flutter/material.dart';

enum OrderProductSort { sku, name, priceLowToHigh, priceHighToLow }

class OrderProductFilters extends StatelessWidget {
  const OrderProductFilters({
    super.key,
    required this.categories,
    required this.category,
    required this.sort,
    required this.onApply,
    this.enabled = true,
  });

  final List<String> categories;
  final String category;
  final OrderProductSort sort;
  final bool enabled;
  final void Function(String category, OrderProductSort sort) onApply;

  static const labels = <OrderProductSort, String>{
    OrderProductSort.sku: 'Mã SKU',
    OrderProductSort.name: 'Tên sản phẩm A–Z',
    OrderProductSort.priceLowToHigh: 'Giá thấp đến cao',
    OrderProductSort.priceHighToLow: 'Giá cao đến thấp',
  };

  Future<void> _open(BuildContext context) async {
    var selectedCategory = category;
    var selectedSort = sort;
    final result = await showModalBottomSheet<(String, OrderProductSort)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  const Expanded(
                      child: Text('Lọc và sắp xếp sản phẩm',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w700))),
                  IconButton(
                      tooltip: 'Đóng',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close)),
                ]),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  key: ValueKey(selectedCategory),
                  value: selectedCategory,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Danh mục'),
                  items: [
                    const DropdownMenuItem(
                        value: '', child: Text('Tất cả danh mục')),
                    for (final value
                        in categories.where((value) => value.isNotEmpty))
                      DropdownMenuItem(
                          value: value,
                          child: Text(value, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (value) =>
                      setSheetState(() => selectedCategory = value ?? ''),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<OrderProductSort>(
                  key: ValueKey(selectedSort),
                  value: selectedSort,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Sắp xếp'),
                  items: [
                    for (final entry in labels.entries)
                      DropdownMenuItem(
                          value: entry.key, child: Text(entry.value)),
                  ],
                  onChanged: (value) =>
                      setSheetState(() => selectedSort = value ?? sort),
                ),
                const SizedBox(height: 20),
                TextButton(
                    onPressed: () => setSheetState(() {
                          selectedCategory = '';
                          selectedSort = OrderProductSort.sku;
                        }),
                    child: const Text('Đặt lại')),
                FilledButton(
                    onPressed: () => Navigator.pop(
                        context, (selectedCategory, selectedSort)),
                    child: const Text('Áp dụng')),
              ],
            ),
          ),
        ),
      ),
    );
    if (context.mounted && result != null) onApply(result.$1, result.$2);
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: enabled ? () => _open(context) : null,
        icon: const Icon(Icons.tune),
        label: Text(
            '${category.isEmpty ? 'Tất cả danh mục' : category} · ${labels[sort]}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis),
      );
}
