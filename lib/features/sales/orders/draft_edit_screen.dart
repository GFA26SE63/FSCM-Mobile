import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fscm_mobile/shared/widgets/unsaved_guard.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/search_picker_field.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/clock.dart';
import 'package:fscm_mobile/data/models/offline_order.dart';
import 'package:fscm_mobile/data/models/order.dart';
import 'package:fscm_mobile/data/repositories/order_configuration_repository.dart';
import 'package:fscm_mobile/data/repositories/catalog_repository.dart';
import 'package:fscm_mobile/data/repositories/data_version.dart';
import 'package:fscm_mobile/data/repositories/order_repository.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/sales/orders/order_confirm_sheet.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/quantity_stepper.dart';
import 'package:fscm_mobile/shared/widgets/order_quantity_field.dart';
import 'package:fscm_mobile/data/remote/orders_api.dart';
import 'package:fscm_mobile/core/network/network_monitor.dart';

final draftStockProvider = FutureProvider.autoDispose
    .family<Map<String, num>, OfflineOrder>((ref, entry) async {
  ref.watch(currentUserProvider);
  ref.watch(dataVersionProvider);
  final online = ref.watch(networkMonitorProvider).online;
  if (!online) {
    throw const ApiException(
        kind: ApiErrorKind.network, message: 'Có mạng để kiểm tra lại tồn.');
  }
  return ref.watch(ordersApiProvider).availability(
      entry.payload.retailerId,
      entry.payload.lines
          .where((line) => line.productId.isNotEmpty)
          .map((line) => line.productId)
          .toList());
});

class DraftEditScreen extends ConsumerStatefulWidget {
  const DraftEditScreen({
    super.key,
    required this.entry,
    this.serverOrder,
  });

  final OfflineOrder entry;
  final Order? serverOrder;

  @override
  ConsumerState<DraftEditScreen> createState() => _DraftEditScreenState();
}

class _DraftEditScreenState extends ConsumerState<DraftEditScreen> {
  late List<CartLine> _lines;
  String? _selectedSku;
  bool _saving = false;
  final Set<String> _invalidQuantities = <String>{};

  @override
  void initState() {
    super.initState();
    _lines = List<CartLine>.of(widget.entry.payload.lines);
  }

  bool get _changed {
    final before = widget.entry.payload.lines;
    return _invalidQuantities.isNotEmpty ||
        before.length != _lines.length ||
        before.indexed.any((line) =>
            line.$2.sku != _lines[line.$1].sku ||
            line.$2.qty != _lines[line.$1].qty);
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(catalogProvider);

    return UnsavedGuard(
      isDirty: () => _saving || _changed,
      busy: _saving,
      message: 'Thay đổi chưa lưu sẽ bị mất. Bản nháp cũ vẫn được giữ.',
      child: AppScaffold(
        appBar: AppHeader(
          title: Text('Sửa ${widget.entry.localCode}'),
        ),
        body: AsyncBody<CatalogData>(
          value: catalog,
          onRetry: () => ref.invalidate(catalogProvider),
          builder: (data) => AsyncBody<int>(
            value: ref.watch(orderStepProvider),
            onRetry: () => ref.invalidate(orderStepProvider),
            builder: (step) => _body(data, step),
          ),
        ),
      ),
    );
  }

  Widget _body(CatalogData data, int step) {
    final stock = ref.watch(draftStockProvider(widget.entry));
    final remaining = data.products
        .where(
          (product) =>
              product.id.isNotEmpty &&
              !_lines.any((line) => line.sku == product.sku),
        )
        .toList();

    final bySku = {for (final product in remaining) product.sku: product};
    final selected = bySku[_selectedSku];

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              Text(
                '${widget.entry.payload.retailerName} · '
                '${widget.entry.payload.retailerCode}',
              ),
              const SizedBox(height: AppSpacing.md),
              const InfoBanner(
                text: 'Sửa bản nháp chưa gửi. Khi lưu, bạn sẽ xem lại '
                    'giá và khuyến mãi tạm tính từ dữ liệu đồng bộ trên máy. '
                    'Thao tác này chưa gửi đơn và chưa giữ hàng.',
              ),
              const SizedBox(height: AppSpacing.md),
              if (stock.hasError)
                const InfoBanner(
                    text:
                        'Chưa kiểm tra được tồn mới. Giỏ được giữ nguyên; thử lại khi có mạng.'),
              TextButton.icon(
                  onPressed: () =>
                      ref.invalidate(draftStockProvider(widget.entry)),
                  icon: const Icon(AppIcons.refresh),
                  label: const Text('Kiểm tra lại tồn')),
              for (var index = 0; index < _lines.length; index++)
                _line(data, index, step),
              if (_lines.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
                  child: Text('Bản nháp chưa có sản phẩm.'),
                ),
              const SizedBox(height: AppSpacing.md),
              SearchPickerField<String>(
                initialValue: selected?.sku,
                label: 'Chọn sản phẩm để thêm',
                searchHint: 'Tìm mã SKU hoặc tên sản phẩm',
                options: bySku.keys.toList(),
                labelOf: (sku) => '$sku · ${bySku[sku]?.name ?? sku}',
                enabled: !_saving && remaining.isNotEmpty,
                onChanged: (value) => setState(() => _selectedSku = value),
              ),
              OutlinedButton.icon(
                onPressed: _saving || selected == null
                    ? null
                    : () {
                        setState(() {
                          _lines.add(
                            CartLine(
                              productId: selected.id,
                              sku: selected.sku,
                              qty: step,
                            ),
                          );
                          _selectedSku = null;
                        });
                      },
                icon: const Icon(AppIcons.add),
                label: const Text('Thêm sản phẩm'),
              ),
            ],
          ),
        ),
        ActionBar(
          child: FilledButton(
            onPressed:
                _saving || _lines.isEmpty || _invalidQuantities.isNotEmpty
                    ? null
                    : () => _save(data),
            child: Text(
              _saving ? 'Đang lưu...' : 'Xem lại tạm tính và lưu bản nháp',
            ),
          ),
        ),
      ],
    );
  }

  Widget _line(CatalogData data, int index, int step) {
    final line = _lines[index];
    final name = data.product(line.sku)?.name ?? line.sku;
    final stock = ref.watch(draftStockProvider(widget.entry));
    final quantity = stock.valueOrNull?[line.sku];

    return Padding(
      key: ValueKey(line.sku),
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${line.sku} · $name',
                style: AppText.strong,
              ),
              Text(quantity == null
                  ? 'Chưa có kết quả kiểm tra tồn mới cho sản phẩm này.'
                  : 'Đang chọn ${line.qty} · Hiện có $quantity thùng đủ điều kiện${line.qty > quantity ? ' — cần điều chỉnh' : ''}'),
              OrderQuantityField(
                label: 'Số lượng (thùng)',
                showRemove: true,
                removeLabel: 'Bỏ khỏi bản nháp',
                onRemove: _saving ? null : () => _removeLine(line),
                control: QuantityStepper(
                  label: line.sku,
                  editable: true,
                  enabled: !_saving,
                  value: line.qty,
                  min: step,
                  max: 2147483647,
                  step: step,
                  onValidationChanged: (valid) => setState(() {
                    if (valid) {
                      _invalidQuantities.remove(line.sku);
                    } else {
                      _invalidQuantities.add(line.sku);
                    }
                  }),
                  onChanged: (quantity) {
                    final current =
                        _lines.indexWhere((item) => item.sku == line.sku);
                    if (!_saving && current >= 0) {
                      setState(() => _lines[current] = line.withQty(quantity));
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _removeLine(CartLine line) {
    final ownerId = ref.read(currentUserProvider)?.id;
    final index = _lines.indexWhere((item) => item.sku == line.sku);
    if (_saving || ownerId == null || index < 0) {
      return;
    }
    setState(() {
      _lines.removeAt(index);
      _invalidQuantities.remove(line.sku);
    });
    showAppUndoSnack('Đã bỏ ${line.sku} khỏi bản nháp.', onUndo: () {
      if (!mounted ||
          _saving ||
          ref.read(currentUserProvider)?.id != ownerId ||
          _lines.any((item) => item.sku == line.sku)) {
        return;
      }
      setState(() {
        _lines.insert(index > _lines.length ? _lines.length : index, line);
        _invalidQuantities.remove(line.sku);
      });
    });
  }

  Future<void> _save(CatalogData data) async {
    setState(() => _saving = true);

    try {
      final step = await ref.read(orderStepProvider.future);
      if (!mounted) {
        return;
      }
      if (_invalidQuantities.isNotEmpty ||
          _lines.any((line) => line.qty <= 0 || line.qty % step != 0)) {
        throw ApiException(
            kind: ApiErrorKind.validation,
            message: 'Số lượng phải là số thùng nguyên dương theo bước $step.');
      }
      final snapshot = data.snapshot;
      final retailer = data.retailer(
        widget.entry.payload.retailerCode,
      );

      if (snapshot == null || retailer == null) {
        throw const ApiException(
          kind: ApiErrorKind.validation,
          message:
              'Dữ liệu đồng bộ chưa có đủ dữ liệu điểm bán để sửa bản nháp.',
        );
      }

      if (retailer.id != widget.entry.payload.retailerId) {
        throw const ApiException(
          kind: ApiErrorKind.validation,
          message: 'Thông tin điểm bán không khớp bản nháp.',
        );
      }

      final lines = List<CartLine>.unmodifiable(_lines);

      for (final line in lines) {
        final product = data.product(line.sku);

        if (product == null || product.id != line.productId) {
          throw ApiException(
            kind: ApiErrorKind.validation,
            message: 'Sản phẩm ${line.sku} không còn trong dữ liệu đồng bộ.',
          );
        }
      }

      final estimatedAt = AppClock.now();
      final estimate = data.quote(
        lines,
        retailer.code,
        now: estimatedAt,
      );

      if (!estimate.isComplete) {
        throw ApiException(
          kind: ApiErrorKind.validation,
          message: 'Thiếu giá: ${estimate.missingPriceSkus.join(', ')}.',
        );
      }

      final repository = ref.read(orderRepositoryProvider);

      final confirmed = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (_) => OrderConfirmSheet(
          retailer: retailer,
          quote: estimate,
          online: false,
          estimated: true,
          snapshotAt: data.lastSyncAt,
          estimatedAt: estimatedAt,
        ),
      );

      if (!mounted || confirmed != true) {
        return;
      }

      if (widget.serverOrder != null) {
        await repository.createOffline(
          orderStep: step,
          retailer: retailer,
          lines: lines,
          estimate: estimate,
          estimatedAt: estimatedAt,
          snapshot: snapshot,
          revisionOrderId: widget.serverOrder!.id,
          revisionExpectedVersion: widget.serverOrder!.version,
        );
      } else {
        await repository.editOffline(
          orderStep: step,
          original: widget.entry,
          lines: lines,
          estimate: estimate,
          estimatedAt: estimatedAt,
          snapshot: snapshot,
        );
      }

      if (!mounted) {
        return;
      }

      ref.read(dataVersionProvider.notifier).state++;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        showAppSnack(
          context,
          ApiException.describe(error),
          error: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }
}
