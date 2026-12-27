#!/usr/bin/env bash
# The cloud is written through ONE door: lib/data/firestore_writer.dart, used by
# the outbox only, which refuses while the selling switch is off.
set -euo pipefail
cd "$(dirname "$0")/.."
src=lib/data/firestore_source.dart
writer=lib/data/firestore_writer.dart
test -f "$src"
test -f "$writer"
fail() { echo "$1"; exit 1; }

others=$(grep -rln "package:cloud_firestore" lib test | grep -vxE "$src|$writer" || true)
[ -z "$others" ] || fail "cloud_firestore imported outside the two files: $others"

# the reading file writes nothing
for word in '.set(' '.update(' '.delete(' '.add(' 'batch(' '.commit(' 'runTransaction' 'FieldValue'; do
  if grep -nF -- "$word" "$src"; then fail "forbidden in $src: $word"; fi
done
# the writer: batches, and ONE transaction for debt payments; never deleting documents
for word in '.add(' 'arrayRemove'; do
  if grep -nF -- "$word" "$writer"; then fail "forbidden in $writer: $word"; fi
done
start=$(grep -n 'Future<PayResult> commitPayment(' "$writer" | cut -d: -f1)
[ -n "$start" ] || fail "commitPayment is missing"
batchpart=$(head -n "$((start - 1))" "$writer")
paypart=$(tail -n +"$start" "$writer")
for word in 'runTransaction' 'arrayUnion' '.update(ref, {'; do
  if grep -nF -- "$word" <<<"$batchpart"; then fail "outside commitPayment: $word"; fi
done
[ "$(grep -c 'runTransaction' <<<"$paypart")" = 1 ] || fail "one transaction"
[ "$(grep -c 'arrayUnion' <<<"$paypart")" = 1 ] || fail "one arrayUnion"
for word in '.set(' 'batch' '.increment(' '.commit(' '.collection('; do
  if grep -nF -- "$word" <<<"$paypart"; then fail "forbidden in commitPayment: $word"; fi
done
grep -q "path = 'pharmacy_invoices/\$invId'" <<<"$paypart" || fail "payments write invoices only"
grep -q 'checkWritePath(path)' <<<"$paypart" || fail "the payment must check its path"
# and nowhere else in the app
if grep -rnE "runTransaction|arrayUnion" lib | grep -v "^$writer:"; then fail "transaction or arrayUnion outside the writer"; fi
if grep -rn "\.commitPayment(" lib | grep -v "^lib/data/outbox.dart"; then fail "payment sent outside the outbox"; fi
if grep -nF -- '.delete(' "$writer" | grep -v 'FieldValue\.delete()'; then fail "forbidden delete in $writer"; fi
grep -q 'checkWritePath(path)' "$writer" || fail "the writer must check every path"

# one construction, in main.dart; nothing else names the writer
others=$(grep -rln "FirestoreWriter\b\|firestore_writer\.dart" lib | grep -vxE "$writer|lib/main.dart" || true)
[ -z "$others" ] || fail "FirestoreWriter referenced outside main.dart: $others"
[ "$(grep -c 'FirestoreWriter()' lib/main.dart)" = 1 ] || fail "main.dart must build the writer once"
# only the outbox commits
if grep -rn "\.commit(\(OutboxOp\|writes\|w)\)" lib | grep -v "^lib/data/outbox.dart"; then fail "commit outside the outbox"; fi
if grep -rn "writer\.commit" lib | grep -v "^lib/data/outbox.dart"; then fail "writer used outside the outbox"; fi

# Firebase Auth: sign in, sign out, the state stream and the signed-in user.
if grep -rn "FirebaseAuth\b\|\b_auth\." lib | grep -v "^lib/data/firebase_source.dart"; then fail "Firebase Auth used outside firebase_source.dart"; fi
if grep -nE "\b_auth\.[a-zA-Z]+" lib/data/firebase_source.dart | grep -vE "_auth\.(authStateChanges|signInWithEmailAndPassword|signOut)\(|_auth\.currentUser\?\.email"; then fail "unexpected auth call"; fi
# No other route to the cloud (REST, functions, storage, realtime database).
if grep -rnE "package:(firebase_storage|cloud_functions|firebase_database|http)/|firestore\.googleapis|identitytoolkit" lib; then fail "another cloud route"; fi
# emulator wiring belongs to the integration tests, the real project never does
if grep -rn "useFirestoreEmulator\|useAuthEmulator" lib; then fail "emulator wiring in lib"; fi
if [ -d integration_test ] && grep -rn "al-d1-pharmacy\|firebaseOptions" integration_test; then fail "integration tests must not name the real project"; fi
if grep -rn "package:cloud_firestore\|Firebase.initializeApp" test; then fail "unit tests must not start Firebase"; fi
echo "write guard ok"
