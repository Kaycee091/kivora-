import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/theme/kivora_theme.dart';

class ManagerBranchGatewayScreen extends StatelessWidget {
  const ManagerBranchGatewayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivoraColors.surface,
      appBar: AppBar(
        backgroundColor: KivoraColors.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: KivoraColors.textPrimary),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/welcome');
            }
          },
        ),
        title: Text(
          tr('Branch & Membership Choice'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(height: 12),
              // Header Illustration Graphic
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  color: KivoraColors.primarySubtle,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: KivoraColors.primaryLight, width: 1.5),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(Icons.domain_add, size: 48, color: KivoraColors.primary),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              Text(
                tr('Welcome to Kivora'),
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                tr('Choose how you want to get started with your workspace.'),
                style: TextStyle(fontSize: 14, color: KivoraColors.textMuted, height: 1.4),
                textAlign: TextAlign.center,
              ),

              const SizedBox(height: 32),

              // Option A: Join an Existing Branch
              InkWell(
                onTap: () => context.push('/branch/discover'),
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: KivoraColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: KivoraColors.primary, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: KivoraColors.primary.withOpacity(0.08),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: KivoraColors.primarySubtle,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.group_add_outlined, color: KivoraColors.primary, size: 28),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  tr('Join an Existing Branch'),
                                  style: TextStyle(
                                      fontSize: 16, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                                ),
                                Icon(Icons.arrow_forward_ios, size: 14, color: Colors.grey.shade400),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              tr('For members, students, teachers, and staff joining an established campus or organization using a branch code or search.'),
                              style: TextStyle(fontSize: 12.5, color: KivoraColors.textMuted, height: 1.35),
                            ),
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: KivoraColors.successSurface,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                tr('Recommended for Members'),
                                style:
                                    TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: KivoraColors.success),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // Option B: Create a New Branch
              InkWell(
                onTap: () => context.push('/manager/branch/new'),
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: KivoraColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: KivoraColors.border, width: 1.5),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: KivoraColors.background,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.add_business_outlined, color: KivoraColors.textSecondary, size: 28),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  tr('Create a New Branch'),
                                  style: TextStyle(
                                      fontSize: 16, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
                                ),
                                Icon(Icons.arrow_forward_ios, size: 14, color: Colors.grey.shade400),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              tr('For authorized branch managers and institution administrators setting up a new campus, facility, or branch office.'),
                              style: TextStyle(fontSize: 12.5, color: KivoraColors.textMuted, height: 1.35),
                            ),
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: KivoraColors.surfaceMuted,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                tr('For Branch Managers & Admins'),
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 36),

              const SizedBox(height: 20),
              TextButton.icon(
                onPressed: () async {
                  await AuthService().signOut();
                  if (context.mounted) {
                    context.go('/welcome');
                  }
                },
                icon: Icon(Icons.logout, size: 16, color: KivoraColors.textMuted),
                label: Text(
                  tr('Sign out & return to welcome'),
                  style: TextStyle(fontSize: 12.5, color: KivoraColors.textMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
