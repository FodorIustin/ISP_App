import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/map_stats.dart';
import 'package:my_app/providers/world_map_providers.dart';
import 'package:my_app/services/map_camera.dart';
import 'package:my_app/services/map_projection.dart';
import 'package:my_app/widgets/push_pin.dart';
import 'package:my_app/widgets/world_map_overlay.dart';
import 'package:my_app/widgets/world_map_palette.dart';
import 'package:my_app/widgets/world_map_view.dart';

import 'map_test_helpers.dart';

/// A city pin's needle tip sits exactly on the city (docs/world-map.md, "Map design spec
/// (final)", C): its position in assets/map/cities.json, projected to the screen, at
/// every zoom.
void main() {
  final g = loadTestGeometry();
  final raw = (jsonDecode(File('assets/map/cities.json').readAsStringSync()) as Map)['cities']
      as Map<String, dynamic>;
  Offset rawCity(String code, String name) {
    final c = (raw[code] as List).cast<Map<String, dynamic>>().firstWhere((c) => c['name'] == name);
    return Offset((c['x'] as num).toDouble(), (c['y'] as num).toDouble());
  }

  String idOf(String code, String name) =>
      g.cities[code]!.firstWhere((c) => c.name == name).id;

  test('every city is loaded at its position in cities.json', () {
    var n = 0;
    raw.forEach((code, list) {
      for (final c in (list as List).cast<Map<String, dynamic>>()) {
        final city = g.city(code, c['id'] as String)!;
        expect(city.position, Offset((c['x'] as num).toDouble(), (c['y'] as num).toDouble()),
            reason: '$code ${c['name']}');
        n++;
      }
    });
    expect(n, greaterThan(3000));
  });

  test("cities.json positions are the cities' real coordinates, projected", () {
    // (longitude, latitude); within about 0.1° (1 map unit ≈ 0.09°)
    for (final (code, name, lon, lat) in [
      ('RO', 'Bucharest', 26.10, 44.43),
      ('RO', 'Cluj-Napoca', 23.59, 46.77),
      ('FR', 'Paris', 2.35, 48.86),
      ('BR', 'Brasília', -47.88, -15.79),
      ('AU', 'Sydney', 151.21, -33.87),
    ]) {
      final at = rawCity(code, name);
      expect((at - MapProjection.project(lon, lat)).distance, lessThan(1.5), reason: name);
    }
  });

  testWidgets('the needle tip is the projected city, at every zoom', (tester) async {
    noMotion(tester);
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final bucharest = idOf('RO', 'Bucharest');
    final cluj = idOf('RO', 'Cluj-Napoca');
    await tester.pumpWidget(MaterialApp(
      home: WorldMapView(
        geometry: g,
        stats: {
          'RO': CountryStats(code: 'RO', teachers: 42, online: 0, cities: {bucharest: 30, cluj: 12}),
        },
        selection: const MapSelection(country: 'RO'),
        bottomInset: 0,
        onTapCountry: (_) {},
        onTapCity: (_, _) {},
      ),
    ));
    await tester.pumpAndSettle();

    final controller =
        tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!;
    final size = tester.getSize(find.byType(InteractiveViewer));
    WorldMapOverlayPainter overlay() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<WorldMapOverlayPainter>()
        .single;

    var checked = 0;
    for (final zoom in [0.5, 1.1, 3.0, 9.0, MapCamera.maxScale]) {
      controller.value = MapCamera.centreOn(rawCity('RO', 'Bucharest'), zoom, Offset.zero & size);
      await tester.pumpAndSettle();
      final m = controller.value;
      final layout = overlay().layout(m, size);
      final tips = {for (final (pin, tip) in layout.cityPins) pin.city.name: tip};
      for (final name in ['Bucharest', 'Cluj-Napoca']) {
        final tip = tips[name];
        if (tip == null) continue; // off screen at this zoom
        expect(tip, MapCamera.toScreen(m, rawCity('RO', name)), reason: '$name at ×$zoom');
        checked++;
      }
      // the centred city is exactly in the middle of the screen
      expect(tips['Bucharest'], isNotNull, reason: '×$zoom');
      expect((tips['Bucharest']! - size.center(Offset.zero)).distance, lessThan(1e-6));
    }
    expect(checked, greaterThanOrEqualTo(6));
  });

  test('the drawn needle ends exactly at the tip (also while a pin pops in)', () async {
    const k = 8.0; // pixels per point, so a fraction of a point can be measured
    const tip = Offset(20, 40);
    for (final scale in [1.0, 0.6, 1.15]) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..scale(k);
      PushPin.paint(canvas, tip, WorldMapPalette.paperNavy, scale: scale);
      final image = await recorder.endRecording().toImage((40 * k).toInt(), (50 * k).toInt());
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      double alpha(Offset at) {
        final p = at * k;
        return bytes.getUint8((p.dy.floor() * image.width + p.dx.floor()) * 4 + 3) / 255;
      }

      expect(alpha(tip + const Offset(0, -0.5)), greaterThan(0.9),
          reason: 'needle just above the tip (scale $scale)');
      expect(alpha(tip + const Offset(0, 0.5)), lessThan(0.5),
          reason: 'nothing solid below the tip (scale $scale)');
      expect(alpha(tip + const Offset(-1, -0.5)), lessThan(0.5),
          reason: 'the needle is centred on the tip (scale $scale)');
      expect(alpha(tip + const Offset(1, -0.5)), lessThan(0.5),
          reason: 'the needle is centred on the tip (scale $scale)');
      image.dispose();
    }
  });
}
