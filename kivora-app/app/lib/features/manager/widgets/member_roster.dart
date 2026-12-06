import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/services/branch_data_service.dart';
import '../../../core/theme/kivora_theme.dart';
import '../../../core/widgets/role_badges.dart';
import '../../../core/widgets/kivora_states.dart';

/// A tappable row for one branch member; opens their profile.
class MemberRosterTile extends StatelessWidget {
  final BranchMemberItem member;
  const MemberRosterTile({super.key, required this.member});

  @override
  Widget build(BuildContext context) {
    final m = member;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => context.push('/manager/members/${m.person.id}'),
      child: KivoraCard(
        child: Row(children: [
          KivoraAvatar(name: m.person.name, radius: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(m.person.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                RoleBadges(userId: m.person.id),
              ]),
              Text(
                [
                  m.role == 'manager' ? 'Manager' : 'Member',
                  if (m.identifierCode != null && m.identifierCode!.isNotEmpty) m.identifierCode!,
                  if (m.person.email.isNotEmpty) m.person.email,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: KivoraColors.textSecondary),
              ),
            ]),
          ),
          KivoraStatusPill(status: m.isActive ? 'active' : 'inactive'),
        ]),
      ),
    );
  }
}

/// Roster with search and All / Active / Inactive / Managers filters.
class MemberRoster extends StatefulWidget {
  final List<BranchMemberItem> members;
  final Widget? header;
  const MemberRoster({super.key, required this.members, this.header});

  @override
  State<MemberRoster> createState() => _MemberRosterState();
}

class _MemberRosterState extends State<MemberRoster> {
  int _filter = 0;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final list = widget.members.where((m) {
      final passes = switch (_filter) {
        1 => m.isActive,
        2 => !m.isActive,
        3 => m.role == 'manager',
        _ => true,
      };
      if (!passes) return false;
      if (q.isEmpty) return true;
      return m.person.name.toLowerCase().contains(q) ||
          m.person.email.toLowerCase().contains(q) ||
          (m.identifierCode ?? '').toLowerCase().contains(q) ||
          (m.phone ?? '').contains(q);
    }).toList();

    return ListView(padding: const EdgeInsets.all(16), children: [
      if (widget.header != null) ...[widget.header!, const SizedBox(height: 12)],
      TextField(
        decoration: InputDecoration(
          hintText: 'Search by name, email, ID or phone',
          prefixIcon: const Icon(Icons.search),
          filled: true,
          fillColor: KivoraColors.surface,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        ),
        onChanged: (v) => setState(() => _query = v),
      ),
      const SizedBox(height: 8),
      KivoraFilterBar(
        labels: const ['All', 'Active', 'Inactive', 'Managers'],
        selected: _filter,
        onSelected: (i) => setState(() => _filter = i),
      ),
      const SizedBox(height: 8),
      if (list.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 40),
          child: KivoraEmptyView(icon: Icons.person_search_outlined, title: 'No matching members'),
        )
      else
        for (final m in list) Padding(padding: const EdgeInsets.only(bottom: 10), child: MemberRosterTile(member: m)),
    ]);
  }
}
