#!/usr/bin/env bash
# Emulator tests (CI): Firebase emulators on the host, the app on an Android
# emulator, the web app in headless Chrome. Project id demo-diwan only.
# Needs: TOOLS (dir with firebase-tools, firebase-admin, playwright), JAVA21_HOME.
set -euo pipefail
repo=$(cd "$(dirname "$0")/../../.." && pwd)
: "${TOOLS:?}" "${JAVA21_HOME:?}"
export NODE_PATH="$TOOLS/node_modules"
export FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 GCLOUD_PROJECT=demo-diwan

work=$(mktemp -d)
cp "$repo/firestore.rules" "$work/firestore.rules"
cat > "$work/firebase.json" <<'JSON'
{"firestore": {"rules": "firestore.rules"}, "emulators": {"firestore": {"host": "127.0.0.1", "port": 8080}, "auth": {"host": "127.0.0.1", "port": 9099}, "ui": {"enabled": false}, "singleProjectMode": true}}
JSON
(cd "$work" && JAVA_HOME="$JAVA21_HOME" PATH="$JAVA21_HOME/bin:$PATH" exec "$TOOLS/node_modules/.bin/firebase" emulators:start --project demo-diwan --only firestore,auth > "$work/emulators.log" 2>&1) &
emulators=$!
web=
cleanup() { [ -z "$web" ] || kill "$web" 2>/dev/null || true; kill "$emulators" 2>/dev/null || true; }
trap cleanup EXIT
for i in $(seq 120); do
  grep -q "All emulators ready" "$work/emulators.log" && break
  sleep 2
done
grep -q "All emulators ready" "$work/emulators.log" || { cat "$work/emulators.log"; exit 1; }
node "$repo/flutter/tool/emulator/seed.js"
# the suspected web payment defect, answered in the log (products 39 and 40 are unused elsewhere)
node "$repo/flutter/tool/emulator/paybug.js"

node "$repo/flutter/tool/emulator/roundtrip.js" > "$work/web.log" 2>&1 &
web=$!
status=0
(cd "$repo/flutter" && flutter test integration_test/emulator_test.dart -d emulator-5554) || status=$?
# on a phone-side failure the web side is still waiting
if [ "$status" != 0 ]; then kill "$web" 2>/dev/null || true; fi
wait "$web" || status=1
web=
echo "----- web side -----"; cat "$work/web.log"
if [ "$status" != 0 ]; then echo "----- emulator log -----"; grep -iE "warn|error|denied" "$work/emulators.log" | tail -40 || true; fi
exit "$status"
