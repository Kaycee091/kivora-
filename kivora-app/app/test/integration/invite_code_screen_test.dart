import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/core/services/auth_service.dart';
import 'package:kivora_app/core/services/kivora_service.dart';
import 'package:kivora_app/core/services/storage_service.dart';
import 'package:kivora_app/features/manager/screens/generate_invite_code_screen.dart';

/// The manager's invite code page, on the in-memory test store (no database).
void main() {
  const branchId = 'branch-west';
  final svc = KivoraService();

  setUp(() {
    StorageService.useMemoryOnlyForTests();
    AuthService().switchToDemoMode();
    svc.resetToDefaults();
    svc.setCurrentUser(email: 'manager@kivora.org', name: 'Branch Manager', role: 'manager', branchId: branchId);
  });

  group('invite code service rules', () {
    test('a duplicate code is rejected and the current code stays active', () async {
      await expectLater(
        svc.createInviteCode(branchId: branchId, code: 'kaycee2006'),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('already in use'))),
      );
      final active = await svc.getActiveInviteCodeForBranch(branchId);
      expect(active?.code, 'WEST-2026');
      expect(active?.isActive, isTrue);
    });

    test('badly formed codes and zero max uses are rejected', () async {
      for (final bad in ['AB', 'HAS SPACE', 'BAD!CODE', '-LEADING', 'TRAILING-', 'X' * 33]) {
        expect(KivoraService.inviteCodeProblem(bad.toUpperCase()), isNotNull, reason: bad);
        await expectLater(svc.createInviteCode(branchId: branchId, code: bad), throwsA(isA<StateError>()), reason: bad);
      }
      expect(KivoraService.inviteCodeProblem('WEST-2027'), isNull);
      await expectLater(
          svc.createInviteCode(branchId: branchId, code: 'ZERO-USES', maxUses: 0), throwsA(isA<StateError>()));
    });

    test('random codes use a clean branch prefix', () {
      expect(KivoraService.inviteCodePrefixFor('St. Mary\'s'), 'STM');
      expect(KivoraService.inviteCodePrefixFor('A B'), 'KIV');
      expect(KivoraService.inviteCodePrefixFor(null), 'KIV');
      final code = KivoraService.generateSecureRandomCode(prefix: KivoraService.inviteCodePrefixFor('West Campus'));
      expect(KivoraService.inviteCodeProblem(code), isNull);
      expect(code.startsWith('WES-'), isTrue);
    });

    test('reactivating a revoked code makes it the only active code', () async {
      final old = (await svc.getActiveInviteCodeForBranch(branchId))!;
      final replacement = await svc.createInviteCode(branchId: branchId, code: 'WEST-NEW-1');
      await svc.reactivateInviteCode(inviteCodeId: old.id, branchId: branchId);

      final codes = await svc.fetchInviteCodesForBranch(branchId);
      final active = codes.where((c) => c.isActive).toList();
      expect(active.map((c) => c.code), ['WEST-2026']);
      expect(codes.firstWhere((c) => c.id == replacement.id).isRevoked, isTrue);
      expect((await svc.validateInviteCodeDetailed('WEST-2026')).isValid, isTrue);
      expect((await svc.validateInviteCodeDetailed('WEST-NEW-1')).isValid, isFalse);
    });

    test('expired codes cannot be reactivated', () async {
      final expired = await svc.createInviteCode(
          branchId: branchId, code: 'WEST-OLD', expiresAt: DateTime.now().subtract(const Duration(days: 1)));
      await svc.revokeInviteCode(inviteCodeId: expired.id, branchId: branchId);
      await expectLater(
        svc.reactivateInviteCode(inviteCodeId: expired.id, branchId: branchId),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('expired'))),
      );
    });
  });

  group('invite code screen', () {
    String? copied;

    Future<void> pumpScreen(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      copied = null;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
        return null;
      });
      await tester.pumpWidget(const MaterialApp(home: GenerateInviteCodeScreen(branchId: branchId)));
      await tester.pumpAndSettle();
    }

    Future<void> openForm(WidgetTester tester) async {
      await tester.tap(find.text('Customize'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the active code and copies it', (tester) async {
      await pumpScreen(tester);
      expect(find.text('CURRENT INVITE CODE'), findsOneWidget);
      expect(find.text('WEST-2026'), findsWidgets);
      expect(find.text('ACTIVE'), findsOneWidget);
      expect(find.text('0 of 50 uses'), findsOneWidget);

      await tester.tap(find.text('Copy Code'));
      await tester.pumpAndSettle();
      expect(copied, 'WEST-2026');
      expect(find.text('Invite code "WEST-2026" copied'), findsOneWidget);
    });

    testWidgets('form validation: empty, bad format, duplicate and bad max uses', (tester) async {
      await pumpScreen(tester);
      await openForm(tester);

      await tester.tap(find.text('Save & Activate Code'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a code or tap Generate.'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'e.g. TECHVERVE-2026'), 'bad code');
      await tester.tap(find.text('Save & Activate Code'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Use only letters, numbers and dashes'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'e.g. TECHVERVE-2026'), 'west-2026');
      await tester.tap(find.text('Save & Activate Code'));
      await tester.pumpAndSettle();
      expect(find.textContaining('already used "WEST-2026"'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'e.g. TECHVERVE-2026'), 'WEST-2027');
      await tester.enterText(find.widgetWithText(TextField, '50'), '0');
      await tester.tap(find.text('Save & Activate Code'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a whole number of 1 or more.'), findsOneWidget);
      // Nothing was saved and no confirmation was asked for.
      expect(find.text('Confirm New Invite Code'), findsNothing);
      expect((await svc.getActiveInviteCodeForBranch(branchId))?.code, 'WEST-2026');
    });

    testWidgets('generate, confirm and activate a new code that replaces the old one', (tester) async {
      await pumpScreen(tester);
      await openForm(tester);

      await tester.tap(find.text('Generate'));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.widgetWithText(TextField, 'e.g. TECHVERVE-2026'));
      final generated = field.controller!.text;
      expect(generated.startsWith('WES-'), isTrue);
      expect(find.textContaining('Preview: $generated'), findsOneWidget);

      // Cancel keeps the old code.
      await tester.tap(find.text('Save & Activate Code'));
      await tester.pumpAndSettle();
      expect(find.textContaining('supersede your current active code "WEST-2026"'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect((await svc.getActiveInviteCodeForBranch(branchId))?.code, 'WEST-2026');

      await tester.tap(find.text('Save & Activate Code'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm & Activate'));
      await tester.pumpAndSettle();

      expect(find.text('Invite code "$generated" is now live and active!'), findsOneWidget);
      expect(find.text('All Invite Codes (2)'), findsOneWidget);
      expect(find.text('Revoked'), findsOneWidget);
      expect((await svc.validateInviteCodeDetailed(generated)).isValid, isTrue);
      expect((await svc.validateInviteCodeDetailed('WEST-2026')).isValid, isFalse);
    });

    testWidgets('unlimited uses and no expiry are saved as such', (tester) async {
      await pumpScreen(tester);
      await openForm(tester);
      await tester.enterText(find.widgetWithText(TextField, 'e.g. TECHVERVE-2026'), 'WEST-OPEN');
      await tester.tap(find.byType(Switch).at(0)); // Unlimited
      await tester.tap(find.byType(Switch).at(1)); // No expiry
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save & Activate Code'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm & Activate'));
      await tester.pumpAndSettle();

      final active = (await svc.getActiveInviteCodeForBranch(branchId))!;
      expect(active.code, 'WEST-OPEN');
      expect(active.maxUses, isNull);
      expect(active.expiresAt, isNull);
      expect(find.text('0 uses (Unlimited)'), findsOneWidget);
      expect(find.text('Never expires'), findsOneWidget);
    });

    testWidgets('revoke the active code, then reactivate it from the history', (tester) async {
      await pumpScreen(tester);
      await tester.tap(find.text('Revoke').first);
      await tester.pumpAndSettle();
      expect(find.text('Revoke Invite Code'), findsOneWidget);
      await tester.tap(find.text('Revoke Code'));
      await tester.pumpAndSettle();

      expect(find.text('Code "WEST-2026" has been revoked.'), findsOneWidget);
      expect(find.text('No Active Invite Code'), findsOneWidget);
      expect((await svc.validateInviteCodeDetailed('WEST-2026')).isValid, isFalse);

      await tester.tap(find.byTooltip('Reactivate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reactivate').last);
      await tester.pumpAndSettle();

      expect(find.text('Code "WEST-2026" has been reactivated.'), findsOneWidget);
      expect(find.text('CURRENT INVITE CODE'), findsOneWidget);
      expect((await svc.validateInviteCodeDetailed('WEST-2026')).isValid, isTrue);
    });

    testWidgets('expired codes offer no reactivate button', (tester) async {
      final old = await svc.createInviteCode(
          branchId: branchId, code: 'WEST-PAST', expiresAt: DateTime.now().subtract(const Duration(days: 2)));
      await svc.revokeInviteCode(inviteCodeId: old.id, branchId: branchId);
      await pumpScreen(tester);
      // WEST-2026 was revoked when WEST-PAST was created, so it can come back; WEST-PAST cannot.
      expect(find.byTooltip('Reactivate'), findsOneWidget);
      expect(find.text('No Active Invite Code'), findsOneWidget);
    });
  });
}
