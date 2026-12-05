// Unit tests for the logic added in the feature update: app-lock PIN
// hashing, chat attachment rules, timetable validation, branch verification
// settings validation, greetings, announcements and member-ID sign-in input.
//
// These run against in-memory code paths only; they are not live database
// tests.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/core/l10n/strings.dart';
import 'package:kivora_app/core/services/app_lock_service.dart';
import 'package:kivora_app/core/services/auth_service.dart';
import 'package:kivora_app/core/services/branch_data_service.dart';
import 'package:kivora_app/core/services/branch_profile_service.dart';
import 'package:kivora_app/core/services/chat_service.dart';
import 'package:kivora_app/core/services/timetable_service.dart';
import 'package:kivora_app/core/utils/greeting.dart';
import 'package:kivora_app/core/widgets/announcement_card.dart';

void main() {
  group('PinHasher', () {
    setUp(() => PinHasher.iterations = 200);

    test('hashes are salted and never contain the PIN', () {
      final a = PinHasher.hash('482915');
      final b = PinHasher.hash('482915');
      expect(a, isNot(contains('482915')));
      expect(a, isNot(equals(b)), reason: 'each hash uses a fresh random salt');
      expect(a.startsWith(r'pbkdf2-sha256$200$'), isTrue);
    });

    test('verify accepts the right PIN and rejects others', () {
      final stored = PinHasher.hash('482915');
      expect(PinHasher.verify('482915', stored), isTrue);
      expect(PinHasher.verify('482916', stored), isFalse);
      expect(PinHasher.verify('482915', 'plain-text'), isFalse);
      expect(PinHasher.verify('482915', r'pbkdf2-sha256$0$AA==$AA=='), isFalse);
    });

    test('rejects weak or malformed PINs', () {
      expect(PinHasher.problem('12345'), isNotNull);
      expect(PinHasher.problem('12a456'), isNotNull);
      expect(PinHasher.problem('111111'), isNotNull);
      expect(PinHasher.problem('123456'), isNotNull);
      expect(PinHasher.problem('654321'), isNotNull);
      expect(PinHasher.problem('482915'), isNull);
    });
  });

  group('ChatFiles', () {
    test('allows common document and media types', () {
      expect(ChatFiles.problem('notes.PDF', 1000), isNull);
      expect(ChatFiles.problem('photo.jpeg', 1000), isNull);
      expect(ChatFiles.mimeFor('sheet.xlsx'), contains('spreadsheetml'));
    });

    test('rejects executables, empty files and files over 25 MB', () {
      expect(ChatFiles.problem('setup.exe', 1000), contains('not allowed'));
      expect(ChatFiles.problem('script.sh', 1000), contains('not allowed'));
      expect(ChatFiles.problem('noextension', 1000), contains('not allowed'));
      expect(ChatFiles.problem('a.pdf', 0), contains('empty'));
      expect(ChatFiles.problem('a.pdf', ChatFiles.maxBytes + 1), contains('25 MB'));
      expect(ChatFiles.problem('a.pdf', ChatFiles.maxBytes), isNull);
    });

    test('makes storage-safe names', () {
      expect(ChatFiles.safeName('../../etc/passwd'), isNot(contains('/')));
      expect(ChatFiles.safeName('My Report (final).pdf'), 'My_Report_final_.pdf');
      expect(ChatFiles.safeName('${'a' * 200}.pdf').length, 80);
    });

    test('formats sizes', () {
      expect(ChatFiles.formatSize(500), '500 B');
      expect(ChatFiles.formatSize(2048), '2 KB');
      expect(ChatFiles.formatSize(3 * 1024 * 1024), '3.0 MB');
    });
  });

  group('ChatService (offline store)', () {
    final chat = ChatService();
    setUp(chat.resetForTests);
    tearDown(chat.resetForTests);

    test('send needs an open chat and some content', () async {
      await expectLater(chat.send(body: 'hi'), throwsStateError);
      await chat.open('branch-1');
      await expectLater(chat.send(body: '   '), throwsStateError);
      await expectLater(chat.send(body: 'x' * 4001), throwsStateError);
      await expectLater(
        chat.send(attachment: ChatAttachment('virus.exe', Uint8List(10))),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('not allowed'))),
      );
    });

    test('send, pin, delete for everyone and delete for me', () async {
      await chat.open('branch-1');
      await chat.send(body: 'Hello branch', mentionAll: true);
      await chat.send(body: 'Second');
      expect(chat.messages.map((m) => m.body), containsAll(['Hello branch', 'Second']));
      final first = chat.messages.firstWhere((m) => m.body == 'Hello branch');
      expect(first.mentionAll, isTrue);

      await chat.setPinned(first.id, true);
      expect(chat.pinned.single.id, first.id);

      await chat.deleteForEveryone(first.id);
      expect(chat.messages.firstWhere((m) => m.id == first.id).deletedForEveryone, isTrue);
      expect(chat.pinned, isEmpty, reason: 'a deleted message is not shown as pinned');

      final second = chat.messages.firstWhere((m) => m.body == 'Second');
      await chat.deleteForMe(second.id);
      expect(chat.messages.any((m) => m.id == second.id), isFalse);
      await chat.refresh();
      expect(chat.messages.any((m) => m.id == second.id), isFalse, reason: 'hidden messages stay hidden');
    });
  });

  group('TimetableEntry', () {
    TimetableEntry entry({int day = 1, String activity = 'Maths', int sh = 9, int eh = 10}) => TimetableEntry(
          id: 'x',
          branchId: 'b',
          dayOfWeek: day,
          start: TimeOfDay(hour: sh, minute: 0),
          end: TimeOfDay(hour: eh, minute: 0),
          activity: activity,
        );

    test('validates day, activity and time order', () {
      expect(entry().problem, isNull);
      expect(entry(day: 0).problem, isNotNull);
      expect(entry(day: 8).problem, isNotNull);
      expect(entry(activity: '  ').problem, isNotNull);
      expect(entry(activity: 'a' * 121).problem, isNotNull);
      expect(entry(sh: 10, eh: 10).problem, contains('after the start'));
      expect(entry(sh: 11, eh: 10).problem, contains('after the start'));
    });

    test('round-trips through database rows', () {
      expect(TimetableEntry.formatTime(const TimeOfDay(hour: 7, minute: 5)), '07:05');
      final t = TimetableEntry.parseTime('14:30:00');
      expect([t.hour, t.minute], [14, 30]);
      final row = entry().toRow();
      expect(row['start_time'], '09:00');
      expect(row['class_name'], isNull);
    });
  });

  group('BranchProfile.validateChanges', () {
    test('location checks need coordinates within range', () {
      expect(BranchProfile.validateChanges({'verify_location': true, 'latitude': null, 'longitude': null}),
          contains('Set the branch location'));
      expect(BranchProfile.validateChanges({'latitude': 91.0, 'longitude': 3.0}), contains('valid latitude'));
      expect(BranchProfile.validateChanges({'latitude': 6.5, 'longitude': 181.0}), contains('valid latitude'));
      expect(BranchProfile.validateChanges({'verify_location': true, 'latitude': 6.5, 'longitude': 3.4}), isNull);
    });

    test('radius is capped at 10 km', () {
      expect(BranchProfile.validateChanges({'geofence_radius_meters': 10000}), isNull);
      expect(BranchProfile.validateChanges({'geofence_radius_meters': 10001}), isNotNull);
      expect(BranchProfile.validateChanges({'geofence_radius_meters': 0}), isNotNull);
    });

    test('Wi-Fi checks need at least one valid network', () {
      expect(BranchProfile.validateChanges({'verify_wifi': true, 'approved_wifi': []}), contains('at least one'));
      expect(
          BranchProfile.validateChanges({
            'verify_wifi': true,
            'approved_wifi': [
              {'ssid': 'Techverve', 'bssid': 'nope'}
            ]
          }),
          contains('aa:bb:cc'));
      expect(
          BranchProfile.validateChanges({
            'verify_wifi': true,
            'approved_wifi': [
              {'ssid': 'Techverve', 'bssid': null}
            ]
          }),
          isNull);
      expect(
          BranchProfile.validateChanges({
            'approved_wifi': List.generate(21, (i) => {'ssid': 'n$i', 'bssid': null})
          }),
          contains('20'));
    });

    test('branding values are checked', () {
      expect(BranchProfile.validateChanges({'brand_primary': 'teal'}), isNotNull);
      expect(BranchProfile.validateChanges({'brand_primary': '#0D9488'}), isNull);
      expect(BranchProfile.validateChanges({'logo_position': 'top'}), isNotNull);
      expect(BranchProfile.validateChanges({'display_name': 'x' * 61}), isNotNull);
    });
  });

  group('greetingFor', () {
    String at(int h) => greetingFor(DateTime(2026, 1, 1, h, 30));
    test('uses the local time of day', () {
      expect(at(5), 'Good morning');
      expect(at(11), 'Good morning');
      expect(at(12), 'Good afternoon');
      expect(at(16), 'Good afternoon');
      expect(at(17), 'Good evening');
      expect(at(2), 'Good evening');
    });
  });

  group('Announcements', () {
    test('stay recent for 24 hours', () {
      final now = DateTime(2026, 3, 2, 12);
      AnnouncementItem at(DateTime t) => AnnouncementItem(
          id: 'a', branchId: 'b', authorName: 'Admin', targetRole: 'all', title: 't', content: 'c', createdAt: t);
      expect(at(now.subtract(const Duration(hours: 23))).isRecent(now), isTrue);
      expect(at(now.subtract(const Duration(hours: 25))).isRecent(now), isFalse);
    });

    test('rows carry category and icon, with safe defaults', () {
      final base = {'id': 'a', 'branch_id': 'b', 'created_at': '2026-03-02T12:00:00Z'};
      final plain = AnnouncementItem.fromRow(base);
      expect(plain.category, 'general');
      expect(plain.icon, isNull);
      final tagged = AnnouncementItem.fromRow({...base, 'category': 'urgent', 'icon': '⚠️'});
      expect(tagged.category, 'urgent');
      expect(tagged.icon, '⚠️');
      expect(announcementCategory('urgent').label, 'Urgent');
      expect(announcementCategory('unknown').key, 'general');
    });
  });

  test('member ID sign-in input is exactly 6 digits', () {
    expect(AuthService.looksLikeMemberId('123456'), isTrue);
    expect(AuthService.looksLikeMemberId(' 123456 '), isTrue);
    expect(AuthService.looksLikeMemberId('12345'), isFalse);
    expect(AuthService.looksLikeMemberId('1234567'), isFalse);
    expect(AuthService.looksLikeMemberId('user@example.com'), isFalse);
  });

  test('French is offered and translates core labels, falling back to English', () {
    expect(AppStrings.supported.keys, containsAll(['en', 'fr']));
    addTearDown(() => AppStrings.setLocale('en'));
    AppStrings.setLocale('fr');
    expect(tr('Check In'), "Pointer l'arrivée");
    expect(tr('Fingerprint'), 'Empreinte digitale');
    expect(greetingFor(DateTime(2026, 1, 1, 9)), 'Bonjour');
    expect(tr('Some text without a translation'), 'Some text without a translation');
    AppStrings.setLocale('de');
    expect(AppStrings.code, 'en', reason: 'unsupported languages are not selectable');
  });
}
