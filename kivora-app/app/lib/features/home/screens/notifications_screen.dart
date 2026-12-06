import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/routing/app_router.dart';
import '../../../core/services/permission_service.dart';
import '../../../core/services/push_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/announcement_card.dart';
import '../../../core/widgets/kivora_states.dart';

/// Notifications (M19): the signed-in user's notifications from the
/// `notifications` table, newest first, in one list. Tapping one marks it read
/// and opens what it is about.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _data = BranchDataService();

  /// Announcements show the emoji or category icon their author chose,
  /// matching the home screen card.
  static String? _emoji(NotificationItem n) {
    final e = n.payload['icon'];
    return n.category == 'announcement' && e is String && e.isNotEmpty ? e : null;
  }

  static Widget _leading(NotificationItem n) {
    final emoji = _emoji(n);
    if (emoji != null) return Text(emoji, style: const TextStyle(fontSize: 20));
    final cat = n.payload['category'];
    if (n.category == 'announcement' && cat is String) {
      final c = announcementCategory(cat);
      return Icon(c.icon, color: c.color(), size: 20);
    }
    return Icon(_icon(n.category), color: KivoraColors.primary, size: 20);
  }

  /// The server prefixes announcement titles with the emoji; it is shown as
  /// the icon instead, so drop it from the text.
  static String _title(NotificationItem n) {
    final emoji = _emoji(n);
    return emoji != null && n.title.startsWith('$emoji ') ? n.title.substring(emoji.length + 1) : n.title;
  }

  static IconData _icon(String c) => switch (c) {
        'attendance' => Icons.check_circle_outline,
        'request' => Icons.assignment_outlined,
        'announcement' => Icons.campaign_outlined,
        'chat' => Icons.forum_outlined,
        'message' => Icons.mail_outline,
        'role' => Icons.admin_panel_settings_outlined,
        _ => Icons.info_outline,
      };

  /// Where a notification leads, from its category and payload.
  String? _routeFor(NotificationItem n) {
    final p = n.payload;
    final manager = KivoraService().isManagerOrAdmin;
    if (n.category == 'announcement') return '/member/announcements';
    if (n.category == 'chat') return '/chat';
    if (n.category == 'message') {
      final sender = p['sender_id'];
      return sender is String ? '/messages/$sender' : '/messages';
    }
    if (n.category == 'role') return manager ? '/manager/dashboard' : '/member/home';
    if (n.category == 'attendance' && p['attendance_record_id'] is String) {
      return '/member/attendance/records/${p['attendance_record_id']}';
    }
    if (n.category == 'request') {
      return '/member/requests';
    }
    // Newer notifications name their page (schedule, timetable, branch, verification).
    final route = safeNotificationRoute(p['route']);
    return route == '/member/notifications' ? null : route;
  }

  Future<void> _open(NotificationItem n) async {
    if (!n.isRead) {
      try {
        await _data.markNotificationsRead([n.id]);
      } catch (e) {
        if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
      }
    }
    final route = _routeFor(n);
    if (route == null || !mounted) return;
    // A page the person can no longer open (a role was removed, or they left
    // the branch): say so instead of silently landing somewhere else.
    final k = KivoraService();
    final lostRole = route.startsWith('/manager') &&
        !k.isManagerOrAdmin &&
        !(k.membershipStatus == 'approved' && delegatedManagerPath(route, PermissionService().has));
    if (lostRole) {
      showKivoraSnack(context, tr('You no longer have access to that page.'), error: true);
      return;
    }
    context.push(route);
  }

  Future<void> _markAllRead() async {
    try {
      await _data.markAllNotificationsRead();
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Notifications'),
          onBack: () => context.canPop() ? context.pop() : context.go('/member/home'),
          actions: [
            IconButton(
              tooltip: 'Notification settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => context.push('/member/settings'),
            ),
          ]),
      body: KivoraAsyncList<NotificationItem>(
        load: _data.fetchNotifications,
        refreshOn: Listenable.merge([_data, _data.notificationsRevision]),
        empty: KivoraEmptyView(
          icon: Icons.notifications_none,
          title: tr('No notifications yet'),
          message: 'Attendance confirmations, request decisions, messages and branch news appear here.',
        ),
        builder: (context, items, reload) {
          final visible = [...items]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          final unread = items.where((n) => !n.isRead).length;
          return Column(children: [
            if (unread > 0)
              Container(
                color: KivoraColors.surface,
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                child: Row(children: [
                  Expanded(
                    child: Text('$unread unread',
                        style: TextStyle(fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
                  ),
                  TextButton(
                      key: const Key('mark-all-read'), onPressed: _markAllRead, child: Text(tr('Mark all as read'))),
                ]),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: reload,
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: visible.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final n = visible[i];
                    return Dismissible(
                      key: ValueKey(n.id),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        decoration: BoxDecoration(color: KivoraColors.error, borderRadius: BorderRadius.circular(16)),
                        child: const Icon(Icons.delete_outline, color: Colors.white),
                      ),
                      confirmDismiss: (_) async {
                        try {
                          await _data.deleteNotification(n.id);
                          return true;
                        } catch (e) {
                          if (context.mounted) {
                            showKivoraSnack(context, kErrorText(e), error: true);
                          }
                          return false;
                        }
                      },
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _open(n),
                        child: KivoraCard(
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            CircleAvatar(
                              backgroundColor: KivoraColors.primarySubtle,
                              child: _leading(n),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(_title(n),
                                    style: TextStyle(
                                        fontWeight: n.isRead ? FontWeight.w500 : FontWeight.bold,
                                        color: KivoraColors.textPrimary)),
                                if (n.body.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(n.body, style: TextStyle(fontSize: 13, color: KivoraColors.textSecondary)),
                                ],
                                const SizedBox(height: 4),
                                Text(kRelative(n.createdAt),
                                    style: TextStyle(fontSize: 11.5, color: KivoraColors.textMuted)),
                              ]),
                            ),
                            if (!n.isRead)
                              Container(
                                width: 9,
                                height: 9,
                                margin: const EdgeInsets.only(top: 6, left: 6),
                                decoration: BoxDecoration(color: KivoraColors.primary, shape: BoxShape.circle),
                              ),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}
