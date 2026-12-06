import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/verification_session_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// The verifications an admin scheduled for this member, with their result.
class MyVerificationsScreen extends StatefulWidget {
  const MyVerificationsScreen({super.key});
  @override
  State<MyVerificationsScreen> createState() => _MyVerificationsScreenState();
}

class _MyVerificationsScreenState extends State<MyVerificationsScreen> {
  late Future<List<MyVerification>> _future;

  @override
  void initState() {
    super.initState();
    _future = VerificationSessionService().mine();
    BranchDataService().addListener(_onChange);
  }

  @override
  void dispose() {
    BranchDataService().removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() => _future = VerificationSessionService().mine());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('My verifications'),
          onBack: () => context.canPop() ? context.pop() : context.go('/member/home')),
      body: FutureBuilder<List<MyVerification>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) return KivoraErrorView(message: kErrorText(snap.error!), onRetry: _onChange);
          if (!snap.hasData) return const KivoraLoadingView();
          final list = snap.data!;
          if (list.isEmpty) {
            return const KivoraEmptyView(
              icon: Icons.event_available_outlined,
              title: 'No verifications scheduled for you',
              message: 'When an admin schedules one, it appears here and you get a notification.',
            );
          }
          return RefreshIndicator(
            onRefresh: () async => _onChange(),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final v = list[i];
                final s = v.session;
                final done = v.verificationStatus != null;
                return KivoraCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Text(s.title,
                            style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
                      ),
                      KivoraStatusPill(
                        status: done ? v.verificationStatus! : (s.status == 'cancelled' ? 'cancelled' : 'scheduled'),
                        label: tr(done
                            ? (v.verificationStatus == 'passed' ? 'Verified' : 'Needs review')
                            : switch (s.status) {
                                'open' => 'Open now',
                                'closed' => 'Missed',
                                'cancelled' => 'Cancelled',
                                _ => 'Scheduled',
                              }),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Text('${kFormatDateTime(s.startsAt)} – ${kFormatTime(s.endsAt)}',
                        style: TextStyle(color: KivoraColors.textSecondary, fontSize: 13)),
                    if ((s.notes ?? '').isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(s.notes!, style: TextStyle(color: KivoraColors.textSecondary)),
                    ],
                    if (s.status == 'open' && !done) ...[
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: () => context.push('/member/attendance/check-in'),
                        icon: const Icon(Icons.fingerprint),
                        label: Text(tr('Verify now')),
                      ),
                    ],
                  ]),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
