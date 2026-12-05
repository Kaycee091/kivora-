import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../widgets/kivora_states.dart';

/// Support address; override at build time with --dart-define=SUPPORT_EMAIL=...
const kSupportEmail = String.fromEnvironment('SUPPORT_EMAIL', defaultValue: 'support@kivora.app');

/// Opens an email draft to support with the app version and platform filled
/// in. If no mail app is available the address is copied instead.
Future<void> openSupportEmail(BuildContext context, {required String subject, String body = ''}) async {
  var version = '';
  try {
    final info = await PackageInfo.fromPlatform();
    version = '${info.version}+${info.buildNumber}';
  } catch (_) {}
  final details = '\n\n---\nApp version: ${version.isEmpty ? 'unknown' : version}\n'
      'Platform: ${kIsWeb ? 'web' : defaultTargetPlatform.name}';
  final uri = Uri(
    scheme: 'mailto',
    path: kSupportEmail,
    query: 'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body + details)}',
  );
  var opened = false;
  try {
    opened = await launchUrl(uri);
  } catch (_) {}
  if (!opened) {
    await Clipboard.setData(const ClipboardData(text: kSupportEmail));
    if (context.mounted) showKivoraSnack(context, 'No mail app found. $kSupportEmail was copied to the clipboard.');
  }
}

/// A scrollable sheet of titled paragraphs (FAQs, policies).
Future<void> showInfoSheet(BuildContext context, String title, List<(String, String)> sections) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      builder: (ctx, scroll) =>
          ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        for (final (h, p) in sections) ...[
          Text(h, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(p, style: const TextStyle(height: 1.45)),
          const SizedBox(height: 14),
        ],
      ]),
    ),
  );
}

const kFaqs = <(String, String)>[
  (
    'How do I check in?',
    'Open Attendance from the home screen and tap Check In. Kivora runs the checks your branch turned on: the branch '
        'Wi-Fi, your location, your fingerprint, or any combination. The server re-checks the results and records them.'
  ),
  (
    'Why was my check-in flagged for review?',
    'A check-in is flagged when a verification step could not run (for example location was off or biometrics are not '
        'set up) or when the location looked simulated. Your manager reviews flagged records.'
  ),
  (
    'I forgot to check out. What now?',
    'Open the record from Attendance History and choose "Request a correction". Your manager approves or rejects it; '
        'the original times are kept in the record history.'
  ),
  (
    'How do I join a branch?',
    'Ask the branch for its invitation code and enter it from the branch screen. A branch admin then reviews your request.'
  ),
  (
    'Who can see my identity documents?',
    'Only you and the managers of your branch. Files are stored privately and shown through short-lived links.'
  ),
];

const kDataUsage = <(String, String)>[
  (
    'What we store',
    'Your profile (name, email, phone, ID number), the membership form you submit to a branch, your attendance records, '
        'and the verification outcome of each check-in.'
  ),
  (
    'Location',
    'Your location is read only when you check in or out. The coordinates and accuracy are stored with that record so '
        'the branch can confirm attendance. Kivora does not track you in the background.'
  ),
  (
    'Biometrics',
    'Fingerprint checks happen on your device. Kivora only receives whether the check succeeded; no biometric '
        'data leaves your phone.'
  ),
  ('Your rights', 'You can ask to see, correct or delete your personal data by contacting $kSupportEmail.'),
];

const kThirdParties = <(String, String)>[
  ('Supabase', 'Database, sign-in and private file storage for Kivora data.'),
  ('Brevo', 'Sends verification codes and account emails.'),
  ('Your device', 'Location services and the device\'s own fingerprint sensor.'),
];

const kCookies = <(String, String)>[
  ('Mobile app', 'The app does not use cookies. Your sign-in session is kept in the device\'s secure storage.'),
  ('Web', 'The web version keeps only what is needed to stay signed in. There are no advertising or tracking cookies.'),
];
