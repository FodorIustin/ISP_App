import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/map_regions.dart';
import 'package:my_app/providers/world_map_providers.dart';
import 'package:my_app/screens/world_map_screen.dart';
import 'package:my_app/services/map_camera.dart';
import 'package:my_app/services/map_stats_repository.dart';
import 'package:my_app/widgets/country_stats_sheet.dart';
import 'package:my_app/widgets/world_map_overlay.dart';
import 'package:my_app/widgets/world_map_painter.dart';
import 'package:my_app/widgets/world_map_view.dart';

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
        testRegionsOverride,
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

  testWidgets('selecting a country: haptic tick, its regions load, a region tap selects it',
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
    WorldMapView view() => tester.widget<WorldMapView>(find.byType(WorldMapView));
    expect(view().regions, isEmpty, reason: 'none loaded at first');

    final body = tester.getRect(find.byType(InteractiveViewer));
    await tapMap(tester, await lookAt(tester, 'RO'));
    expect(haptics, ['HapticFeedbackType.lightImpact']);
    expect(view().regions.keys, contains('RO'));
    final container = ProviderScope.containerOf(tester.element(find.byType(WorldMapScreen)));
    container.read(mapSelectionProvider.notifier).clear();
    await tester.pumpAndSettle();

    // a county of Bulgaria (no names on regions): the tap selects Bulgaria
    await lookAt(tester, 'BG');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    final bg = view().regions['BG'];
    expect(bg, isNotNull, reason: 'regions of the countries in view');
    final county = bg!.regions.firstWhere((r) => r.name.isNotEmpty && r.label != Offset.zero);
    await tapMap(tester, MapCamera.toScreen(camera(tester), county.label) + body.topLeft);
    expect(container.read(mapSelectionProvider).country, 'BG');
  });

  testWidgets('zoomed in: region borders of every country in view, not only the selected',
      (tester) async {
    await pumpMap(tester);
    Map<String, MapRegions> drawn() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<WorldMapPainter>()
        .single
        .regions;
    final size = tester.getSize(find.byType(WorldMapView));
    final world = MapCamera.minScale(size, g.size);
    void look(double times) => tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!
        .value = MapCamera.centreOn(g.countries['RO']!.label, world * times, Offset.zero & size);

    look(2);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(drawn(), isEmpty, reason: 'below 2.5× the world view');

    look(3);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(drawn().keys, containsAll(['RO', 'BG', 'HU', 'RS', 'UA', 'MD']));
    expect(drawn().keys, isNot(contains('AU')), reason: 'only what is in view');
    expect(drawn().keys, isNot(contains('US')));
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

  testWidgets('regions: gone again after pinching out to world zoom', (tester) async {
    await pumpMap(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(WorldMapScreen)));
    container.read(mapSelectionProvider.notifier).selectCountry('RO');
    await tester.pumpAndSettle();
    Map<String, MapRegions> drawn() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<WorldMapPainter>()
        .single
        .regions;
    expect(drawn().keys, ['RO']);
    final size = tester.getSize(find.byType(WorldMapView));
    tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!
        .value = MapCamera.fit(Offset.zero & g.size, size, minScale: MapCamera.minScale(size, g.size));
    await tester.pumpAndSettle();
    expect(drawn(), isEmpty);
  });

  testWidgets('pins drop in and online rings pulse; not with "reduce motion"', (tester) async {
    Future<(double, bool)> open() async {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          mapGeometryProvider.overrideWith((ref) async => g),
          mapStatsRepositoryProvider.overrideWithValue(const SampleMapStatsRepository()),
          testRegionsOverride,
        ],
        child: const MaterialApp(home: WorldMapScreen()),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 200));
      final p = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((c) => c.painter)
          .whereType<MapOnlinePainter>()
          .single;
      return (p.drop.value, p.pulse.isAnimating);
    }

    final (moving, pulsing) = await open();
    expect(moving, inExclusiveRange(0, 1));
    expect(pulsing, isTrue);
    await tester.pump(const Duration(seconds: 2));
    noMotion(tester);
    expect(await open(), (1.0, false));
    await tester.pumpWidget(const SizedBox());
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

  testWidgets('find a country → restricted country shows total only', (tester) async {
    await pumpMap(tester);
    await tester.tap(find.byTooltip('Find a country'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'mong');
    await tester.pumpAndSettle();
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
        testRegionsOverride,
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

/// Codes in the sample repository (the first view fits them all).
class SampleStats {
  static const codes = ['RO', 'BG', 'AL', 'UA', 'PL', 'HU', 'GR', 'KH', 'NP', 'MN'];
}
