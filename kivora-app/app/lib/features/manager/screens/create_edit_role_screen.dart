import '../../../core/l10n/strings.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/services/directory_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/kivora_service.dart';
import '../../../core/services/permission_service.dart';
import '../../../core/services/role_members_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/kivora_states.dart';
import 'role_permissions_screen.dart' show roleColor;

/// Manager: create, edit, copy or delete a branch role and choose its
/// permissions from the server's permission catalogue.
class CreateEditRoleScreen extends StatefulWidget {
  /// Role to edit, or to copy when [copy] is true. Null creates a new role.
  final String? roleId;
  final bool copy;

  /// Kept for older callers; the role is looked up by [roleId].
  final String? existingRoleName;
  const CreateEditRoleScreen({super.key, this.roleId, this.copy = false, this.existingRoleName});

  @override
  State<CreateEditRoleScreen> createState() => _CreateEditRoleScreenState();
}

class _CreateEditRoleScreenState extends State<CreateEditRoleScreen> {
  final _data = BranchDataService();
  final _name = TextEditingController();
  final _desc = TextEditingController();
  final Set<String> _selected = {};
  String _color = '#0D9488';
  List<PermissionItem>? _permissions;
  RoleItem? _role;
  String? _error;
  bool _saving = false;

  static const _colors = ['#0D9488', '#3B82F6', '#8B5CF6', '#F59E0B', '#EF4444', '#10B981', '#EC4899', '#64748B'];

  bool get _isEditing => _role != null && !widget.copy;

  /// Only branch admins change a role's name and permissions; members with
  /// the "manage roles" permission can give the role to people or take it away.
  bool get _canEditRole => KivoraService().isManagerOrAdmin;
  String? get _branchId => KivoraService().currentBranchId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final perms = await _data.fetchPermissions();
      RoleItem? role;
      final branchId = _branchId;
      if (widget.roleId != null && branchId != null) {
        role = (await _data.fetchRoles(branchId)).where((r) => r.id == widget.roleId).firstOrNull;
        if (role == null) throw StateError('That role no longer exists.');
      }
      if (!mounted) return;
      setState(() {
        _permissions = perms.where((p) => Perm.supported.contains(p.id)).toList();
        _role = role;
        if (role != null) {
          _name.text = widget.copy ? '${role.name} (copy)' : role.name;
          _desc.text = role.description ?? '';
          _selected.addAll(role.permissionIds);
          if (role.color != null) _color = role.color!;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = kErrorText(e));
    }
  }

  Future<void> _save() async {
    final branchId = _branchId;
    if (branchId == null) return;
    setState(() => _saving = true);
    try {
      await _data.saveRole(
        branchId: branchId,
        id: _isEditing ? _role!.id : null,
        name: _name.text,
        description: _desc.text.trim().isEmpty ? null : _desc.text,
        color: _color,
        // Permissions the editor does not show are kept as they were.
        permissionIds: {
          ..._selected.where(Perm.supported.contains),
          ...?_role?.permissionIds.where((p) => !Perm.supported.contains(p)),
        },
      );
      if (!mounted) return;
      showKivoraSnack(context, _isEditing ? 'Role updated.' : 'Role "${_name.text.trim()}" created.');
      context.canPop() ? context.pop() : context.go('/manager/settings/roles');
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showKivoraSnack(context, kErrorText(e), error: true);
      }
    }
  }

  Future<void> _delete() async {
    final ok = await confirmKivora(context,
        title: 'Delete role?',
        message: 'Delete "${_role!.name}"? This cannot be undone.',
        confirmLabel: 'Delete',
        destructive: true);
    if (!ok) return;
    try {
      await _data.deleteRole(_branchId!, _role!.id);
      if (!mounted) return;
      showKivoraSnack(context, 'Role deleted.');
      context.canPop() ? context.pop() : context.go('/manager/settings/roles');
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = _permissions;
    final byCategory = <String, List<PermissionItem>>{};
    for (final p in perms ?? const <PermissionItem>[]) {
      byCategory.putIfAbsent(p.category.isEmpty ? 'Other' : p.category, () => []).add(p);
    }
    return Scaffold(
      backgroundColor: KivoraColors.background,
      appBar: kivoraAppBar(context, _isEditing ? 'Edit Role' : 'Create Role',
          onBack: () => context.canPop() ? context.pop() : context.go('/manager/settings/roles')),
      body: _branchId == null
          ? const KivoraEmptyView(icon: Icons.apartment_outlined, title: 'No branch selected')
          : _error != null
              ? KivoraErrorView(message: _error!, onRetry: _load)
              : perms == null
                  ? const KivoraLoadingView()
                  : ListView(padding: const EdgeInsets.all(20), children: [
                      if (!_canEditRole)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                              tr('Only branch admins can change this role\u2019s name and permissions. You can give it to members or take it away.'),
                              style: TextStyle(color: KivoraColors.textSecondary)),
                        ),
                      TextField(
                        controller: _name,
                        enabled: _canEditRole,
                        maxLength: 60,
                        decoration: const InputDecoration(
                            labelText: 'Role name', hintText: 'e.g. Senior Supervisor', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _desc,
                        enabled: _canEditRole,
                        maxLines: 3,
                        decoration: const InputDecoration(
                            labelText: 'Description (optional)',
                            hintText: 'Describe the responsibilities of this role...',
                            border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 16),
                      Text(tr('Role colour'), style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Wrap(spacing: 10, runSpacing: 10, children: [
                        for (final hex in _colors)
                          InkWell(
                            customBorder: const CircleBorder(),
                            onTap: _canEditRole ? () => setState(() => _color = hex) : null,
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: roleColor(hex),
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: _color == hex ? KivoraColors.textPrimary : Colors.transparent, width: 2.5),
                              ),
                              child: _color == hex ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                            ),
                          ),
                      ]),
                      const SizedBox(height: 20),
                      Row(children: [
                        Expanded(child: Text(tr('Permissions'), style: TextStyle(fontWeight: FontWeight.bold))),
                        Text('${_selected.length} selected',
                            style: TextStyle(fontSize: 12, color: KivoraColors.textSecondary)),
                      ]),
                      const SizedBox(height: 8),
                      for (final entry in byCategory.entries) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 4),
                          child: Text(entry.key,
                              style:
                                  TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: KivoraColors.primary)),
                        ),
                        KivoraCard(
                          child: Column(children: [
                            for (final p in entry.value)
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                value: _selected.contains(p.id),
                                activeColor: KivoraColors.primary,
                                title: Text(p.description),
                                subtitle: Text(p.id, style: const TextStyle(fontSize: 11)),
                                onChanged: _canEditRole
                                    ? (v) => setState(() => v == true ? _selected.add(p.id) : _selected.remove(p.id))
                                    : null,
                              ),
                          ]),
                        ),
                      ],
                      if (_isEditing) ...[
                        const SizedBox(height: 20),
                        _RoleMembersSection(roleId: _role!.id, branchId: _branchId!),
                      ],
                      const SizedBox(height: 24),
                      if (_canEditRole)
                      FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: KivoraColors.primary, padding: const EdgeInsets.symmetric(vertical: 14)),
                        onPressed: _saving ? null : _save,
                        child: _saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : Text(_isEditing ? 'Update Role' : 'Create Role'),
                      ),
                      if (_isEditing && _canEditRole) ...[
                        const SizedBox(height: 10),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                              foregroundColor: KivoraColors.error,
                              side: BorderSide(color: KivoraColors.error),
                              padding: const EdgeInsets.symmetric(vertical: 14)),
                          onPressed: _delete,
                          child: Text(tr('Delete Role')),
                        ),
                      ],
                    ]),
    );
  }
}

/// Members holding this role: add (several at once) and remove.
class _RoleMembersSection extends StatefulWidget {
  final String roleId;
  final String branchId;
  const _RoleMembersSection({required this.roleId, required this.branchId});
  @override
  State<_RoleMembersSection> createState() => _RoleMembersSectionState();
}

class _RoleMembersSectionState extends State<_RoleMembersSection> {
  final _service = RoleMembersService();
  late Future<List<RoleMember>> _future = _service.fetch(widget.roleId);

  void _reload() => setState(() => _future = _service.fetch(widget.roleId));

  Future<void> _add(List<RoleMember> current) async {
    final have = {
      for (final m in current) m.userId,
      if (!KivoraService().isManagerOrAdmin && AuthService().currentUserId != null) AuthService().currentUserId!,
    };
    final picked = await showModalBottomSheet<List<DirectoryMember>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MultiMemberPicker(branchId: widget.branchId, exclude: have),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    var added = 0;
    final errors = <String>[];
    for (final p in picked) {
      try {
        await _service.assign(roleId: widget.roleId, branchId: widget.branchId, userId: p.userId, name: p.displayName);
        added++;
      } catch (e) {
        errors.add('${p.displayName}: ${kErrorText(e)}');
      }
    }
    if (!mounted) return;
    _reload();
    showKivoraSnack(
      context,
      errors.isEmpty
          ? 'Role given to $added member${added == 1 ? '' : 's'}. They were notified.'
          : '$added added. ${errors.join(' ')}',
      error: errors.isNotEmpty,
    );
  }

  Future<void> _remove(RoleMember m) async {
    final ok = await confirmKivora(context,
        title: 'Remove role?',
        message: '${m.name} will lose this role\'s permissions straight away.',
        confirmLabel: 'Remove',
        destructive: true);
    if (!ok) return;
    try {
      await _service.unassign(roleId: widget.roleId, userId: m.userId);
      _reload();
    } catch (e) {
      if (mounted) showKivoraSnack(context, kErrorText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<RoleMember>>(
        future: _future,
        builder: (context, snap) {
          final members = snap.data ?? const <RoleMember>[];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(tr('Members with this role'), style: TextStyle(fontWeight: FontWeight.bold))),
              TextButton.icon(
                key: const Key('role-add-members'),
                onPressed: snap.hasData ? () => _add(members) : null,
                icon: const Icon(Icons.person_add_alt, size: 18),
                label: Text(tr('Add')),
              ),
            ]),
            if (snap.hasError)
              Text(kErrorText(snap.error!), style: TextStyle(color: KivoraColors.error))
            else if (!snap.hasData)
              const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
            else if (members.isEmpty)
              KivoraCard(
                child: Text(tr('No one has this role yet.'), style: TextStyle(color: KivoraColors.textSecondary)),
              )
            else
              KivoraCard(
                child: Column(children: [
                  for (final m in members)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: KivoraAvatar(name: m.name, imageUrl: m.avatarUrl, radius: 18),
                      title: Text(m.name),
                      subtitle: Text(m.email),
                      trailing: IconButton(
                        tooltip: 'Remove role',
                        icon: Icon(Icons.remove_circle_outline, color: KivoraColors.error),
                        onPressed: () => _remove(m),
                      ),
                    ),
                ]),
              ),
          ]);
        },
      );
}

class _MultiMemberPicker extends StatefulWidget {
  final String branchId;
  final Set<String> exclude;
  const _MultiMemberPicker({required this.branchId, required this.exclude});
  @override
  State<_MultiMemberPicker> createState() => _MultiMemberPickerState();
}

class _MultiMemberPickerState extends State<_MultiMemberPicker> {
  final _chosen = <String, DirectoryMember>{};
  late Future<List<DirectoryMember>> _future = DirectoryService().search(widget.branchId);

  @override
  Widget build(BuildContext context) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search members'),
              onChanged: (v) => setState(() => _future = DirectoryService().search(widget.branchId, query: v)),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<DirectoryMember>>(
              future: _future,
              builder: (context, snap) {
                if (snap.hasError) return Center(child: Text(kErrorText(snap.error!)));
                if (!snap.hasData) return const KivoraLoadingView();
                // Admins already have every permission, so only members are offered.
                final people = snap.data!.where((p) => !p.isAdmin && !widget.exclude.contains(p.userId)).toList();
                if (people.isEmpty) return Center(child: Text(tr('No more members to add.')));
                return ListView.builder(
                  itemCount: people.length,
                  itemBuilder: (_, i) {
                    final p = people[i];
                    return CheckboxListTile(
                      value: _chosen.containsKey(p.userId),
                      onChanged: (v) => setState(() => v == true ? _chosen[p.userId] = p : _chosen.remove(p.userId)),
                      secondary: KivoraAvatar(name: p.displayName, imageUrl: p.avatarUrl, radius: 18),
                      title: Text(p.displayName),
                      subtitle: Text(p.email),
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: _chosen.isEmpty ? null : () => Navigator.pop(context, _chosen.values.toList()),
                child: Text(_chosen.isEmpty ? 'Choose members' : 'Add ${_chosen.length}'),
              ),
            ),
          ),
        ]),
      );
}
