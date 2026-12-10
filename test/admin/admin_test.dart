// Accounts, Phase 4: admin screens and Delete my account, without Firebase (a stand-in
// AdminService records the calls; the real ones are tested against the emulators in
// functions/test-emulator/admin.emulator.test.js).
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/account.dart';
import 'package:my_app/models/admin_log_entry.dart';
import 'package:my_app/providers/admin_providers.dart';
import 'package:my_app/providers/city_providers.dart';
import 'package:my_app/screens/admin/people_screen.dart';
import 'package:my_app/screens/admin/person_screen.dart';
import 'package:my_app/screens/admin/requests_screen.dart';
import 'package:my_app/screens/delete_account_screen.dart';
import 'package:my_app/services/admin_service.dart';
import 'package:my_app/services/city_catalog.dart';
import 'package:my_app/services/session_routes.dart';

class _FakeAdmin extends AdminService {
  _FakeAdmin({this.me = 'admin1', this.fail});

  final String me;

  /// When set, every action fails with this server answer.
  final FirebaseFunctionsException? fail;
  final calls = <String>[];

  Future<void> _do(String what) async {
    calls.add(what);
    if (fail != null) throw fail!;
  }

  @override
  String? get myUid => me;
  @override
  Future<void> approve(String uid) => _do('approve $uid');
  @override
  Future<void> decline(String uid) => _do('decline $uid');
  @override
  Future<void> setRole(String uid, AccountRole role) => _do('role $uid ${role.name}');
  @override
  Future<void> setReviewer(String uid, bool reviewer) => _do('reviewer $uid $reviewer');
  @override
  Future<void> suspend(String uid) => _do('suspend $uid');
  @override
  Future<void> unsuspend(String uid) => _do('unsuspend $uid');
  @override
  Future<void> remove(String uid) => _do('remove $uid');
}

Account _acc(String uid, String name,
        {AccountStatus status = AccountStatus.approved,
        AccountRole role = AccountRole.teacher,
        bool reviewer = false}) =>
    Account(
      uid: uid,
      email: '$uid@example.com',
      status: status,
      role: role,
      reviewer: reviewer,
      name: name,
      country: 'Romania',
      countryCode: 'RO',
      createdAt: DateTime(2026, 12, 1),
    );

Widget _app(Widget home, List overrides) => ProviderScope(
      overrides: [
        cityCatalogProvider.overrideWith((ref) async => CityCatalog(const {})),
        ...overrides.cast(),
      ],
      child: MaterialApp(home: home),
    );

void main() {
  group('who may open the admin screens', () {
    test('approved admins only; everyone else goes home', () {
      for (final r in ['/admin', '/admin/requests', '/admin/people/abc', '/admin/log']) {
        expect(redirectFor(SessionStage.approved, r, isAdmin: true), isNull, reason: r);
        expect(redirectFor(SessionStage.approved, r), '/home', reason: r);
      }
      expect(redirectFor(SessionStage.pending, '/admin', isAdmin: true), '/waiting');
      expect(redirectFor(SessionStage.signedOut, '/admin'), '/sign-in');
      expect(redirectFor(SessionStage.approved, '/administrator'), isNull, reason: 'not an admin route');
      expect(redirectFor(SessionStage.approved, '/delete-account'), isNull);
    });
  });

  group('admin log in words', () {
    AdminLogEntry e(String action, [Map<String, dynamic> details = const {}]) => AdminLogEntry(
        id: 'x', action: action, actorName: 'Test Admin', targetName: 'Ana Pop', details: details);

    test('every action reads as a sentence', () {
      expect(e('approve').describe(), 'Test Admin approved Ana Pop');
      expect(e('decline').describe(), 'Test Admin declined Ana Pop');
      expect(e('set_role', {'from': 'teacher', 'to': 'leader'}).describe(),
          'Test Admin changed Ana Pop from Teacher to Leader');
      expect(e('set_reviewer', {'reviewer': true}).describe(), 'Test Admin made Ana Pop a content reviewer');
      expect(e('set_reviewer', {'reviewer': false}).describe(),
          'Test Admin removed the reviewer flag from Ana Pop');
      expect(e('suspend').describe(), 'Test Admin suspended Ana Pop');
      expect(e('unsuspend').describe(), 'Test Admin lifted the suspension of Ana Pop');
      expect(e('remove').describe(), 'Test Admin removed Ana Pop');
      expect(e('make_admin').describe(), 'Ana Pop became an admin (starter admin list)');
      expect(e('delete_own_account').describe(), 'Ana Pop deleted their own account');
      expect(e('set_sensitive_countries', {'countries': ['KH', 'MN']}).describe(),
          'Test Admin set the sensitive countries: KH, MN');
      expect(e('set_sensitive_countries', {'countries': []}).describe(),
          'Test Admin cleared the sensitive countries');
    });
  });

  group('people search', () {
    final ana = _acc('a', 'Ana Pop');
    final bea = _acc('b', 'Béa Admin', role: AccountRole.admin, reviewer: true);
    final cal = _acc('c', 'Cal', status: AccountStatus.suspended, role: AccountRole.leader);

    test('by name (accents ignored), email or country', () {
      expect(peopleMatch(ana, 'ana', PeopleFilter.all), isTrue);
      expect(peopleMatch(bea, 'bea', PeopleFilter.all), isTrue);
      expect(peopleMatch(cal, 'c@example', PeopleFilter.all), isTrue);
      expect(peopleMatch(ana, 'romania', PeopleFilter.all), isTrue);
      expect(peopleMatch(ana, 'zz', PeopleFilter.all), isFalse);
    });

    test('filters', () {
      expect([ana, bea, cal].where((a) => peopleMatch(a, '', PeopleFilter.admins)), [bea]);
      expect([ana, bea, cal].where((a) => peopleMatch(a, '', PeopleFilter.leaders)), [cal]);
      expect([ana, bea, cal].where((a) => peopleMatch(a, '', PeopleFilter.reviewers)), [bea]);
      expect([ana, bea, cal].where((a) => peopleMatch(a, '', PeopleFilter.suspended)), [cal]);
    });
  });

  group('Requests', () {
    testWidgets('approve at once; decline only after confirming', (tester) async {
      final admin = _FakeAdmin();
      await tester.pumpWidget(_app(const RequestsScreen(), [
        adminServiceProvider.overrideWithValue(admin),
        pendingAccountsProvider.overrideWith(
            (ref) => Stream.value([_acc('p1', 'Pia Pending', status: AccountStatus.pending)])),
        unconfirmedAccountsProvider.overrideWith((ref) => Stream.value(const <Account>[])),
      ]));
      await tester.pumpAndSettle();
      expect(find.text('Pia Pending'), findsOneWidget);
      expect(find.text('p1@example.com'), findsOneWidget);
      expect(find.text('Signed up 1 Dec 2026'), findsOneWidget);

      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(admin.calls, ['approve p1']);
      expect(find.text('Pia Pending is approved.'), findsOneWidget);

      await tester.tap(find.text('Decline'));
      await tester.pumpAndSettle();
      expect(find.text('Decline Pia Pending?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(admin.calls, ['approve p1'], reason: 'cancelled: nothing sent');

      await tester.tap(find.text('Decline'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Decline'));
      await tester.pumpAndSettle();
      expect(admin.calls, ['approve p1', 'decline p1']);
    });

    testWidgets('unconfirmed sign-ups can only be declined', (tester) async {
      await tester.pumpWidget(_app(const RequestsScreen(), [
        adminServiceProvider.overrideWithValue(_FakeAdmin()),
        pendingAccountsProvider.overrideWith((ref) => Stream.value(const <Account>[])),
        unconfirmedAccountsProvider.overrideWith(
            (ref) => Stream.value([_acc('u1', 'Uma', status: AccountStatus.unverified)])),
      ]));
      await tester.pumpAndSettle();
      expect(find.text('No one is waiting for approval.'), findsOneWidget);
      expect(find.text('Email not confirmed yet'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      expect(find.text('Decline'), findsOneWidget);
    });
  });

  group('Person', () {
    Future<_FakeAdmin> open(WidgetTester tester, Account a,
        {String me = 'admin1', FirebaseFunctionsException? fail}) async {
      final admin = _FakeAdmin(me: me, fail: fail);
      await tester.pumpWidget(_app(PersonScreen(uid: a.uid), [
        adminServiceProvider.overrideWithValue(admin),
        accountProvider(a.uid).overrideWith((ref) => Stream.value(a)),
      ]));
      await tester.pumpAndSettle();
      return admin;
    }

    testWidgets('role, reviewer, suspend', (tester) async {
      final admin = await open(tester, _acc('t1', 'Tom'));
      await tester.tap(find.text('Leader'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5)); // the "done" message bar goes away
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Suspend'));
      await tester.tap(find.text('Suspend'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Suspend'));
      await tester.pumpAndSettle();
      expect(admin.calls, ['role t1 leader', 'reviewer t1 true', 'suspend t1']);
    });

    testWidgets('a suspended person: Lift suspension', (tester) async {
      final admin = await open(tester, _acc('t2', 'Sam', status: AccountStatus.suspended));
      expect(find.text('Suspended'), findsOneWidget, reason: 'the tag');
      await tester.ensureVisible(find.text('Lift suspension'));
      await tester.tap(find.text('Lift suspension'));
      await tester.pumpAndSettle();
      expect(admin.calls, ['unsuspend t2']);
    });

    testWidgets('yourself: no suspend or remove; the server\'s refusal is shown', (tester) async {
      final admin = await open(tester, _acc('admin1', 'Test Admin', role: AccountRole.admin),
          fail: FirebaseFunctionsException(
              code: 'failed-precondition',
              message: 'This is the last admin. Make someone else an admin first.'));
      expect(find.text('Test Admin (you)'), findsOneWidget);
      expect(find.text('Suspend'), findsNothing);
      expect(find.text('Remove account'), findsNothing);
      await tester.tap(find.text('Teacher'));
      await tester.pumpAndSettle();
      expect(find.text('Stop being an admin?'), findsOneWidget);
      await tester.tap(find.text('Change my role'));
      await tester.pumpAndSettle();
      expect(admin.calls, ['role admin1 teacher']);
      expect(find.text('This is the last admin. Make someone else an admin first.'), findsOneWidget);
    });
  });

  group('Delete my account', () {
    testWidgets('says what goes; needs the password', (tester) async {
      await tester.pumpWidget(_app(const DeleteAccountScreen(), []));
      for (final line in deleteAccountExplanation) {
        expect(find.text(line), findsOneWidget);
      }
      final button = find.widgetWithText(FilledButton, 'Delete my account');
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'secret12');
      await tester.pump();
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    });
  });

  test('admin error messages', () {
    expect(
        adminErrorMessage(FirebaseFunctionsException(
            code: 'failed-precondition', message: 'This is the last admin. Make someone else an admin first.')),
        'This is the last admin. Make someone else an admin first.');
    expect(adminErrorMessage(FirebaseFunctionsException(code: 'permission-denied', message: 'x')),
        'Only admins can do this.');
    expect(adminErrorMessage(StateError('boom')), 'Something went wrong. Please try again.');
  });
}
