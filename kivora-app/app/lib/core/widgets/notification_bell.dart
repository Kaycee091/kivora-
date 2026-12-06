import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../l10n/strings.dart';
import '../services/notification_center.dart';
import '../theme/kivora_theme.dart';

/// The notification button with an unread badge (a count, "99+" above 99).
/// The badge stays until the notifications are read or marked read.
class NotificationBell extends StatelessWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: NotificationCenter(),
      builder: (context, _) {
        final n = NotificationCenter().unread;
        final label = n > 99 ? '99+' : '$n';
        return IconButton(
          key: const Key('notification-bell'),
          tooltip: n > 0 ? '${tr('Notifications')} ($label ${tr('unread')})' : tr('Notifications'),
          onPressed: () => context.push('/member/notifications'),
          icon: Badge(
            key: const Key('notification-badge'),
            isLabelVisible: n > 0,
            backgroundColor: KivoraColors.error,
            textColor: Colors.white,
            label: Text(label, key: const Key('notification-badge-count')),
            child: Icon(n > 0 ? Icons.notifications : Icons.notifications_none, color: KivoraColors.textPrimary),
          ),
        );
      },
    );
  }
}
