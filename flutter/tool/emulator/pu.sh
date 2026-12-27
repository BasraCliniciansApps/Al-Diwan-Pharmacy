set -euo pipefail
export NODE_PATH="$TOOLS/node_modules" FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 GCLOUD_PROJECT=demo-diwan
node flutter/tool/emulator/seed.js
node flutter/tool/emulator/putest.js
node flutter/tool/emulator/seed.js
node flutter/tool/emulator/bttest.js
