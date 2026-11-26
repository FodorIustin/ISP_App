import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/map_geometry.dart';
import '../models/map_stats.dart';
import '../services/map_camera.dart';
import '../services/map_labels.dart';
import 'push_pin.dart';
import 'world_map_palette.dart';

/// Every bubble and pin can be tapped within a square of this size (points), however small it looks.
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

  /// A white circle; a long number (100+) stretches it sideways.
  double get height => isCluster ? 34 : 28;
  double get width => math.max(height, 12 + text.length * (isCluster ? 7.4 : 6.8));
  Rect box(Offset at) => Rect.fromCenter(center: at, width: width, height: height);

  /// With the online ring at its widest, or the shadow.
  Rect outer(Offset at) => box(at).inflate(online ? 6 : 3);
}

/// A published city (the server lists only cities with at least 3 teachers): a push
/// pin, with its name and number in a pill next to it.
class CityPin {
  const CityPin({required this.code, required this.city, required this.teachers});

  final String code;
  final MapCity city;
  final int teachers;

  static List<CityPin> of(Map<String, CountryStats> stats, MapGeometry g) => [
        for (final s in stats.values)
          for (final e in (s.cities ?? const <String, int>{}).entries)
            if (g.city(s.code, e.key) case final city?)
              CityPin(code: s.code, city: city, teachers: e.value),
      ]..sort((a, b) => b.teachers != a.teachers
          ? b.teachers.compareTo(a.teachers)
          : a.city.id.compareTo(b.city.id));
}

/// A name on the map and where it goes (screen pixels).
typedef PlacedLabel = ({String text, TextPainter painter, Rect box});

/// A city pin's name pill.
typedef PlacedPill = ({CityPin pin, TextPainter name, TextPainter count, Rect box});

/// Everything drawn in *screen* pixels above the land (bubbles, push pins, names), and
/// where it is. The painters draw it and taps are tested against it.
///
/// Zoom thresholds are multiples of [worldScale], the zoom at which the whole world
/// fits the screen (set by the map for its viewport).
class MapOverlay {
  MapOverlay({
    required this.geometry,
    required this.pins,
    required this.palette,
    required this.countryName,
    this.cityPins = const [],
    this.worldScale = double.infinity,
  });

  final MapGeometry geometry;
  final List<CountryPin> pins;
  final List<CityPin> cityPins;
  final WorldMapPalette palette;
  final String Function(String code) countryName;

  /// Pixels per map unit at which the whole world fits the screen. Infinity (the
  /// default) means never past any threshold: no city pins.
  double worldScale;

  /// City pins from this zoom, × [worldScale] (and the selected country's from
  /// [selectedPinsFrom]).
  static const double pinsFrom = 3.5;
  static const double selectedPinsFrom = 1.5;

  /// Country names: smallest on-screen area (px²) of the main landmass for a name at all
  /// (so more names appear as you zoom in).
  static const double namesFromArea = 450;

  /// A name's size goes with how big the country really is (its main landmass, map
  /// units²), not with the zoom: Russia 15 pt capitals, Algeria 13.5 pt capitals,
  /// Germany 12 pt, Romania 11 pt.
  static (double, bool) nameSize(double mapArea) => mapArea >= 150000
      ? (15, true)
      : mapArea >= 40000
          ? (13.5, true)
          : mapArea >= 8000
              ? (12, false)
              : (11, false);

  final _texts = <(String, TextStyle), TextPainter>{};
  (double, String?, double)? _groupedFor;
  List<MapPin> _groups = const [];

  late final Set<String> _active = {for (final p in pins) p.code};

  /// Countries by size of their main landmass, largest first.
  late final List<MapCountryShape> _bySize = [...geometry.countries.values]
    ..sort((a, b) => (b.focus.width * b.focus.height).compareTo(a.focus.width * a.focus.height));

  /// Second choice for a country's name: the middle of its main landmass, where that is
  /// inside the country.
  late final Map<String, Offset> _middle = {
    for (final c in geometry.countries.values)
      if (c.detail.contains(c.focus.center)) c.code: c.focus.center,
  };

  late final TextStyle bubbleStyle = palette.ui(12, FontWeight.w600, color: palette.bubbleText);
  late final TextStyle clusterStyle = palette.ui(13, FontWeight.w600, color: palette.bubbleText);
  late final TextStyle pillNameStyle = palette.ui(12, FontWeight.w600);
  late final TextStyle pillCountStyle = palette.ui(12, FontWeight.w600, color: palette.number);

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

  // ── Which markers show ──────────────────────────────────────────────────────

  /// Whether [code]'s city pins show at this zoom.
  bool cityPinsShown(String code, double scale, String? selected) =>
      scale >= worldScale * pinsFrom || (code == selected && scale >= worldScale * selectedPinsFrom);

  /// The published cities with a pin at this zoom.
  List<CityPin> cityPinsAt(double scale, String? selected) =>
      [for (final c in cityPins) if (cityPinsShown(c.code, scale, selected)) c];

  /// Countries whose city pins show (their bubble is hidden then).
  Set<String> _withCityPins(double scale, String? selected) =>
      {for (final c in cityPinsAt(scale, selected)) c.code};

  /// The country bubbles and where they are on screen. The selected country has none
  /// (the sheet shows its number), nor has a country whose city pins are showing.
  List<(MapPin, Offset)> pinsAt(Matrix4 camera, String? selected) {
    final scale = MapCamera.scaleOf(camera);
    if (_groupedFor != (scale, selected, worldScale)) {
      _groupedFor = (scale, selected, worldScale);
      final hidden = _withCityPins(scale, selected);
      final shown = [
        for (final p in pins)
          if (p.code != selected && !hidden.contains(p.code)) p,
      ];
      final anchors = [for (final p in shown) p.anchor];
      final weights = [for (final p in shown) p.weight];
      _groups = [
        for (final g in clusterPins(anchors, weights, scale, size: mapTouchSize))
          MapPin([for (final i in g) shown[i]], groupCentre(g, anchors, weights)),
      ];
    }
    return [for (final g in _groups) (g, MapCamera.toScreen(camera, g.anchor))];
  }

  /// The bubble whose touch area is at a screen position, or null.
  MapPin? pinAt(Matrix4 camera, Offset screen, String? selected) {
    MapPin? best;
    var bestDistance = double.infinity;
    for (final (pin, at) in pinsAt(camera, selected)) {
      final d = screen - at;
      if (d.dx.abs() > math.max(mapTouchSize, pin.width) / 2 || d.dy.abs() > mapTouchSize / 2) {
        continue;
      }
      if (d.distance < bestDistance) {
        best = pin;
        bestDistance = d.distance;
      }
    }
    return best;
  }

  /// The city pin whose touch area (44 × 44 around the whole pin) is at a screen
  /// position, or null; the nearest head wins.
  CityPin? cityPinAt(Matrix4 camera, Offset screen, String? selected) {
    CityPin? best;
    var bestDistance = double.infinity;
    for (final c in cityPinsAt(MapCamera.scaleOf(camera), selected)) {
      final tip = MapCamera.toScreen(camera, c.city.position);
      if (!PushPin.touchArea(tip).contains(screen)) continue;
      final d = (screen - (tip + PushPin.headCentre)).distance;
      if (d < bestDistance) {
        best = c;
        bestDistance = d;
      }
    }
    return best;
  }

  // ── Names ───────────────────────────────────────────────────────────────────

  Rect _centred(Offset c, Size s) => Rect.fromCenter(center: c, width: s.width, height: s.height);

  /// The pills next to the city pins: right of the head, else left; skipped where there
  /// is no room.
  List<PlacedPill> pills(List<(CityPin, Offset)> pinTips, Rect visible, List<Rect> occupied,
      {String? highlighted}) {
    final candidates = <LabelCandidate<(CityPin, TextPainter, TextPainter)>>[];
    // the highlighted city first, then by number
    final ordered = [...pinTips]
      ..sort((a, b) => (b.$1.city.id == highlighted ? 1 : 0) - (a.$1.city.id == highlighted ? 1 : 0));
    for (final (pin, tip) in ordered) {
      final name = text(pin.city.name, pillNameStyle);
      final count = text('${pin.teachers}', pillCountStyle);
      final size = Size(name.width + count.width + 6 + 20, math.max(name.height, count.height) + 8);
      final head = tip + PushPin.headCentre;
      candidates.add(LabelCandidate((pin, name, count), [
        _centred(head + Offset(10 + size.width / 2, 0), size),
        _centred(head - Offset(10 + size.width / 2, 0), size),
      ]));
    }
    return [
      for (final ((pin, name, count), box) in placeLabels(candidates, visible: visible, occupied: occupied))
        (pin: pin, name: name, count: count, box: box),
    ];
  }

  /// Country names, Google Maps style: the larger a country is on screen, the sooner
  /// (and larger) its name; the selected country and countries with teachers first. A
  /// name that would overlap another, a bubble or a pin, or be cut off, is left out.
  ///
  /// [onlySelected]: just the selected country's name (placed before the pills, so it
  /// always has a place); otherwise every name but that one.
  List<PlacedLabel> countryLabels(Matrix4 camera, String? selected, Rect visible,
      List<Rect> occupied, List<(MapPin, Offset)> bubbles, {bool onlySelected = false}) {
    final scale = MapCamera.scaleOf(camera);
    final bubbleOf = <String, (MapPin, Offset)>{
      for (final b in bubbles)
        if (!b.$1.isCluster) b.$1.members.single.code: b,
    };
    final area = <String, double>{
      for (final c in _bySize) c.code: c.focus.width * c.focus.height * scale * scale,
    };
    int rank(MapCountryShape c) => c.code == selected ? 0 : (_active.contains(c.code) ? 1 : 2);
    final order = [..._bySize]..sort((a, b) {
        final r = rank(a) - rank(b);
        return r != 0 ? r : area[b.code]!.compareTo(area[a.code]!);
      });

    final candidates = <LabelCandidate<(String, TextPainter)>>[];
    for (final c in order) {
      if ((c.code == selected) != onlySelected) continue;
      final a = area[c.code]!;
      // the selected country is always named; one with teachers from half the usual size
      final important = rank(c) < 2;
      if (c.code != selected && a < namesFromArea * (important ? 0.5 : 1)) continue;
      final at = MapCamera.toScreen(camera, c.label);
      final middle = _middle[c.code];
      // only countries near the screen (their label point within a screen of it)
      if (!visible.inflate(visible.longestSide).contains(at)) continue;

      final name = countryName(c.code);
      final (natural, upper) = nameSize(c.focus.width * c.focus.height);
      final size = c.code == selected ? 15.0 : natural;
      final shown = upper ? name.toUpperCase() : name;
      // measured in one colour; the colour is chosen once placed (see _recolour)
      final t = text(shown,
          palette.mapName(size, FontWeight.w600, onActive: false, letterSpacing: upper ? 1 : 0.2));
      // far wider than the country: not yet (except the important ones)
      if (!important && t.width > c.focus.width * scale * 3) continue;

      final boxes = <Rect>[];
      final bubble = bubbleOf[c.code];
      if (bubble != null) {
        // next to its own bubble: below, then above
        final (pin, b) = bubble;
        final half = pin.outer(b).height / 2 + 2 + t.height / 2;
        boxes.add(_centred(b + Offset(0, half), t.size));
        boxes.add(_centred(b - Offset(0, half), t.size));
      } else {
        final points = [at, if (middle != null) MapCamera.toScreen(camera, middle)];
        for (final p in points) {
          boxes.add(_centred(p, t.size));
        }
        if (c.code == selected) {
          // pins may sit on the label point: then near it, as long as it stays inside
          for (final p in points) {
            for (final dy in const [0.8, -0.8, 1.6, -1.6, 2.4, -2.4, 3.2, -3.2, 4, -4, 4.8, -4.8]) {
              for (final dx in const [0.0, 0.35, -0.35, 0.7, -0.7]) {
                final box = _centred(p + Offset(dx * t.width, dy * t.height), t.size);
                if (_inside(c, MapCamera.toMap(camera, box.center))) boxes.add(box);
              }
            }
          }
        }
      }
      candidates.add(LabelCandidate((shown, t), boxes));
    }
    return [
      for (final ((s, t), box) in placeLabels(candidates, visible: visible, occupied: occupied))
        (text: s, painter: _recolour(s, t, box, camera), box: box),
    ];
  }

  bool _inside(MapCountryShape c, Offset mapPoint) =>
      c.bbox.contains(mapPoint) && c.detail.contains(mapPoint);

  /// White on a country with teachers, dark elsewhere: decided by where the name ended
  /// up (next to a bubble it may lie on the light land or the sea).
  TextPainter _recolour(String s, TextPainter t, Rect box, Matrix4 camera) {
    final style = (t.text! as TextSpan).style!;
    final under = _countryAt(MapCamera.toMap(camera, box.center));
    final onActive = under != null && _active.contains(under);
    final want = palette.mapName(style.fontSize!, style.fontWeight!,
        onActive: onActive, letterSpacing: style.letterSpacing ?? 0.2);
    return text(s, want);
  }

  String? _countryAt(Offset mapPoint) {
    for (final d in geometry.disputed) {
      if (d.bbox.contains(mapPoint) && d.detail.contains(mapPoint)) return null;
    }
    for (final c in geometry.countries.values) {
      if (_inside(c, mapPoint)) return c.code;
    }
    return null;
  }
}

/// How far one bubble has dropped in while the map opens: [t] runs 0 → 1 for all,
/// each starting a little later. 0 = not there yet, 1 = in place.
double pinDrop(double t, int index, int count) {
  if (t >= 1) return 1;
  final start = count <= 1 ? 0.0 : 0.5 * index / (count - 1);
  return ((t - start) / 0.5).clamp(0, 1);
}

/// What the overlay shows for one camera: computed once per frame, painted, and kept
/// for tests.
class MapOverlayLayout {
  const MapOverlayLayout({
    required this.bubbles,
    required this.cityPins,
    required this.pills,
    required this.labels,
  });

  final List<(MapPin, Offset)> bubbles;

  /// Each with the screen position of its needle's tip (= the city).
  final List<(CityPin, Offset)> cityPins;
  final List<PlacedPill> pills;
  final List<PlacedLabel> labels;
}

/// Paints [MapOverlay]; repaints with every camera change, which is cheap: a few dozen
/// shapes and cached texts.
class WorldMapOverlayPainter extends CustomPainter {
  WorldMapOverlayPainter({
    required this.camera,
    required this.drop,
    required this.overlay,
    required this.selected,
    required this.highlightedCityId,
    required this.insets,
  }) : super(repaint: Listenable.merge([camera, drop]));

  final ValueNotifier<Matrix4> camera;

  /// 0 → 1 while the bubbles drop in.
  final Animation<double> drop;
  final MapOverlay overlay;
  final String? selected;
  final String? highlightedCityId;

  /// Covered by the summary, the legend or the sheet: no names there.
  final EdgeInsets insets;

  /// What was painted last (tests).
  MapOverlayLayout? lastLayout;

  WorldMapPalette get _p => overlay.palette;

  /// Where everything goes for [m] on a screen of [size].
  MapOverlayLayout layout(Matrix4 m, Size size) {
    final screen = Offset.zero & size;
    final visible = insets.deflateRect(screen).deflate(4);
    final scale = MapCamera.scaleOf(m);
    final bubbles = overlay.pinsAt(m, selected);
    final tips = [
      for (final c in overlay.cityPinsAt(scale, selected))
        if (screen.inflate(40).contains(MapCamera.toScreen(m, c.city.position)))
          (c, MapCamera.toScreen(m, c.city.position)),
    ];
    final occupied = <Rect>[
      for (final (pin, at) in bubbles) pin.outer(at),
      for (final (_, tip) in tips) PushPin.bounds(tip),
    ];
    // country names never wait for the numbers (nor for the bubbles to drop in): they
    // keep clear of where the bubbles will be
    // the selected country's name first, then the pills, then the other names
    final selectedName =
        overlay.countryLabels(m, selected, visible, occupied, bubbles, onlySelected: true);
    occupied.addAll([for (final l in selectedName) l.box]);
    final pills = overlay.pills(tips, visible, occupied, highlighted: highlightedCityId);
    occupied.addAll([for (final p in pills) p.box]);
    final labels = [
      ...selectedName,
      ...overlay.countryLabels(m, selected, visible, occupied, bubbles),
    ];
    return MapOverlayLayout(bubbles: bubbles, cityPins: tips, pills: pills, labels: labels);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final m = camera.value;
    final screen = Offset.zero & size;
    final l = lastLayout = layout(m, size);
    final fill = Paint();
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = _p.bubbleOutline;
    final shadow = Paint()
      ..color = _p.bubbleShadow
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5);

    for (final label in l.labels) {
      label.painter.paint(canvas, label.box.topLeft);
    }

    // pins from the back (north) to the front, so a lower head covers a higher needle
    final pins = [...l.cityPins]..sort((a, b) => a.$2.dy.compareTo(b.$2.dy));
    for (final (_, tip) in pins) {
      PushPin.paint(canvas, tip, _p);
    }
    // bubbles over the pins: a bubble's number must stay readable
    for (var i = 0; i < l.bubbles.length; i++) {
      final (pin, target) = l.bubbles[i];
      if (!screen.inflate(40).contains(target)) continue;
      final t = pinDrop(drop.value, i, l.bubbles.length);
      if (t == 0) continue;
      final at = target - Offset(0, 70 * (1 - Curves.easeOutBack.transform(t)));
      final box = pin.box(at);
      final shape = RRect.fromRectAndRadius(box, Radius.circular(box.height / 2));
      canvas.drawRRect(shape.shift(const Offset(0, 1.5)), shadow);
      canvas.drawRRect(shape, fill..color = _p.bubble);
      canvas.drawRRect(shape, ring);
      final text = overlay.text(pin.text, pin.isCluster ? overlay.clusterStyle : overlay.bubbleStyle);
      text.paint(canvas, at - Offset(text.width / 2, text.height / 2));
    }

    for (final pill in l.pills) {
      final shape = RRect.fromRectAndRadius(pill.box, Radius.circular(pill.box.height / 2));
      canvas.drawRRect(shape.shift(const Offset(0, 1)), shadow);
      canvas.drawRRect(shape, fill..color = _p.surface);
      final highlighted = pill.pin.city.id == highlightedCityId;
      canvas.drawRRect(
          shape,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = highlighted ? 2 : 1
            ..color = highlighted ? _p.active : _p.bubbleOutline);
      final y = pill.box.center.dy;
      pill.name.paint(canvas, Offset(pill.box.left + 10, y - pill.name.height / 2));
      pill.count.paint(canvas, Offset(pill.box.right - 10 - pill.count.width, y - pill.count.height / 2));
    }
  }

  @override
  bool shouldRepaint(WorldMapOverlayPainter old) =>
      old.camera != camera ||
      old.drop != drop ||
      old.overlay != overlay ||
      old.selected != selected ||
      old.highlightedCityId != highlightedCityId ||
      old.insets != insets;
}

/// The green "online now" rings. Separate, under the bubbles, so their slow pulse
/// repaints only a few outlines and not the names.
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
      ..strokeWidth = overlay.palette.onlineWidth
      ..color = overlay.palette.online.withValues(alpha: 1 - 0.35 * t);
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
