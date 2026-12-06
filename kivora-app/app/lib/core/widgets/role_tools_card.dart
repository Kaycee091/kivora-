import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../l10n/strings.dart';
import '../services/auth_service.dart';
import '../services/kivora_service.dart';
import '../services/permission_service.dart';
import '../services/role_members_service.dart';
import '../theme/kivora_theme.dart';
import 'role_badges.dart';

/// A page a role permission opens.
class RoleTool {
  const RoleTool(this.key, this.title, this.subtitle, this.icon, this.route);
  final String key;
  final String title;
  final String subtitle;
  final IconData icon;
  final String route;
}

/// The pages a member may open because of the permissions their roles give,
/// in a fixed order. Each one is also allowed by the router
/// (delegatedManagerPath) and checked again by the database.
List<RoleTool> roleToolsFor(Set<String> granted) => [
      if (granted.contains(Perm.viewMemberIds) || granted.contains(Perm.removeMembers))
        RoleTool('members', 'Members', granted.contains(Perm.removeMembers) ? 'View and remove members' : 'View members',
            Icons.people_outline, '/manager/members'),
      if (granted.contains(Perm.viewMemberIds))
        const RoleTool('id-verify', 'Verify Digital ID', 'Check a member’s ID', Icons.qr_code_scanner,
            '/manager/id-verify'),
      if (granted.contains(Perm.createSession)) ...[
        const RoleTool('sessions', 'Verification sessions', 'Create and manage sessions', Icons.event_available_outlined,
            '/manager/verification-sessions'),
        const RoleTool('timetable', 'Timetable', 'Edit the branch timetable', Icons.calendar_view_week_outlined,
            '/member/timetable'),
      ],
      if (granted.contains(Perm.createAnnouncement))
        const RoleTool('announce', 'New announcement', 'Post to the whole branch', Icons.campaign_outlined,
            '/manager/announcements/new'),
      if (granted.contains(Perm.manageRoles))
        const RoleTool('roles', 'Roles', 'Give roles to members or take them away', Icons.admin_panel_settings_outlined,
            '/manager/settings/roles'),
      if (granted.contains(Perm.chatModerate) || granted.contains(Perm.chatSendWhenLocked))
        RoleTool(
            'chat',
            'Branch chat',
            granted.contains(Perm.chatModerate) ? 'Pin, tag and remove messages' : 'Send while the chat is locked',
            Icons.forum_outlined,
            '/chat'),
    ];

/// "Your role" on the member home: the member's role names and the pages
/// those roles open. Appears and disappears as roles are given or removed,
/// without signing out.
class RoleToolsCard extends StatefulWidget {
  const RoleToolsCard({super.key});

  @override
  State<RoleToolsCard> createState() => _RoleToolsCardState();
}

class _RoleToolsCardState extends State<RoleToolsCard> {
  @override
  void initState() {
    super.initState();
    final b = KivoraService().currentBranchId;
    if (b != null) RoleMembersService().ensureBranchRoles(b);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([PermissionService(), RoleMembersService()]),
      builder: (context, _) {
        if (KivoraService().isManagerOrAdmin) return const SizedBox.shrink();
        final tools = roleToolsFor(PermissionService().granted);
        final me = AuthService().currentUserId ?? KivoraService().currentUserId;
        final roles = RoleMembersService().rolesOf(me);
        if (tools.isEmpty && roles.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Container(
            key: const Key('role-tools'),
            decoration: BoxDecoration(
              color: KivoraColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: KivoraColors.border),
            ),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.verified_user_outlined, color: KivoraColors.primary, size: 20),
                const SizedBox(width: 8),
                Text(tr('Your role'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(width: 8),
                Flexible(child: RoleBadges(userId: me, max: 3)),
              ]),
              if (tools.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(tr('This role does not open any extra pages.'),
                      style: TextStyle(color: KivoraColors.textSecondary)),
                )
              else
                for (final t in tools)
                  ListTile(
                    key: Key('role-tool-${t.key}'),
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(t.icon, color: KivoraColors.primary),
                    title: Text(tr(t.title)),
                    subtitle: Text(tr(t.subtitle)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(t.route),
                  ),
            ]),
          ),
        );
      },
    );
  }
}
