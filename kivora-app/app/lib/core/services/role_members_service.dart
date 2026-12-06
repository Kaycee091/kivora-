import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_service.dart';
import 'branch_data_service.dart';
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
  RoleMembersService._() {
    // Role changes made anywhere in the branch reach every open screen.
    BranchDataService().addListener(() {
      final t = BranchDataService().lastChangedTopics;
      if (t.contains('roles') || t.contains('members')) _reloadBranchRoles();
    });
  }

  // ── Role names per member, for the badges beside people's names ──
  String? _rolesBranch;
  Map<String, List<String>> _rolesByUser = const {};
  Future<void>? _rolesLoading;

  /// The custom roles [userId] holds in the current branch (empty until loaded).
  List<String> rolesOf(String userId) => _rolesByUser[userId] ?? const [];

  /// Loads who holds which role in [branchId] once; later calls reuse it until
  /// a role change arrives.
  Future<void> ensureBranchRoles(String branchId) {
    if (_rolesBranch == branchId) return _rolesLoading ?? Future.value();
    _rolesBranch = branchId;
    _rolesByUser = const {};
    return _rolesLoading = _loadBranchRoles(branchId);
  }

  void _reloadBranchRoles() {
    final b = _rolesBranch;
    if (b != null) _rolesLoading = _loadBranchRoles(b);
  }

  Future<void> _loadBranchRoles(String branchId) async {
    final map = <String, List<String>>{};
    try {
      if (!_live) {
        final roles = await BranchDataService().fetchRoles(branchId);
        for (final r in roles) {
          for (final m in _memory[r.id] ?? const <RoleMember>[]) {
            (map[m.userId] ??= []).add(r.name);
          }
        }
      } else {
        final rows = await _db
            .from('branch_role_members')
            .select('user_id, role:role_definitions!inner(name)')
            .eq('branch_id', branchId);
        for (final r in rows) {
          final name = ((r['role'] as Map?)?['name'] as String?)?.trim() ?? '';
          if (name.isNotEmpty) (map[r['user_id'] as String] ??= []).add(name);
        }
      }
    } catch (e) {
      debugPrint('[Kivora] role badges unavailable: $e');
      return;
    }
    if (_rolesBranch != branchId) return; // switched branch meanwhile
    for (final l in map.values) {
      l.sort();
    }
    _rolesByUser = map;
    notifyListeners();
  }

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
      _reloadBranchRoles();
      notifyListeners();
      return;
    }
    try {
      await _db.from('branch_role_members').insert({'role_id': roleId, 'user_id': userId, 'branch_id': branchId});
      _reloadBranchRoles();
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
      _reloadBranchRoles();
      notifyListeners();
      return;
    }
    try {
      await _db.from('branch_role_members').delete().eq('role_id', roleId).eq('user_id', userId);
      _reloadBranchRoles();
      notifyListeners();
    } on PostgrestException catch (e) {
      debugPrint('[Kivora] unassign role failed: ${e.code} ${e.message}');
      throw StateError('Could not remove the role from this member.');
    }
  }

  @visibleForTesting
  void resetForTests() {
    _memory.clear();
    _rolesBranch = null;
    _rolesByUser = const {};
    _rolesLoading = null;
  }
}
