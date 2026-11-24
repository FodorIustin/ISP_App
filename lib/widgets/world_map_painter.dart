import 'package:flutter/material.dart';

import '../models/map_geometry.dart';
import '../services/map_camera.dart';
import 'world_map_palette.dart';

/// Paints the countries, in map units, inside the InteractiveViewer (which
/// scales and moves the result).
///
/// Borders must look equally thin at every zoom, so their width is divided by the
/// zoom. To avoid repainting the whole world on every frame of a pinch, the zoom
/// passed in here ([strokeScale]) is rounded to steps of about 19%: panning never
/// repaints (the picture is just moved), zooming repaints only when it crosses a
/// step or the outlines switch between world and detail.
class WorldMapPainter extends CustomPainter {
  WorldMapPainter({
    required this.geometry,
    required this.fills,
    required this.palette,
    required this.strokeScale,
    required this.useDetail,
    required this.selected,
  });

  final MapGeometry geometry;

  /// Fill per ISO code; countries not in the map use [WorldMapPalette.noTeachers].
  final Map<String, Color> fills;
  final WorldMapPalette palette;
  final double strokeScale;
  final bool useDetail;
  final String? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..style = PaintingStyle.fill;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = palette.border
      ..strokeWidth = palette.borderWidth / strokeScale
      ..strokeJoin = StrokeJoin.round;

    Path shape(MapCountryShape c) => useDetail ? c.detail : c.world;

    for (final c in geometry.countries.values) {
      fill.color = fills[c.code] ?? palette.noTeachers;
      canvas.drawPath(shape(c), fill);
    }
    fill.color = palette.disputed;
    for (final d in geometry.disputed) {
      canvas.drawPath(useDetail ? d.detail : d.world, fill);
    }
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
      old.fills != fills ||
      old.palette != palette ||
      old.strokeScale != strokeScale ||
      old.useDetail != useDetail ||
      old.selected != selected;
}

/// Paints the Gold "online" dots and the Orange city pins in *screen* pixels,
/// on top of the map, so they keep the same size at any zoom. It repaints with
/// every camera change (it listens to [camera]), which is cheap: a few dozen
/// circles, against hundreds of thousands of points for the countries.
class WorldMapOverlayPainter extends CustomPainter {
  WorldMapOverlayPainter({
    required this.camera,
    required this.onlineAt,
    required this.pins,
    required this.highlightedCityId,
    required this.palette,
  }) : super(repaint: camera);

  final ValueNotifier<Matrix4> camera;

  /// Label points (map units) of countries with someone online.
  final List<Offset> onlineAt;
  final List<MapCity> pins;
  final String? highlightedCityId;
  final WorldMapPalette palette;

  static const _dotRadius = 4.5;
  static const _pinRadius = 6.0;
  static const _pinRadiusHighlighted = 8.5;

  @override
  void paint(Canvas canvas, Size size) {
    final m = camera.value;
    final view = Offset.zero & size;
    final fill = Paint()..style = PaintingStyle.fill;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = palette.pinOutline;

    for (final p in onlineAt) {
      final s = MapCamera.toScreen(m, p);
      if (!view.inflate(10).contains(s)) continue;
      fill.color = palette.onlineDot;
      canvas.drawCircle(s, _dotRadius, fill);
      canvas.drawCircle(s, _dotRadius, ring);
    }

    MapCity? highlighted;
    for (final c in pins) {
      if (c.id == highlightedCityId) {
        highlighted = c;
        continue; // drawn last, on top
      }
      _pin(canvas, MapCamera.toScreen(m, c.position), _pinRadius, fill, ring, view);
    }
    if (highlighted != null) {
      final s = MapCamera.toScreen(m, highlighted.position);
      _pin(canvas, s, _pinRadiusHighlighted, fill, ring, view);
      _label(canvas, s, highlighted.name);
    }
  }

  void _pin(Canvas canvas, Offset s, double r, Paint fill, Paint ring, Rect view) {
    if (!view.inflate(20).contains(s)) return;
    fill.color = palette.cityPin;
    canvas.drawCircle(s, r, fill);
    canvas.drawCircle(s, r, ring);
  }

  void _label(Canvas canvas, Offset at, String text) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
            fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0F1923)),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final box = Rect.fromCenter(
      center: at.translate(0, -_pinRadiusHighlighted - 14),
      width: tp.width + 12,
      height: tp.height + 6,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(6)),
      Paint()..color = const Color(0xF2FFFFFF),
    );
    tp.paint(canvas, box.topLeft.translate(6, 3));
    tp.dispose();
  }

  @override
  bool shouldRepaint(WorldMapOverlayPainter old) =>
      old.camera != camera ||
      old.onlineAt != onlineAt ||
      old.pins != pins ||
      old.highlightedCityId != highlightedCityId ||
      old.palette != palette;
}
