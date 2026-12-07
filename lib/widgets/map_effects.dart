import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/painting.dart';

import '../models/map_geometry.dart';
import 'world_map_palette.dart';

/// The two soft, blurred effects of the map, rendered once into images and reused while
/// the map pans (docs/world-map.md, "Map design spec (final)"):
/// - [shadow]: under all land, ~1 px down, so the land looks lifted off the sea;
/// - [glow]: around the countries with teachers, in their own colour.
///
/// A blur is costly to draw on every frame, so each is drawn once for the visible part
/// of the map and a margin around it ([rect], in map units), at the current zoom step,
/// and drawn as an image after that. It is drawn again only when the zoom crosses a step
/// (the painter repaints then anyway), when the countries with teachers or the outline
/// level change, or when the map is panned close to the edge of what it covers.
class MapEffects extends ChangeNotifier {
  MapEffects(this.geometry, this.palette);

  final MapGeometry geometry;
  final WorldMapPalette palette;

  ui.Image? _shadow;
  ui.Image? _glow;
  Rect _rect = Rect.zero;
  Object? _key;
  bool _disposed = false;

  /// Shadow under all land; null until first drawn.
  ui.Image? get shadow => _shadow;

  /// Glow around the countries with teachers; null when there are none.
  ui.Image? get glow => _glow;

  /// The part of the map (map units) both images cover.
  Rect get rect => _rect;

  /// Largest side of an effect image, in pixels.
  static const maxPixels = 4096;

  /// All land as one path per outline level (shadow, and the fade of unselected land).
  static final _land = Expando<({Path world, Path detail})>();

  static Path landOf(MapGeometry g, {required bool detail}) {
    final land = _land[g] ??= () {
      final world = Path();
      final precise = Path();
      for (final c in g.countries.values) {
        world.addPath(c.world, Offset.zero);
        precise.addPath(c.detail, Offset.zero);
      }
      for (final d in g.disputed) {
        world.addPath(d.world, Offset.zero);
        precise.addPath(d.detail, Offset.zero);
      }
      return (world: world, detail: precise);
    }();
    return detail ? land.detail : land.world;
  }

  /// The map shows [visible] (map units) at zoom [scale] (logical pixels per map unit,
  /// already rounded to the painter's step) on a screen of [devicePixelRatio], with
  /// [active] countries: redraws the images only if what they show changed.
  void update({
    required Rect visible,
    required double scale,
    required double devicePixelRatio,
    required Set<String> active,
    required bool useDetail,
  }) {
    if (_disposed || visible.isEmpty || scale <= 0) return;
    final key = (scale, devicePixelRatio, useDetail, Object.hashAllUnordered(active), active.length);
    final inside = _rect.contains(visible.topLeft) && _rect.contains(visible.bottomRight);
    if (key == _key && (inside || _coversMap)) return;
    _key = key;

    // what is on screen and a quarter of the screen around it, within the map (and the
    // blur beyond its edges)
    final px = 1 / scale; // one logical pixel, in map units
    final margin = 8 * px;
    final map = (Offset.zero & geometry.size).inflate(margin);
    final area = visible.inflate(visible.longestSide * 0.25).intersect(map);
    if (area.isEmpty) return;
    final pixels = math.min(scale * devicePixelRatio,
        math.min(maxPixels / area.width, maxPixels / area.height));
    final w = math.max(1, (area.width * pixels).ceil());
    final h = math.max(1, (area.height * pixels).ceil());

    ui.Image render(void Function(Canvas) draw) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..scale(pixels)
        ..translate(-area.left, -area.top);
      draw(canvas);
      final picture = recorder.endRecording();
      final image = picture.toImageSync(w, h);
      picture.dispose();
      return image;
    }

    final shadow = render((canvas) {
      canvas.drawPath(
        landOf(geometry, detail: useDetail).shift(palette.landShadowOffset * px),
        Paint()
          ..color = palette.landShadow
          ..maskFilter = MaskFilter.blur(
              BlurStyle.normal, Shadow.convertRadiusToSigma(palette.landShadowBlur) * px),
      );
    });
    final glow = active.isEmpty
        ? null
        : render((canvas) {
            final paint = Paint()
              ..color = palette.activeGlow
              ..maskFilter = MaskFilter.blur(
                  BlurStyle.normal, Shadow.convertRadiusToSigma(palette.activeGlowBlur) * px);
            for (final code in active) {
              final c = geometry.countries[code];
              if (c != null) canvas.drawPath(useDetail ? c.detail : c.world, paint);
            }
          });

    // (a picture still drawing an old image keeps its own reference)
    _shadow?.dispose();
    _glow?.dispose();
    _shadow = shadow;
    _glow = glow;
    _rect = area;
    _coversMap = area.contains(map.topLeft) && area.contains(map.bottomRight);
    notifyListeners();
  }

  bool _coversMap = false;

  @override
  void dispose() {
    _disposed = true;
    _shadow?.dispose();
    _glow?.dispose();
    _shadow = null;
    _glow = null;
    super.dispose();
  }
}
