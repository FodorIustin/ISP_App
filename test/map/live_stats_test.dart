import 'dart:async';
import 'dart:io';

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

  test('an error keeps the last numbers, marks them stale, and reconnects', () async {
    var connections = 0;
    final got = <MapStats>[];
    final sub = resilientStats(
      () => ++connections == 1
          ? Stream.multi((c) => c
              ..add(MapStats({'RO': ro(5, 1)}))
              ..addError('unavailable'))
          : Stream.value(MapStats({'RO': ro(5, 2)})),
      retryAfter: Duration.zero,
    ).listen(got.add);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect([for (final s in got) (s.stale, s.countries['RO']!.online)],
        [(false, 1), (true, 1), (false, 2)]);
    await sub.cancel();
  });

  test('a lost connection marks the numbers stale, even if Firestore says live', () async {
    final stats = StreamController<MapStats>();
    final connected = StreamController<bool>();
    final got = <bool>[];
    final sub = staleWhenDisconnected(stats.stream, connected.stream)
        .listen((s) => got.add(s.stale));
    Future<void> tick() => Future<void>.delayed(Duration.zero);
    stats.add(MapStats({'RO': ro(5, 1)}));
    await tick();
    for (final c in [true, false, true]) {
      connected.add(c);
      await tick();
    }
    expect(got, [false, true, false]);
    await sub.cancel();
  });

  group('screen', () {
    final g = loadTestGeometry();
    late _Fake fake;

    Future<void> pump(WidgetTester tester, MapStats first) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      fake = _Fake()..controller.add(first);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          mapGeometryProvider.overrideWith((ref) async => g),
          mapStatsRepositoryProvider.overrideWithValue(fake),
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

    testWidgets('open sheet and colours follow the numbers', (tester) async {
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
      expect(view.stats['RO']!.bucket, 3); // was 1
    });

    testWidgets('no teachers anywhere', (tester) async {
      await pump(tester, const MapStats({}));
      expect(find.text('No teachers on the map yet.'), findsOneWidget);
      await send(tester, MapStats({'RO': ro(1, 0)}));
      expect(find.text('No teachers on the map yet.'), findsNothing);
    });

    testWidgets('offline: last numbers and a note; gone when back', (tester) async {
      await pump(tester, MapStats({'RO': ro(4, 1)}));
      expect(find.textContaining('offline'), findsNothing);
      await send(tester, MapStats({'RO': ro(4, 1)}, stale: true));
      expect(find.textContaining('offline'), findsNothing); // not at once
      await tester.pump(const Duration(seconds: 3));
      expect(find.textContaining('Showing the last numbers'), findsOneWidget);
      expect(tester.widget<WorldMapView>(find.byType(WorldMapView)).stats['RO']!.teachers, 4);
      await send(tester, MapStats({'RO': ro(4, 1)}));
      expect(find.textContaining('offline'), findsNothing);
    });

    testWidgets('offline with nothing cached does not claim there are no teachers', (tester) async {
      await pump(tester, const MapStats({}, stale: true));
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
