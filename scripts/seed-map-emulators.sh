#!/bin/bash
# World map: fills the local emulators (scripts/map-emulators.sh) with test teachers.
set -euo pipefail
cd "$(dirname "$0")/.."

export FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099
export FIRESTORE_EMULATOR_HOST=127.0.0.1:8080
export FIREBASE_DATABASE_EMULATOR_HOST=127.0.0.1:9000
exec node scripts/seed-map-emulators.js
