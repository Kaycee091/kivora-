import 'package:flutter/material.dart';
import '../services/branch_data_service.dart';
import '../theme/kivora_theme.dart';
import 'kivora_states.dart';

const kAnnouncementAudiences = {'all': 'Everyone', 'member': 'Members', 'manager': 'Managers'};

String audienceLabel(String role) => kAnnouncementAudiences[role] ?? role;

/// Category label, default icon and accent colour.
class AnnouncementCategory {
  final String key;
  final String label;
  final IconData icon;
  final Color Function() color;
  const AnnouncementCategory(this.key, this.label, this.icon, this.color);
}

final kAnnouncementCategories = <AnnouncementCategory>[
  AnnouncementCategory('general', 'General', Icons.campaign_outlined, () => KivoraColors.primary),
  AnnouncementCategory('event', 'Event', Icons.event_outlined, () => const Color(0xFF6366F1)),
  AnnouncementCategory('urgent', 'Urgent', Icons.priority_high, () => KivoraColors.error),
  AnnouncementCategory('academic', 'Academic', Icons.school_outlined, () => const Color(0xFF0EA5E9)),
  AnnouncementCategory('reminder', 'Reminder', Icons.alarm, () => KivoraColors.warning),
  AnnouncementCategory('celebration', 'Celebration', Icons.celebration_outlined, () => KivoraColors.success),
];

AnnouncementCategory announcementCategory(String key) =>
    kAnnouncementCategories.firstWhere((c) => c.key == key, orElse: () => kAnnouncementCategories.first);

/// Emoji the author can pick as the announcement's icon.
const kAnnouncementEmoji = ['📢', '📅', '⚠️', '📚', '⏰', '🎉', '🏆', '✅', '📝', '💡'];

/// The announcement's emoji, or its category icon.
class AnnouncementIcon extends StatelessWidget {
  final AnnouncementItem item;
  final double radius;
  const AnnouncementIcon({super.key, required this.item, this.radius = 18});

  @override
  Widget build(BuildContext context) {
    final cat = announcementCategory(item.category);
    final color = cat.color();
    return CircleAvatar(
      radius: radius,
      backgroundColor: color.withValues(alpha: KivoraColors.isDark ? 0.25 : 0.12),
      child: item.icon != null
          ? Text(item.icon!, style: TextStyle(fontSize: radius))
          : Icon(cat.icon, color: color, size: radius),
    );
  }
}

/// One announcement: icon, title, category, author, audience, time and message.
class AnnouncementCard extends StatelessWidget {
  final AnnouncementItem item;
  final VoidCallback? onDelete;
  const AnnouncementCard({super.key, required this.item, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final cat = announcementCategory(item.category);
    return KivoraCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          AnnouncementIcon(item: item),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(item.title, style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
              Text('${item.authorName} · ${audienceLabel(item.targetRole)} · ${kRelative(item.createdAt)}',
                  style: TextStyle(fontSize: 12, color: KivoraColors.textSecondary)),
            ]),
          ),
          if (onDelete != null)
            IconButton(
              tooltip: 'Delete',
              icon: Icon(Icons.delete_outline, color: KivoraColors.textMuted),
              onPressed: onDelete,
            ),
        ]),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: cat.color().withValues(alpha: KivoraColors.isDark ? 0.25 : 0.10),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(cat.label,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: KivoraColors.isDark ? Color.lerp(cat.color(), Colors.white, 0.4) : cat.color())),
        ),
        const SizedBox(height: 8),
        Text(item.content, style: TextStyle(fontSize: 14, height: 1.4, color: KivoraColors.textPrimary)),
      ]),
    );
  }
}

/// Confirms and deletes an announcement, reporting the outcome.
Future<void> deleteAnnouncementWithConfirm(BuildContext context, AnnouncementItem a) async {
  final ok = await confirmKivora(context,
      title: 'Delete announcement?',
      message: 'Members will no longer see "${a.title}". Notifications already sent are not recalled.',
      confirmLabel: 'Delete',
      destructive: true);
  if (!ok) return;
  try {
    await BranchDataService().deleteAnnouncement(a.branchId, a.id);
    if (context.mounted) showKivoraSnack(context, 'Announcement deleted.');
  } catch (e) {
    if (context.mounted) showKivoraSnack(context, kErrorText(e), error: true);
  }
}
