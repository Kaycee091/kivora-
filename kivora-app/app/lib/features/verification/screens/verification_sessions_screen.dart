import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/verification_session_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';
import 'check_in_schedule_editor.dart';
import 'my_verifications_screen.dart' show checkInPill;

/// Manage Check-Ins: admins (and roles an admin allowed to create sessions)
/// publish check-in sessions for their branch, edit or cancel them and see who
/// has and has not checked in. The database enforces every rule.
class VerificationSessionsScreen extends StatefulWidget {
  const VerificationSessionsScreen({super.key});
  @override
  State<VerificationSessionsScreen> createState() => _VerificationSessionsScreenState();
}

class _VerificationSessionsScreenState extends State<VerificationSessionsScreen> {
  Future<(List<VerificationSession>, List<CheckInSchedule>)>? _future;
  Timer? _tick;
  String? get _branchId => KivoraService().currentBranchId;

  @override
  void initState() {
    super.initState();
    _load();
    // Live: check-ins and changes by other admins arrive through the branch feed.
    BranchDataService().addListener(_onChange);
    // Sessions move between sections at their start and end times.
    _tick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    BranchDataService().removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(_load);
  }

  void _load() {
    final b = _branchId;
    if (b == null) {
      _future = null;
      return;
    }
    final svc = VerificationSessionService();
    // Schedules first: reading them also creates their next sessions.
    _future = svc.schedules(b).then((sch) async => (await svc.overview(b), sch));
  }

  Future<void> _edit([VerificationSession? s]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => VerificationSessionEditor(existing: s)),
    );
    if (saved == true && mounted) setState(_load);
  }

  Future<void> _editSchedule([CheckInSchedule? s]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => CheckInScheduleEditor(existing: s)),
    );
    if (saved == true && mounted) setState(_load);
  }

  Future<void> _newChoice() async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            key: const Key('new-one-time'),
            leading: const Icon(Icons.event_outlined),
            title: Text(tr('One-time session')),
            subtitle: Text(tr('One date, a start and an end time')),
            onTap: () => Navigator.pop(ctx, 'once'),
          ),
          ListTile(
            key: const Key('new-recurring'),
            leading: const Icon(Icons.event_repeat),
            title: Text(tr('Recurring schedule')),
            subtitle: Text(tr('Every day, every week, selected days or custom; one or more times a day')),
            onTap: () => Navigator.pop(ctx, 'recurring'),
          ),
        ]),
      ),
    );
    if (pick == 'once') await _edit();
    if (pick == 'recurring') await _editSchedule();
  }

  Future<void> _scheduleStatus(CheckInSchedule s, String status) async {
    if (status == 'cancelled') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Cancel this schedule?')),
          content: Text(tr('No new sessions will be created and the upcoming ones are removed. Attendance already recorded is kept. This cannot be undone.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Keep'))),
            FilledButton(
                key: const Key('schedule-cancel-confirm'),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('Cancel schedule'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await VerificationSessionService().setScheduleStatus(s.id, status);
      if (!mounted) return;
      showKivoraSnack(
          context,
          tr(switch (status) {
            'paused' => 'Schedule paused. Upcoming sessions were removed.',
            'active' => 'Schedule resumed.',
            _ => 'Schedule cancelled.',
          }));
      setState(_load);
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  Future<void> _open(VerificationSession s) async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => VerificationSessionDetail(session: s, onEdit: _edit)));
    if (mounted) setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Manage Check-Ins'),
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/dashboard')),
      floatingActionButton: _branchId == null
          ? null
          : FloatingActionButton.extended(
              key: const Key('verification-new'),
              onPressed: _newChoice,
              icon: const Icon(Icons.add),
              label: Text(tr('New session')),
            ),
      body: _branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch selected')
          : FutureBuilder<(List<VerificationSession>, List<CheckInSchedule>)>(
              future: _future,
              builder: (context, snap) {
                if (snap.hasError) {
                  return KivoraErrorView(message: kErrorText(snap.error!), onRetry: () => setState(_load));
                }
                if (!snap.hasData) return const KivoraLoadingView();
                final (list, schedules) = snap.data!;
                if (list.isEmpty && schedules.isEmpty) {
                  return const KivoraEmptyView(
                    icon: Icons.event_available_outlined,
                    title: 'No check-in sessions yet',
                    message: 'Tap New session to publish a one-time session or a recurring schedule. Members of '
                        'this branch can check in only while a session is active.',
                  );
                }
                final now = CheckInClock.now();
                List<VerificationSession> of(Set<CheckInState> st) =>
                    list.where((s) => st.contains(s.stateAt(now))).toList();
                final active = of({CheckInState.active})..sort((a, b) => a.endsAt.compareTo(b.endsAt));
                final upcoming = of({CheckInState.upcoming})..sort((a, b) => a.startsAt.compareTo(b.startsAt));
                final done = of({CheckInState.expired});
                final cancelled = of({CheckInState.cancelled});
                return RefreshIndicator(
                  onRefresh: () async => setState(_load),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                    children: [
                      if (schedules.any((x) => x.status != 'cancelled')) ...[
                        Text('${tr('Recurring schedules')} (${schedules.where((x) => x.status != 'cancelled').length})',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15, color: KivoraColors.textPrimary)),
                        const SizedBox(height: 8),
                        for (final sc in schedules.where((x) => x.status != 'cancelled'))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: CheckInScheduleCard(
                                schedule: sc,
                                onEdit: () => _editSchedule(sc),
                                onStatus: (st) => _scheduleStatus(sc, st)),
                          ),
                        const SizedBox(height: 8),
                      ],
                      for (final (title, items) in [
                        ('Active', active),
                        ('Upcoming', upcoming),
                        ('Completed', done),
                        ('Cancelled', cancelled),
                      ])
                        if (items.isNotEmpty) ...[
                          Text('${tr(title)} (${items.length})',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 15, color: KivoraColors.textPrimary)),
                          const SizedBox(height: 8),
                          for (final s in items)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _SessionCard(session: s, now: now, onOpen: () => _open(s)),
                            ),
                          const SizedBox(height: 8),
                        ],
                    ],
                  ),
                );
              },
            ),
    );
  }
}

String _when(VerificationSession s) =>
    '${kFormatDate(s.startsAt)} · ${kFormatTime(s.startsAt)} – ${kFormatTime(s.endsAt)}';

class _SessionCard extends StatelessWidget {
  final VerificationSession session;
  final DateTime now;
  final VoidCallback onOpen;
  const _SessionCard({required this.session, required this.now, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final s = session;
    final pill = checkInPill(s.stateAt(now));
    return KivoraCard(
      key: Key('session-${s.id}'),
      onTap: onOpen,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(s.title,
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: KivoraColors.textPrimary)),
          ),
          KivoraStatusPill(status: pill.status, label: tr(pill.label)),
        ]),
        const SizedBox(height: 6),
        Text(_when(s), style: TextStyle(color: KivoraColors.textSecondary, fontSize: 13)),
        const SizedBox(height: 6),
        Text(
          '${s.includesAllMembers ? tr('All members') : '${s.participants} ${tr('members')}'} · '
          '${s.checkedIn} ${tr('checked in')} · ${s.notCheckedIn} ${tr('not checked in')}'
          '${s.needsReview > 0 ? ' · ${s.needsReview} ${tr('need review')}' : ''}',
          style: TextStyle(color: KivoraColors.textMuted, fontSize: 12.5),
        ),
      ]),
    );
  }
}

/// Attendance of one session (who checked in, who has not, totals) with edit
/// and cancel while it can still change.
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
        title: tr('Cancel this check-in session?'),
        message: tr('Nobody can check in to a cancelled session. Members will be told it is cancelled.'),
        confirmLabel: tr('Cancel session'));
    if (reason == null || !mounted) return;
    try {
      await VerificationSessionService().cancel(widget.session.id, reason: reason);
      if (!mounted) return;
      showKivoraSnack(context, tr('Check-in session cancelled.'));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  Widget _person(VerificationParticipant p) => ListTile(
        key: Key('participant-${p.userId}'),
        contentPadding: EdgeInsets.zero,
        leading: KivoraAvatar(name: p.name, imageUrl: p.avatarUrl, radius: 20),
        title: Text(p.name, style: TextStyle(color: KivoraColors.textPrimary)),
        subtitle: Text([
          if ((p.className ?? '').isNotEmpty) p.className!,
          if (p.memberId != null) 'ID ${p.memberId}',
          if (p.checkedInAt != null) '${tr('at')} ${kFormatTime(p.checkedInAt!)}',
        ].join(' · ')),
        trailing: KivoraStatusPill(
          status: !p.checkedIn ? 'pending' : (p.verificationStatus == 'passed' ? 'approved' : 'needs_review'),
          label: tr(p.resultLabel),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final state = s.state;
    final editable = state == CheckInState.upcoming || state == CheckInState.active;
    final pill = checkInPill(state);
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, s.title, actions: [
        if (editable)
          IconButton(
            key: const Key('verification-edit'),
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
            KivoraStatusPill(status: pill.status, label: tr(pill.label)),
            const SizedBox(height: 10),
            KivoraInfoRow(icon: Icons.event_outlined, label: 'Date', value: kFormatDate(s.startsAt)),
            KivoraInfoRow(icon: Icons.schedule, label: 'Starts', value: kFormatTime(s.startsAt)),
            KivoraInfoRow(icon: Icons.timer_off_outlined, label: 'Ends', value: kFormatDateTime(s.endsAt)),
            if ((s.notes ?? '').isNotEmpty) KivoraInfoRow(icon: Icons.notes, label: 'Description', value: s.notes!),
            if ((s.cancelReason ?? '').isNotEmpty)
              KivoraInfoRow(icon: Icons.info_outline, label: 'Reason', value: s.cancelReason!),
          ]),
        ),
        const SizedBox(height: 16),
        FutureBuilder<List<VerificationParticipant>>(
          future: _people,
          builder: (context, snap) {
            if (snap.hasError) return Text(kErrorText(snap.error!), style: TextStyle(color: KivoraColors.error));
            if (!snap.hasData) return const Padding(padding: EdgeInsets.all(24), child: KivoraLoadingView());
            final people = snap.data!;
            final inside = people.where((p) => p.checkedIn).toList();
            final missing = people.where((p) => !p.checkedIn).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                _Total(key: const Key('total-expected'), label: 'Expected', value: people.length),
                _Total(key: const Key('total-checked-in'), label: 'Checked in', value: inside.length),
                _Total(key: const Key('total-missing'), label: 'Not checked in', value: missing.length),
              ]),
              const SizedBox(height: 16),
              Text('${tr('Checked in')} (${inside.length})',
                  style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
              if (inside.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(tr('Nobody has checked in yet.'), style: TextStyle(color: KivoraColors.textMuted)),
                ),
              for (final p in inside) _person(p),
              const SizedBox(height: 12),
              Text('${tr('Not checked in')} (${missing.length})',
                  style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
              if (missing.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(tr('Everyone has checked in.'), style: TextStyle(color: KivoraColors.textMuted)),
                ),
              for (final p in missing) _person(p),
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
            label: Text(tr('Cancel session')),
          ),
        ],
      ]),
    );
  }
}

class _Total extends StatelessWidget {
  final String label;
  final int value;
  const _Total({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Expanded(
        child: KivoraCard(
          child: Column(children: [
            Text('$value',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            const SizedBox(height: 2),
            Text(tr(label),
                textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: KivoraColors.textSecondary)),
          ]),
        ),
      );
}

/// Create or edit a check-in session: title, date, start and end time, an
/// optional description and who it is for (all members or a selection).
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

  /// Once a session has begun its start can no longer move (database rule).
  bool get _started => widget.existing != null && !widget.existing!.startsAt.isAfter(CheckInClock.now());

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
    // A started session keeps its exact start instant.
    final starts = _started ? widget.existing!.startsAt : _at(_start);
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
      showKivoraSnack(context, tr('Check-in session published. Members have been notified.'));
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
      appBar: kivoraAppBar(
          context, widget.existing == null ? tr('New check-in session') : tr('Edit check-in session')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          key: const Key('verification-title'),
          controller: _title,
          maxLength: 120,
          decoration: InputDecoration(labelText: tr('Title'), hintText: tr('e.g. Morning assembly')),
        ),
        const SizedBox(height: 8),
        ListTile(
          key: const Key('verification-date'),
          contentPadding: EdgeInsets.zero,
          enabled: !_started,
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
              key: const Key('verification-start'),
              contentPadding: EdgeInsets.zero,
              enabled: !_started,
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
              key: const Key('verification-end'),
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
        Text(
            tr(_started
                ? 'This session has started, so only its end time can change.'
                : 'Times are in this device\'s time zone. Members can check in from the start time until the end time.'),
            style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
        const SizedBox(height: 12),
        TextField(
          key: const Key('verification-notes'),
          controller: _notes,
          maxLength: 1000,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(labelText: tr('Description (optional)')),
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          key: const Key('verification-all'),
          contentPadding: EdgeInsets.zero,
          value: _all,
          onChanged: (v) => setState(() => _all = v),
          title: Text(tr('All members of the branch')),
          subtitle: Text(_all ? tr('Every member, including people who join later') : '${_chosen.length} ${tr('selected')}'),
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
              : Text(tr(widget.existing == null ? 'Publish and notify members' : 'Save and notify members')),
        ),
      ]),
    );
  }
}
