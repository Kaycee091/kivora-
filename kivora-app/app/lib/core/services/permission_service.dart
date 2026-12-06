import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_service.dart';
import 'kivora_service.dart';

/// Branch permission keys used by the app (see `permissions` table).
class Perm {
  Perm._();
  static const createAnnouncement = 'announcements.create';
  static const chatSendWhenLocked = 'chat.send_when_locked';
  static const chatModerate = 'chat.moderate';
  static const viewMemberIds = 'members.view_ids';
  static const removeMembers = 'members.remove';
  static const manageRoles = 'roles.manage_permissions';
  static const createSession = 'schedules.create_session';

  /// The permissions Kivora actually enforces (database checks plus the
  /// pages and buttons they open). Only these are offered in the role editor,
  /// so a role never shows a permission that would do nothing.
  static const supported = {
    createAnnouncement,
    chatSendWhenLocked,
    chatModerate,
    viewMemberIds,
    removeMembers,
    manageRoles,
    createSession,
  };
}

/// What the signed-in user may do in the current branch. Branch managers can
/// do everything; other members get the permissions of the roles they hold
/// (`my_branch_permissions`). This only shapes the UI: the database enforces
/// every permission again with RLS and checked functions.
class PermissionService extends ChangeNotifier with WidgetsBindingObserver {
  static final PermissionService _instance = PermissionService._();
  factory PermissionService() => _instance;
  PermissionService._() {
    KivoraService().addListener(_follow);
    WidgetsBinding.instance.addObserver(this);
  }

  /// Back in the app (for example after being offline): read the permissions
  /// again, since a role may have changed meanwhile.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _branchId != null) unawaited(refresh());
  }

  Set<String> _granted = const {};
  String? _branchId;
  RealtimeChannel? _channel;
  bool _subscribedOnce = false;

  /// Test hook: permissions to use when there is no database.
  @visibleForTesting
  static Set<String> offlineGranted = const {};

  bool get isManager => KivoraService().isManagerOrAdmin;
  bool has(String permission) => isManager || _granted.contains(permission);
  Set<String> get granted => _granted;

  bool get _live => AuthService().isLiveMode && AuthService().isLiveBackendConfigured;

  void _follow() {
    final id = KivoraService().currentBranchId;
    if (id != _branchId) unawaited(load(id));
  }

  Future<void> refresh() => load(_branchId ?? KivoraService().currentBranchId);

  Future<void> load(String? branchId) async {
    _branchId = branchId;
    await _unsubscribe();
    if (branchId == null) {
      _set(const {});
      return;
    }
    if (!_live) {
      _set(offlineGranted);
      return;
    }
    try {
      final res = await Supabase.instance.client.rpc('my_branch_permissions', params: {'p_branch_id': branchId});
      if (_branchId != branchId) return;
      _set({for (final p in (res as List? ?? const [])) p.toString()});
      _subscribe(branchId);
    } catch (e) {
      // Before migration 00017 the function does not exist: fall back to no extra permissions.
      debugPrint('[Kivora] permissions load failed: $e');
      _set(const {});
    }
  }

  /// Role changes take effect immediately: reload when my role assignments change.
  void _subscribe(String branchId) {
    final uid = AuthService().currentUserId;
    if (uid == null) return;
    _channel = Supabase.instance.client
        .channel('my-permissions-$branchId-$uid')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'notifications',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: uid),
          callback: (payload) {
            if (payload.newRecord['category'] == 'role') unawaited(refresh());
          },
        )
        .subscribe((status, [_]) {
      // Reconnected after a drop: a role may have changed while we were away.
      if (status == RealtimeSubscribeStatus.subscribed) {
        if (_subscribedOnce) unawaited(refresh());
        _subscribedOnce = true;
      }
    });
  }

  Future<void> _unsubscribe() async {
    final ch = _channel;
    _channel = null;
    _subscribedOnce = false;
    if (ch != null) {
      try {
        await Supabase.instance.client.removeChannel(ch);
      } catch (_) {}
    }
  }

  void _set(Set<String> p) {
    if (setEquals(p, _granted)) return;
    _granted = p;
    notifyListeners();
  }

  @visibleForTesting
  void resetForTests() {
    _granted = const {};
    _branchId = null;
    offlineGranted = const {};
  }
}
