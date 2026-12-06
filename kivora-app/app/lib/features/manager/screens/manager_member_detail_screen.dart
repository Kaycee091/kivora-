import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/directory_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/permission_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';
import '../../../core/widgets/role_badges.dart';

/// Admin view of one member: Activities, Attendance, Member ID and Documents.
/// Admins can remove a member from the branch (their records are kept).
class ManagerMemberDetailScreen extends StatefulWidget {
  /// The member's user id.
  final String memberId;
  const ManagerMemberDetailScreen({super.key, required this.memberId});

  @override
  State<ManagerMemberDetailScreen> createState() => _ManagerMemberDetailScreenState();
}

class _ManagerMemberDetailScreenState extends State<ManagerMemberDetailScreen> {
  final _data = BranchDataService();
  BranchMemberItem? _member;
  DirectoryMember? _directory;
  String? _error;
  bool _loaded = false;
  bool _busy = false;

  /// Each tab's data is fetched once per load, not on every rebuild.
  final Map<String, Future<Object?>> _memo = {};
  Future<T> _once<T>(String key, Future<T> Function() fetch) => (_memo[key] ??= fetch()).then((v) => v as T);

  String? get _branchId => KivoraService().currentBranchId;
  bool get _isSelf => widget.memberId == (AuthService().currentUserId ?? KivoraService().currentUserId);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _memo.clear();
    final b = _branchId;
    if (b == null) return setState(() => _loaded = true);
    try {
      final roster = await _data.fetchBranchRoster(b);
      final member = roster.where((m) => m.person.id == widget.memberId).firstOrNull;
      DirectoryMember? dir;
      if (member != null && member.person.email.isNotEmpty) {
        try {
          // The server includes the member ID only for people allowed to see it.
          final hits = await DirectoryService().search(b, query: member.person.email);
          dir = hits.where((d) => d.userId == widget.memberId).firstOrNull;
        } catch (_) {/* directory unavailable before migration 00017 */}
      }
      if (!mounted) return;
      setState(() {
        _member = member;
        _directory = dir;
        _error = null;
        _loaded = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = kErrorText(e);
          _loaded = true;
        });
      }
    }
  }

  Future<void> _remove() async {
    final m = _member!;
    final reason = await askKivoraReason(context,
        title: 'Remove ${m.person.name}?',
        message: '${m.person.name} will lose access to this branch, its chat and announcements. '
            'Their attendance history is kept. You can add them again later with an invite.',
        confirmLabel: 'Remove',
        required: false);
    if (reason == null) return;
    setState(() => _busy = true);
    try {
      await DirectoryService().removeMember(_branchId!, m.person.id, reason: reason.isEmpty ? null : reason);
      if (!mounted) return;
      showKivoraSnack(context, '${m.person.name} was removed from the branch.');
      context.canPop() ? context.pop() : context.go('/manager/members');
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reactivate() async {
    final m = _member!;
    final ok = await confirmKivora(context,
        title: 'Add back to the branch?',
        message: '${m.person.name} will be able to check in and use the branch again.',
        confirmLabel: 'Add back');
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await _data.setMemberActive(branchId: _branchId!, assignmentId: m.assignmentId, active: true);
      if (mounted) showKivoraSnack(context, '${m.person.name} is active again.');
      await _load();
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Member Profile',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/members')),
      body: !_loaded
          ? const KivoraLoadingView()
          : _error != null
              ? KivoraErrorView(message: _error!, onRetry: _load)
              : _member == null
                  ? const KivoraEmptyView(
                      icon: Icons.person_off_outlined,
                      title: 'Member not found',
                      message: 'This person is not assigned to your current branch.',
                    )
                  : _content(_member!),
    );
  }

  Widget _content(BranchMemberItem m) {
    final branchId = _branchId!;
    final canRemove = PermissionService().has(Perm.removeMembers) && !_isSelf && m.role != 'manager';
    return DefaultTabController(
      length: 4,
      child: Column(children: [
        Container(
          color: KivoraColors.surface,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(children: [
            Row(children: [
              KivoraAvatar(name: m.person.name, imageUrl: _directory?.avatarUrl, radius: 30),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(m.person.name,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
                  Text(
                      '${m.role == 'manager' ? 'Manager' : 'Member'} • ${KivoraService().currentBranch?.name ?? 'Branch'}'
                      '${(_directory?.className ?? '').isNotEmpty ? ' • ${_directory!.className}' : ''}',
                      style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                  const SizedBox(height: 4),
                  RoleBadges(userId: m.person.id, max: 5),
                  const SizedBox(height: 4),
                  KivoraStatusPill(
                      status: m.isActive ? 'active' : 'inactive', label: m.isActive ? 'Active' : 'Removed'),
                ]),
              ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => context.push('/messages/${m.person.id}?name=${Uri.encodeComponent(m.person.name)}'),
                  icon: const Icon(Icons.mail_outline, size: 18),
                  label: Text(tr('Message')),
                ),
              ),
              if (canRemove && m.isActive) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('member-remove'),
                    style: OutlinedButton.styleFrom(foregroundColor: KivoraColors.error),
                    onPressed: _busy ? null : _remove,
                    icon: const Icon(Icons.person_remove_outlined, size: 18),
                    label: Text(tr('Remove')),
                  ),
                ),
              ],
              if (!m.isActive && !_isSelf) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: KivoraColors.success),
                    onPressed: _busy ? null : _reactivate,
                    icon: const Icon(Icons.person_add_alt, size: 18),
                    label: Text(tr('Add back')),
                  ),
                ),
              ],
            ]),
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: KivoraColors.primary,
              indicatorColor: KivoraColors.primary,
              unselectedLabelColor: KivoraColors.textSecondary,
              tabs: const [
                Tab(text: 'Activities'),
                Tab(text: 'Attendance'),
                Tab(text: 'Member ID'),
                Tab(text: 'Documents')
              ],
            ),
          ]),
        ),
        Expanded(
          child: TabBarView(children: [
            _activities(branchId, m),
            _attendance(branchId, m),
            _memberId(m),
            _documents(branchId, m),
          ]),
        ),
      ]),
    );
  }

  /// Recent things the member did: check-ins/outs and correction requests.
  Widget _activities(String branchId, BranchMemberItem m) => FutureBuilder<List<(DateTime, IconData, String)>>(
        future: _once('activities', () async {
          final events = <(DateTime, IconData, String)>[];
          final records = (await KivoraService().fetchAttendance(branchId: branchId, limit: 500))
              .where((r) => r.memberId == m.person.id);
          for (final r in records) {
            events.add((r.signInTime, Icons.login, 'Checked in · ${r.verificationMethod}'));
            if (r.signOutTime != null) events.add((r.signOutTime!, Icons.logout, 'Checked out'));
          }
          try {
            final corrections = (await _data.fetchBranchCorrections(branchId)).where((c) => c.member.id == m.person.id);
            for (final c in corrections) {
              events.add((c.createdAt, Icons.edit_calendar_outlined, 'Asked for a correction · ${c.status}'));
            }
          } catch (_) {}
          events.add((m.joinedAt, Icons.how_to_reg_outlined, 'Joined the branch'));
          events.sort((a, b) => b.$1.compareTo(a.$1));
          return events.take(100).toList();
        }),
        builder: (context, snap) {
          if (snap.hasError) return KivoraErrorView(message: kErrorText(snap.error!));
          if (!snap.hasData) return const KivoraLoadingView();
          final events = snap.data!;
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: events.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) => ListTile(
              leading: Icon(events[i].$2, color: KivoraColors.primary),
              title: Text(events[i].$3),
              subtitle: Text(kFormatDateTime(events[i].$1.toLocal())),
            ),
          );
        },
      );

  Widget _attendance(String branchId, BranchMemberItem m) => KivoraAsyncList<AttendanceRecordModel>(
        load: () async => (await KivoraService().fetchAttendance(branchId: branchId, limit: 500))
            .where((r) => r.memberId == m.person.id)
            .toList(),
        empty: const KivoraEmptyView(icon: Icons.event_busy_outlined, title: 'No attendance records yet.'),
        builder: (context, items, _) => ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            final r = items[i];
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => context.push('/member/attendance/records/${r.id}'),
              child: KivoraCard(
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(kFormatDate(r.signInTime.toLocal()), style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                          '${r.verificationMethod} · In ${kFormatTime(r.signInTime.toLocal())}'
                          '${r.signOutTime != null ? ' · Out ${kFormatTime(r.signOutTime!.toLocal())}' : ''}',
                          style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                    ]),
                  ),
                  KivoraStatusPill(status: r.status),
                ]),
              ),
            );
          },
        ),
      );

  Widget _memberId(BranchMemberItem m) {
    final allowed = PermissionService().has(Perm.viewMemberIds);
    final id = _directory?.memberId;
    return ListView(padding: const EdgeInsets.all(20), children: [
      KivoraCard(
        child: Column(children: [
          Icon(Icons.badge_outlined, size: 40, color: KivoraColors.primary),
          const SizedBox(height: 10),
          if (!allowed)
            Text(tr('Your role cannot view member IDs.'), style: TextStyle(color: KivoraColors.textSecondary))
          else if (id == null)
            Text(
                tr('No member ID is available yet. It is assigned automatically once the latest database update is applied.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: KivoraColors.textSecondary))
          else ...[
            SelectableText(id,
                style: TextStyle(
                    fontSize: 30, fontWeight: FontWeight.bold, letterSpacing: 4, color: KivoraColors.textPrimary)),
            const SizedBox(height: 6),
            Text(tr('Members can sign in with this ID. It is shown on their digital ID card.'),
                textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
          ],
        ]),
      ),
    ]);
  }

  Widget _documents(String branchId, BranchMemberItem m) => FutureBuilder(
        future: _once('documents', () => _data.fetchMemberSubmission(branchId, m.person.id)),
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const KivoraLoadingView();
          if (snap.hasError) return KivoraErrorView(message: kErrorText(snap.error!));
          final sub = snap.data;
          return ListView(padding: const EdgeInsets.all(20), children: [
            KivoraCard(
              child: Column(children: [
                KivoraInfoRow(
                    icon: Icons.email_outlined, label: 'Email', value: m.person.email.isEmpty ? '—' : m.person.email),
                KivoraInfoRow(icon: Icons.phone_outlined, label: 'Phone', value: m.phone ?? '—'),
                KivoraInfoRow(icon: Icons.tag, label: 'ID number', value: m.identifierCode ?? '—'),
                KivoraInfoRow(icon: Icons.event_outlined, label: 'Joined', value: kFormatDate(m.joinedAt)),
              ]),
            ),
            const SizedBox(height: 16),
            Text(tr('Identification details'),
                style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            const SizedBox(height: 8),
            if (sub == null)
              KivoraCard(
                child: Text(tr('No membership form on record (for example, the branch creator).'),
                    style: TextStyle(color: KivoraColors.textSecondary)),
              )
            else
              KivoraCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (sub.photoUrl != null)
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(sub.photoUrl!,
                            height: 140,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined, size: 48)),
                      ),
                    ),
                  for (final e in sub.fields.entries)
                    if (e.value != null &&
                        '${e.value}'.isNotEmpty &&
                        !{m.person.email, m.phone, m.identifierCode}.contains('${e.value}'))
                      KivoraInfoRow(icon: Icons.notes_outlined, label: e.key, value: '${e.value}'),
                  KivoraInfoRow(icon: Icons.schedule, label: 'Submitted', value: kFormatDate(sub.submittedAt)),
                ]),
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => context.push('/manager/members/${m.person.id}/documents'),
              icon: const Icon(Icons.folder_open_outlined, size: 18),
              label: Text(tr('Open documents')),
            ),
          ]);
        },
      );
}
