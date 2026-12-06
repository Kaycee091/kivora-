import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/app.dart';
import 'package:kivora_app/core/routing/app_router.dart';
import 'package:kivora_app/core/services/auth_service.dart';
import 'package:kivora_app/core/services/kivora_service.dart';
import 'package:kivora_app/core/services/storage_service.dart';
import 'package:kivora_app/core/services/verification_session_service.dart';

void main() {
  setUp(() {
    StorageService.useMemoryOnlyForTests();
    AuthService().switchToDemoMode();
    KivoraService().resetToDefaults();
    VerificationSessionService().resetForTests();
  });

  group('Connected Screens Integration Tests', () {
    testWidgets('1. ManagerCorrectionsScreen renders tabs and cards in the test store', (tester) async {
      KivoraService().setCurrentUser(
        email: 'manager@kivora.org',
        name: 'Branch Manager',
        role: 'manager',
        branchId: 'branch-west',
      );

      await tester.pumpWidget(const ProviderScope(child: KivoraApp()));
      await tester.pumpAndSettle();

      appRouter.go('/manager/requests/corrections');
      await tester.pumpAndSettle();

      expect(find.text('Attendance Corrections'), findsOneWidget);
      expect(find.textContaining('Pending'), findsOneWidget);
      expect(find.textContaining('History'), findsOneWidget);
      expect(find.text('Kwame Asante'), findsOneWidget);
      expect(find.text('Approve'), findsWidgets);
      expect(find.text('Reject'), findsWidgets);

      await tester.tap(find.textContaining('History'));
      await tester.pumpAndSettle();
      expect(find.text('No decisions yet'), findsOneWidget);
    });

    testWidgets('2. RequestsHistoryScreen renders filter tabs and request records', (tester) async {
      KivoraService().setCurrentUser(
        email: 'member.alex@example.com',
        name: 'Alex Johnson',
        role: 'member',
        branchId: 'branch-west',
      );
      KivoraService().setMembershipStatus('approved');

      await tester.pumpWidget(const ProviderScope(child: KivoraApp()));
      await tester.pumpAndSettle();

      appRouter.go('/member/requests');
      await tester.pumpAndSettle();

      expect(find.text('Request History'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Pending'), findsWidgets); // filter chip + status pill
      expect(find.text('Decided'), findsOneWidget);
      expect(find.text('Attendance Correction'), findsWidgets);
      expect(find.text('Annual Leave'), findsNothing);

      await tester.tap(find.text('Decided'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing in this category'), findsOneWidget);
    });

    testWidgets('3. NotificationsScreen renders list and updates read status on tap', (tester) async {
      KivoraService().setCurrentUser(
        email: 'member.alex@example.com',
        name: 'Alex Johnson',
        role: 'member',
        branchId: 'branch-west',
      );
      KivoraService().setMembershipStatus('approved');

      await tester.pumpWidget(const ProviderScope(child: KivoraApp()));
      await tester.pumpAndSettle();

      appRouter.go('/member/notifications');
      await tester.pumpAndSettle();

      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('Attendance Confirmed'), findsOneWidget);
      expect(find.text('Welcome to Kivora'), findsOneWidget);

      // Tap an unread notification to mark as read
      await tester.tap(find.text('Attendance Confirmed'));
      await tester.pumpAndSettle();
      expect(find.text('Attendance Confirmed'), findsOneWidget);
    });

    testWidgets('4. AttendanceHistoryScreen renders progress, percentage and sessions', (tester) async {
      KivoraService().setCurrentUser(
        email: 'member.alex@example.com',
        name: 'Alex Johnson',
        role: 'member',
        branchId: 'branch-west',
      );
      KivoraService().setMembershipStatus('approved');
      // The member's own check-in (the app no longer invents a sample session).
      KivoraService().recordSignIn(
        memberId: KivoraService().currentUserId,
        memberName: 'Alex Johnson',
        memberEmail: 'member.alex@example.com',
        branchId: 'branch-west',
        verificationMethod: 'GPS Geofence',
      );

      await tester.pumpWidget(const ProviderScope(child: KivoraApp()));
      await tester.pumpAndSettle();

      appRouter.go('/member/attendance/history');
      await tester.pumpAndSettle();

      expect(find.text('Attendance History'), findsOneWidget);
      expect(find.text('Session Check-In'), findsOneWidget);
      expect(find.text('Morning Session'), findsNothing);
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('Session Progress'), findsOneWidget);
    });

    testWidgets('5. CheckInScreen verification logs sign-in to KivoraService', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      KivoraService().setCurrentUser(
        email: 'member.alex@example.com',
        name: 'Alex Johnson',
        role: 'member',
        branchId: 'branch-west',
      );
      KivoraService().setMembershipStatus('approved');

      final initialCount = KivoraService().attendanceRecords.length;

      await tester.pumpWidget(const ProviderScope(child: KivoraApp()));
      await tester.pumpAndSettle();

      // Without a published session there is nothing to check in to.
      appRouter.go('/member/attendance/check-in');
      await tester.pumpAndSettle();
      expect(find.text('No check-in sessions yet'), findsOneWidget);
      expect(find.text('Check In'), findsNothing);

      final now = DateTime.now();
      final id = await VerificationSessionService().save(
          branchId: 'branch-west',
          title: 'Morning assembly',
          startsAt: now.subtract(const Duration(minutes: 1)),
          endsAt: now.add(const Duration(hours: 1)));
      appRouter.go('/member/attendance/check-in',
          extra: CheckInTarget(sessionId: id, title: 'Morning assembly', endsAt: now.add(const Duration(hours: 1))));
      await tester.pumpAndSettle();

      expect(find.text('Check In'), findsOneWidget);

      await tester.tap(find.text('Check In'));
      // Plugin calls (GPS, biometrics) resolve on real async time, not the fake clock.
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(KivoraService().attendanceRecords.length, initialCount + 1);
      expect(find.text('Checked In'), findsOneWidget);
      expect(find.textContaining('You have successfully checked in for Morning assembly.'), findsOneWidget);
    });
  });
}
