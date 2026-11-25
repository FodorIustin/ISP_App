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

    test('keeps clear of pins, ignores what is off screen', () {
      final placed = placeLabels([
        LabelCandidate('on a pin', [box(50, 50)]),
        LabelCandidate('off screen', [box(-200, 0)]),
        LabelCandidate('free', [box(200, 200)]),
      ], visible: screen, occupied: [Rect.fromCircle(center: const Offset(60, 55), radius: 8)]);
      expect([for (final (item, _) in placed) item], ['free']);
    });
  });

  group('pins', () {
    final g = loadTestGeometry();
    final pins = CountryPin.of(SampleMapStatsRepository.sample, g);
    final overlay = MapOverlay(
      geometry: g,
      pins: pins,
      palette: WorldMapPalette.night,
      countryName: (c) => g.names.countryName(c, const Locale('en')),
    );
    final world = MapCamera.fit(Offset.zero & g.size, screen.size,
        minScale: MapCamera.minScale(screen.size, g.size));

    test('one per country with teachers; "<3" when the server says only that', () {
      expect(pins.map((p) => p.code).toSet(), SampleMapStatsRepository.sample.keys.toSet());
      expect(pins.firstWhere((p) => p.code == 'RO').text, '42');
      final mn = pins.firstWhere((p) => p.code == 'MN');
      expect((mn.text, mn.online), ('<3', false));
      final total = CountryPin.of({'KH': const CountryStats(code: 'KH', teachers: 4)}, g).single;
      expect((total.text, total.online), ('4', false), reason: 'restricted: total only');
    });

    test('at world zoom none covers another, and each can be tapped', () {
      final at = overlay.pinsAt(world, null);
      for (var i = 0; i < at.length; i++) {
        for (var j = i + 1; j < at.length; j++) {
          expect((at[i].$2 - at[j].$2).distance,
              greaterThan((at[i].$1.radius + at[j].$1.radius) * 0.75),
              reason: '${at[i].$1.code} ${at[j].$1.code}');
        }
      }
      for (final (pin, pos) in at) {
        expect(overlay.pinAt(world, pos, null)?.code, pin.code);
      }
      expect(overlay.pinAt(world, const Offset(5, 5), null), isNull);
    });

    test('they keep their order: Bulgaria stays south of Romania, Poland north', () {
      final y = {for (final (p, at) in overlay.pinsAt(world, null)) p.code: at.dy};
      expect(y['PL']!, lessThan(y['RO']!));
      expect(y['BG']!, greaterThan(y['RO']!));
      expect(y['GR']!, greaterThan(y['RO']!));
    });

    test('zoomed in they sit on their country; the selected one has none', () {
      final m = MapCamera.fit(g.countries['RO']!.focus, screen.size, minScale: 0.01);
      final (_, pos) = overlay.pinsAt(m, null).firstWhere((p) => p.$1.code == 'RO');
      expect((pos - MapCamera.toScreen(m, g.countries['RO']!.label)).distance, lessThan(1));
      expect(overlay.pinsAt(m, 'RO').map((p) => p.$1.code), isNot(contains('RO')));
    });

    test('moving the map does not move pins against each other', () {
      final moved = world.clone()..setTranslationRaw(-50, 20, 0);
      final a = overlay.pinsAt(world, null);
      final b = overlay.pinsAt(moved, null);
      final shift = b.first.$2 - a.first.$2;
      for (var i = 0; i < a.length; i++) {
        expect((b[i].$2 - a[i].$2 - shift).distance, lessThan(1e-6));
      }
    });

    test('country names at world zoom: some, never overlapping each other or pins', () {
      final occupied = [
        for (final (p, at) in overlay.pinsAt(world, null))
          Rect.fromCenter(center: at, width: p.radius * 2, height: 22),
      ];
      final labels = overlay.nameLabels(
          camera: world, visible: screen, occupied: occupied, pinOf: const {}, regions: const {});
      expect(labels.map((l) => l.$1.$1), contains('Russia'));
      expectNoOverlap([for (final (_, box) in labels) box]);
      for (final (_, box) in labels) {
        expect(occupied.any(box.overlaps), isFalse);
      }
    });

    test('zoomed in: region names instead of the country name, not overlapping', () {
      final m = MapCamera.fit(g.countries['RO']!.focus, screen.size, minScale: 0.01);
      final labels = overlay.nameLabels(
          camera: m,
          visible: screen,
          occupied: const [],
          pinOf: const {},
          regions: {'RO': loadTestRegions('RO')});
      final names = labels.map((l) => l.$1.$1).toSet();
      expect(names, isNot(contains('Romania')));
      expect(names.length, greaterThan(8));
      expectNoOverlap([for (final (_, box) in labels) box]);
    });

    test('city names next to their pins, not overlapping', () {
      final m = MapCamera.fit(g.countries['RO']!.focus, screen.size, minScale: 0.01);
      final cities = [
        for (final id in SampleMapStatsRepository.sample['RO']!.cities!.keys)
          (g.city('RO', id)!, MapCamera.toScreen(m, g.city('RO', id)!.position), 6.0),
      ];
      final pinsAt = [for (final (_, at, r) in cities) Rect.fromCircle(center: at, radius: r)];
      final labels = overlay.cityLabels(cities, screen, pinsAt);
      expect(labels.length, cities.length);
      expectNoOverlap([for (final (_, box) in labels) box]);
    });
  });
}
