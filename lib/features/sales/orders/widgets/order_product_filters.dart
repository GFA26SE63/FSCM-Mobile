import 'package:flutter/material.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_select.dart';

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
    OrderProductSort.sku: 'Mã hàng',
    OrderProductSort.name: 'Tên sản phẩm A–Z',
    OrderProductSort.priceLowToHigh: 'Giá thấp đến cao',
    OrderProductSort.priceHighToLow: 'Giá cao đến thấp',
  };

  Future<void> _open(BuildContext context) async {
    FocusScope.of(context).unfocus();
    var selectedCategory = category;
    var selectedSort = sort;
    var searchReset = 0;
    final categoryEntries = [
      const DropdownMenuEntry(value: '', label: 'Tất cả danh mục'),
      for (final value in categories.where((value) => value.isNotEmpty))
        DropdownMenuEntry(value: value, label: value),
    ];
    final result = await showModalBottomSheet<(String, OrderProductSort)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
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
                        icon: const Icon(AppIcons.close)),
                  ]),
                  const SizedBox(height: AppSpacing.md),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          DropdownMenu<String>(
                            key: ValueKey(searchReset),
                            initialSelection: selectedCategory,
                            enableFilter: true,
                            requestFocusOnTap: true,
                            expandedInsets: EdgeInsets.zero,
                            menuHeight: 220,
                            label: const Text('Danh mục'),
                            leadingIcon: const Icon(AppIcons.search),
                            trailingIcon: const Icon(AppIcons.expand,
                                semanticLabel: 'Mở danh mục'),
                            selectedTrailingIcon: const Icon(AppIcons.expand,
                                semanticLabel: 'Đóng danh mục'),
                            dropdownMenuEntries: categoryEntries,
                            filterCallback: (entries, filter) {
                              final query = filter.trim().toLowerCase();
                              final matches = entries
                                  .where((entry) =>
                                      entry.label.toLowerCase().contains(query))
                                  .toList();
                              return matches.isEmpty
                                  ? const [
                                      DropdownMenuEntry(
                                        value: '',
                                        label: 'Không tìm thấy danh mục',
                                        enabled: false,
                                      ),
                                    ]
                                  : matches;
                            },
                            onSelected: (value) {
                              if (value != null) {
                                setSheetState(() => selectedCategory = value);
                              }
                            },
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: AppSelect<OrderProductSort>(
                              label: 'Sắp xếp',
                              icon: AppIcons.sort,
                              showLabel: true,
                              value: selectedSort,
                              options: labels,
                              onChanged: (value) =>
                                  setSheetState(() => selectedSort = value),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const Divider(),
                  const SizedBox(height: AppSpacing.sm),
                  Builder(builder: (context) {
                    final reset = OutlinedButton(
                        onPressed: () => setSheetState(() {
                              selectedCategory = '';
                              selectedSort = OrderProductSort.sku;
                              searchReset++;
                            }),
                        child: const Text('Đặt lại'));
                    final apply = FilledButton(
                        onPressed: () => Navigator.pop(
                            context, (selectedCategory, selectedSort)),
                        child: const Text('Áp dụng'));
                    if (isHugeText(context)) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: AppSpacing.sm,
                        children: [apply, reset],
                      );
                    }
                    return Row(
                      spacing: AppSpacing.md,
                      children: [
                        Expanded(child: reset),
                        Expanded(flex: 2, child: apply),
                      ],
                    );
                  }),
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
          child: const Icon(AppIcons.filter),
        ),
      );
}
