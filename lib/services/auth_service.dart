import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../config/policy.dart';
import 'push_service.dart';

/// Email + password accounts (docs/accounts.md). The account's status and role are
/// kept by the server (functions/accounts); this only signs in and out and asks the
/// server to record sign-up answers and check the email confirmation.
class AuthService {
  AuthService({FirebaseAuth? auth, FirebaseFunctions? functions})
      : _authOverride = auth,
        _functionsOverride = functions;

  final FirebaseAuth? _authOverride;
  final FirebaseFunctions? _functionsOverride;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;
  // same region as the functions (functions/index.js ACCOUNTS.region)
  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  Future<void> signIn(String email, String password) =>
      _auth.signInWithEmailAndPassword(email: email.trim(), password: password);

  /// Creates the sign-in (email + password) only; [completeSignUp] stores the rest.
  Future<void> createLogin(String email, String password) =>
      _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);

  /// The sign-up form's answers and consent → the private account (server side).
  Future<void> completeSignUp({
    required String name,
    required String country,
    required String countryCode,
    required String? cityId,
    required String language,
    required bool consent,
  }) async {
    await _functions.httpsCallable('completeSignUp').call<dynamic>({
      'name': name,
      'country': country,
      'countryCode': countryCode,
      'cityId': cityId,
      'language': language,
      'consent': consent,
      'policyVersion': policyVersion,
    });
  }

  Future<void> sendConfirmationEmail() async => _auth.currentUser?.sendEmailVerification();

  /// Asks Firebase whether the email is confirmed now; if so, tells the server, which
  /// turns the account into a request for the admins. → confirmed?
  Future<bool> checkEmailConfirmed() async {
    final user = _auth.currentUser;
    if (user == null) return false;
    await user.reload();
    if (!(_auth.currentUser?.emailVerified ?? false)) return false;
    await syncMyAccount();
    return true;
  }

  Future<void> syncMyAccount() async {
    await _functions.httpsCallable('syncMyAccount').call<dynamic>();
  }

  /// Never says whether the email has an account (see [AuthMessages.reset]).
  Future<void> sendPasswordReset(String email) =>
      _auth.sendPasswordResetEmail(email: email.trim());

  /// This phone stops receiving the person's notifications first (needs the sign-in).
  Future<void> signOut() async {
    await PushService.instance.forgetThisDevice();
    await _auth.signOut();
  }

  /// Delete my account: the password is checked again (Firebase re-sign-in, which the
  /// server requires from the last 5 minutes), then the server deletes everything.
  /// The caller signs out afterwards (see Session.expectOwnDeletion).
  /// Throws FirebaseAuthException for a wrong password, FirebaseFunctionsException when
  /// the server refuses (e.g. the last admin).
  Future<void> deleteMyAccount(String password) async {
    final user = _auth.currentUser;
    final email = user?.email;
    if (user == null || email == null) return;
    await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: email, password: password));
    await _functions.httpsCallable('deleteMyAccount').call<dynamic>();
  }
}

/// What the person is told when something goes wrong. Sign-in and password reset
/// never reveal whether an email has an account (with Firebase's email enumeration
/// protection the server doesn't say either).
class AuthMessages {
  static const wrongCredentials = 'Email or password is incorrect.';
  static const badEmail = 'Please enter a valid email address.';
  static const tooMany =
      'Too many attempts. Please wait a few minutes, or reset your password.';
  static const offline = 'No connection. Check your internet and try again.';
  static const generic = 'Something went wrong. Please try again.';
  static const resetSent =
      'If an account exists for this email, we have sent a link to reset the password. '
      'Check your inbox and spam folder.';
  static const emailTaken =
      "We couldn't create an account with this email. If you already have one, sign in "
      'or reset your password.';
  static const weakPassword = "This password doesn't meet the rules below.";

  static String _common(String code) => switch (code) {
        'invalid-email' => badEmail,
        'too-many-requests' => tooMany,
        'network-request-failed' => offline,
        _ => generic,
      };

  /// Sign in: every "this account / this password" case gets the same answer.
  static String signIn(String code) => switch (code) {
        'invalid-credential' || 'wrong-password' || 'user-not-found' || 'user-disabled' ||
        'invalid-login-credentials' =>
          wrongCredentials,
        _ => _common(code),
      };

  /// Password reset: null = show [resetSent], whether or not the email has an account.
  static String? reset(String code) => switch (code) {
        'invalid-email' || 'too-many-requests' || 'network-request-failed' => _common(code),
        _ => null,
      };

  static const deleted = 'Your account has been deleted.';
  static const wrongPassword = 'The password is incorrect.';

  /// Delete my account: the password check.
  static String reauth(String code) => switch (code) {
        'invalid-credential' || 'wrong-password' || 'invalid-login-credentials' => wrongPassword,
        _ => _common(code),
      };

  static String signUp(String code) => switch (code) {
        'email-already-in-use' => emailTaken,
        'weak-password' || 'password-does-not-meet-requirements' => weakPassword,
        _ => _common(code),
      };
}
