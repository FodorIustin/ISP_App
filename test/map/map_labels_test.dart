import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/map_stats.dart';
import 'package:my_app/services/map_camera.dart';
import 'package:my_app/services/map_labels.dart';
import 'package:my_app/services/map_stats_repository.dart';
import 'package:my_app/widgets/push_pin.dart';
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
    final minScale = MapCamera.minScale(screen.size, g.size);
    MapOverlay overlayOf(Map<String, CountryStats> stats) => MapOverlay(
          geometry: g,
          pins: CountryPin.of(stats, g),
          cityPins: CityPin.of(stats, g),
          palette: WorldMapPalette.paperNavy,
          countryName: (c) => g.names.countryName(c, const Locale('en')),
          worldScale: minScale,
        );
    // many small neighbours, some restricted: the hard case
    final crowded = overlayOf({
      ...SampleMapStatsRepository.sample,
      for (final (i, c) in ['MD', 'RS', 'MK', 'XK', 'ME', 'BA', 'HR', 'SI', 'AT', 'SK', 'CZ'].indexed)
        c: country(c, i + 1, online: i % 2),
      'LU': const CountryStats(code: 'LU', fewerThan3: true),
    });
    final overlay = overlayOf(SampleMapStatsRepository.sample);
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
        final scale = MapCamera.scaleOf(m);
        final withPins = {for (final c in crowded.cityPinsAt(scale, null)) c.code};
        final bubbled = crowded.pins.where((p) => !withPins.contains(p.code));
        expect(at.expand((p) => p.$1.members).map((c) => c.code).toSet().length,
            bubbled.length);
        expect(at.fold(0, (n, p) => n + p.$1.members.length), bubbled.length);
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
      // a city pin: 44 × 44 around the whole pin (its tip is on the city)
      final buc = g.city('RO', '1159151263')!;
      final m = zoomed(8);
      final tip = MapCamera.toScreen(m, buc.position);
      for (final o in const [Offset(0, -1), Offset(21, 3), Offset(-21, -39), Offset(0, -29)]) {
        expect(overlay.cityPinAt(m, tip + o, null)?.city, buc, reason: '$o');
      }
      expect(overlay.cityPinAt(m, tip + const Offset(23, 0), null), isNull);
      expect(overlay.cityPinAt(m, tip + const Offset(0, 6), null), isNull);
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

    /// Everything placed on a [screen]-sized map, checked: no name overlaps another, a
    /// bubble, a pin or a pill, and none is cut off.
    ///
    /// The names are decided for [decideAt] (default: [m]) and then only follow the map.
    MapOverlayLayout layout(MapOverlay o, Matrix4 m, {String? selected, Matrix4? decideAt}) {
      final drop = AnimationController(vsync: const TestVSync(), value: 1);
      addTearDown(drop.dispose);
      final d = decideAt ?? m;
      final bubbles = o.pinsAt(d, selected);
      o.decideLabels(d, selected, screen.deflate(4), [
        for (final (pin, at) in bubbles) pin.outer(at),
        for (final c in o.cityPinsAt(MapCamera.scaleOf(d), selected))
          PushPin.bounds(MapCamera.toScreen(d, c.city.position)),
      ], bubbles);
      final l = WorldMapOverlayPainter(
        camera: ValueNotifier(m),
        drop: drop,
        overlay: o,
        selected: selected,
        highlightedCityId: null,
        insets: EdgeInsets.zero,
        labelFade: drop,
      ).layout(m, screen.size);
      if (decideAt != null) return l; // moved since: names may have left the screen
      final labels = [for (final x in l.labels) x.box];
      // the selected country's name may lie over its own pins (it always shows)
      final others = [for (final x in l.labels) if (x.code != selected) x.box];
      final pills = [for (final x in l.pills) x.box];
      expectNoOverlap([...labels, ...pills]);
      final markers = [
        for (final (pin, at) in l.bubbles) pin.outer(at),
        for (final (_, tip) in l.cityPins) PushPin.bounds(tip),
      ];
      for (final b in [...others, ...pills]) {
        expect(markers.any(b.overlaps), isFalse, reason: '$b over a bubble or pin');
        expect(screen.contains(b.topLeft) && screen.contains(b.bottomRight), isTrue,
            reason: '$b cut off');
      }
      for (final b in labels) {
        expect(screen.contains(b.topLeft) && screen.contains(b.bottomRight), isTrue,
            reason: '$b cut off');
      }
      return l;
    }

    List<String> names(MapOverlayLayout l) => [for (final x in l.labels) x.text];

    /// As after selecting a country: it fills the screen.
    Matrix4 fitted(String code) => MapCamera.fit(g.countries[code]!.focus, screen.size,
        padding: const EdgeInsets.all(24), minScale: minScale);

    test('at every zoom names never overlap, cover bubbles or pins, or are cut off', () {
      for (final m in zooms) {
        layout(crowded, m);
        layout(overlay, m);
        layout(overlay, m, selected: 'RO');
      }
      for (final code in ['US', 'BR', 'IN', 'AU', 'JP']) {
        for (var z = minScale; z < 8; z *= 1.5) {
          layout(overlay, MapCamera.centreOn(g.countries[code]!.label, z, screen));
        }
      }
    });

    Matrix4 at(String code, double times) =>
        MapCamera.centreOn(g.countries[code]!.label, minScale * times, screen);

    test('the map opens on the whole world, whatever the data', () {
      final opening = MapCamera.world(screen.size, g.size);
      expect(MapCamera.scaleOf(opening), closeTo(minScale, 1e-9));
      expect(opening.storage, world.storage);
      // the whole map is on screen, centred
      final r = Rect.fromPoints(
          MapCamera.toScreen(opening, Offset.zero), MapCamera.toScreen(opening, g.size.bottomRight(Offset.zero)));
      expect(r.left, greaterThanOrEqualTo(-1e-6));
      expect(r.top, greaterThanOrEqualTo(-1e-6));
      expect(r.right, lessThanOrEqualTo(screen.width + 1e-6));
      expect(r.bottom, lessThanOrEqualTo(screen.height + 1e-6));
      expect(r.center.dx, closeTo(screen.center.dx, 1e-6));
      expect(r.center.dy, closeTo(screen.center.dy, 1e-6));
    });

    test('the opening (world) view, and any zoom-out from it: only the opening names', () {
      final o = overlayOf(SampleMapStatsRepository.sample);
      Set<String> codes(MapOverlayLayout l) => {for (final x in l.labels) x.code};
      const giantCodes = MapOverlay.openingNames;
      expect(giantCodes, containsAll(['RU', 'IN', 'KZ', 'DZ', 'SD', 'ZA', 'SA', 'IR', 'AR', 'MX', 'ID']));
      expect(giantCodes.intersection({'CD', 'ML'}), isEmpty, reason: 'never DR Congo or Mali');
      final atStart = codes(layout(o, world));
      expect(atStart, containsAll(['RU', 'CA']));
      expect(giantCodes, containsAll(atStart), reason: 'at the opening view: $atStart');
      for (final out in [0.8, 0.5]) {
        final t = world.getTranslation();
        final m = Matrix4.diagonal3Values(minScale * out, minScale * out, 1)
          ..setTranslationRaw(t.x * out, t.y * out, 0);
        expect(giantCodes, containsAll(codes(layout(o, m))), reason: 'zoomed out ×$out');
      }
      // DR Congo and Mali come once zoomed in, like any other country
      expect(o.labelEligible('CD', minScale, null, screen.width), isFalse);
      expect(o.labelEligible('CD', 2.4, null, screen.width), isTrue);
    });

    test('beyond the opening zoom: a name once its main landmass is 18% of the screen width', () {
      final o = overlayOf(SampleMapStatsRepository.sample);
      final width = g.countries['DE']!.focus.width;
      double scaleFor(double share) => share * screen.width / width;
      // (the opening, world zoom is below these)
      expect(o.labelEligible('DE', scaleFor(0.17), null, screen.width), isFalse);
      expect(o.labelEligible('DE', scaleFor(0.19), null, screen.width), isTrue);
      // ISP teachers don't change it; the selected country always
      expect(o.labelEligible('RO', scaleFor(0.05), null, screen.width), isFalse);
      expect(o.labelEligible('MD', minScale, 'MD', screen.width), isTrue);
    });

    test('size by width on screen: 12 → 14 → 17 → 21 pt (watermark)', () {
      final s12 = MapOverlay.labelStyleFor(0.2);
      expect([s12.size, s12.upper, s12.weight], [12, false, FontWeight.w600]);
      final s14 = MapOverlay.labelStyleFor(0.35);
      expect([s14.size, s14.upper, s14.spacing, s14.weight], [14, true, 1.2, FontWeight.w700]);
      final s17 = MapOverlay.labelStyleFor(0.5);
      expect([s17.size, s17.upper, s17.spacing], [17, true, 2]);
      final s21 = MapOverlay.labelStyleFor(0.8);
      expect([s21.size, s21.upper, s21.spacing, s21.opacity], [21, true, 3.5, 0.85]);
      // with city pins on screen never under 14 pt; capitals from 14 pt
      expect(MapOverlay.labelStyleFor(0.2, withPins: true).size, 14);
      for (final share in [0.1, 0.2, 0.3, 0.5, 0.8]) {
        final look = MapOverlay.labelStyleFor(share);
        if (look.size >= 14) expect(look.upper, isTrue);
      }
    });

    test('a country name is always at least 3 pt larger than city names at the same zoom', () {
      final o = overlayOf(SampleMapStatsRepository.sample);
      var checked = 0;
      for (final code in ['RO', 'BG', 'UA', 'PL', 'AL']) {
        for (var z = minScale; z < 40; z *= 1.3) {
          final l = layout(o, MapCamera.centreOn(g.countries[code]!.label, z, screen));
          if (l.pills.isEmpty) continue;
          for (final pill in l.pills) {
            expect((pill.name.text! as TextSpan).style!.fontSize, MapOverlay.cityNameSize);
            expect((pill.name.text! as TextSpan).style!.fontWeight, FontWeight.w500);
          }
          for (final label in l.labels) {
            final size = (label.painter.text! as TextSpan).style!.fontSize!;
            expect(size, greaterThanOrEqualTo(MapOverlay.cityNameSize + 3), reason: label.text);
            checked++;
          }
        }
      }
      expect(checked, greaterThan(10));
    });

    test('a pill flips to the other side of its pin, or hides, rather than cover a name', () {
      final o = overlayOf(SampleMapStatsRepository.sample);
      for (var z = 1.0; z < 30; z *= 1.4) {
        final l = layout(o, MapCamera.centreOn(g.countries['RO']!.label, z, screen),
            selected: 'RO');
        for (final pill in l.pills) {
          for (final label in l.labels) {
            expect(pill.box.overlaps(label.box), isFalse, reason: '${pill.pin.city.name} on ${label.text}');
          }
        }
        // the pins stay, pill or not
        final m = MapCamera.centreOn(g.countries['RO']!.label, z, screen);
        final onScreen = SampleMapStatsRepository.sample['RO']!.cities!.keys
            .where((id) => screen.inflate(40).contains(MapCamera.toScreen(m, g.city('RO', id)!.position)));
        expect(l.cityPins.where((p) => p.$1.code == 'RO').length, onScreen.length);
      }
    });

    test('short names; Montserrat', () {
      final l = layout(overlayOf(SampleMapStatsRepository.sample), world);
      final russia = (l.labels.firstWhere((x) => x.text == 'RUSSIA').painter.text! as TextSpan).style!;
      expect([russia.fontFamily, russia.fontWeight], ['Montserrat', FontWeight.w700]);
      expect(names(l), isNot(contains("PEOPLE'S REPUBLIC OF CHINA")));
      for (final (code, short) in [
        ('US', 'USA'), ('CN', 'China'), ('BA', 'Bosnia'), ('MK', 'N. Macedonia'),
        ('CD', 'DR Congo'), ('CZ', 'Czechia'),
      ]) {
        expect(g.countries[code]!.shortName, short);
      }
    });

    test('a name stays glued to its point while panning, and only changes at a decision', () {
      final none = overlayOf(const {});
      final m = at('DE', 5);
      final before = layout(none, m);
      expect(before.labels, isNotEmpty);
      final t = m.getTranslation();
      final moved = m.clone()..setTranslationRaw(t.x - 37, t.y + 23, 0);
      final after = layout(none, moved, decideAt: m); // panned, no decision yet
      expect(names(after), names(before), reason: 'no names come or go while panning');
      for (final l in after.labels) {
        final was = before.labels.firstWhere((x) => x.code == l.code);
        expect(l.box.topLeft - was.box.topLeft, const Offset(-37, 23) * 1, reason: l.text);
        // the same geographic point
        final c = none.labels.firstWhere((x) => x.code == l.code);
        expect((MapCamera.toMap(moved, l.box.topLeft - c.offset) - g.countries[l.code]!.label)
                .distance,
            lessThan(1e-6));
      }
      // after the decision at rest: still on the same points
      for (final l in layout(none, moved).labels) {
        final c = none.labels.firstWhere((x) => x.code == l.code);
        expect(c.anchor, g.countries[l.code]!.label);
      }
    });

    test('names: white on a country with teachers, dark elsewhere', () {
      final l = layout(overlay, fitted('RO'), selected: 'RO');
      final ro = l.labels.firstWhere((x) => x.text.toLowerCase() == 'romania');
      expect((ro.painter.text! as TextSpan).style!.color, WorldMapPalette.paperNavy.labelLight);
      final others = l.labels.where((x) => x.text.toLowerCase() == 'turkey');
      for (final x in others) {
        expect((x.painter.text! as TextSpan).style!.color, WorldMapPalette.paperNavy.labelDark);
      }
    });

    test('city pins: only past 3.5× the world view, and only published cities', () {
      final published = {
        for (final s in SampleMapStatsRepository.sample.values) ...?s.cities?.keys,
      };
      for (var z = minScale; z < 30; z *= 1.25) {
        final pins = overlay.cityPinsAt(z, null);
        if (z < minScale * MapOverlay.pinsFrom) {
          expect(pins, isEmpty, reason: 'zoom $z');
        } else {
          expect(pins, isNotEmpty);
          expect(pins.map((c) => c.city.id).toSet(), published);
        }
      }
      // every published city has a pin, even with 1 or 2 teachers (Constanța: 2)
      expect(overlay.cityPins.map((c) => c.city.name), contains('Constanța'));
      // a restricted country publishes no cities: no pins
      expect(overlay.cityPins.where((c) => c.code == 'MN'), isEmpty);
      // the selected country's pins show a little earlier (it is zoomed to)
      final early = minScale * 2;
      expect(overlay.cityPinsAt(early, null), isEmpty);
      expect(overlay.cityPinsAt(early, 'RO').map((c) => c.code).toSet(), {'RO'});
    });

    test("a country's bubble goes once its city pins show", () {
      final near = zoomed(minScale * 4);
      final codes = overlay.pinsAt(near, null).expand((p) => p.$1.members).map((c) => c.code);
      expect(codes, isNot(contains('RO')), reason: 'Romania has city pins here');
      final far = zoomed(minScale * 2);
      expect(overlay.pinsAt(far, null).expand((p) => p.$1.members).map((c) => c.code),
          contains('RO'));
    });

    test('a city pin\'s tip is exactly on the city', () {
      final m = zoomed(8);
      final l = layout(overlay, m);
      for (final (c, tip) in l.cityPins) {
        expect((tip - MapCamera.toScreen(m, c.city.position)).distance, lessThan(1e-9));
      }
      expect(l.pills.map((p) => p.pin.city.name), contains('Bucharest'));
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
