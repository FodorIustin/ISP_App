import 'dart:math' as math;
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
    this.regionLines = const {},
  });

  final Size size;

  /// ISO alpha-2 code → shape (236 countries; Kosovo is XK).
  final Map<String, MapCountryShape> countries;

  /// Disputed areas (Crimea, Kashmir, Western Sahara…): drawn on top of the countries as
  /// ordinary land in a shade of their own, with their own border; no name, never
  /// tappable, never part of any country's selection, outline or numbers.
  final List<MapDisputedShape> disputed;

  /// ISO code → the cities a teacher can pick (assets/map/cities.json).
  final Map<String, List<MapCity>> cities;

  /// Display names of countries (one place, ready for localisation).
  final CountryNames names;

  /// Drawn only; a tap on a lake is a tap on its country.
  final Path lakes;
  final Path rivers;

  /// The borders between regions (Admin 1) of every country (no coastlines, no country
  /// borders), coarse and detailed, drawn at every zoom (assets/map/region_lines.json;
  /// docs/world-map.md, "Map design spec (final)", A). Cached as one path per country and
  /// level, so drawing skips what is off screen (about 4× faster zoomed in than one path),
  /// and per size bucket: country → b → lines between regions about 2^(b/2) map units
  /// across (the smaller of the two), so tiny regions are drawn only once big enough.
  final Map<String, Map<int, ({Path world, Path detail})>> regionLines;

  /// How big (map units across) the regions of size bucket [b] are, at least.
  static double regionSizeOf(int b) => math.pow(2, b / 2).toDouble();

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
    this.shortName = '',
    this.labelTier = 3,
  });

  /// Its name on the map: Natural Earth's short NAME (China, USA, Bosnia, DR Congo).
  final String shortName;

  /// Its label's tier, by how big its largest polygon looks on our map: 0 the 7 largest,
  /// 1 the next 15, 2 the next 30, 3 the rest, 4 very small. Decides from which zoom its
  /// name shows and its size (docs/world-map.md, "Map design spec (final)", B).
  final int labelTier;

  final String code;

  /// Which of the close shades it is drawn in while it has no teachers (0–3): computed
  /// by the map build so that neighbours never share one (scripts/map/shades.mjs).
  final int shade;

  /// How many regions (Admin 1) it has; 0 or 1 = no region lines.
  final int regionCount;

  /// Full extent (all islands and territories); used to prefilter hit-tests.
  final Rect bbox;

  /// Extent of the main landmass (France without French Guiana); used for fly-to.
  final Rect focus;

  /// Where its bubble and name go: the visual centre of its largest polygon (the point
  /// farthest from its edges, computed by the map build).
  final Offset label;

  /// Simplified outline for zoomed-out views, and the precise one for zoomed-in
  /// views and hit-testing. Same country, same coordinates.
  final Path world;
  final Path detail;
}

class MapDisputedShape {
  const MapDisputedShape({
    required this.name,
    this.shade = 0,
    required this.bbox,
    required this.world,
    required this.detail,
  });

  final String name;

  /// Its land shade (0–3), never the same as a neighbouring country's.
  final int shade;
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
