import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';
import '../../../core/widgets/membership_history.dart';
import '../widgets/account_actions.dart';

/// Membership & account: my current branch with "Leave branch", my
/// membership request history, and "Deactivate account". Leaving a branch
/// and deactivating the account are separate actions.
class MembershipAccountScreen extends StatelessWidget {
  const MembershipAccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: KivoraService(),
      builder: (context, _) {
        final k = KivoraService();
        final branchId = k.currentBranchId;
        final inBranch = branchId != null && k.membershipStatus == 'approved';
        final branchName = branchId == null ? '' : (k.getBranchById(branchId)?.name ?? tr('your branch'));
        return Scaffold(
          backgroundColor: KivoraColors.background,
          appBar: kivoraAppBar(context, tr('Membership & account'),
              onBack: () => context.canPop() ? context.pop() : context.go('/member/settings')),
          body: ListView(padding: const EdgeInsets.all(20), children: [
            _header(tr('Branch membership')),
            KivoraCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(
                  inBranch
                      ? (k.isManagerOrAdmin
                          ? tr('You are an admin of {branch}.').replaceAll('{branch}', branchName)
                          : tr('You are a member of {branch}.').replaceAll('{branch}', branchName))
                      : tr('You are not a member of a branch right now.'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                if (inBranch) ...[
                  Text(
                    tr(k.isManagerOrAdmin
                        ? 'You manage this branch. To leave, choose a member to become the admin.'
                        : 'Leaving ends your access to this branch only. Your account and past records stay.'),
                    style: TextStyle(color: KivoraColors.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const Key('leave-branch'),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: KivoraColors.error, side: BorderSide(color: KivoraColors.error)),
                    onPressed: () => leaveBranchFlow(context),
                    icon: const Icon(Icons.logout),
                    label: Text(tr(k.isManagerOrAdmin ? 'Hand over and leave branch' : 'Leave Branch')),
                  ),
                ] else ...[
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    onPressed: () => context.go('/branch/gateway'),
                    icon: const Icon(Icons.arrow_forward),
                    label: Text(tr('Join or create a branch')),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 20),
            _header(tr('Membership requests')),
            const MembershipHistory(),
            const SizedBox(height: 20),
            _header(tr('Account')),
            KivoraCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr('Deactivate account'), style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(
                  tr('Deactivating is different from leaving a branch. You will be signed out on every device and '
                      'will not be able to sign in again. Your memberships, roles and pending requests end; your '
                      'records are kept for the branches that need them. Nothing is deleted.'),
                  style: TextStyle(color: KivoraColors.textSecondary, fontSize: 13, height: 1.35),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const Key('deactivate-account'),
                  style: FilledButton.styleFrom(backgroundColor: KivoraColors.error),
                  onPressed: () => deactivateAccountFlow(context),
                  icon: const Icon(Icons.person_off_outlined),
                  label: Text(tr('Deactivate Account')),
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }

  Widget _header(String t) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(t.toUpperCase(),
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.bold, color: KivoraColors.textMuted, letterSpacing: 0.5)),
      );
}

