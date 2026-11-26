import 'dart:async';
import 'dart:io';

// comes with flutter_test
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/firebase_options.dart';
import 'package:my_app/models/map_stats.dart';
import 'package:my_app/providers/world_map_providers.dart';
import 'package:my_app/screens/world_map_screen.dart';
import 'package:my_app/services/emulators.dart';
import 'package:my_app/services/firestore_map_stats_repository.dart';
import 'package:my_app/services/map_stats_repository.dart';
import 'package:my_app/widgets/world_map_view.dart';

import 'map_test_helpers.dart';

class _Fake implements MapStatsRepository {
  final controller = StreamController<MapStats>();
  @override
  Stream<MapStats> watchStats() => controller.stream;
}

CountryStats ro(int teachers, int online) => CountryStats(
    code: 'RO', teachers: teachers, online: online, cities: const {}, otherCities: teachers);

void main() {
  group('mapStats document', () {
    test('a normal country', () {
      final s = CountryStats.fromPublic('RO', {
        'teachers': 7, 'online': 2, 'cities': {'1159151263': 3}, 'otherCities': 4,
      })!;
      expect((s.teachers, s.online, s.otherCities, s.isRestricted), (7, 2, 4, false));
      expect(s.cities, {'1159151263': 3});
    });
    test('restricted countries', () {
      final few = CountryStats.fromPublic('MN', {'teachersLabel': 'fewer_than_3'})!;
      expect((few.fewerThan3, few.online, few.isRestricted), (true, null, true));
      final total = CountryStats.fromPublic('KH', {'teachers': 4})!;
      expect((total.teachers, total.online, total.isRestricted), (4, null, true));
    });
    test('nothing to show', () {
      expect(CountryStats.fromPublic('XX', {}), isNull);
      expect(CountryStats.fromPublic('XX', {'teachers': 0}), isNull);
      expect(CountryStats.fromPublic('XX', {'teachers': 'many'}), isNull);
    });
  });

  group('status', () {
    late StreamController<bool> connected;
    late List<MapStats> got;
    late int connects;
    late bool internet;
    late StreamSubscription<MapStats> sub;
    late List<StreamController<MapStatsSnapshot>> sources;

    void start(FakeAsync async) {
      connected = StreamController<bool>();
      got = [];
      connects = 0;
      internet = true;
      sources = [];
      sub = liveStats(
        connect: () {
          connects++;
          sources.add(StreamController<MapStatsSnapshot>());
          return sources.last.stream;
        },
        connected: connected.stream,
        hasConnection: () async => internet,
      ).listen(got.add);
      async.flushMicrotasks();
    }

    void stop(FakeAsync async) {
      unawaited(sub.cancel());
      async.flushMicrotasks();
      expect(async.pendingTimers, isEmpty, reason: 'nothing keeps running');
    }

    void numbers(FakeAsync async, {bool cache = false, int online = 1}) {
      sources.last.add((countries: {'RO': ro(5, online)}, fromCache: cache));
      async.flushMicrotasks();
    }

    void refuse(FakeAsync async) {
      sources.last.addError('permission-denied');
      async.flushMicrotasks();
    }

    test('refused: unavailable (not offline), and not "loaded"', () => fakeAsync((async) {
          start(async);
          refuse(async);
          expect(got.last.status, MapStatsStatus.connecting);
          async.elapse(const Duration(seconds: 3));
          expect((got.last.status, got.last.loaded), (MapStatsStatus.unavailable, false));
          stop(async);
        }));

    test('retries after 30 s, 1 min, 2 min, 2 min; from 30 s again after a success',
        () => fakeAsync((async) {
              start(async);
              for (final wait in [30, 60, 120, 120]) {
                final before = connects;
                refuse(async);
                async.elapse(Duration(seconds: wait - 1));
                expect(connects, before, reason: 'waits $wait s');
                async.elapse(const Duration(seconds: 1));
                expect(connects, before + 1);
              }
              // cached numbers are not a success
              numbers(async, cache: true);
              final before = connects;
              refuse(async);
              async.elapse(const Duration(seconds: 119));
              expect(connects, before);
              async.elapse(const Duration(seconds: 1));
              expect(connects, before + 1);

              numbers(async);
              expect(got.last.status, MapStatsStatus.live);
              refuse(async);
              async.elapse(const Duration(seconds: 30));
              expect(connects, before + 2);
              stop(async);
            }));

    test('connection lost without internet: offline, last numbers kept, then live',
        () => fakeAsync((async) {
              start(async);
              numbers(async);
              expect(got.last.status, MapStatsStatus.live);
              internet = false;
              connected.add(false);
              async.flushMicrotasks();
              expect(got.last.status, MapStatsStatus.connecting);
              async.elapse(const Duration(seconds: 3));
              expect(got.last.status, MapStatsStatus.offline);
              expect((got.last.loaded, got.last.countries['RO']!.online), (true, 1));
              internet = true; // the phone is back, the server not yet
              async.elapse(const Duration(seconds: 31));
              expect(got.last.status, MapStatsStatus.unavailable);
              connected.add(true);
              async.flushMicrotasks();
              expect(got.last.status, MapStatsStatus.live);
              stop(async);
            }));

    test('opening: cached numbers, then live ones, without any note', () => fakeAsync((async) {
          start(async);
          connected.add(false);
          numbers(async, cache: true);
          connected.add(true);
          numbers(async, online: 2);
          async.elapse(const Duration(minutes: 5));
          expect(got.map((s) => s.status).toSet(),
              {MapStatsStatus.connecting, MapStatsStatus.live});
          expect(connects, 1);
          stop(async);
        }));

    test('offline from the start: says so even with no answer at all', () => fakeAsync((async) {
          start(async);
          internet = false;
          connected.add(false);
          async.elapse(const Duration(seconds: 3));
          expect((got.last.status, got.last.loaded), (MapStatsStatus.offline, false));
          stop(async);
        }));
  });

  group('screen', () {
    final g = loadTestGeometry();
    late _Fake fake;

    Future<void> pump(WidgetTester tester, MapStats first) async {
      noMotion(tester);
    await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      fake = _Fake()..controller.add(first);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          mapGeometryProvider.overrideWith((ref) async => g),
          mapStatsRepositoryProvider.overrideWithValue(fake),
          testRegionsOverride,
        ],
        child: const MaterialApp(home: WorldMapScreen()),
      ));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
    }

    Future<void> send(WidgetTester tester, MapStats s) async {
      fake.controller.add(s);
      await tester.pumpAndSettle();
    }

    testWidgets('open sheet and the numbers follow the data', (tester) async {
      await pump(tester, MapStats({'RO': ro(4, 1)}));
      ProviderScope.containerOf(tester.element(find.byType(WorldMapScreen)))
          .read(mapSelectionProvider.notifier)
          .selectCountry('RO');
      await tester.pumpAndSettle();
      expect(find.text('1'), findsOneWidget); // online now

      await send(tester, MapStats({'RO': ro(21, 2)}));
      expect(find.text('2'), findsOneWidget);
      expect(find.text('1'), findsNothing);
      final view = tester.widget<WorldMapView>(find.byType(WorldMapView));
      expect(view.stats['RO']!.teachers, 21); // was 4: one colour, the pin has the number
    });

    testWidgets('no teachers anywhere', (tester) async {
      await pump(tester, const MapStats({}));
      expect(find.text('No teachers on the map yet.'), findsOneWidget);
      await send(tester, MapStats({'RO': ro(1, 0)}));
      expect(find.text('No teachers on the map yet.'), findsNothing);
    });

    Future<void> selectFrance(WidgetTester tester) async {
      ProviderScope.containerOf(tester.element(find.byType(WorldMapScreen)))
          .read(mapSelectionProvider.notifier)
          .selectCountry('FR');
      await tester.pumpAndSettle();
    }

    testWidgets('offline: last numbers and a note; gone when back', (tester) async {
      await pump(tester, MapStats({'RO': ro(4, 1)}));
      expect(find.textContaining('offline'), findsNothing);
      await send(tester, MapStats({'RO': ro(4, 1)}, status: MapStatsStatus.connecting));
      expect(find.textContaining('offline'), findsNothing);
      await send(tester, MapStats({'RO': ro(4, 1)}, status: MapStatsStatus.offline));
      expect(find.textContaining('Showing the last numbers'), findsOneWidget);
      expect(tester.widget<WorldMapView>(find.byType(WorldMapView)).stats['RO']!.teachers, 4);
      await send(tester, MapStats({'RO': ro(4, 1)}));
      expect(find.textContaining('offline'), findsNothing);
    });

    testWidgets('refused: not "offline", and no claim that there are no teachers', (tester) async {
      await pump(tester,
          const MapStats({}, status: MapStatsStatus.unavailable, loaded: false));
      expect(find.text("Map numbers aren't available right now."), findsOneWidget);
      expect(find.textContaining('offline'), findsNothing);
      await selectFrance(tester);
      expect(find.text("The numbers couldn't be loaded."), findsOneWidget);
      expect(find.textContaining('No ISP teachers here'), findsNothing);
    });

    testWidgets('unavailable with the last numbers: a country without any is still "none"',
        (tester) async {
      await pump(tester, MapStats({'RO': ro(4, 1)}, status: MapStatsStatus.unavailable));
      await selectFrance(tester);
      expect(find.text('No ISP teachers here yet.'), findsOneWidget);
    });

    testWidgets('still opening: the sheet says it is loading', (tester) async {
      await pump(tester, const MapStats({}, status: MapStatsStatus.connecting, loaded: false));
      await selectFrance(tester);
      expect(find.text('Loading the numbers…'), findsOneWidget);
    });

    testWidgets('offline with nothing cached', (tester) async {
      await pump(tester, const MapStats({}, status: MapStatsStatus.offline, loaded: false));
      expect(find.textContaining('will appear when'), findsOneWidget);
      expect(find.textContaining('No teachers'), findsNothing);
    });
  });

  test('emulators are off unless asked for, and never use the real project', () {
    expect(useEmulators, isFalse);
    const o = emulatorOptions;
    expect(o.projectId, startsWith('demo-'));
    expect('${o.asMap}', isNot(contains('9f09d')));
    expect(o.apiKey, isNot(DefaultFirebaseOptions.ios.apiKey));
    expect(o.appId, isNot(DefaultFirebaseOptions.ios.appId));

    // set up natively with the same values, before any plugin
    final native = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    for (final v in [o.apiKey, o.appId, o.projectId, o.storageBucket!, o.databaseURL!]) {
      expect(native, contains('"$v"'));
    }
    expect(File('ios/Flutter/Release.xcconfig').readAsStringSync(),
        isNot(contains('EMULATOR_DART_DEFINES')));
  });

  test('emulator accounts are recognised', () {
    expect(isEmulatorEmail('ana@example.com'), isTrue);
    expect(isEmulatorEmail('someone@gmail.com'), isFalse);
    expect(isEmulatorEmail('x@notexample.com'), isFalse);
    expect(isEmulatorEmail(null), isFalse);
  });
}
