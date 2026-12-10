import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/account.dart';

void main() {
  test('reads accounts/{uid} as the server writes it', () {
    final consent = DateTime.utc(2026, 12, 10, 9);
    final a = Account.fromMap('u1', {
      'email': 'ana@example.com',
      'status': 'approved',
      'role': 'leader',
      'reviewer': true,
      'profile': {
        'name': 'Ana Pop',
        'country': 'Romania',
        'countryCode': 'RO',
        'cityId': '1159151263',
        'language': 'Romanian',
      },
      'consentAt': Timestamp.fromDate(consent),
      'policyVersion': '2026-12',
      'claimsVersion': 3,
    });
    expect(a.uid, 'u1');
    expect(a.status, AccountStatus.approved);
    expect(a.role, AccountRole.leader);
    expect(a.reviewer, isTrue);
    expect(a.name, 'Ana Pop');
    expect(a.countryCode, 'RO');
    expect(a.cityId, '1159151263');
    expect(a.language, 'Romanian');
    expect(a.consentAt!.isAtSameMomentAs(consent), isTrue);
    expect(a.claimsVersion, 3);
    expect(a.isApproved, isTrue);
    expect(a.isAdmin, isFalse);
  });

  test('unknown or missing values are never treated as approved or admin', () {
    final odd = Account.fromMap('u2', {'status': 'declined', 'role': 'superuser'});
    expect(odd.status, isNull);
    expect(odd.role, AccountRole.teacher);
    expect(odd.isApproved, isFalse);
    expect(odd.isAdmin, isFalse);

    final empty = Account.fromMap('u3', {});
    expect(empty.status, isNull);
    expect(empty.reviewer, isFalse);
    expect(empty.claimsVersion, 0);
    expect(empty.language, 'English');
  });

  test('an admin who is suspended is not an admin', () {
    final a = Account.fromMap('u4', {'status': 'suspended', 'role': 'admin'});
    expect(a.isAdmin, isFalse);
  });
}
