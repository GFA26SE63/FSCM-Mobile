import 'package:flutter/material.dart';
import 'package:fscm_mobile/shared/widgets/search_picker_field.dart';

class WarehousePickerField extends StatelessWidget {
  const WarehousePickerField({
    super.key,
    required this.warehouses,
    required this.warehouseId,
    required this.onChanged,
    this.label = 'Kho',
    this.enabled = true,
    this.allowAll = true,
    this.confirmChange,
  });

  final Map<String, String> warehouses;
  final String? warehouseId;
  final String label;
  final bool enabled, allowAll;
  final ValueChanged<String> onChanged;
  final Future<bool> Function(String id)? confirmChange;

  @override
  Widget build(BuildContext context) => SearchPickerField<String>(
        label: label,
        searchHint: 'Tìm mã hoặc tên kho',
        initialValue: warehouseId ?? (allowAll ? '' : null),
        options: [if (allowAll) '', ...warehouses.keys],
        labelOf: (id) => id.isEmpty
            ? 'Tất cả kho'
            : warehouses[id] ?? 'Kho không còn khả dụng',
        enabled: enabled,
        confirmChange: confirmChange,
        onChanged: onChanged,
      );
}
