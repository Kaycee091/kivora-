// Widget tests for the forgot-password sheet (offline auth path; the email
// API is not called).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivora_app/core/services/auth_service.dart';
import 'package:kivora_app/features/authentication/widgets/password_reset_sheet.dart';

Future<void> _open(WidgetTester tester, {VoidCallback? onDone}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: Builder(builder: (context) {
      return TextButton(
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (_) => PasswordResetSheet(initialEmail: 'someone@example.com', onDone: onDone),
        ),
        child: const Text('open'),
      );
    })),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

TextField _field(WidgetTester tester, String key) => tester.widget<TextField>(
    find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField)).evaluate().isNotEmpty
        ? find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField))
        : find.byKey(Key(key)));

void main() {
  setUp(() => AuthService().switchToDemoMode());

  testWidgets('asks for the code, a new password and a confirmation, without revealing accounts', (tester) async {
    var done = false;
    await _open(tester, onDone: () => done = true);

    expect(find.byKey(const Key('reset-code')), findsNothing);
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();

    // Generic wording: the same whether or not the account exists.
    expect(find.textContaining('If an account exists for someone@example.com'), findsOneWidget);
    expect(find.byKey(const Key('reset-code')), findsOneWidget);
    expect(find.byKey(const Key('reset-password')), findsOneWidget);
    expect(find.byKey(const Key('reset-confirm')), findsOneWidget);

    // Both password fields start hidden and each has its own eye toggle.
    expect(_field(tester, 'reset-password').obscureText, isTrue);
    expect(_field(tester, 'reset-confirm').obscureText, isTrue);
    expect(find.byTooltip('Show password'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Show password').first);
    await tester.pump();
    expect(_field(tester, 'reset-password').obscureText, isFalse);
    expect(_field(tester, 'reset-confirm').obscureText, isTrue);

    // Field errors.
    await tester.enterText(find.byKey(const Key('reset-code')), '12');
    await tester.enterText(find.byKey(const Key('reset-password')), 'Str0ngPass!');
    await tester.enterText(find.byKey(const Key('reset-confirm')), 'Different1!');
    await tester.tap(find.text('Update password'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the 6-digit code from the email.'), findsOneWidget);
    expect(find.text('The passwords do not match.'), findsOneWidget);
    expect(done, isFalse);

    await tester.enterText(find.byKey(const Key('reset-code')), '123456');
    await tester.enterText(find.byKey(const Key('reset-confirm')), 'Str0ngPass!');
    await tester.tap(find.text('Update password'));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(find.byType(PasswordResetSheet), findsNothing);
  });

  testWidgets('rejects an invalid email before sending', (tester) async {
    await _open(tester);
    await tester.enterText(find.byKey(const Key('reset-email')), 'not-an-email');
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(find.byKey(const Key('reset-code')), findsNothing);
  });
}
