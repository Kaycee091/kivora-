import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/directory_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/permission_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';
import '../../../core/widgets/role_badges.dart';

/// Branch directory for everyone. Members see names, emails, photos and
/// classes; member IDs and documents are never shown here. Searching by
/// member ID only works for people allowed to view IDs (checked by the server).
class MemberDirectoryScreen extends StatefulWidget {
  const MemberDirectoryScreen({super.key});
  @override
  State<MemberDirectoryScreen> createState() => _MemberDirectoryScreenState();
}

class _MemberDirectoryScreenState extends State<MemberDirectoryScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  Future<List<DirectoryMember>>? _future;

  String? get _branchId => KivoraService().currentBranchId;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _run() {
    final id = _branchId;
    if (id == null) return;
    setState(() => _future = DirectoryService().search(id, query: _search.text));
  }

  void _changed(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _run);
  }

  @override
  Widget build(BuildContext context) {
    final canSeeIds = PermissionService().has(Perm.viewMemberIds);
    final me = AuthService().currentUserId;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Members'),
          onBack: () => context.canPop() ? context.pop() : context.go('/member/home')),
      body: _branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch yet')
          : Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: TextField(
                  key: const Key('directory-search'),
                  controller: _search,
                  onChanged: _changed,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: canSeeIds ? 'Search by name, email or member ID' : 'Search by name or email',
                  ),
                ),
              ),
              Expanded(
                child: FutureBuilder<List<DirectoryMember>>(
                  future: _future,
                  builder: (context, snap) {
                    if (snap.hasError) return KivoraErrorView(message: kErrorText(snap.error!), onRetry: _run);
                    if (!snap.hasData) return const KivoraLoadingView();
                    final people = snap.data!;
                    if (people.isEmpty) {
                      return KivoraEmptyView(
                        icon: Icons.person_search_outlined,
                        title: _search.text.trim().isEmpty ? 'No members yet' : 'No one matches your search',
                      );
                    }
                    return RefreshIndicator(
                      onRefresh: () async => _run(),
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: people.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final p = people[i];
                          final subtitle = [
                            if (p.email.isNotEmpty) p.email,
                            if (p.className.isNotEmpty) p.className,
                            // Only the server decides whether an ID is returned.
                            if (canSeeIds && p.memberId != null) 'ID ${p.memberId}',
                          ].join(' · ');
                          return ListTile(
                            key: Key('directory-member-${p.userId}'),
                            onTap: () => _showProfile(context, p, canSeeIds),
                            leading: KivoraAvatar(name: p.displayName, imageUrl: p.avatarUrl, radius: 20),
                            title: Row(children: [
                              Flexible(
                                child: Text(p.displayName,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontWeight: FontWeight.w600, color: KivoraColors.textPrimary)),
                              ),
                              if (p.isAdmin) ...[
                                const SizedBox(width: 6),
                                const KivoraStatusPill(status: 'active', label: 'Admin'),
                              ],
                              const SizedBox(width: 6),
                              Flexible(child: RoleBadges(userId: p.userId, max: 1)),
                            ]),
                            subtitle:
                                subtitle.isEmpty ? null : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
                            trailing: p.userId == me
                                ? null
                                : (p.isAdmin || KivoraService().isManagerOrAdmin)
                                    ? IconButton(
                                        tooltip: 'Send a message',
                                        icon: Icon(Icons.mail_outline, color: KivoraColors.primary),
                                        onPressed: () => context
                                            .push('/messages/${p.userId}?name=${Uri.encodeComponent(p.displayName)}'),
                                      )
                                    : null,
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ]),
    );
  }
}

/// Read-only public profile of a branch member. Only what the directory RPC
/// returned is shown (member IDs only for people allowed to see them).
void _showProfile(BuildContext context, DirectoryMember p, bool canSeeIds) {
  final me = AuthService().currentUserId;
  final isAdminViewer = KivoraService().isManagerOrAdmin;
  final canOpenRecord =
      isAdminViewer || PermissionService().has(Perm.removeMembers) || PermissionService().has(Perm.viewMemberIds);
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          KivoraAvatar(name: p.displayName, imageUrl: p.avatarUrl, radius: 40),
          const SizedBox(height: 12),
          Text(p.displayName,
              key: const Key('directory-profile-name'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
          const SizedBox(height: 4),
          Text(p.isAdmin ? tr('Branch admin') : tr('Member'), style: TextStyle(color: KivoraColors.textSecondary)),
          const SizedBox(height: 6),
          RoleBadges(userId: p.userId, max: 5),
          const SizedBox(height: 16),
          if (p.email.isNotEmpty)
            ListTile(dense: true, leading: const Icon(Icons.email_outlined), title: Text(p.email)),
          if (p.className.isNotEmpty)
            ListTile(dense: true, leading: const Icon(Icons.class_outlined), title: Text(p.className)),
          if (p.joinedAt != null)
            ListTile(
                dense: true,
                leading: const Icon(Icons.event_outlined),
                title: Text('${tr('Joined')} ${p.joinedAt!.day}/${p.joinedAt!.month}/${p.joinedAt!.year}')),
          if (canSeeIds && p.memberId != null)
            ListTile(
                dense: true,
                leading: const Icon(Icons.badge_outlined),
                title: Text('${tr('Member ID')} ${p.memberId}')),
          const SizedBox(height: 8),
          if (p.userId != me && (p.isAdmin || isAdminViewer))
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.mail_outline),
                label: Text(tr('Send a message')),
                onPressed: () {
                  Navigator.pop(sheet);
                  context.push('/messages/${p.userId}?name=${Uri.encodeComponent(p.displayName)}');
                },
              ),
            ),
          if (canOpenRecord && p.userId != me)
            SizedBox(
              width: double.infinity,
              child: TextButton(
                key: const Key('directory-open-record'),
                onPressed: () {
                  Navigator.pop(sheet);
                  context.push('/manager/members/${p.userId}');
                },
                child: Text(tr('Open member record')),
              ),
            ),
        ]),
      ),
    ),
  );
}
