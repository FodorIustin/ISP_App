# Switch-over: accounts, approval and push (Milestone 1) — checklist

How the real project `ispapp-9f09d` goes from the current app (Google sign-in, open
rules) to accounts with admin approval (`docs/accounts.md`). **Run on 2026-12-18.**
Follow it top to bottom; each step says where it runs, what to do, what it does, how you
know it worked, and how to undo it.

**Plan: a clean start.** No users are migrated. The 2 old Google test accounts and their
test data are deleted. ISP's documents and translations are kept. You then become the
first admin with your own email.

**⏸ STOP** marks a point where you stop and send Claude the output before going on.

## Overview

| Part | Steps | Where | Changes production? | Time |
|---|---|---|---|---|
| A. Check and back up | 0–4 | Mac, Cloud Shell, Firebase console | no (backups and sign-in settings only) | 45–60 min |
| B. Push setup | 5–7 | Apple Developer, Firebase console, Xcode | no (Apple key, Xcode project) | 30–45 min |
| C. Deploy | 8–11 | Cloud Shell | **yes**: functions, rules, index, IAM | 30–40 min |
| D. Clean start | 12–14 | Cloud Shell, Firebase console | **yes**: deletes the 2 test accounts | 15–20 min |
| E. First admin and real tests | 15–21 | Firebase console, Mac, iPhone, Simulator | yes (your accounts) | 45–60 min |
| F. Merge | 22 | Mac | GitHub `main` | 10 min |

**Total: about 3–3½ hours.** Plan for half a day. Good places to pause: after Part A, and
after Part B. Once Part C starts, the old app stops working (it has no approval), so do
C, D and E together.

If something goes wrong: [Rollback](#rollback).

### Every Cloud Shell session first

Open [Cloud Shell](https://shell.cloud.google.com) (signed in as the project owner) and
paste:

```bash
PROJECT=ispapp-9f09d
REGION=us-central1
BUCKET=ispapp-9f09d.firebasestorage.app
BACKUP=gs://ispapp-9f09d-backups
FN_SA="isp-functions@$PROJECT.iam.gserviceaccount.com"
FT="npx -y firebase-tools@15.33.0"          # pinned, same as the other deploy scripts
gcloud config set project "$PROJECT"
cd ~/ISP_App
```

---

## Part A. Check and back up (nothing in production changes)

### Step 0. Final checks on the Mac

**Where:** Mac terminal.
**What it does:** makes sure the code you deploy is the tested code, and is on GitHub.

```bash
cd ~/VSC/Flutter/APP/my_app
git checkout feature/accounts
git status                         # must say "nothing to commit, working tree clean"
git pull --ff-only
flutter analyze                    # "No issues found!"
flutter test                       # "All tests passed!"
(cd functions && npm test)         # "fail 0"
scripts/test-map-emulators.sh      # "fail 0" (emulator suite, ~3 min)
git push                           # GitHub has the same commits
git log --oneline -1               # write this hash down
```

**It worked if:** all four checks pass and `git push` says "Everything up-to-date" or
pushes.
**Undo:** nothing to undo.

### Step 1. List every production sign-in ⏸ STOP if more than 2

**Where:** Cloud Shell.
**What it does:** gets the branch, then lists every account in Firebase Authentication.
It only reads. The plan only holds if the 2 old Google test accounts are the only ones.

```bash
cd ~
[ -d ISP_App ] || git clone https://github.com/FodorIustin/ISP_App.git
cd ~/ISP_App
git fetch origin
git checkout feature/accounts
git pull --ff-only
git log --oneline -1                     # same hash as step 0
python3 scripts/clean-start.py           # lists the sign-ins (read-only)
```

**It worked if:** it ends with `OK: at most 2, all Google.` Write down the 2 **uids**;
step 12 needs them. Cross-check in the Firebase console: **Authentication → Users**
shows the same 2 rows.

**⏸ STOP** if it says `STOP: more than the 2 old Google test accounts` (or
`not signed in with Google`). Don't do anything else; send Claude the list.

**Undo:** nothing changed.

### Step 2. Save what is live, and compare it ⏸ STOP if anything unexpected

**Where:** Cloud Shell, and the Firebase console for the Realtime Database rules.
**What it does:** the deploy replaces the **whole** Firestore, Storage and Realtime
Database rules. These copies show that nobody changed them in the console, and they are
the rollback.

```bash
mkdir -p ~/isp-backup && cd ~/ISP_App
live_rules() {   # prints the rules file live for a release
  local T; T=$(gcloud auth print-access-token)
  local RS; RS=$(curl -s -H "Authorization: Bearer $T" \
    "https://firebaserules.googleapis.com/v1/projects/$PROJECT/releases/$1" \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["rulesetName"])')
  curl -s -H "Authorization: Bearer $T" "https://firebaserules.googleapis.com/v1/$RS" \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["source"]["files"][0]["content"])'
}
live_rules cloud.firestore             > ~/isp-backup/firestore.live.rules
live_rules "firebase.storage/$BUCKET"  > ~/isp-backup/storage.live.rules
git show origin/feature/map-style:firestore.rules > ~/isp-backup/firestore.map-style.rules
git show origin/feature/map-style:storage.rules   > ~/isp-backup/storage.map-style.rules
diff -u ~/isp-backup/firestore.map-style.rules ~/isp-backup/firestore.live.rules && echo "Firestore: as deployed"
diff -u ~/isp-backup/storage.map-style.rules   ~/isp-backup/storage.live.rules   && echo "Storage: as deployed"

$FT firestore:indexes --project "$PROJECT" > ~/isp-backup/indexes.live.json
cat ~/isp-backup/indexes.live.json
gcloud functions list --regions "$REGION" --format="table(name,state)" | tee ~/isp-backup/functions.live.txt
```

**Realtime Database rules:** console → **Realtime Database → Rules** → select all, copy.
Then in Cloud Shell:

```bash
cat > ~/isp-backup/database.live.json      # paste, then press Ctrl+D
git show origin/feature/map-style:database.rules.json | diff -u - ~/isp-backup/database.live.json && echo "RTDB: as deployed"
```

**It worked if:**
- you see "Firestore: as deployed", "Storage: as deployed" and "RTDB: as deployed";
- the functions list shows only functions this code has: `onUserProgressDeleted`,
  `requestTranslation`, `publishDocument`, `deleteDocument`, `onPresenceChanged`,
  `recountMapTeachers`, `reconcileMapStats`, `onMapPrivacyWritten`, `refreshMapCountry`.

Write down any **composite indexes** (the `"indexes": [...]` list) in
`indexes.live.json`. They were made in the console. Step 9 keeps them.

**⏸ STOP** if any `diff` prints differences or the functions list has other names.
Send Claude the output: something changed in the console, and the deploy would
overwrite it.

**Undo:** nothing changed. The files stay in `~/isp-backup`.

### Step 3. Back up production ⏸ before anything is deleted

**Where:** Cloud Shell.
**What it does:** copies everything that steps 9 and 13 could change: all of Firestore,
all sign-ins, the photo folders that will be deleted, and the Realtime Database.

```bash
# a private bucket for backups, next to the database (nam5 = United States)
gcloud storage buckets create "$BACKUP" --location=us-central1 --uniform-bucket-level-access
# backups delete themselves after 90 days
printf '{"rule":[{"action":{"type":"Delete"},"condition":{"age":90}}]}' > /tmp/backup-lifecycle.json
gcloud storage buckets update "$BACKUP" --lifecycle-file=/tmp/backup-lifecycle.json

STAMP=$(date -u +%Y%m%d-%H%M)
echo "$STAMP" > ~/isp-backup/STAMP          # the rollback needs this name

# 1. Firestore: every collection (takes a few minutes)
gcloud firestore export "$BACKUP/firestore-$STAMP" --database='(default)'

# 2. sign-ins (has the 2 emails: personal data, stays in your Cloud Shell)
$FT auth:export ~/isp-backup/auth-$STAMP.json --format=json --project "$PROJECT"

# 3. the photo folders the clean start deletes (some may not exist: "No URLs matched" is fine)
for f in users chat_images uploads; do
  gcloud storage cp -r "gs://$BUCKET/$f" "$BACKUP/storage-$STAMP/" || true
done

# 4. Realtime Database (who is online; tiny)
$FT database:get / --project "$PROJECT" > ~/isp-backup/rtdb-$STAMP.json
```

If the export says **permission denied** on the bucket, let Firestore write to it, then
run the export again:

```bash
gcloud storage buckets add-iam-policy-binding "$BACKUP" \
  --member serviceAccount:service-30164116362@gcp-sa-firestore.iam.gserviceaccount.com \
  --role roles/storage.admin
```

**It worked if:**
- the export ends with `state: SUCCESSFUL`;
- `gcloud storage ls -r "$BACKUP/firestore-$STAMP" | head` lists files (one folder per
  collection);
- `auth-$STAMP.json` contains 2 users: `grep -c localId ~/isp-backup/auth-$STAMP.json`.

**Cost:** an export is billed as **one document read per document** (not shown in the
console's usage page). Production has a few thousand documents at most, so it costs
**less than 1 cent**. Storing a few MB in the bucket costs **less than 1 cent a month**,
and the files delete themselves after 90 days. The sign-in export and the Realtime
Database copy are free.

**Undo:** to delete the backups early: `gcloud storage rm -r "$BACKUP"` and
`rm ~/isp-backup/auth-*.json`. Keep them until at least a week after the switch-over.

### Step 4. Sign-in settings

**Where:** Firebase console → **Authentication**.
**What it does:** turns on email + password and sets its rules. Harmless for the old
app, which only shows Google.

1. **Settings → Password policy** (check this first). If there is **no Password policy
   tab**, or it asks you to "Upgrade to Identity Platform": **do the upgrade** (decided
   2026-12-18). It is free at our size (the free tier covers 50,000 monthly users with
   email/password and Google), the project is already on Blaze, and the app and
   functions need no change. It **can't be undone**. Afterwards the tab is there.
   (On 2026-12-18 the policy could be set without the upgrade.) Then: **Enforce: Require**, minimum length **8**, tick **Require numeric
   character**, Save.
   (The "at least one letter" rule can't be set here; the app checks it.)
2. **Sign-in method → Add new provider → Email/Password**: enable **Email/Password**.
   Leave **Email link (passwordless sign-in)** off. Save.
   **Leave Google on** for now; it is turned off in step 14.
3. **Settings → User actions**: **Email enumeration protection** must be **on**. It
   stops people from finding out which emails have accounts.
4. **Templates → Email address verification**: pencil icon → Sender name **ISP**;
   subject e.g. `Confirm your email for ISP`. Keep the action link as it is
   (`ispapp-9f09d.firebaseapp.com`). Save. Do the same for **Password reset**.

**It worked if:** the Sign-in method tab shows Email/Password **Enabled** and Google
**Enabled**, and Password policy shows Require, 8, numeric.
**Undo:** same screens: disable Email/Password, set the policy to Off, restore the
template text. (The Identity Platform upgrade stays; that is harmless.)

---

## Part B. Push setup (Apple, Firebase, Xcode)

Push needs your paid Apple Developer membership (Individual, Team ID `5B6J9U6KS5`). The
app's ID is `com.iustinfodor.isapp`.

### Step 5. Create the APNs key

**Where:** [developer.apple.com/account](https://developer.apple.com/account) →
**Certificates, IDs & Profiles → Keys**.
**What it does:** a key that lets Firebase send notifications to your app through Apple.

1. **+** (Create a key). Key name: `ISP push`.
2. Tick **Apple Push Notifications service (APNs)**. If it asks for an environment,
   choose **Sandbox & Production**.
3. **Continue → Register → Download**. You get `AuthKey_XXXXXXXXXX.p8`. **Apple lets
   you download it only once.** Keep it in a password manager or a safe folder, **never
   in the project or git**.
4. Write down the **Key ID** (10 characters, on the key's page). Your **Team ID** is
   `5B6J9U6KS5`.

**It worked if:** the key is listed under Keys with "APNs" enabled.
**Undo:** Keys → `ISP push` → **Revoke**. A team can have only 2 APNs keys, so don't
make extra ones.

### Step 6. Give the key to Firebase

**Where:** Firebase console → ⚙ **Project settings → Cloud Messaging**.
**What it does:** Firebase uses the key to reach iPhones.

1. Check that **Firebase Cloud Messaging API (V1)** says **Enabled**. If it says
   disabled, use its ⋮ menu → manage in Google Cloud console → **Enable**.
2. **Apple app configuration** → the iOS app `com.iustinfodor.isapp` → **APNs
   Authentication Key → Upload**: choose the `.p8` file, enter the Key ID and Team ID
   `5B6J9U6KS5` → Upload.

**It worked if:** the key shows under APNs Authentication Key, with its Key ID.
**Undo:** the same row → delete.

### Step 7. Turn on push in Xcode, and commit

**Where:** Xcode, then the Mac terminal.
**What it does:** allows the app to receive notifications. Without it iOS gives the app
no push token, and the app quietly skips push.

```bash
cd ~/VSC/Flutter/APP/my_app && open ios/Runner.xcworkspace
```

1. In Xcode: left panel **Runner** (blue icon) → target **Runner** → tab **Signing &
   Capabilities** → select **All** at the top.
2. **Automatically manage signing** is ticked; **Team** = your team (`5B6J9U6KS5`).
3. **+ Capability → Push Notifications**.
4. **+ Capability → Background Modes** → tick **Remote notifications** (only that one).
5. Plug in your iPhone, select it as the run destination, **Product → Build** (⌘B).
   Xcode registers the app ID with Push. If signing shows a red error, **⏸ STOP** and
   send Claude the message.

Then in the terminal:

```bash
git status            # ios/Runner/Runner.entitlements (new), project.pbxproj, Info.plist
git diff ios/Runner/Info.plist    # adds UIBackgroundModes → remote-notification
git add ios/Runner/Runner.entitlements ios/Runner.xcodeproj/project.pbxproj ios/Runner/Info.plist
git commit -m "iOS: Push Notifications capability and remote-notification background mode"
git push
```

**It worked if:** the build succeeds and
`cat ios/Runner/Runner.entitlements` contains `aps-environment`. On
developer.apple.com → **Identifiers → com.iustinfodor.isapp**, Push Notifications is
ticked.
**Undo:** in Xcode, remove both capabilities (the ✕ next to each), or
`git revert HEAD && git push` for the commit.

---

## Part C. Deploy (production changes from here)

### Step 8. Two roles for the functions' identity

**Where:** Cloud Shell (session block first).
**What it does:** the functions run as `isp-functions`. To set roles in sign-ins, list
and delete accounts, it needs **Firebase Authentication Admin**. To send push it needs
**Firebase Cloud Messaging API Admin**. To remove a deleted person's "online" entry it
needs **Firebase Realtime Database Admin** (missed in the first version of this
checklist: without it every account deletion stops after the sign-in; found and fixed
on 2026-12-18).

```bash
gcloud projects add-iam-policy-binding "$PROJECT" --member "serviceAccount:$FN_SA" \
  --role roles/firebaseauth.admin --condition None
gcloud projects add-iam-policy-binding "$PROJECT" --member "serviceAccount:$FN_SA" \
  --role roles/firebasecloudmessaging.admin --condition None
gcloud projects add-iam-policy-binding "$PROJECT" --member "serviceAccount:$FN_SA" \
  --role roles/firebasedatabase.admin --condition None
```

**It worked if:** this lists the three roles, next to the ones it already had
(`datastore.user`, `eventarc.eventReceiver`):

```bash
gcloud projects get-iam-policy "$PROJECT" --flatten="bindings[].members" \
  --filter="bindings.members:serviceAccount:$FN_SA" --format="value(bindings.role)"
```

**Undo:** the same three commands with `remove-iam-policy-binding` instead of
`add-iam-policy-binding`.

### Step 9. Deploy functions, rules, Realtime Database rules and the index

**Where:** Cloud Shell.
**What it does:**
- runs the function tests;
- deploys **all** Cloud Functions, including the 15 new account and push ones and the
  approval check in the translation and map functions;
- deploys the new Firestore, Storage and Realtime Database rules (only approved members
  can read and write);
- deploys the new index `firestore.indexes.json` (`messages.senderId`, so a deletion
  can find someone's messages).

`scripts/deploy-translation.sh` deploys neither the Realtime Database rules nor the
index, so it is **not** used here.

```bash
cd ~/ISP_App
git pull --ff-only                        # includes step 7's commit
(cd functions && npm ci --no-audit --no-fund --loglevel=error && npm test)   # "fail 0"
$FT deploy --project "$PROJECT" --only functions,firestore,storage,database
```

Questions it may ask:
- **"...indexes... not in your firestore.indexes.json... delete?"** → answer **N**.
  That keeps the composite indexes from step 2.
- **"...functions found in your project but do not exist in your local source
  code... delete?"** → there should be none. If it asks, answer **N** and **⏸ STOP**.
- A request to enable an API → **y**.

It takes about 5–10 minutes. If one function fails with a permission error, wait 5
minutes and run the same `deploy` again.

**It worked if:** it ends with `Deploy complete!` and

```bash
gcloud functions list --regions "$REGION" --format="table(name,state)"
```

shows 24 functions, all `ACTIVE` (the 9 from step 2 and 15 new ones). The new ones are `completeSignUp`, `syncMyAccount`,
`onAdminEmailsWritten`, `approveAccount`, `declineAccount`, `setAccountRole`,
`setAccountReviewer`, `suspendAccount`, `unsuspendAccount`, `removeAccount`,
`setSensitiveCountries`, `deleteMyAccount`, `onAccountStatusChanged`,
`registerPushToken` and `unregisterPushToken`.

**Undo:** [Rollback](#rollback), R2.

### Step 10. Let the two new event functions be started, and wait for the index

**Where:** Cloud Shell.
**What it does:** after the map deploy, `isp-functions` may start only the functions
named for it. The 2 new ones that react to Firestore changes (the starter-admin list,
and the status change that sends push) need the same permission. Without it, their
events are refused.

```bash
for s in onadminemailswritten onaccountstatuschanged; do
  gcloud run services add-iam-policy-binding "$s" --region "$REGION" \
    --member "serviceAccount:$FN_SA" --role roles/run.invoker
done

# the new index: wait until every line says READY (a few minutes)
gcloud firestore indexes fields describe senderId --collection-group=messages
```

**It worked if:**
- both bindings print a policy that has `serviceAccount:isp-functions@...` under
  `roles/run.invoker`;
- the index shows `state: READY`, including the entry with `queryScope:
  COLLECTION_GROUP`. Console view: **Firestore → Indexes → Single field**.
- The app's callables are open to the app (each function checks the sign-in itself):
  ```bash
  gcloud run services get-iam-policy approveaccount --region "$REGION"   # allUsers: roles/run.invoker
  ```

**Undo:** `remove-iam-policy-binding` with the same arguments (only if the functions
are deleted too).

### Step 11. Nothing kept was touched

**Where:** Firebase console → Firestore.
**What it does:** a look before the deletion.

**It worked if:** `documents`, `translations`, `lessons` (4) and `config` look as before.
`config/translation` and `config/mapPrivacy` are there.
**Undo:** nothing changed.

---

## Part D. Clean start (deletes the 2 old test accounts)

### Step 12. Mark the 2 old accounts ⏸ STOP if the list changed

**Where:** Cloud Shell.
**What it does:** lists the sign-ins again (still exactly the 2). Then it gives each one
an account record that looks like a sign-up left unconfirmed for years. **Nothing is
deleted yet.** The nightly clean-up will delete them, with the same tested code as
"Delete my account".

```bash
cd ~/ISP_App
python3 scripts/clean-start.py                       # same 2 as step 1
python3 scripts/clean-start.py --mark UID_1 UID_2    # the 2 uids from step 1
```

**It worked if:** it prints `marked <uid> (<email>)` twice. It **refuses** (and marks
nothing) unless the 2 uids are exactly all the sign-ins there are, all Google.

**⏸ STOP** if the listing now shows more than 2.

**Then go straight on to step 13** (decided 2026-12-18): it runs the clean-up job by
hand, so you don't wait for the night and C, D and E fit in one sitting.

**Undo (before step 13):** `python3 scripts/clean-start.py --unmark UID_1 UID_2`.
If you stop here anyway, the job deletes them by itself at the next 03:15 UTC run, so
unmark if you're pausing for longer.

### Step 13. Delete them now, and check what is left

**Where:** Cloud Shell, then the Firebase console.
**What it does:** runs the nightly job now. For each old account it deletes:
- the sign-in;
- `users/{uid}` and their presence and map entries;
- every chat message they sent (and its photo), and their one-to-one chats;
- lesson progress and answers;
- their profile photo and uploads;
- their uploader entry.

Documents stay (only the "uploaded by" link goes); translations stay (their uid leaves
`requesters`). The map is recounted.

```bash
gcloud scheduler jobs run firebase-schedule-reconcileMapStats-us-central1 --location "$REGION"
sleep 90
gcloud functions logs read reconcileMapStats --region "$REGION" --limit 30
python3 scripts/clean-start.py              # now: "0 sign-in(s)"
```

**It worked if:**
- the log shows `accounts: <uid> deleted {...}` twice, then
  `cleanupAccounts {"unverified":2,...}`;
- the listing says `0 sign-in(s)`;
- in the console, **Firestore**: `users`, `accounts`, `userProgress`, `userAnswers`,
  `presence` and `mapRefresh` are empty or gone; `chats` holds at most the group chats
  (`global`, `country_*`) with no messages; `documents`, `translations`, `lessons` and
  `config` are unchanged;
- **Storage**: `users/` is gone.

If the log says `cleanupAccounts failed` with `FAILED_PRECONDITION`, the index from
step 10 isn't READY yet. Wait and run the job again.

**Leftovers:** old chat photos (`chat_images/`) whose message was already deleted belong
to no one, so the clean-up can't find them. They are test data, and step 3 has a copy.
Remove them all:

```bash
gcloud storage rm -r "gs://$BUCKET/chat_images/"        # "No URLs matched" = nothing left
```

**Undo:** [Rollback](#rollback), R3.

### Step 14. Turn off Google sign-in

**Where:** Firebase console → **Authentication → Sign-in method**.
**What it does:** only email + password remains, as decided.

Google → **Disable** → Save.

**It worked if:** Google shows **Disabled**; Email/Password **Enabled**.
**Undo:** enable it again (the rollback R3 needs it).

---

## Part E. First admin and the real tests

You need: your iPhone (cable), the Mac with the "iPhone 17 Pro" Simulator, **your email
address** (the admin) and **a second email** you can read. A Gmail alias works:
`yourname+isptest@gmail.com` is a different account for Firebase, and arrives in the
same inbox.

### Step 15. Make yourself the starter admin

**Where:** Firebase console → **Firestore**.
**What it does:** anyone on this list becomes an approved admin as soon as their email is
confirmed. The app can't read or change it.

**+ Start collection** (or open `config`) → document ID `adminEmails` → field `emails`,
type **array**, one item, type **string**: your email → Save.

**It worked if:** `config/adminEmails` shows the array.
`gcloud functions logs read onAdminEmailsWritten --region $REGION --limit 5` shows
`onAdminEmailsWritten [ 'no-account' ]`, because you haven't signed up yet.
**Undo:** delete the document. People already promoted stay admins; that is changed in
the app (People → person → role).

### Step 16. Put the real app on your iPhone

**Where:** Mac terminal, iPhone on the cable and unlocked.
**What it does:** installs this branch, connected to the **real** project (no emulator
switch). `--release` makes it keep working after you unplug, and lets a notification
start it.

```bash
cd ~/VSC/Flutter/APP/my_app
flutter devices                         # find your iPhone's id
flutter run --release -d <iPhone id>
```

If the iPhone says "Untrusted Developer": **Settings → General → VPN & Device
Management** → your developer profile → **Trust**.
**It worked if:** the app opens on the Sign in screen, with email and password only.
**Undo:** delete the app from the iPhone.

### Step 17. Sign up as the admin, on the iPhone

1. **Create an account** with your email (the one in step 15), a password (8+ characters,
   a letter and a number), country and city, language, consent.
2. Confirm the email: open the link in the message from ISP. If it isn't in the inbox,
   check spam.
3. Back in the app: **I've confirmed my email**. It goes straight to Home as an **admin** (no
   waiting, because of step 15).
4. When iOS asks to **allow notifications: Allow**.

**It worked if:** Profile shows the **Admin** row.
`gcloud functions logs read registerPushToken --region $REGION --limit 5` shows a call
without errors. Console: **Firestore → pushTokens** has 1 document.
If there is no `pushTokens` document, push isn't set up on the phone: check step 7, then
sign out and in again.
**Undo:** Profile → Delete my account.

### Step 18. Real push 1: "New request" reaches the admin's iPhone

1. **Lock the iPhone.**
2. On the Mac, run the app on the Simulator against the real project:
   ```bash
   flutter run -d "iPhone 17 Pro"
   ```
3. On the Simulator, **Create an account** with the second email, then confirm it.
   It shows the Waiting screen.

**It worked if:**
- within a few seconds the iPhone shows **"New request — <name> (<country>) asked to join
  ISP."**;
- tapping it opens the app on **Requests**, with that person listed;
- `gcloud functions logs read onAccountStatusChanged --region $REGION --limit 10` shows
  `push for <uid> [{"type":"new_request","devices":1,"sent":1}]`.

If nothing arrives: the log line says `devices: 0` (no phone registered: step 17) or
`sent: 0` (Apple refused: check steps 5–7 and that the key's Team ID is `5B6J9U6KS5`).
Send Claude the log.
**Undo:** nothing to undo; the request stays for step 19.

### Step 19. Real push 2: "You're approved" reaches the new person's iPhone

Now swap: the waiting person goes on the iPhone, the admin on the Simulator.

1. iPhone: **Profile → Sign out**. Signing out takes the admin's push off this phone.
2. Simulator: **Sign out** (Waiting screen), then sign in with **your admin email**.
3. iPhone: sign in with the **second email**. It shows Waiting; allow notifications if
   asked. **Lock the iPhone.**
4. Simulator: Admin → **Requests → Approve**.

**It worked if:**
- the iPhone shows **"You're approved — Welcome to ISP. Open the app to get
  started."**, and tapping it opens Home;
- the log shows `push for <uid> [{"type":"approved","devices":1,"sent":1}]`.

**Undo:** in the Simulator, People → that person → Remove.

### Step 20. The rest of the app, as an approved teacher (iPhone)

- **Lessons**: the 4 lessons; open one and answer a question.
- **Chat**: a message in the country chat; a photo.
- **World map**: your country shows teachers.
- **Documents**: the published documents are listed and can be translated.
- On the Simulator (admin): **People** shows both; **Admin log** shows the approval.

To upload documents yourself again, put your **new** account back on the uploader list
(the old entry went with the old account):
`scripts/add-uploader.sh your@email` in Cloud Shell.

**It worked if:** all of the above work. Otherwise **⏸ STOP** and send Claude what you
saw. [Rollback](#rollback) R2/R3 if it can't be fixed quickly.

### Step 21. Delete an account for real (the second one)

iPhone, signed in as the second account: **Profile → Delete my account** → password →
Delete.

**It worked if:**
- the app returns to Sign in with "Your account has been deleted.";
- in the console, `users`, `accounts` and `pushTokens` no longer have that uid;
- `python3 scripts/clean-start.py` in Cloud Shell lists only you.

Ignore the script's "not signed in with Google" STOP here: email accounts are now
normal.
**Undo:** sign up again with that email if you want to keep a test teacher.

---

## Part F. Merge into main

### Step 22. Merge `feature/map-style` and `feature/accounts` into `main`, push

**Where:** Mac terminal.
**What it does:** `main` becomes what is now live. `main` → `feature/map-style` →
`feature/accounts` is one straight line, so this is a "fast-forward": `main` moves
forward and no merge commits are made. The branches are kept.

```bash
cd ~/VSC/Flutter/APP/my_app
git status                               # clean
git fetch origin
git checkout main
git pull --ff-only
git rev-parse --short HEAD               # write this down: the undo point
git merge --ff-only feature/map-style
git merge --ff-only feature/accounts
git log --oneline -3                     # the newest commit of feature/accounts
git push origin main
```

**It worked if:** both merges say `Fast-forward`, and on GitHub `main` shows the latest
commit of `feature/accounts`. If a merge says `Not possible to fast-forward`,
**⏸ STOP**: `main` changed in the meantime; send Claude the output.

**Undo:** `git push --force-with-lease origin <undo point>:main`, then
`git reset --hard <undo point>` while on `main`.

---

## Rollback

There are no real users yet, so fixing forward is usually quicker. Roll back when the
app can't be used and the cause isn't found within about half an hour. **Steps 2 and 3
made this possible**: keep `~/isp-backup` and the backup bucket.

| | Situation | What to do |
|---|---|---|
| R1 | Before step 9 (nothing deployed) | Undo the console settings from step 4 if you want; delete the backups later. Nothing else changed. |
| R2 | After deploy (9–11), **before** the clean start: the new app or rules don't work | Put back the previous server (below). The old app on old phones works again, since Google sign-in is still on. |
| R3 | After the clean start (13–14) | Bring the old accounts and data back (below), then R2. |
| R4 | Only push doesn't work | Nothing to roll back: the app works without push. Check steps 5–7 and the `onAccountStatusChanged` log, and tell Claude. |
| R5 | The merge (22) | Its own Undo. |

**R2. Put back the previous server** (Cloud Shell, about 10 minutes):

```bash
cd ~/ISP_App
git checkout feature/map-style && git pull --ff-only
$FT deploy --project "$PROJECT" --only functions,firestore:rules,storage,database
```

- When it lists the account functions as "not in your local source code... delete?",
  answer **y**: they belong to the new version only.
- The rules deployed are the `feature/map-style` files, which step 2 showed equal to
  what was live. The index from step 9 stays; it is harmless.
- Optional: remove the 2 roles from step 8 (its Undo).
- Afterwards: `git checkout feature/accounts`.

**It worked if:** `gcloud functions list --regions $REGION` shows only the 9 functions
from step 2, and an old app build signs in with Google again.

**R3. Bring the old accounts and data back** (Cloud Shell), then R2:

```bash
STAMP=$(cat ~/isp-backup/STAMP)
$FT auth:import ~/isp-backup/auth-$STAMP.json --project "$PROJECT"        # same uids
gcloud firestore import "$BACKUP/firestore-$STAMP"                        # a few minutes
gcloud storage cp -r "$BACKUP/storage-$STAMP/*" "gs://$BUCKET/"
$FT database:set / ~/isp-backup/rtdb-$STAMP.json --project "$PROJECT" --force
```

Then turn Google back on (step 14's Undo).

The import writes back every document from the backup, over the current ones, but
doesn't delete documents made after it. Delete those by hand if needed: `accounts/*`,
`adminLog`, `pushTokens`, `config/adminEmails`. The import is billed as one write per
document (cents).

---

## Afterwards

- Keep `~/isp-backup` and the bucket for at least a week. The bucket deletes its files
  after 90 days. Delete `~/isp-backup/auth-*.json` once you're happy: it holds the old
  emails.
- Store the APNs `.p8` file safely. Firebase keeps a copy; you need it again only for a
  new Firebase project.
- Nightly at 03:15 UTC the clean-up removes sign-ups not confirmed within 7 days.
- Before inviting real teachers: the privacy-policy URL and consent wording
  (`lib/config/policy.dart`) need ISP's review.
