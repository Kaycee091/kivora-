import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../routing/app_router.dart';

/// Phone push notifications through Firebase Cloud Messaging.
///
/// The app only registers this device's token with Supabase; the Kivora API
/// server sends the pushes for new rows in `notifications`. In-app
/// notifications keep working through realtime whether or not push is set up.
///
/// Android reads its Firebase settings from `android/app/google-services.json`.
/// iOS needs `GoogleService-Info.plist`. The web build gets its Firebase web
/// settings at build time (FIREBASE_WEB_* in --dart-define-from-file) and shows
/// pushes through `web/firebase-messaging-sw.js`; without them push is off there.
/// Lets the push service show banners while the app is open.
final kivoraMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Pages a notification may open. Anything else opens the notifications list.
String safeNotificationRoute(Object? route) {
  final r = route is String ? route.trim() : '';
  const allowed = [
    '/chat',
    '/messages',
    '/member/',
    '/manager/',
  ];
  final ok = r.startsWith('/') &&
      !r.contains('..') &&
      !r.contains('://') &&
      allowed.any((p) => r == p || r.startsWith(p.endsWith('/') ? p : '$p/') || r == p);
  return ok ? r : '/member/notifications';
}

/// Firebase settings for the web build. These are public identifiers (not
/// secrets), but they are still passed in at build time rather than kept in
/// the source.
class WebPushConfig {
  static const apiKey = String.fromEnvironment('FIREBASE_WEB_API_KEY');
  static const appId = String.fromEnvironment('FIREBASE_WEB_APP_ID');
  static const senderId = String.fromEnvironment('FIREBASE_WEB_MESSAGING_SENDER_ID');
  static const projectId = String.fromEnvironment('FIREBASE_WEB_PROJECT_ID');
  static const authDomain = String.fromEnvironment('FIREBASE_WEB_AUTH_DOMAIN');
  static const storageBucket = String.fromEnvironment('FIREBASE_WEB_STORAGE_BUCKET');
  static const vapidKey = String.fromEnvironment('FIREBASE_WEB_VAPID_KEY');

  static bool get isSet =>
      apiKey.isNotEmpty && appId.isNotEmpty && senderId.isNotEmpty && projectId.isNotEmpty && vapidKey.isNotEmpty;

  static FirebaseOptions get options => FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: senderId,
        projectId: projectId,
        authDomain: authDomain.isEmpty ? null : authDomain,
        storageBucket: storageBucket.isEmpty ? null : storageBucket,
      );
}

/// Whether this browser will show Kivora notifications.
enum BrowserPushState { unavailable, notAsked, allowed, blocked }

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

  static bool get _supportedPlatform => kIsWeb
      ? WebPushConfig.isSet
      : defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  static String get _platformName =>
      kIsWeb ? 'web' : (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android');

  /// Starts Firebase and follows sign-in so the device is registered for the
  /// signed-in account. Never throws and never blocks app start-up.
  Future<void> start() async {
    if (_started || !_supportedPlatform) return;
    _started = true;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: kIsWeb ? WebPushConfig.options : null);
      }
      _available = true;
    } catch (e) {
      debugPrint('[Push] Firebase is not configured on this platform: $e');
      return;
    }

    final messaging = FirebaseMessaging.instance;

    // Browsers: the service worker shows pushes and opens the page when one is
    // tapped. Only register automatically if notifications were already allowed:
    // the permission prompt must come from a click (see requestBrowserPermission).
    if (kIsWeb) {
      _refreshSub = messaging.onTokenRefresh.listen((t) => unawaited(_register(t)));
      final auth = Supabase.instance.client.auth;
      _authSub = auth.onAuthStateChange.listen((state) {
        if (state.session != null &&
            (state.event == AuthChangeEvent.signedIn || state.event == AuthChangeEvent.initialSession)) {
          unawaited(registerCurrentDevice(prompt: false));
        }
      });
      if (auth.currentUser != null) unawaited(registerCurrentDevice(prompt: false));
      return;
    }

    // Tapping a push opens the page it is about (app in background or closed).
    FirebaseMessaging.onMessageOpenedApp.listen((m) => _open(m.data['route']));
    unawaited(messaging.getInitialMessage().then((m) {
      if (m != null) _open(m.data['route']);
    }).catchError((_) {}));
    // App open: iOS shows the system banner; on Android show one in the app.
    unawaited(messaging
        .setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true)
        .catchError((_) {}));
    FirebaseMessaging.onMessage.listen(_showInApp);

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

  /// Asks for permission (Android 13+, iOS, browsers) and registers this
  /// device. With [prompt] false nothing is asked: the device is registered
  /// only if notifications are already allowed.
  Future<void> registerCurrentDevice({bool prompt = true}) async {
    if (!_available) return;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = prompt ? await messaging.requestPermission() : await messaging.getNotificationSettings();
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        if (prompt) debugPrint('[Push] Notification permission not given.');
        return;
      }
      final token = await messaging.getToken(vapidKey: kIsWeb ? WebPushConfig.vapidKey : null);
      if (token != null) await _register(token);
    } catch (e) {
      debugPrint('[Push] Could not register this device: $e');
    }
  }

  /// Browser only: whether notifications can be, or already are, shown.
  Future<BrowserPushState> browserState() async {
    if (!kIsWeb || !_available) return BrowserPushState.unavailable;
    try {
      final s = await FirebaseMessaging.instance.getNotificationSettings();
      return switch (s.authorizationStatus) {
        AuthorizationStatus.authorized || AuthorizationStatus.provisional => BrowserPushState.allowed,
        AuthorizationStatus.denied => BrowserPushState.blocked,
        _ => BrowserPushState.notAsked,
      };
    } catch (_) {
      return BrowserPushState.unavailable;
    }
  }

  /// Browser only: asks for permission (call from a button press) and
  /// registers this browser. Returns the state afterwards.
  Future<BrowserPushState> requestBrowserPermission() async {
    await registerCurrentDevice();
    return browserState();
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

  void _open(Object? route) {
    try {
      appRouter.push(safeNotificationRoute(route));
    } catch (_) {}
  }

  void _showInApp(RemoteMessage m) {
    if (defaultTargetPlatform == TargetPlatform.iOS) return;
    final n = m.notification;
    if (n == null) return;
    kivoraMessengerKey.currentState?.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 5),
      content: Text([n.title, n.body].whereType<String>().where((t) => t.isNotEmpty).join('\n'),
          maxLines: 3, overflow: TextOverflow.ellipsis),
      action: SnackBarAction(label: 'Open', onPressed: () => _open(m.data['route'])),
    ));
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
