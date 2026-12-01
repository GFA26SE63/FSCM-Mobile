import 'package:flutter/material.dart';
import 'package:fscm_mobile/core/utils/dates.dart';
import 'package:fscm_mobile/data/models/json_utils.dart';
import 'package:fscm_mobile/shared/widgets/app_card.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';
import 'warehouse_pallets_api.dart';

Future<String?> scanPalletCode(BuildContext context, String title) {
  var completed = false;
  return Navigator.of(context).push<String>(MaterialPageRoute(
      builder: (context) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            QrScanView(
                hint: title,
                onCode: (code) {
                  if (completed || ModalRoute.of(context)?.isCurrent != true) {
                    return;
                  }
                  completed = true;
                  Navigator.of(context).pop(code);
                }),
          ]))));
}

class PalletContents extends StatelessWidget {
  const PalletContents(
      {super.key, required this.pallet, this.retained = const {}});
  final WarehousePallet pallet;
  final Set<String> retained;
  @override
  Widget build(BuildContext context) => AppCard(
          child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        initiallyExpanded: pallet.cartons.length <= 10,
        title: Text('${pallet.code} · ${pallet.cartons.length} thùng',
            style: Theme.of(context).textTheme.titleMedium),
        subtitle: const Text('Xem mã thùng, lô và hạn sử dụng'),
        children: [
          for (final carton in pallet.cartons)
            Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                        '${asStr(carton['code'])}${retained.contains(carton['code']) ? ' · Giữ lại' : ''}\n'
                        '${asStr(carton['sku'])} · Lô ${asStr(carton['batchCode'])} · '
                        'HSD ${AppDates.dateText(carton['expirationDate'])} · ${asStr(carton['status'])}')))
        ],
      ));
}
