import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/app.dart';
import 'package:kivora_app/core/routing/app_router.dart';
import 'package:kivora_app/core/services/auth_service.dart';
import 'package:kivora_app/core/services/kivora_service.dart';
import 'package:kivora_app/core/services/storage_service.dart';
import 'package:kivora_app/core/services/verification_session_service.dart';

/// Check-in sessions in the app (offline store, same rules as migration
/// 00021). The database rules themselves are tested against Postgres in
/// server/supabase/tests/rls_harness.mjs.
void main() {
  late DateTime now;

  setUp(() {
    StorageService.useMemoryOnlyForTests();
    AuthService().switchToDemoMode();
    KivoraService().resetToDefaults();
    VerificationSessionService().resetForTests();
    now = DateTime.now();
    CheckInClock.deviceNow = () => now;
  });
  tearDown(CheckInClock.reset);

  void tallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  void asMember() {
    KivoraService().setCurrentUser(
        email: 'member.alex@example.com', name: 'Alex Johnson', role: 'member', branchId: 'branch-west');
    KivoraService().setMembershipStatus('approved');
  }

  void asManager() => KivoraService()
      .setCurrentUser(email: 'manager@kivora.org', name: 'Branch Manager', role: 'manager', branchId: 'branch-west');

  Future<String> publish(String title, Duration fromNow, Duration length,
          {String branch = 'branch-west', List<String>? members}) =>
      VerificationSessionService().save(
          branchId: branch,
          title: title,
          startsAt: now.add(fromNow),
          endsAt: now.add(fromNow + length),
          memberIds: members,
          notes: 'Bring your ID card');

  Future<void> open(WidgetTester tester, String route) async {
    await tester.pumpWidget(const ProviderScope(child: KivoraApp()));
    await tester.pumpAndSettle();
    appRouter.go(route);
    await tester.pumpAndSettle();
  }

  testWidgets('member page groups sessions and offers Check In only while active', (tester) async {
    tallScreen(tester);
    asMember();
    final active = await publish('Staff meeting', const Duration(minutes: -5), const Duration(hours: 1));
    final upcoming = await publish('Morning assembly', const Duration(hours: 2), const Duration(hours: 1));
    final other = await publish('Other branch', const Duration(minutes: -5), const Duration(hours: 1), branch: 'branch-east');
    await open(tester, '/member/check-in');

    expect(find.text('Check-In'), findsOneWidget);
    expect(find.text('Active (1)'), findsOneWidget);
    expect(find.text('Upcoming (1)'), findsOneWidget);
    expect(find.byKey(Key('check-in-$other')), findsNothing, reason: 'sessions of another branch never show');
    expect(find.text('Bring your ID card'), findsNWidgets(2));
    expect(find.byKey(Key('check-in-button-$active')), findsOneWidget);
    expect(find.byKey(Key('check-in-button-$upcoming')), findsNothing, reason: 'no check-in before the start');
    expect(find.descendant(of: find.byKey(Key('check-in-$upcoming')), matching: find.text('Upcoming')), findsOneWidget);
    expect(find.descendant(of: find.byKey(Key('check-in-$active')), matching: find.text('Active')), findsOneWidget);
  });

  testWidgets('the Check In button turns off by itself at the end time', (tester) async {
    tallScreen(tester);
    asMember();
    final id = await publish('Quick roll call', const Duration(minutes: -1), const Duration(minutes: 2));
    await open(tester, '/member/check-in');
    expect(find.byKey(Key('check-in-button-$id')), findsOneWidget);

    // Nobody touches the page; the clock passes the end time.
    now = now.add(const Duration(minutes: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(Key('check-in-button-$id')), findsNothing);
    expect(find.descendant(of: find.byKey(Key('check-in-$id')), matching: find.text('Ended')), findsOneWidget);
    expect(find.text('Past (1)'), findsOneWidget);
    expect(() => VerificationSessionService().offlineCheckIn(id), throwsA(isA<StateError>()),
        reason: 'and the check-in itself is refused after the end');
  });

  testWidgets('the check-in page also turns its button off at the end time', (tester) async {
    tallScreen(tester);
    asMember();
    final id = await publish('Quick roll call', const Duration(minutes: -1), const Duration(minutes: 2));
    await open(tester, '/member/check-in');
    appRouter.go('/member/attendance/check-in',
        extra: CheckInTarget(sessionId: id, title: 'Quick roll call', endsAt: now.add(const Duration(minutes: 1))));
    await tester.pumpAndSettle();
    final button = find.byKey(const Key('check-in-submit'));
    expect(button, findsOneWidget);
    expect(find.text('Ready for verification'), findsOneWidget);

    now = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('This check-in session has ended.'), findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    expect(find.text('Verifying...'), findsNothing, reason: 'the button no longer does anything');
  });

  test('check-in rules: before start, during, twice, cancelled, not chosen, no session', () async {
    asMember();
    final upcoming = await publish('Later', const Duration(minutes: 10), const Duration(hours: 1));
    final active = await publish('Now', const Duration(minutes: -1), const Duration(hours: 1));
    final cancelled = await publish('Drill', const Duration(minutes: -1), const Duration(hours: 1));
    final notMine = await publish('Chosen only', const Duration(minutes: -1), const Duration(hours: 1),
        members: ['someone-else']);
    final svc = VerificationSessionService();

    expect(() => svc.offlineCheckIn(upcoming), throwsA(predicate((e) => '$e'.contains('not started'))));
    expect(svc.offlineCheckIn(active), 'You have successfully checked in for Now.');
    expect(svc.offlineCheckIn(active), 'You have already checked in for Now.');
    expect((await svc.participants(active)).where((p) => p.checkedIn).length, 1, reason: 'one record only');

    await svc.cancel(cancelled, reason: 'Rain');
    expect(() => svc.offlineCheckIn(cancelled), throwsA(predicate((e) => '$e'.contains('cancelled'))));
    expect(() => svc.save(branchId: 'branch-west', title: 'Drill', startsAt: now, endsAt: now.add(const Duration(hours: 2)), sessionId: cancelled),
        throwsA(isA<StateError>()), reason: 'a cancelled session cannot be edited or reopened');
    expect(() => svc.offlineCheckIn(notMine), throwsA(predicate((e) => '$e'.contains('not for you'))));
    expect(() => KivoraService().recordAttendance(action: 'check_in'),
        throwsA(predicate((e) => '$e'.contains('Choose a check-in session'))),
        reason: 'there is no check-in without a session');
    expect(
        () => svc.save(
            branchId: 'branch-west',
            title: 'Now',
            startsAt: now.add(const Duration(minutes: 5)),
            endsAt: now.add(const Duration(hours: 1)),
            sessionId: active),
        throwsA(predicate((e) => '$e'.contains('has started'))),
        reason: 'the start of a running session cannot move');
  });

  testWidgets('member checks in and the session shows Checked In', (tester) async {
    tallScreen(tester);
    asMember();
    final id = await publish('Staff meeting', const Duration(minutes: -5), const Duration(hours: 1));
    await open(tester, '/member/check-in');
    await tester.tap(find.byKey(Key('check-in-button-$id')));
    await tester.pumpAndSettle();
    expect(find.text('Staff meeting'), findsOneWidget); // check-in page title
    await tester.tap(find.byKey(const Key('check-in-submit')));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('You have successfully checked in for Staff meeting.'), findsOneWidget);

    appRouter.go('/member/check-in');
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(Key('check-in-$id')), matching: find.text('Checked In')), findsOneWidget);
    expect(find.byKey(Key('check-in-button-$id')), findsNothing);
    expect(find.byKey(Key('check-out-button-$id')), findsOneWidget);
  });

  testWidgets('members cannot open Manage Check-Ins', (tester) async {
    tallScreen(tester);
    asMember();
    await open(tester, '/manager/check-ins');
    expect(find.text('Manage Check-Ins'), findsNothing);
    expect(find.byKey(const Key('verification-new')), findsNothing);
  });

  testWidgets('admin publishes a session from Manage Check-Ins', (tester) async {
    tallScreen(tester);
    asManager();
    await open(tester, '/manager/check-ins');
    expect(find.text('Manage Check-Ins'), findsOneWidget);
    expect(find.text('No check-in sessions yet'), findsOneWidget);

    await tester.tap(find.byKey(const Key('verification-new')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-one-time')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('verification-title')), 'Morning assembly');
    await tester.enterText(find.byKey(const Key('verification-notes')), 'Bring your ID card');
    await tester.tap(find.byKey(const Key('verification-save')));
    await tester.pumpAndSettle();

    expect(find.text('Upcoming (1)'), findsOneWidget);
    expect(find.text('Morning assembly'), findsOneWidget);
    final saved = (await VerificationSessionService().overview('branch-west')).single;
    expect(saved.notes, 'Bring your ID card');
    expect(saved.branchId, 'branch-west');
    expect(saved.state, CheckInState.upcoming);
  });

  testWidgets('admin sees who checked in, who has not, and the totals', (tester) async {
    tallScreen(tester);
    asManager();
    final me = KivoraService().currentUserId;
    final id = await publish('Staff meeting', const Duration(minutes: -5), const Duration(hours: 1),
        members: [me, 'member-two']);
    VerificationSessionService().offlineCheckIn(id); // the manager's own check-in (offline user)
    await open(tester, '/manager/check-ins');
    expect(find.text('Active (1)'), findsOneWidget);
    expect(find.textContaining('1 checked in · 1 not checked in'), findsOneWidget);

    await tester.tap(find.byKey(Key('session-$id')));
    await tester.pumpAndSettle();
    Finder total(String key) => find.descendant(of: find.byKey(Key(key)), matching: find.byType(Text)).first;
    expect(tester.widget<Text>(total('total-expected')).data, '2');
    expect(tester.widget<Text>(total('total-checked-in')).data, '1');
    expect(tester.widget<Text>(total('total-missing')).data, '1');
    expect(find.text('Not checked in (1)'), findsOneWidget);
    expect(find.byKey(const Key('participant-member-two')), findsOneWidget);

    // Cancel: the session moves to Cancelled and refuses check-ins.
    await tester.tap(find.byKey(const Key('verification-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel session').last);
    await tester.pumpAndSettle();
    expect(find.text('Cancelled (1)'), findsOneWidget);
    expect(() => VerificationSessionService().offlineCheckIn(id), throwsA(predicate((e) => '$e'.contains('cancelled'))));
    expect((await VerificationSessionService().participants(id)).where((p) => p.checkedIn).length, 1,
        reason: 'the attendance already recorded is kept');
  });

  // ---------------- Recurring schedules ----------------

  Future<String> schedule(String title, List<int> days, List<CheckInSlot> slots,
          {int every = 1, DateTime? from, DateTime? until, List<String>? members}) =>
      VerificationSessionService().saveSchedule(
          branchId: 'branch-west',
          title: title,
          days: days,
          slots: slots,
          startsOn: from ?? DateTime(now.year, now.month, now.day),
          endsOn: until,
          weekInterval: every,
          memberIds: members);

  String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  test('schedule validation refuses impossible schedules', () async {
    final today = DateTime(now.year, now.month, now.day);
    String? v({String title = 'Roll call', List<int> days = const [1], List<CheckInSlot> slots = const [CheckInSlot('08:00', '09:00')],
            DateTime? from, DateTime? until, int every = 1, List<String>? members}) =>
        CheckInSchedule.validate(
            title: title, days: days, slots: slots, startsOn: from ?? today, endsOn: until, weekInterval: every, memberIds: members);
    expect(v(), isNull);
    expect(v(title: '  '), contains('title'));
    expect(v(days: []), contains('day'));
    expect(v(slots: []), contains('times'));
    expect(v(slots: [const CheckInSlot('09:00', '08:00')]), contains('after its start'));
    expect(v(slots: [const CheckInSlot('08:00', '10:00'), const CheckInSlot('09:30', '11:00')]), contains('overlap'));
    expect(v(until: today.subtract(const Duration(days: 1))), contains('last date'));
    expect(v(every: 5), contains('1 to 4'));
    expect(v(members: []), contains('member'));
    expect(() => schedule('Old', [1, 2, 3, 4, 5, 6, 7], [const CheckInSlot('08:00', '09:00')],
        from: today.subtract(const Duration(days: 1))), throwsA(predicate((e) => '$e'.contains('past'))));
  });

  test('daily schedule with morning and evening creates sessions for the next 7 days', () async {
    asMember();
    await schedule('Assembly', [1, 2, 3, 4, 5, 6, 7], [const CheckInSlot('00:00', '00:01'), const CheckInSlot('23:58', '23:59')]);
    final mine = await VerificationSessionService().mine();
    final assembly = mine.where((c) => c.session.title == 'Assembly').toList();
    // Today's 00:00 slot is over (unless the test runs in its first minute); 7 more days ahead.
    expect(assembly.length, inInclusiveRange(15, 16));
    expect(assembly.every((c) => c.session.endsAt.isAfter(now)), isTrue, reason: 'no session that already ended');
  });

  test('weekly, selected days and every-other-week rules', () async {
    asMember();
    final today = DateTime(now.year, now.month, now.day);
    await schedule('Weekly', [today.weekday], [const CheckInSlot('23:58', '23:59')]);
    final picked = [1, 3, 5];
    await schedule('Picked', picked, [const CheckInSlot('23:58', '23:59')]);
    await schedule('Fortnight', [1, 2, 3, 4, 5, 6, 7], [const CheckInSlot('23:58', '23:59')], every: 2);
    final mine = await VerificationSessionService().mine();
    List<DateTime> of(String t) => [for (final c in mine.where((c) => c.session.title == t)) c.session.startsAt];
    expect(of('Weekly').length, 2, reason: 'today and the same day next week');
    expect(of('Weekly').every((d) => d.weekday == today.weekday), isTrue);
    expect(of('Picked').every((d) => picked.contains(d.weekday)), isTrue);
    expect(of('Picked').length, inInclusiveRange(3, 4));
    final mondayNow = today.subtract(Duration(days: today.weekday - 1));
    expect(of('Fortnight').every((d) => d.difference(mondayNow).inDays < 7), isTrue,
        reason: 'the next week is skipped when repeating every 2 weeks');
  });

  test('sessions from a schedule follow every check-in rule and expire at the end', () async {
    asMember();
    final start = now.subtract(const Duration(minutes: 5));
    final end = now.add(const Duration(minutes: 5));
    if (start.day != now.day || end.day != now.day) return; // around midnight the slot would span two days
    await schedule('Live roll call', [now.weekday], [CheckInSlot(hm(start), hm(end))]);
    final svc = VerificationSessionService();
    final s = (await svc.mine()).firstWhere((c) => c.session.title == 'Live roll call' && c.session.startsAt.day == now.day);
    expect(svc.offlineCheckIn(s.session.id), 'You have successfully checked in for Live roll call.');
    expect(svc.offlineCheckIn(s.session.id), 'You have already checked in for Live roll call.');
    now = now.add(const Duration(minutes: 6));
    expect(() => svc.offlineCheckIn(s.session.id), throwsA(isA<StateError>()), reason: 'closed after the end');
  });

  test('pause removes upcoming sessions, resume brings them back, cancel is final', () async {
    asMember();
    final id = await schedule('Evening', [1, 2, 3, 4, 5, 6, 7], [const CheckInSlot('23:58', '23:59')]);
    final svc = VerificationSessionService();
    Future<int> count() async => (await svc.mine()).where((c) => c.session.title == 'Evening').length;
    expect(await count(), 8);
    await svc.setScheduleStatus(id, 'paused');
    expect(await count(), 0);
    expect((await svc.schedules('branch-west')).single.status, 'paused');
    await svc.setScheduleStatus(id, 'active');
    expect(await count(), 8);
    await svc.setScheduleStatus(id, 'cancelled');
    expect(await count(), 0);
    expect(() => svc.setScheduleStatus(id, 'active'), throwsA(isA<StateError>()));
  });

  testWidgets('admin creates a recurring schedule, then pauses it', (tester) async {
    tallScreen(tester);
    asManager();
    await open(tester, '/manager/check-ins');
    await tester.tap(find.byKey(const Key('verification-new')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-recurring')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('schedule-title')), 'Daily roll call');
    await tester.tap(find.byKey(const Key('repeat-selectedDays')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('day-1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('repeat-daily')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('slot-add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('slot-1')), findsOneWidget, reason: 'morning and evening');
    await tester.ensureVisible(find.byKey(const Key('schedule-save')));
    await tester.tap(find.byKey(const Key('schedule-save')));
    await tester.pumpAndSettle();

    expect(find.text('Recurring schedules (1)'), findsOneWidget);
    final sc = (await VerificationSessionService().schedules('branch-west')).single;
    expect(sc.days, [1, 2, 3, 4, 5, 6, 7]);
    expect(sc.slots.length, 2);
    expect(find.byKey(Key('schedule-${sc.id}')), findsOneWidget);
    expect(find.textContaining('Every day'), findsWidgets);

    await tester.tap(find.byKey(Key('schedule-pause-${sc.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('schedule-resume-${sc.id}')), findsOneWidget);
    expect((await VerificationSessionService().schedules('branch-west')).single.status, 'paused');
  });
}
