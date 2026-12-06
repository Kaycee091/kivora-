import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';
import 'branch_data_service.dart';
import 'kivora_service.dart';

/// The signed-in person's unread notification count, kept live.
///
/// The count comes from the `notifications` table (`is_read = false`), so it
/// is the same on every device and survives restarts. It is recounted when:
/// a notification row for me is added, changed or removed (realtime), the app
/// marks notifications read, the realtime connection comes back, the app
/// returns to the foreground, or the signed-in person changes.
class NotificationCenter extends ChangeNotifier with WidgetsBindingObserver {
  static final NotificationCenter _instance = NotificationCenter._();
  factory NotificationCenter() => _instance;
  NotificationCenter._() {
    KivoraService().addListener(_followUser);
    // Changes made in this app (read, mark all, delete) update the badge at once.
    BranchDataService().notificationsRevision.addListener(() => unawaited(recount()));
    WidgetsBinding.instance.addObserver(this);
    _followUser();
  }

  int _unread = 0;
  String? _userId;
  RealtimeChannel? _channel;
  Timer? _debounce;
  int _generation = 0;

  /// Unread notifications (0 when signed out).
  int get unread => _unread;

  bool get _live => AuthService().isLiveMode && AuthService().checkSupabaseReady();

  String? get _currentUser => _live ? AuthService().currentUserId : KivoraService().currentUserEmail;

  void _followUser() {
    final uid = _currentUser;
    if (uid == _userId) return;
    _userId = uid;
    unawaited(_resubscribe());
    _scheduleRecount(immediate: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _scheduleRecount(immediate: true);
  }

  void _scheduleRecount({bool immediate = false}) {
    _debounce?.cancel();
    _debounce = Timer(immediate ? Duration.zero : const Duration(milliseconds: 250), () => unawaited(recount()));
  }

  /// Reads the count again from the database (or demo data).
  Future<void> recount() async {
    final gen = ++_generation;
    if (_userId == null) {
      _set(0);
      return;
    }
    int n;
    try {
      n = await BranchDataService().unreadNotificationCount();
    } catch (_) {
      return; // keep the last known count on a failed request
    }
    if (gen == _generation) _set(n);
  }

  Future<void> _resubscribe() async {
    final old = _channel;
    _channel = null;
    if (old != null) {
      try {
        await Supabase.instance.client.removeChannel(old);
      } catch (_) {}
    }
    final uid = _userId;
    if (!_live || uid == null) return;
    try {
      _channel = Supabase.instance.client
          .channel('my-notifications-$uid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'notifications',
            filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: uid),
            callback: (_) {
              _scheduleRecount();
              BranchDataService().notifyNotificationsChanged();
            },
          )
          .subscribe((status, [_]) {
        // Anything missed while disconnected is picked up by recounting.
        if (status == RealtimeSubscribeStatus.subscribed) _scheduleRecount();
      });
    } catch (e) {
      debugPrint('[Kivora] notification updates unavailable: $e');
    }
  }

  void _set(int n) {
    if (n == _unread) return;
    _unread = n;
    notifyListeners();
  }

  @visibleForTesting
  void resetForTests() {
    _debounce?.cancel();
    _unread = 0;
    _userId = null;
    _generation++;
  }
}
