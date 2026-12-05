import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';
import '../widgets/review_tabs.dart';

/// Manager: review members' attendance correction requests for the branch.
class ManagerCorrectionsScreen extends StatelessWidget {
  const ManagerCorrectionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = BranchDataService();
    return ReviewTabsScaffold<CorrectionRequestItem>(
      title: 'Attendance Corrections',
      refreshOn: data,
      load: data.fetchBranchCorrections,
      tabs: [
        ReviewTab<CorrectionRequestItem>(
          label: 'Pending',
          include: (c) => c.status == 'pending',
          emptyTitle: 'No pending corrections',
          emptyMessage: 'Missed check-out and time corrections from members appear here.',
        ),
        ReviewTab<CorrectionRequestItem>(
          label: 'History',
          include: (c) => c.status != 'pending',
          emptyTitle: 'No decisions yet',
        ),
      ],
      itemBuilder: (context, c, reload) => _correctionCard(c, data, reload),
    );
  }

  Widget _correctionCard(CorrectionRequestItem c, BranchDataService data, Future<void> Function() reload) {
    String t(DateTime? d) => d == null ? '—' : kFormatTime(d);
    return KivoraCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        RequesterHeader(
          name: c.member.name,
          subtitle:
              'Correction · ${c.originalCheckIn == null ? kRelative(c.createdAt) : kFormatShortDate(c.originalCheckIn!)}',
          status: c.status,
        ),
        const SizedBox(height: 12),
        KivoraInfoRow(
            icon: Icons.login,
            label: 'Check-in',
            value:
                c.proposedCheckIn == null ? t(c.originalCheckIn) : '${t(c.originalCheckIn)} → ${t(c.proposedCheckIn)}'),
        KivoraInfoRow(
            icon: Icons.logout,
            label: 'Check-out',
            value: c.proposedCheckOut == null
                ? t(c.originalCheckOut)
                : '${t(c.originalCheckOut)} → ${t(c.proposedCheckOut)}'),
        Text('Reason: ${c.reason}'),
        if (c.decisionReason != null && c.decisionReason!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('Note: ${c.decisionReason}', style: TextStyle(color: KivoraColors.textSecondary)),
        ],
        if (c.status == 'pending') ...[
          const SizedBox(height: 8),
          Text(tr('Approving updates the record; the original times are kept in its history.'),
              style: TextStyle(fontSize: 12, color: KivoraColors.textSecondary)),
          const SizedBox(height: 8),
          DecisionButtons(
            subject: 'this correction',
            onDecide: (d, note) => data.reviewCorrection(c.id, d, reason: note),
            onDone: reload,
          ),
        ],
      ]),
    );
  }
}
