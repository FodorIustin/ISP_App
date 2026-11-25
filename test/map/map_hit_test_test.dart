import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/services/map_hit_test.dart';
import 'package:my_app/services/map_projection.dart';

import 'map_test_helpers.dart';

void main() {
  final g = loadTestGeometry();
  String? at(double lon, double lat) => hitTestCountry(g, MapProjection.project(lon, lat));

  test('assets load: countries, disputed areas, cities', () {
    expect(g.countries.length, greaterThan(200));
    expect(g.disputed, isNotEmpty);
    expect(g.cities['RO'], isNotEmpty);
    expect(g.countries.containsKey('AQ'), isFalse, reason: 'no Antarctica');
  });

  test('a point inside Romania returns RO', () {
    expect(at(25.0, 46.0), 'RO'); // central Romania
    expect(at(26.10, 44.43), 'RO'); // Bucharest
  });

  test('other countries, including small ones and the exceptions', () {
    expect(at(2.35, 46.5), 'FR');
    expect(at(104.9, 11.55), 'KH'); // Phnom Penh
    expect(at(21.17, 42.66), 'XK'); // Pristina: Kosovo is a normal country
    expect(at(121.0, 23.7), 'TW'); // Taiwan: normal country
    expect(at(14.45, 35.89), 'MT'); // Malta
  });

  test('lakes and rivers are where they should be, and a lake is still its country', () {
    final victoria = MapProjection.project(33, -1);
    expect(g.lakes.contains(victoria), isTrue);
    expect(g.lakes.contains(MapProjection.project(25, 46)), isFalse);
    expect(hitTestCountry(g, victoria), isNotNull);
    expect(g.rivers.getBounds().width, greaterThan(3000)); // all over the world
  });

  test('ocean returns null', () {
    expect(at(-30, 30), isNull); // Atlantic
    expect(at(-140, -20), isNull); // Pacific
    expect(at(18, 35), isNull); // Mediterranean
  });

  test('disputed (grey) areas return null', () {
    expect(at(34.1, 45.0), isNull); // Crimea
    expect(at(29.62, 46.84), isNull); // Tiraspol, Transnistria
    expect(at(74.8, 34.08), isNull); // Srinagar, Jammu and Kashmir
  });
}
