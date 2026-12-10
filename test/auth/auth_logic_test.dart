import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/services/auth_service.dart';
import 'package:my_app/services/password_rules.dart';
import 'package:my_app/services/session_routes.dart';

void main() {
  group('password rules', () {
    test('8+ characters, a letter and a number', () {
      expect(passwordMeetsRules('abcdefg1'), isTrue);
      expect(passwordMeetsRules('Parolă2026'), isTrue, reason: 'any alphabet counts as letters');
      expect(passwordMeetsRules('пароль12'), isTrue);
      expect(passwordMeetsRules('abc1'), isFalse, reason: 'too short');
      expect(passwordMeetsRules('abcdefgh'), isFalse, reason: 'no number');
      expect(passwordMeetsRules('12345678'), isFalse, reason: 'no letter');
      expect(passwordMeetsRules('!!!!!!!1'), isFalse, reason: 'symbols are not letters');
      expect(passwordMeetsRules(''), isFalse);
    });

    test('each rule is reported on its own (shown while typing)', () {
      final met = [for (final r in passwordRules) r.test('abc')];
      expect(met, [false, true, false]);
    });
  });

  group('messages never reveal whether an email has an account', () {
    test('sign in: unknown email and wrong password get the same words', () {
      for (final code in [
        'user-not-found',
        'wrong-password',
        'invalid-credential',
        'invalid-login-credentials',
        'user-disabled',
      ]) {
        expect(AuthMessages.signIn(code), AuthMessages.wrongCredentials, reason: code);
      }
      expect(AuthMessages.signIn('too-many-requests'), AuthMessages.tooMany);
      expect(AuthMessages.signIn('network-request-failed'), AuthMessages.offline);
      expect(AuthMessages.signIn('something-new'), AuthMessages.generic);
    });

    test('password reset: "sent" whether or not the account exists', () {
      expect(AuthMessages.reset('user-not-found'), isNull, reason: 'shown as sent');
      expect(AuthMessages.reset('something-new'), isNull);
      expect(AuthMessages.reset('invalid-email'), AuthMessages.badEmail, reason: 'only the format');
      expect(AuthMessages.reset('too-many-requests'), AuthMessages.tooMany);
      expect(AuthMessages.resetSent, startsWith('If an account exists'));
    });
  });

  group('which screens each account state may see', () {
    const memberScreens = ['/home', '/documents', '/world-map', '/chat/global', '/user/u2'];

    test('signed out: only the sign-in screens', () {
      for (final r in ['/language', '/sign-in', '/sign-up', '/forgot-password']) {
        expect(redirectFor(SessionStage.signedOut, r), isNull, reason: r);
      }
      for (final r in [...memberScreens, '/waiting', '/confirm-email', '/declined']) {
        expect(redirectFor(SessionStage.signedOut, r), '/sign-in', reason: r);
      }
    });

    test('every non-member state has exactly one screen', () {
      const only = {
        SessionStage.needsProfile: '/sign-up',
        SessionStage.unverified: '/confirm-email',
        SessionStage.pending: '/waiting',
        SessionStage.suspended: '/suspended',
        SessionStage.removed: '/declined',
      };
      for (final MapEntry(key: stage, value: screen) in only.entries) {
        expect(redirectFor(stage, screen), isNull, reason: '$stage stays');
        for (final r in [...memberScreens, '/sign-in', '/language', '/waiting', '/suspended']) {
          if (r == screen) continue;
          expect(redirectFor(stage, r), screen, reason: '$stage at $r');
        }
      }
    });

    test('approved: every member screen; the sign-in and state screens lead home', () {
      for (final r in memberScreens) {
        expect(redirectFor(SessionStage.approved, r), isNull, reason: r);
      }
      for (final r in ['/sign-in', '/sign-up', '/confirm-email', '/waiting', '/suspended', '/declined']) {
        expect(redirectFor(SessionStage.approved, r), '/home', reason: r);
      }
    });

    test('the splash screen and the loading moment are never redirected', () {
      expect(redirectFor(SessionStage.pending, '/splash'), isNull);
      expect(redirectFor(SessionStage.loading, '/home'), isNull);
    });

    test('after the splash', () {
      expect(startRouteFor(SessionStage.signedOut, languageChosen: false), '/language');
      expect(startRouteFor(SessionStage.signedOut, languageChosen: true), '/sign-in');
      expect(startRouteFor(SessionStage.approved, languageChosen: true), '/home');
      expect(startRouteFor(SessionStage.pending, languageChosen: true), '/waiting');
      expect(startRouteFor(SessionStage.removed, languageChosen: true), '/declined');
    });
  });
}
