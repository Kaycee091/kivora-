import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/build_info.dart';
import '../../../core/l10n/strings.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

/// About Kivora, shared by members and admins. The version comes from the
/// installed app, not a hard-coded string.
class AboutKivoraScreen extends StatelessWidget {
  const AboutKivoraScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('About Kivora'),
          onBack: () => context.canPop() ? context.pop() : context.go('/member/settings')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const SizedBox(height: 12),
        Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Image.asset('assets/icons/kivora_icon.png',
                width: 84,
                height: 84,
                errorBuilder: (_, __, ___) => Container(
                      width: 84,
                      height: 84,
                      color: KivoraColors.primary,
                      alignment: Alignment.center,
                      child: const Text('K',
                          style: TextStyle(fontSize: 42, fontWeight: FontWeight.bold, color: Colors.white)),
                    )),
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: Text('Kivora',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
        ),
        Center(child: Text(tr('Every presence counts.'), style: TextStyle(color: KivoraColors.primary))),
        const SizedBox(height: 8),
        Center(
          child: FutureBuilder<PackageInfo>(
            future: PackageInfo.fromPlatform(),
            builder: (_, snap) {
              final i = snap.data;
              return Text(
                i == null
                    ? ''
                    : '${tr('Version')} ${i.version} (${i.buildNumber})'
                        '${kBuildStamp.isEmpty ? '' : '\n${tr('Build')} $kBuildStamp'}',
                textAlign: TextAlign.center,
                key: const Key('about-version'),
                style: TextStyle(fontSize: 12.5, color: KivoraColors.textMuted),
              );
            },
          ),
        ),
        const SizedBox(height: 24),
        KivoraCard(
          child: Text(
            tr('Kivora helps branches such as schools, churches and organisations take attendance they can trust. '
                'Members check in with the checks their branch chooses (Wi-Fi, location and fingerprint), carry a '
                'digital ID card, and keep in touch through branch chat, personal messages and announcements. '
                'Admins manage members, roles, schedules and check-in sessions, and see reports as they happen.'),
            style: TextStyle(color: KivoraColors.textSecondary, height: 1.5),
          ),
        ),
        const SizedBox(height: 16),
        KivoraCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            ListTile(
              leading: Icon(Icons.article_outlined, color: KivoraColors.primary),
              title: Text(tr('Open-source licences')),
              trailing: Icon(Icons.chevron_right, color: KivoraColors.textMuted),
              onTap: () => showLicensePage(context: context, applicationName: 'Kivora'),
            ),
          ]),
        ),
      ]),
    );
  }
}
