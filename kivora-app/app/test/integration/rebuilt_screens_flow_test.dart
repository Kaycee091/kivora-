import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/app.dart';
import 'package:kivora_app/core/routing/app_router.dart';
import 'package:kivora_app/core/services/auth_service.dart';
import 'package:kivora_app/core/services/branch_profile_service.dart';
import 'package:kivora_app/core/services/kivora_service.dart';
import 'package:kivora_app/core/services/storage_service.dart';
import 'package:kivora_app/core/services/verification_session_service.dart';

/// Widget flows for the screens rebuilt on BranchDataService, in demo mode.
void main() {
  setUp(() {
    StorageService.useMemoryOnlyForTests();
    AuthService().switchToDemoMode();
    KivoraService().resetToDefaults();
    VerificationSessionService().resetForTests();
  });

  Future<void> settlePlugins(WidgetTester tester) async {
    // Plugin calls (GPS, biometrics) resolve on real async time.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  void asManager() => KivoraService()
      .setCurrentUser(email: 'manager@kivora.org', name: 'Branch Manager', role: 'manager', branchId: 'branch-west');

  void asMember() {
    KivoraService().setCurrentUser(
        email: 'member.alex@example.com', name: 'Alex Johnson', role: 'member', branchId: 'branch-west');
    KivoraService().setMembershipStatus('approved');
  }

  void tallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  testWidgets('manager approves a correction and it moves to History', (tester) async {
    tallScreen(tester);
    asManager();
    await tester.pumpWidget(const ProviderScope(child: KivoraApp()));
    await tester.pumpAndSettle();
    appRouter.go('/manager/requests/corrections');
    await tester.pumpAndSettle();

    expect(find.text('Attendance Corrections'), findsOneWidget);
    expect(find.text('Kwame Asante'), findsOneWidget);
    expect(find.textContaining('Forgot to check out'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Approve').last); // confirm dialog
    await tester.pumpAndSettle();

    expect(find.text('Kwame Asante'), findsNothing);
    await tester.tap(find.textContaining('History'));
    await tester.pumpAndSettle();
    expect(find.text('Kwame Asante'), findsOneWidget);
  });

  testWidgets('restored GPS and biometric verification routes render real checks', (tester) async {
    tallScreen(tester);
    asMember();
    await tester.pumpWidget(const ProviderScope(child: KivoraApp()));
    await tester.pumpAndSettle();

    appRouter.go('/member/attendance/gps');
    await settlePlugins(tester);
    expect(find.text('GPS Verification'), findsOneWidget);
    expect(find.text('Continue to check-in'), findsOneWidget);

    appRouter.go('/member/attendance/biometric');
    await tester.pumpAndSettle();
    expect(find.text('Biometric Verification'), findsOneWidget);
    expect(find.text('Verify'), findsOneWidget);
  });

  testWidgets('check-in lists only the verification methods the branch turned on', (tester) async {
    tallScreen(tester);
    asMember();
    addTearDown(BranchProfileService().resetForTests);
    final branchId = KivoraService().currentBranchId!;
    await BranchProfileService().load(branchId);
    await BranchProfileService().update(branchId, {
      'verify_wifi': true,
      'verify_location': false,
      'verify_fingerprint': false,
      'approved_wifi': [
        {'ssid': 'Branch-WiFi', 'bssid': null}
      ],
    });
    final now = DateTime.now();
    final id = await VerificationSessionService().save(
        branchId: branchId,
        title: 'Morning assembly',
        startsAt: now.subtract(const Duration(minutes: 1)),
        endsAt: now.add(const Duration(hours: 1)));
    await tester.pumpWidget(const ProviderScope(child: KivoraApp()));
    await tester.pumpAndSettle();
    appRouter.go('/member/attendance/check-in',
        extra: CheckInTarget(sessionId: id, title: 'Morning assembly', endsAt: now.add(const Duration(hours: 1))));
    await tester.pumpAndSettle();
    expect(find.text('Branch Wi-Fi'), findsOneWidget);
    expect(find.text('Location (GPS)'), findsNothing);
    expect(find.text('Fingerprint'), findsNothing);

    // With every method turned off the screen says an admin will review it.
    await BranchProfileService().update(branchId, {
      'verify_wifi': false,
      'verify_location': false,
      'verify_fingerprint': false,
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('an admin will review this record'), findsOneWidget);
    expect(find.text('Branch Wi-Fi'), findsNothing);
  });

  testWidgets('members list opens the tapped member, not a fixed demo id', (tester) async {
    tallScreen(tester);
    asManager();
    final second = KivoraService().members.where((m) => m.branchId == 'branch-west').toList();
    expect(second.length, greaterThan(1));
    final target = second[1];

    await tester.pumpWidget(const ProviderScope(child: KivoraApp()));
    await tester.pumpAndSettle();
    appRouter.go('/manager/members');
    await tester.pumpAndSettle();

    await tester.tap(find.text(target.name).first);
    await tester.pumpAndSettle();
    expect(find.text('Member Profile'), findsOneWidget);
    expect(find.text(target.name), findsWidgets);
  });
}
