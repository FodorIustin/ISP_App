import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/map_stats.dart';
import 'package:my_app/providers/world_map_providers.dart';
import 'package:my_app/widgets/world_map_painter.dart';
import 'package:my_app/widgets/world_map_palette.dart';
import 'package:my_app/widgets/world_map_view.dart';

import 'map_test_helpers.dart';

double _contrast(Color a, Color b) {
  final l = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (l[1] + 0.05) / (l[0] + 0.05);
}

void main() {
  const p = WorldMapPalette.evening;
  final g = loadTestGeometry();

  test('"Evening Mediterranean": the exact colours, no ISP brand colours', () {
    expect(p.ocean, const Color(0xFFA9BCE0));
    expect(p.land, const Color(0xFF6E86C2));
    expect(p.active, const Color(0xFF3651A8));
    expect(p.disputed, const Color(0xFF949DB3));
    expect(p.online, const Color(0xFF3DD68C));
    expect(p.fillFor(hasTeachers: false), p.land);
    expect(p.fillFor(hasTeachers: true), p.active);

    const brand = [Color(0xFF003E6D), Color(0xFFF9B625), Color(0xFF3EB1C8), Color(0xFFDD7D1B)];
    final all = [
      p.ocean, p.land, p.active, p.disputed, p.border, p.regionBorder, p.river, p.pressed,
      p.selectedOutline, p.selectedHalo, p.pin, p.pinText, p.pinOutline, p.pinShadow,
      p.cityDot, p.online, p.label, p.labelHalo, p.regionLabel, p.surface, p.text,
      p.textMuted, p.number, p.onlineText, p.surfaceTint, p.selectedRow, p.handle,
      p.shadow, p.swatchOutline,
    ];
    for (final c in all) {
      expect(brand.any((b) => b.withValues(alpha: 1) == c.withValues(alpha: 1)), isFalse,
          reason: '$c is an ISP brand colour');
    }
  });

  test('text on the white chrome is readable (WCAG AA)', () {
    expect(_contrast(p.text, p.surface), greaterThan(7));
    expect(_contrast(p.textMuted, p.surface), greaterThan(4.5));
    expect(_contrast(p.number, p.surface), greaterThan(4.5));
    expect(_contrast(p.onlineText, p.surface), greaterThan(4.5),
        reason: 'green used as text on white');
    expect(_contrast(p.pinText, p.pin), greaterThan(7));
    expect(_contrast(p.online, p.surface), lessThan(4.5),
        reason: 'the ring green is too light for text: that is why onlineText exists');
  });

  testWidgets('every country with teachers gets #3651A8, whatever the number', (tester) async {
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
        onTapCity: (_) {},
        onFocus: (_) {},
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
      regions: const {},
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

    for (final code in stats.keys) {
      expect(pixels!(g.countries[code]!.label), const Color(0xFF3651A8), reason: code);
    }
    for (final code in ['CA', 'DE', 'ZA', 'AR']) {
      expect(pixels!(g.countries[code]!.label), const Color(0xFF6E86C2), reason: code);
    }
  });
}
