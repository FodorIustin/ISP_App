# Deploying the world map (plan, nothing run yet)

The server side of the world map (`docs/world-map.md`) to the real project
`ispapp-9f09d`: five Cloud Functions (four triggered by events or the scheduler, plus the
`refreshMapCountry` callable for instant pins), the Firestore rules, the Realtime Database rules,
`config/mapPrivacy`, and a backfill of `countryCode` on existing users. Everything runs in
**Cloud Shell** (signed in as the project owner), like the translation deploy.

**Nothing here has been run.** Steps marked **⏸ approval** wait for the project owner.

| # | Step | Writes to production? |
|---|---|---|
| 1 | Push the branch (from the Mac) ⏸ approval | no (GitHub only) |
| 2 | Get the branch in Cloud Shell | no |
| 3 | Save and compare the live rules ⏸ send them to Claude | no |
| 4 | Check the Realtime Database and Cloud Scheduler | no |
| 5 | Deploy the map functions + Firestore rules + RTDB rules ⏸ approval | **yes** |
| 6 | Narrow `run.invoker` to the map functions | IAM |
| 7 | Create `config/mapPrivacy` | **yes** (one document) |
| 8 | Backfill `countryCode`: dry run, then `--write` ⏸ approval | **yes** (users) |
| 9 | First counts, and check it worked | runs the recount |

Rollback for every step: [Rolling back](#rolling-back). Cost: [Estimated reads and
writes](#estimated-reads-and-writes-per-day).

In every Cloud Shell step, first:

```bash
PROJECT=ispapp-9f09d
REGION=us-central1
FN_SA="isp-functions@$PROJECT.iam.gserviceaccount.com"
FT="npx -y firebase-tools@15.33.0"          # pinned, same as the other deploy scripts
gcloud config set project "$PROJECT"
```

## 1. Push the branch (on the Mac) ⏸ approval

Claude does not push without your OK. When you agree:

```bash
cd ~/VSC/Flutter/APP/my_app
git status                          # must be clean
git push -u origin feature/world-map
```

The branch is not merged into `main`; that stays a separate decision.

## 2. Get the branch in Cloud Shell

```bash
cd ~
[ -d ISP_App ] || git clone https://github.com/FodorIustin/ISP_App.git
cd ~/ISP_App
git fetch origin
git checkout feature/world-map
git pull --ff-only
git log --oneline -1                # must match the last commit on the Mac
```

## 3. Save and compare the live rules ⏸ send them to Claude

The deploy replaces the **whole** Firestore rules file and the **whole** Realtime Database
rules. Anything changed in the console since the last deploy would be lost, so compare
first. Saved copies are also the rollback (step R5).

**Firestore** (Cloud Shell, read-only):

```bash
mkdir -p ~/isp-rules-backup && cd ~/ISP_App
TOKEN=$(gcloud auth print-access-token)
RULESET=$(curl -s -H "Authorization: Bearer $TOKEN" \
  "https://firebaserules.googleapis.com/v1/projects/$PROJECT/releases/cloud.firestore" \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["rulesetName"])')
curl -s -H "Authorization: Bearer $TOKEN" "https://firebaserules.googleapis.com/v1/$RULESET" \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["source"]["files"][0]["content"])' \
  > ~/isp-rules-backup/firestore.live.rules
diff -u ~/isp-rules-backup/firestore.live.rules firestore.rules
```

(Or in the console: **Firestore Database → Rules**, select all, copy.)

**Realtime Database**: in the console, **Realtime Database → Rules**, select all, copy,
and save it in Cloud Shell as `~/isp-rules-backup/database.live.json`:

```bash
cat > ~/isp-rules-backup/database.live.json     # paste, then Ctrl+D
diff -u ~/isp-rules-backup/database.live.json database.rules.json
```

**Send Claude** the two `diff` outputs (or the two live files). Claude lists every
difference and says whether anything live would be lost; deploy only after that.

What the diff **should** show, if nobody changed the rules in the console since the
translation deploy (`main` → `feature/world-map`):

Firestore (`firestore.rules`):
1. `config/{document}`: `allow read: if true` becomes `if document != 'mapPrivacy'`
   (the sensitive-country list must not be readable by the app).
2. New `mapStats/{countryCode}`: read if signed in; never written by the app.
3. New `mapStatsPrivate/{countryCode}`: no access for the app.
4. New `presence/{uid}`: no access for the app.
5. New `mapRefresh/{uid}` (instant pins: when each user last asked): no access for the app.
6. Nothing else changes (users, chats, lessons, documents, translations, uploads as now).

Realtime Database (`database.rules.json`): the whole file is new. The live one is most
likely the "locked mode" default (`.read` / `.write` false everywhere). Ours keeps
everything closed except `/status/{uid}`, which only that user may read and write, and
only as `connections/{id}: true` plus `lastChanged` (not in the future).

Storage rules are not deployed.

## 4. Check the Realtime Database and Cloud Scheduler (read-only)

```bash
# the RTDB instance the app uses must exist: ispapp-9f09d-default-rtdb
$FT database:instances:list --project "$PROJECT"

# Cloud Scheduler jobs: the map adds 2 (hourly recount, nightly reconcile)
gcloud services list --enabled --filter="name:cloudscheduler.googleapis.com"
gcloud scheduler jobs list --location "$REGION"
# the free tier is 3 jobs per BILLING ACCOUNT (all its projects together):
gcloud billing projects describe "$PROJECT" --format="value(billingAccountName)"
gcloud billing projects list --billing-account <the account id from above> --format="value(projectId)"
# for each other project listed: gcloud scheduler jobs list --project <id> --location <its region>
```

With 2 new jobs the total must stay at 3 or fewer to be free (each extra job is billed
monthly). If it would go over: tell Claude; `reconcileMapStats` can be folded into the
hourly recount (one job instead of two).

## 5. Deploy ⏸ approval (after step 3 is clear)

```bash
cd ~/ISP_App
scripts/deploy-map.sh
```

It does exactly this and nothing else:
- gives `isp-functions` `roles/eventarc.eventReceiver` (project) and, on this first deploy,
  `roles/run.invoker` project-wide (the functions don't exist yet; narrowed in step 6);
- runs the function tests (`npm ci && npm test`; stops on any failure);
- `firebase deploy --only functions:onPresenceChanged,functions:recountMapTeachers,functions:reconcileMapStats,functions:onMapPrivacyWritten,functions:refreshMapCountry,firestore:rules,database`.

`refreshMapCountry` is a callable (the app calls it after a profile save): like
`requestTranslation`, `firebase deploy` makes it publicly invocable (`allUsers`) and the
function itself refuses anyone not signed in. `isp-functions` needs no role for it.

Not touched: the translation functions, `onUserProgressDeleted`, Storage rules, the app.
The first deploy can take ~5 min and may ask to enable APIs (Eventarc, Cloud Scheduler,
Cloud Run, Pub/Sub): answer yes. If it fails with a permission error on the Eventarc
trigger right after enabling APIs, wait 5 minutes and run it again (permissions spread
slowly).

Check:

```bash
gcloud functions list --regions "$REGION" --format="table(name,state,environment)"
# onPresenceChanged, recountMapTeachers, reconcileMapStats, onMapPrivacyWritten,
# refreshMapCountry: ACTIVE
gcloud run services get-iam-policy refreshmapcountry --region "$REGION"
# allUsers: roles/run.invoker (else the app gets "unauthenticated"/403; the map still
# updates at the hourly recount)
gcloud scheduler jobs list --location "$REGION"
# firebase-schedule-recountMapTeachers-us-central1 (every 60 minutes)
# firebase-schedule-reconcileMapStats-us-central1 (15 3 * * *)
```

## 6. Narrow `run.invoker` to the map functions

Right after the first deploy: `isp-functions` may invoke only the four event/scheduled map
functions. (`refreshMapCountry` is called by the app, not by `isp-functions`: not in
this list, and this step doesn't change its `allUsers` binding.)

```bash
for s in onpresencechanged recountmapteachers reconcilemapstats onmapprivacywritten; do
  gcloud run services add-iam-policy-binding "$s" --region "$REGION" \
    --member "serviceAccount:$FN_SA" --role roles/run.invoker
done
gcloud projects remove-iam-policy-binding "$PROJECT" \
  --member "serviceAccount:$FN_SA" --role roles/run.invoker --condition None
```

Check:

```bash
# project level: no run.invoker any more for isp-functions
gcloud projects get-iam-policy "$PROJECT" --flatten="bindings[].members" \
  --filter="bindings.members:serviceAccount:$FN_SA" --format="value(bindings.role)"
# each map function: isp-functions has run.invoker
gcloud run services get-iam-policy onpresencechanged --region "$REGION"
# the scheduler can still call the recount (no 403 in the log):
gcloud scheduler jobs run firebase-schedule-recountMapTeachers-us-central1 --location "$REGION"
sleep 60
gcloud functions logs read recountMapTeachers --region "$REGION" --limit 20
```

The translation functions don't use this role (`isp-functions` starts the translation job
with its own job-level role), so they are unaffected. Later runs of `deploy-map.sh` see
that the functions exist and grant the role per function, never project-wide again.

## 7. Create `config/mapPrivacy`

Every city with at least 1 teacher is published; no country is sensitive until ISP gives
the list (open question 1). These are also the server's defaults, so this only makes them
visible and editable.

```bash
curl -s -X PATCH -H "Authorization: Bearer $(gcloud auth print-access-token)" \
  -H "Content-Type: application/json" \
  "https://firestore.googleapis.com/v1/projects/$PROJECT/databases/(default)/documents/config/mapPrivacy" \
  -d '{"fields":{"sensitiveCountries":{"arrayValue":{}},"minCityCount":{"integerValue":"1"}}}'
```

Writing it triggers `onMapPrivacyWritten`, which republishes every country (a few dozen
writes). Later, to mark countries sensitive (ISP's list; example only):

```bash
# ... same command with:
#  -d '{"fields":{"sensitiveCountries":{"arrayValue":{"values":[{"stringValue":"XX"}]}},"minCityCount":{"integerValue":"1"}}}'
```

Check (in the console, Firestore → `config/mapPrivacy`): the two fields; and
`gcloud functions logs read onMapPrivacyWritten --region "$REGION" --limit 10` shows a run.

## 8. Backfill `countryCode` on existing users ⏸ approval for `--write`

Users who registered before the map have no `countryCode`; the server falls back to their
English `country` name, so the map works without it, but the backfill makes it exact.
In Cloud Shell the script uses your signed-in account (no key file).

```bash
cd ~/ISP_App/scripts
npm ci --no-audit --no-fund
node backfill-country-codes.js            # DRY RUN: only prints; send Claude the output
```

It prints how many users are already correct, which would change (`uid: "Romania" → RO`),
and any country name it can't match (left unchanged; fix by hand or add an alias).
**Only after you approve the dry run:**

```bash
node backfill-country-codes.js --write    # saves backfill-<time>.json first, then writes
```

It writes only `countryCode` (never `country`, never `cityId`). Keep the
`backfill-<time>.json` it names: it is the exact undo (R8). (The write and undo paths were
tested against the local emulators.)

## 9. First counts, and check that it worked

```bash
# count now instead of waiting for the hour
gcloud scheduler jobs run firebase-schedule-recountMapTeachers-us-central1 --location "$REGION"
sleep 60
gcloud functions logs read recountMapTeachers --region "$REGION" --limit 20

# what the app can read: one document per country with teachers
curl -s -H "Authorization: Bearer $(gcloud auth print-access-token)" \
  "https://firestore.googleapis.com/v1/projects/$PROJECT/databases/(default)/documents/mapStats?pageSize=300" \
  | python3 -c 'import json,sys; [print(d["name"].split("/")[-1], {k: list(v.values())[0] for k, v in d["fields"].items() if k != "updatedAt"}) for d in json.load(sys.stdin).get("documents", [])]'
```

Then, on the Mac, with a build of this branch against the real project (no emulator
switch):

```bash
flutter run -d "iPhone 17 Pro"
```

- Home → World map: the summary shows the countries with teachers; bubbles on them; pins
  for cities zoomed in.
- Sign in on a second device: "online now" goes up within seconds; sign out or close the
  app: it goes down within a minute or two (`gcloud functions logs read onPresenceChanged
  --region us-central1 --limit 20` shows each change).
- The rest of the app works as before: documents and translation, chats, leaderboard,
  profile.
- Instant pins: on the phone, Profile → Edit, change the city, Save. Within a few
  seconds the pin moves on the world map (`gcloud functions logs read refreshMapCountry
  --region us-central1 --limit 10` shows `{ countries: [ 'RO' ] }`). Saving again within
  a minute logs nothing new to the map (refused as too soon; the hourly recount covers it).
- Nightly: the next morning, `gcloud functions logs read reconcileMapStats --region
  us-central1 --limit 10` shows one run at 03:15 UTC.

The map reaches users only with the next app release (TestFlight / Play); older app
versions are unaffected (the rules only add collections and hide `config/mapPrivacy`).

## Rolling back

| Step | How to undo |
|---|---|
| 1 Push | `git push origin --delete feature/world-map` (nothing else depends on it) |
| 5 Functions | `$FT functions:delete onPresenceChanged recountMapTeachers reconcileMapStats onMapPrivacyWritten refreshMapCountry --region us-central1 --project $PROJECT --force` (also removes their scheduler jobs and triggers). Deleting only `refreshMapCountry` is safe too: the app's call then fails silently and pins wait for the hourly recount. The app then shows "Map numbers aren't available right now" or the last numbers; nothing else in the app uses them. Optionally clear the data: `$FT firestore:delete mapStats --recursive --force --project $PROJECT` (same for `mapStatsPrivate`, `presence`, `mapRefresh`) |
| 5 Firestore rules | R5: put back the saved live file and deploy only the rules: `cp ~/isp-rules-backup/firestore.live.rules firestore.rules && $FT deploy --only firestore:rules --project $PROJECT && git checkout firestore.rules`. (The console's Rules tab also keeps a history to revert to.) |
| 5 RTDB rules | `cp ~/isp-rules-backup/database.live.json database.rules.json && $FT deploy --only database --project $PROJECT && git checkout database.rules.json` (or paste it back in the console). Presence then stops (the app can't write `/status`); the map shows no one online |
| 5 IAM | `gcloud projects remove-iam-policy-binding $PROJECT --member serviceAccount:$FN_SA --role roles/eventarc.eventReceiver --condition None` (only if the functions are deleted too) |
| 6 Invoker | to go back to project-wide: `gcloud projects add-iam-policy-binding $PROJECT --member serviceAccount:$FN_SA --role roles/run.invoker --condition None` |
| 7 mapPrivacy | delete the document in the console (the server's defaults are the same values); or write the previous values back |
| 8 Backfill | `cd ~/ISP_App/scripts && node backfill-country-codes.js --undo backfill-<time>.json` (puts each user's `countryCode` back as it was, or removes it) |

## Estimated reads and writes per day

Assumptions for a busy day: N users, each uses the app once a day for ~20 minutes,
connects ~6 times (opening, network changes), opens the map twice and the old Live tab
once; ~25 countries with teachers; 5% of users register or change their country or city
that day (instant pins), the largest country holding a third of the users. Free tier: **50,000 reads** and **20,000 writes** a day.

| What | Reads / day | Writes / day | N = 100 (r / w) | N = 300 (r / w) |
|---|---|---|---|---|
| `onPresenceChanged` (6 connects + 6 disconnects per user; 7 reads, 6 writes per pair) | 42 N | 36 N | 4,200 / 3,600 | 12,600 / 10,800 |
| `recountMapTeachers` (hourly, reads every user) | 24 N | ~50 | 2,400 / 50 | 7,200 / 50 |
| `reconcileMapStats` (nightly) | 2 N + 25 | ~50 | 225 / 50 | 625 / 50 |
| `refreshMapCountry` (0.05 N calls; each reads the users of the country, ≤ N/3, + ~5, and writes ~4; ~2 countries when someone moves country) | ~N²/60 | ~0.25 N | ~200 / 25 | ~1,600 / 75 |
| App reading `mapStats` (2 opens × 25 docs, + live updates) | ~55 N | — | 5,500 / — | 16,500 / — |
| **New map, total** | **~123 N + N²/60** | **~36 N** | **~12,500 / ~3,700** | **~38,600 / ~11,000** |
| Old polling (`PresenceService`, `users/{uid}` every 60 s while open, + open/close) | — | ~22 N | — / 2,200 | — / 6,600 |
| Old Live tab (listens to the **whole** `users` collection: N reads per open) | **N²** | — | 10,000 / — | **90,000** / — |
| **Everything, total** | **~123 N + 1.02 N²** | **~58 N** | **~22,500 / ~5,900** | **~128,600 / ~17,600** |

- Up to ~100 users: everything stays inside the free tier.
- At ~300 users the **old Live tab alone** (90,000 reads) is over the free tier; the new
  map is ~38,600. Writes are close to the limit (~17,600 of 20,000), mostly presence and the
  old polling. Removing the Live tab and its polling (open question 3) saves ~90,000 reads
  and ~6,600 writes a day; if still needed after that, recount every 3 hours instead of
  every hour (−16 N reads).
- Instant pins are small next to the rest (~1,600 reads at 300 users). Ceiling for one
  misbehaving account: one call a minute, and a call only recounts if the user's own
  country or city really changed since the last one (else 2 reads). Someone switching
  their profile every minute all day, between two countries of 100 teachers each,
  would cost ~1,440 × ~210 ≈ 300,000 reads that day (about $0.10–0.20); it shows in
  `refreshMapCountry`'s log. If it ever happens: a daily cap per user in
  `functions/map/refresh.js` (`SETTINGS`).
- Cloud Functions: ~12 N + 25 invocations a day (300 users: ~3,600, ~110,000 a month;
  free: 2 million a month), + 0.05 N for instant pins (15 a day at 300 users). Realtime Database: a few KB, negligible. Cloud Scheduler: 2
  jobs (step 4).
- Not counted: the leaderboard, chats and other screens (unchanged by the map).
