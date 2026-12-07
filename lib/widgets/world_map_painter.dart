import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/map_geometry.dart';
import '../models/map_style.dart';
import '../services/map_tiles.dart';
import 'world_map_palette.dart';

/// Paints the land, in map units, inside the InteractiveViewer (which scales and moves
/// the result).
///
/// Borders must look equally thin at every zoom, so their width is divided by the
/// zoom. To avoid repainting the whole world on every frame of a pinch, the zoom
/// passed in here ([strokeScale]) is rounded to steps of about 19%: panning never
/// repaints (the picture is just moved), zooming repaints only when it crosses a
/// step or the outlines switch between world and detail.
class WorldMapPainter extends CustomPainter {
  WorldMapPainter({
    required this.geometry,
    required this.active,
    required this.palette,
    required this.strokeScale,
    required this.useDetail,
    required this.selected,
    this.regionStrength = 0,
    this.style = MapStyle.flat,
    this.tiles,
  }) : super(repaint: tiles);

  final MapGeometry geometry;

  /// ISO codes of the countries with teachers: all drawn in one colour, whatever
  /// their number.
  final Set<String> active;
  final WorldMapPalette palette;
  final double strokeScale;
  final bool useDetail;
  final String? selected;

  /// How land and sea are drawn; the raster layers come from [tiles] (none: flat).
  final MapStyle style;
  final MapTiles? tiles;

  /// A region's border is drawn once the region is at least this many points across on
  /// screen (the smaller of the two regions it separates).
  static const double regionMinPixels = 50;
  static final double _bucketMiddle = math.pow(2, 0.25).toDouble();

  /// Zoom (pixels per map unit) from which rivers are drawn.
  static const riversFrom = 0.4;

  /// How strongly region (Admin 1) borders are drawn: 0 at the world view, 1 when zoomed
  /// into a country (see WorldMapPalette.regionLine). They are always drawn, for every
  /// country, as one cached path per detail level. No region names.
  final double regionStrength;

  /// All land (every country and disputed area) as one path, per detail level: for the
  /// coastline shadow, the physical colours and the fade of the unselected land.
  static final _land = Expando<({Path world, Path detail})>();

  static ({Path world, Path detail}) landOf(MapGeometry g) => _land[g] ??= () {
        final world = Path();
        final detail = Path();
        for (final c in g.countries.values) {
          world.addPath(c.world, Offset.zero);
          detail.addPath(c.detail, Offset.zero);
        }
        for (final d in g.disputed) {
          world.addPath(d.world, Offset.zero);
          detail.addPath(d.detail, Offset.zero);
        }
        return (world: world, detail: detail);
      }();

  /// Grey depth (0 shallow … 255 deep) → [WorldMapPalette.oceanDeep], more opaque the
  /// deeper.
  ColorFilter get _depthFilter {
    final c = palette.oceanDeep;
    final k = palette.oceanDepthStrength;
    return ColorFilter.matrix([
      0, 0, 0, 0, c.r * 255, //
      0, 0, 0, 0, c.g * 255,
      0, 0, 0, 0, c.b * 255,
      k, 0, 0, 0, 0,
    ]);
  }

  /// Grey relief (128 flat) with more contrast, easing off when zoomed far in (the
  /// 1:50m relief has no more detail to give there).
  ColorFilter get _reliefFilter {
    final fade = (1 - math.log(math.max(strokeScale, 1) / 1) / math.ln2 / 4).clamp(0.45, 1.0);
    final k = 1 + (palette.reliefContrast - 1) * fade;
    final o = 128 * (1 - k);
    return ColorFilter.matrix([
      k, 0, 0, 0, o, //
      k, 0, 0, 0, o,
      k, 0, 0, 0, o,
      0, 0, 0, 1, 0,
    ]);
  }

  void _drawLayer(Canvas canvas, MapLayer layer, Paint paint) {
    final t = tiles;
    if (t == null) return;
    for (final tile in t.tilesOf(layer)) {
      canvas.drawImageRect(tile.image, MapTile.source, tile.rect, paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final map = Offset.zero & size;
    final land = landOf(geometry);
    final landPath = useDetail ? land.detail : land.world;
    Path shape(MapCountryShape c) => useDetail ? c.detail : c.world;
    final px = 1 / strokeScale; // one on-screen point, in map units

    canvas.save();
    canvas.clipRect(map); // tiles run past the map's bottom edge

    // the sea: its colour is the screen's background; deeper water darker
    if (style.showsOceanDepth) {
      _drawLayer(canvas, MapLayer.ocean,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..colorFilter = _depthFilter);
    }

    // the land, lifted off the sea by a soft shadow along the coast
    canvas.drawPath(
      landPath.shift(palette.coastShadowOffset * px),
      Paint()
        ..color = palette.coastShadow
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, palette.coastShadowBlur * px),
    );

    _paintLand(canvas, shape, landPath, px);

    final sel = selected == null ? null : geometry.countries[selected];
    if (sel != null) {
      // everything else fades: the sea's colour laid over the land at 40% is the land at
      // 60% (the sea itself doesn't change)
      canvas.drawPath(
          landPath, Paint()..color = palette.ocean.withValues(alpha: 1 - palette.othersOpacity));

      // the selected country, lifted a little over its own soft shadow, with a glow
      final lift = Offset(0, -palette.selectedLift * px);
      canvas.drawPath(
        shape(sel).shift(Offset(0, palette.selectedLift * px)),
        Paint()
          ..color = palette.selectedShadow
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, palette.selectedShadowBlur * px),
      );
      canvas.save();
      canvas.translate(lift.dx, lift.dy);
      canvas.clipPath(shape(sel));
      _paintLand(canvas, shape, landPath, px, only: sel);
      canvas.restore();

      final outline = shape(sel).shift(lift);
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(
        outline,
        stroke
          ..color = palette.selectedGlow
          ..strokeWidth = 3 * px
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, palette.selectedGlowBlur * px),
      );
      stroke.maskFilter = null;
      canvas.drawPath(
        outline,
        stroke
          ..color = palette.selectedHalo
          ..strokeWidth = palette.selectedHaloWidth * px,
      );
      canvas.drawPath(
        outline,
        stroke
          ..color = palette.selectedOutline
          ..strokeWidth = palette.selectedWidth * px,
      );
    }
    canvas.restore();
  }

  /// The land and everything on it: fills (or the natural colours), relief, region
  /// lines, rivers, lakes, disputed areas and borders. With [only], just that country
  /// (the canvas is already clipped to it).
  void _paintLand(
    Canvas canvas,
    Path Function(MapCountryShape) shape,
    Path landPath,
    double px, {
    MapCountryShape? only,
  }) {
    final fill = Paint()..style = PaintingStyle.fill;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final countries = only != null ? [only] : geometry.countries.values;

    if (style.isPhysical) {
      // natural colours, inside the coastlines; teachers' countries tinted blue
      canvas.save();
      canvas.clipPath(only != null ? shape(only) : landPath);
      fill.color = palette.ocean; // under the tiles while they load
      canvas.drawPath(only != null ? shape(only) : landPath, fill);
      _drawLayer(canvas, MapLayer.physical, Paint()..filterQuality = FilterQuality.medium);
      canvas.restore();
      for (final c in countries) {
        if (!active.contains(c.code)) continue;
        canvas.drawPath(shape(c), fill..color = palette.physicalActiveTint);
      }
    } else {
      for (final c in countries) {
        fill.color = palette.fillFor(hasTeachers: active.contains(c.code), shade: c.shade);
        canvas.drawPath(shape(c), fill);
      }
    }

    final (regionColour, regionWidth) = palette.regionLine(regionStrength);
    stroke
      ..color = regionColour
      ..strokeWidth = regionWidth * px;
    // a region's border only once the region is about [regionMinPixels] across on screen
    for (final buckets in geometry.regionLines.values) {
      buckets.forEach((b, lines) {
        // the middle of the bucket (its sizes run from 2^(b/2) to 2^((b+1)/2))
        if (MapGeometry.regionSizeOf(b) * _bucketMiddle * strokeScale < regionMinPixels) return;
        canvas.drawPath(useDetail ? lines.detail : lines.world, stroke);
      });
    }

    // at world zoom rivers would only be clutter
    if (strokeScale >= riversFrom) {
      canvas.drawPath(
        geometry.rivers,
        stroke
          ..color = palette.river
          ..strokeWidth = palette.riverWidth * px,
      );
    }
    canvas.drawPath(geometry.lakes, fill..color = palette.ocean);

    // disputed areas over the regions and the water too (they belong to no country's
    // regions); in the physical style they are natural land like the rest
    if (only == null && !style.isPhysical) {
      for (final d in geometry.disputed) {
        fill.color = palette.fillFor(hasTeachers: false, shade: d.shade);
        canvas.drawPath(useDetail ? d.detail : d.world, fill);
      }
    }
    // the mountains through the colours; neutral (no change) over flat land and water,
    // so no clip is needed. All tiles in one layer blended once (softLight reads what is
    // under it: one read for the layer, not one per tile).
    if (style.showsRelief && (tiles?.has(MapLayer.relief) ?? false)) {
      canvas.saveLayer(null, Paint()..blendMode = BlendMode.softLight);
      _drawLayer(
          canvas,
          MapLayer.relief,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..colorFilter = _reliefFilter);
      canvas.restore();
    }
    stroke
      ..color = palette.border
      ..strokeWidth = palette.borderWidth * px;
    for (final c in countries) {
      canvas.drawPath(shape(c), stroke);
    }
    if (only == null) {
      for (final d in geometry.disputed) {
        canvas.drawPath(useDetail ? d.detail : d.world, stroke);
      }
    }
    if (style.isPhysical) {
      stroke
        ..color = palette.physicalActiveOutline
        ..strokeWidth = palette.physicalActiveWidth * px;
      for (final c in countries) {
        if (active.contains(c.code)) canvas.drawPath(shape(c), stroke);
      }
    }
  }

  @override
  bool shouldRepaint(WorldMapPainter old) =>
      old.geometry != geometry ||
      old.active != active ||
      old.palette != palette ||
      old.strokeScale != strokeScale ||
      old.useDetail != useDetail ||
      old.selected != selected ||
      old.regionStrength != regionStrength ||
      old.style != style ||
      old.tiles != tiles;
}

/// What is under the finger (or the region just tapped), over the map. Separate from
/// WorldMapPainter so a touch doesn't repaint the world.
class MapPressedPainter extends CustomPainter {
  MapPressedPainter({required this.shape, required this.clip, required this.color});

  final Path? shape;

  /// The country, for a region (see WorldMapPainter).
  final Path? clip;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = shape;
    if (s == null) return;
    if (clip != null) canvas.clipPath(clip!);
    canvas.drawPath(s, Paint()..color = color);
  }

  @override
  bool shouldRepaint(MapPressedPainter old) =>
      old.shape != shape || old.clip != clip || old.color != color;
}
