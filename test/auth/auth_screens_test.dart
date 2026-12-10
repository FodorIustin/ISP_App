import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/providers/account_providers.dart';
import 'package:my_app/screens/auth/forgot_password_screen.dart';
import 'package:my_app/screens/auth/sign_in_screen.dart';
import 'package:my_app/services/auth_service.dart';
import 'package:my_app/widgets/auth_widgets.dart';

/// Answers like Firebase: [accounts] exist with password 'right-pass1'.
class _FakeAuth extends AuthService {
  _FakeAuth(this.accounts);

  final Set<String> accounts;
  final resets = <String>[];

  @override
  Future<void> signIn(String email, String password) async {
    if (!accounts.contains(email)) throw FirebaseAuthException(code: 'user-not-found');
    if (password != 'right-pass1') throw FirebaseAuthException(code: 'wrong-password');
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    resets.add(email);
    if (!accounts.contains(email)) throw FirebaseAuthException(code: 'user-not-found');
  }
}

Future<void> _pump(WidgetTester tester, Widget screen, AuthService auth) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [authServiceProvider.overrideWithValue(auth)],
    child: MaterialApp(home: screen),
  ));
}

void main() {
  testWidgets('password field: show/hide, and the rules tick while typing', (tester) async {
    final c = TextEditingController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: PasswordField(controller: c, showRules: true)),
    ));
    bool obscured() => tester.widget<TextField>(find.byType(TextField)).obscureText;

    expect(obscured(), isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(obscured(), isFalse);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(obscured(), isTrue);

    expect(find.byIcon(Icons.check_circle), findsNothing);
    await tester.enterText(find.byType(TextField), 'abc');
    await tester.pump();
    expect(find.byIcon(Icons.check_circle), findsOneWidget, reason: 'a letter');
    await tester.enterText(find.byType(TextField), 'abcdefg1');
    await tester.pump();
    expect(find.byIcon(Icons.check_circle), findsNWidgets(3));
    expect(find.bySemanticsLabel('At least one number: done'), findsOneWidget);
  });

  testWidgets('sign in: unknown email and wrong password look the same', (tester) async {
    final auth = _FakeAuth({'ana@example.com'});
    await _pump(tester, const SignInScreen(), auth);

    Future<String> attempt(String email, String password) async {
      await tester.enterText(find.widgetWithText(TextField, 'Email'), email);
      await tester.enterText(find.widgetWithText(TextField, 'Password'), password);
      await tester.pump(); // the button turns on once both fields are filled
      await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'Sign in'));
      await tester.tap(find.widgetWithText(ElevatedButton, 'Sign in'));
      await tester.pumpAndSettle();
      return tester.widget<AuthMessage>(find.byType(AuthMessage)).text;
    }

    final unknown = await attempt('nobody@example.com', 'whatever1');
    final wrong = await attempt('ana@example.com', 'wrong-pass1');
    expect(unknown, AuthMessages.wrongCredentials);
    expect(wrong, unknown);
  });

  testWidgets('forgot password: the same answer whether or not the account exists', (tester) async {
    final auth = _FakeAuth({'ana@example.com'});
    await _pump(tester, const ForgotPasswordScreen(), auth);

    for (final email in ['ana@example.com', 'nobody@example.com']) {
      await tester.enterText(find.byType(TextField), email);
      await tester.pump();
      await tester.ensureVisible(find.byType(ElevatedButton));
      await tester.tap(find.byType(ElevatedButton));
      await tester.pumpAndSettle();
      expect(find.text(AuthMessages.resetSent), findsOneWidget, reason: email);
      expect(find.byWidgetPredicate((w) => w is AuthMessage && w.isError), findsNothing);
    }
    expect(auth.resets, ['ana@example.com', 'nobody@example.com']);
  });
}
