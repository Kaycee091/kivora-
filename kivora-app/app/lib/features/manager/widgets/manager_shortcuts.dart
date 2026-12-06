import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/branch_header.dart';
import '../../../core/widgets/kivora_states.dart';

/// Dashboard sections: work waiting for the manager (live counts) and links
/// to the branch's operational screens.
class ManagerShortcuts extends StatefulWidget {
  final String branchId;
  const ManagerShortcuts({super.key, required this.branchId});

  @override
  State<ManagerShortcuts> createState() => _ManagerShortcutsState();
}

class _ManagerShortcutsState extends State<ManagerShortcuts> {
  final _data = BranchDataService();
  late Future<BranchStats> _stats;

  @override
  void initState() {
    super.initState();
    _load();
    _data.addListener(_onChange);
  }

  @override
  void didUpdateWidget(covariant ManagerShortcuts old) {
    super.didUpdateWidget(old);
    if (old.branchId != widget.branchId) _load();
  }

  @override
  void dispose() {
    _data.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(_load);
  }

  void _load() {
    final today = DateUtils.dateOnly(DateTime.now());
    _stats = _data.fetchBranchStats(widget.branchId, from: today, to: today.add(const Duration(days: 1)));
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr('Needs attention'),
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
      const SizedBox(height: 10),
      FutureBuilder<BranchStats>(
        future: _stats,
        builder: (context, snap) {
          final s = snap.data;
          if (snap.hasError) {
            return Text(kErrorText(snap.error!), style: TextStyle(color: KivoraColors.error, fontSize: 12.5));
          }
          final items = [
            ('Membership', s?.pendingMembership, Icons.how_to_reg_outlined, '/manager/requests/membership'),
            ('Corrections', s?.pendingCorrections, Icons.edit_calendar_outlined, '/manager/requests/corrections'),
            ('Needs review', s?.needsReview, Icons.report_gmailerrorred_outlined, '/manager/logs/verification'),
          ];
          return Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (label, count, icon, route) in items)
              ActionChip(
                avatar: Icon(icon, size: 18, color: (count ?? 0) > 0 ? KivoraColors.primary : KivoraColors.textMuted),
                label: Text(count == null ? label : '$label  $count'),
                labelStyle: TextStyle(
                    fontWeight: (count ?? 0) > 0 ? FontWeight.bold : FontWeight.normal,
                    color: KivoraColors.textPrimary),
                backgroundColor: (count ?? 0) > 0 ? KivoraColors.primarySubtle : KivoraColors.surface,
                onPressed: () => context.push(route),
              ),
          ]);
        },
      ),
      const SizedBox(height: 24),
      Text(tr('Branch operations'),
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
      const SizedBox(height: 10),
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.05,
        children: [
          _op(context, Icons.insights_outlined, 'Today', '/manager/attendance/overview'),
          _op(context, Icons.calendar_month_outlined, 'Schedules', '/manager/schedules'),
          _op(context, Icons.campaign_outlined, 'Announce', '/manager/announcements/new'),
          // Same destinations as the message icon at the top of the dashboard.
          _op(context, Icons.forum_outlined, 'Messages', null, onTap: () => showMessagesMenu(context, manager: true)),
          _op(context, Icons.bar_chart_outlined, 'Reports', '/manager/reports'),
          _op(context, Icons.verified_user_outlined, 'Verification', '/manager/logs/verification'),
          _op(context, Icons.history, 'Audit history', '/manager/logs/audit'),
        ],
      ),
      const SizedBox(height: 12),
      // Scheduled verification sessions (directly under the operation boxes).
      Material(
        color: KivoraColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: const Key('verification-sessions-box'),
          borderRadius: BorderRadius.circular(16),
          onTap: () => context.push('/manager/verification-sessions'),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: KivoraColors.border),
            ),
            child: Row(children: [
              Icon(Icons.event_available_outlined, color: KivoraColors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr('Verification sessions'),
                      style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
                  const SizedBox(height: 2),
                  Text(tr('Schedule verifications, choose members and see results'),
                      style: TextStyle(fontSize: 12, color: KivoraColors.textSecondary)),
                ]),
              ),
              Icon(Icons.chevron_right, color: KivoraColors.textMuted),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _op(BuildContext context, IconData icon, String label, String? route, {VoidCallback? onTap}) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap ?? () => context.push(route!),
        child: Container(
          decoration: BoxDecoration(
            color: KivoraColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: KivoraColors.border),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: KivoraColors.primary),
            const SizedBox(height: 6),
            Text(tr(label),
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ]),
        ),
      );
}
