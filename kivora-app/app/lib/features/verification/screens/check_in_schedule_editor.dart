import 'package:flutter/material.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/verification_session_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Repeat presets of the schedule editor. "Custom" is any set of days that
/// repeats every 1 to 4 weeks.
enum CheckInRepeat { daily, weekly, selectedDays, custom }

/// Card of one recurring schedule in Manage Check-Ins.
class CheckInScheduleCard extends StatelessWidget {
  final CheckInSchedule schedule;
  final VoidCallback onEdit;
  final Future<void> Function(String status) onStatus;
  const CheckInScheduleCard({super.key, required this.schedule, required this.onEdit, required this.onStatus});

  @override
  Widget build(BuildContext context) {
    final s = schedule;
    final pill = switch (s.status) {
      'paused' => (status: 'pending', label: 'Paused'),
      'cancelled' => (status: 'cancelled', label: 'Cancelled'),
      _ => (status: 'active', label: 'Repeating'),
    };
    return KivoraCard(
      key: Key('schedule-${s.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.event_repeat, size: 18, color: KivoraColors.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(s.title,
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: KivoraColors.textPrimary)),
          ),
          KivoraStatusPill(status: pill.status, label: tr(pill.label)),
        ]),
        const SizedBox(height: 6),
        Text(s.summary ?? s.describe, style: TextStyle(color: KivoraColors.textSecondary, fontSize: 13)),
        const SizedBox(height: 4),
        Text(
          s.status != 'active'
              ? '${tr('From')} ${kFormatDate(s.startsOn)}${s.endsOn == null ? '' : ' ${tr('until')} ${kFormatDate(s.endsOn!)}'}'
              : s.nextStart == null
                  ? tr('No session in the next 7 days')
                  : '${tr('Next')}: ${kFormatDate(s.nextStart!)} · ${kFormatTime(s.nextStart!)} – ${kFormatTime(s.nextEnd!)}',
          style: TextStyle(color: KivoraColors.textMuted, fontSize: 12.5),
        ),
        if (s.status != 'cancelled') ...[
          const SizedBox(height: 6),
          Wrap(spacing: 4, children: [
            TextButton.icon(
              key: Key('schedule-edit-${s.id}'),
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Text(tr('Edit')),
            ),
            if (s.status == 'active')
              TextButton.icon(
                key: Key('schedule-pause-${s.id}'),
                onPressed: () => onStatus('paused'),
                icon: const Icon(Icons.pause_circle_outline, size: 18),
                label: Text(tr('Pause')),
              )
            else
              TextButton.icon(
                key: Key('schedule-resume-${s.id}'),
                onPressed: () => onStatus('active'),
                icon: const Icon(Icons.play_circle_outline, size: 18),
                label: Text(tr('Resume')),
              ),
            TextButton.icon(
              key: Key('schedule-cancel-${s.id}'),
              onPressed: () => onStatus('cancelled'),
              icon: Icon(Icons.cancel_outlined, size: 18, color: KivoraColors.error),
              label: Text(tr('Cancel schedule'), style: TextStyle(color: KivoraColors.error)),
            ),
          ]),
        ],
      ]),
    );
  }
}

/// Create or edit a recurring check-in schedule: title, repeat (every day,
/// every week, selected days or custom), one or more times a day, first and
/// last date, time zone and who it is for. The database turns the schedule
/// into ordinary check-in sessions, so every check-in rule applies to them.
class CheckInScheduleEditor extends StatefulWidget {
  final CheckInSchedule? existing;
  const CheckInScheduleEditor({super.key, this.existing});
  @override
  State<CheckInScheduleEditor> createState() => _CheckInScheduleEditorState();
}

class _CheckInScheduleEditorState extends State<CheckInScheduleEditor> {
  final _title = TextEditingController();
  final _notes = TextEditingController();
  CheckInRepeat _repeat = CheckInRepeat.daily;
  final Set<int> _days = {1, 2, 3, 4, 5, 6, 7};
  int _every = 1;
  final List<CheckInSlot> _slots = [];
  late DateTime _from;
  DateTime? _until;
  String? _tz; // null = the branch's time zone
  bool _all = true;
  final Set<String> _chosen = {};
  late Future<List<BranchMemberItem>> _members;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final today = DateUtils.dateOnly(DateTime.now());
    _title.text = e?.title ?? '';
    _notes.text = e?.notes ?? '';
    _from = e?.startsOn ?? today;
    // An edited schedule keeps its first date unless it is still ahead.
    if (_from.isBefore(today) && e == null) _from = today;
    _until = e?.endsOn;
    _tz = e?.timezone;
    if (e != null) {
      _days
        ..clear()
        ..addAll(e.days);
      _every = e.weekInterval;
      _slots.addAll(e.slots);
      _all = e.memberIds == null;
      _chosen.addAll(e.memberIds ?? const []);
      _repeat = _every > 1
          ? CheckInRepeat.custom
          : _days.length == 7
              ? CheckInRepeat.daily
              : _days.length == 1
                  ? CheckInRepeat.weekly
                  : CheckInRepeat.selectedDays;
    } else {
      _slots.add(const CheckInSlot('08:00', '09:00'));
    }
    _members = BranchDataService().fetchBranchRoster(KivoraService().currentBranchId!, includeInactive: false);
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _setRepeat(CheckInRepeat r) => setState(() {
        _repeat = r;
        switch (r) {
          case CheckInRepeat.daily:
            _days.addAll([1, 2, 3, 4, 5, 6, 7]);
            _every = 1;
          case CheckInRepeat.weekly:
            final keep = _days.length == 1 ? _days.first : _from.weekday;
            _days
              ..clear()
              ..add(keep);
            _every = 1;
          case CheckInRepeat.selectedDays:
            if (_days.length == 7) {
              _days
                ..clear()
                ..addAll([1, 2, 3, 4, 5]);
            }
            _every = 1;
          case CheckInRepeat.custom:
            if (_every == 1) _every = 2;
        }
      });

  void _toggleDay(int d) => setState(() {
        if (_repeat == CheckInRepeat.weekly) {
          _days
            ..clear()
            ..add(d);
          return;
        }
        _days.contains(d) ? _days.remove(d) : _days.add(d);
        if (_repeat == CheckInRepeat.daily && _days.length != 7) _repeat = CheckInRepeat.selectedDays;
      });

  TimeOfDay _tod(String hhmm) => TimeOfDay(hour: int.parse(hhmm.substring(0, 2)), minute: int.parse(hhmm.substring(3)));
  String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Future<void> _pickTime(int i, {required bool start}) async {
    final s = _slots[i];
    final t = await showTimePicker(context: context, initialTime: _tod(start ? s.start : s.end));
    if (t == null) return;
    setState(() => _slots[i] = start ? CheckInSlot(_hhmm(t), s.end) : CheckInSlot(s.start, _hhmm(t)));
  }

  void _addSlot() => setState(() {
        // Next slot starts an hour after the last one ends (evening after morning).
        final last = _slots.isEmpty ? null : (_slots.toList()..sort((a, b) => a.startMinutes - b.startMinutes)).last;
        final startM = last == null ? 8 * 60 : (last.endMinutes + 60).clamp(0, 23 * 60);
        final endM = (startM + 60).clamp(startM + 1, 23 * 60 + 59);
        String f(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
        _slots.add(CheckInSlot(f(startM), f(endM)));
      });

  Future<void> _save() async {
    final members = _all ? null : _chosen.toList();
    final days = _days.toList()..sort();
    final error = CheckInSchedule.validate(
        title: _title.text,
        days: days,
        slots: _slots,
        startsOn: _from,
        endsOn: _until,
        weekInterval: _every,
        memberIds: members);
    if (error != null) {
      showKivoraSnack(context, tr(error), error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await VerificationSessionService().saveSchedule(
        branchId: KivoraService().currentBranchId!,
        title: _title.text,
        days: days,
        slots: _slots,
        startsOn: _from,
        endsOn: _until,
        timezone: _tz,
        weekInterval: _every,
        memberIds: members,
        notes: _notes.text,
        scheduleId: widget.existing?.id,
      );
      if (!mounted) return;
      showKivoraSnack(context, tr('Check-in schedule saved. Members have been notified.'));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(tr(text), style: TextStyle(fontWeight: FontWeight.w600, color: KivoraColors.textPrimary)),
      );

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(
          context, widget.existing == null ? tr('New recurring check-in') : tr('Edit recurring check-in')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          key: const Key('schedule-title'),
          controller: _title,
          maxLength: 120,
          decoration: InputDecoration(labelText: tr('Title'), hintText: tr('e.g. Morning assembly')),
        ),
        TextField(
          key: const Key('schedule-notes'),
          controller: _notes,
          maxLength: 1000,
          minLines: 1,
          maxLines: 3,
          decoration: InputDecoration(labelText: tr('Description (optional)')),
        ),
        _label('Repeat'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (r, label) in [
            (CheckInRepeat.daily, 'Every day'),
            (CheckInRepeat.weekly, 'Every week'),
            (CheckInRepeat.selectedDays, 'Selected days'),
            (CheckInRepeat.custom, 'Custom'),
          ])
            ChoiceChip(
              key: Key('repeat-${r.name}'),
              label: Text(tr(label)),
              selected: _repeat == r,
              onSelected: (_) => _setRepeat(r),
            ),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (var d = 1; d <= 7; d++)
            FilterChip(
              key: Key('day-$d'),
              label: Text(tr(CheckInSchedule.dayNames[d - 1])),
              selected: _days.contains(d),
              onSelected: (_) => _toggleDay(d),
            ),
        ]),
        if (_repeat == CheckInRepeat.custom) ...[
          const SizedBox(height: 10),
          Row(children: [
            Text(tr('Repeat every'), style: TextStyle(color: KivoraColors.textSecondary)),
            const SizedBox(width: 12),
            DropdownButton<int>(
              key: const Key('schedule-every'),
              value: _every,
              items: [
                for (var n = 1; n <= 4; n++)
                  DropdownMenuItem(value: n, child: Text(n == 1 ? tr('week') : '$n ${tr('weeks')}')),
              ],
              onChanged: (v) => setState(() => _every = v ?? 1),
            ),
          ]),
        ],
        _label('Check-in times'),
        for (var i = 0; i < _slots.length; i++)
          Row(key: Key('slot-$i'), children: [
            Expanded(
              child: ListTile(
                key: Key('slot-start-$i'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule),
                title: Text(tr('Starts')),
                subtitle: Text(_tod(_slots[i].start).format(context)),
                onTap: () => _pickTime(i, start: true),
              ),
            ),
            Expanded(
              child: ListTile(
                key: Key('slot-end-$i'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.timer_off_outlined),
                title: Text(tr('Ends')),
                subtitle: Text(_tod(_slots[i].end).format(context)),
                onTap: () => _pickTime(i, start: false),
              ),
            ),
            IconButton(
              key: Key('slot-remove-$i'),
              tooltip: tr('Remove'),
              onPressed: _slots.length == 1 ? null : () => setState(() => _slots.removeAt(i)),
              icon: const Icon(Icons.remove_circle_outline),
            ),
          ]),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('slot-add'),
            onPressed: _slots.length >= 12 ? null : _addSlot,
            icon: const Icon(Icons.add),
            label: Text(tr('Add another time')),
          ),
        ),
        _label('Dates'),
        ListTile(
          key: const Key('schedule-from'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: Text(tr('First date')),
          subtitle: Text(kFormatDate(_from)),
          onTap: () async {
            final first = _from.isBefore(today) ? _from : today;
            final d = await showDatePicker(
                context: context, initialDate: _from, firstDate: first, lastDate: today.add(const Duration(days: 365)));
            if (d != null) setState(() => _from = d);
          },
        ),
        ListTile(
          key: const Key('schedule-until'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_busy_outlined),
          title: Text(tr('Last date')),
          subtitle: Text(_until == null ? tr('No end date') : kFormatDate(_until!)),
          trailing: _until == null
              ? null
              : IconButton(
                  tooltip: tr('No end date'),
                  onPressed: () => setState(() => _until = null),
                  icon: const Icon(Icons.close)),
          onTap: () async {
            final d = await showDatePicker(
                context: context,
                initialDate: _until ?? _from,
                firstDate: _from,
                lastDate: _from.add(const Duration(days: 3 * 365)));
            if (d != null) setState(() => _until = d);
          },
        ),
        _label('Time zone'),
        DropdownButtonFormField<String?>(
          key: const Key('schedule-timezone'),
          initialValue: _tz,
          isExpanded: true,
          items: [
            DropdownMenuItem<String?>(value: null, child: Text(tr('Branch time zone'))),
            for (final z in {...kCheckInTimezones, if (_tz != null) _tz!}) DropdownMenuItem<String?>(value: z, child: Text(z)),
          ],
          onChanged: (v) => setState(() => _tz = v),
        ),
        const SizedBox(height: 4),
        Text(tr('Members can check in only from each start time until its end time, in this time zone.'),
            style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
        const SizedBox(height: 8),
        SwitchListTile(
          key: const Key('schedule-all'),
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
                for (final m in people)
                  CheckboxListTile(
                    key: Key('schedule-pick-${m.person.id}'),
                    contentPadding: EdgeInsets.zero,
                    value: _chosen.contains(m.person.id),
                    onChanged: (v) =>
                        setState(() => v == true ? _chosen.add(m.person.id) : _chosen.remove(m.person.id)),
                    secondary: KivoraAvatar(name: m.person.name, imageUrl: m.person.avatarRef, radius: 18),
                    title: Text(m.person.name),
                  ),
              ]);
            },
          ),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('schedule-save'),
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(tr('Save and notify members')),
        ),
      ]),
    );
  }
}
