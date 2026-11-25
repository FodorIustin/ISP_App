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
import 'package:my_app/widgets/world_map_palette.dart';
import 'package:my_app/widgets/world_map_view.dart';

import 'map_test_helpers.dart';

void main() {
  final g = loadTestGeometry();

  Future<void> pumpMap(WidgetTester tester) async {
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
    await tester.pumpAndSettle();
  }

  /// A tap counts once a double tap is ruled out.
  Future<void> tapMap(WidgetTester tester, Offset at) async {
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  Matrix4 camera(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer))
      .transformationController!
      .value;

  testWidgets('double tap zooms in; a swipe keeps gliding', (tester) async {
    await pumpMap(tester);
    final mid = tester.getCenter(find.byType(InteractiveViewer));
    final before = MapCamera.scaleOf(camera(tester));
    await tester.tapAt(mid);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(mid);
    await tester.pumpAndSettle();
    expect(MapCamera.scaleOf(camera(tester)), closeTo(before * 2.5, 1e-6));
    expect(find.byType(CountryStatsSheet), findsNothing, reason: 'nothing selected');

    await tester.fling(find.byType(InteractiveViewer), const Offset(-80, 0), 1200);
    final lifted = camera(tester).getTranslation().x;
    await tester.pumpAndSettle();
    expect(camera(tester).getTranslation().x, lessThan(lifted - 40));
  });

  testWidgets('selecting a country: haptic tick, its regions load, a region tap shows its name',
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
    await tapMap(tester, MapCamera.toScreen(camera(tester), g.countries['RO']!.label) + body.topLeft);
    expect(haptics, ['HapticFeedbackType.lightImpact']);
    expect(view().regions.keys, ['RO']);

    final cluj = view().regions['RO']!.regions.firstWhere((r) => r.name.startsWith('Cluj'));
    final fitted = camera(tester).clone();
    await tester.tapAt(MapCamera.toScreen(fitted, cluj.label) + body.topLeft);
    await tester.pump(const Duration(milliseconds: 400));
    MapRegion? shown() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<WorldMapOverlayPainter>()
        .single
        .tappedRegion;
    expect(shown()?.name, cluj.name);
    expect(camera(tester), fitted, reason: 'stays where it is');
    await tester.pump(const Duration(seconds: 2));
    expect(shown(), isNull, reason: 'only briefly');
    await tester.pumpAndSettle();
  });

  testWidgets('debug switch: night and day colours', (tester) async {
    await pumpMap(tester);
    Color? ocean() => tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor;
    expect(ocean(), WorldMapPalette.night.ocean);
    await tester.tap(find.byTooltip('Colours: night (debug)'));
    await tester.pumpAndSettle();
    expect(ocean(), WorldMapPalette.day.ocean);
  });

  testWidgets('tap a country → sheet with totals, cities; close → gone', (tester) async {
    await pumpMap(tester);
    expect(find.textContaining('borders are not authoritative'), findsOneWidget);

    // where Romania is on screen in the first view (same maths as the view)
    final body = tester.getRect(find.byType(Stack).first);
    final s = SampleStats.codes.map((c) => g.countries[c]!.focus).reduce((a, b) => a.expandToInclude(b));
    final m = MapCamera.fit(s, body.size,
        padding: const EdgeInsets.all(24), minScale: MapCamera.minScale(body.size, g.size));
    final ro = MapCamera.toScreen(m, g.countries['RO']!.label) + body.topLeft;

    await tapMap(tester, ro);
    expect(find.text('Romania'), findsOneWidget);
    expect(find.text('42'), findsOneWidget); // teachers
    expect(find.text('Online now'), findsOneWidget);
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
    expect(find.text('Online now'), findsNothing);
    expect(find.text('Cities'), findsNothing);
    expect(find.textContaining('only the total is shown'), findsOneWidget);
  });

  for (final (name, size) in [
    ('iPhone SE', const Size(375, 667)),
    ('iPhone 14', const Size(390, 844)),
    ('iPhone 17', const Size(402, 874)),
  ]) {
    testWidgets('first view shows every country with teachers ($name)', (tester) async {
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
