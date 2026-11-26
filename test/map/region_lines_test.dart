import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/services/map_asset_loader.dart';

import 'map_test_helpers.dart';

/// assets/map/region_lines.json: the interior region (Admin 1) borders of every country,
/// one mesh at two detail levels (docs/world-map.md, "Map design spec (final)", A).
void main() {
  final g = loadTestGeometry();
  final json = jsonDecode(File('assets/map/region_lines.json').readAsStringSync()) as Map;
  final q = (json['q'] as num).toDouble();
  List<List<Offset>> linesOf(String level, String code) => [
        for (final l in ((json[level] as Map)[code] as List? ?? const []))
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

  test('cached as paths per country and level, inside each country', () {
    for (final code in ['RO', 'US', 'BR']) {
      final c = g.countries[code]!;
      for (final p in [g.regionLines[code]!.world, g.regionLines[code]!.detail]) {
        final b = p.getBounds();
        expect(b.isEmpty, isFalse);
        expect(c.bbox.inflate(2).contains(b.topLeft) && c.bbox.inflate(2).contains(b.bottomRight),
            isTrue, reason: code);
      }
    }
  });
}
