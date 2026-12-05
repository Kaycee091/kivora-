import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';
import '../widgets/member_roster.dart';

/// Manager: everyone assigned to the branch, searchable and filterable.
class ManagerMembersListScreen extends StatelessWidget {
  const ManagerMembersListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = BranchDataService();
    final branchId = KivoraService().currentBranchId;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Members',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/dashboard'),
          actions: [
            IconButton(
              tooltip: 'Membership requests',
              icon: const Icon(Icons.how_to_reg_outlined),
              onPressed: () => context.push('/manager/requests/membership'),
            ),
          ]),
      body: branchId == null
          ? const KivoraEmptyView(
              icon: Icons.apartment_outlined,
              title: 'No branch selected',
              message: 'Create or select a branch to see its members.',
            )
          : KivoraAsyncList<BranchMemberItem>(
              load: () => data.fetchBranchRoster(branchId),
              refreshOn: data,
              empty: const KivoraEmptyView(
                icon: Icons.people_outline,
                title: 'No members yet',
                message: 'Share your invite code; approved members will appear here.',
              ),
              builder: (context, items, _) => MemberRoster(members: items),
            ),
    );
  }
}
