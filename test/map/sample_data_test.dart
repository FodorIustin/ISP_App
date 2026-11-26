import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/services/map_hit_test.dart';
import 'package:my_app/services/map_stats_repository.dart';

import 'map_test_helpers.dart';

void main() {
  final g = loadTestGeometry();
  final sample = SampleMapStatsRepository.sample;

  test('every sample city id exists in cities.json under its country', () {
    for (final s in sample.values) {
      for (final id in s.cities?.keys ?? const <String>[]) {
        expect(g.city(s.code, id), isNotNull, reason: '${s.code} city $id');
      }
    }
  });

  test('no sample city lies in a grey area (they were removed from the asset)', () {
    for (final s in sample.values) {
      for (final id in s.cities?.keys ?? const <String>[]) {
        expect(hitTestCountry(g, g.city(s.code, id)!.position), s.code, reason: id);
      }
    }
  });

  test('sample imitates the server output: every city with a teacher, one restricted', () {
    for (final s in sample.values) {
      for (final n in s.cities?.values ?? const <int>[]) {
        expect(n, greaterThanOrEqualTo(1), reason: s.code);
      }
      if (s.teachers != null) {
        final inCities = (s.cities?.values ?? const <int>[]).fold(0, (a, b) => a + b);
        expect(inCities + s.otherCities, s.teachers, reason: '${s.code} rows add up');
      }
    }
    final restricted = sample.values.where((s) => s.isRestricted).map((s) => s.code);
    expect(restricted, ['MN']);
    expect(sample['MN']!.online, isNull);
    expect(sample.values.any((s) => (s.teachers ?? 3) < 3), isTrue, reason: 'a 1–2 teacher country');
    expect(sample.values.expand((s) => s.cities?.values ?? const <int>[]).any((n) => n < 3), isTrue,
        reason: 'a city with fewer than 3 teachers (published since minCityCount is 1)');
  });
}
