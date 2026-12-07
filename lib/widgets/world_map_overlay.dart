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

/// A name on the map, where it is now (screen pixels) and how visible (fading).
typedef PlacedLabel = ({String code, String text, TextPainter painter, Rect box, double opacity});

/// A country name chosen to show: glued to the country's fixed point ([anchor], map
/// units), at a fixed [offset] in points from it.
class LabelChoice {
  const LabelChoice({
    required this.code,
    required this.text,
    required this.painter,
    required this.anchor,
    required this.offset,
    this.opacity = 1,
  });

  final String code;
  final String text;
  final TextPainter painter;
  final Offset anchor;
  final Offset offset;

  /// Below 1 for the large "watermark" name of a country zoomed into.
  final double opacity;

  PlacedLabel at(Matrix4 m, double fade) => (
        code: code,
        text: text,
        painter: painter,
        box: (MapCamera.toScreen(m, anchor) + offset) & painter.size,
        opacity: opacity * fade,
      );
}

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
    this.lightNamesOnActive = true,
  });

  final MapGeometry geometry;
  final List<CountryPin> pins;
  final List<CityPin> cityPins;
  final WorldMapPalette palette;
  final String Function(String code) countryName;

  /// Names over a country with teachers are white (on its dark blue fill); false where
  /// that fill is only a light tint (physical style): dark there too.
  final bool lightNamesOnActive;

  /// City ids of pins that just appeared: they pop in (WorldMapOverlayPainter.pinPop).
  Set<String> poppingPins = const {};

  /// Pixels per map unit at which the whole world fits the screen. Infinity (the
  /// default) means never past any threshold: no city pins.
  double worldScale;

  /// City pins from this zoom, × [worldScale] (and the selected country's from
  /// [selectedPinsFrom]).
  static const double pinsFrom = 3.5;
  static const double selectedPinsFrom = 1.5;

  final _texts = <(String, TextStyle), TextPainter>{};
  (double, String?, double)? _groupedFor;
  List<MapPin> _groups = const [];

  late final Set<String> _active = {for (final p in pins) p.code};

  /// Countries by size of their main landmass, largest first.
  late final List<MapCountryShape> _bySize = [...geometry.countries.values]
    ..sort((a, b) => (b.focus.width * b.focus.height).compareTo(a.focus.width * a.focus.height));

  late final TextStyle bubbleStyle = palette.ui(12, FontWeight.w600, color: palette.bubbleText);
  late final TextStyle clusterStyle = palette.ui(13, FontWeight.w600, color: palette.bubbleText);
  late final TextStyle pillNameStyle = palette.ui(cityNameSize, FontWeight.w500);
  late final TextStyle pillCountStyle =
      palette.ui(cityNameSize, FontWeight.w600, color: palette.number);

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

  /// Country names (docs/world-map.md, "Map design spec (final)", B): which are shown is
  /// decided only at zoom steps and when the map comes to rest ([decideLabels]); between
  /// those moments each name just stays glued to its country's fixed point.
  List<LabelChoice> _labels = const [];
  List<LabelChoice> _leaving = const [];
  Set<String> _entering = const {};

  /// The names now chosen (tests).
  List<LabelChoice> get labels => _labels;

  /// The map opens on the whole world ([worldScale]). Up to that zoom only
  /// [openingNames] are named.
  double get _opening => worldScale;

  /// Beyond the opening (world) zoom, a name shows once its main landmass is this share of the
  /// screen's width.
  static const double namesFromWidth = 0.18;

  /// The names allowed at the opening view (and zoomed out from it), when on screen: the
  /// big countries, chosen by hand. Never DR Congo or Mali there (they come normally
  /// once zoomed in).
  static const Set<String> openingNames = {
    'RU', 'CA', 'US', 'GL', 'BR', 'AU', 'CN', 'IN', 'KZ', 'DZ', 'SD', 'ZA', 'SA', 'IR', 'AR',
    'MX', 'ID',
  };

  bool isOpeningName(String code) => openingNames.contains(code);

  /// Width of [code]'s main landmass on screen, as a share of [screenWidth].
  double widthShare(String code, double scale, double screenWidth) =>
      (geometry.countries[code]?.focus.width ?? 0) * scale / screenWidth;

  /// Whether [code]'s name may show at [scale] (it still needs room): up to the opening
  /// zoom only [openingNames]; beyond it, those and any country whose main landmass is at
  /// least [namesFromWidth] of the screen width. The selected country always.
  bool labelEligible(String code, double scale, String? selected, double screenWidth) {
    if (code == selected) return true;
    if (scale <= _opening * 1.02) return isOpeningName(code);
    return isOpeningName(code) || widthShare(code, scale, screenWidth) >= namesFromWidth;
  }

  /// The zoom steps at which names are decided again: every quarter octave from the
  /// opening zoom, and where city pins appear.
  int stepAt(double scale) {
    final steps = (math.log(scale / _opening) / math.ln2 * 4).floor();
    return steps * 2 + (scale >= worldScale * pinsFrom ? 1 : 0);
  }

  /// A name's look, by the width of its main landmass on screen ([share] of the screen):
  /// under 30% Montserrat SemiBold 12 pt; 30–45% Bold 14 pt capitals (spacing 1.2);
  /// 45–70% Bold 17 pt capitals (spacing 2); from 70% (zoomed into the country) Bold 21 pt
  /// capitals (spacing 3.5) at 85%, like a watermark under the pins. While city pins are
  /// on screen ([withPins]), never under 14 pt: a country name is always at least 3 pt
  /// larger than city names (11 pt).
  static ({double size, bool upper, double spacing, FontWeight weight, double opacity})
      labelStyleFor(double share, {bool withPins = false}) {
    if (share >= 0.70) {
      return (size: 21, upper: true, spacing: 3.5, weight: FontWeight.w700, opacity: 0.85);
    }
    if (share >= 0.45) {
      return (size: 17, upper: true, spacing: 2, weight: FontWeight.w700, opacity: 1);
    }
    if (share >= 0.30 || withPins) {
      return (size: 14, upper: true, spacing: 1.2, weight: FontWeight.w700, opacity: 1);
    }
    return (size: 12, upper: false, spacing: 0.2, weight: FontWeight.w600, opacity: 1);
  }

  /// City names in the pills: Inter Medium 11 pt.
  static const double cityNameSize = 11;

  /// Chooses the names to show for camera [m], in priority order (selected, the opening
  /// names, then by width on screen). A name is left out if its box would stick out of [visible] or
  /// overlap a chosen name or anything in [occupied] (bubbles, pins). Each name sits on
  /// its country's fixed point (just below the country's own bubble, if it has one
  /// there). Returns the names that appear, and remembers which disappear, for the fade.
  List<LabelChoice> decideLabels(Matrix4 m, String? selected, Rect visible, List<Rect> occupied,
      List<(MapPin, Offset)> bubbles) {
    final scale = MapCamera.scaleOf(m);
    final screenWidth = visible.width + 8;
    final withPins = cityPinsAt(scale, selected).any(
        (c) => visible.inflate(40).contains(MapCamera.toScreen(m, c.city.position)));
    final bubbleOf = <String, MapPin>{
      for (final (pin, _) in bubbles)
        if (!pin.isCluster) pin.members.single.code: pin,
    };
    int rank(MapCountryShape c) => c.code == selected ? 0 : (isOpeningName(c.code) ? 1 : 2);
    final order = [
      for (final c in _bySize)
        if (labelEligible(c.code, scale, selected, screenWidth)) c,
    ]..sort((a, b) {
        final d = rank(a) - rank(b);
        if (d != 0) return d;
        return b.focus.width.compareTo(a.focus.width);
      });

    final taken = [...occupied];
    final chosen = <LabelChoice>[];
    for (final c in order) {
      final anchor = MapCamera.toScreen(m, c.label);
      if (!visible.inflate(200).contains(anchor)) continue;
      final look = labelStyleFor(widthShare(c.code, scale, screenWidth), withPins: withPins);
      final text = look.upper ? c.shortName.toUpperCase() : c.shortName;
      final measured = this.text(text,
          palette.mapName(look.size, look.weight, onActive: false, letterSpacing: look.spacing));
      final bubble = bubbleOf[c.code];
      // centred on the point, or hanging just below the country's own bubble there
      final offset = Offset(-measured.width / 2,
          bubble == null ? -measured.height / 2 : bubble.outer(anchor).height / 2 + 2);
      final box = (anchor + offset) & measured.size;
      if (!_within(visible, box)) continue; // cut off: hidden, never moved
      // the selected country always shows (it is placed first, over its own pins)
      if (c.code != selected && taken.any(box.inflate(2).overlaps)) continue;
      // white on a country with teachers, dark on the light land
      final under = _countryAt(MapCamera.toMap(m, box.center));
      final onActive = lightNamesOnActive && under != null && _active.contains(under);
      final painter = this.text(text,
          palette.mapName(look.size, look.weight, onActive: onActive, letterSpacing: look.spacing));
      taken.add(box);
      chosen.add(LabelChoice(
          code: c.code,
          text: text,
          painter: painter,
          anchor: c.label,
          offset: offset,
          opacity: look.opacity));
    }

    final now = {for (final l in chosen) l.code};
    final before = {for (final l in _labels) l.code};
    _leaving = [for (final l in _labels) if (!now.contains(l.code)) l];
    _entering = now.difference(before);
    _labels = chosen;
    return chosen;
  }

  /// Where the names are for camera [m], with their opacity while fading ([fade] 0 → 1
  /// after each decision): they only move with the map.
  List<PlacedLabel> labelsAt(Matrix4 m, double fade) => [
        for (final l in _leaving)
          if (fade < 1) l.at(m, 1 - fade),
        for (final l in _labels) l.at(m, _entering.contains(l.code) ? fade : 1),
      ];

  static bool _within(Rect outer, Rect inner) =>
      inner.left >= outer.left &&
      inner.top >= outer.top &&
      inner.right <= outer.right &&
      inner.bottom <= outer.bottom;

  bool _inside(MapCountryShape c, Offset mapPoint) =>
      c.bbox.contains(mapPoint) && c.detail.contains(mapPoint);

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
    required this.labelFade,
    this.pinPop = kAlwaysCompleteAnimation,
  }) : super(repaint: Listenable.merge([camera, drop, labelFade, pinPop]));

  /// 0 → 1 while the pins in [MapOverlay.poppingPins] pop in.
  final Animation<double> pinPop;

  /// 0 → 1 after each decision about which names show (MapOverlay.decideLabels).
  final Animation<double> labelFade;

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
    // names were chosen at the last decision (never depend on the numbers); here they
    // only follow the map. Pills keep clear of them.
    final labels = overlay.labelsAt(m, labelFade.value);
    occupied.addAll([for (final l in labels) if (l.opacity > 0.5) l.box]);
    // a pill that would cover a name flips to the other side of its pin, or is hidden
    // (the pin stays): see pills()
    final pills = overlay.pills(tips, visible, occupied, highlighted: highlightedCityId);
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
      if (label.opacity <= 0) continue;
      if (label.opacity >= 1) {
        label.painter.paint(canvas, label.box.topLeft);
      } else {
        canvas.saveLayer(label.box.inflate(4),
            Paint()..color = Color.fromRGBO(0, 0, 0, label.opacity));
        label.painter.paint(canvas, label.box.topLeft);
        canvas.restore();
      }
    }

    // pins from the back (north) to the front, so a lower head covers a higher needle
    final pins = [...l.cityPins]..sort((a, b) => a.$2.dy.compareTo(b.$2.dy));
    final pop = Curves.easeOutBack.transform(pinPop.value.clamp(0.0, 1.0));
    for (final (c, tip) in pins) {
      final popping = pinPop.value < 1 && overlay.poppingPins.contains(c.city.id);
      if (popping && pop <= 0) continue;
      PushPin.paint(canvas, tip, _p, scale: popping ? pop : 1);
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
      old.pinPop != pinPop ||
      old.overlay != overlay ||
      old.selected != selected ||
      old.highlightedCityId != highlightedCityId ||
      old.insets != insets ||
      old.labelFade != labelFade;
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
