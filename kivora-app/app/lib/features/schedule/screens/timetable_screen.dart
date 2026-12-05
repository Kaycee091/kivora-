import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/permission_service.dart';
import '../../../core/services/profile_service.dart';
import '../../../core/services/timetable_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// The branch's weekly timetable, grouped by day. People allowed to manage
/// schedules can add, edit and delete slots.
class TimetableScreen extends StatefulWidget {
  const TimetableScreen({super.key});
  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> {
  final _service = TimetableService();
  Future<List<TimetableEntry>>? _future;
  bool _myClassOnly = true;

  /// The member's own class from their profile ('' when not set).
  String get _myClass => ProfileService().profile?.className.trim() ?? '';

  /// A slot with no class is for everyone in the branch.
  static bool _forClass(TimetableEntry e, String myClass) =>
      e.className.trim().isEmpty || e.className.trim().toLowerCase() == myClass.toLowerCase();

  String? get _branchId => KivoraService().currentBranchId;
  bool get _canEdit => PermissionService().has(Perm.createSession);

  @override
  void initState() {
    super.initState();
    _reload();
    _service.addListener(_reload);
  }

  @override
  void dispose() {
    _service.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    final id = _branchId;
    if (id == null || !mounted) return;
    setState(() => _future = _service.fetch(id));
  }

  Future<void> _edit([TimetableEntry? entry]) async {
    final id = _branchId;
    if (id == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EntrySheet(branchId: id, entry: entry),
    );
  }

  Future<void> _delete(TimetableEntry e) async {
    final ok = await confirmKivora(context,
        title: 'Delete this slot?',
        message: '${e.activity} on ${TimetableEntry.dayNames[e.dayOfWeek - 1]} will be removed.',
        confirmLabel: 'Delete',
        destructive: true);
    if (!ok) return;
    try {
      await _service.delete(e);
    } catch (err) {
      if (mounted) showKivoraSnack(context, kErrorText(err), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = KivoraService().isManagerOrAdmin;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Timetable',
          onBack: () => context.canPop() ? context.pop() : context.go(manager ? '/manager/settings' : '/member/home')),
      floatingActionButton: _canEdit
          ? FloatingActionButton.extended(
              key: const Key('timetable-add'),
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: Text(tr('Add slot')),
            )
          : null,
      body: _branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch yet')
          : FutureBuilder<List<TimetableEntry>>(
              future: _future,
              builder: (context, snap) {
                if (snap.hasError) return KivoraErrorView(message: kErrorText(snap.error!), onRetry: _reload);
                if (!snap.hasData) return const KivoraLoadingView();
                final all = snap.data!;
                final myClass = _myClass;
                final filtering = myClass.isNotEmpty && _myClassOnly;
                final entries = filtering ? all.where((e) => _forClass(e, myClass)).toList() : all;
                if (entries.isEmpty && !filtering) {
                  return KivoraEmptyView(
                    icon: Icons.schedule,
                    title: 'No timetable yet',
                    message: _canEdit ? 'Add the first slot with the button below.' : 'Your branch has not added one.',
                  );
                }
                return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
                  if (myClass.isNotEmpty)
                    Wrap(spacing: 8, children: [
                      ChoiceChip(
                        key: const Key('timetable-my-class'),
                        label: Text('My class ($myClass)'),
                        selected: _myClassOnly,
                        onSelected: (_) => setState(() => _myClassOnly = true),
                      ),
                      ChoiceChip(
                        key: const Key('timetable-all'),
                        label: Text(tr('Whole branch')),
                        selected: !_myClassOnly,
                        onSelected: (_) => setState(() => _myClassOnly = false),
                      ),
                    ]),
                  if (entries.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 24),
                      child: KivoraEmptyView(icon: Icons.schedule, title: 'Nothing for your class yet'),
                    ),
                  for (var day = 1; day <= 7; day++)
                    if (entries.any((e) => e.dayOfWeek == day)) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
                        child: Text(TimetableEntry.dayNames[day - 1],
                            style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
                      ),
                      KivoraCard(
                        child: Column(children: [
                          for (final e in entries.where((e) => e.dayOfWeek == day))
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Text(
                                '${TimetableEntry.formatTime(e.start)}\n${TimetableEntry.formatTime(e.end)}',
                                style:
                                    TextStyle(fontSize: 12, color: KivoraColors.primary, fontWeight: FontWeight.w600),
                              ),
                              title: Text(e.activity, style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text(
                                [if (e.className.isNotEmpty) e.className, if (e.location.isNotEmpty) e.location]
                                    .join(' · '),
                              ),
                              onTap: _canEdit ? () => _edit(e) : null,
                              trailing: _canEdit
                                  ? IconButton(
                                      tooltip: 'Delete',
                                      icon: Icon(Icons.delete_outline, color: KivoraColors.textMuted),
                                      onPressed: () => _delete(e),
                                    )
                                  : null,
                            ),
                        ]),
                      ),
                    ],
                ]);
              },
            ),
    );
  }
}

class _EntrySheet extends StatefulWidget {
  final String branchId;
  final TimetableEntry? entry;
  const _EntrySheet({required this.branchId, this.entry});
  @override
  State<_EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<_EntrySheet> {
  late int _day = widget.entry?.dayOfWeek ?? DateTime.now().weekday;
  late TimeOfDay _start = widget.entry?.start ?? const TimeOfDay(hour: 8, minute: 0);
  late TimeOfDay _end = widget.entry?.end ?? const TimeOfDay(hour: 9, minute: 0);
  late final _activity = TextEditingController(text: widget.entry?.activity ?? '');
  late final _class = TextEditingController(text: widget.entry?.className ?? '');
  late final _location = TextEditingController(text: widget.entry?.location ?? '');
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _activity.dispose();
    _class.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _pick(bool start) async {
    final t = await showTimePicker(context: context, initialTime: start ? _start : _end);
    if (t != null) setState(() => start ? _start = t : _end = t);
  }

  Future<void> _save() async {
    final e = TimetableEntry(
      id: widget.entry?.id ?? '',
      branchId: widget.branchId,
      dayOfWeek: _day,
      start: _start,
      end: _end,
      activity: _activity.text,
      className: _class.text,
      location: _location.text,
    );
    final problem = e.problem;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await TimetableService().save(e);
      if (mounted) Navigator.pop(context);
    } catch (err) {
      if (mounted) setState(() => _error = kErrorText(err));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(widget.entry == null ? 'Add slot' : 'Edit slot',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _day,
              decoration: const InputDecoration(labelText: 'Day'),
              items: [
                for (var d = 1; d <= 7; d++) DropdownMenuItem(value: d, child: Text(TimetableEntry.dayNames[d - 1])),
              ],
              onChanged: (d) => setState(() => _day = d ?? _day),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pick(true),
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text('Starts ${TimetableEntry.formatTime(_start)}'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pick(false),
                  icon: const Icon(Icons.schedule, size: 18),
                  label: Text('Ends ${TimetableEntry.formatTime(_end)}'),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            TextField(
              key: const Key('tt-activity'),
              controller: _activity,
              maxLength: 120,
              decoration: const InputDecoration(labelText: 'Activity', hintText: 'e.g. Mathematics'),
            ),
            TextField(
              controller: _class,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Class (optional)', hintText: 'e.g. JSS 2A'),
            ),
            TextField(
              controller: _location,
              maxLength: 120,
              decoration: const InputDecoration(labelText: 'Location (optional)', hintText: 'e.g. Room 4'),
            ),
            if (_error != null) Text(_error!, style: TextStyle(color: KivoraColors.error)),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('tt-save'),
              onPressed: _saving ? null : _save,
              child: Text(tr('Save')),
            ),
          ]),
        ),
      );
}
