import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/branch_profile_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/profile_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// Advanced Settings for branch admins: branch customization, attendance
/// verification, chat rules, people and records, and the admin's own account.
/// Every switch here is saved to the branch in the database.
class ManagerSettingsScreen extends StatefulWidget {
  const ManagerSettingsScreen({super.key});

  @override
  State<ManagerSettingsScreen> createState() => _ManagerSettingsScreenState();
}

class _ManagerSettingsScreenState extends State<ManagerSettingsScreen> {
  final _branch = BranchProfileService();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (_branch.current == null) _branch.refresh();
    ProfileService().load().then<void>((_) {}, onError: (Object _) {});
  }

  Future<void> _saveChat(Map<String, dynamic> changes, String done) async {
    final id = KivoraService().currentBranchId;
    if (id == null) return;
    setState(() => _saving = true);
    try {
      await _branch.update(id, changes);
      if (mounted) showKivoraSnack(context, done);
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Advanced Settings',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/dashboard')),
      body: ListenableBuilder(
        listenable: Listenable.merge([_branch, ProfileService()]),
        builder: (context, _) {
          final b = _branch.current;
          final p = ProfileService().profile;
          return ListView(padding: const EdgeInsets.all(16), children: [
            KivoraCard(
              child: Row(children: [
                KivoraAvatar(name: p?.fullName ?? KivoraService().currentUserName, imageUrl: p?.avatarUrl, radius: 26),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                        (p?.fullName.isNotEmpty ?? false)
                            ? p!.fullName
                            : (KivoraService().currentUserName.isNotEmpty
                                ? KivoraService().currentUserName
                                : 'Branch admin'),
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
                    Text(KivoraService().currentUserEmail,
                        style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
                    if (b != null)
                      Text(b.shownName,
                          style: TextStyle(fontSize: 12, color: KivoraColors.primary, fontWeight: FontWeight.w600)),
                  ]),
                ),
                IconButton(
                  icon: Icon(Icons.edit_outlined, color: KivoraColors.primary),
                  tooltip: tr('Edit Profile'),
                  onPressed: () => context.push('/manager/profile/edit'),
                ),
              ]),
            ),
            _section('Branch'),
            _card([
              _nav(Icons.palette_outlined, 'Branch customization', 'Name, logo, logo position and colours',
                  '/manager/settings/customize'),
              _nav(Icons.apartment, 'Branch information', 'Address, contacts and description', '/member/branch'),
              _nav(Icons.verified_user_outlined, 'Attendance verification', _verificationSummary(b),
                  '/manager/settings/attendance'),
              _nav(Icons.schedule, 'Timetable', 'Weekly classes and activities', '/manager/timetable'),
              _nav(Icons.badge_outlined, 'Identification form', 'Fields new members fill in',
                  '/manager/settings/id-form'),
            ]),
            _section(tr('Branch chat')),
            _card([
              SwitchListTile.adaptive(
                key: const Key('settings-chat-locked'),
                secondary: Icon(Icons.lock_outline, color: KivoraColors.primary),
                title: Text(tr('Lock branch chat')),
                subtitle: Text(tr('Only admins, and roles allowed to, can send messages')),
                value: b?.chatLocked ?? false,
                onChanged: b == null || _saving
                    ? null
                    : (v) => _saveChat({'chat_locked': v}, v ? 'Branch chat locked.' : 'Branch chat unlocked.'),
              ),
              SwitchListTile.adaptive(
                key: const Key('settings-chat-delete'),
                secondary: Icon(Icons.delete_sweep_outlined, color: KivoraColors.primary),
                title: Text(tr('Members can delete their messages for everyone')),
                subtitle: Text(tr('Admins can always delete any message')),
                value: b?.chatAllowDeleteForEveryone ?? true,
                onChanged: b == null || _saving
                    ? null
                    : (v) => _saveChat({'chat_allow_delete_for_everyone': v}, 'Chat setting saved.'),
              ),
              _nav(Icons.forum_outlined, 'Open branch chat', null, '/chat'),
            ]),
            _section('People & records'),
            _card([
              _nav(Icons.people_outline, 'Members', 'Remove members, view activity, IDs and documents',
                  '/manager/members'),
              _nav(Icons.admin_panel_settings_outlined, 'Roles & permissions', 'Who can do what in this branch',
                  '/manager/settings/roles'),
              _nav(Icons.qr_code_scanner, 'Verify a digital ID', 'Scan or paste a member\'s ID code',
                  '/manager/id-verify'),
              _nav(Icons.fact_check_outlined, 'Verification logs', null, '/manager/logs/verification'),
              _nav(Icons.history, 'Audit log', 'Every admin action in this branch', '/manager/logs/audit'),
            ]),
            _section('Your account'),
            _card([
              _nav(Icons.tune, 'Appearance & language', 'Theme and app language', '/member/settings'),
              _nav(Icons.lock_outline, tr('Security & App Lock'), 'PIN, fingerprint and password',
                  '/member/settings/security'),
              _nav(Icons.security_outlined, tr('Device Permissions'), null, '/manager/permissions'),
              _nav(Icons.notifications_none, tr('Notifications'), null, '/member/notifications'),
            ]),
            _section('About'),
            _card([
              _nav(Icons.privacy_tip_outlined, 'Privacy Policy', null, '/manager/privacy'),
              _nav(Icons.help_outline, 'Help & Support', null, '/manager/support'),
              _nav(Icons.info_outline, 'About Kivora', null, '/manager/about'),
            ]),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                  foregroundColor: KivoraColors.error, padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: () async {
                final ok = await confirmKivora(context,
                    title: tr('Sign Out'), message: 'You will need to sign in again.', confirmLabel: tr('Sign Out'));
                if (!ok) return;
                await AuthService().signOut();
                ProfileService().clear();
                if (context.mounted) context.go('/welcome');
              },
              icon: const Icon(Icons.logout),
              label: Text(tr('Sign Out')),
            ),
            const SizedBox(height: 24),
          ]);
        },
      ),
    );
  }

  String _verificationSummary(BranchProfile? b) {
    if (b == null) return 'Wi-Fi, location and fingerprint';
    final on = [
      if (b.verifyWifi) 'Wi-Fi',
      if (b.verifyLocation) 'Location',
      if (b.verifyFingerprint) 'Fingerprint',
    ];
    return on.isEmpty ? 'Nothing turned on: records need review' : on.join(' + ');
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
        child: Text(title.toUpperCase(),
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.bold, color: KivoraColors.textMuted, letterSpacing: 0.5)),
      );

  Widget _card(List<Widget> children) => KivoraCard(child: Column(children: children));

  Widget _nav(IconData icon, String title, String? subtitle, String route) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        leading: Icon(icon, color: KivoraColors.primary),
        title: Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: KivoraColors.textPrimary)),
        subtitle:
            subtitle == null ? null : Text(subtitle, style: TextStyle(fontSize: 12, color: KivoraColors.textMuted)),
        trailing: Icon(Icons.chevron_right, color: KivoraColors.textMuted),
        onTap: () => context.push(route),
      );
}
