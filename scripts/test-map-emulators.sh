#!/bin/bash
# World map: end-to-end tests of the Cloud Functions and security rules in the
# Firebase Emulator Suite (Auth, Firestore, Realtime Database, Storage, Functions), on the
# offline-only project "demo-ispapp". Needs Java 21 (brew install openjdk@21).
#   scripts/test-map-emulators.sh
set -euo pipefail
cd "$(dirname "$0")/.."

# Homebrew's openjdk@21 is not on PATH by default
if [ -d /opt/homebrew/opt/openjdk@21/bin ]; then
  export PATH="/opt/homebrew/opt/openjdk@21/bin:$PATH"
fi
java -version >/dev/null 2>&1 || { echo "Java 21 is needed: brew install openjdk@21"; exit 1; }

firebase emulators:exec --project demo-ispapp --only auth,firestore,database,storage,functions \
  "cd functions && node --test --test-concurrency=1 test-emulator/*.test.js"
