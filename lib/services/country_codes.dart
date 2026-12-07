import '../data/countries.g.dart';
import 'city_catalog.dart' show foldForSearch;

/// The app's one country list, and everything that turns a stored country name into
/// its code, name, flag or chat room (docs/world-map.md, "Countries").
///
/// Users keep `country` (an English name: shown, and used by the leaderboard, chats and
/// /country/:name) and `countryCode` (ISO alpha-2: the map and its server counters).
/// Names stored by older versions ("Czech Republic") are aliases: they still resolve to
/// their code and are shown under today's name ("Czechia").
///
/// The list and the aliases are generated from the map's data
/// (lib/data/countries.g.dart, by scripts/map/build_map_data.js); the server's name →
/// code fallback (functions/map/places.json) and scripts/backfill-country-codes.js use
/// the same aliases.
class Country {
  const Country(this.code, this.name);

  /// ISO alpha-2 (Kosovo is XK).
  final String code;

  /// Short English name, as stored in `country` and shown everywhere.
  final String name;

  String get flag => flagForCode(code);

  @override
  String toString() => '$code $name';
}

/// Every country, sorted by name (235: the map's countries; Western Sahara is drawn as a
/// disputed area and not offered).
final List<Country> allCountries = List.unmodifiable([
  for (final (code, name) in generatedCountryList) Country(code, name),
]);

final Map<String, Country> _byCode = {for (final c in allCountries) c.code: c};

/// The ISP countries (the 23 translation languages), offered first in the pickers.
const ispCountryCodes = [
  'AL', 'AM', 'AT', 'BE', 'BG', 'KH', 'CZ', 'FR', 'DE', 'GR', 'HU', 'KG', 'MN', //
  'NP', 'NL', 'MK', 'PL', 'PT', 'RO', 'RU', 'ES', 'LK', 'TW', 'UA', 'VN',
];

/// The ISP countries as [Country]s, sorted by name.
final List<Country> ispCountries = List.unmodifiable(
  allCountries.where((c) => ispCountryCodes.contains(c.code)),
);

/// The 17 names of the first registration list (Poland event). Users who registered
/// then have these stored; their country chat rooms are named after them.
const firstRegistrationNames = {
  'AL': 'Albania', 'AM': 'Armenia', 'AT': 'Austria', 'BE': 'Belgium', 'BG': 'Bulgaria',
  'CZ': 'Czech Republic', 'GR': 'Greece', 'HU': 'Hungary', 'MD': 'Moldova',
  'NL': 'Netherlands', 'MK': 'North Macedonia', 'PL': 'Poland', 'PT': 'Portugal',
  'RO': 'Romania', 'ES': 'Spain', 'UA': 'Ukraine', 'RU': 'Russia',
};

Country? countryByCode(String? code) => code == null ? null : _byCode[code.toUpperCase()];

/// ISO code for an English country [name] (any alias, case and accents ignored), or null
/// if unknown. Also knows Western Sahara (EH), which is a map country but not listed.
String? countryCodeForName(String? name) {
  if (name == null) return null;
  final n = name.trim().toLowerCase();
  if (n.isEmpty) return null;
  return generatedCountryAliases[n] ?? generatedCountryAliases[foldForSearch(n)];
}

/// The listed country for a stored [name] (any alias), or null.
Country? countryForName(String? name) => countryByCode(countryCodeForName(name));

/// The name to show for a stored country: today's list name ("Czech Republic" →
/// "Czechia"); an unknown name is shown as stored.
String displayCountryName(String stored) => countryForName(stored)?.name ?? stored;

/// The flag emoji of an ISO code (two regional indicator letters), or 🌍.
String flagForCode(String? code) {
  if (code == null || !RegExp(r'^[A-Za-z]{2}$').hasMatch(code)) return '🌍';
  final c = code.toUpperCase();
  return String.fromCharCodes([0x1F1E6 + c.codeUnitAt(0) - 65, 0x1F1E6 + c.codeUnitAt(1) - 65]);
}

/// The flag for a stored country name (any alias), or 🌍.
String countryFlag(String name) => flagForCode(countryCodeForName(name));

/// The id of a country's group chat. Stable across renames: a country of the first
/// registration list keeps the room named after its old name ("Czech Republic" and
/// "Czechia" are both `country_czech_republic`); others are named after the list name;
/// an unknown name as before.
String countryChatId(String name) {
  final code = countryCodeForName(name);
  final roomName = firstRegistrationNames[code] ?? countryByCode(code)?.name ?? name;
  return 'country_${roomName.toLowerCase().replaceAll(' ', '_')}';
}

/// What the profile edit sheet pre-selects for the user's stored country and code: the
/// stored code if it is a listed country, else the stored name resolved through the
/// aliases; null when neither is known (nothing is pre-selected then, never another
/// country).
Country? storedCountry({required String storedName, required String? storedCode}) =>
    countryByCode(storedCode) ?? countryForName(storedName);

/// The country picker's sections for [query] (case and accents ignored, any alias of a
/// country matches too, e.g. "czech republic"): the ISP countries, then all countries
/// (the ISP ones included, so the list is complete), each sorted by name.
({List<Country> isp, List<Country> all}) countrySections(String query) {
  final q = foldForSearch(query.trim());
  if (q.isEmpty) return (isp: ispCountries, all: allCountries);
  final byAlias = <String>{
    for (final e in generatedCountryAliases.entries)
      if (e.key.contains(q)) e.value,
  };
  bool matches(Country c) => foldForSearch(c.name).contains(q) || byAlias.contains(c.code);
  return (
    isp: ispCountries.where(matches).toList(),
    all: allCountries.where(matches).toList(),
  );
}

/// What the profile edit sheet saves as `country` and `countryCode`.
/// - The user kept their country ([chosen] is the stored one, or null): the stored name
///   is kept exactly as it is (no silent rename of "Czech Republic"), and the stored
///   code, or the code of the stored name if there was none.
/// - The user chose another country: its list name and code.
({String country, String? countryCode}) profileCountryToSave({
  required Country? chosen,
  required String storedName,
  required String? storedCode,
}) {
  final stored = storedCountry(storedName: storedName, storedCode: storedCode);
  if (chosen == null || chosen.code == stored?.code) {
    return (country: storedName, countryCode: storedCode ?? stored?.code);
  }
  return (country: chosen.name, countryCode: chosen.code);
}
