/// Shared screen frame: header, safe area and pinned footer
/// (design: docs/redesign/03, sections 5 and 6).
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:fscm_mobile/shared/theme/app_colors.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';

/// Wraps the whole app so the header can grow to hold two title lines at
/// large text. Material caps app bar titles at 1.34.
class AppFrame extends StatelessWidget {
  const AppFrame({super.key, required this.child});

  final Widget child;

  static double headerHeight(BuildContext context) {
    final scale = math.min(MediaQuery.textScalerOf(context).scale(1), 1.34);
    return math.max(AppSizes.header, 45 * scale + 12);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
          appBarTheme:
              theme.appBarTheme.copyWith(toolbarHeight: headerHeight(context))),
      child: child,
    );
  }
}

/// [AppBar] whose plain-text title may wrap to two lines.
class AppHeader extends StatelessWidget implements PreferredSizeWidget {
  AppHeader({
    super.key,
    Widget? title,
    List<Widget>? actions,
    Widget? leading,
    PreferredSizeWidget? bottom,
    double? titleSpacing,
    bool automaticallyImplyLeading = true,
  }) : _bar = AppBar(
          // A column title (name and subtitle) already fills the height.
          title: title is Text ? _WrappingTitle(title) : title,
          actions: actions,
          leading: leading,
          bottom: bottom,
          titleSpacing: titleSpacing,
          automaticallyImplyLeading: automaticallyImplyLeading,
        );

  final AppBar _bar;

  @override
  Size get preferredSize => _bar.preferredSize;

  @override
  Widget build(BuildContext context) => _bar;
}

class _WrappingTitle extends StatelessWidget {
  const _WrappingTitle(this.title);

  final Widget title;

  /// Narrower than this, two lines would break words apart.
  static const double _minWrapWidth = 160;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < _minWrapWidth
            ? title
            : DefaultTextStyle.merge(softWrap: true, maxLines: 2, child: title),
      );
}

/// [Scaffold] that keeps the body clear of the system gesture bar.
class AppScaffold extends StatelessWidget {
  const AppScaffold({
    super.key,
    this.appBar,
    required this.body,
    this.bottomNavigationBar,
    this.floatingActionButton,
    this.backgroundColor,
  });

  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: appBar,
        // No-op when a bottom bar already consumes the inset.
        body: SafeArea(top: false, child: body),
        bottomNavigationBar: bottomNavigationBar,
        floatingActionButton: floatingActionButton,
        backgroundColor: backgroundColor,
      );
}

/// Pinned footer. Rides above the keyboard and never takes more than a third
/// of what is visible; taller content scrolls inside it.
class ActionBar extends StatelessWidget {
  const ActionBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final visible = MediaQuery.sizeOf(context).height - keyboard;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: visible / 3),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: SizedBox(width: double.infinity, child: child),
            ),
          ),
        ),
      ),
    );
  }
}
