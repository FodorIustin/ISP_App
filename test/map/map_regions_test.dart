import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/services/map_hit_test.dart';
import 'package:my_app/services/map_projection.dart';
import 'package:my_app/services/map_region_loader.dart';

import 'map_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final g = loadTestGeometry();
  String? at(String code, double lon, double lat) =>
      loadTestRegions(code).at(MapProjection.project(lon, lat))?.name;

  test('the right region at a point', () {
    expect(at('RO', 23.6, 46.75), startsWith('Cluj'));
    expect(at('US', -100, 31), 'Texas');
    expect(at('CA', -72, 50), 'Quebec');
    expect(at('RO', 2.35, 48.85), isNull);
  });

  test('a file for exactly the countries the map says have regions', () {
    final files = {
      for (final f in Directory('assets/map/regions').listSync())
        f.uri.pathSegments.last.split('.').first,
    };
    expect(files, {
      for (final c in g.countries.values)
        if (c.regionCount > 0) c.code,
    });
    for (final code in files) {
      expect(loadTestRegions(code).regions.length, g.countries[code]!.regionCount, reason: code);
    }
  });

  test('total size: at most 4 MB', () {
    final total = Directory('assets/map/regions')
        .listSync()
        .fold<int>(0, (sum, f) => sum + (f as File).lengthSync());
    expect(total, lessThanOrEqualTo(4 * 1024 * 1024));
  });

  test('loads from the app bundle, through the isolate', () async {
    final r = await loadMapRegions(rootBundle, 'RO');
    expect(r.regions.length, 42);
    expect(r.borders.getBounds().isEmpty, isFalse);
  });

  test('inner borders only: they do not reach the edge of the country', () {
    final b = loadTestRegions('RO');
    final outer = b.regions.map((r) => r.bounds).reduce((x, y) => x.expandToInclude(y));
    final inner = b.borders.getBounds();
    expect(inner.left, greaterThan(outer.left));
    expect(inner.right, lessThanOrEqualTo(outer.right));
  });

  test('grey areas: no region, whichever country Natural Earth lists it under', () {
    for (final (lon, lat) in [(34.1, 45.0), (29.62, 46.84), (74.8, 34.08)]) {
      expect(hitTestCountry(g, MapProjection.project(lon, lat)), isNull);
    }
    for (final code in ['RU', 'UA']) {
      expect(at(code, 34.1, 45.0), isNull, reason: 'Crimea, $code');
    }
    expect(loadTestRegions('IN').regions.map((r) => r.name), isNot(contains('Jammu and Kashmir')));
  });
}
