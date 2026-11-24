/// ISO 3166 alpha-2 codes for the English country names used by the registration
/// list (lib/screens/register_profile_screen.dart) and the profile edit sheet.
///
/// Users keep `country` (English name: leaderboard, chats and /country/:name use it)
/// and get `countryCode` next to it (the map and its server counters use it).
/// When a country is added to the registration list, add it here too; a test
/// (test/map/country_codes_test.dart) checks every entry against the map.
const Map<String, String> registrationCountryCodes = {
  'Albania': 'AL',
  'Armenia': 'AM',
  'Austria': 'AT',
  'Belgium': 'BE',
  'Bulgaria': 'BG',
  'Czech Republic': 'CZ',
  'Greece': 'GR',
  'Hungary': 'HU',
  'Moldova': 'MD',
  'Netherlands': 'NL',
  'North Macedonia': 'MK',
  'Poland': 'PL',
  'Portugal': 'PT',
  'Romania': 'RO',
  'Spain': 'ES',
  'Ukraine': 'UA',
  'Russia': 'RU',
};

/// The country code to show and save in the profile edit sheet.
///
/// When the user keeps their stored country, the stored code is kept as it is
/// (even for a country outside the registration list, or one set by the
/// backfill); only a newly chosen country gets its code from the table.
String? profileCountryCode({
  required String chosenCountry,
  required String storedCountry,
  required String? storedCode,
}) =>
    chosenCountry == storedCountry
        ? storedCode ?? countryCodeForName(storedCountry)
        : countryCodeForName(chosenCountry);

/// The options for a country dropdown: the registration list, plus the user's
/// stored country first when it is not in the list (so it is shown and kept,
/// never silently replaced by the first entry).
List<String> countryOptionsFor(String storedCountry, List<String> list) =>
    storedCountry.isEmpty || list.contains(storedCountry) ? list : [storedCountry, ...list];

/// ISO code for an English country [name], or null if unknown.
String? countryCodeForName(String? name) => name == null ? null : registrationCountryCodes[name];
