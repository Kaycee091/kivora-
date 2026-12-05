import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../routing/app_router.dart';

/// Phone push notifications through Firebase Cloud Messaging.
///
/// The app only registers this device's token with Supabase; the Kivora API
/// server sends the pushes for new rows in `notifications`. In-app
/// notifications keep working through realtime whether or not push is set up.
///
/// Android reads its Firebase settings from `android/app/google-services.json`.
/// iOS needs `GoogleService-Info.plist` and the web needs its own Firebase
/// config; until they are added, push is simply off on those platforms.
class PushService {
  static final PushService _instance = PushService._();
  factory PushService() => _instance;
  PushService._();

  bool _started = false;
  bool _available = false;
  String? _registeredToken;
  StreamSubscription<AuthState>? _authSub;
  StreamSubscription<String>? _refreshSub;

  /// True once Firebase is ready on this device.
  bool get isAvailable => _available;

  static bool get _supportedPlatform =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  static String get _platformName => defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  /// Starts Firebase and follows sign-in so the device is registered for the
  /// signed-in account. Never throws and never blocks app start-up.
  Future<void> start() async {
    if (_started || !_supportedPlatform) return;
    _started = true;
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      _available = true;
    } catch (e) {
      debugPrint('[Push] Firebase is not configured on this platform: $e');
      return;
    }

    final messaging = FirebaseMessaging.instance;

    // Tapping a push opens the notifications list.
    FirebaseMessaging.onMessageOpenedApp.listen((_) => _openNotifications());
    unawaited(messaging.getInitialMessage().then((m) {
      if (m != null) _openNotifications();
    }).catchError((_) {}));

    _refreshSub = messaging.onTokenRefresh.listen((t) => unawaited(_register(t)));

    final auth = Supabase.instance.client.auth;
    _authSub = auth.onAuthStateChange.listen((state) {
      if (state.session != null &&
          (state.event == AuthChangeEvent.signedIn || state.event == AuthChangeEvent.initialSession)) {
        unawaited(registerCurrentDevice());
      }
    });
    if (auth.currentUser != null) unawaited(registerCurrentDevice());
  }

  /// Asks for permission (Android 13+ and iOS) and registers this device.
  Future<void> registerCurrentDevice() async {
    if (!_available) return;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        debugPrint('[Push] Notification permission denied.');
        return;
      }
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await _register(token);
    } catch (e) {
      debugPrint('[Push] Could not register this device: $e');
    }
  }

  Future<void> _register(String token) async {
    final client = Supabase.instance.client;
    if (client.auth.currentUser == null) return;
    try {
      await client.rpc('register_push_token', params: {'p_token': token, 'p_platform': _platformName});
      _registeredToken = token;
    } catch (e) {
      debugPrint('[Push] Token registration failed: $e');
    }
  }

  /// Removes this device from the account. Call before signing out, while the
  /// session is still valid.
  Future<void> unregister() async {
    final token = _registeredToken;
    if (!_available || token == null) return;
    _registeredToken = null;
    try {
      await Supabase.instance.client
          .rpc('unregister_push_token', params: {'p_token': token}).timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('[Push] Could not remove this device: $e');
    }
  }

  void _openNotifications() {
    try {
      appRouter.push('/member/notifications');
    } catch (_) {}
  }

  @visibleForTesting
  Future<void> resetForTests() async {
    await _authSub?.cancel();
    await _refreshSub?.cancel();
    _authSub = null;
    _refreshSub = null;
    _started = false;
    _available = false;
    _registeredToken = null;
  }
}
