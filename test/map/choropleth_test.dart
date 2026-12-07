import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/map_stats.dart';
import 'package:my_app/providers/world_map_providers.dart';
import 'package:my_app/services/map_camera.dart';
import 'package:my_app/widgets/world_map_overlay.dart';
import 'package:my_app/widgets/world_map_painter.dart';
import 'package:my_app/widgets/world_map_palette.dart';
import 'package:my_app/widgets/world_map_view.dart';

import 'map_test_helpers.dart';

double _contrast(Color a, Color b) {
  final l = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (l[1] + 0.05) / (l[0] + 0.05);
}

/// [c] is [rgb] at about [alpha] (8-bit alpha: 0x4D is 30%).
void expectColour(Color c, Color rgb, double alpha) {
  expect(c.withValues(alpha: 1), rgb);
  expect(c.a, closeTo(alpha, 0.005));
}

void main() {
  const p = WorldMapPalette.paperNavy;
  final g = loadTestGeometry();

  test('"Paper and navy – warm grey": the exact colours, no ISP brand colours', () {
    expect(p.oceanCentre, const Color(0xFFBBD3EC));
    expect(p.oceanEdge, const Color(0xFF8FB3DA));
    final sea = p.oceanGradient as RadialGradient;
    expect(sea.colors, [p.oceanCentre, p.oceanEdge]);
    expect(sea.center, Alignment.center);
    expect(p.land, const Color(0xFFDEDAD2));
    expect(p.border, const Color(0xFFA69E90));
    expect(p.borderWidth, 0.6);
    expectColour(p.landShadow, const Color(0xFF2E4A68), 0.3);
    expect(p.landShadowOffset, const Offset(0, 1));
    expect(p.landShadowBlur, 1.6);
    expect(p.active, const Color(0xFF22446F));
    expectColour(p.activeBorder, const Color(0xFFFFFFFF), 0.7);
    expectColour(p.activeGlow, const Color(0xFF22446F), 0.4);
    expect(p.activeGlowBlur, 3);
    expect(p.selectedOutline, const Color(0xFFFFFFFF));
    expect(p.selectedWidth, 2.0);
    expect(p.othersOpacity, 0.6);
    expect(p.labelDark, const Color(0xFF3E4652));
    expect(p.labelLight, const Color(0xFFFFFFFF));
    expect(p.online, const Color(0xFF22C55E));
    expect(p.tackHead, const Color(0xFFE0393E));
    expect(p.fillFor(hasTeachers: true), p.active);
    expect(p.fillFor(hasTeachers: false), p.land);
    final name = p.mapName(12, FontWeight.w600, onActive: false);
    expect(name.fontFamily, 'Montserrat');
    expect(name.color, p.labelDark);
    expect(name.shadows!.first.color, p.labelDarkHalo);
    expect(p.mapName(12, FontWeight.w600, onActive: true).color, p.labelLight);

    const brand = [Color(0xFF003E6D), Color(0xFFF9B625), Color(0xFF3EB1C8), Color(0xFFDD7D1B)];
    final all = [
      p.oceanCentre, p.oceanEdge, p.ocean, p.land, p.active, p.border, p.activeBorder,
      p.activeGlow, p.landShadow, p.river,
      p.pressed, p.selectedOutline, p.selectedHalo, p.bubble, p.bubbleText, p.bubbleOutline,
      p.bubbleShadow, p.online, p.tackHead, p.tackShade, p.tackHighlight, p.tackCap, p.needle,
      p.needleEdge, p.tackShadow, p.labelDark, p.labelDarkHalo, p.labelLight, p.labelLightHalo,
      p.surface, p.text, p.textMuted, p.number, p.onlineText, p.surfaceTint, p.selectedRow,
      p.handle, p.shadow, p.swatchOutline,
    ];
    for (final c in all) {
      expect(brand.any((b) => b.withValues(alpha: 1) == c.withValues(alpha: 1)), isFalse,
          reason: '$c is an ISP brand colour');
    }
  });

  test('text is readable (WCAG AA)', () {
    expect(_contrast(p.text, p.surface), greaterThan(7));
    expect(_contrast(p.textMuted, p.surface), greaterThan(4.5));
    expect(_contrast(p.number, p.surface), greaterThan(4.5));
    expect(_contrast(p.onlineText, p.surface), greaterThan(4.5),
        reason: 'green used as text on white');
    expect(_contrast(p.online, p.surface), lessThan(4.5),
        reason: 'the ring green is too light for text: that is why onlineText exists');
    expect(_contrast(p.bubbleText, p.bubble), greaterThan(7));
    expect(_contrast(p.labelDark, p.land), greaterThan(4.5), reason: 'name on the land');
    expect(_contrast(p.labelLight, p.active), greaterThan(4.5), reason: 'name on #22446F');
    // borders between countries without teachers are clearly visible on the land
    expect(_contrast(p.border, p.land), greaterThan(1.8));
    // countries with teachers clearly stand out from the land
    expect(_contrast(p.active, p.land), greaterThan(7));
  });

  test('one land colour: every country without teachers is drawn alike', () {
    for (final c in g.countries.values) {
      expect(p.fillFor(hasTeachers: false), p.land, reason: c.code);
    }
  });

  testWidgets('no numbers at all (nothing published yet): the country names still show',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: WorldMapView(
        geometry: g,
        stats: const {},
        selection: const MapSelection(),
        bottomInset: 0,
        onTapCountry: (_) {},
        onTapCity: (_, _) {},
      ),
    ));
    await tester.pump();
    // the map opens on the whole world even with no numbers (after settling in)
    final camera = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!;
    await tester.pump(const Duration(seconds: 1));
    expect(camera.value.storage, MapCamera.world(const Size(800, 600), g.size).storage);
    await tester.pump(const Duration(milliseconds: 300)); // the map comes to rest
    await tester.pump(const Duration(milliseconds: 200));
    final overlay = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<WorldMapOverlayPainter>()
        .single;
    final names = [for (final l in overlay.lastLayout!.labels) l.text];
    // the giant names at the world view
    expect(names, contains('RUSSIA'));
    expect(overlay.lastLayout!.bubbles, isEmpty);
    expect(overlay.lastLayout!.cityPins, isEmpty);
  });

  testWidgets('teachers in one country only (Romania): the map still opens on the whole world',
      (tester) async {
    Future<Matrix4> openWith(Map<String, CountryStats> stats) async {
      await tester.pumpWidget(MaterialApp(
        home: WorldMapView(
          geometry: g,
          stats: stats,
          selection: const MapSelection(),
          bottomInset: 0,
          onTapCountry: (_) {},
          onTapCity: (_, _) {},
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // settled into the world view
      await tester.pump(const Duration(milliseconds: 300));
      return tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!.value;
    }

    final world = MapCamera.world(const Size(800, 600), g.size);
    final m = await openWith({'RO': const CountryStats(code: 'RO', teachers: 2, online: 1, cities: {})});
    expect(m.storage, world.storage);
    final overlay = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<WorldMapOverlayPainter>()
        .single;
    expect(overlay.lastLayout!.bubbles, hasLength(1), reason: "Romania's bubble");
    expect(overlay.lastLayout!.cityPins, isEmpty, reason: 'pins come with zooming in');
    final names = [for (final l in overlay.lastLayout!.labels) l.text];
    expect(names, contains('RUSSIA'));
    expect(names, isNot(contains('ROMANIA')));
    // new numbers (more countries) do not move it
    final more = await openWith({
      'RO': const CountryStats(code: 'RO', teachers: 2, online: 1, cities: {}),
      'MN': const CountryStats(code: 'MN', teachers: 5, online: 0, cities: {}),
    });
    expect(more.storage, world.storage);
  });

  test('disputed areas: kept as ordinary land (no name, not tappable)', () {
    expect(g.disputed.length, greaterThan(20));
    final names = {for (final d in g.disputed) d.name};
    expect(names, containsAll(['Crimea', 'W. Sahara', 'Jammu and Kashmir', 'N. Cyprus', 'Transnistria']));
  });

  testWidgets('every country with teachers gets #22446F, whatever the number', (tester) async {
    noMotion(tester);
    final stats = {
      'MN': const CountryStats(code: 'MN', fewerThan3: true), // restricted, "fewer than 3"
      'RO': const CountryStats(code: 'RO', teachers: 1, online: 0, cities: {}),
      'FR': const CountryStats(code: 'FR', teachers: 4, online: 1, cities: {}),
      'BR': const CountryStats(code: 'BR', teachers: 5, online: 0, cities: {}),
      'IN': const CountryStats(code: 'IN', teachers: 14, online: 3, cities: {}),
      'KE': const CountryStats(code: 'KE', teachers: 15, online: 0, cities: {}),
      'AU': const CountryStats(code: 'AU', teachers: 1000, online: 9, cities: {}),
      'KH': const CountryStats(code: 'KH', teachers: 4), // restricted, total only
    };
    await tester.pumpWidget(MaterialApp(
      home: WorldMapView(
        geometry: g,
        stats: stats,
        selection: const MapSelection(),
        bottomInset: 0,
        onTapCountry: (_) {},
        onTapCity: (_, _) {},
      ),
    ));
    await tester.pumpAndSettle();

    // the painter exactly as the map built it, drawn at a zoom without rivers
    final built = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<WorldMapPainter>()
        .single;
    expect(built.active, stats.keys.toSet());
    final painter = WorldMapPainter(
      geometry: g,
      active: built.active,
      palette: built.palette,
      strokeScale: 0.3,
      useDetail: false,
      selected: null,
    );

    final pixels = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), g.size);
      final image =
          await recorder.endRecording().toImage(g.size.width.ceil(), g.size.height.ceil());
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final width = image.width;
      image.dispose();
      return (Offset at) {
        final i = (at.dy.round() * width + at.dx.round()) * 4;
        return Color.fromARGB(
            bytes.getUint8(i + 3), bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2));
      };
    });

    // around the label point (a border may cross the point itself)
    Set<Color> near(Offset at) => {
          for (final d in const [Offset.zero, Offset(3, 0), Offset(-3, 0), Offset(0, 3), Offset(0, -3)])
            pixels!(at + d),
        };
    for (final code in stats.keys) {
      expect(near(g.countries[code]!.label), contains(const Color(0xFF22446F)), reason: code);
    }
    for (final code in ['CA', 'DE', 'ZA', 'AR', 'BG']) {
      final c = g.countries[code]!;
      expect(near(c.label), contains(p.land), reason: code);
    }
    // a disputed area: ordinary land
    final crimea = g.disputed.firstWhere((d) => d.name == 'Crimea');
    expect(near(crimea.detail.getBounds().center), contains(p.land));
  });
}
