import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_service.dart';
import 'kivora_service.dart';
import 'permission_service.dart';

/// A person in the branch directory. [memberId] is only filled in for the
/// caller themself or when the caller may view member IDs (enforced by the
/// `branch_member_directory` database function).
class DirectoryMember {
  final String userId;
  final String fullName;
  final String email;
  final String? avatarUrl;
  final String className;
  final String role;
  final bool isAdmin;
  final String? memberId;
  final DateTime? joinedAt;

  const DirectoryMember({
    required this.userId,
    required this.fullName,
    required this.email,
    this.avatarUrl,
    this.className = '',
    this.role = 'member',
    this.isAdmin = false,
    this.memberId,
    this.joinedAt,
  });

  /// Email and class are empty when the viewer may not see them (the server
  /// only returns them to the person, admins and roles allowed to see details).
  String get displayName => fullName.trim().isNotEmpty ? fullName : (email.isNotEmpty ? email : 'Member');

  factory DirectoryMember.fromRow(Map<String, dynamic> r) => DirectoryMember(
        userId: r['user_id'] as String,
        fullName: r['full_name'] as String? ?? '',
        email: r['email'] as String? ?? '',
        avatarUrl: r['avatar_url'] as String?,
        className: r['class_name'] as String? ?? '',
        role: r['role'] as String? ?? 'member',
        isAdmin: r['is_admin'] as bool? ?? false,
        memberId: r['member_id'] as String?,
        joinedAt: DateTime.tryParse(r['joined_at']?.toString() ?? '')?.toLocal(),
      );
}

/// Branch directory and member removal.
class DirectoryService {
  DirectoryService._();
  static final DirectoryService _instance = DirectoryService._();
  factory DirectoryService() => _instance;

  bool get _live => AuthService().isLiveMode && AuthService().checkSupabaseReady();

  /// Searches by name or email; admins with `members.view_ids` can also
  /// search by an exact member ID (the server ignores ID search for others).
  Future<List<DirectoryMember>> search(String branchId, {String query = ''}) async {
    final q = query.trim();
    if (!_live) {
      final lower = q.toLowerCase();
      // Same rule as the server: other members only see names and photos.
      final details = KivoraService().isManagerOrAdmin || PermissionService().has(Perm.viewMemberIds);
      final me = AuthService().currentUserId;
      return KivoraService()
          .members
          .where((m) => m.branchId == branchId && m.status == 'Active')
          .where((m) =>
              lower.isEmpty ||
              m.name.toLowerCase().contains(lower) ||
              (details && m.email.toLowerCase().contains(lower)))
          .map((m) => DirectoryMember(
              userId: m.memberId,
              fullName: m.name,
              email: details || m.memberId == me ? m.email : '',
              joinedAt: m.joinedAt))
          .toList();
    }
    try {
      final rows = await Supabase.instance.client
          .rpc('branch_member_directory', params: {'p_branch_id': branchId, 'p_query': q.isEmpty ? null : q});
      return [for (final r in rows as List) DirectoryMember.fromRow(Map<String, dynamic>.from(r as Map))];
    } on PostgrestException catch (e) {
      debugPrint('[Kivora] directory failed: ${e.code} ${e.message}');
      if (e.code == '42501') throw StateError('You are not a member of this branch.');
      if (e.code == 'PGRST202' || e.code == '42883') {
        throw StateError('The member directory needs the latest Kivora database update.');
      }
      throw StateError('Could not load members. Please try again.');
    }
  }

  /// Removes a member from the branch (needs `members.remove`). Their records stay.
  Future<void> removeMember(String branchId, String userId, {String? reason}) async {
    if (!PermissionService().has(Perm.removeMembers)) {
      throw StateError('You do not have permission to remove members.');
    }
    if (!_live) {
      final m = KivoraService().members.where((m) => m.memberId == userId && m.branchId == branchId).firstOrNull;
      if (m == null) throw StateError('Member not found.');
      m.status = 'Removed';
      return;
    }
    try {
      await Supabase.instance.client
          .rpc('remove_branch_member', params: {'p_branch_id': branchId, 'p_user_id': userId, 'p_reason': reason});
    } on PostgrestException catch (e) {
      debugPrint('[Kivora] remove member failed: ${e.code} ${e.message}');
      // These codes carry messages written for people (see remove_branch_member).
      const readable = {'42501', '22023', 'P0002'};
      throw StateError(readable.contains(e.code) ? e.message : 'Could not remove the member. Please try again.');
    }
  }
}
