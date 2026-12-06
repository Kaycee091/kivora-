import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/verification_session_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Status pill of a check-in session as a member sees it.
({String status, String label}) checkInPill(CheckInState state, {bool checkedIn = false}) {
  if (checkedIn && state != CheckInState.cancelled) return (status: 'approved', label: 'Checked In');
  return switch (state) {
    CheckInState.upcoming => (status: 'upcoming', label: 'Upcoming'),
    CheckInState.active => (status: 'active', label: 'Active'),
    CheckInState.expired => (status: 'expired', label: 'Ended'),
    CheckInState.cancelled => (status: 'cancelled', label: 'Cancelled'),
  };
}

/// "12 min left", "Starts in 2 h 5 min".
String checkInCountdown(Duration d) {
  if (d.isNegative) d = Duration.zero;
  if (d.inDays >= 1) return '${d.inDays} d ${d.inHours % 24} h';
  if (d.inHours >= 1) return '${d.inHours} h ${d.inMinutes % 60} min';
  if (d.inMinutes >= 1) return '${d.inMinutes} min';
  return '${d.inSeconds} s';
}

/// The member's Check-In page: the sessions their branch admin published,
/// grouped as Active, Upcoming and Past. Check In is only offered while a
/// session is active; the page re-checks every second, so the button goes
/// away at the end time even if nobody touches the screen. The database makes
/// the final decision when the member checks in.
class MyVerificationsScreen extends StatefulWidget {
  const MyVerificationsScreen({super.key});
  @override
  State<MyVerificationsScreen> createState() => _MyVerificationsScreenState();
}

class _MyVerificationsScreenState extends State<MyVerificationsScreen> {
  late Future<List<MyCheckIn>> _future;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _future = _load();
    BranchDataService().addListener(_onChange);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    BranchDataService().removeListener(_onChange);
    super.dispose();
  }

  Future<List<MyCheckIn>> _load() => VerificationSessionService().mine(branchId: KivoraService().currentBranchId);

  void _onChange() {
    if (mounted) setState(() => _future = _load());
  }

  Future<void> _open(MyCheckIn c, String action) async {
    await context.push('/member/attendance/check-in',
        extra: CheckInTarget(sessionId: c.session.id, title: c.session.title, endsAt: c.session.endsAt, action: action));
    _onChange();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Check-In'),
          onBack: () => context.canPop() ? context.pop() : context.go('/member/home')),
      body: FutureBuilder<List<MyCheckIn>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) return KivoraErrorView(message: kErrorText(snap.error!), onRetry: _onChange);
          if (!snap.hasData) return const KivoraLoadingView();
          final now = CheckInClock.now();
          final all = snap.data!;
          final active = all.where((c) => c.session.stateAt(now) == CheckInState.active).toList();
          final upcoming = all.where((c) => c.session.stateAt(now) == CheckInState.upcoming).toList();
          final past = all
              .where((c) => const {CheckInState.expired, CheckInState.cancelled}.contains(c.session.stateAt(now)))
              .toList()
            ..sort((a, b) => b.session.startsAt.compareTo(a.session.startsAt));
          return RefreshIndicator(
            onRefresh: () async => _onChange(),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (all.isEmpty)
                  const SizedBox(
                    height: 420,
                    child: KivoraEmptyView(
                      icon: Icons.event_available_outlined,
                      title: 'No check-in sessions yet',
                      message: 'When your branch admin publishes a check-in session, it appears here and you get a '
                          'notification. You can check in only while a session is active.',
                    ),
                  )
                else ...[
                  _Section(title: 'Active', empty: 'No session is open right now.', items: active, now: now, onOpen: _open),
                  _Section(title: 'Upcoming', empty: 'Nothing scheduled.', items: upcoming, now: now, onOpen: _open),
                  _Section(title: 'Past', empty: 'No past sessions.', items: past, now: now, onOpen: _open),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String empty;
  final List<MyCheckIn> items;
  final DateTime now;
  final Future<void> Function(MyCheckIn, String action) onOpen;
  const _Section({required this.title, required this.empty, required this.items, required this.now, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${tr(title)}${items.isEmpty ? '' : ' (${items.length})'}',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: KivoraColors.textPrimary)),
        const SizedBox(height: 8),
        if (items.isEmpty)
          Text(tr(empty), style: TextStyle(color: KivoraColors.textMuted, fontSize: 13))
        else
          for (final c in items)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: _CheckInCard(c: c, now: now, onOpen: onOpen)),
      ]),
    );
  }
}

class _CheckInCard extends StatelessWidget {
  final MyCheckIn c;
  final DateTime now;
  final Future<void> Function(MyCheckIn, String action) onOpen;
  const _CheckInCard({required this.c, required this.now, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final s = c.session;
    final state = s.stateAt(now);
    final pill = checkInPill(state, checkedIn: c.checkedIn);
    return KivoraCard(
      key: Key('check-in-${s.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(s.title, style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
          ),
          KivoraStatusPill(status: pill.status, label: tr(pill.label)),
        ]),
        const SizedBox(height: 6),
        Text(kFormatDate(s.startsAt), style: TextStyle(color: KivoraColors.textSecondary, fontSize: 13)),
        Text('${tr('Starts')} ${kFormatTime(s.startsAt)} · ${tr('Ends')} ${kFormatTime(s.endsAt)}',
            style: TextStyle(color: KivoraColors.textSecondary, fontSize: 13)),
        if ((s.notes ?? '').isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(s.notes!, style: TextStyle(color: KivoraColors.textSecondary)),
        ],
        if (state == CheckInState.cancelled && (s.cancelReason ?? '').isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('${tr('Reason')}: ${s.cancelReason}', style: TextStyle(color: KivoraColors.error, fontSize: 13)),
        ],
        if (c.checkedInAt != null) ...[
          const SizedBox(height: 6),
          Text(
            '${tr('Checked in at')} ${kFormatTime(c.checkedInAt!)}'
            '${c.checkedOutAt != null ? ' · ${tr('Checked out at')} ${kFormatTime(c.checkedOutAt!)}' : ''}',
            style: TextStyle(color: KivoraColors.success, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ],
        if (state == CheckInState.upcoming) ...[
          const SizedBox(height: 6),
          Text('${tr('Opens in')} ${checkInCountdown(s.startsAt.difference(now))}',
              style: TextStyle(color: KivoraColors.textMuted, fontSize: 12.5)),
        ],
        if (state == CheckInState.active) ...[
          const SizedBox(height: 6),
          Text('${checkInCountdown(s.endsAt.difference(now))} ${tr('left')}',
              style: TextStyle(color: KivoraColors.textMuted, fontSize: 12.5)),
          if (!c.checkedIn) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              key: Key('check-in-button-${s.id}'),
              onPressed: () => onOpen(c, 'check_in'),
              icon: const Icon(Icons.how_to_reg),
              label: Text(tr('Check In')),
            ),
          ] else if (c.checkedOutAt == null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: Key('check-out-button-${s.id}'),
              onPressed: () => onOpen(c, 'check_out'),
              icon: const Icon(Icons.logout),
              label: Text(tr('Check Out')),
            ),
          ],
        ],
      ]),
    );
  }
}
