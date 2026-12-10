#!/bin/bash
# Accounts on the LOCAL EMULATORS only (scripts/map-emulators.sh must be running):
#   scripts/accounts-emulator.sh links                 the "emails" sent so far, with links
#   scripts/accounts-emulator.sh confirm EMAIL         click EMAIL's confirmation link
#   scripts/accounts-emulator.sh reset EMAIL NEWPASS   click EMAIL's reset link, new password
#   scripts/accounts-emulator.sh status EMAIL STATUS   set pending | approved | suspended
#   scripts/accounts-emulator.sh remove EMAIL          delete the account (as a decline does)
# "status" and "remove" are test shortcuts until the admin screens exist (Phase 4).
set -euo pipefail
cd "$(dirname "$0")/.."

export FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099
export FIRESTORE_EMULATOR_HOST=127.0.0.1:8080
exec node scripts/accounts-emulator.js "$@"
