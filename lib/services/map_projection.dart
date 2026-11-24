import 'dart:math' as math;
import 'dart:ui' show Offset;

/// The world map's coordinate space: Miller cylindrical projection, central
/// meridian 0, latitudes clipped to [latMin]..[latMax], normalised so longitude
/// -180..180 maps to x = 0..[width] and y = 0 is at [latMax], growing southwards.
///
/// The map assets (assets/map/*.json) are already projected by
/// scripts/map/build_map_data.js, so the app itself never needs this to draw the
/// map. It is the reference that the build script must match (tested in
/// test/map/map_projection_test.dart), and is handy for placing a point given in
/// longitude/latitude.
class MapProjection {
  MapProjection._();

  static const double width = 4096;
  static const double latMin = -58;
  static const double latMax = 84;

  static const double _scale = width / (2 * math.pi); // units per radian
  static final double _yTop = _millerY(latMax);

  /// Height of the map in the same units (about 2051.6).
  static final double height = (_yTop - _millerY(latMin)) * _scale;

  static double _millerY(double latDeg) {
    final phi = latDeg * math.pi / 180;
    return 1.25 * math.log(math.tan(math.pi / 4 + 0.4 * phi));
  }

  /// Longitude/latitude in degrees → map units. Latitudes outside the map's range
  /// are clamped to its top or bottom edge.
  static Offset project(double lon, double lat) {
    final clamped = lat.clamp(latMin, latMax).toDouble();
    final x = (lon * math.pi / 180 + math.pi) * _scale;
    final y = (_yTop - _millerY(clamped)) * _scale;
    return Offset(x, y);
  }
}
