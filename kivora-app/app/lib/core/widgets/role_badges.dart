import 'package:flutter/material.dart';

import '../services/kivora_service.dart';
import '../services/role_members_service.dart';
import '../theme/kivora_theme.dart';

/// Small labels with the branch roles a person holds, shown beside their name.
/// Updates by itself when a role is assigned or removed anywhere in the branch.
class RoleBadges extends StatefulWidget {
  const RoleBadges({super.key, required this.userId, this.max = 2});
  final String userId;
  final int max;

  @override
  State<RoleBadges> createState() => _RoleBadgesState();
}

class _RoleBadgesState extends State<RoleBadges> {
  @override
  void initState() {
    super.initState();
    final b = KivoraService().currentBranchId;
    if (b != null) RoleMembersService().ensureBranchRoles(b);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: RoleMembersService(),
      builder: (context, _) {
        final roles = RoleMembersService().rolesOf(widget.userId);
        if (roles.isEmpty) return const SizedBox.shrink();
        final shown = roles.take(widget.max).toList();
        final more = roles.length - shown.length;
        return Wrap(spacing: 4, runSpacing: 2, children: [
          for (final r in shown) _chip(r),
          if (more > 0) _chip('+$more'),
        ]);
      },
    );
  }

  Widget _chip(String text) => Container(
        key: Key('role-badge-$text'),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: KivoraColors.primarySubtle,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: KivoraColors.primaryLight),
        ),
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: KivoraColors.primary)),
      );
}
