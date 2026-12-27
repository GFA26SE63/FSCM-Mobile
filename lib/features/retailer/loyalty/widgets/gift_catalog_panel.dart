import 'package:flutter/material.dart';
import 'package:fscm_mobile/data/models/loyalty.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'gift_catalog_tile.dart';

enum _GiftSort { original, pointsAscending, pointsDescending, name }

enum _GiftFilter { all, affordable, inStock }

class GiftCatalogPanel extends StatefulWidget {
  const GiftCatalogPanel(
      {super.key,
      required this.gifts,
      required this.account,
      required this.busy,
      required this.onRedeem});
  final List<Gift> gifts;
  final LoyaltyAccount? account;
  final bool busy;
  final ValueChanged<Gift> onRedeem;

  @override
  State<GiftCatalogPanel> createState() => _GiftCatalogPanelState();
}

class _GiftCatalogPanelState extends State<GiftCatalogPanel> {
  final _search = TextEditingController();
  _GiftSort _sort = _GiftSort.original;
  _GiftFilter _filter = _GiftFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final account = widget.account;
    final visible = widget.gifts.where((gift) {
      final matches = query.isEmpty ||
          '${gift.name} ${gift.code}'.toLowerCase().contains(query);
      final inStock = gift.stock == null || gift.stock! > 0;
      return matches &&
          switch (_filter) {
            _GiftFilter.all => true,
            _GiftFilter.inStock => inStock,
            _GiftFilter.affordable => inStock &&
                account != null &&
                !account.hasNegativeBalance &&
                account.balance >= gift.points,
          };
    }).toList();
    if (_sort != _GiftSort.original) {
      visible.sort((a, b) {
        final compared = switch (_sort) {
          _GiftSort.pointsAscending => a.points.compareTo(b.points),
          _GiftSort.pointsDescending => b.points.compareTo(a.points),
          _GiftSort.name =>
            a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          _GiftSort.original => 0,
        };
        return compared != 0 ? compared : a.code.compareTo(b.code);
      });
    }
    final hasFilters = query.isNotEmpty ||
        _filter != _GiftFilter.all ||
        _sort != _GiftSort.original;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: _search,
        onChanged: (_) => setState(() {}),
        onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
        decoration: InputDecoration(
          hintText: 'Tìm tên hoặc mã quà',
          prefixIcon: const Icon(AppIcons.search),
          suffixIcon: _search.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Xóa tìm kiếm',
                  icon: const Icon(AppIcons.close),
                  onPressed: () => setState(_search.clear)),
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: DropdownButtonFormField<_GiftSort>(
          initialValue: _sort,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Sắp xếp'),
          items: const [
            DropdownMenuItem(
                value: _GiftSort.original, child: Text('Mặc định')),
            DropdownMenuItem(
                value: _GiftSort.pointsAscending, child: Text('Điểm tăng dần')),
            DropdownMenuItem(
                value: _GiftSort.pointsDescending,
                child: Text('Điểm giảm dần')),
            DropdownMenuItem(value: _GiftSort.name, child: Text('Tên quà A–Z')),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _sort = value);
          },
        )),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
            child: DropdownButtonFormField<_GiftFilter>(
          initialValue: _filter,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Lọc quà'),
          items: const [
            DropdownMenuItem(value: _GiftFilter.all, child: Text('Tất cả')),
            DropdownMenuItem(
                value: _GiftFilter.affordable,
                child: Text('Đủ điểm để đổi', overflow: TextOverflow.ellipsis)),
            DropdownMenuItem(
                value: _GiftFilter.inStock, child: Text('Còn quà')),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _filter = value);
          },
        )),
      ]),
      Row(children: [
        Expanded(
            child: Text('${visible.length} / ${widget.gifts.length} quà',
                style: AppText.mutedSmall)),
        if (hasFilters)
          TextButton(
              onPressed: () => setState(() {
                    _search.clear();
                    _sort = _GiftSort.original;
                    _filter = _GiftFilter.all;
                  }),
              child: const Text('Xóa bộ lọc')),
      ]),
      if (widget.gifts.isEmpty)
        AppCard(
            child: Text(
                account == null || account.programs.isEmpty
                    ? 'Chưa có chương trình áp dụng để đổi quà.'
                    : 'Chưa có quà đang hoạt động trong các chương trình áp dụng.',
                style: AppText.muted))
      else if (visible.isEmpty)
        const AppCard(
            child: Text('Không có quà phù hợp. Thử đổi tìm kiếm hoặc bộ lọc.',
                style: AppText.muted)),
      for (final gift in visible)
        GiftCatalogTile(
            gift: gift,
            account: account,
            busy: widget.busy,
            programLabel: account?.programs
                .where((p) => p.id == gift.programId)
                .map((p) => '${p.code} · ${p.name}')
                .firstOrNull,
            onRedeem: () => widget.onRedeem(gift)),
    ]);
  }
}
