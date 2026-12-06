import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/app.dart';
import 'package:kivora_app/core/routing/app_router.dart';
import 'package:kivora_app/core/services/auth_service.dart';
import 'package:kivora_app/core/services/kivora_service.dart';
import 'package:kivora_app/core/services/permission_service.dart';
import 'package:kivora_app/core/services/storage_service.dart';

/// Leave Branch and Deactivate Account on the Settings page itself (demo
/// mode). The database side (leave_branch, hand_over_branch, the last-admin
/// rule) is tested in server/supabase/tests/rls_harness.mjs.
void main() {
  setUp(() {
    StorageService.useMemoryOnlyForTests();
    AuthService().switchToDemoMode();
    KivoraService().resetToDefaults();
    PermissionService().resetForTests();
  });

  void tallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 2400);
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

  void asMember() {
    KivoraService().setCurrentUser(
        email: 'member.alex@example.com', name: 'Alex Johnson', role: 'member', branchId: 'branch-west');
    KivoraService().setMembershipStatus('approved');
  }

  void asManager() {
    KivoraService()
        .setCurrentUser(email: 'manager@kivora.org', name: 'Branch Manager', role: 'manager', branchId: 'branch-west');
    KivoraService().setMembershipStatus('approved');
  }

  testWidgets('both buttons are on Settings for an ordinary member', (tester) async {
    tallScreen(tester);
    asMember();
    await open(tester, '/member/settings');
    expect(find.byKey(const Key('settings-leave-branch')), findsOneWidget);
    expect(find.byKey(const Key('settings-deactivate-account')), findsOneWidget);
    expect(find.text('Leave Branch'), findsOneWidget);
    expect(find.text('Deactivate Account'), findsOneWidget);
  });

  testWidgets('Leave Branch from Settings: confirm, message, arrow to Join or Create; the account stays',
      (tester) async {
    tallScreen(tester);
    asMember();
    await open(tester, '/member/settings');
    await tester.ensureVisible(find.byKey(const Key('settings-leave-branch')));
    await tester.tap(find.byKey(const Key('settings-leave-branch')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your Kivora account stays'), findsOneWidget, reason: 'the dialog explains it');
    await tester.tap(find.text('Leave branch').last);
    await tester.pumpAndSettle();

    expect(path(), '/branch/removed');
    expect(find.text('You are no longer a member of this branch.'), findsOneWidget);
    expect(KivoraService().currentBranchId, isNull, reason: 'branch access ends');
    expect(KivoraService().isAuthenticated, isTrue, reason: 'the account is not deleted');

    appRouter.go('/member/attendance/history');
    await tester.pumpAndSettle();
    expect(path(), isNot('/member/attendance/history'), reason: 'branch pages are closed');

    appRouter.go('/branch/removed');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('membership-ended-continue')));
    await tester.pumpAndSettle();
    expect(path(), '/branch/gateway');
  });

  testWidgets('cancelling the Leave dialog changes nothing', (tester) async {
    tallScreen(tester);
    asMember();
    await open(tester, '/member/settings');
    await tester.ensureVisible(find.byKey(const Key('settings-leave-branch')));
    await tester.tap(find.byKey(const Key('settings-leave-branch')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(KivoraService().currentBranchId, 'branch-west');
    expect(path(), '/member/settings');
  });

  testWidgets('Deactivate Account from Settings needs the password and a tick, then signs out', (tester) async {
    tallScreen(tester);
    asMember();
    await open(tester, '/member/settings');
    await tester.ensureVisible(find.byKey(const Key('settings-deactivate-account')));
    await tester.tap(find.byKey(const Key('settings-deactivate-account')));
    await tester.pumpAndSettle();
    FilledButton confirm() => tester.widget<FilledButton>(find.byKey(const Key('deactivate-confirm')));
    expect(confirm().onPressed, isNull);
    await tester.enterText(find.byKey(const Key('deactivate-password')), 'secret123');
    await tester.tap(find.byKey(const Key('deactivate-understood')));
    await tester.pump();
    expect(confirm().onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('deactivate-confirm')));
    await tester.pumpAndSettle();
    expect(KivoraService().isAuthenticated, isFalse);
    expect(path(), '/welcome');
  });

  testWidgets('the branch admin must hand over before leaving', (tester) async {
    tallScreen(tester);
    asManager();
    await open(tester, '/member/settings');
    expect(find.text('Hand over and leave branch'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('settings-leave-branch')));
    await tester.tap(find.byKey(const Key('settings-leave-branch')));
    await tester.pumpAndSettle();
    expect(find.text('Hand over the branch'), findsOneWidget);

    final choices = find.byWidgetPredicate((w) => w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('handover-') &&
        (w.key as ValueKey<String>).value != 'handover-confirm');
    expect(choices, findsWidgets, reason: 'the members of the branch are offered');
    expect(tester.widget<FilledButton>(find.byKey(const Key('handover-confirm'))).onPressed, isNull,
        reason: 'nobody chosen yet');
    await tester.tap(choices.first);
    await tester.pump();
    await tester.tap(find.byKey(const Key('handover-confirm')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave branch').last);
    await tester.pumpAndSettle();
    expect(path(), '/branch/removed');
    expect(KivoraService().currentBranchId, isNull);
    expect(KivoraService().isAuthenticated, isTrue);
  });

  test('an admin cannot leave without handing over, and only to a member of the branch', () async {
    asManager();
    await expectLater(KivoraService().leaveCurrentBranch(), throwsA(isA<StateError>()));
    await expectLater(KivoraService().handOverAndLeave('nobody-here'), throwsA(isA<StateError>()));
    expect(KivoraService().currentBranchId, 'branch-west');
  });
}
