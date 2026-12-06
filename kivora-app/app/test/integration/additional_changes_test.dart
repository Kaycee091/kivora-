import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/app.dart';
import 'package:kivora_app/core/routing/app_router.dart';
import 'package:kivora_app/core/services/auth_service.dart';
import 'package:kivora_app/core/services/branch_profile_service.dart';
import 'package:kivora_app/core/services/chat_service.dart';
import 'package:kivora_app/core/services/direct_message_service.dart';
import 'package:kivora_app/core/services/invite_link.dart';
import 'package:kivora_app/core/services/kivora_service.dart';
import 'package:kivora_app/core/services/preferences_service.dart';
import 'package:kivora_app/core/services/storage_service.dart';
import 'package:kivora_app/core/widgets/branch_header.dart';
import 'package:kivora_app/features/manager/screens/manager_members_list_screen.dart';
import 'package:kivora_app/features/manager/screens/report_detail_screen.dart';
import 'package:kivora_app/features/settings/screens/notification_settings_screen.dart';

/// The "additional changes" round: settings consolidation, theme, help and
/// privacy pages, notification switches, report drill-downs, invite links,
/// logo layout and personal-message deletion. Demo mode (no database).
void main() {
  setUp(() {
    StorageService.useMemoryOnlyForTests();
    AuthService().switchToDemoMode();
    KivoraService().resetToDefaults();
    InviteLink.resetForTests();
  });

  void asManager() => KivoraService()
      .setCurrentUser(email: 'manager@kivora.org', name: 'Branch Manager', role: 'manager', branchId: 'branch-west');

  void asMember() {
    KivoraService().setCurrentUser(
        email: 'member.alex@example.com', name: 'Alex Johnson', role: 'member', branchId: 'branch-west');
    KivoraService().setMembershipStatus('approved');
  }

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

  group('Settings and navigation', () {
    testWidgets('the dashboard Settings tab and Advanced Settings are one page called Settings', (tester) async {
      tallScreen(tester);
      asManager();
      await open(tester, '/manager/settings/branch');

      expect(appRouter.routerDelegate.currentConfiguration.uri.path, '/manager/settings');
      expect(find.text('Settings'), findsWidgets);
      expect(find.text('Advanced Settings'), findsNothing);
      expect(find.text('Permissions'), findsOneWidget);
      expect(find.text('Roles & permissions'), findsNothing);
      expect(find.text('Roles & Access'), findsNothing);
      expect(find.text('Active Branch'), findsNothing);
      // The audit log is still its own page.
      expect(find.text('Audit log'), findsOneWidget);
    });

    testWidgets('old help, privacy, about and permission links open the single shared pages', (tester) async {
      tallScreen(tester);
      asManager();
      await open(tester, '/manager/support');
      expect(appRouter.routerDelegate.currentConfiguration.uri.path, '/member/settings/help');
      expect(find.text('Help & Support'), findsWidgets);
      expect(find.text('Email support'), findsOneWidget);

      appRouter.go('/manager/privacy');
      await tester.pumpAndSettle();
      expect(appRouter.routerDelegate.currentConfiguration.uri.path, '/member/settings/privacy');
      expect(find.text('What we store'), findsOneWidget);
      // No claims the app does not back up.
      expect(find.textContaining('AES-256'), findsNothing);
      expect(find.textContaining('3 years'), findsNothing);

      appRouter.go('/manager/about');
      await tester.pumpAndSettle();
      expect(appRouter.routerDelegate.currentConfiguration.uri.path, '/member/settings/about');
      expect(find.text('Terms of Service'), findsNothing); // the old dead button is gone

      appRouter.go('/manager/permissions');
      await tester.pumpAndSettle();
      expect(appRouter.routerDelegate.currentConfiguration.uri.path, '/member/settings/permissions');
    });

    testWidgets('theme offers Default (light) and Dark; Default is the starting theme', (tester) async {
      tallScreen(tester);
      asMember();
      await open(tester, '/member/settings');

      expect(find.text('Default'), findsOneWidget);
      expect(find.text('System default'), findsNothing);
      expect(PreferencesService().themeMode, ThemeMode.light);

      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(PreferencesService().themeMode, ThemeMode.dark);
      await tester.tap(find.text('Default'));
      await tester.pumpAndSettle();
      expect(PreferencesService().themeMode, ThemeMode.light);

      // An old "system" choice is treated as Default.
      await PreferencesService().setThemeMode(ThemeMode.system);
      expect(PreferencesService().themeMode, ThemeMode.light);
    });
  });

  testWidgets('notification switches are saved and can be turned back on', (tester) async {
    tallScreen(tester);
    asMember();
    await open(tester, '/member/settings/notifications');

    expect(find.text('Phone notifications'), findsOneWidget);
    await tester.tap(find.byKey(const Key('notify-chat')));
    await tester.pumpAndSettle();
    expect((await NotificationPrefsService().load()).muted, contains('chat'));

    await tester.tap(find.byKey(const Key('notify-chat')));
    await tester.pumpAndSettle();
    expect((await NotificationPrefsService().load()).muted, isNot(contains('chat')));
  });

  testWidgets('every Reports box opens the matching records', (tester) async {
    tallScreen(tester);
    asManager();
    await open(tester, '/manager/reports');

    const titles = {
      'Late Arrivals': 'Late arrivals',
      'Total Records': 'All check-ins',
      'Needs Review': 'Needs review',
      'Sessions': 'Sessions',
      'Attendance Rate': 'Who attended',
      'On Time': 'On-time check-ins',
      'Avg. Duration': 'Time spent',
    };
    for (final e in titles.entries) {
      expect(find.byKey(const Key('report-period')), findsNothing);
      await tester.tap(find.byKey(Key('report-tile-${e.key}')));
      await tester.pumpAndSettle();
      expect(find.byType(ReportDetailScreen), findsOneWidget, reason: e.key);
      expect(tester.widget<ReportDetailScreen>(find.byType(ReportDetailScreen)).metric.title, e.value, reason: e.key);
      expect(find.byKey(const Key('report-period')), findsOneWidget, reason: e.key);
      appRouter.pop();
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const Key('report-tile-Total Members')));
    await tester.pumpAndSettle();
    expect(find.byType(ManagerMembersListScreen), findsOneWidget);
  });

  group('Invite links', () {
    test('links carry only a cleaned code', () {
      expect(InviteLink.clean(' kaycee2006 '), 'KAYCEE2006');
      expect(InviteLink.clean('bad code!'), isNull);
      expect(InviteLink.appLink('KAYCEE2006').toString(), 'kivora://app/join?code=KAYCEE2006');
      final text = InviteLink.message('KAYCEE2006', branchName: 'West Campus');
      expect(text, contains('kivora://app/join?code=KAYCEE2006'));
      expect(text, contains('West Campus'));
    });

    testWidgets('signed out: the code is kept and the person is sent to sign in first', (tester) async {
      tallScreen(tester);
      await open(tester, '/join?code=west-2026');
      expect(appRouter.routerDelegate.currentConfiguration.uri.path, '/welcome');
      expect(InviteLink.pendingCode, 'WEST-2026');
      // Nothing was joined by opening the link.
      expect(KivoraService().currentBranchId, isNull);
    });

    testWidgets('signed in: the join page opens with the code filled in, without joining', (tester) async {
      tallScreen(tester);
      KivoraService().setCurrentUser(email: 'new.person@example.com', name: 'New Person', role: 'guest');
      await open(tester, '/join?code=NOPE-0000');
      expect(appRouter.routerDelegate.currentConfiguration.uri.path, '/branch/discover');
      expect(find.byKey(const Key('invite-link-notice')), findsOneWidget);
      expect(find.text('NOPE-0000'), findsOneWidget);
      expect(InviteLink.pendingCode, isNull); // used once
      expect(KivoraService().membershipStatus, isNot('approved'));
    });
  });

  testWidgets('a large centred logo never covers the header buttons', (tester) async {
    tallScreen(tester, size: const Size(360, 800));
    addTearDown(BranchProfileService().resetForTests);
    asManager();
    final b = KivoraService().currentBranchId!;
    await BranchProfileService().load(b);
    await BranchProfileService().update(b, {
      'logo_position': 'center',
      'logo_size': 96,
      'display_name': 'A very long branch display name that will not fit',
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BranchHeader(actions: [
          IconButton(key: const Key('a1'), icon: const Icon(Icons.mail_outline), onPressed: () {}),
          IconButton(key: const Key('a2'), icon: const Icon(Icons.notifications_none), onPressed: () {}),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
    final brand = tester.getRect(find.byKey(const Key('branch-header-brand')));
    final a1 = tester.getRect(find.byKey(const Key('a1')));
    expect(brand.right <= a1.left, isTrue, reason: 'brand $brand overlaps actions $a1');
    expect(tester.getSize(find.byType(BranchHeader)).height, greaterThanOrEqualTo(96));
    expect(tester.takeException(), isNull);
  });

  test('voice notes are recognised whether or not the database stores their length', () {
    final base = ChatMessage(
      id: '1',
      branchId: 'b',
      senderId: 's',
      senderName: 'S',
      body: '',
      attachmentPath: 'b/s/1-voice-note-1.m4a',
      attachmentName: 'voice-note-1.m4a',
      attachmentMime: 'audio/mp4',
      createdAt: DateTime(2026),
    );
    expect(base.isVoice, isTrue);
    expect(ChatFiles.mimeFor('voice-note-2.webm'), 'audio/webm');
    expect(base.copyWith(deleted: true).isVoice, isFalse);
  });

  test('personal messages: delete for me hides, delete for everyone clears for both', () async {
    asManager();
    final dm = DirectMessageService()..resetForTests();
    final me = AuthService().currentUserId ?? 'me';
    final m1 = await dm.send('member-1', 'first');
    await dm.send('member-1', 'second');
    await dm.delete(m1, forEveryone: false);
    var thread = await dm.thread('member-1');
    expect(thread.map((m) => m.body), ['second']);

    await dm.delete(thread.single, forEveryone: true);
    thread = await dm.thread('member-1');
    expect(thread.single.deletedForEveryone, isTrue);
    expect(thread.single.body, isEmpty);
    expect(thread.single.senderId, me);
  });
}
