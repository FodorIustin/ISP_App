import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/map_stats.dart';
import 'package:my_app/services/map_camera.dart';
import 'package:my_app/services/map_labels.dart';
import 'package:my_app/services/map_stats_repository.dart';
import 'package:my_app/widgets/world_map_overlay.dart';
import 'package:my_app/widgets/world_map_palette.dart';

import 'map_test_helpers.dart';

void main() {
  const screen = Rect.fromLTWH(0, 0, 390, 700);

  void expectNoOverlap(List<Rect> boxes) {
    for (var i = 0; i < boxes.length; i++) {
      for (var j = i + 1; j < boxes.length; j++) {
        expect(boxes[i].overlaps(boxes[j]), isFalse, reason: '${boxes[i]} and ${boxes[j]}');
      }
    }
  }

  group('placeLabels', () {
    Rect box(double x, double y) => Rect.fromLTWH(x, y, 40, 10);

    test('the first wins; a later one uses its next free place, or is left out', () {
      final placed = placeLabels([
        LabelCandidate('a', [box(0, 0)]),
        LabelCandidate('b', [box(10, 5), box(100, 0)]),
        LabelCandidate('c', [box(20, 0)]),
      ], visible: screen);
      expect([for (final (item, _) in placed) item], ['a', 'b']);
      expect(placed.last.$2, box(100, 0));
    });

    test('keeps clear of pins, never sticks out of the screen', () {
      final placed = placeLabels([
        LabelCandidate('on a pin', [box(50, 50)]),
        LabelCandidate('off screen', [box(-200, 0)]),
        LabelCandidate('cut off', [box(-5, 300)]),
        LabelCandidate('free', [box(200, 200)]),
      ], visible: screen, occupied: [Rect.fromCircle(center: const Offset(60, 55), radius: 8)]);
      expect([for (final (item, _) in placed) item], ['free']);
    });
  });

  group('clusterPins', () {
    List<List<int>> at(double scale) => clusterPins(
        const [Offset(0, 0), Offset(10, 0), Offset(20, 0), Offset(500, 0)],
        const [1, 1, 1, 1],
        scale);

    test('too close: merged; splits as the zoom grows', () {
      expect(at(1).map((g) => g.length), [3, 1]);
      expect(at(4.5).length, 4);
    });

    test('a bigger member pulls the group towards it', () {
      const anchors = [Offset(0, 0), Offset(10, 0)];
      expect(groupCentre([0, 1], anchors, const [9, 1]).dx, 1);
    });
  });

  group('pins', () {
    final g = loadTestGeometry();
    CountryStats country(String code, int n, {int online = 0}) =>
        CountryStats(code: code, teachers: n, online: online, cities: const {}, otherCities: n);
    MapOverlay overlayOf(Map<String, CountryStats> stats) => MapOverlay(
          geometry: g,
          pins: CountryPin.of(stats, g),
          palette: WorldMapPalette.evening,
          countryName: (c) => g.names.countryName(c, const Locale('en')),
        );
    // many small neighbours, some restricted: the hard case
    final crowded = overlayOf({
      ...SampleMapStatsRepository.sample,
      for (final (i, c) in ['MD', 'RS', 'MK', 'XK', 'ME', 'BA', 'HR', 'SI', 'AT', 'SK', 'CZ'].indexed)
        c: country(c, i + 1, online: i % 2),
      'LU': const CountryStats(code: 'LU', fewerThan3: true),
    });
    final overlay = overlayOf(SampleMapStatsRepository.sample);
    final minScale = MapCamera.minScale(screen.size, g.size);
    final world = MapCamera.fit(Offset.zero & g.size, screen.size, minScale: minScale);
    Matrix4 zoomed(double scale) =>
        MapCamera.centreOn(g.countries['RO']!.label, scale, screen);
    final zooms = [for (var z = minScale; z < 20; z *= 1.3) zoomed(z)];

    test('one country: its number; "<3" when the server says only that', () {
      MapPin pin(CountryStats s) =>
          MapPin(CountryPin.of({s.code: s}, g), g.countries[s.code]!.label);
      expect(pin(country('RO', 42)).text, '42');
      expect(pin(const CountryStats(code: 'MN', fewerThan3: true)).text, '<3');
      expect(pin(const CountryStats(code: 'MN', fewerThan3: true)).online, isFalse);
      // restricted with 3 or more: total only
      expect(pin(const CountryStats(code: 'KH', teachers: 4)).text, '4');
    });

    test('a cluster sums its countries; with a "fewer than 3" one it is "at least"', () {
      MapPin cluster(List<CountryStats> list) =>
          MapPin(CountryPin.of({for (final s in list) s.code: s}, g), Offset.zero);
      expect(cluster([country('RO', 5), country('BG', 3, online: 1)]).text, '8');
      expect(cluster([country('RO', 5), country('BG', 3, online: 1)]).online, isTrue);
      expect(cluster([country('RO', 5)]).online, isFalse);
      expect(cluster([country('RO', 5), const CountryStats(code: 'MN', fewerThan3: true)]).text, '6+');
    });

    test('at every zoom no pins overlap, every country is in exactly one, the sum is right', () {
      for (final m in zooms) {
        final at = crowded.pinsAt(m, null);
        expect(at.expand((p) => p.$1.members).map((c) => c.code).toSet().length,
            crowded.pins.length);
        expect(at.fold(0, (n, p) => n + p.$1.members.length), crowded.pins.length);
        expectNoOverlap([for (final (p, pos) in at) p.box(pos)]);
      }
    });

    test('clusters at world zoom come apart as you zoom in', () {
      int pins(double z) => crowded.pinsAt(zoomed(z), null).length;
      expect(pins(minScale), lessThan(8));
      expect(pins(1.2), greaterThan(pins(minScale)));
      expect(crowded.pinsAt(zoomed(20), null).where((p) => p.$1.isCluster), isEmpty);
    });

    test('every pin has a 44×44 touch area of its own', () {
      for (final m in zooms) {
        for (final (pin, pos) in crowded.pinsAt(m, null)) {
          for (final o in const [
            Offset(21.9, 21.9), Offset(-21.9, 21.9), Offset(21.9, -21.9), Offset(-21.9, -21.9),
            Offset.zero,
          ]) {
            final hit = crowded.pinAt(m, pos + o, null);
            expect(hit, isNotNull);
            if (o == Offset.zero) expect(identical(hit, pin), isTrue);
          }
        }
      }
      expect(overlay.pinAt(world, const Offset(5, 5), null), isNull);
      final buc = g.city('RO', '1159151263')!;
      final m = zoomed(3);
      expect(
          overlay.cityAt(m, MapCamera.toScreen(m, buc.position) + const Offset(21, 21), [buc]), buc);
      expect(
          overlay.cityAt(m, MapCamera.toScreen(m, buc.position) + const Offset(23, 0), [buc]), isNull);
    });

    test('the selected country has no pin and is in no cluster', () {
      for (final m in zooms) {
        expect(crowded.pinsAt(m, 'RO').expand((p) => p.$1.members).map((c) => c.code),
            isNot(contains('RO')));
      }
    });

    test('moving the map does not change the clusters', () {
      final moved = world.clone()..setTranslationRaw(-50, 20, 0);
      final a = crowded.pinsAt(world, null);
      final b = crowded.pinsAt(moved, null);
      final shift = b.first.$2 - a.first.$2;
      for (var i = 0; i < a.length; i++) {
        expect((b[i].$2 - a[i].$2 - shift).distance, lessThan(1e-6));
      }
    });

    (List<String>, List<String>) labels(MapOverlay o, Matrix4 m, {bool regions = false}) {
      final visible = screen.deflate(4);
      final pins = o.pinsAt(m, null);
      final occupied = [for (final (p, at) in pins) p.outer(at)];
      final pinNames = o.pinNames(pins, visible, occupied);
      final land = o.landNames(
          camera: m,
          visible: visible,
          occupied: [...occupied, for (final (_, b) in pinNames) b],
          regions: {if (regions) 'RO': loadTestRegions('RO')});
      final boxes = [for (final (_, b) in pinNames) b, for (final (_, b) in land) b];
      expectNoOverlap(boxes);
      for (final b in boxes) {
        expect(occupied.any(b.overlaps), isFalse, reason: 'over a pin');
        expect(screen.contains(b.topLeft) && screen.contains(b.bottomRight), isTrue, reason: 'cut');
      }
      return ([for (final (i, _) in pinNames) i.$1], [for (final (i, _) in land) i.$1]);
    }

    test('at every zoom names never overlap, cover pins or are cut off', () {
      for (final m in zooms) {
        labels(crowded, m);
        labels(crowded, m, regions: true);
      }
    });

    test('world zoom: only countries with teachers are named; zoomed in, others too', () {
      expect(labels(overlay, world).$2, isEmpty);
      final opening = MapCamera.centreOn(g.countries['MN']!.label, 0.22, screen);
      expect(labels(overlay, opening).$1, contains('Mongolia'));
      expect(labels(overlay, opening).$2, isEmpty);
      expect(labels(overlay, zoomed(1.2)).$2, contains('Turkey'));
    });

    test('zoomed in: region names', () {
      final m = MapCamera.fit(g.countries['RO']!.focus, screen.size, minScale: 0.01);
      expect(labels(overlay, m, regions: true).$2.length, greaterThanOrEqualTo(8));
      // inside the country, never across its (selected) outline
      final ro = g.countries['RO']!.detail;
      final names = overlay.landNames(
          camera: m, visible: screen, occupied: const [], regions: {'RO': loadTestRegions('RO')});
      final regionNames = {for (final r in loadTestRegions('RO').regions) r.name};
      for (final ((name, _), box) in names) {
        if (!regionNames.contains(name)) continue; // a neighbouring country's name
        for (final p in [box.topLeft, box.topRight, box.bottomLeft, box.bottomRight]) {
          expect(ro.contains(MapCamera.toMap(m, p)), isTrue);
        }
      }
    });

    test('city names next to their pins, not overlapping', () {
      final m = MapCamera.fit(g.countries['RO']!.focus, screen.size, minScale: 0.01);
      final cities = [
        for (final id in SampleMapStatsRepository.sample['RO']!.cities!.keys)
          (g.city('RO', id)!, MapCamera.toScreen(m, g.city('RO', id)!.position), 6.0),
      ];
      final pinsAt = [for (final (_, at, r) in cities) Rect.fromCircle(center: at, radius: r)];
      final names = overlay.cityLabels(cities, screen, pinsAt);
      expect(names.length, cities.length);
      expectNoOverlap([for (final (_, box) in names) box]);
    });
  });

  test('pins drop in one after the other, all in place at the end', () {
    expect([for (var i = 0; i < 3; i++) pinDrop(0, i, 3)], [0, 0, 0]);
    expect(pinDrop(0.4, 0, 3), greaterThan(pinDrop(0.4, 1, 3)));
    expect([for (var i = 0; i < 3; i++) pinDrop(1, i, 3)], [1, 1, 1]);
    expect(pinDrop(0.6, 0, 1), 1);
  });

  test('world totals: restricted countries are countries, but never online', () {
    final t = mapSummary(const [
      CountryStats(code: 'RO', teachers: 5, online: 2, cities: {}, otherCities: 5),
      CountryStats(code: 'KH', teachers: 4),
      CountryStats(code: 'MN', fewerThan3: true),
    ]);
    expect(t, (countries: 3, online: 2));
  });
}
