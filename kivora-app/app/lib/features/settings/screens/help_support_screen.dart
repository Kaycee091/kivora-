import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/utils/support_contact.dart';
import '../../../core/widgets/kivora_states.dart';

/// Answers to the questions people actually ask, grouped by topic, and a way
/// to contact support. Shared by members and admins.
class HelpSupportScreen extends StatelessWidget {
  const HelpSupportScreen({super.key});

  static const _topics = <(String, IconData, List<(String, String)>)>[
    (
      'Getting started',
      Icons.flag_outlined,
      [
        (
          'How do I join a branch?',
          'Open the invite link your branch admin shared, or choose Join a branch and type the branch code. '
              'Fill in the identification form and send it. You can use the branch once an admin approves you.'
        ),
        (
          'How do I create a branch?',
          'Choose Create a branch when you sign in, then add the branch details and location. '
              'You become its admin. You can give other people admin tasks later in Settings → Permissions.'
        ),
        (
          'My membership is still pending',
          'An admin of the branch has to approve it. You get a notification as soon as they decide.'
        ),
      ]
    ),
    (
      'Attendance and verification',
      Icons.fingerprint,
      [
        (
          'How do I check in?',
          'Open Check In on the home screen. Depending on your branch, Kivora checks your Wi-Fi network, '
              'your location (within the distance the branch allows) and/or your fingerprint.'
        ),
        (
          'My check-in says "needs review"',
          'One of the checks could not be confirmed, for example weak GPS. Your check-in is saved and an admin reviews it.'
        ),
        (
          'How does check-in work?',
          'Your branch admin publishes check-in sessions with a date, a start and an end time. You get a notification '
              'and the session appears on your Check-In page. You can check in only while it is active.'
        ),
      ]
    ),
    (
      'Account and security',
      Icons.lock_outline,
      [
        (
          'I forgot my password',
          'On the sign-in screen tap Forgot password?, enter your email and use the code we send you to choose a new password.'
        ),
        (
          'I forgot my app-lock PIN',
          'On the lock screen choose Forgot PIN. We email you a code; after confirming it you can set a new PIN.'
        ),
        (
          'Where is my member ID?',
          'Open Digital ID Card from the home screen. Your member ID is only visible to you, branch admins and roles allowed to see IDs.'
        ),
        (
          'How do I change my photo or details?',
          'Go to Profile → Edit Profile. Changes appear for your branch straight away.'
        ),
      ]
    ),
    (
      'Messages',
      Icons.forum_outlined,
      [
        (
          'Why can\'t I send in branch chat?',
          'An admin has locked the chat. Only admins and roles allowed to can send until it is unlocked.'
        ),
        (
          'How do I send a voice note?',
          'In a chat, tap the microphone and speak, then tap send (or the bin to cancel). '
              'Kivora asks for microphone access the first time.'
        ),
        (
          'Can I delete a message?',
          'Long-press it. Delete for me hides it on your account only. Delete for everyone removes it for all, '
              'if your branch allows it; admins can always do this.'
        ),
      ]
    ),
    (
      'Notifications',
      Icons.notifications_none,
      [
        (
          'I am not getting notifications',
          'Check that notifications are allowed for Kivora in your phone settings and in Kivora under '
              'Settings → Notifications, and that you are online. Everything also stays in the notifications list in the app.'
        ),
      ]
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, tr('Help & Support'),
          onBack: () => context.canPop() ? context.pop() : context.go('/member/settings')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        for (final (title, icon, items) in _topics) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
            child: Row(children: [
              Icon(icon, size: 18, color: KivoraColors.primary),
              const SizedBox(width: 8),
              Text(tr(title),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            ]),
          ),
          KivoraCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (final (i, (q, a)) in items.indexed) ...[
                if (i > 0) Divider(height: 1, color: KivoraColors.border),
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    title: Text(tr(q),
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: KivoraColors.textPrimary)),
                    children: [
                      Text(tr(a), style: TextStyle(height: 1.45, color: KivoraColors.textSecondary)),
                    ],
                  ),
                ),
              ],
            ]),
          ),
        ],
        const SizedBox(height: 24),
        KivoraCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Still need help?'),
                style: TextStyle(fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            const SizedBox(height: 6),
            Text(
                tr('Questions about your branch (approvals, attendance, roles) are best answered by your branch admin. '
                    'For problems with the app, email us.'),
                style: TextStyle(color: KivoraColors.textSecondary, height: 1.4)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                key: const Key('support-email'),
                onPressed: () => openSupportEmail(context, subject: 'Kivora support request'),
                icon: const Icon(Icons.email_outlined),
                label: Text(tr('Email support')),
              ),
              OutlinedButton.icon(
                onPressed: () => context.push('/member/settings/privacy'),
                icon: const Icon(Icons.privacy_tip_outlined),
                label: Text(tr('Privacy Policy')),
              ),
            ]),
            const SizedBox(height: 8),
            SelectableText(kSupportEmail, style: TextStyle(color: KivoraColors.textMuted, fontSize: 12.5)),
          ]),
        ),
      ]),
    );
  }
}
