import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';
import 'branch_data_service.dart';
import 'branch_profile_service.dart';
import 'kivora_service.dart';
import 'permission_service.dart';
import 'profile_service.dart';

/// Keeps every open screen up to date with changes made by other people in the
/// branch (migration 00019's `branch_change_feed`).
///
/// One realtime subscription per signed-in branch. The database only delivers
/// rows for the user's own branch (RLS), and each row only names what changed
/// (a topic), so the app reloads that data itself through the normal checked
/// queries. Bursts are merged, and after a reconnect everything is reloaded
/// once so nothing missed while offline is lost.
class BranchLiveService {
  static final BranchLiveService _instance = BranchLiveService._();
  factory BranchLiveService() => _instance;
  BranchLiveService._() {
    KivoraService().addListener(_follow);
    // Created at start-up, so make sure the services it drives exist too.
    PermissionService();
    BranchProfileService();
    _follow();
  }

  static const topics = {
    'announcements',
    'schedule',
    'timetable',
    'members',
    'roles',
    'branch',
    'attendance',
    'requests',
    'profiles',
  };

  String? _branchId;
  RealtimeChannel? _channel;
  Timer? _debounce;
  final Set<String> _pendingTopics = {};
  bool _removedMe = false;
  bool _profileChanged = false;
  bool _everSubscribed = false;
  bool _needsReconcile = false;

  bool get _live => AuthService().isLiveMode && AuthService().isLiveBackendConfigured;

  /// Whether the live connection is currently up (for "reconnecting" hints).
  final ValueNotifier<bool> connected = ValueNotifier(false);

  void _follow() {
    final id = AuthService().currentUserId == null ? null : KivoraService().currentBranchId;
    if (id != _branchId) unawaited(_start(id));
  }

  Future<void> _start(String? branchId) async {
    _branchId = branchId;
    await _stop();
    if (branchId == null || !_live) return;
    final uid = AuthService().currentUserId;
    if (uid == null) return;
    _everSubscribed = false;
    _channel = Supabase.instance.client
        .channel('branch-feed-$branchId-$uid')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'branch_change_feed',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'branch_id', value: branchId),
          callback: (payload) => onFeedRow(payload.newRecord, myUserId: uid),
        )
        .subscribe((status, [error]) {
      final up = status == RealtimeSubscribeStatus.subscribed;
      connected.value = up;
      if (up) {
        // Back after a drop: reload everything once.
        if (_everSubscribed || _needsReconcile) _queue(topics);
        _everSubscribed = true;
        _needsReconcile = false;
      } else if (status == RealtimeSubscribeStatus.channelError || status == RealtimeSubscribeStatus.timedOut) {
        _needsReconcile = true;
        debugPrint('[Kivora] live updates interrupted: $status ${error ?? ''}');
      }
    });
  }

  Future<void> _stop() async {
    _debounce?.cancel();
    _pendingTopics.clear();
    connected.value = false;
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      try {
        await Supabase.instance.client.removeChannel(ch);
      } catch (_) {}
    }
  }

  /// Handles one feed row (public for tests).
  @visibleForTesting
  void onFeedRow(Map<String, dynamic> row, {required String myUserId}) {
    if (row['branch_id'] != _branchId && _branchId != null) return; // another branch
    final topic = row['topic'] as String? ?? '';
    if (!topics.contains(topic)) return;
    final about = row['user_id'] as String?;
    if (topic == 'members' && about == myUserId) _removedMe = true;
    if (topic == 'profiles' && about == myUserId) _profileChanged = true;
    _queue({topic});
  }

  void _queue(Iterable<String> t) {
    _pendingTopics.addAll(t);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _apply);
  }

  Future<void> _apply() async {
    final t = Set<String>.of(_pendingTopics);
    _pendingTopics.clear();
    final branchId = _branchId;
    if (t.isEmpty || branchId == null) return;
    final k = KivoraService();
    try {
      final jobs = <Future<void>>[];
      if (t.contains('roles') || _removedMe) jobs.add(PermissionService().refresh());
      if (_removedMe) {
        // My own membership changed (for example I was removed): re-read it so
        // the router moves me out of the branch screens.
        _removedMe = false;
        jobs.add(k.resolveLiveUserState());
      }
      if (t.contains('branch')) jobs.add(BranchProfileService().refresh());
      if (_profileChanged) {
        _profileChanged = false;
        jobs.add(ProfileService().load().then((_) {}));
      }
      if (k.isManagerOrAdmin) {
        if (t.contains('members') || t.contains('profiles')) jobs.add(k.fetchBranchMembers(branchId).then((_) {}));
        if (t.contains('requests')) jobs.add(k.fetchApplicationsForBranch(branchId).then((_) {}));
        if (t.contains('attendance')) jobs.add(k.fetchAttendance(branchId: branchId, limit: 500).then((_) {}));
      } else if (t.contains('attendance')) {
        jobs.add(k.fetchAttendance(mineOnly: true, limit: 30).then((_) {}));
      }
      await Future.wait(jobs.map((j) => j.catchError((Object e) => debugPrint('[Kivora] live refresh: $e'))));
    } finally {
      // Screens that show branch data reload when this fires.
      BranchDataService().changed(t);
    }
  }

  @visibleForTesting
  Future<void> resetForTests() async {
    await _stop();
    _branchId = null;
    _removedMe = false;
    _profileChanged = false;
  }
}
