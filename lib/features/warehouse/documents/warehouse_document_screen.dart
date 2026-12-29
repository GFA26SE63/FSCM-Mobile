import 'dart:async' show unawaited;
import 'dart:convert';
import 'package:fscm_mobile/shared/widgets/labeled_field.dart';
import 'package:fscm_mobile/data/local/warehouse_scan_draft_store.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/core/utils/numbers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/widgets/async_body.dart';
import 'package:fscm_mobile/shared/widgets/dialogs.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/features/warehouse/widgets/wk_widgets.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/widgets/status_chip.dart';
import 'package:uuid/uuid.dart';
import 'factory_carton_count.dart';
import 'warehouse_documents_api.dart';
import 'warehouse_document_labels.dart';

class WarehouseDocumentScreen extends ConsumerStatefulWidget {
  const WarehouseDocumentScreen({
    super.key,
    required this.id,
    this.mode,
    this.autoScan = false,
  });
  final String? mode;
  final String id;
  final bool autoScan;
  @override
  ConsumerState<WarehouseDocumentScreen> createState() =>
      _WarehouseDocumentScreenState();
}

class _WarehouseDocumentScreenState
    extends ConsumerState<WarehouseDocumentScreen> {
  bool busy = false, camera = false;
  bool transferSupplementCamera = false;
  String? error, notice;
  List<Map<String, dynamic>> reports = [],
      scanHistory = [],
      factorySupplementReports = [];
  Map<String, dynamic>? factoryExpectation;
  String? _countFingerprint, _countRequestId;

  Future<void> _countCartons(WarehouseWork work, Map<String, dynamic> line,
      {Map<String, dynamic>? shortage}) async {
    final lineCode = asStr(line['code'] ?? line['palletCode']);
    final originalLineCode = asStrOrNull(shortage?['palletCode']);
    final api = ref.read(warehouseDocumentsApiProvider);
    final Map<String, List<String>> options;
    try {
      options = await api.factoryReceivingOptions();
    } catch (e) {
      if (mounted) setState(() => error = ApiException.describe(e));
      return;
    }
    if (!mounted) return;
    final draftStore = ref.read(warehouseScanDraftStoreProvider);
    final draftScope = 'factory.${work.id}.$lineCode.${originalLineCode ?? ''}';
    final input = await Navigator.of(context)
        .push<Map<String, dynamic>>(MaterialPageRoute(
      builder: (_) => FactoryCartonCountScreen(
        draftStore: draftStore,
        draftScope: draftScope,
        draftVersion: work.version,
        line: line,
        receivingOptions: options,
        supplement: shortage != null,
        demo: work.demoCartonIds != null,
        legacySupplement: shortage != null && !isFactoryCartonLine(lineCode),
        expectedCodes: () => api.factoryReceiptCartonCodes(
          work.id,
          lineCode,
          originalLineCode: originalLineCode,
        ),
      ),
    ));
    if (input == null || !mounted) return;
    final fingerprint =
        jsonEncode([work.version, lineCode, originalLineCode, input]);
    if (fingerprint != _countFingerprint) {
      _countFingerprint = fingerprint;
      _countRequestId = const Uuid().v4();
    }
    await act(() async {
      if (shortage == null) {
        await api.countFactoryCartons(work, _countRequestId!, input);
      } else {
        await api.receiveFactorySupplement(work, lineCode, {
          ...input,
          'requestId': _countRequestId,
          'originalPalletCode': originalLineCode,
        });
      }
      await draftStore.clear(draftScope);
      if (mounted) {
        setState(() => notice = 'Đã xác nhận số thùng.');
      }
    });
  }

  final transferDrafts = <String, Map<String, dynamic>>{};
  String get _transferScope => 'transfer.${widget.id}';

  void _saveTransferDrafts() {
    final store = ref.read(warehouseScanDraftStoreProvider);
    if (transferDrafts.isEmpty) {
      store.clear(_transferScope);
    } else {
      store.save(_transferScope, 'v1', {'drafts': transferDrafts});
    }
  }

  Future<void> _loadTransferDrafts() async {
    final data = await ref
        .read(warehouseScanDraftStoreProvider)
        .read(_transferScope, 'v1');
    if (!mounted || data == null) return;
    setState(() {
      for (final row in asMap(data['drafts']).entries) {
        transferDrafts.putIfAbsent(row.key, () => asMap(row.value));
      }
    });
  }

  @override
  void initState() {
    super.initState();
    camera = widget.autoScan;
    _loadTransferDrafts();
    loadHistory();
  }

  Future<void> loadHistory() async {
    try {
      final api = ref.read(warehouseDocumentsApiProvider);
      // Scan history is scoped to the document's own warehouse; a destination
      // keeper viewing the source transfer issue would get a 403 here.
      final work = await ref.read(warehouseDocumentProvider(widget.id).future);
      final ids = ref.read(currentUserProvider)?.warehouseIds;
      if (!ownsDocument(ids, work.document) ||
          isIncomingTransfer(widget.mode, work.document, ids)) {
        return;
      }
      final List<Map<String, dynamic>> receiptReports, palletScans;
      if (work.factory) {
        final history = await api.factoryReceiptHistory(widget.id);
        receiptReports = asMapList(history['warehouseReceiptReports']);
        palletScans = asMapList(history['warehousePalletScans']);
      } else {
        final path = '${WarehouseDocumentsApi.base}/${widget.id}';
        receiptReports =
            asMapList(await api.client.get('$path/receipt-reports'));
        palletScans = asMapList(await api.client.get('$path/pallet-scans'));
      }
      final expected = work.factory &&
              asStr(work.document['operationKey'])
                  .startsWith('factory-dispatch:')
          ? await api.factoryCartonExpectation(widget.id)
          : <String, dynamic>{};
      if (mounted) {
        setState(() {
          factoryExpectation = expected;
          reports = receiptReports;
          scanHistory = palletScans;
        });
      }
      if (work.factory &&
          !work.pending &&
          receiptReports.any((row) => asMapList(row['cartons'])
              .any((carton) => carton['disposition'] == 'Missing'))) {
        final linked = await api.factorySupplements(widget.id);
        if (mounted) {
          setState(() => factorySupplementReports = linked);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = ApiException.describe(e));
      }
    }
  }

  Future<void> act(Future<void> Function() action,
      {bool keepCamera = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      if (!keepCamera) camera = false;
      error = null;
      notice = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(() => error = ApiException.describe(e));
        // The banner is off-screen while the camera is up.
        if (keepCamera) {
          showAppSnack(context, ApiException.describe(e), error: true);
        }
      }
    } finally {
      if (mounted) {
        // Every open document screen, not only this one: posting also changes
        // the source request still on the back stack (Fulfilled).
        ref.invalidate(warehouseDocumentProvider);
        ref.invalidate(warehouseDocumentsProvider);
        ref.invalidate(factoryRequestsProvider);
        await loadHistory();
        if (mounted) {
          setState(() => busy = false);
        }
      }
    }
  }

  Future<void> receiveLateTransferCarton(
      WarehouseWork work, Set<String> missing, String code) async {
    setState(() => transferSupplementCamera = false);
    if (!missing.contains(code)) {
      setState(
          () => error = 'Tem này không còn trong số thùng thiếu trên phiếu.');
      return;
    }
    var reason = '';
    var quarantine = false;
    var location = '';
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Nhận bổ sung thùng điều chuyển'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(code),
              LabeledField('Lý do nhận bổ sung',
                  builder: (labelText) => TextField(
                        maxLength: 300,
                        decoration: InputDecoration(labelText: labelText),
                        onChanged: (value) =>
                            update(() => reason = value.trim()),
                      )),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Đưa vào cách ly'),
                value: quarantine,
                onChanged: (value) => update(() => quarantine = value ?? false),
              ),
              if (quarantine)
                LabeledField('Vị trí cách ly',
                    builder: (labelText) => TextField(
                          maxLength: 100,
                          decoration: InputDecoration(labelText: labelText),
                          onChanged: (value) =>
                              update(() => location = value.trim()),
                        )),
            ]),
          ),
          actions: stackActions([
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Đóng'),
            ),
            FilledButton(
              onPressed: reason.isEmpty || quarantine && location.isEmpty
                  ? null
                  : () => Navigator.of(dialogContext).pop({
                        'cartonCode': code,
                        'reason': reason,
                        if (quarantine) 'quarantineLocation': location,
                      }),
              child: const Text('Ghi sổ bổ sung'),
            ),
          ]),
        ),
      ),
    );
    if (!mounted || result == null) return;
    await act(() async {
      await ref.read(warehouseDocumentsApiProvider).post(
            work,
            transferSupplement: result,
          );
      if (mounted) {
        setState(() => notice = 'Đã ghi sổ phiếu nhận bổ sung.');
      }
    });
  }

  Future<void> editTransferCarton(Map<String, dynamic> carton) async {
    final code = asStr(carton['cartonId']);
    final damaged = carton['scannedAt'] != null;
    final disposition = damaged ? 'Damaged' : 'Missing';
    final draft = transferDrafts[code];
    final existing = draft?['disposition'] == disposition ? draft : null;
    final form = GlobalKey<FormState>();
    var reason = asStr(existing?['reason']);
    var location = asStr(existing?['quarantineLocation']);
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(damaged ? 'Cách ly thùng hỏng' : 'Xác nhận thiếu thùng'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(code),
              if (!damaged)
                const Text('Sau khi ghi nhận, phiếu sẽ khóa thùng này.'),
              LabeledField('Lý do',
                  builder: (labelText) => TextFormField(
                        initialValue: reason,
                        maxLength: 300,
                        decoration: InputDecoration(labelText: labelText),
                        onChanged: (value) => reason = value,
                        validator: (value) =>
                            asStr(value).trim().isEmpty ? 'Nhập lý do' : null,
                      )),
              if (damaged)
                LabeledField('Vị trí cách ly',
                    builder: (labelText) => TextFormField(
                          initialValue: location,
                          maxLength: 100,
                          decoration: InputDecoration(
                            labelText: labelText,
                          ),
                          onChanged: (value) => location = value,
                          validator: (value) => asStr(value).trim().isEmpty
                              ? 'Nhập vị trí cách ly'
                              : null,
                        )),
            ],
          ),
        ),
        actions: stackActions([
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Hủy'),
          ),
          if (existing != null)
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'remove'),
              child: const Text('Bỏ lựa chọn'),
            ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(dialog, 'save');
            },
            child: const Text('Lưu lựa chọn'),
          ),
        ]),
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (result == 'remove') {
        transferDrafts.remove(code);
      } else {
        transferDrafts[code] = {
          'cartonCode': code,
          'disposition': disposition,
          'reason': reason.trim(),
          if (damaged) 'quarantineLocation': location.trim(),
        };
      }
    });
    _saveTransferDrafts();
  }

  Future<void> removePickedCarton(WarehouseWork work, List<String> codes,
      {required bool quarantine, bool all = false}) async {
    final form = GlobalKey<FormState>();
    var reason = '';
    var location = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(quarantine
            ? 'Cách ly thùng hỏng'
            : all
                ? 'Xóa lượt quét'
                : 'Xóa thùng đã quét'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(all ? 'Bỏ ${codes.length} thùng đã quét' : codes.single),
            LabeledField(quarantine ? 'Lý do cách ly' : 'Lý do xóa',
                builder: (labelText) => TextFormField(
                      maxLength: 300,
                      decoration: InputDecoration(labelText: labelText),
                      onChanged: (text) => reason = text.trim(),
                      validator: (text) => (text ?? '').trim().isEmpty
                          ? (quarantine
                              ? 'Nhập lý do cách ly'
                              : 'Nhập lý do xóa')
                          : null,
                    )),
            if (quarantine)
              LabeledField('Vị trí cách ly',
                  builder: (labelText) => TextFormField(
                        maxLength: 100,
                        decoration: InputDecoration(labelText: labelText),
                        onChanged: (text) => location = text.trim(),
                        validator: (text) => (text ?? '').trim().isEmpty
                            ? 'Nhập vị trí cách ly'
                            : null,
                      )),
          ]),
        ),
        actions: stackActions([
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState?.validate() == true) {
                Navigator.of(dialog).pop(true);
              }
            },
            child: Text(quarantine ? 'Xác nhận cách ly' : 'Xác nhận xóa'),
          ),
        ]),
      ),
    );
    if (!mounted || confirmed != true) return;
    await act(() async {
      // One request per carton, each with the version the last one returned.
      // A failure stops here; the reload shows what is still on the document.
      final api = ref.read(warehouseDocumentsApiProvider);
      var current = work;
      for (final code in codes) {
        current = await api.removePickedCarton(
            current, code, reason, quarantine ? location : null);
      }
      if (mounted) {
        setState(() => notice = quarantine
            ? 'Đã chuyển thùng vào cách ly.'
            : all
                ? 'Đã xóa lượt quét.'
                : 'Đã xóa thùng đã quét.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(warehouseDocumentProvider(widget.id));
    final user = ref.watch(currentUserProvider);
    final names = ref.watch(warehouseNamesProvider).valueOrNull;
    // Backend only returns sourceDocumentId (Guid); resolve its code from the scoped list.
    final docCodes = {
      for (final x in ref.watch(warehouseDocumentsProvider).valueOrNull ??
          const <WarehouseWork>[])
        x.id: asStr(x.document['code']),
    };
    return AppScaffold(
      appBar: AppHeader(title: const Text('Chứng từ kho')),
      body: AsyncBody(
        value: value,
        onRetry: () => ref.invalidate(warehouseDocumentProvider(widget.id)),
        builder: (w) {
          final d = w.document;
          final own = ownsDocument(user?.warehouseIds, d);
          final transferFailed = w.transportStatus == 'DeliveryFailed';
          final incoming = isIncomingTransfer(
            widget.mode,
            d,
            user?.warehouseIds,
          );
          // Receiving context: the source issue's scans belong to the
          // sending side, even when this keeper also manages that warehouse.
          final showScanWork = own && !incoming;
          final request =
              d['kind'] == 'Request' && d['status'] == 'Open' && own;
          final editable = own && d['status'] == 'Open' && !transferFailed;
          final factoryCartonLines = asMapList(factoryExpectation?['pallets']);
          final byCarton = w.factory;
          final loadingFactoryMode = w.factory &&
              factoryExpectation == null &&
              asStr(d['operationKey']).startsWith('factory-dispatch:');
          final legacyScan = !w.factory;
          final canQuarantinePicked = showScanWork &&
              (d['kind'] == 'Picking' || d['kind'] == 'Issue') &&
              (d['status'] == 'Open' || d['status'] == 'Prepared') &&
              (user?.hasPermission('api:WarehouseDocuments.RemoveCarton') ??
                  false);

          final requiredQuantity = w.lines.fold<num>(
            0,
            (n, l) => n + (l['quantity'] as num? ?? 0),
          );
          final scanned = w.cartons.where((c) => c['scannedAt'] != null).length;
          final transferReceipt =
              d['kind'] == 'Receipt' && d['reason'] == 'Transfer';
          final supplements = {
            for (final row in w.transferSupplements)
              asStr(row['cartonCode']): row,
          };
          final missingTransferCodes = w.cartons
              .where((c) => c['receiptDisposition'] == 'Missing')
              .map((c) => asStr(c['cartonId']))
              .where((code) => !supplements.containsKey(code))
              .toSet();
          String missingTransferLabel(Map<String, dynamic> carton) {
            final supplement = supplements[asStr(carton['cartonId'])];
            final note = carton['receiptReason'];
            if (supplement == null) return 'Thiếu · $note';
            return "Đã nhận bổ sung · ${supplement['receiptCode']} · "
                "${receiptDispositionLabel(supplement['disposition'])} (ban đầu thiếu: $note)";
          }

          final pendingCartons = w.cartons.where(
            (c) => c['receiptDisposition'] == null,
          );
          Map<String, dynamic>? transferDraft(Map<String, dynamic> c) {
            final draft = transferDrafts[asStr(c['cartonId'])];
            return c['receiptDisposition'] == null &&
                    draft?['disposition'] ==
                        (c['scannedAt'] == null ? 'Missing' : 'Damaged')
                ? draft
                : null;
          }

          final scanning =
              transferSupplementCamera || (legacyScan && editable && camera);
          final feedback = <Widget>[
            if (error != null)
              InfoBanner(
                tone: StatusTone.danger,
                icon: AppIcons.error,
                text: error!,
              ),
            if (notice != null)
              InfoBanner(
                tone: StatusTone.success,
                icon: AppIcons.success,
                text: notice!,
              ),
          ];

          final cartonExceptions = pendingCartons
              .map(transferDraft)
              .whereType<Map<String, dynamic>>()
              .toList();
          final readyToAccount = pendingCartons
              .where((c) => c['scannedAt'] != null || transferDraft(c) != null)
              .length;
          final canPost = !busy &&
              own &&
              (d['status'] == 'Open' || d['status'] == 'Prepared') &&
              (w.factory
                  ? (byCarton
                      ? (factoryExpectation?['allReceived'] == true)
                      : !loadingFactoryMode && reports.isNotEmpty)
                  : transferReceipt
                      ? readyToAccount > 0
                      : w.cartons.isNotEmpty && scanned == requiredQuantity);
          final list = ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        Text(asStr(d['code']), style: AppText.cardTitle),
                        StatusChip(
                          label: warehouseStatus(d['status']),
                          tone: wkStatusTone(d['status']),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(documentTypeTitle(d), style: AppText.strong),
                    const SizedBox(height: AppSpacing.s10),
                    if (docCodes[asStr(d['sourceDocumentId'])]?.isNotEmpty ==
                        true)
                      KvRow(
                        'Chứng từ nguồn',
                        docCodes[asStr(d['sourceDocumentId'])]!,
                      ),
                    KvRow(
                      'Kho phụ trách',
                      warehouseLabel(user, names, d['warehouseId']),
                    ),
                    if (d['destinationWarehouseId'] != null &&
                        d['destinationWarehouseId'] != d['warehouseId'])
                      KvRow(
                        'Kho đích',
                        warehouseLabel(
                          user,
                          names,
                          d['destinationWarehouseId'],
                        ),
                      ),
                    KvRow('Ngày lập', AppDates.dateTimeText(d['createdAt'])),
                    if (d['postedAt'] != null)
                      KvRow('Ghi sổ', AppDates.dateTimeText(d['postedAt'])),
                    if (d['note'] != null && asStr(d['note']).isNotEmpty)
                      KvRow('Ghi chú', asStr(d['note'])),
                  ],
                ),
              ),
              // While scanning, the result shows under the camera instead.
              if (!scanning) ...feedback,
              if (incoming)
                const InfoBanner(
                  text:
                      'Lô hàng này đã được kho gửi xuất đi. Nhấn "Bắt đầu kiểm nhận & quét QR" để mở phiếu nhập kho đích và quét từng carton.',
                ),
              if (request && d['reason'] == 'Transfer')
                const InfoBanner(
                  tone: StatusTone.warning,
                  text:
                      'Đây là Lệnh điều chuyển kho do Admin phát hành. Nhấn "Bắt đầu xuất luân chuyển & quét QR" để bắt đầu soạn và quét carton xuất kho.',
                ),
              if (request && d['reason'] == 'Order')
                const InfoBanner(
                  tone: StatusTone.warning,
                  text:
                      'Đây là Lệnh xuất bán hàng do Admin phát hành từ đơn hàng của Đại lý. Nhấn "Bắt đầu xuất kho & quét QR" để mở phiếu xuất và quét từng carton.',
                ),
              if (d['status'] == 'Posted' && !incoming)
                InfoBanner(
                    text: transferReceipt && missingTransferCodes.isNotEmpty
                        ? 'Phiếu đã ghi sổ. Lịch sử xuất/nhập giữ kết quả kiểm đếm ban đầu. Dùng Nhận bổ sung khi thùng thiếu đến.'
                        : 'Phiếu đã ghi sổ. Đây là lịch sử xuất/nhập, không quét lại.'),
              if (transferReceipt && own && missingTransferCodes.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                            camera = false;
                            transferSupplementCamera =
                                !transferSupplementCamera;
                          }),
                  icon: const Icon(AppIcons.scan),
                  label: const Text('Nhận bổ sung thùng đã báo thiếu'),
                ),
              if (transferSupplementCamera)
                const SizedBox(height: AppSpacing.md),
              if (transferSupplementCamera && !busy)
                QrScanView(
                  hint: 'Quét đúng QR của thùng đến muộn',
                  onCode: (code) {
                    if (transferSupplementCamera) {
                      unawaited(receiveLateTransferCarton(
                          w, missingTransferCodes, code));
                    }
                  },
                ),
              if (transferSupplementCamera) ...feedback,
              if (busy) const LinearProgressIndicator(),
              if (!w.factory ||
                  byCarton ||
                  (reports.any(
                          (row) => isFactoryCartonLine(row['palletCode'])) &&
                      factoryCartonLines.isEmpty))
                const SectionTitle('Hàng trong chứng từ'),
              for (final l in w.factory &&
                      legacyScan &&
                      !reports
                          .any((row) => isFactoryCartonLine(row['palletCode']))
                  ? const <Map<String, dynamic>>[]
                  : w.lines)
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${l['sku']} · ${l['productName']}',
                        style: AppText.strong,
                      ),
                      Text(
                        '${l['batchCode'] ?? l['sourceLotCode'] ?? ''}\nHSD: ${AppDates.dateText(l['expirationDate'])} · ${formatQuantity(l['quantity'])} thùng',
                        style: AppText.bodySmall,
                      ),
                    ],
                  ),
                ),
              if (byCarton) ...[
                const SectionTitle('Kiểm đếm thùng carton'),
                for (final line in factoryCartonLines)
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${line['sku']} · ${line['batchCode']}',
                            style: AppText.strong),
                        Text('${line['cartonCount']} thùng dự kiến'),
                        if (line['received'] == true)
                          Text(
                              'Đạt ${line['acceptedCount']} · Thiếu ${line['missingCount']} · Hỏng ${line['damagedCount']} · Dư ${line['excessCount']}'),
                        if (editable && line['received'] != true)
                          OutlinedButton(
                            onPressed:
                                busy ? null : () => _countCartons(w, line),
                            child: const Text('Kiểm đếm'),
                          ),
                      ],
                    ),
                  ),
              ],
              if (own && factorySupplementReports.isNotEmpty) ...[
                const SectionTitle('Nhận bổ sung theo phiếu thiếu'),
                for (final shortage in factorySupplementReports)
                  if (!isFactoryCartonLine(shortage['palletCode']) &&
                      ((shortage['outstandingReplacementCartonCodes'] ??
                                  shortage['missingCartonCodes']) as List?)
                              ?.isNotEmpty ==
                          true)
                    for (final pallet in {
                      if ((shortage['missingCartonCodes'] as List?)
                              ?.isNotEmpty ==
                          true)
                        asStr(shortage['palletCode']),
                      for (final dispatch
                          in asMapList(shortage['replacementDispatches']))
                        for (final code
                            in (dispatch['palletCodes'] as List?) ?? const [])
                          if (!isFactoryCartonLine(code)) asStr(code),
                    })
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => _countCartons(
                                w,
                                {
                                  'code': pallet,
                                  'batchCode': shortage['batchCode'] ?? pallet,
                                  'cartonCount': ((shortage[
                                              'outstandingReplacementCartonCodes'] ??
                                          shortage[
                                              'missingCartonCodes']) as List)
                                      .length,
                                },
                                shortage: shortage),
                        icon: const Icon(AppIcons.scan),
                        label: const Text('Quét từng thùng nhận bù'),
                      ),
                for (final shortage in factorySupplementReports)
                  for (final dispatch
                      in asMapList(shortage['replacementDispatches']))
                    for (final line in asMapList(dispatch['lines']))
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${dispatch['code']} · ${line['batchCode']}',
                                style: AppText.strong),
                            Text('${line['cartonCount']} thùng xuất bù'),
                            if (asMapList(shortage['supplements']).any(
                                (receipt) =>
                                    receipt['palletCode'] == line['code'] &&
                                    receipt['closedDispatchCartonCount'] !=
                                        null))
                              const Text('Đã đối chiếu')
                            else
                              OutlinedButton(
                                onPressed: busy
                                    ? null
                                    : () => _countCartons(w, line,
                                        shortage: shortage),
                                child: const Text('Kiểm đếm thùng bù'),
                              ),
                          ],
                        ),
                      ),
              ],
              if (legacyScan &&
                  editable &&
                  (d['kind'] == 'Receipt' ||
                      (d['kind'] == 'Picking' || d['kind'] == 'Issue')))
                FilledButton.icon(
                  onPressed:
                      busy ? null : () => setState(() => camera = !camera),
                  icon: const Icon(AppIcons.scan),
                  label: const Text(
                    'Quét carton thực tế',
                  ),
                ),
              // Camera stays open between scans; a code read while one is being
              // saved is ignored (the keeper simply scans it again).
              if (legacyScan && editable && camera)
                QrScanView(
                  allowManual: false,
                  hint: 'Quét QR từng thùng',
                  demoCodes: w.demoCartonIds ?? const <String>[],
                  // Each scan bumps the document version; chain them.
                  onDemoScan: (codes, count) => act(() async {
                    final api = ref.read(warehouseDocumentsApiProvider);
                    var current = w;
                    for (final code in codes) {
                      current = await api.scanCarton(current, code);
                    }
                    if (mounted) {
                      setState(() => notice =
                          'Đã ghi nhận ${codes.length} thùng. Chờ xác nhận ghi sổ.');
                    }
                  }, keepCamera: true),
                  onCode: (code) => act(() async {
                    await ref
                        .read(warehouseDocumentsApiProvider)
                        .scanCarton(w, code);
                    if (mounted) {
                      if (context.mounted) {
                        showAppSnack(context, 'Đã quét $code');
                      }
                      setState(() =>
                          notice = 'Đã ghi nhận thùng. Chờ xác nhận ghi sổ.');
                    }
                  }, keepCamera: true),
                ),
              if (legacyScan && editable && camera && !transferSupplementCamera)
                ...feedback,
              // Source-side issue progress is not this keeper's receipt progress.
              if (!w.factory && showScanWork)
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Tiến độ quét', style: AppText.strong),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Đã quét $scanned / ${formatQuantity(requiredQuantity)} thùng',
                        style: AppText.bodySmall,
                      ),
                      if (transferReceipt) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Đạt ${w.cartons.where((c) => c['receiptDisposition'] == 'Accepted' || !w.pending && c['receiptDisposition'] == null && c['scannedAt'] != null).length + w.transferSupplements.where((row) => row['disposition'] == 'Accepted').length} · '
                          'Cách ly ${w.cartons.where((c) => c['receiptDisposition'] == 'Damaged').length + w.transferSupplements.where((row) => row['disposition'] == 'Damaged').length} · '
                          'Thiếu ${missingTransferCodes.length} · '
                          'Chờ ghi nhận ${w.pending ? pendingCartons.length : 0}',
                        ),
                      ],
                      const SizedBox(height: AppSpacing.xs),
                      LinearProgressIndicator(
                        value: requiredQuantity > 0
                            ? (scanned / requiredQuantity).clamp(0, 1)
                            : 0,
                      ),
                    ],
                  ),
                ),
              if (canQuarantinePicked && !w.factory && scanned > 0)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => removePickedCarton(
                          w,
                          [
                            for (final c in w.cartons)
                              if (c['scannedAt'] != null) asStr(c['cartonId'])
                          ],
                          quarantine: false,
                          all: true),
                  child: const Text('Xóa lượt quét'),
                ),
              if (showScanWork && !w.factory)
                for (final c in w.cartons)
                  AppCard(
                    child: Row(
                      children: [
                        Icon(
                          c['scannedAt'] == null
                              ? AppIcons.radioOff
                              : AppIcons.success,
                          color: c['scannedAt'] == null
                              ? AppColors.textMuted
                              : AppColors.success,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(asStr(c['cartonId']), style: AppText.strong),
                              Text(
                                  switch (c['receiptDisposition']) {
                                    'Accepted' => 'Đạt · Đã nhập kho',
                                    'Damaged' =>
                                      "Cách ly · ${c['quarantineLocation']} · ${c['receiptReason']}",
                                    'Missing' => missingTransferLabel(c),
                                    _ => c['scannedAt'] == null
                                        ? 'Chưa quét'
                                        : 'Đã quét: ${AppDates.dateTimeText(c['scannedAt'])}',
                                  },
                                  style: AppText.mutedSmall),
                              if (transferReceipt &&
                                  editable &&
                                  c['receiptDisposition'] == null)
                                TextButton(
                                  onPressed:
                                      busy ? null : () => editTransferCarton(c),
                                  child: Text(
                                    transferDraft(c) != null
                                        ? 'Sửa lựa chọn ${c['scannedAt'] != null ? 'cách ly' : 'thiếu'}'
                                        : c['scannedAt'] != null
                                            ? 'Hỏng · cách ly'
                                            : 'Xác nhận thiếu',
                                  ),
                                ),
                              if (canQuarantinePicked && c['scannedAt'] != null)
                                Wrap(children: [
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => removePickedCarton(
                                            w, [asStr(c['cartonId'])],
                                            quarantine: false),
                                    child: const Text('Xóa thùng đã quét'),
                                  ),
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => removePickedCarton(
                                            w, [asStr(c['cartonId'])],
                                            quarantine: true),
                                    child: const Text('Cách ly thùng hỏng'),
                                  ),
                                ]),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              if (transferFailed)
                const InfoBanner(
                  tone: StatusTone.warning,
                  icon: AppIcons.warning,
                  text: 'Giao luân chuyển thất bại. Chờ điều phối giao lại.',
                ),
              if (!transferFailed && own && w.pending && !canPost)
                InfoBanner(
                  tone: StatusTone.warning,
                  icon: AppIcons.warning,
                  text: w.factory
                      ? 'Cần xác nhận số thùng trên từng dòng trước khi ghi sổ phiếu.'
                      : transferReceipt
                          ? 'Quét thùng đã đến hoặc xác nhận thùng thiếu để ghi nhận đợt nhập.'
                          : 'Cần quét đủ ${formatQuantity(requiredQuantity)} thùng (đã quét $scanned/${formatQuantity(requiredQuantity)}) để ghi sổ.',
                ),
              if (scanHistory.isNotEmpty)
                const SectionTitle('Lịch sử kiểm đếm'),
              for (final s in scanHistory)
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Ghi nhận kiểm đếm', style: AppText.strong),
                      Text(
                        '${s['scannedByName']} · ${AppDates.dateTimeText(s['scannedAt'])}',
                        style: AppText.mutedSmall,
                      ),
                    ],
                  ),
                ),
              if (w.factory && reports.isNotEmpty) ...[
                const SectionTitle('Thùng đã kiểm đếm theo lô'),
                for (final batch in reports
                    .map((row) => asStrOrNull(row['batchCode']))
                    .toSet())
                  ExpansionTile(
                    key: ValueKey(batch),
                    title:
                        Text(batch == null ? 'Chưa xác định lô' : 'Lô $batch'),
                    children: [
                      for (final row in reports.where(
                          (row) => asStrOrNull(row['batchCode']) == batch))
                        for (final carton in asMapList(row['cartons']))
                          ListTile(
                            title: Text(asStr(carton['cartonCode'])),
                            subtitle: Text(
                                receiptDispositionLabel(carton['disposition'])),
                          ),
                    ],
                  ),
              ],
            ],
          );
          final showPost = own &&
              !transferFailed &&
              w.pending &&
              (d['kind'] == 'Receipt' ||
                  (d['kind'] == 'Picking' || d['kind'] == 'Issue'));
          final showStart = request || (incoming && !transferFailed);
          if (!showPost && !showStart) return list;
          // Pinned so the main actions stay visible while scrolling long line/carton lists.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: list),
              DecoratedBox(
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  border: Border(top: BorderSide(color: AppColors.divider)),
                ),
                child: SafeArea(
                  minimum: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppSpacing.sm,
                    children: [
                      if (showStart)
                        FilledButton.icon(
                          icon: const Icon(AppIcons.scan),
                          onPressed: busy
                              ? null
                              : () => act(() async {
                                    final child = await ref
                                        .read(warehouseDocumentsApiProvider)
                                        .child(w.id);
                                    if (context.mounted) {
                                      context.pushReplacement(
                                        '/wk/document/${child.id}?mode=${widget.mode ?? ''}&scan=1',
                                      );
                                    }
                                  }),
                          label: Text(
                            incoming
                                ? 'Bắt đầu kiểm nhận & quét QR'
                                : d['reason'] == 'Transfer'
                                    ? 'Bắt đầu xuất luân chuyển & quét QR'
                                    : 'Bắt đầu xuất kho & quét QR',
                          ),
                        ),
                      if (showPost)
                        FilledButton(
                          onPressed: canPost
                              ? () => act(() async {
                                    final result = await ref
                                        .read(warehouseDocumentsApiProvider)
                                        .post(
                                          w,
                                          cartonExceptions: transferReceipt
                                              ? cartonExceptions
                                              : null,
                                        );
                                    transferDrafts.clear();
                                    _saveTransferDrafts();
                                    if (context.mounted && result.id != w.id) {
                                      context.pushReplacement(
                                        '/wk/document/${result.id}?mode=${widget.mode ?? ''}',
                                      );
                                    } else if (mounted) {
                                      setState(
                                        () => notice = transferReceipt &&
                                                result.pending
                                            ? 'Đã ghi nhận đợt nhập. Các thùng còn chờ có thể được ghi nhận sau.'
                                            : 'Đã ghi sổ chứng từ.',
                                      );
                                    }
                                  })
                              : null,
                          child: Text(
                            d['kind'] == 'Receipt'
                                ? (d['reason'] == 'Transfer'
                                    ? (readyToAccount > 0 &&
                                            readyToAccount <
                                                pendingCartons.length
                                        ? 'Ghi nhận đợt nhập'
                                        : 'Xác nhận nhập kho & ghi sổ PNK')
                                    : 'Hoàn tất phiếu nhập kho')
                                : (d['reason'] == 'Transfer'
                                    ? 'Xác nhận xuất luân chuyển & ghi sổ PXK'
                                    : 'Xác nhận xuất và ghi sổ PXK'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
