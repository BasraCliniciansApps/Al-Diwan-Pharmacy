#!/usr/bin/env bash
# The app is read only. Fails if anything could write to the cloud.
set -euo pipefail
cd "$(dirname "$0")/.."
src=lib/data/firestore_source.dart
test -f "$src"
others=$(grep -rln "package:cloud_firestore" lib test | grep -vx "$src" || true)
if [ -n "$others" ]; then echo "cloud_firestore imported outside $src:"; echo "$others"; exit 1; fi
for word in '.set(' '.update(' '.delete(' '.add(' 'batch(' 'runTransaction' 'FieldValue'; do
  if grep -nF -- "$word" "$src"; then echo "forbidden in $src: $word"; exit 1; fi
done
# Firebase Auth: sign in, sign out and the state stream only.
if grep -rn "FirebaseAuth\b\|\b_auth\." lib | grep -v "^lib/data/firebase_source.dart"; then echo "Firebase Auth used outside firebase_source.dart"; exit 1; fi
if grep -nE "\b_auth\.[a-zA-Z]+" lib/data/firebase_source.dart | grep -vE "_auth\.(authStateChanges|signInWithEmailAndPassword|signOut)\("; then echo "unexpected auth call"; exit 1; fi
# No other route to the cloud (REST, functions, storage, realtime database).
if grep -rnE "package:(firebase_storage|cloud_functions|firebase_database|http)/|firestore\.googleapis|identitytoolkit" lib; then exit 1; fi
if grep -rn "package:cloud_firestore\|Firebase.initializeApp" test; then echo "tests must not start Firebase"; exit 1; fi
echo "no-write guard ok"
