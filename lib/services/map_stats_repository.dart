import '../models/map_stats.dart';

/// Where the map gets its numbers from. The UI only knows this interface, so
/// swapping sample data for Firestore (Phase 6) is a one-line change in
/// lib/providers/world_map_providers.dart.
abstract interface class MapStatsRepository {
  /// ISO code → public stats, for every country that has at least one teacher.
  /// Emits again whenever anything changes.
  Stream<Map<String, CountryStats>> watchStats();
}

/// Hardcoded numbers for building and testing the map without Firebase.
///
/// The data imitates what the server will publish, i.e. it is *already* filtered:
/// no city below 3 teachers, restricted countries without online/cities. City ids
/// are real ids from assets/map/cities.json (checked by test/map/sample_data_test).
class SampleMapStatsRepository implements MapStatsRepository {
  const SampleMapStatsRepository();

  static final Map<String, CountryStats> sample = {
    for (final s in _sample) s.code: s,
  };

  static const List<CountryStats> _sample = [
    CountryStats(
      code: 'RO',
      teachers: 42,
      online: 4,
      cities: {
        '1159151263': 15, // Bucharest
        '1159147889': 9, // Cluj-Napoca
        '1159149403': 6, // Iași
        '1159135835': 5, // Timișoara
        '1159135859': 3, // Brașov
      },
      // Constanța (2 teachers, below the threshold) + 2 in smaller places
      otherCities: 4,
    ),
    CountryStats(
      code: 'BG',
      teachers: 17,
      online: 1,
      cities: {
        '1159151147': 8, // Sofia
        '1159132279': 5, // Plovdiv
        '1159145075': 3, // Varna
      },
      otherCities: 1,
    ),
    CountryStats(
      code: 'AL',
      teachers: 12,
      online: 0,
      cities: {
        '1159151117': 7, // Tirana
        '1159144547': 3, // Shkodër
      },
      otherCities: 2,
    ),
    CountryStats(
      code: 'UA',
      teachers: 23,
      online: 2,
      cities: {
        '1159151495': 9, // Kyiv
        '1159149323': 6, // Lviv
        '1159149333': 4, // Kharkiv
        '1159149325': 3, // Odessa
      },
      otherCities: 1,
    ),
    CountryStats(
      code: 'PL',
      teachers: 8,
      online: 1,
      cities: {
        '1159151299': 4, // Warsaw
        '1159149709': 3, // Kraków
      },
      otherCities: 1,
    ),
    CountryStats(
      code: 'HU',
      teachers: 5,
      online: 0,
      cities: {
        '1159151257': 4, // Budapest
      },
      otherCities: 1,
    ),
    CountryStats(
      code: 'GR',
      teachers: 4,
      online: 0,
      cities: {
        '1159151545': 3, // Athens
      },
      otherCities: 1,
    ),
    CountryStats(
      code: 'KH',
      teachers: 9,
      online: 1,
      cities: {
        '1159151127': 5, // Phnom Penh
        '1159150325': 4, // Siem Reap
      },
      otherCities: 0,
    ),
    // Very small country: 2 teachers, both in Kathmandu, which is below the
    // threshold, so no city row and no pin, only "Other cities (2)".
    CountryStats(
      code: 'NP',
      teachers: 2,
      online: 0,
      cities: {},
      otherCities: 2,
    ),
    // ⚠ TEST ONLY: Mongolia is NOT a real sensitive country. It shows how a
    // restricted country looks: total only ("Fewer than 3"), no online count, no
    // cities. The real list comes from ISP (config/mapPrivacy, Phase 5).
    CountryStats(
      code: 'MN',
      fewerThan3: true,
    ),
  ];

  @override
  Stream<Map<String, CountryStats>> watchStats() => Stream.value(sample);
}
