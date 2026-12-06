import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';
import 'report_detail_screen.dart';

/// Manager: branch attendance figures for a chosen period, links to the
/// detailed reports, and a CSV export of the period's attendance records.
class ManagerReportsScreen extends StatefulWidget {
  const ManagerReportsScreen({super.key});

  @override
  State<ManagerReportsScreen> createState() => _ManagerReportsScreenState();
}

class _ManagerReportsScreenState extends State<ManagerReportsScreen> {
  final _data = BranchDataService();
  int _period = 2; // Today, 7 days, This month, Custom
  DateTimeRange? _custom;
  late Future<BranchStats> _stats;
  bool _exporting = false;

  String? get _branchId => KivoraService().currentBranchId;

  DateTimeRange get _range {
    final today = DateUtils.dateOnly(DateTime.now());
    final tomorrow = today.add(const Duration(days: 1));
    return switch (_period) {
      0 => DateTimeRange(start: today, end: tomorrow),
      1 => DateTimeRange(start: today.subtract(const Duration(days: 6)), end: tomorrow),
      3 when _custom != null => DateTimeRange(start: _custom!.start, end: _custom!.end.add(const Duration(days: 1))),
      _ => DateTimeRange(start: DateTime(today.year, today.month), end: tomorrow),
    };
  }

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    final b = _branchId;
    if (b == null) return;
    final r = _range;
    _stats = _data.fetchBranchStats(b, from: r.start, to: r.end);
  }

  Future<void> _pickCustom() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _custom,
    );
    if (picked == null) return;
    setState(() {
      _custom = picked;
      _period = 3;
      _reload();
    });
  }

  Future<void> _exportCsv() async {
    final b = _branchId;
    if (b == null) return;
    setState(() => _exporting = true);
    try {
      final r = _range;
      final records = (await KivoraService().fetchAttendance(branchId: b, limit: 5000))
          .where((x) => !x.signInTime.isBefore(r.start) && x.signInTime.isBefore(r.end))
          .toList();
      String esc(String v) => '"${v.replaceAll('"', '""')}"';
      final lines = [
        'member,email,session,check_in,check_out,status,verification',
        for (final x in records)
          [
            esc(x.memberName),
            esc(x.memberEmail),
            esc(x.verificationMethod),
            x.signInTime.toLocal().toIso8601String(),
            x.signOutTime?.toLocal().toIso8601String() ?? '',
            x.status,
            x.verificationStatus,
          ].join(','),
      ];
      await Clipboard.setData(ClipboardData(text: lines.join('\n')));
      if (mounted) {
        showKivoraSnack(
            context, 'Copied ${records.length} record${records.length == 1 ? '' : 's'} as CSV to the clipboard.');
      }
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e, 'Could not export the records.'), error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final branchId = _branchId;
    final r = _range;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Reports',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/dashboard'),
          actions: [
            if (branchId != null)
              IconButton(
                tooltip: 'Export CSV',
                onPressed: _exporting ? null : _exportCsv,
                icon: const Icon(Icons.download_outlined),
              ),
          ]),
      body: branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch selected')
          : ListView(padding: const EdgeInsets.all(20), children: [
              KivoraFilterBar(
                labels: const ['Today', 'Last 7 days', 'This month', 'Custom'],
                selected: _period,
                onSelected: (i) {
                  if (i == 3) {
                    _pickCustom();
                  } else {
                    setState(() {
                      _period = i;
                      _reload();
                    });
                  }
                },
              ),
              const SizedBox(height: 6),
              Text('${kFormatDate(r.start)} – ${kFormatDate(r.end.subtract(const Duration(days: 1)))}',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
              const SizedBox(height: 12),
              FutureBuilder<BranchStats>(
                future: _stats,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Padding(padding: EdgeInsets.all(40), child: KivoraLoadingView());
                  }
                  if (snap.hasError) {
                    return KivoraErrorView(message: kErrorText(snap.error!), onRetry: () => setState(_reload));
                  }
                  final s = snap.data!;
                  String pct(double? v) => v == null ? '—' : '${(v * 100).round()}%';
                  final avg = s.records == 0 ? null : s.totalDurationSeconds ~/ s.records;
                  return GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.7,
                    children: [
                      _tile('Attendance Rate', pct(s.participationRate), 'active members who attended',
                          KivoraColors.primary, _detail(ReportMetric.attendanceRate)),
                      _tile('Total Members', '${s.activeMembers}', 'active in this branch', KivoraColors.textPrimary,
                          '/manager/members'),
                      _tile('Late Arrivals', '${s.late}', 'of ${s.records} check-ins', KivoraColors.warning,
                          _detail(ReportMetric.late)),
                      _tile('Total Records', '${s.records}', '${s.uniqueAttendees} different people',
                          KivoraColors.textPrimary, _detail(ReportMetric.records)),
                      _tile('On Time', pct(s.onTimeRate), 'of check-ins', KivoraColors.success,
                          _detail(ReportMetric.onTime)),
                      _tile('Needs Review', '${s.needsReview}', '${s.failedVerifications} failed checks',
                          KivoraColors.error, _detail(ReportMetric.needsReview)),
                      _tile('Sessions', '${s.sessions}', 'scheduled in period', KivoraColors.textPrimary,
                          _detail(ReportMetric.sessions)),
                      _tile('Avg. Duration', avg == null || avg == 0 ? '—' : kFormatDuration(avg), 'per record',
                          KivoraColors.textPrimary, _detail(ReportMetric.duration)),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),
              Text(tr('Reports'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              KivoraCard(
                child: Column(children: [
                  _link(Icons.assignment_outlined, 'Attendance Report', () => context.push('/manager/attendance/logs')),
                  _link(Icons.people_outline, 'Member Report', () => context.push('/manager/members/overview')),
                  _link(
                      Icons.edit_calendar_outlined, 'Corrections', () => context.push('/manager/requests/corrections')),
                  _link(Icons.tune, 'Custom Report', _pickCustom),
                ]),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _exporting ? null : _exportCsv,
                icon: const Icon(Icons.table_view_outlined),
                label: Text(_exporting ? 'Preparing…' : 'Copy attendance as CSV'),
              ),
            ]),
    );
  }

  String _detail(ReportMetric m) => ReportDetailScreen.route(m, _range);

  Widget _tile(String label, String value, String hint, Color color, String route) => InkWell(
        key: Key('report-tile-$label'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push(route),
        child: KivoraCard(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(label,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
                const SizedBox(height: 4),
                Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color)),
                Text(hint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: KivoraColors.textMuted)),
              ]),
        ),
      );

  Widget _link(IconData icon, String title, VoidCallback onTap) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: KivoraColors.primary),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        trailing: Icon(Icons.chevron_right, color: KivoraColors.textMuted),
        onTap: onTap,
      );
}
