import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fscm_mobile/core/utils/numbers.dart';

import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/money.dart';
import 'package:fscm_mobile/data/models/delivery_billing.dart';
import 'package:fscm_mobile/data/models/delivery_plan.dart';
import 'package:fscm_mobile/data/remote/delivery_plans_api.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';

const _quote = {
  'Draft': 'Đang lập',
  'Issued': 'Chờ xác nhận',
  'Accepted': 'Đã xác nhận',
};

const _pricingRule =
    'Mỗi DO có hóa đơn nội bộ riêng sau khi xác nhận số lượng thực nhận (POD). '
    'Mỗi lô chỉ tính số thùng thực nhận, theo mức thấp hơn giữa giá trần PO và giá sau giảm theo hạn sử dụng (HSD) lúc nhận.';

String _percent(double? value) =>
    value == null ? 'Chưa xác định' : '${formatQuantity(value)}%';

class DeliveryBillingSummary extends StatelessWidget {
  const DeliveryBillingSummary(
      {super.key, required this.billing, required this.waves});
  final DeliveryBilling billing;
  final List<DeliveryWaveInfo> waves;

  @override
  Widget build(BuildContext context) {
    final b = billing;
    return AppCard(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Báo giá và đơn mua', style: AppText.cardTitle),
      KvRow('Báo giá', _quote[b.quoteStatus] ?? b.quoteStatus),
      KvRow('Đơn mua (PO)', b.purchaseOrderCode ?? 'Chưa phát hành',
          bold: true),
      KvRow(
          'Giao hàng',
          deliveryFulfillmentLabels[b.fulfillmentStatus] ??
              b.fulfillmentStatus),
      if (b.lines.isNotEmpty || b.quoteStatus != 'Draft')
        KvRow('Tổng giá trần', Money.format(b.quotedAmount), bold: true),
      if (b.lines.isNotEmpty)
        OutlinedButton(
            onPressed: () => _showQuote(context, b, waves),
            child: const Text('Xem giá từng SKU theo đợt')),
      if (b.invoices.isEmpty) ...[
        if (b.creditAmount > 0)
          KvRow('Tiền dư chờ đối soát', Money.format(b.creditAmount),
              bold: true),
        const Text(_pricingRule),
      ] else ...[
        const Divider(),
        Text('Hóa đơn nội bộ (${b.invoices.length})', style: AppText.cardTitle),
        KvRow('Tổng hóa đơn', Money.format(b.invoicedAmount), bold: true),
        _Settlement(
            status: b.paymentStatus,
            paid: b.paidAmount,
            outstanding: b.outstandingAmount,
            excess: b.creditAmount),
        for (final invoice in b.invoices) _InvoiceButton(invoice),
      ]
    ]));
  }
}

/// A DO may receive the whole SO snapshot. Never use its aggregate balances
/// as the amount due for the selected delivery.
class DeliveryOrderBilling extends ConsumerWidget {
  const DeliveryOrderBilling({super.key, required this.orderId, this.waveId});
  final String? waveId;
  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = deliveryBillingProvider(orderId);
    return ref.watch(provider).when(
          loading: () => const LinearProgressIndicator(),
          error: (_, __) => OutlinedButton(
              onPressed: () => ref.invalidate(provider),
              child: const Text('Tải lại thông tin hóa đơn')),
          data: (billing) {
            if (billing == null) return const SizedBox.shrink();
            final invoice = billing.invoiceFor(orderId);
            return AppCard(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  KvRow('Đơn bán (SO)', billing.salesOrderCode),
                  KvRow('Đơn mua (PO)',
                      billing.purchaseOrderCode ?? 'Chưa phát hành'),
                  if (waveId != null &&
                      billing.lines.any((line) => line.waveId == waveId))
                    OutlinedButton(
                        onPressed: () => _showQuote(context, billing, const [],
                            waveId: waveId),
                        child: const Text('Xem giá trần của đợt giao')),
                  if (invoice == null)
                    const Text(_pricingRule)
                  else ...[
                    const Divider(),
                    const Text('Hóa đơn nội bộ', style: AppText.cardTitle),
                    _InvoiceButton(invoice),
                    _InvoiceSettlement(invoice),
                  ],
                ]));
          },
        );
  }
}

class _Settlement extends StatelessWidget {
  const _Settlement(
      {required this.status,
      required this.paid,
      required this.outstanding,
      required this.excess});
  final String status;
  final double paid, outstanding, excess;

  @override
  Widget build(BuildContext context) => Column(children: [
        KvRow('Thanh toán', deliveryPaymentLabels[status] ?? status),
        KvRow('Đã đối trừ', Money.format(paid)),
        KvRow('Còn phải trả', Money.format(outstanding), bold: true),
        if (excess > 0)
          KvRow('Tiền dư chờ đối soát', Money.format(excess), bold: true),
      ]);
}

class _InvoiceSettlement extends StatelessWidget {
  const _InvoiceSettlement(this.invoice);
  final DeliveryInvoice invoice;

  @override
  Widget build(BuildContext context) => Column(children: [
        KvRow(
            'Hình thức',
            switch (invoice.paymentMethod) {
              'Credit' => 'Công nợ',
              'Prepaid' => 'Trả trước qua PayOS',
              _ => invoice.paymentMethod,
            }),
        if (invoice.paymentMethod == 'Credit' && invoice.dueDate != null)
          KvRow('Hạn thanh toán', AppDates.date(invoice.dueDate)),
        _Settlement(
            status: invoice.paymentStatus,
            paid: invoice.paidAmount,
            outstanding: invoice.outstandingAmount,
            excess: invoice.creditAmount),
      ]);
}

class _InvoiceButton extends StatelessWidget {
  const _InvoiceButton(this.invoice);
  final DeliveryInvoice invoice;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: () => _showInvoice(context, invoice),
        child: Text(
            '${invoice.documentCode} · ${invoice.invoiceCode}\n${Money.format(invoice.amount)} · ${deliveryPaymentLabels[invoice.paymentStatus] ?? invoice.paymentStatus}',
            textAlign: TextAlign.center),
      );
}

void _details(BuildContext context, String title, List<Widget> children) {
  showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
            scrollable: true,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            title: Text(title),
            content: SizedBox(
                width: 480,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children)),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Đóng'))
            ],
          ));
}

void _showQuote(
    BuildContext context, DeliveryBilling billing, List<DeliveryWaveInfo> waves,
    {String? waveId}) {
  final byId = {for (final wave in waves) wave.id: wave};
  final grouped = <String, List<DeliveryQuoteLine>>{};
  for (final line in billing.lines) {
    if (waveId != null && line.waveId != waveId) continue;
    (grouped[line.waveId] ??= []).add(line);
  }
  _details(context, 'Báo giá theo đợt', [
    KvRow('Đơn bán (SO)', billing.salesOrderCode),
    if (waveId == null)
      KvRow('Tổng giá trần', Money.format(billing.quotedAmount), bold: true),
    const Text(_pricingRule),
    for (final group in grouped.entries) ...[
      const Divider(),
      if (byId[group.key] case final wave?)
        Text('Đợt ${wave.sequence} · ${wave.warehouseCode}',
            style: AppText.cardTitle),
      for (final line in group.value) ...[
        Text('${line.sku} · ${formatQuantity(line.quantity)} thùng',
            style: AppText.strong),
        KvRow(
            'Nguồn',
            switch (line.sourceKind) {
              'Inventory' => 'Tồn kho',
              'Production' => 'Kế hoạch sản xuất',
              _ => 'Chờ nguồn',
            }),
        KvRow('Ngày sản xuất', AppDates.date(line.productionDate)),
        KvRow('Hết hạn', AppDates.date(line.expirationDate)),
        KvRow('Giao dự kiến', AppDates.date(line.deliveryDate)),
        KvRow('HSD khi giao', _percent(line.remainingPercent)),
        KvRow('HSD tối thiểu', line.mlorEligible ? 'Đạt' : 'Chưa đạt'),
        KvRow('Giá gốc/thùng', Money.format(line.baseUnitPrice)),
        KvRow('Giá trần/thùng', Money.format(line.ceilingUnitPrice)),
        KvRow('Tạm tính', Money.format(line.projectedAmount), bold: true),
        const SizedBox(height: 8),
      ]
    ]
  ]);
}

void _showInvoice(BuildContext context, DeliveryInvoice invoice) {
  _details(context, 'Hóa đơn nội bộ', [
    Text(invoice.invoiceCode, style: AppText.cardTitle),
    KvRow('Đợt giao', invoice.documentCode),
    KvRow('Ngày lập', AppDates.timeDay(invoice.issuedAt)),
    KvRow(
        'Trạng thái',
        switch (invoice.status) {
          'Issued' => 'Đã lập',
          'Cancelled' || 'Voided' => 'Đã hủy',
          _ => invoice.status,
        }),
    KvRow('Tổng hóa đơn', Money.format(invoice.amount), bold: true),
    _InvoiceSettlement(invoice),
    const Divider(),
    const Text(_pricingRule),
    for (final line in invoice.lines) ...[
      const Divider(),
      Text('${line.sku} · Lô ${line.batchCode}', style: AppText.strong),
      KvRow('Thực nhận', '${formatQuantity(line.quantity)} thùng'),
      KvRow('HSD lúc nhận', _percent(line.remainingPercent)),
      KvRow('Giá trần PO', Money.format(line.ceilingUnitPrice)),
      KvRow('Giá sau giảm HSD', Money.format(line.actualUnitPrice)),
      KvRow('Đơn giá/thùng', Money.format(line.unitPrice), bold: true),
      KvRow('Thành tiền', Money.format(line.amount), bold: true),
    ]
  ]);
}
