import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:fscm_mobile/core/network/api_exception.dart';
import 'package:fscm_mobile/core/utils/id_format.dart';
import 'package:fscm_mobile/core/utils/status_tone.dart';
import 'package:fscm_mobile/data/repositories/warehouse_repository.dart';
import 'package:fscm_mobile/features/common/notifications/notification_bell_button.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/routes.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';
import 'package:fscm_mobile/shared/widgets/info_banner.dart';
import 'package:fscm_mobile/shared/widgets/qr_scan_view.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/section_title.dart';

/// Central "Quét QR" of the Warehouse Keeper: classifies the code and opens
/// the label or picking list. With [labelsOnly] it is the
/// "Tra cứu tem" screen reached from the home page.
class WkScanScreen extends ConsumerStatefulWidget {
  const WkScanScreen({
    super.key,
    this.labelsOnly = false,
  });

  final bool labelsOnly;

  @override
  ConsumerState<WkScanScreen> createState() => _WkScanScreenState();
}

class _WkScanScreenState extends ConsumerState<WkScanScreen> {
  String _error = '';
  bool _opening = false;

  Future<void> _onCode(String raw) async {
    if (_opening) return;

    final code = raw.trim().toUpperCase();
    final kind = IdFormat.classify(code);

    String? route;
    switch (kind) {
      case ScannedCodeKind.label:
        // Make sure the label exists before navigating.
        try {
          await ref.read(warehouseRepositoryProvider).label(code);
        } on ApiException catch (e) {
          if (mounted) setState(() => _error = e.message);
          return;
        }
        route = AppRoutes.wkLabel(code);
        break;
      case ScannedCodeKind.pickingList:
        route = widget.labelsOnly ? null : AppRoutes.wkPickingDetail(code);
        break;
      case ScannedCodeKind.document:
        route = null;
        break;
      default:
        route = null;
    }

    if (route == null) {
      setState(() => _error = widget.labelsOnly
          ? 'Mã "$code" không phải tem (TEM-000000).'
          : 'Không nhận diện được mã "$code". Quét tem hoặc phiếu soạn hàng (DH-000000A).');
      return;
    }

    setState(() {
      _opening = true;
      _error = '';
    });

    try {
      if (!mounted) return;
      await context.push<void>(route);
    } finally {
      if (mounted) {
        setState(() => _opening = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      appBar: AppHeader(
        title: Text(widget.labelsOnly ? 'Tra cứu tem' : 'Quét QR'),
        actions: const [NotificationBellButton()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          InfoBanner(
            icon: AppIcons.scan,
            text: widget.labelsOnly
                ? 'Quét tem để xem lô hàng, số lượng, vị trí, tem gốc/con và lịch sử.'
                : 'Quét tem để tra cứu hoặc phiếu soạn hàng để lấy hàng.',
          ),
          const SectionTitle('Quét tem'),
          if (_opening)
            const Center(child: CircularProgressIndicator())
          else
            QrScanView(onCode: _onCode),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            InfoBanner(
              tone: StatusTone.danger,
              icon: AppIcons.error,
              text: _error,
            ),
          ],
        ],
      ),
    );
  }
}
