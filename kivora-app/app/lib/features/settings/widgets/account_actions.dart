import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Leave Branch: members confirm and leave; the branch admin first hands the
/// branch over to another member (the database refuses to leave a branch
/// without an admin). Afterwards "You are no longer a member of this branch."
/// is shown with the arrow to Join or Create a branch.
Future<void> leaveBranchFlow(BuildContext context) async {
  final k = KivoraService();
  final branchId = k.currentBranchId;
  if (branchId == null) return;
  final branchName = k.getBranchById(branchId)?.name ?? tr('your branch');
  String? newAdmin;
  if (k.isManagerOrAdmin) {
    newAdmin = await showDialog<String>(context: context, builder: (_) => HandOverDialog(branchId: branchId));
    if (newAdmin == null || !context.mounted) return;
  }
  final ok = await confirmKivora(context,
      title: tr('Leave {branch}?').replaceAll('{branch}', branchName),
      message: tr(newAdmin != null
          ? 'The member you chose becomes the branch admin, then you leave. You will lose access to its members, '
              'chat, attendance, documents and roles straight away. Your Kivora account stays, and your past '
              'records are kept.'
          : 'You will stop being a member straight away: no more access to its members, chat, '
              'attendance, documents or roles. Your Kivora account stays, and your past records are kept. '
              'To come back you will need to ask to join again and be approved by an admin.'),
      confirmLabel: tr('Leave branch'),
      destructive: true);
  if (!ok || !context.mounted) return;
  try {
    if (newAdmin != null) {
      await k.handOverAndLeave(newAdmin);
    } else {
      await k.leaveCurrentBranch();
    }
    if (context.mounted) context.go('/branch/removed');
  } catch (e) {
    if (context.mounted) showKivoraSnack(context, kErrorText(e), error: true);
  }
}

/// Deactivate Account: explanation, password and an explicit tick; the server
/// checks the password, ends every session and blocks sign-in.
Future<void> deactivateAccountFlow(BuildContext context) async {
  final password = await showDialog<String>(context: context, builder: (_) => const DeactivateAccountDialog());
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

/// The two account actions as they appear on Settings (and on Membership &
/// account). Always visible to a signed-in user: Leave Branch only needs a
/// branch, Deactivate Account is always available.
class AccountActionsCard extends StatelessWidget {
  const AccountActionsCard({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: KivoraService(),
      builder: (context, _) {
        final k = KivoraService();
        final inBranch = k.currentBranchId != null && k.membershipStatus == 'approved';
        return KivoraCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (inBranch) ...[
              Text(
                tr(k.isManagerOrAdmin
                    ? 'You manage this branch. To leave, choose a member to become the admin.'
                    : 'Leaving ends your access to this branch only. Your account and past records stay.'),
                style: TextStyle(color: KivoraColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const Key('settings-leave-branch'),
                style: OutlinedButton.styleFrom(
                    foregroundColor: KivoraColors.error, side: BorderSide(color: KivoraColors.error)),
                onPressed: () => leaveBranchFlow(context),
                icon: const Icon(Icons.logout),
                label: Text(tr(k.isManagerOrAdmin ? 'Hand over and leave branch' : 'Leave Branch')),
              ),
            ] else
              OutlinedButton.icon(
                key: const Key('settings-join-branch'),
                onPressed: () => context.go('/branch/gateway'),
                icon: const Icon(Icons.arrow_forward),
                label: Text(tr('Join or create a branch')),
              ),
            const SizedBox(height: 16),
            Text(
              tr('Deactivating is different from leaving a branch. You will be signed out on every device and '
                  'will not be able to sign in again. Your records are kept for the branches that need them.'),
              style: TextStyle(color: KivoraColors.textSecondary, fontSize: 13, height: 1.35),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              key: const Key('settings-deactivate-account'),
              style: FilledButton.styleFrom(backgroundColor: KivoraColors.error),
              onPressed: () => deactivateAccountFlow(context),
              icon: const Icon(Icons.person_off_outlined),
              label: Text(tr('Deactivate Account')),
            ),
          ]),
        );
      },
    );
  }
}

/// Branch admin picks who becomes the admin before leaving.
class HandOverDialog extends StatefulWidget {
  final String branchId;
  const HandOverDialog({super.key, required this.branchId});
  @override
  State<HandOverDialog> createState() => _HandOverDialogState();
}

class _HandOverDialogState extends State<HandOverDialog> {
  late final Future<List<BranchMemberItem>> _people;
  String? _chosen;

  @override
  void initState() {
    super.initState();
    _people = BranchDataService().fetchBranchRoster(widget.branchId, includeInactive: false);
  }

  @override
  Widget build(BuildContext context) {
    final me = KivoraService().currentUserId;
    return AlertDialog(
      title: Text(tr('Hand over the branch')),
      content: SizedBox(
        width: 380,
        child: FutureBuilder<List<BranchMemberItem>>(
          future: _people,
          builder: (context, snap) {
            if (snap.hasError) return Text(kErrorText(snap.error!));
            if (!snap.hasData) return const SizedBox(height: 120, child: KivoraLoadingView());
            final people =
                snap.data!
                .where((m) => m.isActive && !KivoraService.isManagementRole(m.role) && m.person.id != me)
                .toList();
            if (people.isEmpty) {
              return Text(tr('There is no other member to hand the branch to. A branch cannot be left without an '
                  'admin; invite someone first.'));
            }
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Choose the member who becomes the branch admin.'),
                  style: TextStyle(color: KivoraColors.textSecondary, fontSize: 13)),
              const SizedBox(height: 8),
              Flexible(
                child: RadioGroup<String>(
                  groupValue: _chosen,
                  onChanged: (v) => setState(() => _chosen = v),
                  child: ListView(shrinkWrap: true, children: [
                    for (final m in people)
                      RadioListTile<String>(
                        key: Key('handover-${m.person.id}'),
                        contentPadding: EdgeInsets.zero,
                        value: m.person.id,
                        title: Text(m.person.name),
                        subtitle: m.person.email.isEmpty ? null : Text(m.person.email),
                      ),
                  ]),
                ),
              ),
            ]);
          },
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(
          key: const Key('handover-confirm'),
          onPressed: _chosen == null ? null : () => Navigator.pop(context, _chosen),
          child: Text(tr('Continue')),
        ),
      ],
    );
  }
}

/// Asks for the password (and an explicit tick) before deactivating.
class DeactivateAccountDialog extends StatefulWidget {
  const DeactivateAccountDialog({super.key});

  @override
  State<DeactivateAccountDialog> createState() => _DeactivateAccountDialogState();
}

class _DeactivateAccountDialogState extends State<DeactivateAccountDialog> {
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
