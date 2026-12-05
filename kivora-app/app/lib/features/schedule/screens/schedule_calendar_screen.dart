import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Attendance calendar (M20): the member's attendance by day for a month,
/// plus the branch sessions and records for the selected day.
class ScheduleCalendarScreen extends StatefulWidget {
  const ScheduleCalendarScreen({super.key});

  @override
  State<ScheduleCalendarScreen> createState() => _ScheduleCalendarScreenState();
}

class _ScheduleCalendarScreenState extends State<ScheduleCalendarScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _selected = DateUtils.dateOnly(DateTime.now());
  List<AttendanceRecordModel>? _records;
  List<SessionItem> _sessions = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final branchId = KivoraService().currentBranchId;
    setState(() => _error = null);
    try {
      final from = _month;
      final to = DateTime(_month.year, _month.month + 1);
      final results = await Future.wait([
        KivoraService().fetchAttendance(mineOnly: true, limit: 500),
        if (branchId != null) BranchDataService().fetchSessions(branchId, from: from, to: to),
      ]);
      if (!mounted) return;
      setState(() {
        _records = (results[0] as List<AttendanceRecordModel>)
            .where((r) => !r.signInTime.toLocal().isBefore(from) && r.signInTime.toLocal().isBefore(to))
            .toList();
        _sessions = results.length > 1
            ? (results[1] as List<SessionItem>).where((s) => s.status != 'cancelled').toList()
            : const [];
      });
    } catch (e) {
      if (mounted) setState(() => _error = kErrorText(e, 'Could not load your calendar.'));
    }
  }

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      _selected = _month;
      _records = null;
    });
    _load();
  }

  static Color _colorFor(String status) => switch (status) {
        'present' => KivoraColors.success,
        'late' => KivoraColors.warning,
        'half_day' => KivoraColors.warning,
        'absent' => KivoraColors.error,
        _ => KivoraColors.textMuted,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Attendance Calendar',
          onBack: () => context.canPop() ? context.pop() : context.go('/member/home')),
      body: _error != null && _records == null
          ? KivoraErrorView(message: _error!, onRetry: _load)
          : _records == null
              ? const KivoraLoadingView()
              : RefreshIndicator(onRefresh: _load, child: _body()),
    );
  }

  Widget _body() {
    final records = _records!;
    final byDay = <DateTime, List<AttendanceRecordModel>>{};
    for (final r in records) {
      byDay.putIfAbsent(DateUtils.dateOnly(r.signInTime.toLocal()), () => []).add(r);
    }
    final sessionDays = _sessions.map((s) => DateUtils.dateOnly(s.startTime.toLocal())).toSet();
    final present = byDay.values.where((l) => l.any((r) => r.status == 'present' || r.status == 'late')).length;
    final absent = byDay.values.where((l) => l.every((r) => r.status == 'absent')).length;
    final halfDay = byDay.values.where((l) => l.any((r) => r.status == 'half_day')).length;

    final firstWeekday = _month.weekday; // Mon = 1
    final daysInMonth = DateUtils.getDaysInMonth(_month.year, _month.month);
    final cells = firstWeekday - 1 + daysInMonth;
    final dayRecords = byDay[_selected] ?? const [];
    final daySessions = _sessions.where((s) => DateUtils.isSameDay(s.startTime.toLocal(), _selected)).toList();

    return ListView(padding: const EdgeInsets.all(20), children: [
      KivoraCard(
        child: Column(children: [
          Row(children: [
            IconButton(
                tooltip: 'Previous month', onPressed: () => _shiftMonth(-1), icon: const Icon(Icons.chevron_left)),
            Expanded(
              child: Text(_monthLabel(_month),
                  textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            IconButton(tooltip: 'Next month', onPressed: () => _shiftMonth(1), icon: const Icon(Icons.chevron_right)),
          ]),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final d in const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'])
                Expanded(
                  child: Text(d,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: KivoraColors.textSecondary, fontWeight: FontWeight.w600)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, childAspectRatio: 1),
            itemCount: ((cells + 6) ~/ 7) * 7,
            itemBuilder: (context, i) {
              final dayNum = i - (firstWeekday - 1) + 1;
              if (dayNum < 1 || dayNum > daysInMonth) return const SizedBox.shrink();
              final date = DateTime(_month.year, _month.month, dayNum);
              final recs = byDay[date];
              final selected = DateUtils.isSameDay(date, _selected);
              final today = DateUtils.isSameDay(date, DateTime.now());
              final color = recs == null ? null : _colorFor(recs.first.status);
              return InkWell(
                customBorder: const CircleBorder(),
                onTap: () => setState(() => _selected = date),
                child: Container(
                  margin: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? KivoraColors.primary : color?.withOpacity(0.15),
                    border: today && !selected ? Border.all(color: KivoraColors.primary) : null,
                  ),
                  child: Stack(alignment: Alignment.center, children: [
                    Text('$dayNum',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: recs != null || selected ? FontWeight.bold : FontWeight.normal,
                            color: selected ? Colors.white : (color ?? KivoraColors.textPrimary))),
                    if (sessionDays.contains(date) && recs == null)
                      Positioned(
                        bottom: 4,
                        child: Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                              color: selected ? Colors.white : KivoraColors.textMuted, shape: BoxShape.circle),
                        ),
                      ),
                  ]),
                ),
              );
            },
          ),
        ]),
      ),
      const SizedBox(height: 16),
      Row(children: [
        _stat('$present', present == 1 ? 'Day Present' : 'Days Present', KivoraColors.success),
        const SizedBox(width: 10),
        _stat('$absent', absent == 1 ? 'Day Absent' : 'Days Absent', KivoraColors.error),
        const SizedBox(width: 10),
        _stat('$halfDay', 'Half Day', KivoraColors.warning),
      ]),
      const SizedBox(height: 20),
      Text(kFormatDate(_selected), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      if (dayRecords.isEmpty && daySessions.isEmpty)
        KivoraCard(
          child:
              Text(tr('No sessions or attendance on this day.'), style: TextStyle(color: KivoraColors.textSecondary)),
        ),
      for (final r in dayRecords)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => context.push('/member/attendance/records/${r.id}'),
            child: KivoraCard(
              child: Row(children: [
                Icon(Icons.how_to_reg, color: _colorFor(r.status)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.verificationMethod, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                        'In ${kFormatTime(r.signInTime.toLocal())}'
                        '${r.signOutTime != null ? ' · Out ${kFormatTime(r.signOutTime!.toLocal())}' : ''}',
                        style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                  ]),
                ),
                KivoraStatusPill(status: r.status),
              ]),
            ),
          ),
        ),
      for (final s in daySessions)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: s.classId == null ? null : () => context.push('/member/classes/${s.classId}'),
            child: KivoraCard(
              child: Row(children: [
                Icon(Icons.event, color: KivoraColors.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                        '${kFormatTime(s.startTime)} – ${kFormatTime(s.endTime)}${s.room != null ? ' · ${s.room}' : ''}',
                        style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                  ]),
                ),
                if (s.classId != null) Icon(Icons.chevron_right, color: KivoraColors.textMuted),
              ]),
            ),
          ),
        ),
      const SizedBox(height: 16),
      FilledButton.icon(
        style: FilledButton.styleFrom(
            backgroundColor: KivoraColors.primary, padding: const EdgeInsets.symmetric(vertical: 14)),
        onPressed: () => context.push('/member/attendance/history'),
        icon: const Icon(Icons.history),
        label: Text(tr('View Attendance History')),
      ),
    ]);
  }

  static String _monthLabel(DateTime m) => '${const [
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December'
      ][m.month - 1]} ${m.year}';

  Widget _stat(String value, String label, Color color) => Expanded(
        child: KivoraCard(
          child: Column(children: [
            Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: color)),
            const SizedBox(height: 2),
            Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: KivoraColors.textSecondary)),
          ]),
        ),
      );
}
