import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// What a Reports box opens: the records behind that number, for the same
/// period. Uses the same rules as the numbers on the Reports page.
enum ReportMetric {
  attendanceRate('attendance', 'Who attended'),
  records('records', 'All check-ins'),
  late('late', 'Late arrivals'),
  onTime('on-time', 'On-time check-ins'),
  needsReview('review', 'Needs review'),
  sessions('sessions', 'Sessions'),
  duration('duration', 'Time spent');

  const ReportMetric(this.slug, this.title);
  final String slug;
  final String title;

  static ReportMetric? fromSlug(String? s) => values.where((m) => m.slug == s).firstOrNull;
}

class ReportDetailScreen extends StatefulWidget {
  const ReportDetailScreen({super.key, required this.metric, required this.from, required this.to});
  final ReportMetric metric;
  final DateTime from;
  final DateTime to; // exclusive

  /// `/manager/reports/detail?metric=late&from=2026-12-01&to=2026-12-06`
  static Widget fromQuery(Map<String, String> q) {
    final today = DateUtils.dateOnly(DateTime.now());
    final from = DateTime.tryParse(q['from'] ?? '') ?? today;
    final to = DateTime.tryParse(q['to'] ?? '') ?? today.add(const Duration(days: 1));
    return ReportDetailScreen(
      metric: ReportMetric.fromSlug(q['metric']) ?? ReportMetric.records,
      from: from,
      to: to.isAfter(from) ? to : from.add(const Duration(days: 1)),
    );
  }

  static String route(ReportMetric m, DateTimeRange r) =>
      '/manager/reports/detail?metric=${m.slug}&from=${_d(r.start)}&to=${_d(r.end)}';
  static String _d(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  State<ReportDetailScreen> createState() => _ReportDetailScreenState();
}

class _ReportDetailScreenState extends State<ReportDetailScreen> {
  Future<List<ReportRecord>>? _records;
  Future<List<SessionItem>>? _sessions;

  @override
  void initState() {
    super.initState();
    _load();
    BranchDataService().addListener(_onChange);
  }

  @override
  void dispose() {
    BranchDataService().removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    final t = BranchDataService().lastChangedTopics;
    if (mounted && (t.contains('attendance') || t.contains('schedule'))) setState(_load);
  }

  void _load() {
    final b = KivoraService().currentBranchId;
    if (b == null) return;
    if (widget.metric == ReportMetric.sessions) {
      _sessions = BranchDataService()
          .fetchSessions(b, from: widget.from, to: widget.to)
          .then((l) => l.where((s) => s.status != 'cancelled').toList());
    } else {
      _records = BranchDataService().fetchReportRecords(b, from: widget.from, to: widget.to);
    }
  }

  String get _period {
    final last = widget.to.subtract(const Duration(days: 1));
    return DateUtils.isSameDay(widget.from, last)
        ? kFormatDate(widget.from)
        : '${kFormatDate(widget.from)} – ${kFormatDate(last)}';
  }

  List<ReportRecord> _filter(List<ReportRecord> all) => switch (widget.metric) {
        ReportMetric.late => all.where((r) => r.status == 'late').toList(),
        ReportMetric.onTime => all.where((r) => r.status == 'present').toList(),
        ReportMetric.needsReview => all.where((r) => r.needsReview || r.failed).toList(),
        ReportMetric.duration => (all.where((r) => (r.durationSeconds ?? 0) > 0).toList()
          ..sort((a, b) => b.durationSeconds!.compareTo(a.durationSeconds!))),
        _ => all,
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr(widget.metric.title),
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/reports')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(children: [
            Icon(Icons.date_range, size: 18, color: KivoraColors.textMuted),
            const SizedBox(width: 6),
            Expanded(
              child:
                  Text(_period, key: const Key('report-period'), style: TextStyle(color: KivoraColors.textSecondary)),
            ),
          ]),
        ),
        Expanded(child: widget.metric == ReportMetric.sessions ? _sessionList() : _recordList()),
      ]),
    );
  }

  Widget _recordList() => FutureBuilder<List<ReportRecord>>(
        future: _records,
        builder: (context, snap) {
          if (snap.hasError) return KivoraErrorView(message: kErrorText(snap.error!), onRetry: () => setState(_load));
          if (!snap.hasData) return const KivoraLoadingView();
          final list = _filter(snap.data!);
          if (widget.metric == ReportMetric.attendanceRate) return _attendees(list);
          if (list.isEmpty) {
            return const KivoraEmptyView(icon: Icons.inbox_outlined, title: 'Nothing in this period');
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            itemCount: list.length + 1,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              if (i == 0) return _count('${list.length} ${list.length == 1 ? tr('record') : tr('records')}');
              final r = list[i - 1];
              return _recordTile(r);
            },
          );
        },
      );

  /// Attendance rate: one row per person who attended, with how often.
  Widget _attendees(List<ReportRecord> list) {
    final byUser = <String, List<ReportRecord>>{};
    for (final r in list) {
      (byUser[r.userId] ??= []).add(r);
    }
    final people = byUser.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
    if (people.isEmpty) {
      return const KivoraEmptyView(icon: Icons.people_outline, title: 'Nobody checked in in this period');
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: people.length + 1,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        if (i == 0) return _count('${people.length} ${people.length == 1 ? tr('person') : tr('people')}');
        final e = people[i - 1];
        final first = e.value.first;
        return KivoraCard(
          padding: EdgeInsets.zero,
          child: ListTile(
            key: Key('report-person-${e.key}'),
            leading: KivoraAvatar(name: first.name, imageUrl: first.avatarUrl, radius: 18),
            title: Text(first.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('${tr('Last check-in')} ${kFormatDateTime(first.checkIn)}'),
            trailing:
                Text('${e.value.length}×', style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.primary)),
            onTap: () => context.push('/manager/members/${e.key}'),
          ),
        );
      },
    );
  }

  Widget _recordTile(ReportRecord r) {
    final dur = r.durationSeconds;
    final detail = [
      kFormatDateTime(r.checkIn),
      if (widget.metric == ReportMetric.duration && dur != null) kFormatDuration(dur),
    ].join(' · ');
    return KivoraCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        key: Key('report-record-${r.id}'),
        leading: KivoraAvatar(name: r.name, imageUrl: r.avatarUrl, radius: 18),
        title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(detail),
        trailing: KivoraStatusPill(
          status: r.failed ? 'failed' : (r.needsReview ? 'needs_review' : r.status),
          label: tr(r.failed
              ? 'Failed'
              : r.needsReview
                  ? 'Needs review'
                  : switch (r.status) {
                      'late' => 'Late',
                      'present' => 'On time',
                      _ => r.status.isEmpty ? 'Recorded' : r.status,
                    }),
        ),
        onTap: () => context.push('/manager/members/${r.userId}'),
      ),
    );
  }

  Widget _sessionList() => FutureBuilder<List<SessionItem>>(
        future: _sessions,
        builder: (context, snap) {
          if (snap.hasError) return KivoraErrorView(message: kErrorText(snap.error!), onRetry: () => setState(_load));
          if (!snap.hasData) return const KivoraLoadingView();
          final list = snap.data!;
          if (list.isEmpty) {
            return const KivoraEmptyView(icon: Icons.event_busy_outlined, title: 'No sessions in this period');
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            itemCount: list.length + 1,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              if (i == 0) return _count('${list.length} ${list.length == 1 ? tr('session') : tr('sessions')}');
              final s = list[i - 1];
              return KivoraCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  key: Key('report-session-${s.id}'),
                  leading: Icon(Icons.event_outlined, color: KivoraColors.primary),
                  title: Text(s.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text([
                    '${kFormatDateTime(s.startTime)} – ${kFormatTime(s.endTime)}',
                    if ((s.className ?? '').isNotEmpty) s.className!,
                  ].join(' · ')),
                  onTap: () => context.push('/manager/schedules'),
                ),
              );
            },
          );
        },
      );

  Widget _count(String text) => Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Text(text, style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
      );
}
