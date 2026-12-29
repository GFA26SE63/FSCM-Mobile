import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/app_select.dart';
import 'package:fscm_mobile/shared/widgets/warehouse_picker_field.dart';
import 'package:fscm_mobile/data/models/stocktake.dart';
import 'package:fscm_mobile/data/remote/stocktakes_api.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'stocktake_create_screen.dart';

String stocktakeError(Object error) =>
    error is FormatException ? error.message : ApiException.describe(error);

class StocktakesScreen extends ConsumerStatefulWidget {
  const StocktakesScreen({super.key});
  @override
  ConsumerState<StocktakesScreen> createState() => _StocktakesScreenState();
}

class _StocktakesScreenState extends ConsumerState<StocktakesScreen> {
  StocktakePage? _result;
  List<StocktakeWarehouse> _warehouses = [];
  String? _warehouse, _status, _error;
  int _page = 1;
  bool _loading = true;
  bool _can(String action) =>
      ref.read(currentUserProvider)?.hasPermission('api:Stocktakes.$action') ==
      true;
  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (!_can('List')) {
        throw const FormatException(
            'Bạn chưa được cấp quyền xem danh sách kiểm kê.');
      }
      final api = ref.read(stocktakesApiProvider);
      final result =
          await api.list(warehouseId: _warehouse, status: _status, page: _page);
      final warehouses =
          _can('Warehouses') ? await api.warehouses() : <StocktakeWarehouse>[];
      if (mounted) {
        setState(() {
          _result = result;
          _warehouses = warehouses;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = stocktakeError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _create() async {
    final id = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const StocktakeCreateScreen()));
    if (!mounted || id == null) return;
    await context.push(AppRoutes.wkStocktake(id));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(currentUserProvider);
    return AppScaffold(
      appBar: AppHeader(title: const Text('Kiểm kê & đối soát kho'), actions: [
        IconButton(
            tooltip: 'Tài khoản',
            onPressed: () => context.push(AppRoutes.wkAccount),
            icon: const Icon(AppIcons.account)),
        IconButton(
            tooltip: 'Tải lại danh sách',
            onPressed: _loading ? null : _load,
            icon: const Icon(AppIcons.refresh)),
      ]),
      body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(16),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (['Create', 'Candidates', 'Warehouses', 'Get'].every(_can))
                FilledButton.icon(
                    onPressed: _loading ? null : _create,
                    icon: const Icon(AppIcons.add),
                    label: const Text('Tạo phiếu')),
              const SizedBox(height: 12),
              WarehousePickerField(
                  warehouseId: _warehouse,
                  warehouses: {
                    for (final w in _warehouses) w.id: '${w.code} · ${w.name}'
                  },
                  enabled: !_loading,
                  onChanged: (value) {
                    _warehouse = value.isEmpty ? null : value;
                    _page = 1;
                    _load();
                  }),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: AppSelect<String>(
                    label: 'Trạng thái',
                    icon: AppIcons.filter,
                    showLabel: true,
                    value: _status ?? '',
                    options: <String, String>{
                      '': 'Tất cả trạng thái',
                      ...stocktakeStatusLabels,
                    },
                    onChanged: _loading
                        ? null
                        : (value) {
                            _status = value == '' ? null : value;
                            _page = 1;
                            _load();
                          }),
              ),
              if (_loading)
                const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator())),
              if (_error != null)
                Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error))),
              if (!_loading && _error == null && _result?.items.isEmpty == true)
                const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Chưa có phiếu kiểm kê.')),
              if (_error == null)
                for (final doc in _result?.items ?? <Stocktake>[])
                  Card(
                      child: ListTile(
                          title: Text(doc.code),
                          subtitle: Text(
                              '${doc.warehouseName}\n${doc.statusLabel} · ${doc.lineCount} lô · ${doc.differenceCount} chênh lệch'),
                          isThreeLine: true,
                          trailing: const Icon(AppIcons.next),
                          onTap: !_can('Get') || _loading
                              ? null
                              : () async {
                                  await context
                                      .push(AppRoutes.wkStocktake(doc.id));
                                  if (mounted) await _load();
                                })),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(
                    tooltip: 'Trang trước',
                    onPressed: !_loading && _page > 1
                        ? () {
                            _page--;
                            _load();
                          }
                        : null,
                    icon: const Icon(AppIcons.previous)),
                Text('Trang $_page'),
                IconButton(
                    tooltip: 'Trang sau',
                    onPressed:
                        !_loading && _result?.hasMore == true && _error == null
                            ? () {
                                _page++;
                                _load();
                              }
                            : null,
                    icon: const Icon(AppIcons.next)),
              ]),
            ],
          )),
    );
  }
}
