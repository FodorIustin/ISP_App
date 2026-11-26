#!/bin/bash
# World map: starts the local Firebase emulators (Auth, Firestore, Realtime Database,
# Functions) on the offline-only project "demo-ispapp". Stop with Ctrl+C; nothing is
# kept. Then seed: scripts/seed-map-emulators.sh
#
# If emulators from an earlier run are still running (e.g. a terminal that was closed,
# or a run in the background), they are stopped first. Anything else holding one of the
# ports is never stopped: the script says which program it is and exits.
set -euo pipefail
cd "$(dirname "$0")/.."

# Homebrew's openjdk@21 is not on PATH by default
if [ -d /opt/homebrew/opt/openjdk@21/bin ]; then
  export PATH="/opt/homebrew/opt/openjdk@21/bin:$PATH"
fi
java -version >/dev/null 2>&1 || { echo "Java 21 is needed: brew install openjdk@21"; exit 1; }

# the ports in firebase.json, plus the hub and logging ports the emulators always take
PORTS=(9099 8080 9000 5001 4400 4500 9150)

holders() {
  for port in "${PORTS[@]}"; do
    lsof -nP -t -iTCP:"$port" -sTCP:LISTEN 2>/dev/null || true
  done | sort -u
}

is_emulator() { # a Firebase emulator process (CLI, Java emulator, or functions runtime)
  ps -o command= -p "$1" 2>/dev/null |
    grep -qE 'firebase emulators:|firebase-tools/lib/emulator|cloud-firestore-emulator|firebase-database-emulator'
}

busy=$(holders)
if [ -n "$busy" ]; then
  others=""
  for pid in $busy; do
    is_emulator "$pid" || others="$others $pid"
  done
  if [ -n "$others" ]; then
    echo "Can't start: these programs (not Firebase emulators) use an emulator port:"
    for pid in $others; do
      echo "  pid $pid: $(ps -o command= -p "$pid" | cut -c1-100)"
    done
    echo "Close them (or: kill <pid>), then run this script again."
    exit 1
  fi

  echo "Emulators from an earlier run are still running; stopping them first..."
  # the parent "firebase emulators:start" stops its children cleanly on Ctrl+C (SIGINT)
  pkill -INT -f 'firebase emulators:start' 2>/dev/null || true
  for _ in $(seq 1 20); do
    [ -z "$(holders)" ] && break
    sleep 1
  done
  left=$(holders)
  if [ -n "$left" ]; then
    for pid in $left; do is_emulator "$pid" && kill "$pid" 2>/dev/null || true; done
    sleep 2
  fi
  if [ -n "$(holders)" ]; then
    echo "Could not stop them. Still listening:"
    for pid in $(holders); do echo "  pid $pid: $(ps -o command= -p "$pid" | cut -c1-100)"; done
    echo "Stop them with: kill -9 <pid>, then run this script again."
    exit 1
  fi
  echo "Stopped."
fi

exec firebase emulators:start --project demo-ispapp --only auth,firestore,database,functions
