import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/map_geometry.dart';
import 'map_effects.dart';
import 'world_map_palette.dart';

/// Paints the land, in map units, inside the InteractiveViewer (which scales and moves
/// the result). The sea is the screen's background (a gradient fixed to the screen).
///
/// Borders must look equally thin at every zoom, so their width is divided by the
/// zoom. To avoid repainting the whole world on every frame of a pinch, the zoom
/// passed in here ([strokeScale]) is rounded to steps of about 19%: panning never
/// repaints (the picture is just moved), zooming repaints only when it crosses a
/// step or the outlines switch between world and detail. The blurred land shadow and
/// the glow of the countries with teachers come ready-made from [effects] (images).
class WorldMapPainter extends CustomPainter {
  WorldMapPainter({
    required this.geometry,
    required this.active,
    required this.palette,
    required this.strokeScale,
    required this.useDetail,
    required this.selected,
    this.effects,
  }) : super(repaint: effects);

  final MapGeometry geometry;

  /// ISO codes of the countries with teachers: all drawn in one colour, whatever
  /// their number.
  final Set<String> active;
  final WorldMapPalette palette;
  final double strokeScale;
  final bool useDetail;
  final String? selected;

  /// The land shadow and the glow, as images (none: not drawn, e.g. in tests).
  final MapEffects? effects;

  /// Zoom (pixels per map unit) from which rivers are drawn.
  static const riversFrom = 0.4;

  void _drawEffect(Canvas canvas, ui.Image? image) {
    final e = effects;
    if (e == null || image == null) return;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      e.rect,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..style = PaintingStyle.fill;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final px = 1 / strokeScale; // one on-screen point, in map units
    Path shape(MapCountryShape c) => useDetail ? c.detail : c.world;
    Path disputedShape(MapDisputedShape d) => useDetail ? d.detail : d.world;

    // the land, lifted off the sea
    _drawEffect(canvas, effects?.shadow);

    // land without teachers: one warm grey, thin warm borders
    fill.color = palette.land;
    for (final c in geometry.countries.values) {
      if (!active.contains(c.code)) canvas.drawPath(shape(c), fill);
    }
    for (final d in geometry.disputed) {
      canvas.drawPath(disputedShape(d), fill);
    }
    stroke
      ..color = palette.border
      ..strokeWidth = palette.borderWidth * px;
    for (final c in geometry.countries.values) {
      if (!active.contains(c.code)) canvas.drawPath(shape(c), stroke);
    }

    // countries with teachers: navy, a soft glow around them, a thin white border
    _drawEffect(canvas, effects?.glow);
    fill.color = palette.active;
    for (final code in active) {
      final c = geometry.countries[code];
      if (c != null) canvas.drawPath(shape(c), fill);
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

    stroke
      ..color = palette.activeBorder
      ..strokeWidth = palette.activeBorderWidth * px;
    for (final code in active) {
      final c = geometry.countries[code];
      if (c != null) canvas.drawPath(shape(c), stroke);
    }

    // disputed areas: ordinary land over everything (never part of a country's colour),
    // with their own border
    fill.color = palette.land;
    stroke
      ..color = palette.border
      ..strokeWidth = palette.borderWidth * px;
    for (final d in geometry.disputed) {
      canvas.drawPath(disputedShape(d), fill);
      canvas.drawPath(disputedShape(d), stroke);
    }

    final sel = selected == null ? null : geometry.countries[selected];
    if (sel != null) {
      // all other land fades: the sea's colour laid over it at 40% (the sea itself
      // doesn't change)
      final world = Offset.zero & size;
      canvas.save();
      canvas.clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(world.inflate(world.longestSide))
          ..addPath(shape(sel), Offset.zero),
      );
      canvas.drawPath(
        MapEffects.landOf(geometry, detail: useDetail),
        fill..color = palette.ocean.withValues(alpha: 1 - palette.othersOpacity),
      );
      canvas.restore();

      canvas.drawPath(
        shape(sel),
        stroke
          ..color = palette.selectedHalo
          ..strokeWidth = palette.selectedHaloWidth * px,
      );
      canvas.drawPath(
        shape(sel),
        stroke
          ..color = palette.selectedOutline
          ..strokeWidth = palette.selectedWidth * px,
      );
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
      old.effects != effects;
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
