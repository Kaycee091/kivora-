import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';

class ManagerBranchSettingsScreen extends StatelessWidget {
  const ManagerBranchSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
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
          tr('Branch Settings'),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            // Branch Chip Header
            Builder(
              builder: (context) {
                final branchId = KivoraService().currentBranchId;
                final branch = branchId != null ? KivoraService().getBranchById(branchId) : null;
                final display = branch != null ? '${branch.name} Branch' : 'Active Branch';
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: KivoraColors.primarySubtle,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    display,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: KivoraColors.primaryDark),
                  ),
                );
              },
            ),

            const SizedBox(height: 24),

            // Settings Navigation Tiles
            Container(
              decoration: BoxDecoration(
                color: KivoraColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: KivoraColors.border),
              ),
              child: Column(
                children: [
                  _buildSettingTile(
                    icon: Icons.apartment,
                    title: 'Branch Information',
                    onTap: () => context.push(
                      '/member/branch',
                      extra: {'branchId': KivoraService().currentBranchId},
                    ),
                  ),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildSettingTile(
                    icon: Icons.verified_user_outlined,
                    title: 'Attendance Verification',
                    onTap: () => context.push('/manager/settings/attendance'),
                  ),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildSettingTile(
                    icon: Icons.tune,
                    title: 'Identification Form Settings',
                    onTap: () => context.push('/manager/settings/id-form'),
                  ),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildSettingTile(
                    icon: Icons.lock_outline,
                    title: 'Permissions',
                    onTap: () => context.push('/manager/settings/roles'),
                  ),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildSettingTile(
                    icon: Icons.people_outline,
                    title: 'Roles & Access',
                    onTap: () => context.push('/manager/roles/edit'),
                  ),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildSettingTile(
                    icon: Icons.rule,
                    title: 'Attendance Rules',
                    onTap: () => context.push('/manager/logs/verification'),
                  ),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildSettingTile(
                    icon: Icons.notifications_none,
                    title: 'Notifications',
                    onTap: () => context.push('/member/notifications'),
                  ),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildSettingTile(
                    icon: Icons.history,
                    title: 'Audit Log',
                    onTap: () => context.push('/manager/logs/audit'),
                  ),
                  Divider(height: 1, color: KivoraColors.surfaceMuted),
                  _buildSettingTile(
                    icon: Icons.settings_outlined,
                    title: 'Advanced Settings',
                    onTap: () => context.push('/manager/settings'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingTile({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: KivoraColors.primarySubtle,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: KivoraColors.primary, size: 20),
      ),
      title: Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: KivoraColors.textPrimary)),
      trailing: Icon(Icons.chevron_right, size: 20, color: KivoraColors.borderStrong),
      onTap: onTap,
    );
  }
}
