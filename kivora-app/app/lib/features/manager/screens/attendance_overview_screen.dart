import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Manager: today's attendance for the branch at a glance.
class AttendanceOverviewScreen extends StatefulWidget {
  const AttendanceOverviewScreen({super.key});

  @override
  State<AttendanceOverviewScreen> createState() => _AttendanceOverviewScreenState();
}

class _AttendanceOverviewScreenState extends State<AttendanceOverviewScreen> {
  DateTime _day = DateUtils.dateOnly(DateTime.now());
  Future<BranchStats>? _stats;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final b = KivoraService().currentBranchId;
    if (b == null) return;
    _stats = BranchDataService().fetchBranchStats(b, from: _day, to: _day.add(const Duration(days: 1)));
  }

  void _shift(int days) => setState(() {
        _day = _day.add(Duration(days: days));
        _load();
      });

  @override
  Widget build(BuildContext context) {
    final isToday = DateUtils.isSameDay(_day, DateTime.now());
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Attendance Overview',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/dashboard')),
      body: _stats == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch selected')
          : RefreshIndicator(
              onRefresh: () async {
                setState(_load);
                await _stats;
              },
              child: ListView(padding: const EdgeInsets.all(20), children: [
                Row(children: [
                  IconButton(
                      tooltip: 'Previous day', onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
                  Expanded(
                    child: Text(isToday ? 'Today, ${kFormatDate(_day)}' : kFormatDate(_day),
                        textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  IconButton(
                    tooltip: 'Next day',
                    onPressed: isToday ? null : () => _shift(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ]),
                const SizedBox(height: 12),
                FutureBuilder<BranchStats>(
                  future: _stats,
                  builder: (context, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const Padding(padding: EdgeInsets.all(40), child: KivoraLoadingView());
                    }
                    if (snap.hasError) {
                      return KivoraErrorView(message: kErrorText(snap.error!), onRetry: () => setState(_load));
                    }
                    final s = snap.data!;
                    final notIn = (s.activeMembers - s.uniqueAttendees).clamp(0, s.activeMembers);
                    final rate = s.participationRate ?? 0;
                    return Column(children: [
                      KivoraCard(
                        child: Column(children: [
                          Text('${(rate * 100).round()}%',
                              style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: KivoraColors.primary)),
                          Text('${s.uniqueAttendees} of ${s.activeMembers} active members checked in',
                              style: TextStyle(color: KivoraColors.textSecondary)),
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: rate,
                              minHeight: 10,
                              backgroundColor: KivoraColors.primarySubtle,
                              color: KivoraColors.primary,
                            ),
                          ),
                        ]),
                      ),
                      const SizedBox(height: 12),
                      Row(children: [
                        _stat('${s.present}', 'On time', KivoraColors.success),
                        const SizedBox(width: 10),
                        _stat('${s.late}', 'Late', KivoraColors.warning),
                        const SizedBox(width: 10),
                        _stat('$notIn', 'Not checked in', KivoraColors.error),
                      ]),
                      const SizedBox(height: 10),
                      Row(children: [
                        _stat('${s.needsReview}', 'Needs review', KivoraColors.warning),
                        const SizedBox(width: 10),
                        _stat('${s.sessions}', 'Sessions', KivoraColors.textPrimary),
                        const SizedBox(width: 10),
                        _stat('${s.pendingCorrections}', 'Corrections', KivoraColors.textPrimary),
                      ]),
                    ]);
                  },
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: KivoraColors.primary, padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: () => context.push('/manager/attendance/logs'),
                  icon: const Icon(Icons.list_alt),
                  label: Text(tr('View attendance logs')),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => context.push('/manager/logs/verification'),
                  icon: const Icon(Icons.verified_user_outlined),
                  label: Text(tr('Verification logs')),
                ),
              ]),
            ),
    );
  }

  Widget _stat(String value, String label, Color color) => Expanded(
        child: KivoraCard(
          child: Column(children: [
            Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color)),
            const SizedBox(height: 2),
            Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: KivoraColors.textSecondary)),
          ]),
        ),
      );
}
