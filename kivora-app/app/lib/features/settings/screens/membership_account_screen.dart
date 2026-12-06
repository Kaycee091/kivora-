import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';
import '../../../core/widgets/membership_history.dart';

/// Membership & account: my current branch with "Leave branch", my
/// membership request history, and "Deactivate account". Leaving a branch
/// and deactivating the account are separate actions.
class MembershipAccountScreen extends StatelessWidget {
  const MembershipAccountScreen({super.key});

  Future<void> _leave(BuildContext context, String branchName) async {
    final ok = await confirmKivora(context,
        title: tr('Leave {branch}?').replaceAll('{branch}', branchName),
        message: tr('You will stop being a member straight away: no more access to its members, chat, '
            'attendance, documents or roles. Your Kivora account stays, and your past records are kept. '
            'To come back you will need to ask to join again and be approved by an admin.'),
        confirmLabel: tr('Leave branch'),
        destructive: true);
    if (!ok || !context.mounted) return;
    try {
      await KivoraService().leaveCurrentBranch();
      if (context.mounted) context.go('/branch/removed');
    } catch (e) {
      if (context.mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  Future<void> _deactivate(BuildContext context) async {
    final password = await showDialog<String>(context: context, builder: (_) => const _DeactivateDialog());
    if (password == null || !context.mounted) return;
    try {
      await AuthService().deactivateAccount(password);
      if (context.mounted) {
        showKivoraSnack(context, tr('Your account has been deactivated.'));
        context.go('/welcome');
      }
    } catch (e) {
      if (context.mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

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
                if (inBranch && !k.isManagerOrAdmin) ...[
                  Text(
                    tr('Leaving ends your access to this branch only. Your account and past records stay.'),
                    style: TextStyle(color: KivoraColors.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const Key('leave-branch'),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: KivoraColors.error, side: BorderSide(color: KivoraColors.error)),
                    onPressed: () => _leave(context, branchName),
                    icon: const Icon(Icons.logout),
                    label: Text(tr('Leave branch')),
                  ),
                ] else if (inBranch)
                  Text(tr('Branch admins cannot leave their own branch.'),
                      style: TextStyle(color: KivoraColors.textSecondary, fontSize: 13))
                else ...[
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
                  onPressed: () => _deactivate(context),
                  icon: const Icon(Icons.person_off_outlined),
                  label: Text(tr('Deactivate account')),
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

/// Asks for the password (and an explicit tick) before deactivating.
class _DeactivateDialog extends StatefulWidget {
  const _DeactivateDialog();

  @override
  State<_DeactivateDialog> createState() => _DeactivateDialogState();
}

class _DeactivateDialogState extends State<_DeactivateDialog> {
  final _password = TextEditingController();
  bool _understood = false;
  bool _hidden = true;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = _understood && _password.text.isNotEmpty;
    return AlertDialog(
      title: Text(tr('Deactivate your account?')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('You will be signed out everywhere and cannot sign in again with this account.')),
          const SizedBox(height: 12),
          TextField(
            key: const Key('deactivate-password'),
            controller: _password,
            obscureText: _hidden,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(
              labelText: tr('Your password'),
              suffixIcon: IconButton(
                icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          CheckboxListTile(
            key: const Key('deactivate-understood'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _understood,
            onChanged: (v) => setState(() => _understood = v ?? false),
            title: Text(tr('I understand that I will not be able to sign in again.'),
                style: const TextStyle(fontSize: 13.5)),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(
          key: const Key('deactivate-confirm'),
          style: FilledButton.styleFrom(backgroundColor: KivoraColors.error),
          onPressed: ready ? () => Navigator.pop(context, _password.text) : null,
          child: Text(tr('Deactivate')),
        ),
      ],
    );
  }
}
