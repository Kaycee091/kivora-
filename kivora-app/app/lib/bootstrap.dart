import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/services/auth_service.dart';
import 'core/services/branch_live_service.dart';
import 'core/services/kivora_service.dart';
import 'core/services/preferences_service.dart';
import 'core/services/push_service.dart';
import 'core/services/notification_center.dart';
import 'app.dart';
import 'core/services/invite_link.dart';

Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Supabase URL resolution: checks SUPABASE_URL, FLUTTER_APP_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_URL
  const rawUrl = String.fromEnvironment('SUPABASE_URL');
  const rawFlutterUrl = String.fromEnvironment('FLUTTER_APP_SUPABASE_URL');
  const rawNextUrl = String.fromEnvironment('NEXT_PUBLIC_SUPABASE_URL');
  const fallbackUrl = 'https://bbgecpfqfoqlmzzbfeyu.supabase.co';

  const supabaseUrl =
      rawUrl != '' ? rawUrl : (rawFlutterUrl != '' ? rawFlutterUrl : (rawNextUrl != '' ? rawNextUrl : fallbackUrl));

  // Supabase Key resolution: accepts SUPABASE_PUBLISHABLE_KEY or SUPABASE_ANON_KEY
  // (also accepts FLUTTER_APP_SUPABASE_ANON_KEY and NEXT_PUBLIC_SUPABASE_ANON_KEY)
  const rawPublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  const rawAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  const rawFlutterAnonKey = String.fromEnvironment('FLUTTER_APP_SUPABASE_ANON_KEY');
  const rawNextAnonKey = String.fromEnvironment('NEXT_PUBLIC_SUPABASE_ANON_KEY');
  const fallbackAnonKey = 'sb_publishable_0yRFU4h_VAVabc3av87VrQ_MFs8ntfy';

  const supabaseAnonKey = rawPublishableKey != ''
      ? rawPublishableKey
      : (rawAnonKey != ''
          ? rawAnonKey
          : (rawFlutterAnonKey != '' ? rawFlutterAnonKey : (rawNextAnonKey != '' ? rawNextAnonKey : fallbackAnonKey)));

  // The app always runs against the live Supabase backend.
  AuthService().setAppMode(AppMode.live);
  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        anonKey: supabaseAnonKey,
      );
      AuthService().setLiveBackendConfigured(true);
      // Phone push notifications (Android now; iOS once its Firebase file is added).
      unawaited(PushService().start());
      NotificationCenter(); // unread badge: follows sign-in and stays live
      // Live updates from other people in the branch.
      BranchLiveService();
      // An invite link opened before the app was closed (e.g. during sign-up).
      unawaited(InviteLink.restore());
      debugPrint(
          '[Kivora] Supabase live backend initialized successfully for project: bbgecpfqfoqlmzzbfeyu ($supabaseUrl).');
    } catch (e) {
      AuthService().setLiveBackendConfigured(false);
      AuthService().setLiveInitError('Failed to connect to Supabase database: $e');
      debugPrint('[Kivora] Supabase connection failed in LIVE mode: $e');
    }
  } else {
    AuthService().setLiveBackendConfigured(false);
    AuthService().setLiveInitError(
      'Supabase credentials (SUPABASE_URL and SUPABASE_ANON_KEY or SUPABASE_PUBLISHABLE_KEY) are not configured via --dart-define.',
    );
    debugPrint('[Kivora] Live mode active but credentials not configured.');
  }

  await PreferencesService().load();

  // In LIVE mode, start with zero mock data
  KivoraService().initializeLiveMode();

  // Restore any persisted draft or session
  try {
    await KivoraService().restorePersistedState();
  } catch (e) {
    debugPrint('[Kivora] Session restore warning: $e');
  }

  runApp(
    const ProviderScope(
      child: KivoraApp(),
    ),
  );
}
