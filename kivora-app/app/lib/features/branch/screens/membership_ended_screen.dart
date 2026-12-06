import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';

/// Shown instead of the branch when the person is no longer a member (they
/// left, or an admin removed them). No branch information is shown. The arrow
/// opens the existing page for joining or creating a branch; joining again
/// needs a new request and an admin's approval.
class MembershipEndedScreen extends StatelessWidget {
  const MembershipEndedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final name = KivoraService().removedBranchName;
    // Always the same sentence; the branch name, when known, goes underneath.
    final message = tr('You are no longer a member of this branch.');
    final branch = name == null || name.trim().isEmpty ? null : name.trim();
    return Scaffold(
      backgroundColor: KivoraColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.no_accounts_outlined, size: 64, color: KivoraColors.textMuted),
                const SizedBox(height: 20),
                Text(
                  message,
                  key: const Key('membership-ended-message'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                ),
                if (branch != null) ...[
                  const SizedBox(height: 6),
                  Text(branch,
                      key: const Key('membership-ended-branch'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
                ],
                const SizedBox(height: 10),
                Text(
                  tr('Your access to its members, chat, attendance and other branch information has ended. '
                      'You can ask to join again; an admin has to approve it.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: KivoraColors.textSecondary, height: 1.4),
                ),
                const SizedBox(height: 28),
                Semantics(
                  button: true,
                  label: tr('Join or create a branch'),
                  child: InkWell(
                    key: const Key('membership-ended-continue'),
                    borderRadius: BorderRadius.circular(40),
                    onTap: () => context.go('/branch/gateway'),
                    child: Column(children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(color: KivoraColors.primary, shape: BoxShape.circle),
                        child: const Icon(Icons.arrow_forward, color: Colors.white, size: 30),
                      ),
                      const SizedBox(height: 8),
                      Text(tr('Join or create a branch'),
                          style: TextStyle(color: KivoraColors.primary, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
                const SizedBox(height: 24),
                TextButton.icon(
                  onPressed: () => context.push('/member/settings/account'),
                  icon: const Icon(Icons.history, size: 18),
                  label: Text(tr('Membership & account')),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
