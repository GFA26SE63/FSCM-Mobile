import 'package:flutter/material.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';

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
    FocusScope.of(context).unfocus();
    var selectedCategory = category;
    var selectedSort = sort;
    var categoryQuery = '';
    var searchReset = 0;
    final result = await showModalBottomSheet<(String, OrderProductSort)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final matchingCategories = categories
              .where((value) =>
                  value.isNotEmpty &&
                  value.toLowerCase().contains(categoryQuery))
              .toList();
          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl,
                  AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text('Lọc và sắp xếp sản phẩm',
                            style: Theme.of(context).textTheme.titleLarge)),
                    IconButton(
                        tooltip: 'Đóng',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close)),
                  ]),
                  const SizedBox(height: AppSpacing.md),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          TextField(
                            key: ValueKey(searchReset),
                            textInputAction: TextInputAction.search,
                            onChanged: (value) => setSheetState(() =>
                                categoryQuery = value.trim().toLowerCase()),
                            decoration: const InputDecoration(
                              labelText: 'Tìm danh mục',
                              prefixIcon: Icon(Icons.search),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          DropdownButtonFormField<String>(
                            key: ValueKey((selectedCategory, categoryQuery)),
                            value: selectedCategory.isEmpty ||
                                    matchingCategories
                                        .contains(selectedCategory)
                                ? selectedCategory
                                : null,
                            hint: Text(selectedCategory,
                                overflow: TextOverflow.ellipsis),
                            isExpanded: true,
                            decoration: const InputDecoration(
                                labelText: 'Danh mục',
                                prefixIcon: Icon(Icons.category_outlined)),
                            items: [
                              const DropdownMenuItem(
                                  value: '', child: Text('Tất cả danh mục')),
                              for (final value in matchingCategories)
                                DropdownMenuItem(
                                    value: value,
                                    child: Text(value,
                                        overflow: TextOverflow.ellipsis)),
                            ],
                            onChanged: (value) => setSheetState(
                                () => selectedCategory = value ?? ''),
                          ),
                          if (categoryQuery.isNotEmpty &&
                              matchingCategories.isEmpty)
                            const Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text('Không tìm thấy danh mục.'),
                            ),
                          const SizedBox(height: AppSpacing.lg),
                          DropdownButtonFormField<OrderProductSort>(
                            key: ValueKey(selectedSort),
                            value: selectedSort,
                            isExpanded: true,
                            decoration: const InputDecoration(
                                labelText: 'Sắp xếp',
                                prefixIcon: Icon(Icons.sort)),
                            items: [
                              for (final entry in labels.entries)
                                DropdownMenuItem(
                                    value: entry.key,
                                    child: Text(entry.value,
                                        overflow: TextOverflow.ellipsis)),
                            ],
                            onChanged: (value) => setSheetState(
                                () => selectedSort = value ?? sort),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const Divider(),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                          child: OutlinedButton(
                              onPressed: () => setSheetState(() {
                                    selectedCategory = '';
                                    selectedSort = OrderProductSort.sku;
                                    categoryQuery = '';
                                    searchReset++;
                                  }),
                              child: const Text('Đặt lại'))),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                          flex: 2,
                          child: FilledButton(
                              onPressed: () => Navigator.pop(
                                  context, (selectedCategory, selectedSort)),
                              child: const Text('Áp dụng'))),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (context.mounted && result != null) onApply(result.$1, result.$2);
  }

  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
        tooltip: 'Lọc và sắp xếp sản phẩm',
        onPressed: enabled ? () => _open(context) : null,
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
        icon: Badge(
          isLabelVisible: category.isNotEmpty || sort != OrderProductSort.sku,
          child: const Icon(Icons.tune),
        ),
      );
}
