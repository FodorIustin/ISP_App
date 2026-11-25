#!/bin/bash
# World map: starts the local Firebase emulators (Auth, Firestore, Realtime Database,
# Functions) on the offline-only project "demo-ispapp". Stop with Ctrl+C; nothing is
# kept. Then seed: node scripts/seed-map-emulators.js
set -euo pipefail
cd "$(dirname "$0")/.."

# Homebrew's openjdk@21 is not on PATH by default
if [ -d /opt/homebrew/opt/openjdk@21/bin ]; then
  export PATH="/opt/homebrew/opt/openjdk@21/bin:$PATH"
fi
java -version >/dev/null 2>&1 || { echo "Java 21 is needed: brew install openjdk@21"; exit 1; }

exec firebase emulators:start --project demo-ispapp --only auth,firestore,database,functions
