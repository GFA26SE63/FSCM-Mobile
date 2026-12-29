import 'dart:async';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:fscm_mobile/shared/widgets/kv_row.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';

/// Camera QR scanner with a manual-entry field.
class QrScanView extends StatefulWidget {
  const QrScanView({
    super.key,
    required this.onCode,
    this.hint = 'Đưa mã QR vào khung',
    this.manualLabel = 'Hoặc nhập mã thủ công',
    this.height = 260,
    this.allowManual = true,
    this.demoCodes = const <String>[],
    this.onDemoScan,
    this.demoCount,
    this.controller,
  });

  /// Called with the raw text of each (de-duplicated) scan.
  final ValueChanged<String> onCode;
  final String hint;
  final String manualLabel;
  final double height;
  final bool allowManual;

  /// Real codes still expected by the screen. The server sends them only while
  /// the admin demo switch is on; the "Quét nhanh" button shows when non-empty.
  final List<String> demoCodes;

  /// Async handler for the first [count] of [demoCodes] (fewer when the
  /// screen still has to fetch codes); defaults to [onCode] per code.
  final Future<void> Function(List<String> codes, int count)? onDemoScan;

  /// Overrides the shown count when [onDemoScan] can still fetch codes itself.
  final int? demoCount;

  /// Lets a screen that stays mounted under another scanner release the camera
  /// (`stop()`) first; only one camera session can be open at a time.
  final MobileScannerController? controller;

  @override
  State<QrScanView> createState() => _QrScanViewState();
}

class _QrScanViewState extends State<QrScanView> {
  bool _demoBusy = false;
  final TextEditingController _demoQty = TextEditingController();
  String _demoError = '';

  int get _demoMax => widget.demoCount ?? widget.demoCodes.length;

  Future<void> _demoScan() async {
    final text = _demoQty.text.trim();
    final count = text.isEmpty ? _demoMax : int.tryParse(text);
    if (count == null || count < 1 || count > _demoMax) {
      setState(() => _demoError = 'Nhập số thùng từ 1 đến $_demoMax.');
      return;
    }
    final codes = widget.demoCodes.take(count).toList(growable: false);
    setState(() {
      _demoBusy = true;
      _demoError = '';
    });
    try {
      if (widget.onDemoScan != null) {
        await widget.onDemoScan!(codes, count);
      } else {
        // Same path as a camera scan, so every screen check still runs.
        codes.forEach(widget.onCode);
      }
      _demoQty.clear();
    } finally {
      if (mounted) setState(() => _demoBusy = false);
    }
  }

  final TextEditingController _manual = TextEditingController();
  String? _lastCode;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _manual.dispose();
    _demoQty.dispose();
    _cameraFailed.dispose();
    super.dispose();
  }

  void _emit(String raw) {
    final code = raw.trim();
    if (code.isEmpty) return;
    // The camera reports the same code every frame: report it again only after
    // it has been out of view for 2 s.
    final repeat = code == _lastCode;
    _lastCode = code;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), () => _lastCode = null);
    if (!repeat) widget.onCode(code);
  }

  final ValueNotifier<bool> _cameraFailed = ValueNotifier<bool>(false);

  /// The scanner reports its state from inside a build, so apply it after.
  void _reportCamera({required bool failed}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _cameraFailed.value = failed;
      });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          // Without a camera the box grows with the message instead of
          // scrolling inside it, which would swallow the page's swipe.
          child: ValueListenableBuilder<bool>(
            valueListenable: _cameraFailed,
            builder: (context, failed, guide) => Stack(
              children: <Widget>[
                Positioned.fill(
                  child: MobileScanner(
                    controller: widget.controller,
                    onDetect: (capture) {
                      for (final b in capture.barcodes) {
                        final v = b.rawValue;
                        if (v != null && v.isNotEmpty) {
                          _emit(v);
                          break;
                        }
                      }
                    },
                    errorBuilder: (context, error, child) {
                      _reportCamera(failed: true);
                      return const ColoredBox(color: Color(0xFF1B1F1D));
                    },
                    // Built only while the camera runs, e.g. after a retry.
                    overlayBuilder: (context, constraints) {
                      _reportCamera(failed: false);
                      return const SizedBox.shrink();
                    },
                  ),
                ),
                if (failed)
                  ConstrainedBox(
                    constraints:
                        BoxConstraints(minHeight: _cameraHeight(context)),
                    child: _CameraUnavailable(allowManual: widget.allowManual),
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    height: _cameraHeight(context),
                    child: guide,
                  ),
              ],
            ),
            child: IgnorePointer(
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 190,
                      height: 190,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.white, width: 3),
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 10,
                    child: Text(
                      widget.hint,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        shadows: <Shadow>[Shadow(blurRadius: 6)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_demoMax > 0) ...<Widget>[
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              SizedBox(
                width: 120,
                child: TextField(
                  controller: _demoQty,
                  enabled: !_demoBusy,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Số thùng',
                    hintText: 'Tối đa $_demoMax',
                  ),
                  onSubmitted: (_) => _demoScan(),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: _demoBusy ? null : _demoScan,
                  icon: const Icon(AppIcons.flash),
                  label: Text(_demoBusy
                      ? 'Đang quét nhanh...'
                      : 'Quét nhanh (demo) · còn $_demoMax'),
                ),
              ),
            ],
          ),
          if (_demoError.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _demoError,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
        if (widget.allowManual) const SizedBox(height: 12),
        if (widget.allowManual)
          Row(
            children: <Widget>[
              Expanded(
                child: _manualField(context),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(64, 48),
                ),
                onPressed: () => _submitManual(_manual.text),
                child: const Text('OK'),
              ),
            ],
          ),
      ],
    );
  }

  Widget _manualField(BuildContext context) {
    // Inside the field a long label is cut off at very large text.
    final huge = isHugeText(context);
    final field = TextField(
      controller: _manual,
      textCapitalization: TextCapitalization.characters,
      decoration: InputDecoration(labelText: huge ? null : widget.manualLabel),
      onSubmitted: _submitManual,
    );
    if (!huge) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ExcludeSemantics(child: Text(widget.manualLabel)),
        Semantics(label: widget.manualLabel, child: field),
      ],
    );
  }

  /// At most a third of the screen, so the manual field and the results stay
  /// reachable; never smaller than the guide frame.
  double _cameraHeight(BuildContext context) => math.min(
      widget.height, math.max(220, MediaQuery.sizeOf(context).height / 3));

  void _submitManual(String text) {
    _lastCode = null;
    _emit(text);
    _manual.clear();
  }
}

class _CameraUnavailable extends StatelessWidget {
  const _CameraUnavailable({required this.allowManual});
  final bool allowManual;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF1B1F1D),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            allowManual
                ? 'Không mở được camera. Cấp quyền camera hoặc nhập mã thủ công bên dưới.'
                : 'Không mở được camera. Cấp quyền camera để quét hàng thực tế.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
        ),
      ),
    );
  }
}
