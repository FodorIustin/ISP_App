import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/map_geometry.dart';
import '../models/map_regions.dart';
import '../models/map_stats.dart';
import '../services/map_camera.dart';
import '../services/map_labels.dart';
import 'world_map_palette.dart';

/// Every pin can be tapped within a square of this size (points), however small it looks.
const double mapTouchSize = 44;

/// One country's teachers, exactly as the server published them.
class CountryPin {
  const CountryPin({
    required this.code,
    required this.anchor,
    required this.teachers,
    required this.online,
  });

  final String code;
  final Offset anchor;

  /// Null when the server only says "fewer than 3".
  final int? teachers;
  final bool online;

  double get weight => (teachers ?? 1).toDouble();

  static List<CountryPin> of(Map<String, CountryStats> stats, MapGeometry g) => [
        for (final s in stats.values)
          if (g.countries[s.code] case final c?)
            CountryPin(
              code: s.code,
              anchor: c.label,
              teachers: s.fewerThan3 ? null : s.teachers,
              online: (s.online ?? 0) > 0,
            ),
      ]..sort((a, b) => a.code.compareTo(b.code));
}

/// What is drawn as one pin: a country, or several whose pins would collide.
class MapPin {
  MapPin(this.members, this.anchor);

  final List<CountryPin> members;
  final Offset anchor;

  bool get isCluster => members.length > 1;
  late final bool online = members.any((m) => m.online);

  /// The (summed) number. A "fewer than 3" country has an unknown 1 or 2: alone it is
  /// "<3"; in a cluster it counts as 1 and the sum gets a "+" (at least that many).
  late final String text = () {
    if (!isCluster && members.single.teachers == null) return '<3';
    final sum = members.fold(0, (n, m) => n + (m.teachers ?? 1));
    return members.any((m) => m.teachers == null) ? '$sum+' : '$sum';
  }();

  double get height => isCluster ? 28 : 22;
  double get width => math.max(height, 12 + text.length * 7.2 + (isCluster ? 4 : 0));
  Rect box(Offset at) => Rect.fromCenter(center: at, width: width, height: height);

  /// With the online ring at its widest.
  Rect outer(Offset at) => box(at).inflate(online ? 6 : 2);
}

/// Everything drawn in *screen* pixels above the land (pins and names), and where it
/// is. The painters draw it and taps are tested against it.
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

  /// From this zoom (pixels per map unit) countries without teachers are named too.
  static const double otherNamesFrom = 0.6;

  final _texts = <(String, TextStyle), TextPainter>{};
  (double, String?)? _groupedFor;
  List<MapPin> _groups = const [];

  /// Countries without teachers, largest first: the order in which names get a place.
  late final List<MapCountryShape> _others = [
    for (final c in geometry.countries.values)
      if (!_active.contains(c.code)) c,
  ]..sort((a, b) => (b.focus.width * b.focus.height).compareTo(a.focus.width * a.focus.height));
  late final Set<String> _active = {for (final p in pins) p.code};

  /// Second choice for a country's name: the middle, where that is inside the country
  /// (Russia's label point is in its crowded European part).
  late final Map<String, Offset> _middle = {
    for (final c in geometry.countries.values)
      if (c.detail.contains(c.focus.center)) c.code: c.focus.center,
  };

  late final TextStyle countryStyle = _style(palette.label, 11, FontWeight.w600, palette.labelHalo);
  late final TextStyle pinNameStyle = _style(palette.label, 11, FontWeight.w600, null);
  late final TextStyle regionStyle = _style(palette.label, 10, FontWeight.w500, palette.labelHalo);
  late final TextStyle regionOnTealStyle =
      _style(palette.labelOnTeal, 10, FontWeight.w500, palette.labelOnTealHalo);
  late final TextStyle cityStyle =
      _style(palette.labelOnTeal, 12, FontWeight.w700, palette.labelOnTealHalo);
  late final TextStyle pinStyle = _style(palette.pinText, 11, FontWeight.w700, null);
  late final TextStyle clusterStyle = _style(palette.clusterText, 12, FontWeight.w700, null);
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

  /// The pins and where they are on screen. The selected country has none: the sheet
  /// shows its number, and its cities have pins of their own.
  List<(MapPin, Offset)> pinsAt(Matrix4 camera, String? selected) {
    final scale = MapCamera.scaleOf(camera);
    if (_groupedFor != (scale, selected)) {
      _groupedFor = (scale, selected);
      final shown = [for (final p in pins) if (p.code != selected) p];
      final anchors = [for (final p in shown) p.anchor];
      final weights = [for (final p in shown) p.weight];
      _groups = [
        for (final g in clusterPins(anchors, weights, scale, size: mapTouchSize))
          MapPin([for (final i in g) shown[i]], groupCentre(g, anchors, weights)),
      ];
    }
    return [for (final g in _groups) (g, MapCamera.toScreen(camera, g.anchor))];
  }

  /// The pin whose touch area is at a screen position, or null.
  MapPin? pinAt(Matrix4 camera, Offset screen, String? selected) =>
      _nearest([for (final (p, at) in pinsAt(camera, selected)) (p, at, p.width)], screen);

  /// The city whose touch area is at a screen position, or null.
  MapCity? cityAt(Matrix4 camera, Offset screen, List<MapCity> cities) => _nearest(
      [for (final c in cities) (c, MapCamera.toScreen(camera, c.position), 0.0)], screen);

  static T? _nearest<T>(List<(T, Offset, double)> items, Offset screen) {
    T? best;
    var bestDistance = double.infinity;
    for (final (item, at, width) in items) {
      final d = screen - at;
      if (d.dx.abs() > math.max(mapTouchSize, width) / 2 || d.dy.abs() > mapTouchSize / 2) continue;
      if (d.distance < bestDistance) {
        best = item;
        bestDistance = d.distance;
      }
    }
    return best;
  }

  Rect _centred(Offset c, Size s) => Rect.fromCenter(center: c, width: s.width, height: s.height);

  /// Around [at], [gap] away: below, above, right, left; sideways pushed back inside
  /// [visible] so a name near the edge isn't cut.
  List<Rect> _around(Offset at, Size own, Size text, Rect visible, {double gap = 2}) => [
        for (final o in [
          Offset(0, own.height / 2 + gap + text.height / 2),
          Offset(0, -own.height / 2 - gap - text.height / 2),
          Offset(own.width / 2 + gap + 2 + text.width / 2, 0),
          Offset(-own.width / 2 - gap - 2 - text.width / 2, 0),
        ])
          _intoView(_centred(at + o, text), visible, o.dx == 0 ? text.width / 2 : 0),
      ];

  static Rect _intoView(Rect r, Rect visible, double most) {
    var dx = 0.0;
    if (r.left < visible.left) dx = math.min(most, visible.left - r.left);
    if (r.right > visible.right) dx = -math.min(most, r.right - visible.right);
    return r.translate(dx, 0);
  }

  /// Names of the cities with a pin, next to it.
  List<((MapCity, TextPainter), Rect)> cityLabels(
      List<(MapCity, Offset, double)> cities, Rect visible, List<Rect> occupied) {
    return placeLabels(
      [
        for (final (city, at, r) in cities)
          if (visible.contains(at))
            () {
              final t = text(city.name, cityStyle);
              final around = _around(at, Size.square(r * 2), t.size, visible);
              // right first
              return LabelCandidate(
                  (city, t), [around[2], around[3], around[1], around[0]]);
            }(),
      ],
      visible: visible,
      occupied: occupied,
    );
  }

  /// Names of the countries with a pin of their own, next to it.
  List<((String, TextPainter), Rect)> pinNames(
      List<(MapPin, Offset)> pinsAt, Rect visible, List<Rect> occupied) {
    final single = [
      for (final p in pinsAt)
        if (!p.$1.isCluster && visible.contains(p.$2)) p,
    ]..sort((a, b) => b.$1.members.single.weight.compareTo(a.$1.members.single.weight));
    return placeLabels(
      [
        for (final (pin, at) in single)
          () {
            final name = countryName(pin.members.single.code);
            final t = text(name, pinNameStyle);
            final size = Size(t.width + 8, t.height + 4);
            return LabelCandidate((name, t), _around(at, pin.outer(at).size, size, visible));
          }(),
      ],
      visible: visible,
      occupied: occupied,
    );
  }

  /// Names of countries without teachers (zoomed in, and only where they fit), and of
  /// regions.
  List<((String, TextPainter), Rect)> landNames({
    required Matrix4 camera,
    required Rect visible,
    required List<Rect> occupied,
    required Map<String, MapRegions> regions,
  }) {
    final scale = MapCamera.scaleOf(camera);
    final candidates = <LabelCandidate<(String, TextPainter)>>[];

    if (scale >= otherNamesFrom) {
      for (final c in _others) {
        if (regions.containsKey(c.code)) continue; // its regions' names instead
        final t = text(countryName(c.code), countryStyle);
        // a name may stick out of its country a little
        if (t.width > c.focus.width * scale * 1.25) continue;
        candidates.add(LabelCandidate((countryName(c.code), t), [
          _centred(MapCamera.toScreen(camera, c.label), t.size),
          if (_middle[c.code] case final middle?)
            _centred(MapCamera.toScreen(camera, middle), t.size),
        ]));
      }
    }
    regions.forEach((code, r) {
      final style = _active.contains(code) ? regionOnTealStyle : regionStyle;
      final bySize = [...r.regions]
        ..sort((a, b) => (b.bounds.width * b.bounds.height)
            .compareTo(a.bounds.width * a.bounds.height));
      for (final region in bySize) {
        if (region.name.isEmpty) continue;
        final at = MapCamera.toScreen(camera, region.label);
        if (!visible.contains(at)) continue;
        final t = text(region.name, style);
        if (t.width > region.bounds.width * scale * 1.1) continue;
        candidates.add(LabelCandidate((region.name, t), [_centred(at, t.size)]));
      }
    });
    return placeLabels(candidates, visible: visible, occupied: occupied);
  }
}

/// How far one pin has dropped in while the map opens: [t] runs 0 → 1 for all pins,
/// each starting a little later. 0 = not there yet, 1 = in place.
double pinDrop(double t, int index, int count) {
  if (t >= 1) return 1;
  final start = count <= 1 ? 0.0 : 0.5 * index / (count - 1);
  return ((t - start) / 0.5).clamp(0, 1);
}

/// Paints [MapOverlay]; repaints with every camera change, which is cheap: a few dozen
/// shapes and cached texts.
class WorldMapOverlayPainter extends CustomPainter {
  WorldMapOverlayPainter({
    required this.camera,
    required this.drop,
    required this.overlay,
    required this.selected,
    required this.cities,
    required this.highlightedCityId,
    required this.regions,
    required this.tappedRegion,
    required this.insets,
  }) : super(repaint: Listenable.merge([camera, drop]));

  final ValueNotifier<Matrix4> camera;

  /// 0 → 1 while the pins drop in.
  final Animation<double> drop;
  final MapOverlay overlay;
  final String? selected;

  /// City pins of the selected country.
  final List<MapCity> cities;
  final String? highlightedCityId;
  final Map<String, MapRegions> regions;

  /// Its name is shown for a moment.
  final MapRegion? tappedRegion;

  /// Covered by the summary, the legend or the sheet: no names there.
  final EdgeInsets insets;

  WorldMapPalette get _p => overlay.palette;

  @override
  void paint(Canvas canvas, Size size) {
    final m = camera.value;
    final screen = Offset.zero & size;
    final visible = insets.deflateRect(screen).deflate(4);
    final fill = Paint();
    final ring = Paint()..style = PaintingStyle.stroke;
    final occupied = <Rect>[];

    final pins = overlay.pinsAt(m, selected);
    for (final (pin, at) in pins) {
      occupied.add(pin.outer(at));
    }
    final cityPins = [
      for (final c in cities)
        (c, MapCamera.toScreen(m, c.position), c.id == highlightedCityId ? 8.5 : 6.0),
    ]..sort((a, b) => b.$3.compareTo(a.$3)); // the highlighted one gets its name first
    for (final (_, at, r) in cityPins) {
      occupied.add(Rect.fromCircle(center: at, radius: r));
    }

    // names first, pins on top
    if (drop.value >= 1) {
      final cityNames = overlay.cityLabels(cityPins, visible, occupied);
      occupied.addAll([for (final (_, box) in cityNames) box]);
      final pinNames = overlay.pinNames(pins, visible, occupied);
      occupied.addAll([for (final (_, box) in pinNames) box]);
      for (final ((_, text), box) in overlay.landNames(
          camera: m, visible: visible, occupied: occupied, regions: regions)) {
        text.paint(canvas, box.topLeft);
      }
      for (final ((_, text), box) in pinNames) {
        canvas.drawRRect(
            RRect.fromRectAndRadius(box, const Radius.circular(5)), fill..color = _p.labelChip);
        text.paint(canvas, box.topLeft + const Offset(4, 2));
      }
      for (final ((_, text), box) in cityNames) {
        text.paint(canvas, box.topLeft);
      }
    }

    for (var i = 0; i < pins.length; i++) {
      final (pin, target) = pins[i];
      if (!screen.inflate(40).contains(target)) continue;
      final t = pinDrop(drop.value, i, pins.length);
      if (t == 0) continue;
      final at = target - Offset(0, 70 * (1 - Curves.easeOutBack.transform(t)));
      final box = pin.box(at);
      final shape = RRect.fromRectAndRadius(box, Radius.circular(box.height / 2));
      canvas.drawRRect(shape, fill..color = pin.isCluster ? _p.cluster : _p.pin);
      canvas.drawRRect(
          shape,
          ring
            ..strokeWidth = pin.isCluster ? 2 : 1.5
            ..color = pin.isCluster ? _p.clusterOutline : _p.pinOutline);
      final text = overlay.text(pin.text, pin.isCluster ? overlay.clusterStyle : overlay.pinStyle);
      text.paint(canvas, at - Offset(text.width / 2, text.height / 2));
    }

    ring
      ..strokeWidth = 1.5
      ..color = _p.pinOutline;
    for (final (_, at, r) in cityPins.reversed) {
      if (!screen.inflate(20).contains(at)) continue;
      canvas.drawCircle(at, r, fill..color = _p.cityPin);
      canvas.drawCircle(at, r, ring);
    }

    final region = tappedRegion;
    if (region != null) {
      final t = overlay.text(region.name, overlay.bubbleStyle);
      final at = MapCamera.toScreen(m, region.label);
      if (!screen.contains(at)) return;
      final box = MapOverlay._intoView(
          Rect.fromCenter(center: at, width: t.width + 20, height: t.height + 12),
          visible,
          double.infinity);
      final shape = RRect.fromRectAndRadius(box, const Radius.circular(8));
      canvas.drawRRect(shape, fill..color = _p.chip.withValues(alpha: 1));
      canvas.drawRRect(shape, ring..color = _p.selectedOutline);
      t.paint(canvas, box.center - Offset(t.width / 2, t.height / 2));
    }
  }

  @override
  bool shouldRepaint(WorldMapOverlayPainter old) =>
      old.camera != camera ||
      old.drop != drop ||
      old.overlay != overlay ||
      old.selected != selected ||
      old.cities != cities ||
      old.highlightedCityId != highlightedCityId ||
      old.regions != regions ||
      old.tappedRegion != tappedRegion ||
      old.insets != insets;
}

/// The Gold "online now" rings. Separate, under the pins, so their slow pulse repaints
/// only a few outlines and not the names.
class MapOnlinePainter extends CustomPainter {
  MapOnlinePainter({
    required this.camera,
    required this.pulse,
    required this.drop,
    required this.overlay,
    required this.selected,
  }) : super(repaint: Listenable.merge([camera, pulse, drop]));

  final ValueNotifier<Matrix4> camera;

  /// 0 → 1 → 0 …
  final Animation<double> pulse;
  final Animation<double> drop;
  final MapOverlay overlay;
  final String? selected;

  @override
  void paint(Canvas canvas, Size size) {
    if (drop.value < 1) return;
    final screen = (Offset.zero & size).inflate(40);
    final t = Curves.easeInOut.transform(pulse.value);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = overlay.palette.online.withValues(alpha: 1 - 0.25 * t);
    for (final (pin, at) in overlay.pinsAt(camera.value, selected)) {
      if (!pin.online || !screen.contains(at)) continue;
      final box = pin.box(at).inflate(2.5 + 2 * t);
      canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(box.height / 2)), paint);
    }
  }

  @override
  bool shouldRepaint(MapOnlinePainter old) =>
      old.camera != camera ||
      old.pulse != pulse ||
      old.drop != drop ||
      old.overlay != overlay ||
      old.selected != selected;
}
