import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/permission_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/announcement_card.dart';
import '../../../core/widgets/kivora_states.dart';

/// Member: announcements from the member's branch addressed to everyone or
/// to members.
class AnnouncementsScreen extends StatelessWidget {
  const AnnouncementsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = BranchDataService();
    final branchId = KivoraService().currentBranchId;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Announcements',
          onBack: () => context.canPop() ? context.pop() : context.go('/member/home')),
      floatingActionButton: ListenableBuilder(
        listenable: PermissionService(),
        builder: (context, _) => PermissionService().has(Perm.createAnnouncement)
            ? FloatingActionButton.extended(
                key: const Key('announcement-new'),
                onPressed: () => context.push('/announcements/new'),
                icon: const Icon(Icons.campaign_outlined),
                label: Text(tr('New')),
              )
            : const SizedBox.shrink(),
      ),
      body: branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch yet')
          : KivoraAsyncList<AnnouncementItem>(
              load: () async => (await data.fetchAnnouncements(branchId))
                  .where((a) => a.targetRole == 'all' || a.targetRole == 'member')
                  .toList(),
              refreshOn: data,
              empty: const KivoraEmptyView(
                icon: Icons.campaign_outlined,
                title: 'No announcements',
                message: 'News from your branch will appear here.',
              ),
              builder: (context, items, _) => ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) => AnnouncementCard(item: items[i]),
              ),
            ),
    );
  }
}
