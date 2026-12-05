import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_service.dart';
import 'kivora_service.dart';

class RoleMember {
  final String userId;
  final String name;
  final String email;
  final String? avatarUrl;
  final DateTime assignedAt;
  const RoleMember({
    required this.userId,
    required this.name,
    this.email = '',
    this.avatarUrl,
    required this.assignedAt,
  });
}

/// Who holds a branch role. A role can have many members and a member can
/// hold several roles; permissions apply as soon as the row exists, and the
/// member is notified (database trigger).
class RoleMembersService extends ChangeNotifier {
  static final RoleMembersService _instance = RoleMembersService._();
  factory RoleMembersService() => _instance;
  RoleMembersService._();

  bool get _live => AuthService().isLiveMode && AuthService().checkSupabaseReady();
  SupabaseClient get _db => Supabase.instance.client;
  static final Map<String, List<RoleMember>> _memory = {};

  Future<List<RoleMember>> fetch(String roleId) async {
    if (!_live) return List.of(_memory[roleId] ?? const []);
    try {
      final rows = await _db
          .from('branch_role_members')
          .select(
              'user_id, assigned_at, person:profiles!branch_role_members_user_id_fkey(full_name, email, avatar_url)')
          .eq('role_id', roleId)
          .order('assigned_at');
      return [
        for (final r in rows)
          RoleMember(
            userId: r['user_id'] as String,
            name: ((r['person'] as Map?)?['full_name'] as String?)?.trim().isNotEmpty == true
                ? (r['person'] as Map)['full_name'] as String
                : 'Member',
            email: (r['person'] as Map?)?['email'] as String? ?? '',
            avatarUrl: (r['person'] as Map?)?['avatar_url'] as String?,
            assignedAt: DateTime.tryParse(r['assigned_at']?.toString() ?? '')?.toLocal() ?? DateTime.now(),
          )
      ];
    } on PostgrestException catch (e) {
      debugPrint('[Kivora] role members failed: ${e.code} ${e.message}');
      throw StateError('Could not load who has this role.');
    }
  }

  Future<void> assign({required String roleId, required String branchId, required String userId, String? name}) async {
    if (!_live) {
      final list = _memory[roleId] ??= [];
      if (list.any((m) => m.userId == userId)) throw StateError('This member already has the role.');
      final m = KivoraService().members.where((m) => m.memberId == userId).firstOrNull;
      list.add(RoleMember(
          userId: userId, name: name ?? m?.name ?? 'Member', email: m?.email ?? '', assignedAt: DateTime.now()));
      notifyListeners();
      return;
    }
    try {
      await _db.from('branch_role_members').insert({'role_id': roleId, 'user_id': userId, 'branch_id': branchId});
      notifyListeners();
    } on PostgrestException catch (e) {
      debugPrint('[Kivora] assign role failed: ${e.code} ${e.message}');
      if (e.code == '23505') throw StateError('This member already has the role.');
      if (e.code == '22023') throw StateError(e.message);
      if (e.code == '42501') throw StateError('You do not have permission to assign roles.');
      throw StateError('Could not assign the role.');
    }
  }

  Future<void> unassign({required String roleId, required String userId}) async {
    if (!_live) {
      _memory[roleId]?.removeWhere((m) => m.userId == userId);
      notifyListeners();
      return;
    }
    try {
      await _db.from('branch_role_members').delete().eq('role_id', roleId).eq('user_id', userId);
      notifyListeners();
    } on PostgrestException catch (e) {
      debugPrint('[Kivora] unassign role failed: ${e.code} ${e.message}');
      throw StateError('Could not remove the role from this member.');
    }
  }

  @visibleForTesting
  void resetForTests() => _memory.clear();
}
