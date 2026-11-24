import 'dart:ui';

/// The single place the app gets a country's display name from.
///
/// Built from the map asset, which carries the English name plus Natural Earth's
/// translated names (`names`: de, fr, ro, uk, …). For now [countryName] always
/// answers in English; when the app is localised, only this class changes.
class CountryNames {
  const CountryNames({
    required Map<String, String> english,
    required Map<String, Map<String, String>> translated,
  })  : _english = english,
        _translated = translated;

  final Map<String, String> _english;

  // kept for localisation later (open question 5); not used yet
  // ignore: unused_field
  final Map<String, Map<String, String>> _translated;

  /// Name of the country with ISO alpha-2 [code], for [locale]. English for now.
  String countryName(String code, Locale locale) => _english[code] ?? code;

  Iterable<String> get codes => _english.keys;
}
