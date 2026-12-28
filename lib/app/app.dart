import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fscm_mobile/app/router.dart';
import 'package:fscm_mobile/app/theme.dart';
import 'package:fscm_mobile/data/repositories/auth_repository.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';
import 'package:fscm_mobile/shared/widgets/app_scaffold.dart';

/// Shared presentation-level feedback channel.
///
/// Screens own the decision to show feedback. This controller only coordinates
/// the resulting toast so repeated taps and concurrent operations do not hide
/// important errors or build up a queue of stale success messages.
final RootFeedbackController rootFeedback = RootFeedbackController();

void showRootStatus(String message,
    {bool error = false, Duration? latestDuration}) {
  rootFeedback.show(message, error: error, latestDuration: latestDuration);
}

void showRootUndoStatus(String message, {required VoidCallback onUndo}) {
  rootFeedback.showUndo(message, onUndo: onUndo);
}

void hideRootUndoStatus() => rootFeedback.hideUndo();

class ToastData {
  ToastData(this.message,
      {this.error = false, this.onUndo, required this.duration});

  final String message;
  final bool error;
  final VoidCallback? onUndo;
  final Duration duration;
}

class RootFeedbackController {
  RootFeedbackController({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  static const Duration _cooldown = Duration(seconds: 3);
  static const Duration _duration = Duration(seconds: 4);
  static const Duration _undoDuration = Duration(seconds: 5);
  static const Duration _errorDuration = Duration(seconds: 6);

  final DateTime Function() _clock;
  final Map<String, DateTime> _recent = <String, DateTime>{};
  final Queue<ToastData> _pendingErrors = Queue<ToastData>();

  /// The toast on screen; [ToastHost] renders it and owns its timer.
  final ValueNotifier<ToastData?> current = ValueNotifier<ToastData?>(null);

  /// Without a mounted [ToastHost] messages are dropped, never kept for later.
  int _hosts = 0;

  /// Shows only one feedback channel at a time.
  ///
  /// Success messages are intentionally never queued: the updated screen is
  /// already the acknowledgement, and a stale success must not cover the next
  /// CTA. Errors preempt a success and are queued in arrival order so an
  /// important failure is never silently discarded.
  void show(String message, {bool error = false, Duration? latestDuration}) {
    final normalized = message.trim();
    if (normalized.isEmpty || _hosts == 0) return;

    bool same(ToastData? toast) =>
        toast != null && toast.error == error && toast.message == normalized;
    final now = _clock();
    final fingerprint = '${error ? 'error' : 'info'}:$normalized';
    _recent.removeWhere((_, seenAt) => now.difference(seenAt) >= _cooldown);
    final active = current.value;
    if (_recent.containsKey(fingerprint) ||
        same(active) ||
        _pendingErrors.any(same)) {
      return;
    }
    _recent[fingerprint] = now;

    final toast = ToastData(normalized,
        error: error,
        duration: latestDuration ?? (error ? _errorDuration : _duration));
    if (error && active != null && active.error) {
      _pendingErrors.add(toast);
      return;
    }
    if (!error &&
        active != null &&
        (latestDuration == null || active.error || active.onUndo != null)) {
      return;
    }
    current.value = toast;
  }

  void showUndo(String message, {required VoidCallback onUndo}) {
    final normalized = message.trim();
    if (normalized.isEmpty || _hosts == 0) return;
    // An error on screen comes back once the undo toast is gone.
    final active = current.value;
    if (active != null && active.error) _pendingErrors.addFirst(active);
    current.value =
        ToastData(normalized, onUndo: onUndo, duration: _undoDuration);
  }

  /// Hides a pending undo message (e.g. when its screen is left, where "Hoàn
  /// tác" would no longer make sense). Errors and other messages are untouched.
  void hideUndo() {
    final active = current.value;
    if (active?.onUndo != null) dismiss(active!);
  }

  /// Removes [toast] if it is still on screen, then shows the next error.
  void dismiss(ToastData toast) {
    if (!identical(current.value, toast)) return;
    current.value =
        _pendingErrors.isEmpty ? null : _pendingErrors.removeFirst();
  }

  void _attach() => _hosts++;

  void _detach() {
    if (--_hosts > 0) return;
    _pendingErrors.clear();
    _recent.clear();
    current.value = null;
  }
}

/// Lays the current toast over the top of the app, above every route and dialog.
class ToastHost extends StatefulWidget {
  const ToastHost({super.key, required this.controller, required this.child});

  final RootFeedbackController controller;
  final Widget child;

  @override
  State<ToastHost> createState() => _ToastHostState();
}

class _ToastHostState extends State<ToastHost> {
  Timer? _timer;
  ToastData? _toast;

  @override
  void initState() {
    super.initState();
    widget.controller._attach();
    widget.controller.current.addListener(_onChanged);
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.controller.current.removeListener(_onChanged);
    widget.controller._detach();
    super.dispose();
  }

  void _onChanged() {
    // A screen may hide its toast from dispose(), while the tree is locked.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _apply());
    } else {
      _apply();
    }
  }

  void _apply() {
    if (!mounted) return;
    final toast = widget.controller.current.value;
    if (identical(toast, _toast)) return;
    _timer?.cancel();
    // With a screen reader on, "Hoàn tác" stays until used or dismissed.
    final keep =
        toast?.onUndo != null && MediaQuery.accessibleNavigationOf(context);
    if (toast != null && !keep) {
      _timer = Timer(toast.duration, () => widget.controller.dismiss(toast));
    }
    setState(() => _toast = toast);
  }

  @override
  Widget build(BuildContext context) {
    final toast = _toast;
    return Stack(children: <Widget>[
      widget.child,
      if (toast != null)
        // Under the app bar, so Back and header actions stay reachable.
        Positioned(
          top: Theme.of(context).appBarTheme.toolbarHeight ?? AppSizes.header,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            minimum: const EdgeInsets.all(AppSpacing.md),
            child: Dismissible(
              key: ObjectKey(toast),
              direction: DismissDirection.up,
              onDismissed: (_) => widget.controller.dismiss(toast),
              child: ToastCard(
                toast: toast,
                onDismiss: () => widget.controller.dismiss(toast),
              ),
            ),
          ),
        ),
    ]);
  }
}

class ToastCard extends StatelessWidget {
  const ToastCard({super.key, required this.toast, required this.onDismiss});

  final ToastData toast;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final onUndo = toast.onUndo;
    // Coloured side bar and title; the title names the type, so colour is not
    // the only cue.
    final (String title, Color accent) = toast.error
        ? ('Lỗi', AppColors.danger)
        : onUndo != null
            ? ('Thông báo', AppColors.info)
            : ('Thành công', AppColors.success);
    final text = Theme.of(context).textTheme;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child:
            FractionalTranslation(translation: Offset(0, t - 1), child: child),
      ),
      child: Semantics(
        container: true,
        liveRegion: true,
        onDismiss: onDismiss,
        child: DecoratedBox(
          // A hairline plus two soft shadows keeps the white card apart from
          // a white app bar without tinting the card or the page.
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: _radius,
            border: Border.all(color: AppColors.divider),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                  color: Color(0x1F141816),
                  offset: Offset(0, 2),
                  blurRadius: 6),
              BoxShadow(
                  color: Color(0x33141816),
                  offset: Offset(0, 12),
                  blurRadius: 28,
                  spreadRadius: -4),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Stack(children: <Widget>[
              Positioned(
                left: AppSpacing.md,
                top: AppSpacing.md,
                bottom: AppSpacing.md,
                width: 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 28, right: AppSpacing.xs),
                child: Row(children: <Widget>[
                  Expanded(
                    child: Padding(
                      padding:
                          const EdgeInsets.symmetric(vertical: AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(title,
                              style: text.titleSmall?.copyWith(
                                  color: accent, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(toast.message,
                              style: text.bodyMedium?.copyWith(
                                  color: AppColors.textLabel, height: 1.35)),
                          // Below the message, so large text never squeezes it.
                          if (onUndo != null)
                            TextButton(
                              style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero),
                              onPressed: () {
                                onDismiss();
                                onUndo();
                              },
                              child: const Text('Hoàn tác'),
                            ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: onDismiss,
                    color: AppColors.textMuted,
                    icon: const Icon(AppIcons.close,
                        size: AppIconSize.medium, semanticLabel: 'Đóng'),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  static const BorderRadius _radius = BorderRadius.all(Radius.circular(14));
}

/// Root widget: Vietnamese `MaterialApp.router` with the teal theme,
/// automatic session/scope verification on resume (§3.3), and 403 banner (§2.3).
class FscmApp extends ConsumerStatefulWidget {
  const FscmApp({super.key});

  @override
  ConsumerState<FscmApp> createState() => _FscmAppState();
}

class _FscmAppState extends ConsumerState<FscmApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // SPRINT_1_FRONTEND_MOBILE_API_GUIDE.md §3.3:
      // "Khi app resume hoặc nhận 401/403, phải tái kiểm tra phiên/scope."
      unawaited(
        ref.read(authControllerProvider.notifier).verifySessionOnResume(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'FSCM',
      debugShowCheckedModeBanner: false,
      builder: (context, child) =>
          AppFrame(child: ToastHost(controller: rootFeedback, child: child!)),
      theme: buildAppTheme(),
      routerConfig: router,
      locale: const Locale('vi', 'VN'),
      supportedLocales: const <Locale>[Locale('vi', 'VN'), Locale('en', 'US')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
