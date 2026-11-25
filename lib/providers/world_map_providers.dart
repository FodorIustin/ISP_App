import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/map_geometry.dart';
import '../models/map_regions.dart';
import '../models/map_stats.dart';
import '../services/firestore_map_stats_repository.dart';
import '../services/map_asset_loader.dart';
import '../services/map_region_loader.dart';
import '../services/map_stats_repository.dart';
import '../widgets/world_map_palette.dart';

/// Country shapes, disputed areas and cities: loaded once (in a background
/// isolate) and kept for the whole session, so reopening the map is instant.
final mapGeometryProvider = FutureProvider<MapGeometry>(
  (ref) => loadMapGeometry(rootBundle),
);

/// One country's regions, or null if it has none. Loaded the first time the country is
/// looked at, then kept for the session.
final mapRegionsProvider = FutureProvider.family<MapRegions?, String>((ref, code) async {
  final geometry = await ref.watch(mapGeometryProvider.future);
  if ((geometry.countries[code]?.regionCount ?? 0) == 0) return null;
  return loadMapRegions(rootBundle, code);
});

/// The country that fills the screen without being selected (its regions are shown).
class MapFocusNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? code) => state = code;
}

final mapFocusProvider =
    NotifierProvider.autoDispose<MapFocusNotifier, String?>(MapFocusNotifier.new);

/// Night or day colours; the switch is only in debug builds, to compare them.
class MapPaletteNotifier extends Notifier<WorldMapPalette> {
  @override
  WorldMapPalette build() => WorldMapPalette.night;

  void toggle() => state =
      state == WorldMapPalette.night ? WorldMapPalette.day : WorldMapPalette.night;
}

final mapPaletteProvider =
    NotifierProvider<MapPaletteNotifier, WorldMapPalette>(MapPaletteNotifier.new);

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

  void selectCity(String cityId) {
    if (state.country == null) return;
    state = MapSelection(country: state.country, cityId: cityId, request: state.request + 1);
  }

  void clear() {
    if (state.country == null) return;
    state = MapSelection(request: state.request + 1);
  }
}

/// Reset when the map screen closes.
final mapSelectionProvider =
    NotifierProvider.autoDispose<MapSelectionNotifier, MapSelection>(MapSelectionNotifier.new);
