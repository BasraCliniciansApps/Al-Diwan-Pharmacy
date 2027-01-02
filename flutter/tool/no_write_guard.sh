#!/usr/bin/env bash
# The cloud is written through ONE door: lib/data/firestore_writer.dart, used by
# the outbox and, for supplier payments, by supplier_pay.dart and
# list_pay.dart. All refuse while the write switch is off.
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
# the writer: batches, ONE transaction for an invoice edit and ONE for debt
# payments; never deleting documents
for word in '.add(' 'arrayRemove'; do
  if grep -nF -- "$word" "$writer"; then fail "forbidden in $writer: $word"; fi
done
edit=$(grep -n 'Future<void> commitEdit(' "$writer" | cut -d: -f1)
pay=$(grep -n 'Future<PayResult> commitPayment(' "$writer" | cut -d: -f1)
[ -n "$edit" ] || fail "commitEdit is missing"
supplier=$(grep -n 'Future<bool> commitSupplierPay(' "$writer" | cut -d: -f1)
[ -n "$pay" ] || fail "commitPayment is missing"
listpay=$(grep -n 'Future<ListPayOutcome> commitListPay(' "$writer" | cut -d: -f1)
[ -n "$supplier" ] || fail "commitSupplierPay is missing"
[ -n "$listpay" ] || fail "commitListPay is missing"
[ "$supplier" -lt "$listpay" ] || fail "commitSupplierPay comes before commitListPay"
[ "$pay" -lt "$supplier" ] || fail "commitPayment comes before commitSupplierPay"
[ "$edit" -lt "$pay" ] || fail "commitEdit comes before commitPayment"
batchpart=$(head -n "$((edit - 1))" "$writer")
editpart=$(sed -n "${edit},$((pay - 1))p" "$writer")
paypart=$(sed -n "${pay},$((supplier - 1))p" "$writer")
supplierpart=$(sed -n "${supplier},$((listpay - 1))p" "$writer")
purchase=$(grep -n 'Future<void> commitPurchase(' "$writer" | cut -d: -f1)
[ -n "$purchase" ] || fail "commitPurchase is missing"
[ "$listpay" -lt "$purchase" ] || fail "commitListPay comes before commitPurchase"
listpart=$(sed -n "${listpay},$((purchase - 1))p" "$writer")
missed=$(grep -n 'Future<void> commitMissed(' "$writer" | cut -d: -f1)
[ -n "$missed" ] || fail "commitMissed is missing"
[ "$purchase" -lt "$missed" ] || fail "commitPurchase comes before commitMissed"
wipe=$(grep -n 'Future<void> commitInvoiceDelete(' "$writer" | cut -d: -f1)
[ -n "$wipe" ] || fail "commitInvoiceDelete is missing"
[ "$purchase" -lt "$wipe" ] && [ "$wipe" -lt "$missed" ] || fail "commitInvoiceDelete sits between commitPurchase and commitMissed"
listchange=$(grep -n 'Future<void> commitListChange(' "$writer" | cut -d: -f1)
[ -n "$listchange" ] || fail "commitListChange is missing"
[ "$purchase" -lt "$listchange" ] && [ "$listchange" -lt "$wipe" ] || fail "commitListChange sits between commitPurchase and commitInvoiceDelete"
purchasepart=$(sed -n "${purchase},$((listchange - 1))p" "$writer")
listchangepart=$(sed -n "${listchange},$((wipe - 1))p" "$writer")
shared=$(grep -n 'Future<Json> commitShared(' "$writer" | cut -d: -f1)
noround=$(grep -n 'Future<void> commitNoRound(' "$writer" | cut -d: -f1)
[ -n "$shared" ] && [ -n "$noround" ] || fail "commitShared or commitNoRound is missing"
[ "$wipe" -lt "$shared" ] && [ "$shared" -lt "$noround" ] && [ "$noround" -lt "$missed" ] || fail "commitShared and commitNoRound sit before commitMissed"
itemdel=$(grep -n 'Future<void> commitItemDelete(' "$writer" | cut -d: -f1)
[ -n "$itemdel" ] || fail "commitItemDelete is missing"
[ "$wipe" -lt "$itemdel" ] && [ "$itemdel" -lt "$shared" ] || fail "commitItemDelete sits between commitInvoiceDelete and commitShared"
wipepart=$(sed -n "${wipe},$((itemdel - 1))p" "$writer")
itempart=$(sed -n "${itemdel},$((shared - 1))p" "$writer")
sharedpart=$(sed -n "${shared},$((noround - 1))p" "$writer")
expense=$(grep -n 'Future<bool> commitExpense(' "$writer" | cut -d: -f1)
[ -n "$expense" ] || fail "commitExpense is missing"
[ "$noround" -lt "$expense" ] && [ "$expense" -lt "$missed" ] || fail "commitExpense sits between commitNoRound and commitMissed"
countlist=$(grep -n 'Future<void> commitCountList(' "$writer" | cut -d: -f1)
[ -n "$countlist" ] || fail "commitCountList is missing"
[ "$expense" -lt "$countlist" ] && [ "$countlist" -lt "$missed" ] || fail "commitCountList sits between commitExpense and commitMissed"
noroundpart=$(sed -n "${noround},$((expense - 1))p" "$writer")
expensepart=$(sed -n "${expense},$((countlist - 1))p" "$writer")
countdel=$(grep -n 'Future<void> commitCountDelete(' "$writer" | cut -d: -f1)
[ -n "$countdel" ] || fail "commitCountDelete is missing"
[ "$countlist" -lt "$countdel" ] && [ "$countdel" -lt "$missed" ] || fail "commitCountDelete sits between commitCountList and commitMissed"
countpart=$(sed -n "${countlist},$((countdel - 1))p" "$writer")
snap=$(grep -n 'Future<void> commitSnap(' "$writer" | cut -d: -f1)
snapdel=$(grep -n 'Future<void> commitSnapDelete(' "$writer" | cut -d: -f1)
[ -n "$snap" ] && [ -n "$snapdel" ] || fail "commitSnap or commitSnapDelete is missing"
[ "$countdel" -lt "$snap" ] && [ "$snap" -lt "$snapdel" ] && [ "$snapdel" -lt "$missed" ] || fail "the snapshots sit between commitCountDelete and commitMissed"
countdelpart=$(sed -n "${countdel},$((snap - 1))p" "$writer")
snappart=$(sed -n "${snap},$((snapdel - 1))p" "$writer")
follow=$(grep -n 'Future<bool> commitFollowup(' "$writer" | cut -d: -f1)
[ -n "$follow" ] || fail "commitFollowup is missing"
[ "$snapdel" -lt "$follow" ] && [ "$follow" -lt "$missed" ] || fail "the follow-ups sit between commitSnapDelete and commitMissed"
doctor=$(grep -n 'Future<void> commitDoctorPage(' "$writer" | cut -d: -f1)
[ -n "$doctor" ] || fail "commitDoctorPage is missing"
[ "$follow" -lt "$doctor" ] && [ "$doctor" -lt "$missed" ] || fail "the doctors' pages sit between commitFollowup and commitMissed"
followpart=$(sed -n "${follow},$((doctor - 1))p" "$writer")
doctorpart=$(sed -n "${doctor},$((missed - 1))p" "$writer")
# the doctors' pages: one shared transaction, four checked writes, these paths only
[ "$(grep -o 'runTransaction' <<<"$doctorpart" | wc -l)" = 1 ] || fail "one transaction for the doctors' pages"
for check in 'checkDoctorPage(by, tok, doc);' 'checkDoctorDelete(by, tok);' 'checkDoctorDelete(by, tok, key);' 'checkDoctorRequest(by, id);'; do
  grep -qF "$check" <<<"$doctorpart" || fail "a doctors' page write is unchecked: $check"
done
[ "$(grep -c "_db\.doc(" <<<"$doctorpart")" = 4 ] || fail "four documents in the doctors' pages"
for doc in "doc('doctor_pages/\$tok')" "doc('doctor_pages/\$tok/misses/\$key')" "doc('pharmacy_search_misses/\$id')"; do
  grep -qF "$doc" <<<"$doctorpart" || fail "the doctors' pages name $doc"
done
for word in 'arrayUnion' '.update(' 'batch' '.increment(' '.commit(' '.collection(' 'SetOptions'; do
  if grep -nF -- "$word" <<<"$doctorpart"; then fail "forbidden in the doctors' pages: $word"; fi
done
wanted=$(grep -n 'Future<bool> commitWanted(' "$writer" | cut -d: -f1)
[ -n "$wanted" ] || fail "commitWanted is missing"
[ "$snapdel" -lt "$wanted" ] && [ "$wanted" -lt "$follow" ] || fail "the request changes sit between commitSnapDelete and commitFollowup"
wantedpart=$(sed -n "${wanted},$((follow - 1))p" "$writer")
snapdelpart=$(sed -n "${snapdel},$((wanted - 1))p" "$writer")
missedpart=$(tail -n +"$missed" "$writer")
for word in 'runTransaction' 'arrayUnion' '.update(ref, {' 't.set(' 't.update('; do
  if grep -nF -- "$word" <<<"$batchpart"; then fail "outside the transactions: $word"; fi
done
# the edit: one transaction that writes what its plan says, path checked
[ "$(grep -o 'runTransaction' <<<"$editpart" | wc -l)" = 1 ] || fail "one transaction in commitEdit"
for word in 'arrayUnion' '.delete(' 'batch' '.increment(' '.commit(' '.collection(' '.update(ref, {'; do
  if grep -nF -- "$word" <<<"$editpart"; then fail "forbidden in commitEdit: $word"; fi
done
grep -q 'checkWritePath(path)' <<<"$editpart" || fail "the edit must check its paths"
[ "$(grep -c 'Future<' <<<"$editpart")" = 1 ] || fail "nothing else between the two transactions"
[ "$(grep -o 'runTransaction' <<<"$paypart" | wc -l)" = 1 ] || fail "one transaction"
[ "$(grep -c 'arrayUnion' <<<"$paypart")" = 1 ] || fail "one arrayUnion"
for word in '.set(' 'batch' '.increment(' '.commit(' '.collection('; do
  if grep -nF -- "$word" <<<"$paypart"; then fail "forbidden in commitPayment: $word"; fi
done
grep -q "path = 'pharmacy_invoices/\$invId'" <<<"$paypart" || fail "payments write invoices only"
grep -q 'checkWritePath(path)' <<<"$paypart" || fail "the payment must check its path"
[ "$(grep -c 'Future<' <<<"$paypart")" = 1 ] || fail "nothing else between the last two transactions"
# the supplier payment: one transaction that creates ONE new ledger document
[ "$(grep -o 'runTransaction' <<<"$supplierpart" | wc -l)" = 1 ] || fail "one transaction in commitSupplierPay"
[ "$(grep -o 't\.set(' <<<"$supplierpart" | wc -l)" = 1 ] || fail "one create"
grep -q 'checkSupplierPay(by, pay);' <<<"$supplierpart" || fail "the supplier payment must be checked"
grep -qF "doc('pharmacy_ledger/\${pay['id']}')" <<<"$supplierpart" || fail "supplier payments write the ledger only"
grep -qF 'if ((await t.get(ref)).exists) return false;' <<<"$supplierpart" || fail "create only if absent"
for word in 'arrayUnion' '.update(' '.delete(' 'batch' '.increment(' '.commit(' '.collection(' 'SetOptions'; do
  if grep -nF -- "$word" <<<"$supplierpart"; then fail "forbidden in commitSupplierPay: $word"; fi
done
[ "$(grep -c 'pharmacy_ledger' "$writer")" = 1 ] || fail "the ledger is named once in the writer"
[ "$(grep -c 'Future<' <<<"$supplierpart")" = 1 ] || fail "nothing else between the last transactions"
# payments on purchase lists: one transaction that only updates four fields
[ "$(grep -o 'runTransaction' <<<"$listpart" | wc -l)" = 1 ] || fail "one transaction in commitListPay"
[ "$(grep -o 't\.update(' <<<"$listpart" | wc -l)" = 1 ] || fail "one update in commitListPay"
[ "$(grep -c 'arrayUnion' <<<"$listpart")" = 1 ] || fail "one arrayUnion in commitListPay"
grep -q 'checkListPay(by, pay);' <<<"$listpart" || fail "the list payment must be checked"
grep -q 'listPayDecision(docs, pay, linked)' <<<"$listpart" || fail "the list payment is decided on the server copies"
fields=$(sed -n '/t\.update(/,/});/p' <<<"$listpart" | grep -oE "^ *'[A-Za-z_]+':" | tr -d " ':" | tr '\n' ' ')
[ "$fields" = "payments paid _u _su " ] || fail "a list payment changes paid, payments, _u, _su only: $fields"
for word in 't.set(' '.set(' '.delete(' 'batch' '.increment(' '.commit(' '.collection(' 'SetOptions'; do
  if grep -nF -- "$word" <<<"$listpart"; then fail "forbidden in commitListPay: $word"; fi
done
[ "$(grep -c 'pharmacy_purchases' "$writer")" = 1 ] || fail "purchases are named once in the writer"
# a new purchase list: one transaction, every write checked, nothing deleted
[ "$(grep -o 'runTransaction' <<<"$purchasepart" | wc -l)" = 1 ] || fail "one transaction in commitPurchase"
grep -q 'checkPurchaseWrites(by, reads, writes);' <<<"$purchasepart" || fail "a new list must be checked"
for word in 'arrayUnion' '.delete(' 'batch' '.increment(' '.commit(' '.collection(' '.update(ref, {'; do
  if grep -nF -- "$word" <<<"$purchasepart"; then fail "forbidden in commitPurchase: $word"; fi
done
[ "$(grep -c 'Future<' <<<"$purchasepart")" = 1 ] || fail "nothing else between the last transactions"
# a saved list changed from «الفواتير» (its fields, its cancel, its lines to
# the stock, its deletion): one transaction, every write checked
[ "$(grep -o 'runTransaction' <<<"$listchangepart" | wc -l)" = 1 ] || fail "one transaction in commitListChange"
grep -q 'checkListChange(by, listId, writes);' <<<"$listchangepart" || fail "a list change must be checked"
for word in 'arrayUnion' 'batch' '.increment(' '.commit(' '.collection(' '.update(ref, {' 'pharmacy_'; do
  if grep -nF -- "$word" <<<"$listchangepart"; then fail "forbidden in commitListChange: $word"; fi
done
[ "$(grep -c 'Future<' <<<"$listchangepart")" = 1 ] || fail "nothing else between the last transactions"
# «حذف نهائي»: one transaction; marks four fields of a checked invoice and keeps a copy
[ "$(grep -o 'runTransaction' <<<"$wipepart" | wc -l)" = 1 ] || fail "one transaction in commitInvoiceDelete"
[ "$(grep -o 't\.update(' <<<"$wipepart" | wc -l)" = 1 ] || fail "one update in commitInvoiceDelete"
[ "$(grep -o 't\.set(' <<<"$wipepart" | wc -l)" = 1 ] || fail "one trash copy"
grep -q 'checkInvoiceDelete(by, ' <<<"$wipepart" || fail "the deletion must be checked"
grep -qF "doc('pharmacy_invoices/\$invId')" <<<"$wipepart" || fail "deletion marks invoices only"
grep -qF "doc('pharmacy_trash/invoice_\$invId')" <<<"$wipepart" || fail "the copy goes to the trash only"
wipefields=$(grep 't\.update(' <<<"$wipepart" | grep -oE "'[A-Za-z_]+':" | tr -d "':" | tr '\n' ' ')
[ "$wipefields" = "deleted deletedAt deletedBy _u _su " ] || fail "a deletion changes the deletion marks only: $wipefields"
for word in 'arrayUnion' '.delete(' 'batch' '.increment(' '.commit(' '.collection(' 'SetOptions'; do
  if grep -nF -- "$word" <<<"$wipepart"; then fail "forbidden in commitInvoiceDelete: $word"; fi
done
[ "$(grep -c 'pharmacy_trash' "$writer")" = 2 ] || fail "the trash is named twice in the writer (an invoice, an item)"
[ "$(grep -c 'pharmacy_trash' <<<"$wipepart")" = 1 ] || fail "one trash path in commitInvoiceDelete"
[ "$(grep -c 'Future<' <<<"$wipepart")" = 1 ] || fail "nothing else between the last transactions"
if grep -rn "\.commitInvoiceDelete(" lib | grep -v "^lib/data/invoice_delete.dart\|^lib/data/write_queue.dart"; then fail "deletion sent elsewhere"; fi
# «حذف الصنف»: one transaction that reads the item, checks the plan, keeps a
# copy, a tombstone and a log line, then deletes its two (three) documents
[ "$(grep -o 'runTransaction' <<<"$itempart" | wc -l)" = 1 ] || fail "one transaction in commitItemDelete"
grep -q 'checkItemDelete(by, pid, entry, log, logId, cost: withCost);' <<<"$itempart" || fail "the item deletion must be checked"
for doc in "doc('pharmacy_products/\$pid')" "doc('pharmacy_stock/\$pid')" "doc('pharmacy_cost/\$pid')" "doc('pharmacy_trash/\$pid')" "doc('pharmacy_tomb/\$pid')" "doc('pharmacy_log/\$logId')"; do
  [ "$(grep -cF "$doc" <<<"$itempart")" = 1 ] || fail "commitItemDelete names $doc once"
done
[ "$(grep -c "_db\.doc(" <<<"$itempart")" = 6 ] || fail "commitItemDelete writes six documents at most"
[ "$(grep -o 't\.set(' <<<"$itempart" | wc -l)" = 3 ] || fail "a copy, a tombstone and a log line"
itemsets=$(grep -oE 't\.set\([a-z]+,' <<<"$itempart" | tr '\n' ' ')
[ "$itemsets" = "t.set(bin, t.set(tomb, t.set(line, " ] || fail "commitItemDelete creates the copy, the tombstone and the log line only: $itemsets"
itemdels=$(grep -oE 't\.delete\([a-z]+\)' <<<"$itempart" | tr '\n' ' ')
[ "$itemdels" = "t.delete(pub) t.delete(stock) t.delete(cost) " ] || fail "commitItemDelete deletes the item's own documents only: $itemdels"
grep -qF 'if (withCost) t.delete(cost);' <<<"$itempart" || fail "the cost goes only with the manager"
grep -qF 'final withCost = by.owner && (await t.get(cost)).exists;' <<<"$itempart" || fail "the cost is the manager's"
for word in 'arrayUnion' '.update(' 'batch' '.increment(' '.commit(' '.collection(' 'SetOptions'; do
  if grep -nF -- "$word" <<<"$itempart"; then fail "forbidden in commitItemDelete: $word"; fi
done
[ "$(grep -c 'Future<' <<<"$itempart")" = 1 ] || fail "nothing else between the last transactions"
[ "$(grep -c 'pharmacy_tomb' "$writer")" = 1 ] || fail "the tombstones are named once in the writer"
if grep -rn "\.commitItemDelete(" lib | grep -v "^lib/data/item_delete.dart\\|^lib/data/write_queue.dart"; then fail "item deletion sent elsewhere"; fi
# the shared settings: one transaction that replaces one checked map of one document
[ "$(grep -o 'runTransaction' <<<"$sharedpart" | wc -l)" = 1 ] || fail "one transaction in commitShared"
grep -q 'checkShared(by, field, changes);' <<<"$sharedpart" || fail "the setting must be checked"
grep -qF "doc('pharmacy/metadata')" <<<"$sharedpart" || fail "settings write pharmacy/metadata only"
grep -qF 't.set(ref, {field: out}, SetOptions(mergeFields: [field]));' <<<"$sharedpart" || fail "one map is merged, nothing else"
[ "$(grep -o '\.set(' <<<"$sharedpart" | wc -l)" = 1 ] || fail "one write in commitShared"
# «تسوية السعر» exclusion: one update of three named fields of one existing item
[ "$(grep -o 'runTransaction' <<<"$noroundpart" | wc -l)" = 1 ] || fail "one transaction in commitNoRound"
grep -q 'checkNoRound(by, pid);' <<<"$noroundpart" || fail "the exclusion must be checked"
grep -qF "doc('pharmacy_products/\$pid')" <<<"$noroundpart" || fail "the exclusion marks one item"
[ "$(grep -o '\.update(' <<<"$noroundpart" | wc -l)" = 1 ] || fail "one update in commitNoRound"
noroundfields=$(grep 't\.update(' <<<"$noroundpart" | grep -oE "'[A-Za-z_]+':" | tr -d "':" | tr '\n' ' ')
[ "$noroundfields" = "noRound mt _su " ] || fail "the exclusion changes its mark only: $noroundfields"
for word in 'arrayUnion' '.delete()' 'batch' '.increment(' '.commit(' '.collection(' '.set('; do
  if grep -nF -- "$word" <<<"$noroundpart" | grep -v 'FieldValue\.delete()'; then fail "forbidden in commitNoRound: $word"; fi
done
for word in 'arrayUnion' '.update(' '.delete(' 'batch' '.increment(' '.commit(' '.collection('; do
  if grep -nF -- "$word" <<<"$sharedpart"; then fail "forbidden in commitShared: $word"; fi
done
[ "$(grep -c "pharmacy/metadata" "$writer")" = 1 ] || fail "the settings are named once in the writer"
if grep -rnE "\.(commitShared|commitNoRound)\(" lib | grep -v "^lib/data/shared_edits.dart\|^lib/data/write_queue.dart"; then fail "settings sent elsewhere"; fi
# «المصروفات»: one transaction, one checked record of pharmacy_expenses
[ "$(grep -o 'runTransaction' <<<"$expensepart" | wc -l)" = 1 ] || fail "one transaction in commitExpense"
grep -q 'checkExpense(by, expense);' <<<"$expensepart" || fail "the expense must be checked"
grep -qF "doc('pharmacy_expenses/\${expense['id']}')" <<<"$expensepart" || fail "expenses write pharmacy_expenses only"
[ "$(grep -c "_db\.doc(" <<<"$expensepart")" = 1 ] || fail "one document in commitExpense"
grep -qF "if (done) t.set(ref, {...expense, '_su': FieldValue.serverTimestamp()}, SetOptions(merge: true));" <<<"$expensepart" || fail "the checked record is merged, nothing else"
[ "$(grep -o '\.set(' <<<"$expensepart" | wc -l)" = 1 ] || fail "one write in commitExpense"
for word in 'arrayUnion' '.update(' '.delete(' 'batch' '.increment(' '.commit(' '.collection('; do
  if grep -nF -- "$word" <<<"$expensepart"; then fail "forbidden in commitExpense: $word"; fi
done
[ "$(grep -c 'pharmacy_expenses' "$writer")" = 1 ] || fail "expenses are named once in the writer"
[ "$(grep -c 'Future<' <<<"$expensepart")" = 1 ] || fail "nothing else between the last transactions"
if grep -rn "\.commitExpense(" lib | grep -v "^lib/data/expense_write.dart\|^lib/data/write_queue.dart"; then fail "expense sent elsewhere"; fi
# «المتابعات»: one checked record of pharmacy_followups saved whole, or deleted
[ "$(grep -o 'runTransaction' <<<"$followpart" | wc -l)" = 2 ] || fail "one transaction each in commitFollowup and deleteFollowup"
grep -q 'checkFollowup(by, doc);' <<<"$followpart" || fail "the follow-up must be checked"
grep -q 'checkFollowupDelete(by, id);' <<<"$followpart" || fail "the deletion must be checked"
grep -qF "if (done) t.set(ref, {...doc, '_su': FieldValue.serverTimestamp()});" <<<"$followpart" || fail "the checked follow-up is saved, nothing else"
[ "$(grep -o '\.set(' <<<"$followpart" | wc -l)" = 1 ] || fail "one write in commitFollowup"
[ "$(grep -o '\.delete(' <<<"$followpart" | wc -l)" = 1 ] || fail "one deletion in deleteFollowup"
grep -qF "t.delete(_db.doc('pharmacy_followups/\$id'))" <<<"$followpart" || fail "the deletion is of a follow-up only"
[ "$(grep -o "_db\.doc(" <<<"$followpart" | wc -l)" = 2 ] || fail "one document each for the follow-ups"
[ "$(grep -o 'pharmacy_[a-z]*' <<<"$followpart" | sort -u)" = 'pharmacy_followups' ] || fail "follow-ups write pharmacy_followups only"
for word in 'arrayUnion' '.update(' 'batch' '.increment(' '.commit(' '.collection(' 'SetOptions'; do
  if grep -nF -- "$word" <<<"$followpart"; then fail "forbidden in the follow-ups: $word"; fi
done
[ "$(grep -c 'Future<' <<<"$followpart")" = 2 ] || fail "nothing else between the last transactions"
if grep -rnE "\.(commitFollowup|deleteFollowup)\(" lib | grep -v "^lib/data/follow_store.dart\|^lib/data/write_queue.dart"; then fail "follow-ups sent elsewhere"; fi
# «الجرد»: one transaction, one checked list of pharmacy_counts, merged with
# the server's copy; never deleted
[ "$(grep -o 'runTransaction' <<<"$countpart" | wc -l)" = 1 ] || fail "one transaction in commitCountList"
grep -q 'checkCountList(by, list);' <<<"$countpart" || fail "the count list must be checked"
grep -qF "doc('pharmacy_counts/\${list['id']}')" <<<"$countpart" || fail "count lists write pharmacy_counts only"
[ "$(grep -c "_db\.doc(" <<<"$countpart")" = 1 ] || fail "one document in commitCountList"
grep -qF 'if (old == null && !create) return;' <<<"$countpart" || fail "a deleted list is not made again"
[ "$(grep -o '\.set(' <<<"$countpart" | wc -l)" = 1 ] || fail "one write in commitCountList"
for word in 'arrayUnion' '.update(' '.delete(' 'batch' '.increment(' '.commit(' '.collection('; do
  if grep -nF -- "$word" <<<"$countpart"; then fail "forbidden in commitCountList: $word"; fi
done
[ "$(grep -c 'pharmacy_counts' "$writer")" = 2 ] || fail "count lists are named twice in the writer (save, delete)"
[ "$(grep -c 'Future<' <<<"$countpart")" = 1 ] || fail "nothing else between the last transactions"
if grep -rn "\.commitCountList(" lib | grep -v "^lib/data/count_store.dart\|^lib/data/write_queue.dart"; then fail "count list sent elsewhere"; fi
# «حذف القائمة» (web count.js cnSettings): one checked count list, nothing else
[ "$(grep -o 'runTransaction' <<<"$countdelpart" | wc -l)" = 1 ] || fail "one transaction in commitCountDelete"
grep -q 'checkCountDelete(by, id);' <<<"$countdelpart" || fail "the list deletion must be checked"
grep -qF "doc('pharmacy_counts/\$id')" <<<"$countdelpart" || fail "the list deletion deletes a count list only"
[ "$(grep -c "_db\.doc(" <<<"$countdelpart")" = 1 ] || fail "one document in commitCountDelete"
[ "$(grep -o 't\.delete(gone);' <<<"$countdelpart" | wc -l)" = 1 ] || fail "one deletion in commitCountDelete"
[ "$(grep -c 't\.delete(gone);' "$writer")" = 1 ] || fail "a count list is deleted in commitCountDelete only"
for word in 'arrayUnion' '.set(' '.update(' 'batch' '.increment(' '.commit(' '.collection('; do
  if grep -nF -- "$word" <<<"$countdelpart"; then fail "forbidden in commitCountDelete: $word"; fi
done
[ "$(grep -c 'Future<' <<<"$countdelpart")" = 1 ] || fail "nothing else between the last transactions"
if grep -rn "\.commitCountDelete(" lib | grep -v "^lib/data/count_store.dart\|^lib/data/write_queue.dart"; then fail "list deletion sent elsewhere"; fi
# «لقطات المخزن» (web count.js cnSnapTake, cnSnapDel): one new snapshot, never
# written over; one deleted by its checked id
[ "$(grep -o 'runTransaction' <<<"$snappart" | wc -l)" = 1 ] || fail "one transaction in commitSnap"
grep -q 'checkSnap(by, snap);' <<<"$snappart" || fail "the snapshot must be checked"
grep -qF "doc('pharmacy_snaps/\${snap['id']}')" <<<"$snappart" || fail "snapshots write pharmacy_snaps only"
grep -qF 'if (!(await t.get(kept)).exists) t.set(kept, snap);' <<<"$snappart" || fail "a snapshot is created only if absent"
[ "$(grep -o '\.set(' <<<"$snappart" | wc -l)" = 1 ] || fail "one write in commitSnap"
[ "$(grep -o 'runTransaction' <<<"$snapdelpart" | wc -l)" = 1 ] || fail "one transaction in commitSnapDelete"
grep -q 'checkSnapDelete(by, id);' <<<"$snapdelpart" || fail "the snapshot deletion must be checked"
grep -qF "doc('pharmacy_snaps/\$id')" <<<"$snapdelpart" || fail "the snapshot deletion deletes a snapshot only"
[ "$(grep -o 't\.delete(old);' <<<"$snapdelpart" | wc -l)" = 1 ] || fail "one deletion in commitSnapDelete"
[ "$(grep -c 't\.delete(old);' "$writer")" = 1 ] || fail "a snapshot is deleted in commitSnapDelete only"
for part in "$snappart" "$snapdelpart"; do
  [ "$(grep -c "_db\.doc(" <<<"$part")" = 1 ] || fail "one document in a snapshot write"
  [ "$(grep -c 'Future<' <<<"$part")" = 1 ] || fail "nothing else between the last transactions"
  for word in 'arrayUnion' '.update(' 'batch' '.increment(' '.commit(' '.collection(' 'SetOptions'; do
    if grep -nF -- "$word" <<<"$part"; then fail "forbidden in a snapshot write: $word"; fi
  done
done
if grep -nF -- '.delete(' <<<"$snappart"; then fail "forbidden delete in commitSnap"; fi
if grep -nF -- '.set(' <<<"$snapdelpart"; then fail "forbidden set in commitSnapDelete"; fi
[ "$(grep -c 'pharmacy_snaps' "$writer")" = 2 ] || fail "snapshots are named twice in the writer (keep, delete)"
if grep -rnE "\.commitSnap(Delete)?\(" lib | grep -v "^lib/data/count_store.dart\|^lib/data/write_queue.dart"; then fail "snapshot sent elsewhere"; fi
# «المطلوبة»: a checked change of a request already there (never a new one), or its deletion
[ "$(grep -o 'runTransaction' <<<"$wantedpart" | wc -l)" = 2 ] || fail "one transaction each in commitWanted and deleteWanted"
grep -q 'checkWantedUpdate(by, request);' <<<"$wantedpart" || fail "the change must be checked"
grep -q 'checkWantedDelete(by, id);' <<<"$wantedpart" || fail "the deletion must be checked"
grep -qF "final done = now.exists && str(now.data()?['_u']).compareTo(str(request['_u'])) <= 0;" <<<"$wantedpart" || fail "only a request already there is changed"
grep -qF "if (done) t.set(ref, {...request, '_su': FieldValue.serverTimestamp()});" <<<"$wantedpart" || fail "the checked change is saved, nothing else"
[ "$(grep -o '\.set(' <<<"$wantedpart" | wc -l)" = 1 ] || fail "one write in commitWanted"
[ "$(grep -o '\.delete(' <<<"$wantedpart" | wc -l)" = 1 ] || fail "one deletion in deleteWanted"
grep -qF "t.delete(_db.doc('pharmacy_missed/\$id'))" <<<"$wantedpart" || fail "the deletion is of a request only"
[ "$(grep -o "_db\.doc(" <<<"$wantedpart" | wc -l)" = 2 ] || fail "one document each for the request changes"
[ "$(grep -o 'pharmacy_[a-z]*' <<<"$wantedpart" | sort -u)" = 'pharmacy_missed' ] || fail "request changes write pharmacy_missed only"
[ "$(grep -c 'Future<' <<<"$wantedpart")" = 2 ] || fail "nothing else between the request changes and the follow-ups"
if grep -rnE "\.(commitWanted|deleteWanted)\(" lib | grep -v "^lib/data/wanted_store.dart\|^lib/data/write_queue.dart"; then fail "request changes sent elsewhere"; fi

# «لم تجد المادة؟»: one new document of pharmacy_missed, never an update
[ "$(grep -o 'runTransaction' <<<"$missedpart" | wc -l)" = 1 ] || fail "one transaction in commitMissed"
grep -q 'checkMissed(by, request);' <<<"$missedpart" || fail "the request must be checked"
grep -qF "doc('pharmacy_missed/\${request['id']}')" <<<"$missedpart" || fail "requests write pharmacy_missed only"
grep -qF 'if (!(await t.get(ref)).exists) t.set(ref, data);' <<<"$missedpart" || fail "create only if absent"
[ "$(grep -o 't\.set(\| ref\.set(' <<<"$missedpart" | wc -l)" = 2 ] || fail "two creates in commitMissed"
for word in 'arrayUnion' '.update(' '.delete(' 'batch' '.increment(' '.commit(' '.collection(' 'SetOptions'; do
  if grep -nF -- "$word" <<<"$missedpart"; then fail "forbidden in commitMissed: $word"; fi
done
[ "$(grep -c 'pharmacy_missed' "$writer")" = 3 ] || fail "requests: created here, changed and deleted above"
[ "$(grep -c 'Future<' <<<"$missedpart")" = 1 ] || fail "nothing after commitMissed"
if grep -rn "\.commitMissed(" lib | grep -v "^lib/data/missed.dart\|^lib/data/write_queue.dart"; then fail "request sent elsewhere"; fi
if grep -rn "\.commitPurchase(" lib | grep -v "^lib/data/outbox.dart\|^lib/data/write_queue.dart"; then fail "purchase sent elsewhere"; fi
if grep -rn "\.commitListPay(" lib | grep -v "^lib/data/list_pay.dart\|^lib/data/write_queue.dart"; then fail "list payment sent elsewhere"; fi
if grep -rn "\.commitSupplierPay(" lib | grep -v "^lib/data/supplier_pay.dart\|^lib/data/write_queue.dart"; then fail "supplier payment sent elsewhere"; fi
# and nowhere else in the app
if grep -rnE "runTransaction|arrayUnion" lib | grep -v "^$writer:"; then fail "transaction or arrayUnion outside the writer"; fi
if grep -rn "\.commitPayment(" lib | grep -v "^lib/data/outbox.dart\|^lib/data/write_queue.dart"; then fail "payment sent outside the outbox"; fi
if grep -rn "\.commitEdit(" lib | grep -v "^lib/data/outbox.dart\|^lib/data/write_queue.dart"; then fail "edit sent outside the outbox"; fi
# documents are never deleted, but for a count list (above), a cancelled purchase list deleted for
# good from «الفواتير» (puDeletePermanently), whose path checkListChange holds
# the three deletions of the doctors' pages (their paths are held above)
[ "$(grep -c '_doctor((t) => t\.delete(' "$writer")" = 3 ] || fail "three deletions in the doctors' pages"
[ "$(grep -c '_doctor((t) => t\.delete(' <<<"$doctorpart")" = 3 ] || fail "a doctors' deletion outside its section"
if grep -rnE "\.(commitDoctorPage|deleteDoctorPage|deleteDoctorMiss|deleteDoctorRequest)\(" lib | grep -v "^lib/data/doc_store.dart\|^lib/data/write_queue.dart"; then fail "a doctors' page write sent elsewhere"; fi
dels=$(grep -nF -- '.delete(' "$writer" | grep -v 'FieldValue\.delete()' | grep -vF '_doctor((t) => t.delete(' | grep -vF 't.delete(gone);' | grep -vF 't.delete(old);' | grep -vF "t.delete(_db.doc('pharmacy_followups/" | grep -vF "t.delete(_db.doc('pharmacy_missed/" | grep -vE "^[0-9]+: +(if \(withCost\) )?t\.delete\((pub|stock|cost)\);$" || true)
[ "$(grep -cE "^ +(if \(withCost\) )?t\.delete\((pub|stock|cost)\);$" "$writer")" = 3 ] || fail "the item's three deletions, in commitItemDelete only"
for n in $(grep -nE "^ +(if \(withCost\) )?t\.delete\((pub|stock|cost)\);$" "$writer" | cut -d: -f1); do
  [ "$n" -gt "$itemdel" ] && [ "$n" -lt "$shared" ] || fail "an item deletion outside commitItemDelete (line $n)"
done
[ "$(grep -c . <<<"$dels")" -le 1 ] || fail "forbidden delete in $writer: $dels"
if [ -n "$dels" ]; then
  n=$(cut -d: -f1 <<<"$dels")
  [ "$n" -gt "$listchange" ] && [ "$n" -lt "$wipe" ] && grep -q 't\.delete(ref);' <<<"$dels" || fail "forbidden delete in $writer: $dels"
fi
grep -q 'checkWritePath(path)' "$writer" || fail "the writer must check every path"

# one construction, in boot.dart; nothing else names the writer
others=$(grep -rln "FirestoreWriter\b\|firestore_writer\.dart" lib | grep -vxE "$writer|lib/boot.dart" || true)
[ -z "$others" ] || fail "FirestoreWriter referenced outside boot.dart: $others"
[ "$(grep -c 'FirestoreWriter()' lib/boot.dart)" = 1 ] || fail "boot.dart must build the writer once"
# only the outbox commits
if grep -rn "\.commit(\(OutboxOp\|writes\|w)\)" lib | grep -v "^lib/data/outbox.dart\|^lib/data/write_queue.dart"; then fail "commit outside the outbox"; fi
if grep -rn "writer\.commit" lib | grep -v "^lib/data/outbox.dart" | grep -v "^lib/data/doc_store.dart:.*writer\.commitDoctorPage(" | grep -v "^lib/data/supplier_pay.dart:.*writer\.commitSupplierPay(" | grep -v "^lib/data/list_pay.dart:.*writer\.commitListPay(" | grep -v "^lib/data/follow_store.dart:.*writer\.commitFollowup(" | grep -v "^lib/data/missed.dart:.*writer\.commitMissed(" | grep -v "^lib/data/wanted_store.dart:.*writer\.commitWanted(" | grep -v "^lib/data/expense_write.dart:.*writer\.commitExpense(" | grep -v "^lib/data/count_store.dart:.*writer\.commitCount\(List\|Delete\)(" | grep -v "^lib/data/count_store.dart:.*writer\.commitSnap\(Delete\)\?(" | grep -v "^lib/data/invoice_delete.dart:.*writer\.commitInvoiceDelete(" | grep -v "^lib/data/item_delete.dart:.*writer\.commitItemDelete(" | grep -v "^lib/data/shared_edits.dart:.*writer\.commit\(Shared\|NoRound\)("; then fail "writer used outside the outbox"; fi

# Firebase Auth: sign in, sign out, the state stream and the signed-in user.
if grep -rn "FirebaseAuth\b\|\b_auth\." lib | grep -v "^lib/data/firebase_source.dart"; then fail "Firebase Auth used outside firebase_source.dart"; fi
if grep -nE "\b_auth\.[a-zA-Z]+" lib/data/firebase_source.dart | grep -vE "_auth\.(authStateChanges|signInWithEmailAndPassword|signOut)\(|_auth\.currentUser\?\.email"; then fail "unexpected auth call"; fi
# No other route to the cloud (REST, functions, storage, realtime database).
if grep -rnE "package:(firebase_storage|cloud_functions|firebase_database|http)/|firestore\.googleapis|identitytoolkit" lib; then fail "another cloud route"; fi
# The pictures: downloaded by image_store.dart (GET); a new one sent by
# image_upload.dart to the web's own picture folder on GitHub (one PUT of one
# new images/med_<time>.jpg); «تعبئة سريعة» asks OpenAI from openai.dart. No
# other network use in the app.
if grep -rnE "HttpClient|openUrl\(|Socket\b|RawSocket|WebSocket" lib | grep -vE "^lib/data/(image_store|image_upload|openai)\.dart:"; then fail "network outside the three files"; fi
# openai.dart: one POST, to OpenAI's chat address alone, the key never in it
ai=lib/data/openai.dart
[ "$(grep -c 'openUrl(' "$ai")" = 1 ] || fail "one request in openai.dart"
grep -qF "await http.openUrl('POST', uri);" "$ai" || fail "openai.dart only POSTs"
grep -qF "final uri = Uri.https('api.openai.com', '/v1/chat/completions');" "$ai" || fail "openai.dart asks the model only"
[ "$(grep -c 'Uri\b' "$ai")" = 1 ] || fail "one address in openai.dart"
if grep -nE "\.(getUrl|postUrl|deleteUrl|patchUrl|putUrl|open)\(" "$ai"; then fail "another request in openai.dart"; fi
if grep -nE "firestore|firebase|outbox|local_db" <(grep '^import' "$ai"); then fail "openai.dart sees no records"; fi
[ "$(grep -c 'openUrl(' lib/data/image_upload.dart)" = 1 ] || fail "one request in image_upload.dart"
grep -qF "await http.openUrl('PUT', uri);" lib/data/image_upload.dart || fail "image_upload.dart only PUTs"
grep -qF "final uri = Uri.https('api.github.com', '/repos/\$imageRepo/contents/\$path');" lib/data/image_upload.dart || fail "image_upload.dart writes the picture folder only"
grep -qF "const imageRepo = 'BasraCliniciansApps/Al-Diwan-Pharmacy';" lib/data/image_upload.dart || fail "image_upload.dart names its repository once"
grep -qF "if (!RegExp(r'^images/med_\d{10,16}\.jpg\$').hasMatch(path)) throw ArgumentError" lib/data/image_upload.dart || fail "image_upload.dart sends new pictures only"
if grep -nE "\.(getUrl|postUrl|deleteUrl|patchUrl|putUrl|open)\(" lib/data/image_upload.dart; then fail "another request in image_upload.dart"; fi
if grep -nE "\.(postUrl|putUrl|deleteUrl|patchUrl|openUrl|open)\(" lib/data/image_store.dart; then fail "image_store.dart only reads"; fi
# emulator wiring belongs to the integration tests, the real project never does
if grep -rn "useFirestoreEmulator\|useAuthEmulator" lib; then fail "emulator wiring in lib"; fi
if [ -d integration_test ] && grep -rn "al-d1-pharmacy\|firebaseOptions" integration_test; then fail "integration tests must not name the real project"; fi
if grep -rn "package:cloud_firestore\|Firebase.initializeApp" test; then fail "unit tests must not start Firebase"; fi
echo "write guard ok"
