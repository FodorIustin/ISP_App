import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/country_facts.dart';
import '../models/map_geometry.dart';
import '../models/map_stats.dart';
import '../models/map_style.dart';
import '../services/firestore_map_stats_repository.dart';
import '../services/map_asset_loader.dart';
import '../services/map_stats_repository.dart';
import '../services/map_tiles.dart';

/// Country shapes, disputed areas and cities: loaded once (in a background
/// isolate) and kept for the whole session, so reopening the map is instant.
final mapGeometryProvider = FutureProvider<MapGeometry>(
  (ref) => loadMapGeometry(rootBundle),
);

/// Each country's capital and population (the sheet's "Did you know?"), loaded once.
final mapFactsProvider = FutureProvider<Map<String, CountryFacts>>(
  (ref) async => CountryFacts.decode(await rootBundle.loadString('assets/map/facts.json')),
);

/// The raster tiles under the map (relief, ocean depth, natural colours), loaded as
/// needed and kept for the session like the shapes.
final mapTilesProvider = Provider<MapTiles>((ref) {
  final tiles = MapTiles(rootBundle);
  ref.onDispose(tiles.dispose);
  return tiles;
});

/// How the map is drawn. Fixed to [MapStyle.standard] except in debug builds, where the
/// map screen has a switch to compare the styles.
class MapStyleNotifier extends Notifier<MapStyle> {
  @override
  MapStyle build() => MapStyle.standard;

  void set(MapStyle style) => state = style;
}

final mapStyleProvider = NotifierProvider<MapStyleNotifier, MapStyle>(MapStyleNotifier.new);

/// Where the numbers come from. Tests and the benchmark override it with
/// SampleMapStatsRepository.
final mapStatsRepositoryProvider = Provider<MapStatsRepository>(
  (ref) => FirestoreMapStatsRepository(),
);

/// Public stats of every country with teachers, live.
final mapStatsProvider = StreamProvider.autoDispose<MapStats>(
  (ref) => ref.watch(mapStatsRepositoryProvider).watchStats(),
);

/// What the user has selected on the map. [request] goes up on every selection,
/// even of the same country again, so the map knows to fly there again.
class MapSelection {
  const MapSelection({this.country, this.cityId, this.request = 0});

  final String? country;
  final String? cityId;
  final int request;
}

class MapSelectionNotifier extends Notifier<MapSelection> {
  @override
  MapSelection build() => const MapSelection();

  void selectCountry(String code) =>
      state = MapSelection(country: code, request: state.request + 1);

  /// A city of the selected country (the sheet), or of [country] (a pin on the map,
  /// which selects that country too).
  void selectCity(String cityId, {String? country}) {
    final code = country ?? state.country;
    if (code == null) return;
    state = MapSelection(country: code, cityId: cityId, request: state.request + 1);
  }

  void clear() {
    if (state.country == null) return;
    state = MapSelection(request: state.request + 1);
  }
}

/// Reset when the map screen closes.
final mapSelectionProvider =
    NotifierProvider.autoDispose<MapSelectionNotifier, MapSelection>(MapSelectionNotifier.new);

/// The Explore tour: the map flies through the countries with teachers, one by one.
class MapTour {
  const MapTour(this.stops, this.index);

  /// Country codes, west to east.
  final List<String> stops;
  final int index;

  String get code => stops[index];
  bool get isLast => index == stops.length - 1;
}

class MapTourNotifier extends Notifier<MapTour?> {
  @override
  MapTour? build() => null;

  void start(List<String> stops) {
    if (stops.isEmpty) return;
    _go(MapTour(stops, 0));
  }

  void next() {
    final t = state;
    if (t != null) _go(MapTour(t.stops, (t.index + 1) % t.stops.length));
  }

  void previous() {
    final t = state;
    if (t != null) _go(MapTour(t.stops, (t.index - 1 + t.stops.length) % t.stops.length));
  }

  /// Ends the tour; the country it was on stays selected (its sheet opens) unless
  /// [clear].
  void stop({bool clear = false}) {
    if (state == null) return;
    state = null;
    if (clear) ref.read(mapSelectionProvider.notifier).clear();
  }

  void _go(MapTour t) {
    state = t;
    ref.read(mapSelectionProvider.notifier).selectCountry(t.code);
  }
}

/// Reset when the map screen closes.
final mapTourProvider =
    NotifierProvider.autoDispose<MapTourNotifier, MapTour?>(MapTourNotifier.new);
