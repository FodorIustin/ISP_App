import 'dart:ui';

import '../models/map_geometry.dart';

/// Which country is at [point] (in map units), or null for the ocean and for
/// grey disputed areas (which are drawn on top and are never tappable).
///
/// Cheap first: each shape's bounding box is checked before the exact
/// [Path.contains], so only one or two real polygon tests run per tap. Uses the
/// precise (detail) outlines whatever the zoom, so a tap near a border picks the
/// country that is really there.
String? hitTestCountry(MapGeometry geometry, Offset point) {
  for (final d in geometry.disputed) {
    if (d.bbox.contains(point) && d.detail.contains(point)) return null;
  }
  for (final c in geometry.countries.values) {
    if (c.bbox.contains(point) && c.detail.contains(point)) return c.code;
  }
  return null;
}
