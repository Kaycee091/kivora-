import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';
import '../widgets/member_roster.dart';

/// Manager: branch membership at a glance (counts, pending requests) above
/// the roster.
class MembersOverviewScreen extends StatelessWidget {
  const MembersOverviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = BranchDataService();
    final branchId = KivoraService().currentBranchId;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Branch Members',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/dashboard')),
      body: branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch selected')
          : KivoraAsyncList<BranchMemberItem>(
              load: () => data.fetchBranchRoster(branchId),
              refreshOn: data,
              empty: KivoraEmptyView(
                icon: Icons.people_outline,
                title: 'No Members Registered',
                message: 'Approved branch members will appear here.',
                actionLabel: 'Review membership requests',
                onAction: () => context.push('/manager/requests/membership'),
              ),
              builder: (context, items, _) {
                final active = items.where((m) => m.isActive).length;
                final managers = items.where((m) => m.role == 'manager' && m.isActive).length;
                return MemberRoster(
                  members: items,
                  header: Column(children: [
                    Row(children: [
                      _count('$active', 'Active'),
                      const SizedBox(width: 10),
                      _count('${items.length - active}', 'Inactive'),
                      const SizedBox(width: 10),
                      _count('$managers', managers == 1 ? 'Manager' : 'Managers'),
                    ]),
                    const SizedBox(height: 10),
                    _PendingRequestsCard(branchId: branchId),
                  ]),
                );
              },
            ),
    );
  }

  Widget _count(String value, String label) => Expanded(
        child: KivoraCard(
          child: Column(children: [
            Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: KivoraColors.primary)),
            Text(label, style: TextStyle(fontSize: 11.5, color: KivoraColors.textSecondary)),
          ]),
        ),
      );
}

/// Pending membership requests, fetched once (not on every rebuild of the list).
class _PendingRequestsCard extends StatefulWidget {
  final String branchId;
  const _PendingRequestsCard({required this.branchId});
  @override
  State<_PendingRequestsCard> createState() => _PendingRequestsCardState();
}

class _PendingRequestsCardState extends State<_PendingRequestsCard> {
  late Future<BranchStats> _stats = _fetch();

  Future<BranchStats> _fetch() => BranchDataService().fetchBranchStats(widget.branchId,
      from: DateUtils.dateOnly(DateTime.now()), to: DateTime.now().add(const Duration(days: 1)));

  @override
  void didUpdateWidget(covariant _PendingRequestsCard old) {
    super.didUpdateWidget(old);
    if (old.branchId != widget.branchId) _stats = _fetch();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<BranchStats>(
        future: _stats,
        builder: (context, snap) {
          final pending = snap.data?.pendingMembership ?? 0;
          return InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => context.push('/manager/requests/membership'),
            child: KivoraCard(
              child: Row(children: [
                Icon(Icons.how_to_reg_outlined, color: KivoraColors.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    pending == 0
                        ? tr('Membership requests')
                        : '$pending pending membership request${pending == 1 ? '' : 's'}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Icon(Icons.chevron_right, color: KivoraColors.textMuted),
              ]),
            ),
          );
        },
      );
}
