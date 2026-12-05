import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/app.dart';
import 'package:kivora_app/core/services/auth_service.dart';

void main() {
  group('Startup Configuration & Supabase Credential Evaluation', () {
    setUp(() {
      AuthService().setAppMode(AppMode.live);
      AuthService().setLiveBackendConfigured(false);
    });

    testWidgets('Live mode displays warning banner when backend is unconfigured', (WidgetTester tester) async {
      AuthService().setAppMode(AppMode.live);
      AuthService().setLiveBackendConfigured(false);

      await tester.pumpWidget(
        const ProviderScope(
          child: KivoraApp(),
        ),
      );
      await tester.pump();

      expect(
        find.text('LIVE MODE: Supabase backend credentials are not configured.'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.cloud_off), findsOneWidget);
    });

    testWidgets('Live mode hides warning banner when backend is configured', (WidgetTester tester) async {
      AuthService().setAppMode(AppMode.live);
      AuthService().setLiveBackendConfigured(true);

      await tester.pumpWidget(
        const ProviderScope(
          child: KivoraApp(),
        ),
      );
      await tester.pump();

      expect(
        find.text('LIVE MODE: Supabase backend credentials are not configured.'),
        findsNothing,
      );
      expect(find.byIcon(Icons.cloud_off), findsNothing);
    });

    testWidgets('No demo banner is ever shown, even on the in-memory test store', (WidgetTester tester) async {
      AuthService().setAppMode(AppMode.demo);
      AuthService().setLiveBackendConfigured(false);

      await tester.pumpWidget(
        const ProviderScope(
          child: KivoraApp(),
        ),
      );
      await tester.pump();

      expect(find.textContaining('DEMO'), findsNothing);
      expect(find.textContaining('sample data'), findsNothing);
      expect(
        find.text('LIVE MODE: Supabase backend credentials are not configured.'),
        findsNothing,
      );
    });

    test('AuthService signUp returns unconfigured result when live backend is not ready', () async {
      AuthService().setAppMode(AppMode.live);
      AuthService().setLiveBackendConfigured(false);

      final result = await AuthService().signUp(
        email: 'test@kivora.org',
        password: 'Password123',
        fullName: 'Test User',
      );

      expect(result.isSuccess, isFalse);
      expect(result.isUnconfigured, isTrue);
      expect(result.errorMessage, contains('Live Supabase backend is not configured'));
      expect(result.errorMessage, contains('SUPABASE_PUBLISHABLE_KEY'));
    });

    test('AuthService signInWithPassword returns unconfigured result when live backend is not ready', () async {
      AuthService().setAppMode(AppMode.live);
      AuthService().setLiveBackendConfigured(false);

      final result = await AuthService().signInWithPassword(
        email: 'test@kivora.org',
        password: 'Password123',
      );

      expect(result.isSuccess, isFalse);
      expect(result.isUnconfigured, isTrue);
      expect(result.errorMessage, contains('Live Supabase backend is not configured'));
      expect(result.errorMessage, contains('SUPABASE_PUBLISHABLE_KEY'));
    });
  });
}
