import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Manager: create and maintain the branch schedule. Sessions decide which
/// check-ins count as on time, late or outside the window.
///   Classes - sessions linked to a class
///   Shifts  - sessions without a class (work shifts, meetings)
///   Other   - the class list itself
class ManagerScheduleManagementScreen extends StatefulWidget {
  const ManagerScheduleManagementScreen({super.key});

  @override
  State<ManagerScheduleManagementScreen> createState() => _ManagerScheduleManagementScreenState();
}

class _ManagerScheduleManagementScreenState extends State<ManagerScheduleManagementScreen> {
  final _data = BranchDataService();
  int _tab = 0;
  DateTime _day = DateUtils.dateOnly(DateTime.now());

  String? get _branchId => KivoraService().currentBranchId;

  Future<void> _editSession({SessionItem? existing, bool shift = false}) async {
    final branchId = _branchId;
    if (branchId == null) return;
    List<ClassItem> classes;
    try {
      classes = await _data.fetchClasses(branchId);
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
      return;
    }
    if (!mounted) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SessionEditor(
        branchId: branchId,
        day: _day,
        existing: existing,
        classes: classes,
        startAsShift: shift,
      ),
    );
    if (saved == true && mounted) showKivoraSnack(context, existing == null ? 'Session added.' : 'Session updated.');
  }

  Future<void> _cancel(SessionItem s) async {
    final ok = await confirmKivora(context,
        title: 'Cancel session?',
        message:
            '"${s.title}" on ${kFormatDate(s.startTime)} will be marked cancelled. Records already taken are kept.',
        confirmLabel: 'Cancel session',
        destructive: true);
    if (!ok) return;
    try {
      await _data.cancelSession(s.branchId, s.id);
      if (mounted) showKivoraSnack(context, 'Session cancelled.');
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  Future<void> _editClass([ClassItem? existing]) async {
    final branchId = _branchId;
    if (branchId == null) return;
    final name = TextEditingController(text: existing?.name);
    final room = TextEditingController(text: existing?.room);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'New class' : 'Edit class'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Class name'), autofocus: true),
          TextField(controller: room, decoration: const InputDecoration(labelText: 'Room (optional)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Save'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _data.saveClass(branchId: branchId, id: existing?.id, name: name.text, room: room.text);
      if (mounted) showKivoraSnack(context, 'Class saved.');
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final branchId = _branchId;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Schedule Management',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/dashboard')),
      floatingActionButton: branchId == null
          ? null
          : FloatingActionButton.extended(
              backgroundColor: KivoraColors.primary,
              foregroundColor: Colors.white,
              onPressed: () => _tab == 2 ? _editClass() : _editSession(shift: _tab == 1),
              icon: const Icon(Icons.add),
              label: Text(_tab == 2 ? 'Add class' : (_tab == 1 ? 'Add shift' : 'Add session')),
            ),
      body: branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch selected')
          : Column(children: [
              KivoraFilterBar(
                labels: const ['Classes', 'Shifts', 'Other'],
                selected: _tab,
                onSelected: (i) => setState(() => _tab = i),
              ),
              if (_tab != 2)
                Container(
                  color: KivoraColors.surface,
                  child: Row(children: [
                    IconButton(
                      tooltip: 'Previous day',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => setState(() => _day = _day.subtract(const Duration(days: 1))),
                    ),
                    Expanded(
                      child: TextButton(
                        onPressed: () async {
                          final d = await showDatePicker(
                            context: context,
                            initialDate: _day,
                            firstDate: DateTime(2020),
                            lastDate: DateTime.now().add(const Duration(days: 730)),
                          );
                          if (d != null) setState(() => _day = d);
                        },
                        child: Text(kFormatDate(_day), style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next day',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () => setState(() => _day = _day.add(const Duration(days: 1))),
                    ),
                  ]),
                ),
              Expanded(child: _tab == 2 ? _classList(branchId) : _sessionList(branchId)),
            ]),
    );
  }

  Widget _sessionList(String branchId) => KivoraAsyncList<SessionItem>(
        key: ValueKey('sessions-$_day-$_tab'),
        load: () async => (await _data.fetchSessions(branchId, from: _day, to: _day.add(const Duration(days: 1))))
            .where((s) => _tab == 0 ? s.classId != null : s.classId == null)
            .toList(),
        refreshOn: _data,
        empty: KivoraEmptyView(
          icon: Icons.event_available_outlined,
          title: _tab == 0 ? 'No class sessions on this day' : 'No shifts on this day',
          message: 'Tap "${_tab == 0 ? 'Add session' : 'Add shift'}" to schedule one.',
        ),
        builder: (context, items, _) => ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final s = items[i];
            final cancelled = s.status == 'cancelled';
            return KivoraCard(
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${kFormatTime(s.startTime)} – ${kFormatTime(s.endTime)}',
                        style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.primary)),
                    const SizedBox(height: 2),
                    Text(
                      [
                        s.title,
                        if (s.className != null && s.className != s.title) s.className!,
                        if (s.room != null) s.room!
                      ].join(' · '),
                      style: TextStyle(decoration: cancelled ? TextDecoration.lineThrough : null),
                    ),
                    Text('Check-in opens ${s.windowBefore} min before · late after ${s.windowAfter} min',
                        style: TextStyle(fontSize: 11.5, color: KivoraColors.textSecondary)),
                  ]),
                ),
                if (cancelled)
                  KivoraStatusPill(status: 'cancelled')
                else
                  PopupMenuButton<String>(
                    onSelected: (v) => v == 'edit' ? _editSession(existing: s) : _cancel(s),
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'edit', child: Text(tr('Edit'))),
                      PopupMenuItem(value: 'cancel', child: Text(tr('Cancel session'))),
                    ],
                  ),
              ]),
            );
          },
        ),
      );

  Widget _classList(String branchId) => KivoraAsyncList<ClassItem>(
        load: () => _data.fetchClasses(branchId),
        refreshOn: _data,
        empty: const KivoraEmptyView(
          icon: Icons.class_outlined,
          title: 'No classes yet',
          message: 'Add the classes your branch runs, then schedule their sessions.',
        ),
        builder: (context, items, _) => ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final c = items[i];
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _editClass(c),
              child: KivoraCard(
                child: Row(children: [
                  Icon(Icons.class_outlined, color: KivoraColors.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                      if (c.room != null || c.instructorName != null)
                        Text(
                            [if (c.room != null) 'Room ${c.room}', if (c.instructorName != null) c.instructorName!]
                                .join(' · '),
                            style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                    ]),
                  ),
                  Icon(Icons.edit_outlined, size: 18, color: KivoraColors.textMuted),
                ]),
              ),
            );
          },
        ),
      );
}

class _SessionEditor extends StatefulWidget {
  final String branchId;
  final DateTime day;
  final SessionItem? existing;
  final List<ClassItem> classes;
  final bool startAsShift;
  const _SessionEditor({
    required this.branchId,
    required this.day,
    required this.existing,
    required this.classes,
    required this.startAsShift,
  });

  @override
  State<_SessionEditor> createState() => _SessionEditorState();
}

class _SessionEditorState extends State<_SessionEditor> {
  late final _title = TextEditingController(text: widget.existing?.title);
  late String? _classId =
      widget.existing?.classId ?? (widget.startAsShift || widget.classes.isEmpty ? null : widget.classes.first.id);
  late DateTime _date = DateUtils.dateOnly(widget.existing?.startTime ?? widget.day);
  late TimeOfDay _start = TimeOfDay.fromDateTime(widget.existing?.startTime ?? DateTime(2000, 1, 1, 8));
  late TimeOfDay _end = TimeOfDay.fromDateTime(widget.existing?.endTime ?? DateTime(2000, 1, 1, 10));
  late int _before = widget.existing?.windowBefore ?? 15;
  late int _after = widget.existing?.windowAfter ?? 15;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  DateTime _at(TimeOfDay t) => DateTime(_date.year, _date.month, _date.day, t.hour, t.minute);

  Future<void> _save() async {
    final className = widget.classes.where((c) => c.id == _classId).firstOrNull?.name;
    final title = _title.text.trim().isEmpty ? (className ?? '') : _title.text;
    setState(() => _saving = true);
    try {
      await BranchDataService().saveSession(
        branchId: widget.branchId,
        id: widget.existing?.id,
        title: title,
        start: _at(_start),
        end: _at(_end),
        classId: _classId,
        windowBefore: _before,
        windowAfter: _after,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showKivoraSnack(context, kErrorText(e), error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(widget.existing == null ? 'New session' : 'Edit session',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            value: _classId,
            decoration: const InputDecoration(labelText: 'Class', border: OutlineInputBorder()),
            items: [
              DropdownMenuItem(value: null, child: Text(tr('No class (shift / other)'))),
              for (final c in widget.classes) DropdownMenuItem(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) => setState(() => _classId = v),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _title,
            decoration: InputDecoration(
              labelText: 'Title',
              hintText: _classId == null ? 'e.g. Morning shift' : 'Defaults to the class name',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text(kFormatDate(_date)),
            onTap: () async {
              final d = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now().add(const Duration(days: 730)));
              if (d != null) setState(() => _date = d);
            },
          ),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.login, size: 18),
                label: Text('Starts ${_start.format(context)}'),
                onPressed: () async {
                  final t = await showTimePicker(context: context, initialTime: _start);
                  if (t != null) setState(() => _start = t);
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.logout, size: 18),
                label: Text('Ends ${_end.format(context)}'),
                onPressed: () async {
                  final t = await showTimePicker(context: context, initialTime: _end);
                  if (t != null) setState(() => _end = t);
                },
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Text('Check-in opens $_before min before the start'),
          Slider(
            value: _before.toDouble(),
            min: 0,
            max: 120,
            divisions: 24,
            label: '$_before min',
            onChanged: (v) => setState(() => _before = v.round()),
          ),
          Text('Marked late after $_after min'),
          Slider(
            value: _after.toDouble(),
            min: 0,
            max: 120,
            divisions: 24,
            label: '$_after min',
            onChanged: (v) => setState(() => _after = v.round()),
          ),
          const SizedBox(height: 8),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: KivoraColors.primary, padding: const EdgeInsets.symmetric(vertical: 14)),
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(tr('Save')),
          ),
        ]),
      ),
    );
  }
}
