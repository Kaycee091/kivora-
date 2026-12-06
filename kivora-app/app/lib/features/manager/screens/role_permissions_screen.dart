import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';

Color roleColor(String? hex) {
  final h = (hex ?? '').replaceAll('#', '');
  return h.length == 6 ? Color(int.parse('FF$h', radix: 16)) : KivoraColors.primary;
}

/// Manager: the branch's roles and what each is allowed to do. Templates and
/// system roles are read-only; they can be copied into an editable branch role.
class RolePermissionsScreen extends StatelessWidget {
  const RolePermissionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final data = BranchDataService();
    final branch = KivoraService().currentBranch;
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, 'Role Permissions',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/settings')),
      floatingActionButton: branch == null || !KivoraService().isManagerOrAdmin
          ? null
          : FloatingActionButton.extended(
              backgroundColor: KivoraColors.primary,
              foregroundColor: Colors.white,
              onPressed: () => context.push('/manager/roles/edit'),
              icon: const Icon(Icons.add),
              label: Text(tr('New role')),
            ),
      body: branch == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch selected')
          : KivoraAsyncList<RoleItem>(
              load: () => data.fetchRoles(branch.id),
              refreshOn: data,
              empty: const KivoraEmptyView(
                icon: Icons.admin_panel_settings_outlined,
                title: 'No roles yet',
                message: 'Create a role to describe what delegated staff may do.',
              ),
              builder: (context, items, _) => ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  Text('${branch.name} • Delegated Roles',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: KivoraColors.textSecondary)),
                  const SizedBox(height: 6),
                  Text(
                    tr('Give a role to one or more members to let them do extra things, such as posting '
                        'announcements or moderating the chat. Changes apply immediately.'),
                    style: TextStyle(fontSize: 12, color: KivoraColors.textMuted),
                  ),
                  const SizedBox(height: 12),
                  for (final r in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () =>
                            context.push('/manager/roles/edit', extra: {'roleId': r.id, 'copy': !r.isEditable}),
                        child: KivoraCard(
                          child: Row(children: [
                            CircleAvatar(
                              backgroundColor: roleColor(r.color).withValues(alpha: 0.15),
                              child: Icon(Icons.badge_outlined, color: roleColor(r.color)),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(r.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                                Text(
                                  '${r.permissionIds.length} permission${r.permissionIds.length == 1 ? '' : 's'}'
                                  '${r.isEditable ? '' : ' · ${r.isSystemRole ? 'System role' : 'Template'}'}',
                                  style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary),
                                ),
                              ]),
                            ),
                            Icon(r.isEditable ? Icons.edit_outlined : Icons.copy_outlined,
                                size: 18, color: KivoraColors.textMuted),
                          ]),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
