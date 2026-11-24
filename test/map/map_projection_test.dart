import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/services/map_projection.dart';

void main() {
  group('MapProjection (Miller)', () {
    test('edges of the map', () {
      expect(MapProjection.project(-180, 0).dx, closeTo(0, 1e-9));
      expect(MapProjection.project(180, 0).dx, closeTo(4096, 1e-9));
      expect(MapProjection.project(0, 0).dx, closeTo(2048, 1e-9));
      expect(MapProjection.project(0, 84).dy, closeTo(0, 1e-9));
      expect(MapProjection.project(0, -58).dy,
          closeTo(MapProjection.height, 1e-9));
    });

    test('latitudes outside the map are clamped', () {
      expect(MapProjection.project(10, 89).dy, closeTo(0, 1e-9));
      expect(MapProjection.project(10, -80).dy,
          closeTo(MapProjection.height, 1e-9));
    });

    test('known values of the Miller formula', () {
      // y(0) is 0 in Miller units, so the equator sits at _yTop * scale.
      // Miller y(84°) = 1.25·ln(tan(45° + 33.6°)) = 1.25·ln(4.9594) = 2.00152;
      // scale = 4096 / 2π, so the equator is at 2.00152 · 651.9 ≈ 1304.85.
      final equatorY = MapProjection.project(0, 0).dy;
      expect(equatorY, closeTo(1304.85, 0.01));
      // 45°N: Miller y = 1.25·ln(tan(63°)) = 0.84289 → 651.9 · (2.00152 − 0.84289)
      expect(MapProjection.project(0, 45).dy, closeTo(755.40, 0.01));
      // the map is about half as tall as it is wide
      expect(MapProjection.height, closeTo(2051.6, 0.1));
    });

    test('matches the projected cities produced by the build script', () {
      // lon/lat from Natural Earth populated places; x/y from assets/map/cities.json
      final cities = (jsonDecode(File('assets/map/cities.json').readAsStringSync())
          as Map<String, dynamic>)['cities'] as Map<String, dynamic>;
      const known = {
        // code: (cityId, lon, lat)
        'RO': ('1159151263', 26.0980008, 44.4353177), // Bucharest
        'KH': ('1159151127', 104.9146886, 11.551976), // Phnom Penh
        'AL': ('1159151117', 19.818883, 41.3275407), // Tirana
        'IS': ('1159150587', -21.936546009025054, 64.14345946317033), // Reykjavík
        'NZ': ('1159151699', 174.77720094690068, -41.2920679923151), // Wellington
      };
      known.forEach((code, v) {
        final (id, lon, lat) = v;
        final city = (cities[code] as List)
            .cast<Map<String, dynamic>>()
            .firstWhere((c) => c['id'] == id);
        final p = MapProjection.project(lon, lat);
        // the asset stores one decimal
        expect((city['x'] as num).toDouble(), closeTo(p.dx, 0.051), reason: code);
        expect((city['y'] as num).toDouble(), closeTo(p.dy, 0.051), reason: code);
      });
    });

    test('asset header agrees with the Dart constants', () {
      for (final file in ['assets/map/world.json', 'assets/map/detail.json']) {
        final json = jsonDecode(File(file).readAsStringSync()) as Map<String, dynamic>;
        final proj = json['projection'] as Map<String, dynamic>;
        expect(proj['name'], 'miller');
        expect(proj['width'], MapProjection.width);
        expect(proj['latMin'], MapProjection.latMin);
        expect(proj['latMax'], MapProjection.latMax);
        expect((proj['height'] as num).toDouble(),
            closeTo(MapProjection.height, 0.05));
      }
    });
  });
}
