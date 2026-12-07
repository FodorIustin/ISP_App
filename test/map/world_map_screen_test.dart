import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/providers/world_map_providers.dart';
import 'package:my_app/screens/world_map_screen.dart';
import 'package:my_app/services/map_camera.dart';
import 'package:my_app/services/map_projection.dart';
import 'package:my_app/services/map_stats_repository.dart';
import 'package:my_app/models/map_stats.dart';
import 'package:my_app/widgets/country_search_field.dart';
import 'package:my_app/widgets/country_stats_sheet.dart';
import 'package:my_app/widgets/world_map_overlay.dart';
import 'package:my_app/widgets/world_map_painter.dart';

import 'map_test_helpers.dart';

void main() {
  final g = loadTestGeometry();

  Future<void> pumpMap(WidgetTester tester, {bool motion = false}) async {
    if (!motion) noMotion(tester);
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        mapGeometryProvider.overrideWith((ref) async => g),
        mapStatsRepositoryProvider.overrideWithValue(const SampleMapStatsRepository()),
      ],
      child: const MaterialApp(home: WorldMapScreen()),
    ));
    if (motion) {
      // the online rings pulse for ever: never settles
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return;
    }
    await tester.pumpAndSettle();
  }

  /// A tap counts once a double tap is ruled out.
  Future<void> tapMap(WidgetTester tester, Offset at) async {
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  /// Text in the country sheet (the legend also says "Online now").
  Finder inSheet(String text) =>
      find.descendant(of: find.byType(CountryStatsSheet), matching: find.text(text));

  Matrix4 camera(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer))
      .transformationController!
      .value;

  /// Looks at a country from close by, so its pin is its own; returns where the pin is.
  Future<Offset> lookAt(WidgetTester tester, String code) async {
    final body = tester.getRect(find.byType(InteractiveViewer));
    tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!
        .value = MapCamera.centreOn(g.countries[code]!.label, 1.1, Offset.zero & body.size);
    await tester.pumpAndSettle();
    return body.center;
  }

  testWidgets('double tap zooms in; a swipe keeps gliding', (tester) async {
    await pumpMap(tester, motion: true);
    Future<void> run(int ms) async {
      for (var t = 0; t < ms; t += 16) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    final mid = tester.getCenter(find.byType(InteractiveViewer)) + const Offset(0, -150);
    final before = MapCamera.scaleOf(camera(tester));
    await tester.tapAt(mid);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(mid);
    await run(700);
    expect(MapCamera.scaleOf(camera(tester)), closeTo(before * 2.5, 1e-6));
    expect(find.byType(CountryStatsSheet), findsNothing, reason: 'nothing selected');

    await tester.fling(find.byType(InteractiveViewer), const Offset(-80, 0), 1200);
    final lifted = camera(tester).getTranslation().x;
    await run(1200);
    expect(camera(tester).getTranslation().x, lessThan(lifted - 40));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('selecting a country: haptic tick; a tap on a region selects its country',
      (tester) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await pumpMap(tester);
    final body = tester.getRect(find.byType(InteractiveViewer));
    await tapMap(tester, await lookAt(tester, 'RO'));
    expect(haptics, ['HapticFeedbackType.lightImpact']);
    final container = ProviderScope.containerOf(tester.element(find.byType(WorldMapScreen)));
    expect(container.read(mapSelectionProvider).country, 'RO');
    container.read(mapSelectionProvider.notifier).clear();
    await tester.pumpAndSettle();

    // in a county of Bulgaria (Haskovo): no names on regions, the tap selects Bulgaria
    await lookAt(tester, 'BG');
    await tapMap(
        tester, MapCamera.toScreen(camera(tester), MapProjection.project(25.6, 41.9)) + body.topLeft);
    expect(container.read(mapSelectionProvider).country, 'BG');
  });

  testWidgets('a tap on a disputed area does nothing', (tester) async {
    await pumpMap(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(WorldMapScreen)));
    final body = tester.getRect(find.byType(InteractiveViewer));
    await lookAt(tester, 'UA');
    final crimea = MapProjection.project(34.2, 45.2);
    await tapMap(tester, MapCamera.toScreen(camera(tester), crimea) + body.topLeft);
    expect(container.read(mapSelectionProvider).country, isNull, reason: 'nothing selected');
    // with a country selected, it stays selected
    container.read(mapSelectionProvider.notifier).selectCountry('RO');
    await tester.pumpAndSettle();
    await lookAt(tester, 'UA');
    await tapMap(tester, MapCamera.toScreen(camera(tester), crimea) + body.topLeft);
    expect(container.read(mapSelectionProvider).country, 'RO');
  });

  testWidgets('summary at the top; the borders remark is behind the info button', (tester) async {
    await pumpMap(tester);
    // Mongolia (restricted) is one of the 10 countries; 4+1+0+2+1+0+0+1+0 online
    expect(find.bySemanticsLabel('ISP teachers in 10 countries · 9 online now'), findsOneWidget);
    expect(find.textContaining('not authoritative'), findsNothing);
    expect(tester.getSize(find.ancestor(
            of: find.byTooltip('About this map'), matching: find.byType(SizedBox)).first),
        const Size(44, 44));
    await tester.tap(find.byTooltip('About this map'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not authoritative'), findsOneWidget);
    await tester.tap(find.byTooltip('About this map'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not authoritative'), findsNothing);
  });

  testWidgets('tap a cluster: zooms in until it comes apart, selects nothing', (tester) async {
    await pumpMap(tester);
    MapOverlay overlay() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<WorldMapOverlayPainter>()
        .single
        .overlay;
    final body = tester.getRect(find.byType(InteractiveViewer));
    final (cluster, at) =
        overlay().pinsAt(camera(tester), null).firstWhere((p) => p.$1.isCluster);
    final codes = {for (final m in cluster.members) m.code};
    await tapMap(tester, at + body.topLeft);
    expect(find.byType(CountryStatsSheet), findsNothing);
    // apart: separate bubbles, or (zoomed in this far) the countries' city pins
    final m = camera(tester);
    final after = overlay().pinsAt(m, null);
    final withPins = {
      for (final c in overlay().cityPinsAt(MapCamera.scaleOf(m), null))
        if (codes.contains(c.code)) c.code,
    };
    expect(after.where((p) => p.$1.members.any((m) => codes.contains(m.code))).length +
            withPins.length,
        greaterThan(1));
  });

  testWidgets('opens settling into the world view, then pins drop in and online rings pulse; '
      'not with "reduce motion"', (tester) async {
    Matrix4 cameraNow() => camera(tester);
    Future<(double, bool)> open({Duration wait = const Duration(milliseconds: 200)}) async {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          mapGeometryProvider.overrideWith((ref) async => g),
          mapStatsRepositoryProvider.overrideWithValue(const SampleMapStatsRepository()),
          ],
        child: const MaterialApp(home: WorldMapScreen()),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump(wait);
      final p = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((c) => c.painter)
          .whereType<MapOnlinePainter>()
          .single;
      return (p.drop.value, p.pulse.isAnimating);
    }

    // settling (0.8 s, from slightly zoomed out): the bubbles wait for it
    final (waiting, _) = await open();
    expect(waiting, 0);
    final body = tester.getSize(find.byType(InteractiveViewer));
    final world = MapCamera.world(body, g.size);
    expect(MapCamera.scaleOf(cameraNow()), lessThan(MapCamera.scaleOf(world)));
    await tester.pump(const Duration(milliseconds: 700)); // settled
    expect(cameraNow().storage, world.storage);
    await tester.pump(const Duration(milliseconds: 200));
    final p = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<MapOnlinePainter>()
        .single;
    expect(p.drop.value, inExclusiveRange(0, 1)); // dropping in
    expect(p.pulse.isAnimating, isTrue);
    await tester.pump(const Duration(seconds: 2));
    noMotion(tester);
    expect(await open(), (1.0, false));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Explore: flies through the ISP countries west to east; touching the map ends it',
      (tester) async {
    await pumpMap(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(WorldMapScreen)));
    await tester.tap(find.text('Explore'));
    await tester.pumpAndSettle();
    final stops = container.read(mapTourProvider)!.stops;
    expect(stops.toSet(), SampleStats.codes.toSet());
    final xs = [for (final c in stops) g.countries[c]!.label.dx];
    expect(xs, orderedEquals([...xs]..sort()), reason: 'west to east');
    expect(find.text('Exploring · 1 of ${stops.length}'), findsOneWidget);
    expect(container.read(mapSelectionProvider).country, stops.first);
    expect(find.byType(CountryStatsSheet), findsNothing, reason: 'the card, not the sheet');
    expect(find.text('Explore'), findsNothing);

    await tester.tap(find.byTooltip('Next country'));
    await tester.pumpAndSettle();
    expect(find.text('Exploring · 2 of ${stops.length}'), findsOneWidget);
    expect(container.read(mapSelectionProvider).country, stops[1]);
    await tester.tap(find.byTooltip('Previous country'));
    await tester.pumpAndSettle();
    expect(container.read(mapSelectionProvider).country, stops.first);

    // it moves on by itself
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(container.read(mapSelectionProvider).country, stops[1]);

    // a touch on the map ends it; the country stays selected, its sheet opens
    final body = tester.getRect(find.byType(InteractiveViewer));
    final gesture = await tester.startGesture(body.topCenter + const Offset(0, 60));
    await tester.pump();
    expect(container.read(mapTourProvider), isNull);
    await gesture.moveBy(const Offset(40, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(container.read(mapSelectionProvider).country, stops[1]);
    expect(find.byType(CountryStatsSheet), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(container.read(mapSelectionProvider).country, stops[1], reason: 'no more steps');
  });

  testWidgets('Explore: closing the card ends the tour and goes back to the world',
      (tester) async {
    await pumpMap(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(WorldMapScreen)));
    final body = tester.getSize(find.byType(InteractiveViewer));
    await tester.tap(find.text('Explore'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('End the tour'));
    await tester.pumpAndSettle();
    expect(container.read(mapTourProvider), isNull);
    expect(container.read(mapSelectionProvider).country, isNull);
    expect(camera(tester).storage, MapCamera.world(body, g.size).storage);
  });

  testWidgets('city pins pop in when they appear (and a light tick)', (tester) async {
    await pumpMap(tester);
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    final o = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<WorldMapOverlayPainter>()
        .single
        .overlay;
    expect(o.poppingPins, isEmpty, reason: 'no pins at the world view');
    await lookAt(tester, 'RO'); // close enough for city pins
    expect(o.poppingPins, isNotEmpty);
    expect(o.poppingPins, containsAll(o.cityPins.where((c) => c.code == 'RO').map((c) => c.city.id)));
    // (with "reduce motion" no tick; this test runs with it on)
    expect(haptics, isEmpty);
  });

  testWidgets('tap a country → sheet with totals, cities; close → gone', (tester) async {
    await pumpMap(tester);

    final ro = await lookAt(tester, 'RO');
    await tapMap(tester, ro);
    expect(find.text('Romania'), findsOneWidget);
    expect(find.text('42'), findsOneWidget); // teachers
    expect(inSheet('Online now'), findsOneWidget);
    expect(find.text('Bucharest'), findsOneWidget);
    expect(find.text('Other cities'), findsOneWidget);

    await tester.tap(find.text('Cluj-Napoca'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Romania'), findsNothing);
  });

  testWidgets('the map is flat: one land colour, no styles, no region lines', (tester) async {
    await pumpMap(tester);
    final painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<WorldMapPainter>()
        .single;
    expect(painter.palette.fillFor(hasTeachers: false), const Color(0xFFDEDAD2));
    expect(painter.effects, isNotNull, reason: 'the cached land shadow and glow');
    expect(painter.effects!.shadow, isNotNull);
    expect(painter.effects!.glow, isNotNull, reason: 'the sample has countries with teachers');
    expect(find.byIcon(Icons.layers_outlined), findsNothing, reason: 'no style switch');
    expect(find.textContaining('Did you know', findRichText: true), findsNothing);
    // the sea: a gradient fixed to the screen, behind the moving map
    final sea = tester.widgetList<DecoratedBox>(find.byType(DecoratedBox)).where(
        (b) => (b.decoration as BoxDecoration?)?.gradient is RadialGradient);
    expect(sea, hasLength(1));
    expect(find.ancestor(of: find.byWidget(sea.single), matching: find.byType(InteractiveViewer)),
        findsNothing);
  });

  testWidgets('search: all countries, ISP ones first with their count; pick flies and selects',
      (tester) async {
    await pumpMap(tester);
    expect(find.text('Search a country'), findsOneWidget);
    expect(find.byIcon(Icons.search), findsOneWidget);
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'ro');
    await tester.pumpAndSettle();
    final rows = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
    final names = [for (final r in rows) (r.title as Text).data];
    // Romania (teachers) before countries without teachers
    expect(names.first, 'Romania');
    expect(find.text('42 teachers'), findsOneWidget);
    expect(names, contains('Croatia'), reason: 'countries without teachers are found too');
    expect(rows.where((r) => (r.title as Text).data == 'Croatia').single.trailing, isNull);

    await tester.tap(find.text('Romania'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(WorldMapScreen)));
    expect(container.read(mapSelectionProvider).country, 'RO');
    expect(inSheet('Romania'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.context?.widget, isNot(isA<EditableText>()),
        reason: 'the keyboard closes');
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.text('Croatia'), findsNothing, reason: 'the list closed');
    // flew there: Romania's label point is near the middle of the map above the sheet
    final body = tester.getRect(find.byType(InteractiveViewer));
    final at = MapCamera.toScreen(camera(tester), g.countries['RO']!.label);
    expect(at.dx, closeTo(body.width / 2, body.width * 0.2));
    expect(MapCamera.scaleOf(camera(tester)), greaterThan(MapCamera.minScale(body.size, g.size)));
  });

  test('search ranking and folding', () {
    final entries = <CountrySearchEntry>[
      (code: 'CI', name: "Côte d'Ivoire", stats: null),
      (code: 'MN', name: 'Mongolia', stats: const CountryStats(code: 'MN', fewerThan3: true)),
      (code: 'MA', name: 'Morocco', stats: null),
      (code: 'RO', name: 'Romania', stats: const CountryStats(code: 'RO', teachers: 1)),
    ];
    expect(CountrySearchField.matches(entries, 'cote').single.code, 'CI');
    expect([for (final e in CountrySearchField.matches(entries, 'o')) e.code], ['MN', 'RO', 'CI', 'MA']);
    expect(CountrySearchField.matches(entries, '  '), isEmpty);
    expect(CountrySearchField.teachersText(entries[1].stats!), 'Fewer than 3');
    expect(CountrySearchField.teachersText(entries[3].stats!), '1 teacher');
  });

  testWidgets('search → restricted country shows total only', (tester) async {
    await pumpMap(tester);
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'mong');
    await tester.pumpAndSettle();
    expect(find.text('Fewer than 3'), findsOneWidget, reason: 'its count in the list');
    await tester.tap(find.text('Mongolia'));
    await tester.pumpAndSettle();

    expect(find.text('Mongolia'), findsOneWidget);
    expect(find.text('Fewer than 3'), findsOneWidget);
    expect(inSheet('Online now'), findsNothing);
    expect(find.text('Cities'), findsNothing);
    expect(find.textContaining('only the total is shown'), findsOneWidget);
  });

  for (final (name, size) in [
    ('iPhone SE', const Size(375, 667)),
    ('iPhone 14', const Size(390, 844)),
    ('iPhone 17', const Size(402, 874)),
  ]) {
    testWidgets('first view shows every country with teachers ($name)', (tester) async {
      noMotion(tester);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(ProviderScope(
        overrides: [
        mapGeometryProvider.overrideWith((ref) async => g),
        mapStatsRepositoryProvider.overrideWithValue(const SampleMapStatsRepository()),
      ],
        child: const MaterialApp(home: WorldMapScreen()),
      ));
      await tester.pumpAndSettle();
      final body = tester.getRect(find.byType(InteractiveViewer));
      final camera = tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!
          .value;
      for (final code in SampleStats.codes) {
        final f = g.countries[code]!.focus;
        final r = Rect.fromPoints(
            MapCamera.toScreen(camera, f.topLeft), MapCamera.toScreen(camera, f.bottomRight));
        expect(Offset.zero & body.size, _contains(r), reason: '$code on $name');
      }
    });
  }

  testWidgets('a country with no teachers says so', (tester) async {
    await pumpMap(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(WorldMapScreen)));
    container.read(mapSelectionProvider.notifier).selectCountry('FR');
    await tester.pumpAndSettle();
    expect(find.text('France'), findsOneWidget);
    expect(find.text('No ISP teachers here yet.'), findsOneWidget);
  });
}

Matcher _contains(Rect inner) => predicate<Rect>(
    (outer) =>
        inner.left >= outer.left - 0.5 &&
        inner.top >= outer.top - 0.5 &&
        inner.right <= outer.right + 0.5 &&
        inner.bottom <= outer.bottom + 0.5,
    'contains $inner');

/// Codes in the sample repository.
class SampleStats {
  static const codes = ['RO', 'BG', 'AL', 'UA', 'PL', 'HU', 'GR', 'KH', 'NP', 'MN'];
}
