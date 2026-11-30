import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/data/models/stocktake.dart';
import 'package:fscm_mobile/data/remote/stocktakes_api.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'stocktake_create_screen.dart';

String stocktakeError(Object error) => error is FormatException
    ? error.message
    : error.toString().replaceFirst('ApiException: ', '');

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
    return Scaffold(
      appBar: AppBar(title: const Text('Kiểm kê & đối soát kho'), actions: [
        IconButton(
            tooltip: 'Tài khoản',
            onPressed: () => context.push(AppRoutes.wkAccount),
            icon: const Icon(Icons.person_outline)),
        IconButton(
            tooltip: 'Tải lại danh sách',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh)),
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
                    icon: const Icon(Icons.add),
                    label: const Text('Tạo phiếu')),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                  initialValue: _warehouse,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Kho'),
                  items: [
                    const DropdownMenuItem(
                        value: '', child: Text('Tất cả kho')),
                    for (final w in _warehouses)
                      DropdownMenuItem(
                          value: w.id,
                          child: Text('${w.code} · ${w.name}',
                              overflow: TextOverflow.ellipsis))
                  ],
                  onChanged: _loading
                      ? null
                      : (value) {
                          _warehouse = value == '' ? null : value;
                          _page = 1;
                          _load();
                        }),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                  initialValue: _status,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Trạng thái'),
                  items: [
                    const DropdownMenuItem(
                        value: '', child: Text('Tất cả trạng thái')),
                    for (final s in stocktakeStatusLabels.entries)
                      DropdownMenuItem(value: s.key, child: Text(s.value))
                  ],
                  onChanged: _loading
                      ? null
                      : (value) {
                          _status = value == '' ? null : value;
                          _page = 1;
                          _load();
                        }),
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
                          trailing: const Icon(Icons.chevron_right),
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
                    icon: const Icon(Icons.chevron_left)),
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
                    icon: const Icon(Icons.chevron_right)),
              ]),
            ],
          )),
    );
  }
}
