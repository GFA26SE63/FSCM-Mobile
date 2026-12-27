import 'package:flutter_test/flutter_test.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/models/enums.dart';
import 'package:fscm_mobile/data/models/refund.dart';
import 'package:fscm_mobile/data/models/retailer_declaration.dart';
import 'package:fscm_mobile/features/sales/retailers/widgets/retailer_summary_card.dart';
import 'package:fscm_mobile/features/warehouse/widgets/wk_widgets.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';

// docs/redesign/03, section 3: Portal tone where the Portal defines one,
// otherwise the colour Mobile already used.
const info = StatusTone.info;
const ok = StatusTone.success;
const warn = StatusTone.warning;
const bad = StatusTone.danger;
const violet = StatusTone.purple;
const grey = StatusTone.neutral;

/// Every value must be listed, so a new status cannot slip in unmapped.
void _exhaustive<T extends Enum>(String name, List<T> values,
    Map<T, StatusTone> expected, StatusTone Function(T) actual) {
  test('$name tones', () {
    expect(expected.keys.toSet(), values.toSet());
    for (final v in values) {
      expect(actual(v), expected[v], reason: '$name.${v.name}');
    }
  });
}

void main() {
  const order = <OrderStatus, StatusTone>{
    OrderStatus.allocating: info,
    OrderStatus.awaitingAllocationApproval: info,
    OrderStatus.quoted: info,
    OrderStatus.allocationFailed: bad,
    OrderStatus.outOfStock: bad,
    OrderStatus.allocationConflict: warn,
    OrderStatus.paymentPending: warn,
    OrderStatus.convertedToPo: ok,
    OrderStatus.picking: violet,
    OrderStatus.issued: ok,
    OrderStatus.delivering: violet,
    OrderStatus.delivered: ok,
    OrderStatus.completed: ok,
    OrderStatus.deliveryRejected: bad,
    OrderStatus.quoteRejected: bad,
    OrderStatus.quoteExpired: grey,
    OrderStatus.withdrawn: bad,
    OrderStatus.cancelled: bad,
    OrderStatus.rejected: bad,
  };
  _exhaustive('OrderStatus', OrderStatus.values, order, (s) => s.tone);
  // The retailer list groups picking and issued under one confirmed stage.
  _exhaustive('OrderStatus (retailer)', OrderStatus.values,
      {...order, OrderStatus.picking: ok}, (s) => s.retailerTone);

  _exhaustive(
      'SyncStatus',
      SyncStatus.values,
      {
        SyncStatus.pending: info,
        SyncStatus.syncing: info,
        SyncStatus.needsConfirmation: warn,
        SyncStatus.failed: bad,
        SyncStatus.synced: ok,
        SyncStatus.rejected: bad,
      },
      (s) => s.tone);

  _exhaustive(
      'ReceivableStatus',
      ReceivableStatus.values,
      {
        ReceivableStatus.unpaid: info,
        ReceivableStatus.partiallyPaid: warn,
        ReceivableStatus.paid: ok,
        ReceivableStatus.overdue: bad,
        ReceivableStatus.cancelled: bad,
      },
      (s) => s.tone);

  _exhaustive(
      'PickingStatus',
      PickingStatus.values,
      {
        PickingStatus.pending: info,
        PickingStatus.picking: violet,
        PickingStatus.completed: ok,
        PickingStatus.exception: bad,
      },
      (s) => s.tone);

  _exhaustive(
      'LabelStatus',
      LabelStatus.values,
      {
        LabelStatus.available: grey,
        LabelStatus.inStock: grey,
        LabelStatus.picked: violet,
        LabelStatus.inTransit: violet,
        LabelStatus.delivered: ok,
        LabelStatus.missing: bad,
        LabelStatus.invalidated: bad,
        LabelStatus.split: grey,
        LabelStatus.expired: bad,
        LabelStatus.cancelled: bad,
        LabelStatus.unknown: grey,
      },
      (s) => s.tone);

  _exhaustive(
      'TransferStatus',
      TransferStatus.values,
      {
        TransferStatus.inTransit: violet,
        TransferStatus.received: ok,
        TransferStatus.cancelled: bad,
      },
      (s) => s.tone);

  _exhaustive(
      'GiftRequestStatus',
      GiftRequestStatus.values,
      {
        GiftRequestStatus.requested: info,
        GiftRequestStatus.approved: ok,
        GiftRequestStatus.delivered: violet,
        GiftRequestStatus.done: ok,
        GiftRequestStatus.rejected: bad,
        GiftRequestStatus.unknown: info,
      },
      (s) => s.tone);

  _exhaustive(
      'ComplaintStatus',
      ComplaintStatus.values,
      {
        ComplaintStatus.open: warn,
        ComplaintStatus.inProgress: violet,
        ComplaintStatus.approved: ok,
        ComplaintStatus.resolved: ok,
        ComplaintStatus.rejected: bad,
        ComplaintStatus.cancelled: bad,
      },
      (s) => s.tone);

  _exhaustive(
      'DeclarationStatus',
      DeclarationStatus.values,
      {
        DeclarationStatus.draft: info,
        DeclarationStatus.pendingApproval: info,
        DeclarationStatus.active: ok,
        DeclarationStatus.rejected: bad,
        DeclarationStatus.inactive: grey,
      },
      (s) => s.tone);

  test('server status strings', () {
    for (final (code, tone) in [
      ('PendingRefund', warn),
      ('AwaitingVerification', info),
      ('EvidenceRejected', bad),
      ('Refunded', ok),
      ('Other', grey),
    ]) {
      expect(
          RetailerRefund.fromJson({'status': code}, const {}).statusTone, tone,
          reason: code);
    }
    for (final (code, tone) in [
      ('Open', warn),
      ('Prepared', info),
      ('Posted', ok),
      ('Executed', ok),
      ('Fulfilled', ok),
      ('Cancelled', bad),
      ('Other', grey),
    ]) {
      expect(wkStatusTone(code), tone, reason: code);
    }
    for (final (code, tone) in [
      ('Draft', info),
      ('PendingApproval', info),
      ('Active', ok),
      ('Rejected', bad),
      ('Inactive', grey),
    ]) {
      expect(RetailerSummaryCard.statusTone(code), tone, reason: code);
    }
  });

  test('tones have no primary and every chip reaches 4.5:1', () {
    expect(StatusTone.values.map((t) => t.name), isNot(contains('primary')));
    for (final tone in StatusTone.values) {
      final c = AppColors.tone(tone);
      final a = c.foreground.computeLuminance();
      final b = c.background.computeLuminance();
      final ratio = a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
      expect(ratio, greaterThanOrEqualTo(4.5), reason: tone.name);
      expect(c.background, isNot(AppColors.primarySoft), reason: tone.name);
    }
  });
}
