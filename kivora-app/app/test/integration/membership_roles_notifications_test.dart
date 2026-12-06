import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/app.dart';
import 'package:kivora_app/core/routing/app_router.dart';
import 'package:kivora_app/core/services/auth_service.dart';
import 'package:kivora_app/core/services/branch_data_service.dart';
import 'package:kivora_app/core/services/branch_profile_service.dart';
import 'package:kivora_app/core/services/kivora_service.dart';
import 'package:kivora_app/core/services/notification_center.dart';
import 'package:kivora_app/core/services/permission_service.dart';
import 'package:kivora_app/core/services/storage_service.dart';
import 'package:kivora_app/core/widgets/role_tools_card.dart';
import 'package:kivora_app/features/manager/screens/manager_members_list_screen.dart';
import 'package:kivora_app/features/settings/screens/membership_account_screen.dart';

/// Membership, roles, settings, banner and notifications (demo mode, no
/// database). The database rules behind these are tested separately in
/// server/supabase/tests/rls_harness.mjs.
void main() {
  setUp(() {
    StorageService.useMemoryOnlyForTests();
    AuthService().switchToDemoMode();
    KivoraService().resetToDefaults();
    PermissionService().resetForTests();
    NotificationCenter().resetForTests();
  });

  void asMember() {
    KivoraService().setCurrentUser(
        email: 'member.alex@example.com',
        name: 'Alex Johnson',
        role: 'member',
        branchId: 'branch-west');
    KivoraService().setMembershipStatus('approved');
  }

  void asManager() => KivoraService().setCurrentUser(
      email: 'manager@kivora.org',
      name: 'Branch Manager',
      role: 'manager',
      branchId: 'branch-west');

  void tallScreen(WidgetTester tester, {Size size = const Size(900, 1800)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Future<void> open(WidgetTester tester, String route) async {
    await tester.pumpWidget(const ProviderScope(child: KivoraApp()));
    await tester.pumpAndSettle();
    appRouter.go(route);
    await tester.pumpAndSettle();
  }

  String path() => appRouter.routerDelegate.currentConfiguration.uri.path;

  testWidgets('sign-in page no longer offers "Setup or Switch Branch"',
      (tester) async {
    tallScreen(tester);
    await open(tester, '/auth/sign-in');
    expect(find.text('Setup or Switch Branch'), findsNothing);
    expect(find.text('Sign In'), findsWidgets);
  });

  group('Roles', () {
    testWidgets(
        'a role gives exactly its pages, live, and removing it closes them',
        (tester) async {
      tallScreen(tester);
      asMember();
      await open(tester, '/member/home');
      // Ordinary member: no role card, no access to management pages.
      expect(find.byKey(const Key('role-tools')), findsNothing);
      appRouter.go('/manager/members');
      await tester.pumpAndSettle();
      expect(path(), '/member/home');

      // An admin gives a role with two permissions: the card appears without signing out.
      PermissionService.offlineGranted = {
        Perm.viewMemberIds,
        Perm.createAnnouncement
      };
      await PermissionService().refresh();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('role-tools')), findsOneWidget);
      expect(find.byKey(const Key('role-tool-members')), findsOneWidget);
      expect(find.byKey(const Key('role-tool-id-verify')), findsOneWidget);
      expect(find.byKey(const Key('role-tool-announce')), findsOneWidget);
      // Nothing the role does not give.
      expect(find.byKey(const Key('role-tool-roles')), findsNothing);
      expect(find.byKey(const Key('role-tool-sessions')), findsNothing);

      await tester.tap(find.byKey(const Key('role-tool-members')));
      await tester.pumpAndSettle();
      expect(find.byType(ManagerMembersListScreen), findsOneWidget);
      // Pages the role does not cover stay closed.
      appRouter.go('/manager/settings/roles');
      await tester.pumpAndSettle();
      expect(path(), '/member/home');

      // Role changed to something else: the old pages close straight away.
      appRouter.go('/manager/members');
      await tester.pumpAndSettle();
      expect(path(), '/manager/members');
      PermissionService.offlineGranted = {Perm.createSession};
      await PermissionService().refresh();
      await tester.pumpAndSettle();
      expect(path(), '/member/home');
      expect(find.byKey(const Key('role-tool-sessions')), findsOneWidget);
      expect(find.byKey(const Key('role-tool-members')), findsNothing);

      // Role removed: the card goes away.
      PermissionService.offlineGranted = const {};
      await PermissionService().refresh();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('role-tools')), findsNothing);
    });

    test('each permission maps to its own pages only', () {
      expect(roleToolsFor(const {}), isEmpty);
      expect(roleToolsFor({Perm.manageRoles}).map((t) => t.route),
          ['/manager/settings/roles']);
      expect(roleToolsFor({Perm.removeMembers}).map((t) => t.route),
          ['/manager/members']);
      for (final t in roleToolsFor(Perm.supported)) {
        if (t.route.startsWith('/manager')) {
          expect(delegatedManagerPath(t.route, Perm.supported.contains), isTrue,
              reason: t.route);
        }
      }
      // A delegated role manager can open a role to give it to people.
      expect(
          delegatedManagerPath(
              '/manager/roles/edit', {Perm.manageRoles}.contains),
          isTrue);
      expect(
          delegatedManagerPath(
              '/manager/roles/edit', const <String>{}.contains),
          isFalse);
    });

    testWidgets('a role removed while the phone was offline closes its pages when the app comes back',
        (tester) async {
      tallScreen(tester);
      asMember();
      PermissionService.offlineGranted = {Perm.viewMemberIds};
      await open(tester, '/member/home');
      await PermissionService().refresh();
      await tester.pumpAndSettle();
      appRouter.go('/manager/members');
      await tester.pumpAndSettle();
      expect(path(), '/manager/members');

      // The admin removes the role while this phone is offline: no live
      // update arrives, so the page is still open.
      PermissionService.offlineGranted = const {};
      await tester.pump(const Duration(seconds: 1));
      expect(path(), '/manager/members');

      // Back online / back in the app: permissions are read again and the
      // page closes without signing out.
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
      expect(PermissionService().granted, isEmpty);
      expect(path(), '/member/home');
      expect(find.byKey(const Key('role-tools')), findsNothing);
    });

    testWidgets('the role editor only offers permissions the app enforces',
        (tester) async {
      tallScreen(tester);
      asManager();
      await open(tester, '/manager/settings/roles');
      await tester.tap(find.text('New role'));
      await tester.pumpAndSettle();
      for (final p in Perm.supported) {
        expect(find.text(p), findsOneWidget, reason: p);
      }
      expect(find.text('reports.export_data'), findsNothing);
      expect(find.text('attendance.view_branch_logs'), findsNothing);
    });
  });

  group('Leaving and removal', () {
    testWidgets(
        'leaving a branch ends access and shows the message with an arrow to join or create',
        (tester) async {
      tallScreen(tester);
      asMember();
      await open(tester, '/member/settings/account');
      await tester.tap(find.byKey(const Key('leave-branch')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Your Kivora account stays'), findsOneWidget);
      await tester.tap(find.text('Leave branch').last);
      await tester.pumpAndSettle();

      expect(path(), '/branch/removed');
      expect(find.byKey(const Key('membership-ended-message')), findsOneWidget);
      expect(find.textContaining('no longer a member'), findsOneWidget);
      expect(KivoraService().currentBranchId, isNull);

      // Branch pages are closed.
      for (final p in [
        '/member/home',
        '/chat',
        '/messages',
        '/member/attendance'
      ]) {
        appRouter.go(p);
        await tester.pumpAndSettle();
        expect(path(), '/branch/removed', reason: p);
      }
      // Settings still work (history, deactivation).
      appRouter.go('/member/settings/account');
      await tester.pumpAndSettle();
      expect(path(), '/member/settings/account');

      appRouter.go('/branch/removed');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('membership-ended-continue')));
      await tester.pumpAndSettle();
      expect(path(), '/branch/gateway');
      expect(find.text('Join an Existing Branch'), findsOneWidget);
      expect(find.text('Create a New Branch'), findsOneWidget);
    });

    testWidgets(
        'removed by an admin: the same message, and opening the app goes there',
        (tester) async {
      tallScreen(tester);
      asMember();
      await open(tester, '/member/home');
      KivoraService().simulateRemovedFromBranch();
      await tester.pumpAndSettle();
      appRouter.go('/');
      await tester.pumpAndSettle();
      expect(path(), '/branch/removed');
    });

    test('branch admins cannot leave their own branch', () async {
      asManager();
      await expectLater(
          KivoraService().leaveCurrentBranch(), throwsA(isA<StateError>()));
    });
  });

  group('Membership request history', () {
    Future<MembershipApplicationModel> request() =>
        KivoraService().submitMembershipRequest(
          branchId: 'branch-west',
          inviteCode: 'WEST-2026',
          userName: 'New Person',
          userEmail: 'new.person@example.com',
          submittedData: const {'full_name': 'New Person'},
        );

    testWidgets('the waiting screen links to the request history',
        (tester) async {
      tallScreen(tester);
      KivoraService().setCurrentUser(
          email: 'new.person@example.com', name: 'New Person', role: 'guest');
      await request();
      await open(tester, '/branch/status');
      await tester.tap(find.byKey(const Key('open-request-history')));
      await tester.pumpAndSettle();
      // Pushed on top of the waiting screen, so back returns to it.
      expect(find.byType(MembershipAccountScreen), findsOneWidget);
      expect(find.text('Pending'), findsWidgets);
      expect(find.text('Cancel'),
          findsWidgets); // a pending request can be cancelled from here
    });

    testWidgets(
        'keeps pending, cancelled and accepted requests; one open request per branch',
        (tester) async {
      tallScreen(tester);
      KivoraService().setCurrentUser(
          email: 'new.person@example.com', name: 'New Person', role: 'guest');
      final first = await request();
      await request(); // sending again updates the same open request
      var history = await KivoraService().fetchMyMembershipRequests();
      expect(history.where((r) => r.isOpen), hasLength(1));
      expect(KivoraService().membershipStatus, 'pending');

      await open(tester, '/member/settings/account');
      expect(find.text('Pending'), findsWidgets);
      await tester.tap(find.byKey(Key('history-cancel-${history.first.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel request').last);
      await tester.pumpAndSettle();
      expect(find.text('Cancelled'), findsWidgets);
      expect(KivoraService().membershipStatus, isNot('pending'));

      // A new request after cancelling, then approved by an admin.
      final second = await request();
      expect(second.id, isNot(first.id));
      await KivoraService().approveApplication(second.id);
      history = await KivoraService().fetchMyMembershipRequests();
      expect(
          history.map((r) => r.status), containsAll(['approved', 'cancelled']));
      expect(history.first.status, 'approved');
      expect(history.firstWhere((r) => r.status == 'approved').decidedAt,
          isNotNull);
      // Pending access is not membership; approval is.
      expect(KivoraService().membershipStatus, 'approved');

      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('history-filter-approved')));
      await tester.pumpAndSettle();
      expect(find.text('Accepted'), findsWidgets);
      expect(
          find.text('Cancelled'), findsOneWidget); // only the filter chip label
    });
  });

  group('Home banner', () {
    testWidgets(
        'default text, branch text for everyone, and back to the default when cleared',
        (tester) async {
      tallScreen(tester);
      addTearDown(BranchProfileService().resetForTests);
      asMember();
      await open(tester, '/member/home');
      expect(
          find.text('Every presence builds a better tomorrow'), findsOneWidget);

      await BranchProfileService().update(
          'branch-west', {'banner_text': '  Welcome back, West Campus  '});
      await tester.pumpAndSettle();
      expect(find.text('Welcome back, West Campus'), findsOneWidget);

      await BranchProfileService()
          .update('branch-west', {'banner_text': '   '});
      await tester.pumpAndSettle();
      expect(
          find.text('Every presence builds a better tomorrow'), findsOneWidget);

      expect(
          () => BranchProfileService()
              .update('branch-west', {'banner_text': 'x' * 121}),
          throwsA(isA<StateError>()));
    });

    testWidgets('a long banner wraps without overflowing on a small phone',
        (tester) async {
      tallScreen(tester, size: const Size(320, 640));
      addTearDown(BranchProfileService().resetForTests);
      asMember();
      await BranchProfileService().load('branch-west');
      await BranchProfileService()
          .update('branch-west', {'banner_text': 'Long ' * 24});
      await open(tester, '/member/home');
      expect(find.byKey(const Key('home-banner-text')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Notifications', () {
    late void Function(BranchDataService)? previous;
    setUp(() {
      previous = BranchDataService.offlineFixtures;
      BranchDataService.offlineFixtures =
          (s) => s.loadOfflineFixtures(notifications: [
                for (var i = 0; i < 3; i++)
                  NotificationItem(
                      id: 'n$i',
                      category: 'system',
                      title: 'Note $i',
                      body: '',
                      isRead: i == 2,
                      createdAt: DateTime(2026, 12, i + 1)),
              ]);
    });
    tearDown(() => BranchDataService.offlineFixtures = previous);

    testWidgets('the bell shows unread notifications until they are read',
        (tester) async {
      tallScreen(tester);
      asMember();
      await open(tester, '/member/home');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('notification-badge-count')), findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key('notification-bell')),
              matching: find.text('2')),
          findsOneWidget);

      // Opening the list does not mark everything read.
      await tester.tap(find.byKey(const Key('notification-bell')));
      await tester.pumpAndSettle();
      expect(NotificationCenter().unread, 2);

      // Reading one lowers the count.
      await tester.tap(find.text('Note 1'));
      await tester.pumpAndSettle();
      expect(NotificationCenter().unread, 1);

      appRouter.go('/member/notifications');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mark-all-read')));
      await tester.pumpAndSettle();
      expect(NotificationCenter().unread, 0);

      appRouter.go('/member/home');
      await tester.pumpAndSettle();
      final badge =
          tester.widget<Badge>(find.byKey(const Key('notification-badge')));
      expect(badge.isLabelVisible, isFalse);
    });

    testWidgets(
        'a notification for a page the person no longer has access to explains it',
        (tester) async {
      tallScreen(tester);
      BranchDataService.offlineFixtures =
          (s) => s.loadOfflineFixtures(notifications: [
                NotificationItem(
                    id: 'r1',
                    category: 'system',
                    title: 'Open members',
                    body: '',
                    isRead: false,
                    payload: const {'route': '/manager/members'},
                    createdAt: DateTime(2026, 12, 1)),
              ]);
      asMember();
      await open(tester, '/member/notifications');
      await tester.tap(find.text('Open members'));
      await tester.pumpAndSettle();
      expect(
          find.text('You no longer have access to that page.'), findsOneWidget);
      expect(path(), '/member/notifications');
    });
  });

  group('Settings and account', () {
    testWidgets(
        'one entry per settings page: admin settings no longer repeat app settings',
        (tester) async {
      tallScreen(tester);
      asManager();
      await open(tester, '/manager/settings');
      expect(find.text('Account & app settings'), findsOneWidget);
      expect(find.text('Security & App Lock'), findsNothing);
      expect(find.text('Privacy Policy'), findsNothing);

      appRouter.go('/manager/profile/edit');
      await tester.pumpAndSettle();
      expect(path(), '/member/profile/edit');
    });

    testWidgets(
        'member profile lists Settings once and Security only inside Settings',
        (tester) async {
      tallScreen(tester);
      asMember();
      await open(tester, '/member/profile');
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Security & App Lock'), findsNothing);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Security & App Lock'), findsOneWidget);
      expect(find.text('Membership & account'), findsOneWidget);
    });

    testWidgets('deactivation needs the password and an explicit confirmation',
        (tester) async {
      tallScreen(tester);
      asMember();
      await open(tester, '/member/settings/account');
      await tester.tap(find.byKey(const Key('deactivate-account')));
      await tester.pumpAndSettle();
      FilledButton confirm() => tester
          .widget<FilledButton>(find.byKey(const Key('deactivate-confirm')));
      expect(confirm().onPressed, isNull);
      await tester.enterText(
          find.byKey(const Key('deactivate-password')), 'secret123');
      await tester.pump();
      expect(confirm().onPressed, isNull,
          reason: 'the checkbox is still unticked');
      await tester.tap(find.byKey(const Key('deactivate-understood')));
      await tester.pump();
      expect(confirm().onPressed, isNotNull);
      await tester.tap(find.byKey(const Key('deactivate-confirm')));
      await tester.pumpAndSettle();
      expect(KivoraService().isAuthenticated, isFalse);
      expect(path(), '/welcome');
    });
  });
}
