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

/// ISO code for an English country [name], or null if unknown.
String? countryCodeForName(String? name) => name == null ? null : registrationCountryCodes[name];
