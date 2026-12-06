import 'package:flutter/material.dart';

import '../l10n/strings.dart';
import '../services/branch_data_service.dart';
import '../services/kivora_service.dart';
import '../theme/kivora_theme.dart';
import 'kivora_states.dart';

/// Label, colour and icon for a request status.
(String, Color, IconData) membershipStatusStyle(String status) => switch (status) {
      'approved' => (tr('Accepted'), KivoraColors.success, Icons.check_circle_outline),
      'rejected' => (tr('Not accepted'), KivoraColors.error, Icons.cancel_outlined),
      'cancelled' => (tr('Cancelled'), KivoraColors.textMuted, Icons.block),
      'needs_information' => (tr('More information needed'), KivoraColors.warning, Icons.info_outline),
      _ => (tr('Pending'), KivoraColors.warning, Icons.hourglass_empty),
    };

/// My membership requests (all branches), newest first, with a status filter.
/// Accepted and not-accepted requests stay listed. Reloads when my membership
/// changes or a notification arrives (an admin's decision sends one).
class MembershipHistory extends StatefulWidget {
  const MembershipHistory({super.key});

  @override
  State<MembershipHistory> createState() => _MembershipHistoryState();
}

class _MembershipHistoryState extends State<MembershipHistory> {
  static const _filters = ['all', 'pending', 'approved', 'rejected', 'cancelled'];
  String _filter = 'all';
  List<MembershipRequestRecord>? _items;
  String? _error;
  String _lastStatus = '';

  @override
  void initState() {
    super.initState();
    _lastStatus = KivoraService().membershipStatus;
    KivoraService().addListener(_onAppState);
    BranchDataService().notificationsRevision.addListener(_onNotification);
    _load();
  }

  @override
  void dispose() {
    KivoraService().removeListener(_onAppState);
    BranchDataService().notificationsRevision.removeListener(_onNotification);
    super.dispose();
  }

  // Only reload when my membership status actually changes (the app state
  // notifies for many unrelated things).
  void _onAppState() {
    final status = KivoraService().membershipStatus;
    if (status == _lastStatus) return;
    _lastStatus = status;
    if (mounted) _load();
  }

  // An admin's decision arrives as a notification.
  void _onNotification() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    try {
      final items = await KivoraService().fetchMyMembershipRequests();
      if (mounted) {
        setState(() {
          _items = items;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = kErrorText(e));
    }
  }

  Future<void> _cancel(MembershipRequestRecord r) async {
    final ok = await confirmKivora(context,
        title: tr('Cancel request?'),
        message: tr('Your request to join {branch} will be withdrawn. You can send a new one later.')
            .replaceAll('{branch}', r.branchName),
        confirmLabel: tr('Cancel request'),
        destructive: true);
    if (!ok) return;
    try {
      await KivoraService().cancelMembershipRequest(r.id);
      await _load();
      if (mounted) showKivoraSnack(context, tr('Request cancelled.'));
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  bool _matches(MembershipRequestRecord r) => switch (_filter) {
        'all' => true,
        'pending' => r.isOpen,
        _ => r.status == _filter,
      };

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final f in _filters)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                key: Key('history-filter-$f'),
                label: Text(f == 'all' ? tr('All') : membershipStatusStyle(f).$1),
                selected: _filter == f,
                onSelected: (_) => setState(() => _filter = f),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 10),
      if (_error != null)
        KivoraCard(child: Text(_error!, style: TextStyle(color: KivoraColors.error)))
      else if (items == null)
        const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
      else if (items.where(_matches).isEmpty)
        KivoraCard(
          child: Text(items.isEmpty ? tr('You have not sent any membership requests yet.') : tr('No requests here.'),
              style: TextStyle(color: KivoraColors.textSecondary)),
        )
      else
        for (final r in items.where(_matches))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KivoraCard(
              key: Key('history-${r.id}'),
              child: Builder(builder: (context) {
                final (label, color, icon) = membershipStatusStyle(r.status);
                return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(icon, color: color),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.branchName, style: const TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13)),
                      const SizedBox(height: 2),
                      Text(
                        '${tr('Sent')} ${_date(r.createdAt)}'
                        '${r.decidedAt != null && !r.isOpen ? ' · ${tr('Decided')} ${_date(r.decidedAt!)}' : ''}',
                        style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                      ),
                      if (r.reason != null && r.reason!.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(r.reason!, style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary)),
                      ],
                    ]),
                  ),
                  if (r.isOpen)
                    TextButton(
                      key: Key('history-cancel-${r.id}'),
                      onPressed: () => _cancel(r),
                      child: Text(tr('Cancel')),
                    ),
                ]);
              }),
            ),
          ),
    ]);
  }
}
