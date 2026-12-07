# World map

An illustrated, interactive map of where the ISP teacher movement is active, drawn by
the app itself (no Google Maps, no network map provider: its shapes are bundled). Route
`/world-map`, entry card on the home screen under Documents. Merged into `main`; the final
look ("Paper and navy – warm grey") and the Explore tour are on `feature/map-style`.

**Status: design approved, built and tested on the emulators; not deployed.** How to
deploy: [`docs/deploy-world-map.md`](deploy-world-map.md). What is still open before real
users get it: [Before release](#before-release).

Contents: [Map design spec (final)](#map-design-spec-final) ·
[How it is built](#how-it-is-built) · [Data model](#data-model) · [Countries](#countries) ·
[Privacy rules](#privacy-rules-enforced-only-on-the-server) ·
[How "online now" works](#how-online-now-works) ·
[Regenerating the map assets](#regenerating-the-map-assets) ·
[Reviewing it in emulator mode](#reviewing-it-in-emulator-mode) · [Tests](#tests) ·
[Before release](#before-release) · [Performance check on the iPhone](#performance-check-on-the-iphone)

## Map design spec (final)

Approved by the project owner. Every colour, stroke and font of the map screen is in one
file, `lib/widgets/world_map_palette.dart` (`WorldMapPalette.paperNavy`). This screen uses
**no ISP brand colours** (no Gold, Orange or Teal on the map, sheet, legend or summary; a
test checks it). One flat look: no styles, no raster tiles, no region borders.

### Colours and look ("Paper and navy – warm grey")

- **Sea**: a soft radial gradient, `#BBD3EC` in the middle to `#8FB3DA` at the edges,
  fixed to the screen (it is the screen's background; the map moves over it). Lakes and
  rivers `#ADC9E6` (between the two; rivers at 80%, 0.7 pt, from 0.4 px per map unit).
- **Land without teachers**: one colour for every country and disputed area, `#DEDAD2`;
  no neighbour shades.
- **Country borders**: `#A69E90` (1.9:1 on the land, so neighbours stay apart), 0.6 pt at any zoom.
- **Land lifted off the sea**: a soft shadow under all land, 1 pt down, blur 1.6 pt,
  `#2E4A68` at 30%.
- **Every** country **with** teachers: `#22446F`, whatever the number (the number is on its
  bubble), a thin white border (70%, 0.8 pt) and a soft glow of the same colour around it
  (blur 3 pt, 40%). 7.1:1 against the land.
- **Selected country**: a white 2 pt outline over a dark halo (`#0F1932` 45%, 5 pt); all
  other land fades to 60% (the sea colour laid over it at 40%; the sea doesn't change).
- **Pressed** (finger on a country): `#22446F` at 15% over it.
- The shadow and the glow are blurs, too costly to draw every frame: `MapEffects`
  (`lib/widgets/map_effects.dart`) draws each once into an image covering the screen and
  a quarter of a screen around it, at the current zoom step and the screen's pixel
  density (at most 4096 px a side), and the land painter draws those images. They are
  drawn again only when the zoom crosses a step (the land is repainted then anyway), the
  countries with teachers change, or the map is panned near the edge of what they cover;
  never per frame while panning.
- Online now: a pulsing ring `#22C55E`; as text on white, green is `#15803D` (5.0:1).
- Chrome (search field, summary chip, legend, sheet): white, text `#1B2433`, numbers
  `#22446F`.
- Fonts (bundled, SIL Open Font License, no package; both licences on the app's licences
  page via `main.dart`): Inter (`assets/fonts/inter/`) for everything except country
  names, which are Montserrat (`assets/fonts/montserrat/`).
- Legend: Ocean, No ISP teachers, ISP teachers, Online now, push pin "City with ISP
  teachers", and ⓘ ("Illustrative map — borders are not authoritative").

**Alive, never distracting** (all off with "reduce motion", except the haptics):
- opening: the map settles from 0.82× into the world view (0.8 s, ease-out); then the
  bubbles drop in;
- flights: scale eased on a log scale; between far places the zoom dips half-way so both
  ends stay in view (up to +0.5 s);
- city pins pop in with a small bounce when they appear, with a light selection tick;
- light haptics on selecting a country, a bubble or a pin, and on the Explore buttons;
- **Explore** (bottom right, when nothing is selected): flies through the countries with
  teachers, west to east; a card shows the country, its teachers as published (the same
  rules as the sheet: "Fewer than 3", no online number for restricted countries),
  previous / next; it moves on every 5 s until the last country. Touching the map ends
  it (the country stays selected and its sheet opens); × ends it and flies back.

### A. Borders

Country borders only (see the colours above); no region (state, province, county) borders.
A tap anywhere in a country selects it.

### B. Country names

1. **Anchor**: one fixed point per country, its visual centre: the point inside its largest
   polygon farthest from the edges (pole of inaccessibility, in our projected map
   coordinates; `scripts/map/polylabel.mjs`, no package). Russia in Siberia, the USA in the
   lower 48. The name stays glued to that point while panning and zooming; it is never
   moved to fit the screen.
2. **Which names show**:
   - at the view the map opens with (the whole world, see E), and at any zoom-out from
     it, only these, when on screen (`MapOverlay.openingNames`): Russia,
     Canada, USA, Greenland, Brazil, Australia, China, India, Kazakhstan, Algeria, Sudan,
     South Africa, Saudi Arabia, Iran, Argentina, Mexico, Indonesia. Never DR Congo or Mali
     there;
   - after zooming in from the world view, any country whose main landmass is at least
     ~18% of the screen width;
   - the selected country always.
3. **No flicker**: which names show, and their size, is decided only when the zoom crosses a
   step (every quarter octave from the world zoom, and where city pins appear) or when the
   map comes to rest; never per frame while panning. Fade in/out ~150 ms. Of two names
   that would overlap, the lower-priority one hides (priority: selected, the opening names,
   then by width on screen). A name that would be cut off at the screen edge hides; it is
   never moved.
4. **Short names**: Natural Earth NAME, a few shorter still: China, USA, Bosnia,
   N. Macedonia, DR Congo, Czechia… (labels only; the sheet and search keep the full name).
5. **Size by width on screen** (of the main landmass), in steps:
   - 18–30% of the screen width: Montserrat SemiBold 12 pt, normal case;
   - 30–45%: Montserrat Bold 14 pt, UPPERCASE, letter-spacing ~1.2;
   - 45–70%: Montserrat Bold 17 pt, UPPERCASE, letter-spacing ~2;
   - ≥ 70% (zoomed into the country): Montserrat Bold 21 pt, UPPERCASE, letter-spacing
     ~3.5, 85% opacity, a watermark under the pins.
6. **Hierarchy**: country names always dominate city names. City pill text is Inter Medium
   11 pt; a country name is always at least 3 pt larger and UPPERCASE from 14 pt: while
   city pins are on screen, the 12 pt step is 14 pt.
7. Montserrat, `#3E4652` with a light halo (`#F7F5F0` 90%) on the land and the sea; white
   with a thin dark halo on `#22446F` (6.8:1 on the land before the halo; 9.9:1 white on
   navy). Sizes and the rules above unchanged.
8. While a country has its own bubble, its name hangs just below it (a fixed offset from
   the same anchor, so it moves exactly with the map).

### C. Bubbles and city pins

1. **Country bubble** (zoomed out): white circle, soft shadow, the number in `#1B2433`,
   green ring if someone is online; drops in (with a small overshoot) once the opening has
   settled, and the ring pulses, both off with the phone's "reduce motion". Bubbles closer than 44 pt merge into a cluster
   showing the sum (a "fewer than 3" country counts as 1 and adds "+": "6+" = at least 6);
   tapping a cluster zooms until it comes apart. A country's bubble goes once its city pins
   show; the selected country has none (the sheet shows its number). Bubbles are drawn
   above pins.
2. **City push pin**: a thumbtack drawn by the app (`lib/widgets/push_pin.dart`), 36 pt at
   any zoom, the needle's tip exactly on the city: its position in
   `assets/map/cities.json` (Natural Earth coordinates in the map's projection), taken to
   the screen by the camera, at every zoom and also while the pin pops in (it grows from
   its tip; `test/map/pin_anchor_test.dart`), a white pill with the name and number
   next to the head. From 3.5× the world view (the selected country's from 1.5×). Touch
   area 44×44 around the whole pin; a tap selects the country and highlights the city in
   the sheet. Pins pop in with a small bounce when they appear. A pill that would cover a country name flips to the other side of its pin,
   or hides (the pin stays).
3. A pin for **every city with at least 1 teacher** the server published
   (`minCityCount` 1, see [Privacy rules](#privacy-rules-enforced-only-on-the-server)).
   Teachers who chose "Other / prefer not to say" have no pin; they count in the total and
   in "Other cities". Sensitive countries never get pins or city lists.

### D. Disputed areas

No grey. Disputed areas (Crimea, Donetsk/Luhansk, Transnistria, Western Sahara, Kashmir,
Northern Cyprus, Abkhazia, South Ossetia, Somaliland…) are ordinary land:
- in the same land colour as every country without teachers, never in a country's
  `#22446F`;
- with their own thin border; no name; not tappable (a tap does nothing, not even closing
  a selection); never part of any country's selection, outline or numbers;
- cities inside them are left out of the city lists (an exception keeps Nicosia in Cyprus).

### E. Screen and sheet

- **Opening view**: always the whole world, the full map fitted to and centred on the
  screen (`MapCamera.world`), whatever the numbers (also with teachers in only one country,
  or none). The giant-country names (B.2) and the bubbles (C.1) show there; pins come with
  zooming in (C.2). It settles in from slightly zoomed out (see "Alive" above). Until the user moves the map or selects
  something, it is fitted again when the screen size changes; closing a selection flies
  back to where the user was.
- **Search field** at the top of the map: a small rounded white field with a soft shadow,
  "Search a country". Typing lists up to 6 matching countries out of all countries on
  the map (case and common accents ignored): countries with teachers first, with their
  count as published ("42 teachers", "Fewer than 3"), then the others; names starting
  with the text before names containing it. Picking one (or the keyboard's search key:
  the first match) flies to it and selects it, empties the field and closes the
  keyboard; touching the map also closes it.
- Summary chip under the search field: "ISP teachers in N countries · M online now" (restricted
  countries count as countries but add nothing to "online").
- Notes when the numbers are not live: "You're offline…" (no connection at all), "Map
  numbers aren't available right now" (connection, but refused or down); never claims
  "no teachers" when the numbers simply couldn't be loaded.
- Explore button and tour card: see "Alive" above.
- Country sheet: name, two big numbers (teachers, online now), city rows (52 pt, tap = fly
  to the city) and "Other cities"; for a sensitive country only the total ("Fewer than 3"
  below 3) and "To protect teachers, only the total is shown for this country."

## How it is built

| Part | Where |
|---|---|
| Screen, sheet, search | `lib/screens/world_map_screen.dart`, `lib/widgets/country_stats_sheet.dart`, `country_search_field.dart` |
| Map (pan, zoom, taps, flights) | `lib/widgets/world_map_view.dart`, camera maths `lib/services/map_camera.dart` |
| Land, borders | `lib/widgets/world_map_painter.dart` |
| Land shadow and glow (cached images) | `lib/widgets/map_effects.dart` |
| Bubbles, pins, names (and their placement) | `lib/widgets/world_map_overlay.dart`, `push_pin.dart`, `lib/services/map_labels.dart` |
| Theme | `lib/widgets/world_map_palette.dart` |
| Countries (list, aliases, flags, chat ids; picker) | `lib/services/country_codes.dart`, `lib/data/countries.g.dart` (generated), `lib/widgets/country_picker.dart` |
| Assets → shapes (background isolate) | `lib/services/map_asset_loader.dart`, model `lib/models/map_geometry.dart` |
| Live numbers | `lib/services/firestore_map_stats_repository.dart`, `lib/providers/world_map_providers.dart` |
| Presence (sign-in → RTDB) | `lib/services/realtime_presence_service.dart`, started in `MainShell` |
| Server | `functions/map/` (`logic.js` pure rules, `store.js` Firestore), exported in `functions/index.js` |

The land layer is repainted only at zoom steps (~19%), never while panning; the blurred
shadow and glow come from `MapEffects` as ready images.

## Data model

| Where | Who can read | Content |
|---|---|---|
| `users/{uid}` | (existing rules) | adds `countryCode` (ISO alpha-2) and `cityId` (Natural Earth id from `assets/map/cities.json`, or `null` = "Other / prefer not to say"); `country` (English name) unchanged |
| RTDB `/status/{uid}` | only that user | `connections: {pushId: true}` (one per device), `lastChanged` (server time) |
| `presence/{uid}` | server only | `online`, `lastChanged`, `countryCode` (counted when the user came online) |
| `mapStatsPrivate/{code}` | server only | `teachers`, `online`, `cities: {cityId: n}` (raw), `publicSig` |
| `mapStats/{code}` | signed-in users | what the privacy rules allow (below), `updatedAt` |
| `mapRefresh/{uid}` | server only | instant pins: `at` (last call, ms), `countryCode`, `cityId` (where the user was last counted) |
| `config/mapPrivacy` | server only | `sensitiveCountries: []`, `minCityCount: 1` (these are also the defaults if it is missing) |

Rules: `firestore.rules` (the `config/*` wildcard excludes `mapPrivacy`; Firestore has no
"deny" that beats an "allow"), `database.rules.json` (only `/status/{uid}`, by its owner).
Registration and profile edit write `country`, `countryCode` and `cityId`
(`lib/widgets/country_picker.dart`, `city_picker.dart`; changing the country resets the
city). Existing users get `countryCode` from the backfill
(`scripts/backfill-country-codes.js`, part of the deploy plan; not run yet).

## Countries

One country list for the whole app (`lib/services/country_codes.dart`), generated from the
map's own data (`lib/data/countries.g.dart`, by the map build, `scripts/map/country_list.mjs`):

- **235 countries**: every country on the map, ISO alpha-2 codes (Kosovo `XK`, Taiwan
  `TW`), short English names: Natural Earth's short name ("Czechia", "Côte d'Ivoire",
  "Timor-Leste"), its full name where the short one is abbreviated ("Dominican Republic",
  "North Macedonia", "Solomon Islands"), and by hand "DR Congo", "United States", "Bosnia and
  Herzegovina", "Vatican City", "Eswatini", "São Tomé and Príncipe". No disputed area is a
  country; Western Sahara (`EH`), drawn only as a disputed area, is not offered. Flags are
  the emoji of the code.
- **Picker** (registration and profile edit, `lib/widgets/country_picker.dart`): a field
  that opens a sheet with a search field at the top (case and accents ignored; any alias
  matches, so "czech republic" finds Czechia), then **ISP countries** (the 25 countries of
  the translation languages: Albania, Armenia, Austria, Belgium, Bulgaria, Cambodia,
  Czechia, France, Germany, Greece, Hungary, Kyrgyzstan, Mongolia, Nepal, Netherlands,
  North Macedonia, Poland, Portugal, Romania, Russia, Spain, Sri Lanka, Taiwan, Ukraine,
  Vietnam), then **All countries** (all 235, ISP ones included), each sorted by name, flag
  and name. The city picker then shows that country's cities. Saving writes `country`
  (the list name) and `countryCode`.
- **Aliases**: 512 names → code: the list names, Natural Earth's names (short, full,
  formal), common other spellings (`EXTRA_ALIASES`: "Czech Republic", "USA", "Macedonia",
  "Viet Nam"…), with and without accents. The app (`countryCodeForName`), the server's
  name → code fallback for users without `countryCode` (`functions/map/places.json`
  `names`, `logic.placeOf`) and `scripts/backfill-country-codes.js` all use this one table.
- **Old names keep working.** Users of the first registration list (the 17 countries of the
  Poland event) have names like "Czech Republic" stored:
  - everywhere it is shown (profile, leaderboard, country page, chats, messages) it shows
    as today's name, Czechia (`AppUser.country`; the stored string is
    `AppUser.storedCountry`);
  - profile edit pre-selects their country from `countryCode`, else from the stored name
    through the aliases, and keeps the city; saving without choosing another country keeps
    the stored name as it is (and fills in a missing `countryCode`); an unknown stored name
    is shown as stored and kept;
  - the leaderboard groups by today's name, so "Czech Republic" and "Czechia" are one row;
  - country chat rooms keep their ids: a country of the first list uses the room named
    after its old name (`country_czech_republic` for Czechia too); other countries
    `country_<list name>` (`countryChatId`). No duplicate rooms after a rename.

## Privacy rules, enforced only on the server

`functions/map/logic.js` (`derivePublic`), unit-tested in `functions/test/`. The app never
filters anything; it only shows `mapStats`.

- **Cities**: a city is listed only with at least `minCityCount` teachers. It is **1**, a
  server setting in `config/mapPrivacy` (default 1 if the document is missing): every city
  with a teacher is published. ISP can raise it later without an app update; cities below
  it then fold into "Other cities". "Other cities" otherwise counts only teachers with no
  city.
- **Sensitive countries** (`config/mapPrivacy.sensitiveCountries`): the public document has
  only `teachers`, or `teachersLabel: "fewer_than_3"` below 3. No `online`, no `cities`,
  no `otherCities`, whatever `minCityCount` is. The public document never says that a
  country is sensitive (the list itself may be sensitive), and `config/mapPrivacy` is not
  readable by the app.
- `countryCode` / `cityId` are written by users on their own document, so the server checks
  them against `functions/map/places.json` (generated with the map assets): unknown city =
  no city; missing or unknown code = the English `country` name is used.
- The privacy list is never cached: it is read in the same transaction as each write, so a
  country just marked sensitive cannot be republished in full by an instance with the old
  list. Writing `config/mapPrivacy` republishes every country (`onMapPrivacyWritten`).

## How "online now" works

1. On sign-in the app (`RealtimePresenceService`) registers an `onDisconnect` for this
   device, then adds its connection under `/status/{uid}/connections`. One node per
   device, so a second phone going offline doesn't mark the user offline. Sign-out drops
   it. A killed app drops off when the RTDB server notices (usually within a minute or two).
2. `onPresenceChanged` (RTDB trigger): online = at least one connection. In a transaction
   with `presence/{uid}`, stale events are ignored (they can arrive out of order); a change
   moves the country's `online` counter by one and rewrites its public document if what is
   shown changed.
3. `refreshMapCountry` (callable, "instant pins"): after registration, or a profile save
   that changed the country or city, the app calls it (`MapRefreshService`, not awaited,
   errors ignored). It recounts only the user's country, and the country they left, from
   the users in those countries, with the same rules and privacy as the hourly recount, so
   the pin shows within seconds. The server works out both countries itself
   (`mapRefresh/{uid}` remembers where it last counted the user; the app's
   `previousCountryCode` is used only on a user's first call). At most once a minute per
   user (`resource-exhausted`); nothing moved since the last call = no recount.
   Logic: `functions/map/refresh.js`, `store.recountCountry`.
4. `recountMapTeachers` (every hour, the safety net for the above): teachers and cities per
   country from `users`; writes only countries whose numbers changed. There is no trigger
   on `users/{uid}` (the old 60-second polling writes it constantly).
5. `reconcileMapStats` (03:15 UTC): everything recomputed from `users` and `presence`
   (fixes drift); removes public documents of countries with nobody.
6. `onMapPrivacyWritten`: a change of `config/mapPrivacy` republishes every country.

The app streams `mapStats` (`FirestoreMapStatsRepository`); after an error it retries after
30 s, 1 min, then every 2 min. The old Live tab and its 60-second Firestore polling
(`PresenceService`) still run next to this until removed ([Before release](#before-release)).

## Regenerating the map assets

`assets/map/world.json`, `detail.json`, `cities.json`, `water.json` and `functions/map/places.json` are generated offline by `scripts/map/build_map_data.js`
from Natural Earth (public domain). Never edit them by hand.

```bash
cd scripts/map
npm install                       # mapshaper, d3-geo, d3-geo-projection (dev tools only)
mkdir -p source && cd source
for f in 50m/cultural/ne_50m_admin_0_countries \
         50m/cultural/ne_50m_admin_0_breakaway_disputed_areas \
         10m/cultural/ne_10m_populated_places \
         50m/physical/ne_50m_lakes 50m/physical/ne_50m_rivers_lake_centerlines; do
  curl -sSLO "https://naciscdn.org/naturalearth/$f.zip"
  unzip -o -q "$(basename $f).zip" -d "$(basename $f)"
done
cd .. && node build_map_data.js   # ~1 min; prints sizes, label tiers, disputed areas,
                                  # removed cities, name mismatches
cd ../.. && flutter test test/map # checks the assets still match the app
```

What the build does: countries and disputed areas at 1:50m (two simplification levels,
one shared topology, so borders line up); label point = pole of inaccessibility of the
largest polygon (`polylabel.mjs`); short names (`SHORT_NAMES`); the country list and its
aliases (`country_list.mjs` → `lib/data/countries.g.dart` and `places.json` `names`); lakes
and main rivers (`water.mjs`); cities ≥ 100,000 people or capitals, 15–80 per country,
none inside disputed areas. `places.json` changes with the cities and the aliases, so a
rebuild that changes them needs the functions redeployed with the new app build. `scripts/map/source/`
and `node_modules/` are gitignored.

## Reviewing it in emulator mode

`lib/services/emulators.dart`, **debug builds only** (`kDebugMode` is a compile-time
constant: a release build contains none of it). Project `demo-ispapp`, which exists only in
the local emulators, so nothing can reach the real project. iOS Simulators only. Needs
Java 21 (`brew install openjdk@21`).

```bash
scripts/map-emulators.sh          # terminal 1, leave running; stops an earlier run left
                                  # over, or names what else holds a port
scripts/seed-map-emulators.sh     # terminal 2, once per emulator start (resets the data)
open -a Simulator
xcrun simctl boot "iPhone 17 Pro"
flutter run -d "iPhone 17 Pro" --dart-define=USE_EMULATORS=true --dart-define=EMULATOR_USER=ben
# a second account on a second Simulator, to see "online now" move:
xcrun simctl boot "iPhone 17"
flutter run -d "iPhone 17" --dart-define=USE_EMULATORS=true --dart-define=EMULATOR_USER=ana
```

Then Home → World map. Stop with Ctrl+C in each terminal. After switching between emulator
and real mode use `flutter run` again, not hot restart. The demo Firebase app is set up
natively (`AppDelegate.swift`, Debug only) so its sign-in is stored apart from the real one;
don't replace the default Firebase app from Dart (iOS would overwrite the real sign-in).

The seed (`scripts/map-seed-data.js`, run by `seed-map-emulators.js`, which refuses to run
unless every emulator address is on this computer): 27 test teachers. Romania 12 (Bucharest,
Cluj-Napoca, Iași 3 each, Timișoara 2, one "Other / prefer not to say"), Bulgaria (Sofia 3),
Poland (Warsaw 3), Hungary (Budapest 2), Moldova (Chișinău 2), Albania (Tirana 1), Serbia
(Belgrade 1), North Macedonia (Skopje 1), and Mongolia 2 as the **test-only** sensitive
country (its teachers chose Ulaanbaatar; the server must still show only "fewer than 3").
Always online: one each in Bulgaria, Hungary, Romania and Mongolia. Scheduled functions
don't run in the emulators; the seed calls the same code once.

Design screenshots: `benchmark/world_map_screenshots.dart` (instructions at its top) shows
the world, Europe, a zoomed-in view, Romania and Mongolia in turn and prints
`MAPSHOT <name>` for each; `xcrun simctl io booted screenshot x.png` catches it.

## Tests

```bash
flutter analyze
flutter test                      # app: map data, labels, pins, colours, screen, live stats
cd functions && npm test          # server logic, privacy rules, seed through the rules
scripts/test-map-emulators.sh     # end to end in the Emulator Suite (functions + rules)
```

The emulator suite uses `demo-ispapp` (it cannot touch the real project) and covers: every
city published by default and a raised threshold folding cities, sensitive countries through
the real `config/mapPrivacy` trigger, a country marked sensitive while someone comes online,
one user on two devices, out-of-order events, the nightly reconcile fixing a broken counter,
and both sets of security rules. At the last run all passed: analyze clean, 126 app tests,
47 function tests; the 8 emulator tests passed when last run (before the country list).

## Before release

Each must be done before real users get the map:

- [ ] **Deploy** (functions, Firestore rules, RTDB rules, `config/mapPrivacy`, backfill):
      [`docs/deploy-world-map.md`](deploy-world-map.md). The functions must be deployed
      with this `places.json` (its aliases) before the backfill runs.
- [ ] **Speed on a real iPhone.** Never measured on a device (nor the final look on the
      Simulator). Steps and targets below.
- [ ] **Presence on Android.** Untested (everything ran on iOS Simulators). On an Android
      phone: sign in, leave the app open and untouched for 5 minutes while a second device
      watches the map; "online now" must not drop. Close the app: it must drop. Needs the
      deployed functions (the emulator switch is iOS only).
- [ ] **The old Live tab.** Its whole-`users` listener and 60-second polling are now the
      largest Firestore cost by far (see the estimate in the deploy plan); decide when to
      remove it.
- [ ] **Sensitive-country list** for `config/mapPrivacy.sensitiveCountries` (ISP). Until
      written, no country is sensitive.

Open questions for ISP / the project owner:

1. The sensitive-country list (above).
2. Disputed areas are drawn as land of their own; Taiwan and Kosovo stay normal countries
   (`ALWAYS_COUNTRY` in the build script). Confirm.
3. When to remove the old Live tab (above).
4. Count only approved users once approval exists (`countsAsTeacher` in
   `functions/map/logic.js`, and who may read `mapStats` in `firestore.rules`).
5. Localised country and city names (English today; `lib/services/country_names.dart`).

## Performance check on the iPhone

The benchmark is a separate entry point, `benchmark/world_map_benchmark.dart` (not part of
the app): it opens the real map screen with sample data, moves it with synthetic finger
events and prints the results. It must run in **profile mode** on a real phone (the
Simulator can't).

### 1. Connect the iPhone (once)

1. Connect the iPhone with a USB cable and unlock it; on "Trust This Computer?" tap
   **Trust**.
2. **Settings → Privacy & Security → Developer Mode → On** (the phone restarts; confirm
   **Turn On**). The switch appears only after the phone has been connected to Xcode once.
3. Open Xcode with the phone connected: **Window → Devices and Simulators**; wait until it
   is listed without a warning.
4. `ios/Runner.xcworkspace` → **Runner → Signing & Capabilities**: a **Team** is selected.
5. `flutter devices` lists the iPhone as a physical device (if not: replug, unlock, retry).

### 2. Run it

Keep the phone unlocked and untouched (about 30 s after the app opens):

```bash
flutter run --profile -d <the id from flutter devices> -t benchmark/world_map_benchmark.dart
```

When `MAPBENCH done` appears, press `q`, and send every line starting with `MAPBENCH`.

### 3. Targets

One frame has 16.7 ms at 60 Hz (8.3 ms at 120 Hz).

| Line | Measures | Target |
|---|---|---|
| `open cold` / `open warm` | first / later open until the map is visible | under 1 s |
| `world: pan`, `pinch zoom in/out` | the whole world | `over 16.7 ms` near 0% |
| `fly to Romania` | the 400 ms flight and the sheet | one slow first frame at most |
| `Europe: pan`, `pinch zoom in/out` | detailed outlines | `over 16.7 ms` near 0% |
| `Explore: 3 long flights` | three long tour flights | `over 16.7 ms` near 0% |
| `fly back (close)` | the flight back | near 0% |

UI = building the frame in Dart; raster = drawing it on the GPU thread. If a target is
missed, try in this order (no new packages): fill all land without teachers as one path;
record the world level once as a `Picture`; raise `MapCamera.detailScale`; lower
`MapEffects.maxPixels`; build the detailed outlines only when first needed.
Re-measure after each.
