import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/utils/support_contact.dart';
import '../../../core/theme/kivora_theme.dart';

class HelpAndPrivacyScreen extends StatelessWidget {
  const HelpAndPrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: KivoraColors.textPrimary),
          onPressed: () => context.canPop() ? context.pop() : context.go('/member/settings'),
        ),
        title: Text(
          tr('Help & Privacy'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Brand About Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: KivoraColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: KivoraColors.border),
              ),
              child: Column(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: KivoraColors.primary,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Center(
                      child: Text(
                        'K',
                        style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    tr('Kivora'),
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr('Every presence counts.'),
                    style: TextStyle(fontSize: 12, color: KivoraColors.primary, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: KivoraColors.surfaceMuted,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      tr('App Version v1.0.0'),
                      style: TextStyle(fontSize: 11, color: KivoraColors.textMuted, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Support section
            Padding(
              padding: EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                tr('How can we help you?'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: KivoraColors.textMuted),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: KivoraColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: KivoraColors.border),
              ),
              child: Column(
                children: [
                  _buildTile(Icons.help_outline, 'FAQs', 'Find answers to common questions',
                      () => showInfoSheet(context, 'Frequently asked questions', kFaqs)),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildTile(Icons.headset_mic_outlined, 'Contact Support', 'Email $kSupportEmail',
                      () => openSupportEmail(context, subject: 'Kivora support request')),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildTile(
                      Icons.report_problem_outlined,
                      'Report a Problem',
                      'Send us a detailed report',
                      () => openSupportEmail(context,
                          subject: 'Problem report', body: 'What happened?\n\nWhat did you expect?\n')),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildTile(Icons.feedback_outlined, 'Feedback', 'Share your thoughts',
                      () => openSupportEmail(context, subject: 'Kivora feedback')),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Privacy section
            Padding(
              padding: EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                tr('Your Privacy Matters'),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: KivoraColors.textMuted),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: KivoraColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: KivoraColors.border),
              ),
              child: Column(
                children: [
                  _buildTile(Icons.privacy_tip_outlined, 'Data Usage', 'How we use your data',
                      () => showInfoSheet(context, 'How Kivora uses your data', kDataUsage)),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildTile(Icons.security_outlined, 'Permissions', 'Manage app permissions',
                      () => context.push('/member/settings/permissions')),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildTile(Icons.cookie_outlined, 'Cookies', 'Cookies and local storage',
                      () => showInfoSheet(context, 'Cookies', kCookies)),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildTile(Icons.hub_outlined, 'Third-party Services', 'Connected services',
                      () => showInfoSheet(context, 'Third-party services', kThirdParties)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTile(IconData icon, String title, String subtitle, VoidCallback onTap) {
    return ListTile(
      leading: Icon(icon, color: KivoraColors.primary, size: 20),
      title: Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
      subtitle: Text(subtitle, style: TextStyle(fontSize: 11, color: KivoraColors.textMuted)),
      trailing: Icon(Icons.chevron_right, size: 18, color: KivoraColors.borderStrong),
      onTap: onTap,
    );
  }
}
