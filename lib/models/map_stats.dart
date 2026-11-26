/// All countries with teachers, and whether the numbers are live.
class MapStats {
  const MapStats(
    this.countries, {
    this.status = MapStatsStatus.live,
    this.loaded = true,
  });

  /// ISO code → public stats.
  final Map<String, CountryStats> countries;

  final MapStatsStatus status;

  /// False until the numbers were loaded once: a country missing from [countries]
  /// then means "unknown", not "no teachers".
  final bool loaded;
}

/// World totals for the line above the map, only from what the server published: a
/// restricted country counts as a country, but has no online number to add.
({int countries, int online}) mapSummary(Iterable<CountryStats> stats) => (
      countries: stats.length,
      online: stats.fold(0, (sum, s) => sum + (s.online ?? 0)),
    );

enum MapStatsStatus {
  live,

  /// Not live yet (opening, reconnecting): too early to say anything is wrong.
  connecting,

  /// This phone has no connection.
  offline,

  /// Connected, but the numbers can't be loaded (refused, or the server is down).
  unavailable,
}

/// What the map is allowed to show about one country: the *public* aggregate,
/// already filtered by the server (Phase 5: Cloud Function → mapStats/{code}).
/// The app never filters or hides anything itself; it shows what it receives.
///
/// Restricted ("sensitive") countries are recognisable only by what is missing:
/// no [online], no [cities]. The public data never says a country is sensitive,
/// because that list itself may be sensitive.
class CountryStats {
  const CountryStats({
    required this.code,
    this.teachers,
    this.fewerThan3 = false,
    this.online,
    this.cities,
    this.otherCities = 0,
  }) : assert(teachers != null || fewerThan3);

  /// A mapStats/{code} document. Null when there is nothing in it to show.
  static CountryStats? fromPublic(String code, Map<String, dynamic> data) {
    int? number(Object? v) => v is num ? v.toInt() : null;
    final teachers = number(data['teachers']);
    final fewerThan3 = teachers == null && data['teachersLabel'] == 'fewer_than_3';
    if (!fewerThan3 && (teachers == null || teachers < 1)) return null;
    final cities = data['cities'];
    return CountryStats(
      code: code,
      teachers: teachers,
      fewerThan3: fewerThan3,
      online: number(data['online']),
      cities: cities is Map
          ? {for (final e in cities.entries) '${e.key}': ?number(e.value)}
          : null,
      otherCities: number(data['otherCities']) ?? 0,
    );
  }

  final String code;

  /// Total teachers; null when the server only says "fewer than 3".
  final int? teachers;
  final bool fewerThan3;

  /// Teachers online now; null for restricted countries.
  final int? online;

  /// cityId → teachers, cities at or above the server's minCityCount (1 today: every
  /// city with a teacher); null for restricted countries.
  final Map<String, int>? cities;

  /// Teachers with no city ("Other / prefer not to say"), and any in cities below the
  /// server's minCityCount if ISP raises it: one row.
  final int otherCities;

  bool get isRestricted => cities == null;
}
