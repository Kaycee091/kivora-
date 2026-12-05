// Branch customization persistence and isolation, and profile photo rules.
// These use the app's in-memory store (no live database). Database-level
// isolation (RLS) is covered by server/supabase/tests/rls_harness.mjs.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/core/services/auth_service.dart';
import 'package:kivora_app/core/services/branch_profile_service.dart';
import 'package:kivora_app/core/services/chat_service.dart';
import 'package:kivora_app/core/services/kivora_service.dart';
import 'package:kivora_app/core/services/profile_service.dart';

void main() {
  setUp(() => AuthService().switchToDemoMode());

  group('Branch customization', () {
    final svc = BranchProfileService();
    setUp(svc.resetForTests);
    tearDown(svc.resetForTests);

    test('saved settings are read back and applied to the loaded branch', () async {
      await svc.load('branch-a');
      await svc.update('branch-a', {
        'display_name': 'Techverve Lagos',
        'brand_primary': '#7C3AED',
        'logo_position': 'center',
      });
      final again = await svc.fetch('branch-a');
      expect(again.shownName, 'Techverve Lagos');
      expect(again.logoPosition, 'center');
      expect(again.brandPrimary, const Color(0xFF7C3AED));
      expect(svc.current?.brandPrimary, const Color(0xFF7C3AED), reason: 'members of the branch see the change');
    });

    test('one branch never changes another', () async {
      await svc.update('branch-a', {
        'brand_primary': '#7C3AED',
        'verify_wifi': true,
        'approved_wifi': [
          {'ssid': 'A-net', 'bssid': null}
        ]
      });
      final b = await svc.fetch('branch-b');
      expect(b.brandPrimary, isNull, reason: 'untouched branches keep Kivora colours');
      expect(b.verifyWifi, isFalse);
    });

    test('invalid values are rejected and nothing is saved', () async {
      await svc.update('branch-a', {'geofence_radius_meters': 500});
      await expectLater(svc.update('branch-a', {'geofence_radius_meters': 20000}), throwsStateError);
      await expectLater(svc.update('branch-a', {'brand_primary': 'purple'}), throwsStateError);
      expect((await svc.fetch('branch-a')).radiusMeters, 500);
    });
  });

  group('Profile photo', () {
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, ...List.filled(64, 0)]);

    test('only real images within 5 MB are accepted', () async {
      final p = ProfileService();
      await expectLater(p.uploadAvatar(Uint8List.fromList(List.filled(64, 1))), throwsStateError);
      final big = Uint8List(ProfileService.maxAvatarBytes + 1)..setAll(0, png.sublist(0, 8));
      await expectLater(p.uploadAvatar(big), throwsStateError);
    });

    test('a new photo is stored on the profile and survives a reload', () async {
      final p = ProfileService();
      final url = await p.uploadAvatar(png);
      expect(url, endsWith('.png'));
      expect(p.profile?.avatarUrl, url);
      final reloaded = await p.load();
      expect(reloaded.avatarUrl, url);
    });
  });

  test("signing out forgets the previous account's chat and profile", () async {
    final chat = ChatService()..resetForTests();
    await chat.open('branch-a');
    await chat.send(body: 'from the first account');
    await ProfileService().load();
    expect(chat.messages, isNotEmpty);
    expect(ProfileService().profile, isNotNull);

    KivoraService().clearSession();
    await Future<void>.delayed(Duration.zero);
    expect(chat.messages, isEmpty);
    expect(chat.branchId, isNull);
    expect(ProfileService().profile, isNull);
    chat.resetForTests();
  });

  test('a branch code already used by another branch is not offered', () async {
    KivoraService().initializeDemoMode();
    expect(await KivoraService().isBranchCodeAvailable('west-2026'), isFalse, reason: 'case-insensitive');
    expect(await KivoraService().isBranchCodeAvailable('NEW-CODE-9'), isTrue);
  });
}
