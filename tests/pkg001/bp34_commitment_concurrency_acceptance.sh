#!/usr/bin/env bash
set -euo pipefail
PSQL=(psql -X -qAt -v ON_ERROR_STOP=1)
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
FIXTURE="$("${PSQL[@]}" -F '|' -c "
  SELECT allocation_ref,decision_ref,actor_ref,effective_tick
  FROM sw_test.bp34_commitment_concurrency_fixture
  WHERE fixture_id='BP34-COMMITMENT-CONCURRENCY'
")"
IFS='|' read -r ALLOCATION DECISION ACTOR TICK <<< "$FIXTURE"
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
echo "BP34 commitment concurrency acceptance passed: one 300000 commitment accepted, the competing request rejected; capacity remained within 500000."
