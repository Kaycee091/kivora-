import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/branch_profile_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/profile_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// The member's own profile: photo, details, member ID and links.
class MemberProfileScreen extends StatefulWidget {
  const MemberProfileScreen({super.key});

  @override
  State<MemberProfileScreen> createState() => _MemberProfileScreenState();
}

class _MemberProfileScreenState extends State<MemberProfileScreen> {
  final _profiles = ProfileService();
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await _profiles.load();
      if (mounted) setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = kErrorText(e));
    }
  }

  Future<void> _signOut() async {
    final ok = await confirmKivora(context,
        title: tr('Sign Out'), message: 'You will need to sign in again to use Kivora.', confirmLabel: tr('Sign Out'));
    if (!ok) return;
    await AuthService().signOut();
    _profiles.clear();
    if (mounted) context.go('/welcome');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Profile'),
          onBack: () => context.canPop() ? context.pop() : context.go('/member/home'),
          actions: [
            IconButton(
              tooltip: tr('Settings'),
              icon: Icon(Icons.settings_outlined, color: KivoraColors.textSecondary),
              onPressed: () => context.push('/member/settings'),
            ),
          ]),
      body: ListenableBuilder(
        listenable: _profiles,
        builder: (context, _) {
          final p = _profiles.profile;
          if (p == null && _error != null) return KivoraErrorView(message: _error!, onRetry: _load);
          if (p == null) return const KivoraLoadingView();
          final branch = BranchProfileService().current?.shownName ?? KivoraService().currentBranch?.name;
          return RefreshIndicator(
            onRefresh: _load,
            child: ListView(padding: const EdgeInsets.all(24), children: [
              Center(
                child: GestureDetector(
                  onTap: () => context.push('/member/profile/edit'),
                  child: KivoraAvatar(name: p.fullName, imageUrl: p.avatarUrl, radius: 48),
                ),
              ),
              const SizedBox(height: 14),
              Text(p.fullName.isEmpty ? p.email : p.fullName,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
              if (branch != null)
                Text(branch, textAlign: TextAlign.center, style: TextStyle(color: KivoraColors.textMuted)),
              const SizedBox(height: 20),
              KivoraCard(
                child: Column(children: [
                  KivoraInfoRow(icon: Icons.badge_outlined, label: tr('Member ID'), value: p.memberId ?? '—'),
                  KivoraInfoRow(icon: Icons.email_outlined, label: tr('Email'), value: p.email),
                  KivoraInfoRow(
                      icon: Icons.phone_outlined, label: tr('Phone Number'), value: p.phone.isEmpty ? '—' : p.phone),
                  KivoraInfoRow(
                      icon: Icons.class_outlined, label: tr('Class'), value: p.className.isEmpty ? '—' : p.className),
                  KivoraInfoRow(
                      icon: Icons.numbers,
                      label: 'ID number',
                      value: p.identifierCode.isEmpty ? '—' : p.identifierCode),
                ]),
              ),
              const SizedBox(height: 16),
              KivoraCard(
                child: Column(children: [
                  _tile(Icons.edit_outlined, tr('Edit Profile'), '/member/profile/edit'),
                  _tile(Icons.qr_code_2, tr('Digital ID Card'), '/member/digital-id'),
                  _tile(Icons.edit_calendar_outlined, 'My requests', '/member/requests'),
                  _tile(Icons.settings_outlined, tr('Settings'), '/member/settings'),
                  _tile(Icons.lock_outline, tr('Security & App Lock'), '/member/settings/security'),
                ]),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    foregroundColor: KivoraColors.error, padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: _signOut,
                icon: const Icon(Icons.logout),
                label: Text(tr('Sign Out')),
              ),
            ]),
          );
        },
      ),
    );
  }

  Widget _tile(IconData icon, String title, String route) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: KivoraColors.primary),
        title: Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: KivoraColors.textPrimary)),
        trailing: Icon(Icons.chevron_right, color: KivoraColors.textMuted),
        onTap: () => context.push(route),
      );
}
