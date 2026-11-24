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
| 5 | Realtime presence + aggregation (Firebase) | not started |
| 6 | Wire the map to Firebase | not started |
| 7 | Wrap-up | not started |

## Map assets (Phase 1)

`assets/map/world.json`, `detail.json`, `cities.json` are generated once, offline, by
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
         10m/cultural/ne_10m_populated_places; do
  curl -sSLO "https://naciscdn.org/naturalearth/$f.zip"
  unzip -o -q "$(basename $f).zip" -d "$(basename $f)"
done
cd .. && node build_map_data.js   # prints sizes, grey areas, removed cities, mismatches
cd ../.. && flutter test test/map # checks the assets still match the app
```

`scripts/map/source/` and `scripts/map/node_modules/` are gitignored.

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

Known quirk (not changed): the profile edit sheet pre-selects Albania when a user's
country is not one of the 17, and saving then overwrites it.

<!-- Phase 7 completes: data model, privacy rules and where they are enforced,
     presence design, open questions. -->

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
