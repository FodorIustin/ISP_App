import 'package:flutter/material.dart';

import '../models/map_geometry.dart';
import '../models/map_regions.dart';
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
    required this.buckets,
    required this.palette,
    required this.strokeScale,
    required this.useDetail,
    required this.selected,
    required this.regions,
  });

  final MapGeometry geometry;

  /// Colour step per ISO code, for countries with teachers.
  final Map<String, int> buckets;
  final WorldMapPalette palette;
  final double strokeScale;
  final bool useDetail;
  final String? selected;

  /// Zoom (pixels per map unit) from which rivers are drawn.
  static const riversFrom = 0.4;

  /// Countries whose regions are shown.
  final Map<String, MapRegions> regions;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..style = PaintingStyle.fill;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;

    Path shape(MapCountryShape c) => useDetail ? c.detail : c.world;
    final active = [
      for (final code in buckets.keys) ?geometry.countries[code],
    ];

    for (final c in geometry.countries.values) {
      if (buckets.containsKey(c.code)) continue;
      fill.color = palette.landFor(c.shade);
      canvas.drawPath(shape(c), fill);
    }
    // the glow lies over the neighbours and the sea, under the countries themselves
    stroke.color = palette.glow;
    for (final w in palette.glowWidths) {
      stroke.strokeWidth = w / strokeScale;
      for (final c in active) {
        canvas.drawPath(shape(c), stroke);
      }
    }
    for (final c in active) {
      fill.color = palette.fillFor(buckets[c.code]!);
      canvas.drawPath(shape(c), fill);
    }

    regions.forEach((code, r) {
      final c = geometry.countries[code];
      if (c == null) return;
      canvas.save();
      canvas.clipPath(shape(c)); // regions come from a more detailed source
      canvas.drawPath(
        r.borders,
        stroke
          ..color = palette.regionBorder
          ..strokeWidth = palette.regionBorderWidth / strokeScale,
      );
      canvas.restore();
    });

    // at world zoom rivers would only be clutter
    if (strokeScale >= riversFrom) {
      canvas.drawPath(
        geometry.rivers,
        stroke
          ..color = palette.river
          ..strokeWidth = palette.riverWidth / strokeScale,
      );
    }
    canvas.drawPath(geometry.lakes, fill..color = palette.ocean);

    // grey areas go over the regions and the water too
    fill.color = palette.disputed;
    for (final d in geometry.disputed) {
      canvas.drawPath(useDetail ? d.detail : d.world, fill);
    }
    stroke
      ..color = palette.border
      ..strokeWidth = palette.borderWidth / strokeScale;
    for (final c in geometry.countries.values) {
      canvas.drawPath(shape(c), stroke);
    }
    for (final d in geometry.disputed) {
      canvas.drawPath(useDetail ? d.detail : d.world, stroke);
    }

    final sel = selected == null ? null : geometry.countries[selected];
    if (sel != null) {
      canvas.drawPath(
        shape(sel),
        stroke
          ..color = palette.selectedOutline
          ..strokeWidth = palette.selectedWidth / strokeScale,
      );
    }
  }

  @override
  bool shouldRepaint(WorldMapPainter old) =>
      old.geometry != geometry ||
      old.buckets != buckets ||
      old.palette != palette ||
      old.strokeScale != strokeScale ||
      old.useDetail != useDetail ||
      old.selected != selected ||
      old.regions != regions;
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
