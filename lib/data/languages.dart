/// The app's languages, with a flag: (English name, flag). The first-run language
/// screen and the sign-up form both offer this list.
const appLanguages = <(String, String)>[
  ('English', '🇬🇧'),
  ('Romanian', '🇷🇴'),
  ('Polish', '🇵🇱'),
  ('German', '🇩🇪'),
  ('Hungarian', '🇭🇺'),
  ('Czech', '🇨🇿'),
  ('Slovak', '🇸🇰'),
  ('Bulgarian', '🇧🇬'),
  ('Ukrainian', '🇺🇦'),
  ('Russian', '🇷🇺'),
  ('Spanish', '🇪🇸'),
  ('Portuguese', '🇵🇹'),
  ('Albanian', '🇦🇱'),
  ('Armenian', '🇦🇲'),
  ('Greek', '🇬🇷'),
  ('Dutch', '🇳🇱'),
  ('Macedonian', '🇲🇰'),
];

/// Where the language chosen on the first-run screen is kept (SharedPreferences).
const selectedLanguageKey = 'selected_language';
