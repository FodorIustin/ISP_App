import 'dart:ui';

import '../services/country_names.dart';

/// Everything the world map draws, already projected (see
/// lib/services/map_projection.dart) and turned into [Path]s once at load time.
/// Coordinates are "map units": the world is [size] wide/tall (4096 × ~2052).
class MapGeometry {
  const MapGeometry({
    required this.size,
    required this.countries,
    required this.disputed,
    required this.cities,
    required this.names,
    required this.lakes,
    required this.rivers,
  });

  final Size size;

  /// ISO alpha-2 code → shape (236 countries; Kosovo is XK).
  final Map<String, MapCountryShape> countries;

  /// Grey areas drawn on top of the countries; never tappable.
  final List<MapDisputedShape> disputed;

  /// ISO code → the cities a teacher can pick (assets/map/cities.json).
  final Map<String, List<MapCity>> cities;

  /// Display names of countries (one place, ready for localisation).
  final CountryNames names;

  /// Drawn only; a tap on a lake is a tap on its country.
  final Path lakes;
  final Path rivers;

  MapCity? city(String countryCode, String cityId) {
    for (final c in cities[countryCode] ?? const <MapCity>[]) {
      if (c.id == cityId) return c;
    }
    return null;
  }
}

class MapCountryShape {
  const MapCountryShape({
    required this.code,
    required this.bbox,
    required this.focus,
    required this.label,
    required this.world,
    required this.detail,
    required this.regionCount,
    this.shade = 0,
  });

  final String code;

  /// Which of the close shades it is drawn in while it has no teachers (0–3): computed
  /// by the map build so that neighbours never share one (scripts/map/shades.mjs).
  final int shade;

  /// Regions in assets/map/regions/XX.json; 0 when there is no such file.
  final int regionCount;

  /// Full extent (all islands and territories); used to prefilter hit-tests.
  final Rect bbox;

  /// Extent of the main landmass (France without French Guiana); used for fly-to.
  final Rect focus;

  /// Where its bubble and name go: the middle of its main landmass (Natural Earth's
  /// LABEL_X/LABEL_Y, or the centroid of its largest polygon).
  final Offset label;

  /// Simplified outline for zoomed-out views, and the precise one for zoomed-in
  /// views and hit-testing. Same country, same coordinates.
  final Path world;
  final Path detail;
}

class MapDisputedShape {
  const MapDisputedShape({
    required this.name,
    required this.bbox,
    required this.world,
    required this.detail,
  });

  final String name;
  final Rect bbox;
  final Path world;
  final Path detail;
}

class MapCity {
  const MapCity({
    required this.id,
    required this.name,
    required this.position,
    this.region,
  });

  /// Natural Earth ne_id, stored on the user as `cityId`.
  final String id;
  final String name;

  /// Only set when two cities in the same country share a name.
  final String? region;
  final Offset position;

  String get displayName => region == null ? name : '$name ($region)';
}
