# World map

An illustrated, interactive map of where the ISP teacher movement is active, drawn by
the app itself (no Google Maps, no tiles, no network map provider). Route `/world-map`,
entry card on the home screen under Documents. Branch `feature/world-map`.

| Phase | What | Status |
|---|---|---|
| 1 | Map data (offline build script, assets) | done |
| 2 | Map UI with sample data | done |
| 3 | Performance pass on a physical iPhone | **pending on device** (benchmark ready, see below) |
| 4 | City in registration and profile | done (backfill script not run yet) |
| 5 | Realtime presence + aggregation (Firebase) | built and tested in the emulators; **not deployed** |
| 6 | Wire the map to Firebase | done, tested on the emulators |
| 7 | Wrap-up | done |
| 8 | Redesign: blues, lakes and rivers, regions, country pins, names, touch | done |
| 9 | Palette "Evening Mediterranean", Inter, sheet and legend polish | done |
| 10 | Palette "Clear sky", shades, region borders everywhere, names, push pins | done |
| 11 | Final spec: region line mesh, label tiers and anchors (see "Map design spec (final)") | done |
| 12 | Labels at the visual centre, Montserrat, tiers by map area; a pin for every city | done |
| 13 | Names: giants at the opening view, then by width on screen; sizes; region density; darker land | done |
| 14 | Darker land again; more names at the opening view; disputed areas as land | done (for review) |

## Before release

Not verified yet; each must be done before real users get the map:

- [ ] **Speed on a real iPhone (Phase 3).** Never measured on a device. Steps and
      targets: "Performance check on the iPhone" at the end of this file.
- [ ] **Presence on Android.** The app's presence listener is meant to stop Android
      closing an idle Realtime Database connection after about a minute (which would
      show the user as offline). Untested: everything so far ran on iOS Simulators.
      Check on an Android phone: sign in, leave the app open and untouched for 5
      minutes while a second device watches the map; "online now" must not drop.
      Then close the app: it must drop. The emulator switch is iOS only, so this needs
      the deployed functions (or Android support in `lib/services/emulators.dart`).

## Open questions (for ISP / the project owner)

1. The sensitive-country list (`config/mapPrivacy.sensitiveCountries`). Until it is
   written, no country is treated as sensitive.
2. The rule for disputed areas (now drawn as land of their own), and the exception that keeps Taiwan and Kosovo
   as normal countries (`ALWAYS_COUNTRY` in the build script).
3. When to remove the old Live tab and its 60-second polling.
4. Counting only approved users once approval exists (`countsAsTeacher` in
   `functions/map/logic.js`, and who may read `mapStats` in `firestore.rules`).
5. Localised country and city names (English today; `lib/services/country_names.dart`).

## Map assets (Phase 1)

`assets/map/world.json`, `detail.json`, `cities.json`, `water.json` and `region_lines.json` are generated once, offline, by
`scripts/map/build_map_data.js` from Natural Earth (public domain): Admin 0 countries
and breakaway/disputed areas at 1:50m, populated places at 1:10m. Never edit them by
hand.

To regenerate:

```bash
cd scripts/map
npm install                       # mapshaper, d3-geo, d3-geo-projection (dev tools only)
mkdir -p source && cd source
for f in 50m/cultural/ne_50m_admin_0_countries \
         50m/cultural/ne_50m_admin_0_breakaway_disputed_areas \
         10m/cultural/ne_10m_populated_places \
         10m/cultural/ne_10m_admin_1_states_provinces \
         50m/physical/ne_50m_lakes 50m/physical/ne_50m_rivers_lake_centerlines; do
  curl -sSLO "https://naciscdn.org/naturalearth/$f.zip"
  unzip -o -q "$(basename $f).zip" -d "$(basename $f)"
done
cd .. && node build_map_data.js   # prints sizes, disputed areas, removed cities, mismatches
cd ../.. && flutter test test/map # checks the assets still match the app
```

The build also writes `functions/map/places.json` (the list of valid countries and
cities the server checks against), so a rebuild needs the functions redeployed too, with
the new app build. `scripts/map/source/` and `scripts/map/node_modules/` are gitignored.

### Regions (Phase 8, redone in Phase 11)

Natural Earth 1:10m states/provinces → `assets/map/region_lines.json`: only the borders
*between* regions of the same country (no coastlines, no country borders), one line mesh
at two detail levels like the countries, built by `scripts/map/regions.mjs`. See "Map
design spec (final)", A. No region names and no numbers per region, ever (privacy).
Disputed areas: a region at least half inside one is left out, and the disputed area is
drawn over the lines; the build prints every region left out.

### Look ("Clear sky")

Every colour, stroke and font of the map screen is in `lib/widgets/world_map_palette.dart`
(`WorldMapPalette.clearSky`). On purpose this screen uses **no ISP brand colours** (no Gold,
Orange or Teal on the map, sheet, legend or summary; a test checks it).

- Sea and lakes `#D6E6F5`. Countries without teachers in close shades `#89A6CC`,
  `#92ADD1`, `#809FC8` (about 10% darker than at first, same hue; dark-navy names stay
  readable on them, 4.9–6.2:1 before the halo), so neighbours stand apart; **every**
  country with teachers `#2F5596`, whatever the number (the number is on its bubble), which
  stands out from them at 2.5–3.2:1. No grey: see "Map design spec (final)", D.
- Shades are computed once by the build script (`scripts/map/shades.mjs`, a `shade` per
  country in `world.json`): neighbours = countries sharing a border in the detail outlines.
  Three shades can't do it for the whole world (11 groups of four countries all touching
  each other, e.g. Belgium, Germany, France, Luxembourg, and countries ringed by an odd
  number of neighbours), so a fourth close shade `#7998C4` is used where three can't:
  18 of 236 countries. A test recomputes the neighbours and checks no two share a shade.
- Borders and region borders: see "Map design spec (final)", A. Rivers (zoomed in): the
  sea colour at 80%. Widths stay the same on screen at any zoom.
- Selected country: white 2.2 pt outline over a dark halo (5 pt); every other country fades
  to 60% (the sea laid over it at 40%).
- Online now: a pulsing `#22C55E` ring. As text on white, green is `#15803D` (5.0:1).
- Fonts: Inter (SIL Open Font License), bundled in `assets/fonts/inter/` (Regular, Medium,
  SemiBold), for everything but country names, which are in Montserrat (same licence,
  `assets/fonts/montserrat/`, SemiBold and Bold). No package. Both licences are
  registered in `main.dart`, so they appear on the app's licences page.

Lakes and main rivers (`water.json`, `scripts/map/water.mjs`, Natural Earth 1:50m) are only
drawn, never tapped; rivers from a little above world zoom.

### Bubbles, push pins and names

- **Country bubble** (zoomed out): white circle, soft shadow, the number in `#1B2433`,
  green ring if someone is online. Bubbles closer than 44 points merge into a cluster
  (`clusterPins`); tapping a cluster zooms until it comes apart. A cluster shows the sum;
  a "fewer than 3" country counts as 1 and adds a "+" ("6+" = at least 6). A country's
  bubble goes once its city pins show (and the selected country has none: the sheet
  shows its number).
- **City push pin** (`lib/widgets/push_pin.dart`): a thumbtack drawn by the app, 36 pt
  tall at any zoom, the needle's tip exactly on the city. From 3.5× the world view
  (`MapOverlay.pinsFrom`; the selected country's from 1.5×). Every city the server
  published: see "Map design spec (final)", C. Next to the head, a white
  pill with the name and the number. Touch area 44×44 around the whole pin; a tap selects
  the country and highlights the city in the sheet.
- **Names**: see "Map design spec (final)", B.
- Pins drop in on opening and rings pulse, unless the phone's "reduce motion" is on.
- The summary counts every country with teachers; "online now" adds only what the server
  publishes, so restricted countries add nothing to it.

To take design screenshots on the emulators: `benchmark/world_map_screenshots.dart` (how to
run it is at the top of the file) shows the world, Europe, a zoomed-in view, Romania and
Mongolia in turn and prints `MAPSHOT <name>` for each; `xcrun simctl io booted screenshot
x.png` catches it.

## Map design spec (final)

Agreed with the project owner; replaces every earlier note on borders and names. Everything
else (palette, bubbles, push pins, sheet, summary chip, legend) is as described above.

### A. Borders

1. Country borders: always visible, white ~80% opacity, ~0.8 px at any zoom.
2. Region borders (Admin 1: states, provinces, counties; in Romania all 41 counties +
   Bucharest) for EVERY country at EVERY zoom level, including the opening world view.
   No names.
3. Built in `scripts/map/build_map_data.js` (via `regions.mjs`) as one line mesh of
   INTERIOR region boundaries only (no coastlines, no country borders), at two detail
   levels like the countries (`assets/map/region_lines.json`); the app draws each level as
   one cached path.
4. Visibility: world view white ~30% opacity, ~0.4 px; increasing with zoom to ~55%
   opacity, ~0.6 px when zoomed into a country. Clearly visible on both the light land
   and the ISP blue `#2F5596`.
5. Panning and zooming stay smooth with all region lines drawn.
6. Density: a region's border is drawn only once that region is at least ~50 px across
   on screen (the smaller of the two regions a line separates; "across" = the diagonal of
   its box). Countries with many tiny regions (North Macedonia, Slovenia, Latvia,
   Moldova…) never turn into a dense mesh. Large regions show early: the biggest Russian
   ones already at the world view, most US states from about 10×, Romania's counties when
   Romania is selected (87 of its 102 lines; the small Bucharest/Ilfov ones a little
   later). This narrows 2. ("every zoom level"): small regions wait until they are big
   enough.

### B. Country labels

1. Anchor: each label sits at ONE fixed point per country, its visual centre: the "pole
   of inaccessibility" (the point inside the shape farthest from its edges) of its
   LARGEST polygon, in our projected map coordinates, computed by the build script
   (`scripts/map/polylabel.mjs`, written for this, no package). RUSSIA sits in the middle
   of Siberia, USA in the middle of the lower 48, CANADA and CHINA centred. The label stays
   glued to that point while panning and zooming; its position is never recomputed from
   the visible area, never shifted to fit the screen.
2. Which labels show:
   - at the view the map opens with (it fits the countries with teachers), and at any
     zoom-out from it, only these may show, when on screen (`MapOverlay.openingNames`):
     Russia, Canada, USA, Greenland, Brazil, Australia, China, India, Kazakhstan, Algeria,
     Sudan, South Africa, Saudi Arabia, Iran, Argentina, Mexico, Indonesia. Never DR Congo
     or Mali at the opening view (they appear normally once zoomed in). The overlap rule
     still applies, so some may hide if they'd collide. Nothing else;
   - other countries appear only after zooming in from the opening view, by how big they
     are ON SCREEN: a country's name shows once the on-screen width of its main landmass
     reaches ~18% of the screen width;
   - the selected country always shows its name.
3. No flicker: which labels are visible is decided only when the zoom crosses one of those
   steps or when a gesture ends, never on every frame while panning. Fade in/out ~150 ms.
   If two labels would overlap, the lower-priority one is hidden (decided at those same
   moments). A label that would be cut off at the screen edge is hidden rather than moved.
4. Short names: Natural Earth NAME, not NAME_LONG/FORMAL: China (not "People's Republic of
   China"), USA, Bosnia, N. Macedonia, DR Congo, Czechia, etc.
5. Font: country labels in Montserrat (SIL Open Font License), bundled in
   `assets/fonts/montserrat/` (no package); everything else stays Inter.
6. Hierarchy: country names always dominate city names. A country label's size follows
   the on-screen width of its main landmass, in steps (decided only at zoom steps /
   gesture end, never continuously):
   - 18–30% of the screen width: Montserrat SemiBold 12 pt, normal case;
   - 30–45%: Montserrat Bold 14 pt, UPPERCASE, letter-spacing ~1.2;
   - 45–70%: Montserrat Bold 17 pt, UPPERCASE, letter-spacing ~2;
   - ≥ 70% (zoomed into the country): Montserrat Bold 21 pt, UPPERCASE, letter-spacing
     ~3.5, ~85% opacity, like a watermark under the pins.
   City pill text: Inter Medium 11 pt, sentence case. A country label is always at least
   3 pt larger than city text and always UPPERCASE from 14 pt: while city pins are on
   screen, the 12 pt step becomes 14 pt (12 would be only 1 pt larger).
   Colour `#1B2A44` with a thin white halo on light land; white with a thin dark halo on
   `#2F5596`.
7. The label stays at the country's fixed visual centre. If a city pill would overlap a
   country label, the pill flips to the other side of its pin; if it still overlaps, only
   that pill is hidden (the pin stays).

### C. City pins

1. A push pin for every city with at least 1 teacher, when zoomed in (from 3.5× the world
   view; the selected country's from 1.5×). A teacher who chose no city ("Other / prefer
   not to say") has no pin: they count only in the country's total and "Other cities".
2. The server decides which cities are published: `minCityCount` in `config/mapPrivacy`,
   1 by default (`functions/map/logic.js`). ISP can raise it later without an app update.
3. Sensitive countries NEVER get city pins or city lists, whatever `minCityCount` is.
4. "Other cities" counts only teachers who chose "Other / prefer not to say" (and, if
   ISP raises `minCityCount`, those in smaller cities).

### D. Disputed areas

No grey areas. Disputed areas (Crimea, Donetsk/Luhansk, Transnistria, Western Sahara,
Kashmir, Northern Cyprus, Abkhazia, South Ossetia, Somaliland…) are drawn as ordinary land:
- in a land shade of their own, by the normal shade rule (never the same shade as a
  neighbouring country, so none looks like part of the country next to it; using the
  shade of the country they touch most would have put Crimea in Russia's colour). Where
  disputed pieces crowd together (Kashmir) two may share a shade, never with a country;
- with their own thin border, like a country border;
- no label; not tappable (a tap does nothing, not even closing a selection);
- never attached to any country's selection, outline or counts.
There is no grey colour in the theme or the legend. Cities inside these areas stay out of
the city lists, as before.

### How it is implemented

- **Opening names**: `MapOverlay.openingNames` (by hand). `labelTier` in `world.json` is
  no longer used for names.
- **Opening zoom**: `MapOverlay.openingScale`, set by the map from its first view.
  Decisions: every quarter octave of zoom from it and where city pins appear (3.5×),
  and when the map comes to rest.
- **Short names** (`short` in `world.json`): Natural Earth NAME, with a few shorter
  forms: USA, Bosnia, N. Macedonia, DR Congo (`SHORT_NAMES` in the build script). Labels
  only; the sheet and the search keep the full English name.
- **Decisions**: at each zoom step, when the map comes
  to rest after a gesture or a flight, and when the selection or the numbers change. Then:
  every candidate whose box lies fully inside the free part of the screen, in priority
  order (selected, then the opening names, then by width on screen), unless it would
  overlap a label already chosen, a bubble or a pin. The selected country's name always
  shows (only cut off is hidden), even over its own pins; pills keep clear of names.
- **Bubbles**: a country's bubble sits on the same point as its name; while the country
  has its own bubble, the name hangs just below it (a fixed offset in points from the same
  anchor, so it still moves exactly with the map).
- **Region lines**: one mesh in the asset (coarse 298 KB, detailed 901 KB), each line in a
  size bucket (half octaves of its smaller region's size), built at load into a cached
  path per country, bucket and level; the painter skips buckets under ~50 px (coarse below 1.2 px per map unit, detailed
  above), so drawing skips the countries off screen: zoomed in, that rasterised about 4×
  faster than one path (16 vs 68 ms in the host test renderer). Opacity and width are
  interpolated between the world view (30%, 0.4 px) and 8× (55%, 0.6 px), in the zoom
  steps the land is repainted at anyway. Smoothness on a real iPhone is not measured yet
  (see "Performance check on the iPhone"); with all lines the land layer costs about 2×
  more to draw than without, by the same host measure.

## City on the user (Phase 4)

`users/{uid}` gets two fields next to `country` (English name, unchanged: the
leaderboard, chats and `/country/:name` still use it):

- `countryCode`: ISO alpha-2 (`lib/services/country_codes.dart` for the 17
  registration countries; tested against the map's names).
- `cityId`: a Natural Earth id from `assets/map/cities.json`, or `null` for
  "Other / prefer not to say" (also for anyone who skips it). Names and positions
  always come from the asset, never from the user document.

`lib/widgets/city_picker.dart` is self-contained (country code + cityId in, cityId
out) for the rebuilt sign-up later. Registration and profile edit write both fields;
changing the country resets the city.

Existing users have no `countryCode` until the backfill runs (**not run yet; only
when agreed**, it writes to production):

```bash
cd scripts
node backfill-country-codes.js           # dry run: prints what would change
node backfill-country-codes.js --write   # applies it
```

The profile edit sheet keeps a stored country that is not one of the 17 (it is offered
as the first option); saving without changing it keeps `country` and `countryCode`.

## Presence and aggregate numbers (Phase 5)

### Data model

| Where | Who can read | Content |
|---|---|---|
| RTDB `/status/{uid}` | only that user | `connections: {pushId: true}` (one per device), `lastChanged` (server time) |
| `presence/{uid}` | server only | `online`, `lastChanged`, `countryCode` (the country counted when the user came online) |
| `mapStatsPrivate/{code}` | server only | `teachers`, `online`, `cities: {cityId: n}` (raw), `publicSig` |
| `mapStats/{code}` | signed-in users | what the privacy rules allow (below), `updatedAt` |
| `config/mapPrivacy` | server only | `sensitiveCountries: []`, `minCityCount: 1` (defaults if missing) |

Rules: `firestore.rules` (the `config/*` wildcard excludes `mapPrivacy`, because Firestore
has no "deny" that beats an "allow"), `database.rules.json`. TODO: `mapStats` readable
only by approved users once approval exists.

### Privacy rules, enforced only on the server

`functions/map/logic.js` (`derivePublic`), unit-tested in `functions/test/map_logic.test.js`:

- a city is listed only with at least `minCityCount` teachers (1 by default: every city
  with a teacher; ISP can raise it in `config/mapPrivacy`); teachers with no city ("Other
  / prefer not to say"), and any in cities below a raised threshold, are one
  `otherCities` number;
- a sensitive country shows only `teachers`, or `teachersLabel: "fewer_than_3"` below 3:
  no `online`, no `cities`, no `otherCities`. The public document never says that a
  country is sensitive (the list itself may be sensitive);
- `countryCode` / `cityId` are written by users on their own document, so the server
  checks them against `functions/map/places.json` (generated by the map build script):
  unknown city = no city; missing or unknown code = the English `country` name is used.

The privacy list is never cached by the functions: it is read inside the same
transaction as the write, so a country just marked sensitive cannot be republished in
full by an instance that still has the old list.

The app never filters anything; it only shows `mapStats`.

### How "online now" works

1. On sign-in (`lib/services/realtime_presence_service.dart`, started from
   `MainShell`): each time the device connects, it first registers
   `onDisconnect` (remove this device's connection, set `lastChanged`), then adds its
   connection. One node per device: a second phone going offline does not mark the
   user offline. On sign-out the app drops the connection, so the server runs the
   `onDisconnect`.
2. `onPresenceChanged` (RTDB trigger on `/status/{uid}`): online = at least one
   connection. In a transaction with `presence/{uid}`: an event older than the stored
   `lastChanged` is ignored (events can arrive out of order); if the state changed, the
   country's `online` counter moves by one and its public document is rewritten if
   what is shown changed.
3. `recountMapTeachers` (every hour): teachers and cities per country from `users`
   (one read per user); writes only countries whose numbers changed. There is **no
   trigger on `users/{uid}`**: the old 60-second polling writes it constantly.
4. `reconcileMapStats` (03:15 UTC): everything recomputed from `users` and
   `presence` (fixes counter drift); also removes public documents of countries with
   nobody.
5. `onMapPrivacyWritten`: a change of `config/mapPrivacy` republishes every country.

A killed app drops off when the Realtime Database server notices the lost connection
(usually within a minute or two).

The old Firestore polling (`PresenceService`, 60 s) still runs next to this until the
old map is removed (open question 3).

### Tests

```bash
cd functions && npm test           # pure logic (also run by every deploy script)
scripts/test-map-emulators.sh      # end to end in the Emulator Suite (needs Java 21)
```

The emulator tests use the offline-only project `demo-ispapp`, so they cannot touch the
real project. They cover: city threshold folding, sensitive countries (through the real
`config/mapPrivacy` trigger), a country just marked sensitive while someone comes online, one user on two devices (through the real RTDB trigger),
out-of-order events, the nightly reconcile fixing a broken counter, and both sets of
security rules.

### Live numbers in the app (Phase 6)

`FirestoreMapStatsRepository` streams `mapStats` (swapped in by
`mapStatsRepositoryProvider`; tests and the benchmark use the sample repository). The
last numbers always stay; `liveStats` adds a status:

- **offline** ("You're offline") only if the phone has no connection: the numbers are not
  live *and* a connection to the server's address fails;
- **unavailable** ("Map numbers aren't available right now") when there is a connection
  but the numbers are refused or the server is down (also: emulators stopped);
- not loaded even once: the sheet says the numbers couldn't be loaded, never "none".

The Realtime Database connection is used as a signal too, because Firestore can keep
calling its data live after the connection is gone. After an error Firestore is tried
again after 30 s, 1 min, then every 2 min.

### Trying it on two Simulators with the emulators

`lib/services/emulators.dart`, debug builds only (`kDebugMode` is a compile-time
constant: a release build with the switch passed was checked to contain none of it).
Project `demo-ispapp`, which only exists in the emulators; iOS only.

```bash
scripts/map-emulators.sh                      # terminal 1, leave running (stops an
                                              # earlier run that is still going)
scripts/seed-map-emulators.sh                 # terminal 2, once per emulator start
open -a Simulator
xcrun simctl boot "iPhone 17"; xcrun simctl boot "iPhone 17 Pro"
# terminal 2, account A
flutter run -d "iPhone 17" --dart-define=USE_EMULATORS=true --dart-define=EMULATOR_USER=ana
# terminal 3, account B, only once A is running
flutter run -d "iPhone 17 Pro" --dart-define=USE_EMULATORS=true --dart-define=EMULATOR_USER=ben
```

The demo Firebase app is set up natively (`AppDelegate.swift`, Debug builds only) before
any plugin loads, so its sign-in is stored separately from the real one. Don't replace the
default Firebase app from Dart instead: iOS Firebase Auth remembers where it stores the
sign-in by app *name*, so the emulator account would overwrite the real one (this
happened). After switching modes use `flutter run` again, not hot restart.

`EMULATOR_USER` signs in as a seeded user. The seed refuses to run unless every
`*_EMULATOR_HOST` is set to an address on this computer (the `.sh` sets them).
Scheduled functions don't run in the emulators; the seed calls the same code once.

### Deploying (not done yet)

`scripts/deploy-map.sh`, in Cloud Shell. It gives `isp-functions` the two roles event
and scheduled functions need, runs the function tests, then:

```bash
npx -y firebase-tools@15.33.0 deploy --project ispapp-9f09d \
  --only functions:onPresenceChanged,functions:recountMapTeachers,functions:reconcileMapStats,functions:onMapPrivacyWritten,firestore:rules,database
```

### Estimated cost for 300 users (per day)

A busy day: all 300 use the app, each connecting 6 times (opening the app, network
changes), and opening the map twice. About 25 countries with teachers.

| What | Invocations | Firestore reads | Firestore writes |
|---|---|---|---|
| `onPresenceChanged` (3,600 events; 7 reads, 6 writes per connect + disconnect) | 3,600 | 12,600 | ≤ 10,800 |
| `recountMapTeachers` (24 × 300 users + 25) | 24 | 7,800 | only changes (~50) |
| `reconcileMapStats` | 1 | 650 | ~50 |
| `onMapPrivacyWritten` | ~0 | ~0 | ~0 |
| App reading `mapStats` (Phase 6: 600 opens × 25 docs + live updates) | — | ~18,000 | — |
| **Total** | **~3,600** (~110,000 a month) | **~39,100** | **~11,000** |
| Free tier | 2,000,000 a month | 50,000 a day | 20,000 a day |

Inside the free tier. Writes are the closest: the old 60-second polling also writes
`users/{uid}` once a minute per open app (300 users × 20 minutes ≈ 6,000 a day), which
goes away with the old map. If needed: recount every 3 hours instead of every hour
(−5,200 reads), or stop the old polling. Cloud Scheduler: 2 jobs (3 free per billing
account). Realtime Database: a few KB, negligible.

## Performance check on the iPhone (Phase 3, pending on device)

The benchmark is a separate entry point, `benchmark/world_map_benchmark.dart`. It is not
part of the app. It opens the real map screen with the sample data (no sign-in, no
Firebase), moves it with synthetic finger events, and prints the results. It must run
in **profile mode**: that is the only mode whose numbers mean anything, and the iOS
Simulator can't run it.

### 1. Connect the iPhone (once)

1. Connect the iPhone to the Mac with a USB cable and unlock it.
2. If the phone asks **"Trust This Computer?"**, tap **Trust** and enter the passcode.
3. Turn on **Developer Mode** on the phone: **Settings → Privacy & Security → Developer
   Mode → On**. The phone restarts; after the restart, unlock it and confirm **Turn On**.
   (The switch only appears after the phone has been connected to Xcode once; if it is
   missing, open Xcode with the phone connected, then look again.)
4. Open Xcode once with the phone connected: **Window → Devices and Simulators**. Wait
   until the phone is listed without a warning (Xcode may "copy shared cache symbols";
   this takes a few minutes the first time).
5. Check that the app can be signed: open `ios/Runner.xcworkspace` in Xcode, select
   **Runner → Signing & Capabilities**, and check a **Team** is selected (the same as
   when you run the app on the phone normally).
6. In the terminal:

   ```bash
   flutter devices
   ```

   The iPhone must be in the list as a physical device, e.g.
   `iPhone (mobile) • 00008110-… • ios • iOS 26.5`. If it says *unavailable* or isn't
   listed: unplug and replug, unlock the phone, and run `flutter devices` again.

### 2. Run the benchmark

Keep the phone unlocked, on the cable, and don't touch the screen while it runs
(about 30 seconds after the app opens; the first build takes a few minutes):

```bash
flutter run --profile -d <the id from flutter devices> -t benchmark/world_map_benchmark.dart
```

When `MAPBENCH done` appears, press `q` in the terminal. Copy every line starting with
`MAPBENCH` and send it to Claude.

### 3. What the numbers mean and what to expect

The first line shows the display's refresh rate. An iPhone 14 is 60 Hz, so one frame
has **16.7 ms**: anything longer is a stutter.

| Line | What it measures | Target |
|---|---|---|
| `open cold` | first open after the app starts: asset files decoded (background isolate), shapes built, first map frame drawn. "visible after" is the number that counts | **under 1 s** (it is ~0.25 s in the Simulator) |
| `open warm` | opening the map again (shapes are kept in memory) | well under 1 s |
| `world: pan`, `world: pinch zoom in/out` | moving and zooming the whole world | `over 16.7 ms` near 0% |
| `fly to Romania` | the 400 ms animation after a tap, plus the sheet appearing | one slower frame at the start is acceptable; more is not |
| `Europe: pan`, `Europe: pinch zoom in/out` | zoomed in, precise (detail) outlines | `over 16.7 ms` near 0% |
| `fly back (close)` | the animation back out | near 0% |

For each case the line gives the number of frames and, for both threads, the average,
the slowest 10% (p90) and the slowest frame:

- **UI** = building the frame in Dart (layout, gestures, the app's own code).
- **raster** = drawing it on the GPU thread (the country shapes).

**Target met** when the map is visible in under 1 s and almost no frame takes more than
16.7 ms on either thread while panning and zooming.

If it isn't met, the fixes to try, in this order, all without new packages:

1. Draw each colour step as one combined shape instead of 236 separate ones.
2. Cache the world level as a `Picture` (recorded once, replayed every frame).
3. Raise `MapCamera.detailScale` (precise outlines kick in later) or simplify
   `detail.json` more (`LEVELS.detail.simplify` in the build script).
4. Build the precise outlines only the first time they are needed, to shorten the
   first open.

Re-measure after each fix and compare before and after.

**Simulator dry run (does not count):** the script ran end to end on the iPhone 17
Simulator in debug mode. Map visible after ≈ 0.25 s cold and ≈ 0.08 s warm; no frame
over 16.7 ms while panning or zooming except one 30 ms raster frame during a pinch.
There was one 86 ms UI frame at the start of the fly to Romania (the sheet's first build
in debug mode); check whether it is still there in profile mode on the phone.
