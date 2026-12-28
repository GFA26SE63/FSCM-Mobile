import 'package:flutter/material.dart';
import 'package:fscm_mobile/shared/icons/app_icons.dart';
import 'package:fscm_mobile/shared/theme/app_text.dart';
import 'package:fscm_mobile/shared/theme/app_tokens.dart';

/// Bell icon with unread badge; [count] comes from the caller so this
/// widget stays free of data-layer imports.
class NotificationBell extends StatelessWidget {
  const NotificationBell(
      {super.key, required this.count, required this.onPressed});

  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // A wide count needs room when the bell is the last header action.
    return Padding(
      padding: EdgeInsets.only(right: count > 9 ? AppSpacing.md : 0),
      child: IconButton(
        tooltip: 'Thông báo',
        onPressed: onPressed,
        icon: Stack(clipBehavior: Clip.none, children: [
          Icon(AppIcons.notifications,
              semanticLabel: count > 0 ? '$count thông báo chưa đọc' : null),
          // Upper-right quarter only; the count caps at 99+ so it cannot spread.
          if (count > 0)
            Positioned(
              left: 13,
              top: -6,
              child: ExcludeSemantics(
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.2,
                  child: Badge(
                    largeSize: 16,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    textStyle: AppText.navLabel
                        .copyWith(fontSize: 10, fontWeight: FontWeight.w700),
                    label: Text(count > 99 ? '99+' : '$count'),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
