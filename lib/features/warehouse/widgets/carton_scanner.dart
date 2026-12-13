import 'package:flutter/material.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';

Future<String?> scanCartonCode(BuildContext context, String title) {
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
