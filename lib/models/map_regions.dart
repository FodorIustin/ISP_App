import 'dart:ui';

/// The regions (states, provinces, counties) of one country, from
/// assets/map/regions/XX.json. Drawing and names only: there are never numbers per
/// region (privacy).
class MapRegions {
  const MapRegions({required this.regions, required this.borders});

  final List<MapRegion> regions;

  /// The borders between regions (not the country's own outline).
  final Path borders;

  /// The region at [point] (map units), or null.
  MapRegion? at(Offset point) {
    for (final r in regions) {
      if (r.bounds.contains(point) && r.path.contains(point)) return r;
    }
    return null;
  }
}

class MapRegion {
  const MapRegion({
    required this.name,
    required this.label,
    required this.path,
    required this.bounds,
  });

  /// English name; empty when Natural Earth has none.
  final String name;

  /// A point inside the region, for its name.
  final Offset label;
  final Path path;
  final Rect bounds;
}
