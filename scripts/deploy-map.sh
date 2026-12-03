#!/bin/bash
# Deploys the world map's server side (docs/world-map.md), and nothing else:
#   - Cloud Functions onPresenceChanged, recountMapTeachers, reconcileMapStats,
#     onMapPrivacyWritten, refreshMapCountry (the translation functions are not
#     redeployed)
#   - Firestore rules (firestore.rules: the whole file; only the config wildcard and
#     the map collections changed)
#   - Realtime Database rules (database.rules.json; replaces "locked mode")
# Run in Cloud Shell from the repository folder:   scripts/deploy-map.sh
set -euo pipefail
cd "$(dirname "$0")/.."

PROJECT=ispapp-9f09d
FN_SA="isp-functions@$PROJECT.iam.gserviceaccount.com"
FIREBASE_TOOLS=firebase-tools@15.33.0          # pinned, same as deploy-translation.sh
FUNCTIONS=functions:onPresenceChanged,functions:recountMapTeachers,functions:reconcileMapStats,functions:onMapPrivacyWritten,functions:refreshMapCountry
say() { printf '\n== %s\n' "$*"; }

gcloud config set project "$PROJECT" >/dev/null

say "identity isp-functions (created by deploy-translation.sh)"
gcloud iam service-accounts describe "$FN_SA" >/dev/null
# the map functions are triggered by events (Realtime Database, Firestore) and by
# Cloud Scheduler, both of which call the function as isp-functions. refreshMapCountry
# is called by the app (callable: public invoker, set by firebase deploy, like
# requestTranslation; it checks the sign-in itself), so isp-functions needs nothing for it
gcloud projects add-iam-policy-binding "$PROJECT" --member "serviceAccount:$FN_SA" \
  --role roles/eventarc.eventReceiver --condition None >/dev/null
MAP_SERVICES="onpresencechanged recountmapteachers reconcilemapstats onmapprivacywritten"
if gcloud run services describe onpresencechanged --region us-central1 >/dev/null 2>&1; then
  # already deployed once: may invoke only the 4 map functions (docs/deploy-world-map.md,
  # step 6), never the whole project
  for s in $MAP_SERVICES; do
    gcloud run services add-iam-policy-binding "$s" --region us-central1 \
      --member "serviceAccount:$FN_SA" --role roles/run.invoker >/dev/null
  done
  echo "isp-functions: may receive events; may invoke the 4 map functions only"
else
  # first deploy: the functions don't exist yet, so per-function bindings are impossible;
  # narrow it right after (docs/deploy-world-map.md, step 6)
  gcloud projects add-iam-policy-binding "$PROJECT" --member "serviceAccount:$FN_SA" \
    --role roles/run.invoker --condition None >/dev/null
  echo "isp-functions: may receive events and invoke (project-wide for now: narrow it after this deploy)"
fi

say "function tests"
(cd functions && npm ci --no-audit --no-fund --loglevel=error && npm test --silent)

say "Firebase sign-in"
if ! npx -y "$FIREBASE_TOOLS" projects:list >/dev/null 2>&1; then
  echo "Sign in to the Firebase CLI once (open the link, sign in, paste the code back):"
  npx -y "$FIREBASE_TOOLS" login --no-localhost
fi

say "deploy map functions + Firestore rules + Realtime Database rules (~5 min)"
npx -y "$FIREBASE_TOOLS" deploy --project "$PROJECT" --only "$FUNCTIONS,firestore:rules,database"

say "done. Install the new app build, open the world map, sign in on a second device"
