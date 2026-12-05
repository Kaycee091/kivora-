import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// One attendance record with its verification factors and change history.
class AttendanceRecordDetailScreen extends StatefulWidget {
  final String recordId;
  const AttendanceRecordDetailScreen({super.key, required this.recordId});

  @override
  State<AttendanceRecordDetailScreen> createState() => _AttendanceRecordDetailScreenState();
}

class _AttendanceRecordDetailScreenState extends State<AttendanceRecordDetailScreen> {
  late Future<AttendanceDetail?> _future;

  @override
  void initState() {
    super.initState();
    _future = BranchDataService().fetchAttendanceDetail(widget.recordId);
  }

  void _reload() => setState(() => _future = BranchDataService().fetchAttendanceDetail(widget.recordId));

  static const _factorLabels = {'biometric': 'Fingerprint', 'gps': 'Location (GPS)', 'network': 'Branch Wi-Fi'};
  static const _eventLabels = {
    'check_in': 'Checked in',
    'check_out': 'Checked out',
    'correction_applied': 'Correction applied',
    'status_change': 'Status changed',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Record Details',
          onBack: () => context.canPop() ? context.pop() : context.go('/member/attendance/history')),
      body: FutureBuilder<AttendanceDetail?>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const KivoraLoadingView();
          if (snap.hasError) return KivoraErrorView(message: kErrorText(snap.error!), onRetry: _reload);
          final d = snap.data;
          if (d == null) {
            return const KivoraEmptyView(
              icon: Icons.search_off,
              title: 'Record not found',
              message: 'It may have been removed, or you may not have access to it.',
            );
          }
          final isMine = d.member.id == KivoraService().currentUserId;
          final dur = d.durationSeconds != null
              ? Duration(seconds: d.durationSeconds!)
              : (d.checkIn != null && d.checkOut != null ? d.checkOut!.difference(d.checkIn!) : null);
          return ListView(padding: const EdgeInsets.all(20), children: [
            KivoraCard(
              child: Column(children: [
                Center(child: KivoraStatusPill(status: d.status)),
                const SizedBox(height: 16),
                if (!isMine) KivoraInfoRow(icon: Icons.person_outline, label: 'Member', value: d.member.name),
                KivoraInfoRow(
                    icon: Icons.calendar_today_outlined,
                    label: 'Date',
                    value: d.checkIn == null ? '—' : kFormatDate(d.checkIn!)),
                KivoraInfoRow(icon: Icons.class_outlined, label: 'Session', value: d.sessionTitle),
                KivoraInfoRow(
                    icon: Icons.login_outlined,
                    label: 'Check-in',
                    value: d.checkIn == null ? '—' : kFormatTime(d.checkIn!)),
                KivoraInfoRow(
                    icon: Icons.logout_outlined,
                    label: 'Check-out',
                    value: d.checkOut == null ? 'Not checked out' : kFormatTime(d.checkOut!)),
                KivoraInfoRow(
                    icon: Icons.timelapse_outlined,
                    label: 'Duration',
                    value: dur == null ? '—' : kFormatDuration(dur.inSeconds)),
                if (d.branchName != null)
                  KivoraInfoRow(icon: Icons.apartment_outlined, label: 'Branch', value: d.branchName!),
                KivoraInfoRow(
                    icon: Icons.verified_user_outlined,
                    label: 'Verification',
                    value: KivoraStatusPill.labelFor(d.verificationStatus)),
                if (d.notes != null && d.notes!.isNotEmpty)
                  KivoraInfoRow(icon: Icons.notes_outlined, label: 'Notes', value: d.notes!),
              ]),
            ),
            const SizedBox(height: 16),
            Text(tr('Verification'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 8),
            KivoraCard(
              key: const Key('record-verified-member'),
              child: Row(children: [
                KivoraAvatar(name: d.member.name, imageUrl: d.member.avatarRef, radius: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(d.member.name, style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
                    Text(d.memberId != null ? 'Member ID ${d.memberId}' : 'Member ID not available',
                        style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                  ]),
                ),
                KivoraStatusPill(status: d.verificationStatus),
              ]),
            ),
            const SizedBox(height: 8),
            if (d.verifications.isEmpty)
              KivoraCard(
                child: Text(tr('No verification details were stored for this record.'),
                    style: TextStyle(color: KivoraColors.textSecondary)),
              )
            else
              for (final v in d.verifications)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: KivoraCard(
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(_factorLabels[v.factor] ?? v.factor,
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                          if (v.failureReason != null && v.failureReason!.isNotEmpty)
                            Text(v.failureReason!, style: TextStyle(fontSize: 12, color: KivoraColors.textSecondary)),
                        ]),
                      ),
                      KivoraStatusPill(status: v.result),
                    ]),
                  ),
                ),
            if (d.events.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(tr('History'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              const SizedBox(height: 8),
              KivoraCard(
                child: Column(children: [
                  for (final e in d.events)
                    KivoraInfoRow(
                        icon: Icons.history, label: _eventLabels[e.type] ?? e.type, value: kFormatDateTime(e.at)),
                ]),
              ),
            ],
            if (isMine) ...[
              const SizedBox(height: 20),
              TextButton.icon(
                onPressed: () => context.push('/member/requests/correction/new', extra: {'recordId': d.id}),
                icon: const Icon(Icons.help_outline, size: 18),
                label: Text(tr('Something wrong with this record? Request a correction')),
              ),
            ],
          ]);
        },
      ),
    );
  }
}
