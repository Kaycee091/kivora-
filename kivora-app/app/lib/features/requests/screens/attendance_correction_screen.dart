import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_components.dart';
import '../../../core/widgets/kivora_states.dart';

/// Member: ask for a missed check-out or wrong time to be corrected. The
/// original record is kept; a manager approves the proposed times.
class AttendanceCorrectionScreen extends StatefulWidget {
  final String? recordId;
  const AttendanceCorrectionScreen({super.key, this.recordId});

  @override
  State<AttendanceCorrectionScreen> createState() => _AttendanceCorrectionScreenState();
}

class _AttendanceCorrectionScreenState extends State<AttendanceCorrectionScreen> {
  List<AttendanceRecordModel>? _records;
  String? _loadError;
  AttendanceRecordModel? _selected;
  TimeOfDay? _checkIn;
  TimeOfDay? _checkOut;
  final _reasonCtrl = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final recs = await KivoraService().fetchAttendance(mineOnly: true, limit: 60);
      if (!mounted) return;
      setState(() {
        _records = recs;
        _selected = recs.where((r) => r.id == widget.recordId).firstOrNull ?? (recs.isNotEmpty ? recs.first : null);
        _resetTimes();
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = 'Could not load your attendance records.');
    }
  }

  void _resetTimes() {
    final r = _selected;
    _checkIn = r == null ? null : TimeOfDay.fromDateTime(r.signInTime);
    _checkOut = r?.signOutTime == null ? null : TimeOfDay.fromDateTime(r!.signOutTime!);
  }

  DateTime? _onRecordDay(TimeOfDay? t) {
    final r = _selected;
    if (r == null || t == null) return null;
    return DateTime(r.signInTime.year, r.signInTime.month, r.signInTime.day, t.hour, t.minute);
  }

  Future<void> _submit() async {
    final r = _selected;
    setState(() => _error = null);
    if (r == null) return;
    final proposedIn = _onRecordDay(_checkIn);
    final proposedOut = _onRecordDay(_checkOut);
    final inChanged =
        proposedIn != null && (proposedIn.hour != r.signInTime.hour || proposedIn.minute != r.signInTime.minute);
    final outChanged = proposedOut != null &&
        (r.signOutTime == null ||
            proposedOut.hour != r.signOutTime!.hour ||
            proposedOut.minute != r.signOutTime!.minute);
    if (!inChanged && !outChanged) {
      setState(() => _error = 'Change the check-in or check-out time you want corrected.');
      return;
    }
    setState(() => _submitting = true);
    try {
      await BranchDataService().submitCorrection(
        attendanceRecordId: r.id,
        proposedCheckIn: inChanged ? proposedIn : null,
        proposedCheckOut: outChanged ? proposedOut : null,
        reason: _reasonCtrl.text,
      );
      if (!mounted) return;
      showKivoraSnack(context, 'Correction request sent to your branch manager.');
      context.go('/member/requests');
    } catch (e) {
      if (mounted) setState(() => _error = kErrorText(e, 'Could not submit the correction request.'));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Attendance Correction',
          onBack: () => context.canPop() ? context.pop() : context.go('/member/requests')),
      body: SafeArea(child: _body()),
    );
  }

  Widget _body() {
    if (!AuthService().isLiveMode) {
      return const KivoraEmptyView(
        icon: Icons.edit_calendar_outlined,
        title: 'Available with a live account',
        message: 'Corrections apply to attendance stored on the Kivora server.',
      );
    }
    if (_loadError != null) return KivoraErrorView(message: _loadError!, onRetry: _load);
    if (_records == null) return const KivoraLoadingView();
    if (_records!.isEmpty) {
      return const KivoraEmptyView(
        icon: Icons.history_toggle_off,
        title: 'No attendance to correct',
        message: 'Corrections can be requested for attendance you have recorded.',
      );
    }
    final r = _selected!;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(tr('Which record?'), style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textSecondary)),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          value: r.id,
          isExpanded: true,
          decoration: InputDecoration(border: OutlineInputBorder(), filled: true, fillColor: KivoraColors.surface),
          items: _records!
              .map((rec) => DropdownMenuItem(
                    value: rec.id,
                    child: Text('${kFormatShortDate(rec.signInTime)} · ${rec.verificationMethod}',
                        overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: (id) => setState(() {
            _selected = _records!.firstWhere((x) => x.id == id);
            _resetTimes();
          }),
        ),
        const SizedBox(height: 16),
        KivoraCard(
          child: Column(children: [
            KivoraInfoRow(icon: Icons.login, label: 'Recorded check-in', value: kFormatTime(r.signInTime)),
            KivoraInfoRow(
                icon: Icons.logout,
                label: 'Recorded check-out',
                value: r.signOutTime == null ? 'Missing' : kFormatTime(r.signOutTime!)),
          ]),
        ),
        const SizedBox(height: 16),
        Text(tr('Corrected times'), style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textSecondary)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: _timeButton('Check-in', _checkIn, (t) => setState(() => _checkIn = t))),
          const SizedBox(width: 12),
          Expanded(child: _timeButton('Check-out', _checkOut, (t) => setState(() => _checkOut = t))),
        ]),
        const SizedBox(height: 16),
        TextField(
          controller: _reasonCtrl,
          maxLines: 4,
          maxLength: 500,
          decoration: InputDecoration(
            labelText: 'Reason',
            hintText: 'e.g. I forgot to check out when I left at 4:30 PM',
            border: OutlineInputBorder(),
            filled: true,
            fillColor: KivoraColors.surface,
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Text(_error!, style: TextStyle(color: KivoraColors.error, fontWeight: FontWeight.w600)),
          ),
        Text(tr('Your original record is kept. The change only applies if a manager approves it.'),
            style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
        const SizedBox(height: 16),
        KivoraButton(text: 'Submit Correction', isLoading: _submitting, onPressed: _submitting ? null : _submit),
      ],
    );
  }

  Widget _timeButton(String label, TimeOfDay? value, ValueChanged<TimeOfDay> onPicked) => OutlinedButton(
        style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14), backgroundColor: KivoraColors.surface),
        onPressed: () async {
          final t = await showTimePicker(context: context, initialTime: value ?? TimeOfDay.now());
          if (t != null) onPicked(t);
        },
        child: Column(children: [
          Text(label, style: TextStyle(fontSize: 12, color: KivoraColors.textSecondary)),
          const SizedBox(height: 2),
          Text(value?.format(context) ?? 'Set time',
              style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
        ]),
      );
}
