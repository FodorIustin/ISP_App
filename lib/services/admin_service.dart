import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/account.dart';
import '../models/admin_log_entry.dart';

/// What admins see and do (Admin screens). Reading uses Firestore directly (the rules
/// let approved admins read every account, the log and config/mapPrivacy); every change
/// goes through a Cloud Function (functions/accounts/admin.js), which checks again that
/// the caller is an admin and keeps the last admin safe.
///
/// Lists are filtered by one field and sorted here, so no extra Firestore index is needed.
class AdminService {
  AdminService({FirebaseFirestore? db, FirebaseFunctions? functions, FirebaseAuth? auth})
      : _dbOverride = db,
        _functionsOverride = functions,
        _authOverride = auth;

  final FirebaseFirestore? _dbOverride;
  final FirebaseFunctions? _functionsOverride;
  final FirebaseAuth? _authOverride;
  FirebaseFirestore get _db => _dbOverride ?? FirebaseFirestore.instance;
  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instanceFor(region: 'us-central1');
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

  Stream<List<Account>> _accounts(List<String> statuses, int Function(Account, Account) order) =>
      _db
          .collection('accounts')
          .where('status', whereIn: statuses)
          .snapshots()
          .map((s) => s.docs.map(Account.fromFirestore).toList()..sort(order));

  static int _oldestFirst(Account a, Account b) =>
      (a.createdAt ?? DateTime(3000)).compareTo(b.createdAt ?? DateTime(3000));
  static int _byName(Account a, Account b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());

  /// Requests: email confirmed, waiting. Oldest first (they have waited longest).
  Stream<List<Account>> pending() => _accounts(['pending'], _oldestFirst);

  /// Signed up, email not confirmed yet (deleted automatically after 7 days).
  Stream<List<Account>> unconfirmed() => _accounts(['unverified'], _oldestFirst);

  /// Members: approved and suspended, by name.
  Stream<List<Account>> people() => _accounts(['approved', 'suspended'], _byName);

  /// One account, live (null once it is deleted).
  Stream<Account?> account(String uid) => _db
      .doc('accounts/$uid')
      .snapshots()
      .map((s) => s.exists ? Account.fromFirestore(s) : null);

  /// Newest first.
  Stream<List<AdminLogEntry>> log({int limit = 200}) => _db
      .collection('adminLog')
      .orderBy('at', descending: true)
      .limit(limit)
      .snapshots()
      .map((s) => s.docs.map((d) => AdminLogEntry.fromMap(d.id, d.data())).toList());

  /// ISO codes of the countries whose map shows only a total (config/mapPrivacy).
  Stream<List<String>> sensitiveCountries() => _db.doc('config/mapPrivacy').snapshots().map(
        (s) => ((s.data()?['sensitiveCountries'] as List?) ?? const []).cast<String>()..sort(),
      );

  String? get myUid => _auth.currentUser?.uid;

  Future<void> _call(String name, Map<String, dynamic> data) =>
      _functions.httpsCallable(name).call<dynamic>(data);

  Future<void> approve(String uid) => _call('approveAccount', {'uid': uid});
  Future<void> decline(String uid) => _call('declineAccount', {'uid': uid});
  Future<void> setRole(String uid, AccountRole role) =>
      _call('setAccountRole', {'uid': uid, 'role': role.name});
  Future<void> setReviewer(String uid, bool reviewer) =>
      _call('setAccountReviewer', {'uid': uid, 'reviewer': reviewer});
  Future<void> suspend(String uid) => _call('suspendAccount', {'uid': uid});
  Future<void> unsuspend(String uid) => _call('unsuspendAccount', {'uid': uid});
  Future<void> remove(String uid) => _call('removeAccount', {'uid': uid});
  Future<void> setSensitiveCountries(List<String> codes) =>
      _call('setSensitiveCountries', {'countries': codes});
}

/// The sentence to show when an admin action fails. The server's own messages are
/// written for people ("This is the last admin. Make someone else an admin first.").
String adminErrorMessage(Object e) {
  if (e is FirebaseFunctionsException) {
    switch (e.code) {
      case 'failed-precondition':
      case 'invalid-argument':
      case 'not-found':
        return e.message ?? 'That is not possible right now.';
      case 'permission-denied':
        return 'Only admins can do this.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'No connection. Please try again.';
    }
  }
  return 'Something went wrong. Please try again.';
}
