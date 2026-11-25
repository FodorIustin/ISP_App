import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/map_geometry.dart';
import '../models/map_regions.dart';
import '../models/map_stats.dart';
import '../services/map_camera.dart';
import '../services/map_labels.dart';
import 'world_map_palette.dart';

/// A country's pin: its number of teachers, exactly as the server published it.
class CountryPin {
  const CountryPin({
    required this.code,
    required this.text,
    required this.anchor,
    required this.online,
    required this.weight,
  });

  final String code;

  /// "42", or "<3" when the server only says "fewer than 3".
  final String text;
  final Offset anchor;
  final bool online;
  final int weight;

  double get radius => math.max(11, 6 + text.length * 3.6);

  /// One pin per country with teachers, the largest last (drawn on top).
  static List<CountryPin> of(Map<String, CountryStats> stats, MapGeometry g) => [
        for (final s in stats.values)
          if (g.countries[s.code] case final c?)
            CountryPin(
              code: s.code,
              text: s.fewerThan3 ? '<3' : '${s.teachers}',
              anchor: c.label,
              online: (s.online ?? 0) > 0,
              weight: s.fewerThan3 ? 1 : s.teachers!,
            ),
      ]..sort((a, b) => a.weight != b.weight
          ? a.weight.compareTo(b.weight)
          : a.code.compareTo(b.code));
}

/// Everything drawn in *screen* pixels above the land (pins and names), and where it
/// is. The painter draws it and taps are tested against it.
class MapOverlay {
  MapOverlay({
    required this.geometry,
    required this.pins,
    required this.palette,
    required this.countryName,
  });

  final MapGeometry geometry;
  final List<CountryPin> pins;
  final WorldMapPalette palette;
  final String Function(String code) countryName;

  final _texts = <(String, TextStyle), TextPainter>{};
  double? _spreadScale;
  List<Offset> _spread = const [];

  /// Countries by size, for the order in which names get their place.
  late final List<MapCountryShape> _bySize = [...geometry.countries.values]
    ..sort((a, b) => (b.focus.width * b.focus.height).compareTo(a.focus.width * a.focus.height));

  /// Second choice for a country's name: the middle, where that is inside the country
  /// (Russia's label point is in its crowded European part).
  late final Map<String, Offset> _middle = {
    for (final c in geometry.countries.values)
      if (c.detail.contains(c.focus.center)) c.code: c.focus.center,
  };
  late final Map<String, int> _weight = {for (final p in pins) p.code: p.weight};

  late final TextStyle countryStyle = _style(palette.label, 11, FontWeight.w600, palette.labelHalo);
  late final TextStyle regionStyle = _style(palette.regionLabel, 10, FontWeight.w500, palette.labelHalo);
  late final TextStyle cityStyle = _style(palette.regionLabel, 12, FontWeight.w700, palette.labelHalo);
  late final TextStyle pinStyle = _style(palette.pinText, 11, FontWeight.w700, null);
  late final TextStyle bubbleStyle = _style(palette.chipText, 13, FontWeight.w600, null);

  static TextStyle _style(Color color, double size, FontWeight weight, Color? halo) => TextStyle(
        color: color,
        fontSize: size,
        fontWeight: weight,
        height: 1.1,
        shadows: halo == null
            ? null
            : [Shadow(color: halo, blurRadius: 3), Shadow(color: halo, blurRadius: 1.5)],
      );

  TextPainter text(String s, TextStyle style) => _texts[(s, style)] ??= TextPainter(
        text: TextSpan(text: s, style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();

  void dispose() {
    for (final t in _texts.values) {
      t.dispose();
    }
    _texts.clear();
  }

  /// Where each pin is on screen (its country's pin is left out while selected).
  List<(CountryPin, Offset)> pinsAt(Matrix4 camera, String? selected) {
    final scale = MapCamera.scaleOf(camera);
    if (scale != _spreadScale) {
      _spreadScale = scale;
      _spread = spreadPins(
          [for (final p in pins) p.anchor], [for (final p in pins) p.radius], scale);
    }
    return [
      for (var i = 0; i < pins.length; i++)
        if (pins[i].code != selected)
          (pins[i], MapCamera.toScreen(camera, pins[i].anchor) + _spread[i]),
    ];
  }

  /// The pin at a screen position, or null. Pins are small, so a little outside counts.
  CountryPin? pinAt(Matrix4 camera, Offset screen, String? selected) {
    CountryPin? best;
    var bestDistance = double.infinity;
    for (final (pin, at) in pinsAt(camera, selected)) {
      final d = (screen - at).distance;
      if (d <= math.max(pin.radius + 5, 18) && d < bestDistance) {
        best = pin;
        bestDistance = d;
      }
    }
    return best;
  }

  Rect _centred(Offset c, Size s) => Rect.fromCenter(center: c, width: s.width, height: s.height);

  /// Names of the cities with a pin, next to it; [occupied] gets their pins.
  List<((MapCity, TextPainter), Rect)> cityLabels(
      List<(MapCity, Offset, double)> cities, Rect visible, List<Rect> occupied) {
    return placeLabels(
      [
        for (final (city, at, r) in cities)
          () {
            final t = text(city.name, cityStyle);
            final dx = r + 4 + t.width / 2;
            return LabelCandidate((city, t), [
              for (final o in [
                Offset(dx, 0),
                Offset(-dx, 0),
                Offset(0, -r - 2 - t.height / 2),
                Offset(0, r + 2 + t.height / 2),
              ])
                _centred(at + o, t.size),
            ]);
          }(),
      ],
      visible: visible,
      occupied: occupied,
    );
  }

  /// Names of countries (only those wide enough on screen, and the ones with
  /// teachers), then of regions; never overlapping each other or [occupied].
  List<((String, TextPainter), Rect)> nameLabels({
    required Matrix4 camera,
    required Rect visible,
    required List<Rect> occupied,
    required Map<String, Offset> pinOf,
    required Map<String, MapRegions> regions,
  }) {
    final scale = MapCamera.scaleOf(camera);
    final candidates = <LabelCandidate<(String, TextPainter)>>[];

    void country(MapCountryShape c) {
      if (regions.containsKey(c.code)) return; // its regions' names instead
      final name = countryName(c.code);
      final pin = pinOf[c.code];
      final at = pin ?? MapCamera.toScreen(camera, c.label);
      if (!visible.inflate(60).contains(at)) return;
      final t = text(name, countryStyle);
      // a name may stick out of its country a little
      if (t.width > c.focus.width * scale * 1.25) return;
      candidates.add(LabelCandidate((name, t), [
        if (pin == null) ...[
          _centred(at, t.size),
          if (_middle[c.code] case final middle?)
            _centred(MapCamera.toScreen(camera, middle), t.size),
        ] else ...[
          _centred(at + Offset(0, 14 + t.height / 2), t.size),
          _centred(at - Offset(0, 14 + t.height / 2), t.size),
        ],
      ]));
    }

    final active = _bySize.where((c) => _weight.containsKey(c.code)).toList()
      ..sort((a, b) => _weight[b.code]!.compareTo(_weight[a.code]!));
    active.forEach(country);
    _bySize.where((c) => !_weight.containsKey(c.code)).forEach(country);

    for (final r in regions.values) {
      final bySize = [...r.regions]
        ..sort((a, b) => (b.bounds.width * b.bounds.height)
            .compareTo(a.bounds.width * a.bounds.height));
      for (final region in bySize) {
        if (region.name.isEmpty) continue;
        final at = MapCamera.toScreen(camera, region.label);
        if (!visible.inflate(60).contains(at)) continue;
        final t = text(region.name, regionStyle);
        if (t.width > region.bounds.width * scale * 1.1) continue;
        candidates.add(LabelCandidate((region.name, t), [_centred(at, t.size)]));
      }
    }
    return placeLabels(candidates, visible: visible, occupied: occupied);
  }
}

/// Paints [MapOverlay]; repaints with every camera change (it listens to [camera]),
/// which is cheap: a few dozen circles and cached texts.
class WorldMapOverlayPainter extends CustomPainter {
  WorldMapOverlayPainter({
    required this.camera,
    required this.overlay,
    required this.selected,
    required this.cities,
    required this.highlightedCityId,
    required this.regions,
    required this.tappedRegion,
  }) : super(repaint: camera);

  final ValueNotifier<Matrix4> camera;
  final MapOverlay overlay;
  final String? selected;

  /// City pins of the selected country.
  final List<MapCity> cities;
  final String? highlightedCityId;
  final Map<String, MapRegions> regions;

  /// Its name is shown for a moment.
  final MapRegion? tappedRegion;

  WorldMapPalette get _p => overlay.palette;

  @override
  void paint(Canvas canvas, Size size) {
    final m = camera.value;
    final visible = Offset.zero & size;
    final fill = Paint();
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final occupied = <Rect>[];

    final pins = overlay.pinsAt(m, selected);
    final pinOf = <String, Offset>{};
    for (final (pin, at) in pins) {
      pinOf[pin.code] = at;
      occupied.add(Rect.fromCenter(center: at, width: pin.radius * 2, height: 22));
    }
    final cityPins = [
      for (final c in cities)
        (c, MapCamera.toScreen(m, c.position), c.id == highlightedCityId ? 8.5 : 6.0),
    ]..sort((a, b) => b.$3.compareTo(a.$3)); // the highlighted one gets its name first
    for (final (_, at, r) in cityPins) {
      occupied.add(Rect.fromCircle(center: at, radius: r));
    }

    // names first, pins on top
    final cityNames = overlay.cityLabels(cityPins, visible, occupied);
    occupied.addAll([for (final (_, box) in cityNames) box]);
    for (final ((_, text), box) in overlay.nameLabels(
        camera: m, visible: visible, occupied: occupied, pinOf: pinOf, regions: regions)) {
      text.paint(canvas, box.topLeft);
    }

    for (final (pin, at) in pins) {
      if (!visible.inflate(60).contains(at)) continue;
      final anchor = MapCamera.toScreen(m, pin.anchor);
      if ((anchor - at).distance > 8) {
        // moved aside: a thin line to its country
        ring
          ..color = _p.pin.withValues(alpha: 0.7)
          ..strokeWidth = 1;
        canvas.drawLine(anchor, at, ring);
        canvas.drawCircle(anchor, 2, fill..color = _p.pin);
      }
    }
    ring
      ..strokeWidth = 1.5
      ..color = _p.pinOutline;
    for (final (pin, at) in pins) {
      if (!visible.inflate(40).contains(at)) continue;
      final box = RRect.fromRectAndRadius(
          Rect.fromCenter(center: at, width: pin.radius * 2, height: 22), const Radius.circular(11));
      canvas.drawRRect(box, fill..color = _p.pin);
      canvas.drawRRect(box, ring);
      final t = overlay.text(pin.text, overlay.pinStyle);
      t.paint(canvas, at - Offset(t.width / 2, t.height / 2));
      if (pin.online) {
        final dot = at + Offset(pin.radius - 3, -8);
        canvas.drawCircle(dot, 4.5, fill..color = _p.onlineDot);
        canvas.drawCircle(dot, 4.5, ring);
      }
    }

    for (final (_, at, r) in cityPins.reversed) {
      if (!visible.inflate(20).contains(at)) continue;
      canvas.drawCircle(at, r, fill..color = _p.cityPin);
      canvas.drawCircle(at, r, ring);
    }
    for (final ((_, text), box) in cityNames) {
      text.paint(canvas, box.topLeft);
    }

    final region = tappedRegion;
    if (region != null) {
      final t = overlay.text(region.name, overlay.bubbleStyle);
      final box = Rect.fromCenter(
          center: MapCamera.toScreen(m, region.label), width: t.width + 20, height: t.height + 12);
      canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(8)),
          fill..color = _p.chip.withValues(alpha: 1));
      canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(8)),
          ring..color = _p.selectedOutline);
      t.paint(canvas, box.center - Offset(t.width / 2, t.height / 2));
    }
  }

  @override
  bool shouldRepaint(WorldMapOverlayPainter old) =>
      old.camera != camera ||
      old.overlay != overlay ||
      old.selected != selected ||
      old.cities != cities ||
      old.highlightedCityId != highlightedCityId ||
      old.regions != regions ||
      old.tappedRegion != tappedRegion;
}
