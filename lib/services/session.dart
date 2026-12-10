import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/account.dart';
import 'auth_service.dart';
import 'session_routes.dart';

export 'session_routes.dart' show SessionStage;

/// Who is signed in and where their account stands, for the router and the screens.
///
/// Follows the sign-in (Firebase Auth) and the person's own `accounts/{uid}` document.
/// When the server changes their status or role it updates both the sign-in token's
/// claims and that document; the document changing is the signal to fetch a fresh
/// token (security rules read the token, so the app must not keep an old one).
///
/// Nothing touches Firebase until [start] (the splash screen calls it), so widget
/// tests can build the app without Firebase.
class Session extends ChangeNotifier {
  Session({FirebaseAuth? auth, FirebaseFirestore? db, AuthService? service})
      : _authOverride = auth,
        _dbOverride = db,
        _serviceOverride = service;

  final FirebaseAuth? _authOverride;
  final FirebaseFirestore? _dbOverride;
  final AuthService? _serviceOverride;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;
  FirebaseFirestore get _db => _dbOverride ?? FirebaseFirestore.instance;
  AuthService get _service => _serviceOverride ?? AuthService();

  SessionStage _stage = SessionStage.loading;
  SessionStage get stage => _stage;

  Account? _account;

  /// The signed-in person's private account (null before sign-up is finished).
  Account? get account => _account;

  User? get user => _started ? _auth.currentUser : null;

  bool _started = false;
  bool _removed = false;
  bool _deletingOwn = false;
  String? _notice;

  /// A one-off note for the Sign in screen ("Your account has been deleted."); reading
  /// it clears it.
  String? takeNotice() {
    final n = _notice;
    _notice = null;
    return n;
  }

  /// The person is deleting their own account: when it disappears, go to Sign in with
  /// a note, not to the Declined screen.
  void expectOwnDeletion() => _deletingOwn = true;

  /// The deletion did not happen (wrong password, refused): back to normal.
  void cancelOwnDeletion() => _deletingOwn = false;

  /// The deletion succeeded (the app may not have noticed the account go yet); the
  /// caller signs out next. The flag stays on until then, so a late "account gone"
  /// event can't show the Declined screen.
  void ownDeletionDone() => _notice = 'Your account has been deleted.';
  bool _hadAccount = false;
  bool _syncAsked = false;
  StreamSubscription<User?>? _authSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _accountSub;
  Future<void> _queue = Future.value(); // events handled one at a time, in order
  final Completer<void> _known = Completer<void>();

  /// Starts following the sign-in. Safe to call more than once.
  void start() {
    if (_started) return;
    _started = true;
    _authSub = _auth.authStateChanges().listen((u) => _enqueue(() => _onUser(u)));
  }

  /// Completes once the stage is known (not loading). The splash screen waits for it.
  Future<void> get known => _known.future;

  void _enqueue(Future<void> Function() step) {
    _queue = _queue.then((_) => step()).catchError((Object e) {
      debugPrint('session: $e');
    });
  }

  void _set(SessionStage stage) {
    if (stage != SessionStage.loading && !_known.isCompleted) _known.complete();
    if (stage == _stage) return;
    _stage = stage;
    notifyListeners();
  }

  Future<void> _onUser(User? user) async {
    await _accountSub?.cancel();
    _accountSub = null;
    _account = null;
    _hadAccount = false;
    _syncAsked = false;
    if (user == null) {
      _deletingOwn = false;
      _set(_removed ? SessionStage.removed : SessionStage.signedOut);
      return;
    }
    _removed = false;
    _set(SessionStage.loading);

    // A sign-in saved on this phone may be stale: the account was deleted (declined or
    // removed while the app was closed; re-seeded emulators make new ids, see
    // scripts/seed-map-emulators.js). Then: signed out, back to Sign in. (iOS keeps
    // saved sign-ins in the keychain even when the app is deleted.)
    if (await _isGone(user, live: false)) return;

    _accountSub = _db.doc('accounts/${user.uid}').snapshots().listen(
          (snap) => _enqueue(() => _onAccount(user, snap)),
          onError: (Object e) => debugPrint('session account: $e'),
        );
  }

  Future<void> _onAccount(User user, DocumentSnapshot<Map<String, dynamic>> snap) async {
    if (_auth.currentUser?.uid != user.uid) return; // signed out in between
    if (!snap.exists) {
      _account = null;
      // it existed and is gone: declined or removed (or a sign-up never finished)
      if (_hadAccount && await _isGone(user, live: true)) return;
      _set(SessionStage.needsProfile);
      return;
    }
    _hadAccount = true;
    final account = Account.fromFirestore(snap);
    await _refreshTokenIfStale(user, account);
    final before = _account;
    _account = account;
    // a new role or reviewer flag: the screens (Admin row, admin routes) follow
    final rightsChanged = before != null &&
        (before.role != account.role || before.reviewer != account.reviewer);

    // the email link was clicked while the app was closed: tell the server once
    if (account.status == AccountStatus.unverified && user.emailVerified && !_syncAsked) {
      _syncAsked = true;
      unawaited(_service.syncMyAccount().catchError((Object e) => debugPrint('sync: $e')));
    }

    _set(switch (account.status) {
      AccountStatus.unverified => SessionStage.unverified,
      AccountStatus.pending => SessionStage.pending,
      AccountStatus.approved => SessionStage.approved,
      AccountStatus.suspended => SessionStage.suspended,
      // a status this app version doesn't know: never treated as a member
      null => SessionStage.pending,
    });
    if (rightsChanged) notifyListeners();
  }

  /// The token's claims (and confirmed-email flag) must match the account; if not,
  /// fetch a new token before the screens change (their reads need the new one).
  Future<void> _refreshTokenIfStale(User user, Account account) async {
    try {
      final claims = (await user.getIdTokenResult()).claims ?? const {};
      final stale = claims['status'] != account.status?.name ||
          claims['role'] != account.role.name ||
          (claims['reviewer'] == true) != account.reviewer ||
          (claims['email_verified'] == true) != user.emailVerified;
      if (stale) await user.getIdToken(true);
    } catch (e) {
      debugPrint('session token: $e'); // offline: the next change tries again
    }
  }

  static const _goneCodes = {'user-not-found', 'user-disabled'};
  static const _invalidCodes = {'user-token-expired', 'invalid-user-token'};

  /// Whether this sign-in is no longer usable; if so, signs out. [live]: the account
  /// disappeared while the app was open, so the person is shown the Declined screen;
  /// at start a stale sign-in simply leads to Sign in.
  Future<bool> _isGone(User user, {required bool live}) async {
    try {
      await user.reload();
      return false;
    } on FirebaseAuthException catch (e) {
      if (_goneCodes.contains(e.code)) {
        _removed = live && !_deletingOwn;
        if (_deletingOwn) _notice = 'Your account has been deleted.';
        await _auth.signOut(); // → _onUser(null) → removed (live) or signed out
        return true;
      }
      if (_invalidCodes.contains(e.code)) {
        await _auth.signOut(); // the sign-in is no longer valid: just sign in again
        return true;
      }
      return false; // offline and the like: carry on with what we have
    } catch (e) {
      debugPrint('session check: $e');
      return false;
    }
  }

  /// The person read the Declined screen: back to the normal signed-out start.
  void acknowledgeRemoved() {
    _removed = false;
    if (_stage == SessionStage.removed) _set(SessionStage.signedOut);
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _accountSub?.cancel();
    super.dispose();
  }
}

/// The app's one session (the router and the screens share it).
final appSession = Session();
