import 'dart:ui';

import '../models/map_geometry.dart';

/// Which country is at [point] (in map units), or null for the ocean and for disputed
/// areas (drawn on top as land of their own, never tappable: see [isDisputedAt]).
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

/// Whether [point] (map units) is in a disputed area: a tap there does nothing.
bool isDisputedAt(MapGeometry geometry, Offset point) {
  for (final d in geometry.disputed) {
    if (d.bbox.contains(point) && d.detail.contains(point)) return true;
  }
  return false;
}
