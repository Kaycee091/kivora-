import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/announcement_card.dart';
import '../../../core/widgets/kivora_states.dart';

/// Manager: branch messages grouped by audience (everyone, members,
/// managers). Each channel shows its latest announcement; tapping it lists
/// the whole channel.
class BranchMessagesScreen extends StatelessWidget {
  const BranchMessagesScreen({super.key});

  static const _icons = {'all': Icons.groups_outlined, 'member': Icons.people_outline, 'manager': Icons.badge_outlined};

  void _openChannel(BuildContext context, String role, List<AnnouncementItem> items) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (ctx, scroll) => ListView(controller: scroll, padding: const EdgeInsets.all(16), children: [
          Text(audienceLabel(role), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          for (final a in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AnnouncementCard(
                item: a,
                onDelete: () async {
                  Navigator.of(ctx).pop();
                  await deleteAnnouncementWithConfirm(context, a);
                },
              ),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = BranchDataService();
    final branchId = KivoraService().currentBranchId;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Branch Messages',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/dashboard')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: KivoraColors.primary,
        foregroundColor: Colors.white,
        onPressed: () => context.push('/manager/announcements/new'),
        icon: const Icon(Icons.add),
        label: Text(tr('New Message')),
      ),
      body: branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch selected')
          : KivoraAsyncList<AnnouncementItem>(
              load: () => data.fetchAnnouncements(branchId),
              refreshOn: data,
              empty: const KivoraEmptyView(
                icon: Icons.forum_outlined,
                title: 'No messages yet',
                message: 'Tap "New Message" to send an announcement to your branch.',
              ),
              builder: (context, items, reload) => ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
                children: [
                  for (final role in kAnnouncementAudiences.keys)
                    Builder(builder: (context) {
                      final channel = items.where((a) => a.targetRole == role).toList();
                      final latest = channel.isEmpty ? null : channel.first;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: channel.isEmpty
                              ? () => context.push('/manager/announcements/new')
                              : () => _openChannel(context, role, channel),
                          child: KivoraCard(
                            child: Row(children: [
                              CircleAvatar(
                                backgroundColor: KivoraColors.primarySubtle,
                                child: Icon(_icons[role], color: KivoraColors.primary),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Row(children: [
                                    Expanded(
                                      child: Text(audienceLabel(role),
                                          style: const TextStyle(fontWeight: FontWeight.bold)),
                                    ),
                                    if (latest != null)
                                      Text(kRelative(latest.createdAt),
                                          style: TextStyle(fontSize: 11, color: KivoraColors.textMuted)),
                                  ]),
                                  const SizedBox(height: 4),
                                  Text(
                                    latest == null
                                        ? 'No messages yet'
                                        : '${latest.title} — ${channel.length} message${channel.length == 1 ? '' : 's'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary),
                                  ),
                                ]),
                              ),
                            ]),
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
    );
  }
}
