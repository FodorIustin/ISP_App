import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'dart:math' as math;

import 'package:my_app/models/map_geometry.dart';
import 'package:my_app/services/map_asset_loader.dart';
import 'package:my_app/widgets/world_map_painter.dart';

import 'map_test_helpers.dart';

/// assets/map/region_lines.json: the interior region (Admin 1) borders of every country,
/// one mesh at two detail levels (docs/world-map.md, "Map design spec (final)", A).
void main() {
  final g = loadTestGeometry();
  final json = jsonDecode(File('assets/map/region_lines.json').readAsStringSync()) as Map;
  final q = (json['q'] as num).toDouble();
  List<List<Offset>> linesOf(String level, String code) => [
        for (final l in ((json[level] as Map)[code] as Map? ?? const {}).values.expand((b) => b as List))
          () {
            final f = decodeDeltas(l as List, q);
            return [for (var i = 0; i + 1 < f.length; i += 2) Offset(f[i], f[i + 1])];
          }(),
      ];

  test('region lines for every country with regions that touch, at both levels', () {
    final withRegions = [for (final c in g.countries.values) if (c.regionCount >= 2) c.code];
    final world = (json['world'] as Map).keys.toSet();
    final detail = (json['detail'] as Map).keys.toSet();
    expect(detail, world);
    expect(g.regionLines.keys.toSet(), detail);
    // all but island nations whose regions don't touch each other
    expect(detail.length, greaterThan(withRegions.length - 20));
    for (final code in ['RO', 'US', 'CN', 'RU', 'BR', 'IN', 'DE', 'FR', 'BG', 'MN', 'AU']) {
      expect(detail, contains(code));
    }
  });

  test("Romania: its 41 counties and Bucharest, interior borders only", () {
    expect(g.countries['RO']!.regionCount, 42);
    final ro = g.countries['RO']!;
    final lines = linesOf('detail', 'RO');
    expect(lines.length, greaterThan(41));
    // interior: the middle of every line is inside Romania, never on its outline or at sea
    var inside = 0;
    for (final l in lines) {
      final mid = l[l.length ~/ 2];
      if (ro.detail.contains(mid)) inside++;
    }
    expect(inside / lines.length, greaterThan(0.95));
    // the coarse level is smaller, but still has them all
    final coarse = linesOf('world', 'RO');
    expect(coarse.length, greaterThan(41));
    expect(coarse.expand((l) => l).length, lessThan(lines.expand((l) => l).length));
  });

  test("tiny regions' lines stay hidden until they are big enough on screen", () {
    bool drawn(int b, double scale) =>
        MapGeometry.regionSizeOf(b) * math.pow(2, 0.25) * scale >= WorldMapPainter.regionMinPixels;
    final mk = g.regionLines['MK']!.keys; // North Macedonia: 84 small municipalities
    const world = 0.1; // about the world view on a phone
    expect(mk.where((b) => drawn(b, world)), isEmpty);
    expect(mk.where((b) => drawn(b, 1)), isEmpty, reason: 'still small at 10× the world');
    expect(mk.where((b) => drawn(b, 40)).length, greaterThan(mk.length ~/ 2),
        reason: 'zoomed right in (the very smallest only nearer still)');
    // the largest regions (Siberia) already at the world view, most US states from about
    // 1 px per map unit (about 10× the world view);
    // Romania's counties when Romania is selected (about 3.3 px per map unit on a phone)
    expect(g.regionLines['RU']!.keys.where((b) => drawn(b, world)), isNotEmpty);
    int lines(String code, double scale) => [
          for (final e in ((json['detail'] as Map)[code] as Map).entries)
            if (drawn(int.parse(e.key as String), scale)) ...(e.value as List),
        ].length;
    int all(String code) => lines(code, 1e9);
    expect(lines('US', 1.0), greaterThan(all('US') * 0.8));
    expect(lines('US', world), 0);
    expect(lines('RO', 3.3), greaterThan(all('RO') * 0.8));
    expect(lines('MK', 3.3), 0, reason: 'no dense mesh even zoomed into the Balkans');
  });

  test('cached as paths per country and level, inside each country', () {
    for (final code in ['RO', 'US', 'BR']) {
      final c = g.countries[code]!;
      for (final p in [
        for (final l in g.regionLines[code]!.values) ...[l.world, l.detail],
      ]) {
        final b = p.getBounds();
        if (b.isEmpty) continue; // a size only the detailed level has
        expect(c.bbox.inflate(2).contains(b.topLeft) && c.bbox.inflate(2).contains(b.bottomRight),
            isTrue, reason: code);
      }
    }
  });
}
