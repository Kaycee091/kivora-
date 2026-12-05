import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/device_permissions_panel.dart';
import '../../../core/utils/support_contact.dart';
import '../../../core/widgets/kivora_states.dart';

/// EXTRA — Manager Support screen
class ManagerSupportScreen extends StatelessWidget {
  const ManagerSupportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final faqs = [
      {
        'q': 'How do I approve a member join request?',
        'a': 'Go to Members → Membership Approval to review and approve or reject pending join requests.',
      },
      {
        'q': 'How do I generate an invite code?',
        'a':
            'Navigate to Quick Actions on your dashboard and tap "Create Invite Code". The code can be shared with prospective members.',
      },
      {
        'q': 'How do I configure attendance rules?',
        'a':
            'Go to Branch Settings → Attendance Rules to configure grace periods, late thresholds, and half-day cutoffs.',
      },
      {
        'q': 'Can I export attendance reports?',
        'a': 'Yes. Go to Reports and use the export button to download CSV or PDF reports for any date range.',
      },
      {
        'q': 'How do I set up geofencing?',
        'a': 'Go to Branch Settings → Location & Geofence to define the GPS coordinates and radius for your branch.',
      },
    ];

    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new, size: 18, color: KivoraColors.textPrimary),
          onPressed: () => context.pop(),
        ),
        title: Text(
          tr('Help & Support'),
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Contact cards
            Row(
              children: [
                Expanded(
                  child: _buildContactCard(Icons.email_outlined, 'Email Support', kSupportEmail, KivoraColors.info,
                      () => openSupportEmail(context, subject: 'Kivora manager support')),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildContactCard(
                      Icons.report_problem_outlined,
                      'Report a Problem',
                      'We reply by email',
                      KivoraColors.primary,
                      () => openSupportEmail(context,
                          subject: 'Problem report', body: 'What happened?\n\nWhat did you expect?\n')),
                ),
              ],
            ),

            const SizedBox(height: 24),

            Text(tr('Frequently Asked Questions'),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            const SizedBox(height: 12),

            ...faqs.map((faq) => _buildFaqTile(faq['q']!, faq['a']!)),

            const SizedBox(height: 24),

            // Report issue
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: KivoraColors.warningSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                children: [
                  Icon(Icons.bug_report_outlined, color: KivoraColors.warning, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr('Report a Bug'),
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF92400E))),
                        Text(tr('Help us improve Kivora by reporting issues'),
                            style: TextStyle(fontSize: 11, color: KivoraColors.warning)),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    onPressed: () => openSupportEmail(context,
                        subject: 'Bug report', body: 'Steps to reproduce:\n1.\n\nWhat happened:\n\nWhat I expected:\n'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: KivoraColors.warning,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    child: Text(tr('Report'), style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContactCard(IconData icon, String title, String subtitle, Color color, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: KivoraColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: KivoraColors.border),
        ),
        child: Column(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(height: 8),
            Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            Text(subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: KivoraColors.textMuted)),
          ],
        ),
      ),
    );
  }

  Widget _buildFaqTile(String question, String answer) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: KivoraColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: KivoraColors.border),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        title: Text(question,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: KivoraColors.textPrimary)),
        iconColor: KivoraColors.primary,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text(answer, style: TextStyle(fontSize: 12, color: KivoraColors.textMuted, height: 1.5)),
          ),
        ],
      ),
    );
  }
}

/// EXTRA — Manager Privacy Policy screen
class ManagerPrivacyScreen extends StatelessWidget {
  const ManagerPrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new, size: 18, color: KivoraColors.textPrimary),
          onPressed: () => context.pop(),
        ),
        title: Text(
          tr('Privacy Policy'),
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: KivoraColors.infoSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFBFDBFE)),
              ),
              child: Row(
                children: [
                  Icon(Icons.privacy_tip_outlined, color: KivoraColors.info, size: 24),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      tr('Last updated: October 22, 2026'),
                      style: TextStyle(fontSize: 13, color: KivoraColors.info, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _buildPrivacySection('Data We Collect',
                'Kivora collects attendance records, GPS coordinates, device identifiers, biometric fingerprints (locally stored only), and network information to provide the attendance verification service.'),
            _buildPrivacySection('How We Use Your Data',
                'Your data is used exclusively to verify attendance, generate reports for your organization, and maintain audit trails for compliance purposes.'),
            _buildPrivacySection('Data Storage & Security',
                'All data is encrypted in transit using TLS 1.3 and at rest using AES-256. Biometric data never leaves your device.'),
            _buildPrivacySection('Data Retention',
                'Attendance records are retained for 3 years. You may request deletion of your account and associated data at any time by contacting support.'),
            _buildPrivacySection('Third Parties',
                'Kivora does not sell your data. We use Supabase for database infrastructure and may share anonymized aggregate statistics with your organization administrators.'),
            _buildPrivacySection('Your Rights',
                'You have the right to access, correct, or request deletion of your personal data. Contact support@kivora.app to exercise these rights.'),
          ],
        ),
      ),
    );
  }

  Widget _buildPrivacySection(String title, String content) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
          const SizedBox(height: 8),
          Text(content, style: TextStyle(fontSize: 13, color: KivoraColors.textMuted, height: 1.6)),
        ],
      ),
    );
  }
}

/// EXTRA — Manager About screen
class ManagerAboutScreen extends StatelessWidget {
  const ManagerAboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new, size: 18, color: KivoraColors.textPrimary),
          onPressed: () => context.pop(),
        ),
        title: Text(
          tr('About Kivora'),
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const SizedBox(height: 20),
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: KivoraColors.primary,
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Center(
                child: Text('K', style: TextStyle(fontSize: 42, fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            ),
            const SizedBox(height: 16),
            Text(tr('Kivora'),
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
            Text(tr('Smart Attendance Platform'), style: TextStyle(fontSize: 13, color: KivoraColors.textMuted)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: KivoraColors.infoSurface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(tr('Version 1.0.0 (Build 100)'),
                  style: TextStyle(fontSize: 12, color: KivoraColors.info, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(height: 32),
            _buildAboutTile(Icons.description_outlined, 'Terms of Service', () {}),
            _buildAboutTile(Icons.privacy_tip_outlined, 'Privacy Policy', () => context.push('/manager/privacy')),
            _buildAboutTile(Icons.help_outline, 'Help & Support', () => context.push('/manager/support')),
            _buildAboutTile(Icons.open_in_new, 'Visit Website', () {}),
            const SizedBox(height: 32),
            Text(tr('© 2026 Kivora. All rights reserved.'),
                style: TextStyle(fontSize: 11, color: KivoraColors.textMuted)),
          ],
        ),
      ),
    );
  }

  Widget _buildAboutTile(IconData icon, String label, VoidCallback onTap) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: KivoraColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: KivoraColors.border),
      ),
      child: ListTile(
        leading: Icon(icon, color: KivoraColors.primary, size: 20),
        title: Text(label, style: TextStyle(fontSize: 14, color: KivoraColors.textPrimary)),
        trailing: Icon(Icons.chevron_right, color: KivoraColors.borderStrong),
        onTap: onTap,
      ),
    );
  }
}

/// EXTRA — Manager Device Permissions screen
class ManagerPermissionsScreen extends StatelessWidget {
  const ManagerPermissionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Device Permissions',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/settings')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        KivoraCard(
          child: Row(children: [
            Icon(Icons.info_outline, color: KivoraColors.primary, size: 18),
            SizedBox(width: 10),
            Expanded(
              child: Text(tr('Kivora needs these permissions to verify attendance accurately.'),
                  style: TextStyle(fontSize: 12, color: KivoraColors.textSecondary)),
            ),
          ]),
        ),
        SizedBox(height: 16),
        DevicePermissionsPanel(),
      ]),
    );
  }
}
