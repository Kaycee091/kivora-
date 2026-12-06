import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/preferences_service.dart';
import '../../../core/services/profile_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';
import '../widgets/account_actions.dart';

/// Settings for every signed-in user: account, appearance, language, device.
class AppSettingsScreen extends StatelessWidget {
  const AppSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final prefs = PreferencesService();
    final manager = KivoraService().isManagerOrAdmin;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Settings'),
          onBack: () => context.canPop() ? context.pop() : context.go(manager ? '/manager/dashboard' : '/member/home')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        _header('Account'),
        KivoraCard(
          child: Column(children: [
            _tile(context, Icons.person_outline, tr('Edit Profile'), '/member/profile/edit'),
            _tile(context, Icons.lock_outline, tr('Security & App Lock'), '/member/settings/security'),
            _tile(context, Icons.notifications_none, tr('Notifications'), '/member/settings/notifications'),
            _tile(context, Icons.manage_accounts_outlined, tr('Membership & account'), '/member/settings/account'),
          ]),
        ),
        const SizedBox(height: 20),
        _header('Branch & account'),
        const AccountActionsCard(),
        const SizedBox(height: 20),
        _header(tr('Appearance')),
        KivoraCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Theme'), style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                segments: [
                  ButtonSegment(
                      value: ThemeMode.light,
                      label: Text(tr('Default')),
                      tooltip: tr('Light'),
                      icon: const Icon(Icons.light_mode_outlined)),
                  ButtonSegment(
                      value: ThemeMode.dark, label: Text(tr('Dark')), icon: const Icon(Icons.dark_mode_outlined)),
                ],
                selected: {prefs.themeMode},
                showSelectedIcon: false,
                onSelectionChanged: (s) => prefs.setThemeMode(s.first),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 20),
        _header(tr('Language')),
        KivoraCard(
          child: RadioGroup<String>(
            groupValue: prefs.localeCode,
            onChanged: (code) {
              if (code != null) prefs.setLocale(code);
            },
            child: Column(children: [
              for (final e in AppStrings.supported.entries)
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  value: e.key,
                  activeColor: KivoraColors.primary,
                  title: Text(e.value, style: TextStyle(color: KivoraColors.textPrimary)),
                ),
            ]),
          ),
        ),
        const SizedBox(height: 20),
        _header('Device'),
        KivoraCard(
          child: Column(children: [
            _tile(context, Icons.security, tr('Device Permissions'), '/member/settings/permissions'),
            _tile(context, Icons.help_outline, tr('Help & Support'), '/member/settings/help'),
            _tile(context, Icons.privacy_tip_outlined, tr('Privacy Policy'), '/member/settings/privacy'),
            _tile(context, Icons.info_outline, tr('About Kivora'), '/member/settings/about'),
          ]),
        ),
        const SizedBox(height: 28),
        TextButton.icon(
          onPressed: () async {
            final ok = await confirmKivora(context,
                title: tr('Sign Out'), message: 'You will need to sign in again.', confirmLabel: tr('Sign Out'));
            if (!ok) return;
            await AuthService().signOut();
            ProfileService().clear();
            if (context.mounted) context.go('/welcome');
          },
          icon: Icon(Icons.logout, color: KivoraColors.error, size: 18),
          label: Text(tr('Sign Out'), style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.error)),
        ),
      ]),
    );
  }

  Widget _header(String title) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(tr(title).toUpperCase(),
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.bold, color: KivoraColors.textMuted, letterSpacing: 0.5)),
      );

  Widget _tile(BuildContext context, IconData icon, String title, String route) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: KivoraColors.primary, size: 22),
        title: Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: KivoraColors.textPrimary)),
        trailing: Icon(Icons.chevron_right, color: KivoraColors.textMuted),
        onTap: () => context.push(route),
      );
}
