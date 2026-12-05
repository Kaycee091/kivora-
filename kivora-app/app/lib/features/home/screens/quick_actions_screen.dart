import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/kivora_theme.dart';

class QuickActionsScreen extends StatelessWidget {
  const QuickActionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final actions = [
      {
        'title': 'Check In',
        'icon': Icons.fingerprint,
        'color': KivoraColors.primary,
        'route': '/member/attendance/check-in',
      },
      {
        'title': 'My Schedule',
        'icon': Icons.calendar_month_outlined,
        'color': KivoraColors.primaryDark,
        'route': '/member/schedule',
      },
      {
        'title': 'Attendance History',
        'icon': Icons.history_toggle_off,
        'color': const Color(0xFF14B8A6),
        'route': '/member/attendance/history',
      },
      {
        'title': 'My Requests',
        'icon': Icons.edit_calendar_outlined,
        'color': KivoraColors.primary,
        'route': '/member/requests',
      },
      {
        'title': 'Report Issue',
        'icon': Icons.warning_amber_rounded,
        'color': const Color(0xFFE11D48),
        'route': '/member/settings/help',
      },
      {
        'title': 'Contact Support',
        'icon': Icons.support_agent_outlined,
        'color': KivoraColors.info,
        'route': '/member/settings/help',
      },
    ];

    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: KivoraColors.textPrimary),
          onPressed: () => context.pop(),
        ),
        title: Text(
          tr('Quick Actions'),
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: KivoraColors.textPrimary,
          ),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            // 2x3 Grid
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: actions.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
                childAspectRatio: 1.15,
              ),
              itemBuilder: (context, index) {
                final item = actions[index];
                return GestureDetector(
                  onTap: () => context.push(item['route'] as String),
                  child: Container(
                    decoration: BoxDecoration(
                      color: KivoraColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: KivoraColors.border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.02),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: (item['color'] as Color).withOpacity(0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            item['icon'] as IconData,
                            color: item['color'] as Color,
                            size: 26,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          item['title'] as String,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: KivoraColors.textPrimary,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

            const SizedBox(height: 24),

            // Need Help Banner card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: KivoraColors.primarySubtle,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: KivoraColors.primaryLight),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: KivoraColors.primary.withOpacity(0.15),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.help_outline, color: KivoraColors.primary, size: 22),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('Need help?'),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: KivoraColors.primaryDark,
                              ),
                            ),
                            Text(
                              tr('Our support team is here to assist you.'),
                              style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: OutlinedButton(
                      onPressed: () => context.push('/member/settings/help'),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: KivoraColors.primary),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: Text(
                        tr('Contact Support'),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: KivoraColors.primary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
