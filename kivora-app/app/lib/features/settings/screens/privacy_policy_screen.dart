import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/utils/support_contact.dart';
import '../../../core/widgets/kivora_states.dart';

/// What Kivora stores, who can see it and which services handle it. Written
/// from what the app actually does; keep it in step when that changes.
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  static const _sections = <(String, IconData, String)>[
    (
      'What we store',
      Icons.inventory_2_outlined,
      'Your account: name, email address, phone number, profile photo and class or group. '
          'When you join a branch: the answers and documents you put in its identification form, and a member ID. '
          'Your use of the branch: attendance records, scheduled verifications, branch chat and personal messages, '
          'including attachments and voice notes, and your notifications.'
    ),
    (
      'Check-in information',
      Icons.location_on_outlined,
      'When you check in, the app records the checks your branch uses: your GPS position with its accuracy and '
          'distance from the branch, the name and identifier of the Wi-Fi network you are on, and whether the '
          'fingerprint check passed. Location is only read while you check in (and, for admins, while setting the branch location).'
    ),
    (
      'Fingerprint and app-lock PIN',
      Icons.fingerprint,
      'Fingerprint checks are done by your phone. Kivora never receives your fingerprint, only whether the check passed. '
          'Your app-lock PIN is kept on this device only, as a salted PBKDF2 hash in the phone\'s secure storage; '
          'the PIN itself is not stored.'
    ),
    (
      'Who can see your information',
      Icons.visibility_outlined,
      'Other members of your branch see your name and photo in the app. Your phone number, member ID and identification '
          'form are only available to you, the branch admin and roles the admin allows to see them, and the database '
          'enforces this. Personal messages are visible only to the two people in the conversation.'
    ),
    (
      'Services we use',
      Icons.cloud_outlined,
      'Data is stored with Supabase (database, sign-in and file storage). Emails such as sign-in codes are sent through Brevo. '
          'Phone notifications are delivered through Google Firebase Cloud Messaging, which receives the notification text '
          'and a device token. Kivora does not sell your data or use it for advertising.'
    ),
    (
      'Security',
      Icons.lock_outline,
      'The app talks to the Kivora database over encrypted connections (HTTPS). Files such as identification documents and '
          'chat and personal message attachments are kept in private storage and opened with short-lived links. '
          'Profile photos and branch logos are stored so that anyone with their link can open them. '
          'Admin actions are recorded in the branch audit log.'
    ),
    (
      'How long we keep it',
      Icons.schedule_outlined,
      'Records are kept while your account and branch exist. If you leave or are removed from a branch, past attendance '
          'and messages stay in that branch\'s records. Messages you delete for everyone are removed for all participants.'
    ),
    (
      'Your choices',
      Icons.tune,
      'You can edit your profile at any time, turn notifications on or off by type in Settings → Notifications, and turn off '
          'location, camera, microphone or notification access in your phone settings. The app does not yet have a button to '
          'delete your account: email us and we will handle the request.'
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Privacy Policy'),
          onBack: () => context.canPop() ? context.pop() : context.go('/member/settings')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
          child: Text(
            tr('This page explains what Kivora stores about you and why. Your branch admin decides which checks '
                'are used for attendance.'),
            style: TextStyle(color: KivoraColors.textSecondary, height: 1.45),
          ),
        ),
        for (final (title, icon, body) in _sections)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: KivoraCard(
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, color: KivoraColors.primary, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr(title),
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: KivoraColors.textPrimary)),
                    const SizedBox(height: 6),
                    Text(tr(body), style: TextStyle(color: KivoraColors.textSecondary, height: 1.5)),
                  ]),
                ),
              ]),
            ),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => openSupportEmail(context, subject: 'Kivora privacy request'),
          icon: const Icon(Icons.email_outlined),
          label: Text(tr('Questions? Email $kSupportEmail')),
        ),
      ]),
    );
  }
}
