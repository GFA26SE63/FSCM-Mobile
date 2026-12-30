import 'package:flutter/material.dart';
import 'package:fscm_mobile/shared/widgets/money_text.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/app_select.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/focus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/debt_checkout.dart';
import 'package:fscm_mobile/data/models/complaint.dart';
import 'package:fscm_mobile/data/models/receivable.dart';
import 'package:fscm_mobile/data/repositories/loyalty_repository.dart';
import 'package:fscm_mobile/data/repositories/finance_repository.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/chip_filter_bar.dart';
import 'package:fscm_mobile/shared/widgets/empty_state.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/payos_checkout_result_page.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';
import 'package:fscm_mobile/shared/widgets/status_chip.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';

enum _PaymentFilter { all, payable, overdue, prepaid }

enum _PaymentSort {
  dueSoonest,
  dueLatest,
  amountHighToLow,
  amountLowToHigh,
}

class PaymentsScreen extends ConsumerStatefulWidget {
  const PaymentsScreen({super.key});
  @override
  ConsumerState<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends ConsumerState<PaymentsScreen> {
  final Set<String> _selected = <String>{};
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  _PaymentFilter _filter = _PaymentFilter.all;
  _PaymentSort _sort = _PaymentSort.dueSoonest;
  bool _busy = false;
  // "Đã thanh toán" is a separate server list, loaded only when opened.
  bool _paidTab = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matches(Receivable receivable) {
    final query = _query.trim().toLowerCase();
    if (query.isNotEmpty &&
        !receivable.orderCode.toLowerCase().contains(query)) {
      return false;
    }

    switch (_filter) {
      case _PaymentFilter.all:
        return true;
      case _PaymentFilter.payable:
        return receivable.method == 'Credit' &&
            !receivable.isPaid &&
            !receivable.isCancelled &&
            receivable.collectibleAmount > 0;
      case _PaymentFilter.overdue:
        return receivable.isOverdue;
      case _PaymentFilter.prepaid:
        return receivable.method == 'Prepaid' &&
            !receivable.isPaid &&
            !receivable.isCancelled &&
            receivable.outstandingAmount > 0;
    }
  }

  int _compare(Receivable a, Receivable b) {
    switch (_sort) {
      case _PaymentSort.dueSoonest:
        return (a.dueDate ?? DateTime(2100))
            .compareTo(b.dueDate ?? DateTime(2100));
      case _PaymentSort.dueLatest:
        return (b.dueDate ?? DateTime(1900))
            .compareTo(a.dueDate ?? DateTime(1900));
      case _PaymentSort.amountHighToLow:
        return _displayAmount(b).compareTo(_displayAmount(a));
      case _PaymentSort.amountLowToHigh:
        return _displayAmount(a).compareTo(_displayAmount(b));
    }
  }

  /// Order ids and codes that still have a complaint without a final outcome.
  /// Null while complaints are unknown (loading or failed): nothing is payable
  /// then, because the debt of any order may still change.
  Set<String>? _complaintOrders(List<Complaint>? complaints) {
    if (complaints == null) return null;
    return <String>{
      for (final Complaint c in complaints)
        if (c.origin != 'POD' && c.isUnresolved) ...<String>[
          c.salesOrderId,
          c.orderCode
        ],
    }..remove('');
  }

  bool _onHold(Receivable r, Set<String>? complaintOrders) =>
      complaintOrders == null ||
      complaintOrders.contains(r.orderId) ||
      complaintOrders.contains(r.orderCode);

  int _displayAmount(Receivable receivable) => receivable.isPaid
      ? receivable.confirmedAmount
      : receivable.method == 'Prepaid'
          ? receivable.outstandingAmount
          : receivable.collectibleAmount;

  @override
  Widget build(BuildContext context) {
    final provider = retailerReceivablesProvider(_paidTab ? 'Paid' : 'Open');
    final receivables = ref.watch(provider);
    // Claims only hold back money still to be paid.
    final complaints = _paidTab
        ? const AsyncData<List<Complaint>>([])
        : ref.watch(complaintsProvider);
    final complaintOrders = _complaintOrders(complaints.valueOrNull);
    return DefaultTabController(
        length: 2,
        child: AppScaffold(
          appBar: AppHeader(
            title: const Text('Thanh toán & công nợ'),
            bottom: TabBar(
              isScrollable: isHugeText(context),
              tabAlignment:
                  isHugeText(context) ? TabAlignment.start : TabAlignment.fill,
              onTap: (index) => setState(() {
                _paidTab = index == 1;
                _filter = _PaymentFilter.all;
              }),
              tabs: const <Widget>[
                Tab(text: 'Cần thanh toán'),
                Tab(text: 'Đã thanh toán'),
              ],
            ),
          ),
          body: AsyncBody<List<Receivable>>(
            key: ValueKey<bool>(_paidTab),
            value: receivables,
            onRetry: () => ref.invalidate(provider),
            builder: (all) {
              final payable = all
                  .where((r) =>
                      r.method == 'Credit' &&
                      !r.isPaid &&
                      !r.isCancelled &&
                      r.collectibleAmount > 0 &&
                      !_onHold(r, complaintOrders))
                  .toList();
              final visible = all.where(_matches).toList()..sort(_compare);
              final open = visible
                  .where((r) =>
                      r.method == 'Credit' &&
                      !r.isPaid &&
                      !r.isCancelled &&
                      r.collectibleAmount > 0)
                  .toList();
              final paid = visible.where((r) => r.isPaid).toList();
              final openTotal =
                  payable.fold<int>(0, (sum, r) => sum + r.collectibleAmount);
              final selectedTotal = payable
                  .where((r) => _selected.contains(r.paymentId))
                  .fold<int>(0, (sum, r) => sum + r.collectibleAmount);
              final prepaid = visible
                  .where((r) =>
                      r.method == 'Prepaid' &&
                      !r.isPaid &&
                      !r.isCancelled &&
                      r.outstandingAmount > 0)
                  .toList();
              final overdue = payable.where((r) => r.isOverdue).toList();
              final held = complaintOrders == null
                  ? 0
                  : open.where((r) => _onHold(r, complaintOrders)).length;
              final tools = <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      0, AppSpacing.md, 0, AppSpacing.sm),
                  child: TextField(
                    onTapOutside: releaseFocus,
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: 'Tìm mã đơn công nợ',
                      prefixIcon: const Icon(AppIcons.search),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Xóa tìm kiếm',
                              icon: const Icon(AppIcons.close),
                              onPressed: () => setState(() {
                                _searchController.clear();
                                _query = '';
                              }),
                            ),
                    ),
                    onChanged: (value) => setState(() => _query = value),
                  ),
                ),
                if (!_paidTab)
                  ChipFilterBar<_PaymentFilter>(
                    padding: EdgeInsets.zero,
                    selected: _filter,
                    onSelected: (value) => setState(() => _filter = value),
                    options: const <ChipOption<_PaymentFilter>>[
                      ChipOption(_PaymentFilter.all, 'Tất cả'),
                      ChipOption(_PaymentFilter.payable, 'Cần trả'),
                      ChipOption(_PaymentFilter.overdue, 'Quá hạn'),
                      ChipOption(_PaymentFilter.prepaid, 'Trả trước'),
                    ],
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: AppSelect<_PaymentSort>(
                      label: 'Sắp xếp',
                      icon: AppIcons.sort,
                      value: _sort,
                      options: const <_PaymentSort, String>{
                        _PaymentSort.dueSoonest: 'Hạn thanh toán gần nhất',
                        _PaymentSort.dueLatest: 'Hạn thanh toán xa nhất',
                        _PaymentSort.amountHighToLow: 'Số tiền cao đến thấp',
                        _PaymentSort.amountLowToHigh: 'Số tiền thấp đến cao',
                      },
                      onChanged: (value) => setState(() => _sort = value),
                    ),
                  ),
                ),
              ];
              return RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(complaintsProvider);
                  ref.invalidate(receivablesProvider);
                  return ref.refresh(provider.future);
                },
                child: ListView(
                  cacheExtent: 2000,
                  padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, 120),
                  children: <Widget>[
                    if (!_paidTab)
                      AppCard(
                        child: Column(
                            spacing: AppSpacing.sm,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              _Total(
                                  'Công nợ có thể trả',
                                  openTotal,
                                  overdue.isEmpty
                                      ? AppColors.text
                                      : AppColors.danger),
                              // At very large text a zero is not worth the space.
                              if (!isHugeText(context) || selectedTotal > 0)
                                _Total('Các khoản đã chọn', selectedTotal,
                                    AppColors.primary),
                            ]),
                      ),
                    if (overdue.isNotEmpty)
                      InfoBanner(
                        tone: StatusTone.danger,
                        icon: AppIcons.warning,
                        title: '${overdue.length} khoản quá hạn',
                        text:
                            'Vui lòng thanh toán để tiếp tục đặt hàng công nợ và nhận điểm tích lũy.',
                      ),
                    if (complaints.hasError && complaintOrders == null)
                      const InfoBanner(
                        tone: StatusTone.danger,
                        icon: AppIcons.error,
                        title: 'Chưa kiểm tra được khiếu nại',
                        text:
                            'Tạm khóa thanh toán vì chưa biết đơn nào còn khiếu nại chưa giải quyết. Kéo xuống để tải lại.',
                      )
                    else if (held > 0)
                      InfoBanner(
                        tone: StatusTone.warning,
                        icon: AppIcons.warning,
                        title: '$held khoản đang có khiếu nại',
                        text:
                            'Tạm khóa thanh toán tới khi khiếu nại có kết quả.',
                      ),
                    // Search, filters and sort grouped in one card (prototype toolbar).
                    // Folded at very large text, where it would push every debt off
                    // the screen.
                    if (isHugeText(context))
                      ExpansionTile(
                        title: const Text('Tìm và lọc'),
                        initiallyExpanded:
                            _query.isNotEmpty || _filter != _PaymentFilter.all,
                        children: tools,
                      )
                    else
                      AppCard(
                        margin: const EdgeInsets.only(
                            top: AppSpacing.sm, bottom: AppSpacing.xs),
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: tools),
                      ),
                    if (!_paidTab && (open.isNotEmpty || visible.isEmpty))
                      const SectionTitle('Công nợ cần thanh toán'),
                    if (visible.isEmpty)
                      const SizedBox(
                          height: 140,
                          child: EmptyState(
                              title: 'Không có khoản công nợ phù hợp.',
                              icon: AppIcons.verified))
                    else if (open.isNotEmpty)
                      for (final item in open)
                        _ReceivableTile(
                          receivable: item,
                          selected: _selected.contains(item.paymentId),
                          holdNote: complaintOrders != null &&
                                  _onHold(item, complaintOrders)
                              ? 'Đang có khiếu nại chưa giải quyết · tạm khóa thanh toán'
                              : null,
                          onSelected: _onHold(item, complaintOrders)
                              ? null
                              : (checked) => setState(() {
                                    if (checked) {
                                      _selected.add(item.paymentId);
                                    } else {
                                      _selected.remove(item.paymentId);
                                    }
                                  }),
                        ),
                    for (final item in paid) _ReceivableTile(receivable: item),
                    if (prepaid.isNotEmpty) ...<Widget>[
                      const SectionTitle('Đơn trả trước đang chờ thanh toán'),
                      for (final item in prepaid)
                        _ReceivableTile(receivable: item),
                    ],
                  ],
                ),
              );
            },
          ),
          bottomNavigationBar: _paidTab || receivables.valueOrNull == null
              ? null
              : ActionBar(child: LayoutBuilder(builder: (context, constraints) {
                  final stack = constraints.maxWidth < 420 ||
                      MediaQuery.textScalerOf(context).scale(1) > 1.2;
                  final selectedAction = OutlinedButton(
                    onPressed: _busy || _selected.isEmpty
                        ? null
                        : () => _confirmAndPay(payAll: false),
                    child: const Text('Trả các khoản đã chọn',
                        textAlign: TextAlign.center),
                  );
                  final allAction = FilledButton(
                    onPressed: _busy ||
                            !(receivables.valueOrNull?.any((r) =>
                                    !r.isPaid &&
                                    r.collectibleAmount > 0 &&
                                    !_onHold(r, complaintOrders)) ??
                                false)
                        ? null
                        : () => _confirmAndPay(payAll: true),
                    child: const Text('Trả toàn bộ công nợ',
                        textAlign: TextAlign.center),
                  );
                  return stack
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                              SizedBox(
                                  width: double.infinity,
                                  child: selectedAction),
                              const SizedBox(height: AppSpacing.s10),
                              SizedBox(
                                  width: double.infinity, child: allAction),
                            ])
                      : Row(children: <Widget>[
                          Expanded(child: selectedAction),
                          const SizedBox(width: AppSpacing.s10),
                          Expanded(child: allAction),
                        ]);
                })),
        ));
  }

  /// Both tabs, and the unfiltered list Home reads.
  void _reload() {
    ref.invalidate(retailerReceivablesProvider);
    ref.invalidate(receivablesProvider);
  }

  Future<void> _confirmAndPay({required bool payAll}) async {
    final all = ref.read(retailerReceivablesProvider('Open')).valueOrNull ??
        const <Receivable>[];
    final complaintOrders =
        _complaintOrders(ref.read(complaintsProvider).valueOrNull);
    final rows = all
        .where((r) =>
            !r.isPaid &&
            r.collectibleAmount > 0 &&
            !_onHold(r, complaintOrders) &&
            (payAll || _selected.contains(r.paymentId)))
        .toList();
    if (rows.isEmpty) return;
    final total = rows.fold<int>(0, (sum, r) => sum + r.collectibleAmount);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(payAll
            ? 'Xác nhận trả toàn bộ công nợ'
            : 'Xác nhận trả các khoản đã chọn'),
        content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
                child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                    'Máy chủ sẽ kiểm tra lại số tiền có thể thu của từng đơn. Khoản đang tranh chấp không được tính. Bạn sẽ được chuyển sang PayOS để hoàn tất thanh toán.'),
                const SizedBox(height: AppSpacing.md),
                ...rows.map((r) => Padding(
                      padding:
                          const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                      child: Row(children: <Widget>[
                        Expanded(child: Text(r.orderCode)),
                        const SizedBox(width: AppSpacing.sm),
                        Flexible(
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(Money.format(r.collectibleAmount))))
                      ]),
                    )),
                const Divider(),
                Row(children: <Widget>[
                  const Expanded(
                      child: Text('Tổng thanh toán', style: AppText.cardTitle)),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(Money.format(total),
                              style: AppText.strong
                                  .copyWith(color: AppColors.primary))))
                ]),
              ],
            ))),
        actionsPadding: const EdgeInsets.fromLTRB(
            AppSpacing.xxl, 0, AppSpacing.xxl, AppSpacing.xl),
        actions: <Widget>[
          SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('Thanh toán với PayOS'),
                ),
                const SizedBox(height: AppSpacing.s10),
                OutlinedButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Quay lại'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    final paymentIds = rows.map((r) => r.paymentId).toList();
    final repo = ref.read(financeRepositoryProvider);
    try {
      DebtCheckout checkout;
      try {
        checkout = await repo.createDebtCheckout(
            payAll: payAll,
            paymentIds: paymentIds,
            operationKey: const Uuid().v4());
      } on ApiException catch (error) {
        if (error.kind != ApiErrorKind.conflict) rethrow;
        // An earlier PayOS link left open still holds some of these debts.
        final blocking = (await repo.pendingDebtCheckouts())
            .where((c) =>
                payAll ||
                c.allocations.any((a) => paymentIds.contains(a.paymentId)))
            .toList();
        if (blocking.isEmpty || !mounted) rethrow;
        final resolved = await _resolvePendingCheckouts(
            blocking: blocking, payAll: payAll, paymentIds: paymentIds);
        if (resolved == null) return;
        checkout = resolved;
      }
      if (!mounted) {
        return;
      }
      await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => DebtCheckoutResultScreen(initial: checkout)));
      _selected.clear();
      _reload();
    } catch (error) {
      if (mounted) {
        showAppSnack(context,
            'Không thể tạo thanh toán: ${ApiException.describe(error)}',
            error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Lets the retailer resume the open PayOS link, or cancel it and pay the
  /// current selection. Returns the checkout to open, or null when nothing
  /// should be opened (dismissed, or the old link turned out to be paid).
  Future<DebtCheckout?> _resolvePendingCheckouts({
    required List<DebtCheckout> blocking,
    required bool payAll,
    required List<String> paymentIds,
  }) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Có giao dịch thanh toán chưa hoàn tất'),
        content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
                child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                    'Một số khoản bạn chọn đang nằm trong giao dịch PayOS trước đó chưa thanh toán:'),
                const SizedBox(height: AppSpacing.md),
                ...blocking.map((c) => Padding(
                      padding:
                          const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                      // Side by side when they fit; otherwise the amount moves
                      // to its own line instead of being squeezed.
                      child: SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: AppSpacing.sm,
                          children: <Widget>[
                            Text(c.allocations
                                .map((a) => a.orderCode)
                                .join(', ')),
                            // Shrinks only if wider than a whole line, so the
                            // digits never break apart.
                            FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(Money.format(c.amount),
                                    style: AppText.strong)),
                          ],
                        ),
                      ),
                    )),
                const SizedBox(height: AppSpacing.md),
                const Text(
                    'Bạn có thể tiếp tục thanh toán giao dịch cũ, hoặc hủy giao dịch cũ để thanh toán theo lựa chọn hiện tại.'),
              ],
            ))),
        actionsPadding: const EdgeInsets.fromLTRB(
            AppSpacing.xxl, 0, AppSpacing.xxl, AppSpacing.xl),
        actions: <Widget>[
          SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (blocking.length == 1) ...<Widget>[
                  FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, 'resume'),
                    child: const Text('Tiếp tục giao dịch cũ'),
                  ),
                  const SizedBox(height: AppSpacing.s10),
                ],
                OutlinedButton(
                  onPressed: () => Navigator.pop(dialogContext, 'replace'),
                  child: const Text('Hủy giao dịch cũ và tạo mới'),
                ),
                const SizedBox(height: AppSpacing.s10),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Quay lại'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (choice == 'resume') return blocking.single;
    if (choice != 'replace') return null;

    final repo = ref.read(financeRepositoryProvider);
    var anyPaid = false;
    for (final checkout in blocking) {
      final result = await repo.cancelDebtCheckout(checkout.id);
      anyPaid = anyPaid || result.status == 'Paid';
    }
    if (anyPaid) {
      // Never open a second link for debts that were just paid.
      _reload();
      if (mounted) {
        showAppSnack(context,
            'Giao dịch cũ vừa được thanh toán thành công. Vui lòng kiểm tra lại công nợ trước khi thanh toán tiếp.');
      }
      return null;
    }
    return repo.createDebtCheckout(
        payAll: payAll,
        paymentIds: paymentIds,
        operationKey: const Uuid().v4());
  }
}

class DebtCheckoutResultScreen extends ConsumerWidget {
  const DebtCheckoutResultScreen({super.key, required this.initial});
  final DebtCheckout initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PayOsCheckoutResultPage(
        checkoutUrl: initial.checkoutUrl,
        initial: _debtSnapshot(initial),
        refresh: () async => _debtSnapshot(
            await ref.read(financeRepositoryProvider).debtCheckout(initial.id)),
        onTerminal: () => ref.invalidate(retailerReceivablesProvider),
        homeRoute: AppRoutes.rtOrders,
        reviewRoute: AppRoutes.rtPayments,
        reviewLabel: 'Xem lại công nợ',
        onReview: () {
          ref.invalidate(retailerReceivablesProvider);
          final navigator = Navigator.of(context);
          if (navigator.canPop()) {
            navigator.pop();
          } else {
            context.go(AppRoutes.rtPayments);
          }
        },
        details: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text('Đơn hàng thanh toán', style: AppText.cardTitle),
            const SizedBox(height: AppSpacing.s6),
            ...initial.allocations.map((allocation) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                  child: Row(children: <Widget>[
                    Expanded(child: Text(allocation.orderCode)),
                    Text(Money.format(allocation.amount),
                        style: AppText.cardTitle.copyWith(fontSize: 14)),
                  ]),
                )),
          ],
        ),
      );

  static PayOsCheckoutSnapshot _debtSnapshot(DebtCheckout checkout) =>
      PayOsCheckoutSnapshot(
        state: switch (checkout.status) {
          'Paid' => PayOsCheckoutState.paid,
          'Failed' => PayOsCheckoutState.failed,
          'Expired' => PayOsCheckoutState.expired,
          'Cancelled' => PayOsCheckoutState.cancelled,
          _ => PayOsCheckoutState.pending,
        },
        amount: checkout.amount,
        summary: '${checkout.allocations.length} khoản công nợ',
      );
}

class _Total extends StatelessWidget {
  const _Total(this.label, this.amount, this.color);

  final String label;
  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final money = MoneyText(amount,
        style: AppText.strong.copyWith(fontSize: 16, color: color));
    final caption = Text(label,
        style: isLargeText(context) ? AppText.mutedSmall : AppText.muted);
    return isLargeText(context)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[caption, money])
        : Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            spacing: AppSpacing.sm,
            children: <Widget>[
              Flexible(child: caption),
              Flexible(child: money),
            ],
          );
  }
}

class _ReceivableTile extends StatelessWidget {
  const _ReceivableTile(
      {required this.receivable,
      this.selected = false,
      this.onSelected,
      this.holdNote});
  final Receivable receivable;
  final bool selected;
  final ValueChanged<bool>? onSelected;

  /// Why this debt cannot be paid now (an unresolved complaint).
  final String? holdNote;
  @override
  Widget build(BuildContext context) {
    final r = receivable;
    const summaryValueWidth = 132.0;
    final large = isLargeText(context);
    final due =
        r.dueDate == null ? 'Chưa có hạn' : 'Hạn ${AppDates.date(r.dueDate)}';
    return AppCard(
      onTap: onSelected == null
          ? () => context.push(AppRoutes.rtOrderDetail(r.orderCode))
          : () => onSelected!(!selected),
      child:
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        if (onSelected != null)
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.xs),
            child: Checkbox(
              value: selected,
              semanticLabel: 'Chọn ${r.orderCode}, '
                  '${Money.format(r.collectibleAmount)}',
              onChanged: (value) => onSelected!(value ?? false),
            ),
          ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Flex(
                  direction: large ? Axis.vertical : Axis.horizontal,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Flexible(
                      flex: large ? 0 : 1,
                      fit: large ? FlexFit.loose : FlexFit.tight,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(r.orderCode, style: AppText.strong),
                          const SizedBox(height: AppSpacing.xxs),
                          Text(due,
                              style: AppText.mutedSmall.copyWith(
                                  color: r.isOverdue
                                      ? AppColors.danger
                                      : AppColors.textMuted)),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: large ? null : summaryValueWidth,
                      child: Align(
                        alignment:
                            large ? Alignment.topLeft : Alignment.topRight,
                        child: StatusChip(
                            label: r.status.label, tone: r.status.tone),
                      ),
                    ),
                  ]),
              const SizedBox(height: AppSpacing.md),
              Flex(
                direction: large ? Axis.vertical : Axis.horizontal,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Flexible(
                    flex: large ? 0 : 1,
                    fit: large ? FlexFit.loose : FlexFit.tight,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text('Hình thức', style: AppText.mutedSmall),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                            r.method == 'Prepaid'
                                ? 'Trả trước'
                                : r.term > 0
                                    ? 'Công nợ ${r.term} ngày'
                                    : 'Công nợ',
                            style: AppText.bodySmall),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  SizedBox(
                    width: large ? null : summaryValueWidth,
                    child: Column(
                      crossAxisAlignment: large
                          ? CrossAxisAlignment.start
                          : CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(r.isPaid ? 'Đã thu' : 'Tổng cần thanh toán',
                            style: AppText.mutedSmall),
                        const SizedBox(height: AppSpacing.xxs),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            Money.format(r.isPaid
                                ? r.confirmedAmount
                                : r.method == 'Prepaid'
                                    ? r.outstandingAmount
                                    : r.collectibleAmount),
                            style: AppText.strong.copyWith(
                                fontSize: 16, color: AppColors.primary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (r.refundDueAmount > 0)
                Text('Chờ hoàn ${Money.format(r.refundDueAmount)}',
                    style:
                        AppText.mutedSmall.copyWith(color: AppColors.warning)),
              if (r.completedRefundAmount > 0)
                Text('Đã hoàn ${Money.format(r.completedRefundAmount)}',
                    style: AppText.mutedSmall),
              if (onSelected != null)
                TextButton(
                    onPressed: () =>
                        context.push(AppRoutes.rtOrderDetail(r.orderCode)),
                    child: const Text('Xem chi tiết đơn và hóa đơn')),
              if (r.collectibleAmount != r.outstandingAmount)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xxs),
                  child: Text(
                    'Đang tranh chấp: ${Money.format(r.outstandingAmount - r.collectibleAmount)}',
                    style:
                        AppText.mutedSmall.copyWith(color: AppColors.warning),
                  ),
                ),
              if (holdNote != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xxs),
                  child: Text(holdNote!,
                      style: AppText.mutedSmall
                          .copyWith(color: AppColors.warning)),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}
