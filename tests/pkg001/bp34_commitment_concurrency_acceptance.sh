#!/usr/bin/env bash
set -euo pipefail
PSQL=(psql -X -qAt -v ON_ERROR_STOP=1)
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
FIXTURE="$("${PSQL[@]}" -F '|' -c "
  SELECT allocation_ref,decision_ref,actor_ref,expenditure_decision_ref,expenditure_actor_ref,effective_tick
  FROM sw_test.bp34_commitment_concurrency_fixture
  WHERE fixture_id='BP34-COMMITMENT-CONCURRENCY'
")"
IFS='|' read -r ALLOCATION DECISION ACTOR EXP_DECISION EXP_ACTOR TICK <<< "$FIXTURE"
if [[ -z "$ALLOCATION" || -z "$DECISION" || -z "$ACTOR" ]]; then
  echo "BP34 concurrency fixture missing" >&2
  exit 1
fi
invoke() {
  local ref="$1"
  "${PSQL[@]}" -c "
    SELECT pg_sleep(1);
    SELECT sw_finance.create_commitment(
      '$ref','$ALLOCATION','police_post','$ref',300000,$TICK,
      '$DECISION','$ACTOR','test:bp34:concurrent:'||'$ref'
    );
  "
}
invoke TEST-BP34-CONC-COMMITMENT-A >"$TMP_DIR/a.out" 2>&1 & A=$!
invoke TEST-BP34-CONC-COMMITMENT-B >"$TMP_DIR/b.out" 2>&1 & B=$!
if wait "$A"; then A_STATUS=0; else A_STATUS=$?; fi
if wait "$B"; then B_STATUS=0; else B_STATUS=$?; fi
if [[ "$A_STATUS" -eq 0 && "$B_STATUS" -eq 0 ]]; then
  cat "$TMP_DIR/a.out" "$TMP_DIR/b.out" >&2
  echo "Both competing 300000 commitments were accepted against 500000 capacity" >&2
  exit 1
fi
if [[ "$A_STATUS" -ne 0 && "$B_STATUS" -ne 0 ]]; then
  cat "$TMP_DIR/a.out" "$TMP_DIR/b.out" >&2
  echo "Neither competing commitment was accepted" >&2
  exit 1
fi
COUNT="$("${PSQL[@]}" -c "
  SELECT count(*) FROM sw_finance.commitment
  WHERE allocation_ref='$ALLOCATION'
")"
if [[ "$COUNT" != "1" ]]; then
  echo "Expected exactly one canonical commitment; found $COUNT" >&2
  exit 1
fi
# Race a commitment writer against an expenditure writer on the same allocation.
# Both request the remaining 200000; the shared allocation row lock must allow
# exactly one and prevent combined reservations from reaching 700000.
invoke_second_commitment() {
  "${PSQL[@]}" -c "
    SELECT pg_sleep(1);
    SELECT sw_finance.create_commitment(
      'TEST-BP34-CONC-COMMITMENT-C','$ALLOCATION','police_post','RACE-C',200000,$TICK,
      '$DECISION','$ACTOR','test:bp34:cross-writer:commitment'
    );
  "
}
invoke_expenditure() {
  "${PSQL[@]}" -c "
    SELECT pg_sleep(1);
    SELECT sw_finance.record_expenditure(
      'TEST-BP34-CONC-EXPENDITURE-A','$ALLOCATION','TEST-BP34-CONC-SOURCE-TXN-A',
      200000,$TICK,'$EXP_DECISION','$EXP_ACTOR',
      'test:bp34:cross-writer:expenditure','test:bp34:cross-writer:expenditure'
    );
  "
}
invoke_second_commitment >"$TMP_DIR/c.out" 2>&1 & C=$!
invoke_expenditure >"$TMP_DIR/d.out" 2>&1 & D=$!
if wait "$C"; then C_STATUS=0; else C_STATUS=$?; fi
if wait "$D"; then D_STATUS=0; else D_STATUS=$?; fi
if [[ "$C_STATUS" -eq 0 && "$D_STATUS" -eq 0 ]]; then
  cat "$TMP_DIR/c.out" "$TMP_DIR/d.out" >&2
  echo "Competing commitment and expenditure both exceeded the shared allocation balance" >&2
  exit 1
fi
if [[ "$C_STATUS" -ne 0 && "$D_STATUS" -ne 0 ]]; then
  cat "$TMP_DIR/c.out" "$TMP_DIR/d.out" >&2
  echo "Neither cross-domain allocation request was accepted" >&2
  exit 1
fi
RESERVED="$("${PSQL[@]}" -c "
  SELECT
    (SELECT coalesce(sum(amount_minor_units),0) FROM sw_finance.commitment
      WHERE allocation_ref='$ALLOCATION' AND effective_tick<=$TICK)
    +
    (SELECT coalesce(sum(amount_minor_units),0) FROM sw_finance.expenditure
      WHERE allocation_ref='$ALLOCATION' AND recognised_tick<=$TICK)
")"
if [[ "$RESERVED" != "500000" ]]; then
  echo "Expected combined commitments and expenditure to equal 500000; found $RESERVED" >&2
  exit 1
fi
echo "BP34 cross-writer concurrency acceptance passed: commitment and expenditure writers serialised on the allocation; combined reservation remained 500000."
echo "BP34 commitment concurrency acceptance passed: one 300000 commitment accepted, the competing request rejected; capacity remained within 500000."
