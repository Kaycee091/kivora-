import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/verification_session_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Admins (and roles allowed to create sessions) schedule verifications,
/// choose who takes part and follow the results. Members verify through the
/// normal check-in during the session.
class VerificationSessionsScreen extends StatefulWidget {
  const VerificationSessionsScreen({super.key});
  @override
  State<VerificationSessionsScreen> createState() => _VerificationSessionsScreenState();
}

class _VerificationSessionsScreenState extends State<VerificationSessionsScreen> {
  Future<List<VerificationSession>>? _future;
  String? get _branchId => KivoraService().currentBranchId;

  @override
  void initState() {
    super.initState();
    _load();
    // Live: check-ins and changes by other admins arrive through the branch feed.
    BranchDataService().addListener(_onChange);
  }

  @override
  void dispose() {
    BranchDataService().removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(_load);
  }

  void _load() {
    final b = _branchId;
    _future = b == null ? null : VerificationSessionService().overview(b);
  }

  Future<void> _edit([VerificationSession? s]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => VerificationSessionEditor(existing: s)),
    );
    if (saved == true && mounted) setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Verification sessions'),
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/dashboard')),
      floatingActionButton: _branchId == null
          ? null
          : FloatingActionButton.extended(
              key: const Key('verification-new'),
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: Text(tr('Schedule')),
            ),
      body: _branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch selected')
          : FutureBuilder<List<VerificationSession>>(
              future: _future,
              builder: (context, snap) {
                if (snap.hasError) {
                  return KivoraErrorView(message: kErrorText(snap.error!), onRetry: () => setState(_load));
                }
                if (!snap.hasData) return const KivoraLoadingView();
                final list = snap.data!;
                if (list.isEmpty) {
                  return const KivoraEmptyView(
                    icon: Icons.event_available_outlined,
                    title: 'No verifications scheduled',
                    message: 'Tap Schedule to choose a date, a time and the members who should verify.',
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => setState(_load),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => _SessionCard(
                      session: list[i],
                      onOpen: () async {
                        await Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => VerificationSessionDetail(session: list[i], onEdit: _edit)));
                        if (mounted) setState(_load);
                      },
                    ),
                  ),
                );
              },
            ),
    );
  }
}

String _statusLabel(String s) => switch (s) {
      'open' => 'Open now',
      'closed' => 'Finished',
      'cancelled' => 'Cancelled',
      _ => 'Scheduled',
    };

String _pill(String s) => switch (s) {
      'open' => 'in_progress',
      'closed' => 'completed',
      'cancelled' => 'cancelled',
      _ => 'scheduled',
    };

class _SessionCard extends StatelessWidget {
  final VerificationSession session;
  final VoidCallback onOpen;
  const _SessionCard({required this.session, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final s = session;
    return KivoraCard(
      onTap: onOpen,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(s.title,
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: KivoraColors.textPrimary)),
          ),
          KivoraStatusPill(status: _pill(s.status), label: tr(_statusLabel(s.status))),
        ]),
        const SizedBox(height: 6),
        Text('${kFormatDateTime(s.startsAt)} – ${kFormatTime(s.endsAt)}',
            style: TextStyle(color: KivoraColors.textSecondary, fontSize: 13)),
        const SizedBox(height: 6),
        Text(
          '${s.includesAllMembers ? tr('All members') : '${s.participants} ${tr('members')}'} · '
          '${s.verified} ${tr('verified')}${s.needsReview > 0 ? ' · ${s.needsReview} ${tr('need review')}' : ''}',
          style: TextStyle(color: KivoraColors.textMuted, fontSize: 12.5),
        ),
      ]),
    );
  }
}

/// Participants and results of one verification, with edit and cancel.
class VerificationSessionDetail extends StatefulWidget {
  final VerificationSession session;
  final Future<void> Function(VerificationSession) onEdit;
  const VerificationSessionDetail({super.key, required this.session, required this.onEdit});
  @override
  State<VerificationSessionDetail> createState() => _VerificationSessionDetailState();
}

class _VerificationSessionDetailState extends State<VerificationSessionDetail> {
  late Future<List<VerificationParticipant>> _people;

  @override
  void initState() {
    super.initState();
    _people = VerificationSessionService().participants(widget.session.id);
    BranchDataService().addListener(_onChange);
  }

  @override
  void dispose() {
    BranchDataService().removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() => _people = VerificationSessionService().participants(widget.session.id));
  }

  Future<void> _cancel() async {
    final reason = await askKivoraReason(context,
        title: tr('Cancel this verification?'),
        message: tr('Everyone chosen will be told it is cancelled.'),
        confirmLabel: tr('Cancel verification'));
    if (reason == null || !mounted) return;
    try {
      await VerificationSessionService().cancel(widget.session.id, reason: reason);
      if (!mounted) return;
      showKivoraSnack(context, tr('Verification cancelled.'));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final editable = s.status == 'scheduled' || s.status == 'open';
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, s.title, actions: [
        if (editable)
          IconButton(
            tooltip: tr('Edit'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              Navigator.of(context).pop();
              await widget.onEdit(s);
            },
          ),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        KivoraCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            KivoraStatusPill(status: _pill(s.status), label: tr(_statusLabel(s.status))),
            const SizedBox(height: 10),
            KivoraInfoRow(icon: Icons.schedule, label: 'Starts', value: kFormatDateTime(s.startsAt)),
            KivoraInfoRow(icon: Icons.timer_off_outlined, label: 'Ends', value: kFormatDateTime(s.endsAt)),
            if ((s.notes ?? '').isNotEmpty) KivoraInfoRow(icon: Icons.notes, label: 'Notes', value: s.notes!),
            if ((s.cancelReason ?? '').isNotEmpty)
              KivoraInfoRow(icon: Icons.info_outline, label: 'Reason', value: s.cancelReason!),
            const SizedBox(height: 6),
            Text(tr('Members verify with the normal check-in while the session is open.'),
                style: TextStyle(fontSize: 12.5, color: KivoraColors.textMuted)),
          ]),
        ),
        const SizedBox(height: 16),
        Text(tr('Participants'), style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
        const SizedBox(height: 8),
        FutureBuilder<List<VerificationParticipant>>(
          future: _people,
          builder: (context, snap) {
            if (snap.hasError) return Text(kErrorText(snap.error!), style: TextStyle(color: KivoraColors.error));
            if (!snap.hasData) return const Padding(padding: EdgeInsets.all(24), child: KivoraLoadingView());
            final people = snap.data!;
            if (people.isEmpty) return Text(tr('No participants.'));
            return Column(children: [
              for (final p in people)
                ListTile(
                  key: Key('participant-${p.userId}'),
                  contentPadding: EdgeInsets.zero,
                  leading: KivoraAvatar(name: p.name, imageUrl: p.avatarUrl, radius: 20),
                  title: Text(p.name, style: TextStyle(color: KivoraColors.textPrimary)),
                  subtitle: Text([
                    if ((p.className ?? '').isNotEmpty) p.className!,
                    if (p.memberId != null) 'ID ${p.memberId}',
                    if (p.checkedInAt != null) kFormatTime(p.checkedInAt!),
                  ].join(' · ')),
                  trailing: KivoraStatusPill(
                    status: p.verificationStatus ?? 'pending',
                    label: tr(p.resultLabel),
                  ),
                ),
            ]);
          },
        ),
        if (editable) ...[
          const SizedBox(height: 20),
          OutlinedButton.icon(
            key: const Key('verification-cancel'),
            style: OutlinedButton.styleFrom(foregroundColor: KivoraColors.error),
            onPressed: _cancel,
            icon: const Icon(Icons.event_busy_outlined),
            label: Text(tr('Cancel verification')),
          ),
        ],
      ]),
    );
  }
}

/// Create or edit a verification: title, date, start and end time, notes and
/// the members taking part (all members or a selection).
class VerificationSessionEditor extends StatefulWidget {
  final VerificationSession? existing;
  const VerificationSessionEditor({super.key, this.existing});
  @override
  State<VerificationSessionEditor> createState() => _VerificationSessionEditorState();
}

class _VerificationSessionEditorState extends State<VerificationSessionEditor> {
  final _title = TextEditingController();
  final _notes = TextEditingController();
  late DateTime _day;
  late TimeOfDay _start;
  late TimeOfDay _end;
  bool _all = true;
  final Set<String> _chosen = {};
  late Future<List<BranchMemberItem>> _members;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final now = DateTime.now().add(const Duration(hours: 1));
    final start = e?.startsAt ?? DateTime(now.year, now.month, now.day, now.hour);
    final end = e?.endsAt ?? start.add(const Duration(hours: 1));
    _title.text = e?.title ?? '';
    _notes.text = e?.notes ?? '';
    _day = DateUtils.dateOnly(start);
    _start = TimeOfDay.fromDateTime(start);
    _end = TimeOfDay.fromDateTime(end);
    _all = e?.includesAllMembers ?? true;
    final b = KivoraService().currentBranchId!;
    _members = BranchDataService().fetchBranchRoster(b, includeInactive: false);
    if (e != null && !e.includesAllMembers) {
      VerificationSessionService().participants(e.id).then((ps) {
        if (mounted) setState(() => _chosen.addAll(ps.map((p) => p.userId)));
      }, onError: (_) {});
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  DateTime _at(TimeOfDay t) => DateTime(_day.year, _day.month, _day.day, t.hour, t.minute);

  Future<void> _save() async {
    final starts = _at(_start);
    var ends = _at(_end);
    if (!ends.isAfter(starts)) ends = ends.add(const Duration(days: 1)); // ends after midnight
    final members = _all ? null : _chosen.toList();
    final error =
        VerificationSessionService.validate(title: _title.text, startsAt: starts, endsAt: ends, memberIds: members);
    if (error != null) {
      showKivoraSnack(context, tr(error), error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await VerificationSessionService().save(
        branchId: KivoraService().currentBranchId!,
        title: _title.text,
        startsAt: starts,
        endsAt: ends,
        memberIds: members,
        notes: _notes.text,
        sessionId: widget.existing?.id,
      );
      if (!mounted) return;
      showKivoraSnack(context, tr('Verification saved. The members have been notified.'));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, widget.existing == null ? tr('Schedule a verification') : tr('Edit verification')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          key: const Key('verification-title'),
          controller: _title,
          maxLength: 120,
          decoration: InputDecoration(labelText: tr('Title'), hintText: tr('e.g. Termly ID check')),
        ),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: Text(tr('Date')),
          subtitle: Text(kFormatDate(_day)),
          onTap: () async {
            final d = await showDatePicker(
              context: context,
              initialDate: _day,
              firstDate: DateUtils.dateOnly(DateTime.now()),
              lastDate: DateTime.now().add(const Duration(days: 365)),
            );
            if (d != null) setState(() => _day = d);
          },
        ),
        Row(children: [
          Expanded(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: Text(tr('Starts')),
              subtitle: Text(_start.format(context)),
              onTap: () async {
                final t = await showTimePicker(context: context, initialTime: _start);
                if (t != null) setState(() => _start = t);
              },
            ),
          ),
          Expanded(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.timer_off_outlined),
              title: Text(tr('Ends')),
              subtitle: Text(_end.format(context)),
              onTap: () async {
                final t = await showTimePicker(context: context, initialTime: _end);
                if (t != null) setState(() => _end = t);
              },
            ),
          ),
        ]),
        Text(tr('Times are in this device\'s time zone.'),
            style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
        const SizedBox(height: 12),
        TextField(
          controller: _notes,
          maxLength: 1000,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(labelText: tr('Notes for members (optional)')),
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          key: const Key('verification-all'),
          contentPadding: EdgeInsets.zero,
          value: _all,
          onChanged: (v) => setState(() => _all = v),
          title: Text(tr('All members of the branch')),
          subtitle: Text(_all ? tr('Everyone who is a member now') : '${_chosen.length} ${tr('selected')}'),
        ),
        if (!_all)
          FutureBuilder<List<BranchMemberItem>>(
            future: _members,
            builder: (context, snap) {
              if (snap.hasError) return Text(kErrorText(snap.error!), style: TextStyle(color: KivoraColors.error));
              if (!snap.hasData) return const Padding(padding: EdgeInsets.all(24), child: KivoraLoadingView());
              final people = snap.data!.where((m) => m.isActive && m.role == 'member').toList();
              if (people.isEmpty) return Text(tr('No members yet'));
              return Column(children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => setState(() => _chosen.length == people.length
                        ? _chosen.clear()
                        : _chosen.addAll(people.map((p) => p.person.id))),
                    child: Text(_chosen.length == people.length ? tr('Clear') : tr('Select all')),
                  ),
                ),
                for (final m in people)
                  CheckboxListTile(
                    key: Key('pick-${m.person.id}'),
                    contentPadding: EdgeInsets.zero,
                    value: _chosen.contains(m.person.id),
                    onChanged: (v) =>
                        setState(() => v == true ? _chosen.add(m.person.id) : _chosen.remove(m.person.id)),
                    secondary: KivoraAvatar(name: m.person.name, imageUrl: m.person.avatarRef, radius: 18),
                    title: Text(m.person.name),
                    subtitle: m.person.email.isEmpty ? null : Text(m.person.email),
                  ),
              ]);
            },
          ),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('verification-save'),
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(tr('Save and notify members')),
        ),
      ]),
    );
  }
}
