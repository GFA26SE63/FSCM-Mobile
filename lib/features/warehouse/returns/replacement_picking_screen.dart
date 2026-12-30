import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/app/app.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/features/warehouse/documents/warehouse_documents_api.dart';
import 'package:fscm_mobile/features/warehouse/widgets/carton_scanner.dart';
import 'package:fscm_mobile/features/warehouse/widgets/wk_widgets.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/empty_state.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';
import 'package:go_router/go_router.dart';
import 'warehouse_returns_api.dart';

class ReplacementPickingScreen extends ConsumerWidget {
  const ReplacementPickingScreen({super.key});
  static const path = '/wk/replacement-picking';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    return AppScaffold(
      appBar: AppHeader(title: const Text('Soạn hàng bù / đổi')),
      body: user?.hasPermission(listReplacementPicking) != true
          ? const Center(
              child: Text('Bạn chưa có quyền xem lệnh soạn hàng bù / đổi.'))
          : AsyncBody(
              value: ref.watch(replacementPickingProvider),
              onRetry: () => ref.invalidate(replacementPickingProvider),
              builder: (orders) {
                final names = ref.watch(warehouseNamesProvider).valueOrNull;
                return RefreshIndicator(
                  onRefresh: () =>
                      ref.refresh(replacementPickingProvider.future),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    children: [
                      if (orders.isEmpty)
                        const EmptyState(
                            title: 'Chưa có hàng bù / đổi cần soạn'),
                      for (final order in orders)
                        WkDocumentCard(
                          code: order.orderCode,
                          statusLabel: order.pickedQuantity == 0
                              ? 'Chờ soạn'
                              : 'Đang soạn',
                          tone: StatusTone.warning,
                          subtitle: '${order.sku} · '
                              '${order.pickedQuantity}/${order.outstanding} thùng',
                          trailingNote:
                              warehouseLabel(user, names, order.warehouseId),
                          onTap: () => context.push(
                              '$path/${Uri.encodeComponent(order.claimId)}'),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class ReplacementPickingDetailScreen extends ConsumerStatefulWidget {
  const ReplacementPickingDetailScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<ReplacementPickingDetailScreen> createState() =>
      _PickingDetailState();
}

class _PickingDetailState
    extends ConsumerState<ReplacementPickingDetailScreen> {
  bool _busy = false;
  String? _error;
  ReplacementPicking? _updated;

  Future<void> _save(ReplacementPicking order, List<String> codes) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved =
          await ref.read(warehouseReturnsApiProvider).savePicking(order, codes);
      if (mounted) setState(() => _updated = saved);
    } catch (error) {
      if (mounted) setState(() => _error = ApiException.describe(error));
    } finally {
      if (mounted) {
        ref.invalidate(replacementPickingProvider);
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _scan(ReplacementPicking order) async {
    final code = await scanCartonCode(context, 'Quét carton hàng thay thế');
    if (!mounted || code == null) return;
    if (order.codes
        .any((picked) => picked.toUpperCase() == code.toUpperCase())) {
      setState(() => _error = 'Carton này đã có trong lệnh soạn.');
      return;
    }
    await _save(order, [...order.codes, code]);
  }

  Future<void> _complete(ReplacementPicking order) async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xác nhận soạn xong'),
        content: Text(
            'Xuất ${order.pickedQuantity} thùng đã soạn và chuyển phiếu giao cho Điều phối.'
            '${order.pickedQuantity < order.outstanding ? ' Còn ${order.outstanding - order.pickedQuantity} thùng sẽ chờ xử lý sau chuyến này.' : ''}'),
        actions: stackActions([
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Hủy')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Xác nhận')),
        ]),
      ),
    );
    if (!mounted || agreed != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final code =
          await ref.read(warehouseReturnsApiProvider).completePicking(order);
      if (!mounted) return;
      showRootStatus(code.isEmpty
          ? 'Đã chuyển phiếu giao cho Điều phối.'
          : '$code · Chờ Điều phối gán xe và tài xế.');
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(ReplacementPickingScreen.path);
      }
    } catch (error) {
      if (mounted) setState(() => _error = ApiException.describe(error));
    } finally {
      if (mounted) {
        ref.invalidate(replacementPickingProvider);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    return AppScaffold(
      appBar: AppHeader(title: const Text('Soạn hàng bù / đổi')),
      body: user?.hasPermission(listReplacementPicking) != true
          ? const Center(
              child: Text('Bạn chưa có quyền xem lệnh soạn hàng bù / đổi.'))
          : AsyncBody(
              value: ref.watch(replacementPickingProvider),
              onRetry: () => ref.invalidate(replacementPickingProvider),
              builder: (orders) {
                final latest =
                    orders.where((row) => row.claimId == widget.id).firstOrNull;
                if (latest == null) {
                  return const EmptyState(
                      title: 'Lệnh soạn đã hoàn tất hoặc ngoài phạm vi kho');
                }
                final saved = _updated;
                final order = saved != null &&
                        saved.pickingVersion > latest.pickingVersion
                    ? saved
                    : latest;
                final maySave = user!.hasPermission(saveReplacementPicking);
                final mayIssue = user.hasPermission(issueReplacement);
                return RefreshIndicator(
                  onRefresh: () =>
                      ref.refresh(replacementPickingProvider.future),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    children: [
                      Text(order.orderCode,
                          style: Theme.of(context).textTheme.titleLarge),
                      Text('Mã hàng ${order.sku}'),
                      Text(
                          'Đã soạn ${order.pickedQuantity}/${order.outstanding} thùng'),
                      if (_error != null)
                        Text(_error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                      if (_busy) const LinearProgressIndicator(),
                      if (maySave)
                        FilledButton.icon(
                          onPressed:
                              _busy || order.pickedQuantity >= order.outstanding
                                  ? null
                                  : () => _scan(order),
                          icon: const Icon(AppIcons.scan),
                          label: const Text('Quét carton thay thế'),
                        ),
                      if (maySave && mayIssue)
                        const SizedBox(height: AppSpacing.sm),
                      if (mayIssue)
                        OutlinedButton(
                          onPressed: _busy ||
                                  order.pickedQuantity <= 0 ||
                                  order.pickedQuantity > order.outstanding
                              ? null
                              : () => _complete(order),
                          child: const Text('Xác nhận soạn xong'),
                        ),
                      const SectionTitle('Carton đã soạn'),
                      if (order.pickedCartons.isEmpty)
                        const Text('Chưa quét carton.'),
                      for (final carton in order.pickedCartons)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(carton.qrCode),
                          subtitle: Text('${carton.quantity} thùng'),
                          trailing: maySave
                              ? IconButton(
                                  tooltip: 'Bỏ carton ${carton.qrCode}',
                                  onPressed: _busy
                                      ? null
                                      : () => _save(
                                          order,
                                          order.codes
                                              .where((code) =>
                                                  code != carton.qrCode)
                                              .toList()),
                                  icon: const Icon(AppIcons.removeItem),
                                )
                              : null,
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
