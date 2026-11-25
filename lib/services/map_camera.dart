import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/rendering.dart' show EdgeInsets, Matrix4;

import 'map_projection.dart';

/// The maths behind panning, zooming and "flying" the world map.
///
/// A camera position is a [Matrix4] that turns map units into screen pixels:
/// a uniform scale (pixels per map unit) plus a translation. This is the matrix
/// that InteractiveViewer's TransformationController holds.
class MapCamera {
  MapCamera._();

  /// Closest zoom allowed, in pixels per map unit (about city level: ~60 km
  /// across a phone screen).
  static const double maxScale = 64;

  /// Above this zoom (pixels per map unit) the precise outlines are drawn.
  static const double detailScale = 1.2;

  /// Fallback first view (when no country has teachers yet): Europe.
  static Rect get europe {
    final topLeft = MapProjection.project(-12, 62);
    final bottomRight = MapProjection.project(42, 34);
    return Rect.fromPoints(topLeft, bottomRight);
  }

  /// Furthest zoom out: the whole world fits on screen.
  static double minScale(Size viewport, Size map) =>
      math.min(viewport.width / map.width, viewport.height / map.height);

  /// Pixels per map unit. The camera never rotates and scales x and y equally,
  /// so this is the x scale. (Not getMaxScaleOnAxis(): that includes the z axis,
  /// which stays 1, so it would report 1 for every zoom below 1.)
  static double scaleOf(Matrix4 m) => m.storage[0];

  static Matrix4 _matrix(double scale, double tx, double ty) =>
      Matrix4.diagonal3Values(scale, scale, 1)..setTranslationRaw(tx, ty, 0);

  /// Camera that shows [target] (map units) as large as possible inside the
  /// [viewport] minus [padding] (e.g. the bottom sheet's height), centred there.
  static Matrix4 fit(
    Rect target,
    Size viewport, {
    EdgeInsets padding = EdgeInsets.zero,
    required double minScale,
    double maxScale = MapCamera.maxScale,
  }) {
    final area = padding.deflateRect(Offset.zero & viewport);
    final w = math.max(target.width, 1e-6);
    final h = math.max(target.height, 1e-6);
    final scale = math.min(area.width / w, area.height / h).clamp(minScale, maxScale);
    return _matrix(
      scale,
      area.center.dx - target.center.dx * scale,
      area.center.dy - target.center.dy * scale,
    );
  }

  /// Camera with [point] (map units) at the centre of [area] (screen pixels).
  static Matrix4 centreOn(Offset point, double scale, Rect area) =>
      _matrix(scale, area.center.dx - point.dx * scale, area.center.dy - point.dy * scale);

  /// Camera [m] zoomed by [factor], with the map point under [focal] (screen pixels)
  /// staying where it is.
  static Matrix4 zoomAbout(Matrix4 m, Offset focal, double factor, {required double minScale}) {
    final scale = scaleOf(m);
    final next = (scale * factor).clamp(minScale, maxScale).toDouble();
    final t = m.getTranslation();
    final k = next / scale;
    return _matrix(next, focal.dx - (focal.dx - t.x) * k, focal.dy - (focal.dy - t.y) * k);
  }

  /// Map point at a screen position under camera [m].
  static Offset toMap(Matrix4 m, Offset screen) {
    final s = scaleOf(m);
    final t = m.getTranslation();
    return Offset((screen.dx - t.x) / s, (screen.dy - t.y) / s);
  }

  /// Keeps the map from being dragged away: any map point may be brought to the
  /// middle of the screen, but no further (so the map edge can reach the centre of
  /// the screen, never leave it). Only the translation is changed.
  static Matrix4 clampPan(Matrix4 m, Size viewport, Size map) {
    final scale = scaleOf(m);
    final t = m.getTranslation();
    final w = map.width * scale;
    final h = map.height * scale;
    final tx = t.x.clamp(viewport.width / 2 - w, viewport.width / 2).toDouble();
    final ty = t.y.clamp(viewport.height / 2 - h, viewport.height / 2).toDouble();
    if (tx == t.x && ty == t.y) return m;
    return m.clone()..setTranslationRaw(tx, ty, 0);
  }

  /// Screen position of a map point under camera [m].
  static Offset toScreen(Matrix4 m, Offset mapPoint) {
    final s = scaleOf(m);
    final t = m.getTranslation();
    return Offset(mapPoint.dx * s + t.x, mapPoint.dy * s + t.y);
  }
}
