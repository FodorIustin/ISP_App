import 'package:cloud_firestore/cloud_firestore.dart';

/// Where an account stands (functions/accounts/logic.js has the same list).
/// A declined person has no account at all: they are deleted.
enum AccountStatus {
  /// Signed up; the email link has not been clicked yet.
  unverified,

  /// Email confirmed; waiting for an admin.
  pending,
  approved,
  suspended;

  static AccountStatus? parse(Object? value) {
    for (final s in values) {
      if (s.name == value) return s;
    }
    return null;
  }
}

/// Lowest to highest. A content reviewer is a separate flag, not a role.
enum AccountRole {
  teacher,
  leader,
  admin;

  static AccountRole parse(Object? value) {
    for (final r in values) {
      if (r.name == value) return r;
    }
    return AccountRole.teacher;
  }
}

/// The person's private account, `accounts/{uid}`: only they and admins can read it,
/// and only Cloud Functions write it. Their public profile is `users/{uid}` (AppUser),
/// which exists only once they are approved.
///
/// The app shows screens from this document, but security never depends on it: the
/// rules and functions trust only the sign-in token's claims. When those change, the
/// server increases [claimsVersion] and the app fetches a fresh token.
class Account {
  final String uid;
  final String email;

  /// null = a value this version of the app does not know (treated as not approved).
  final AccountStatus? status;
  final AccountRole role;
  final bool reviewer;

  /// What the person entered when signing up (copied to users/{uid} on approval).
  final String name;
  final String country;
  final String? countryCode;
  final String? cityId;
  final String language;

  final DateTime? consentAt;
  final String? policyVersion;
  final int claimsVersion;

  /// Sign-up, email confirmed, approved (null when not yet, or not known).
  final DateTime? createdAt;
  final DateTime? verifiedAt;
  final DateTime? approvedAt;

  const Account({
    required this.uid,
    required this.email,
    required this.status,
    this.role = AccountRole.teacher,
    this.reviewer = false,
    this.name = '',
    this.country = '',
    this.countryCode,
    this.cityId,
    this.language = 'English',
    this.consentAt,
    this.policyVersion,
    this.claimsVersion = 0,
    this.createdAt,
    this.verifiedAt,
    this.approvedAt,
  });

  factory Account.fromMap(String uid, Map<String, dynamic> data) {
    final profile = (data['profile'] as Map?)?.cast<String, dynamic>() ?? const {};
    return Account(
      uid: uid,
      email: data['email'] as String? ?? '',
      status: AccountStatus.parse(data['status']),
      role: AccountRole.parse(data['role']),
      reviewer: data['reviewer'] == true,
      name: profile['name'] as String? ?? '',
      country: profile['country'] as String? ?? '',
      countryCode: profile['countryCode'] as String?,
      cityId: profile['cityId'] as String?,
      language: profile['language'] as String? ?? 'English',
      consentAt: (data['consentAt'] as Timestamp?)?.toDate(),
      policyVersion: data['policyVersion'] as String?,
      claimsVersion: (data['claimsVersion'] as num?)?.toInt() ?? 0,
      createdAt: _date(data['createdAt']),
      verifiedAt: _date(data['verifiedAt']),
      approvedAt: _date(data['approvedAt']),
    );
  }

  factory Account.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      Account.fromMap(doc.id, doc.data() ?? const {});

  static DateTime? _date(Object? v) => v is Timestamp ? v.toDate() : null;

  bool get isApproved => status == AccountStatus.approved;
  bool get isAdmin => isApproved && role == AccountRole.admin;
}
