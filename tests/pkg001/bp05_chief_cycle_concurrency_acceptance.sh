#!/usr/bin/env bash
set -euo pipefail
PSQL=(psql -X -qAt -v ON_ERROR_STOP=1)
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
FIXTURE="$("\${PSQL[@]}" -F '|' -c "
  SELECT target_tick,term_id,cycle_id,candidate_personnel_id,service_number,
         rank_order,service_year,cycle_source_ref,assessment_id,metrics::text,assessment_source_ref
  FROM sw_test.bp05_chief_cycle_concurrency_fixture
  WHERE fixture_id='BP05-CHIEF-CYCLE-CONCURRENCY'
")"
IFS='|' read -r TARGET_TICK TERM_ID CYCLE_ID PERSONNEL_ID SERVICE_NUMBER RANK_ORDER SERVICE_YEAR CYCLE_SOURCE ASSESSMENT_ID METRICS ASSESSMENT_SOURCE <<< "$FIXTURE"
if [[ -z "$TARGET_TICK" || -z "$CYCLE_ID" || -z "$ASSESSMENT_ID" ]]; then
  echo "BP05 Chief cycle concurrency fixture is missing or incomplete" >&2
  exit 1
fi
SHORTLIST="[{\"personnel_id\":\"$PERSONNEL_ID\",\"service_number\":\"$SERVICE_NUMBER\",\"rank_order\":$RANK_ORDER,\"service_year\":$SERVICE_YEAR}]"
invoke_cycle() {
  "\${PSQL[@]}" -c "
    SELECT pg_sleep(1);
    SELECT sw_police.record_chief_selection_cycle(
      '$CYCLE_ID','$TERM_ID','highest_rank_below_30_years',NULL,
      '$SHORTLIST'::jsonb,'$CYCLE_SOURCE'
    );
  "
}
last_value() { awk 'NF { value=$0 } END { print value }' "$1"; }
invoke_cycle >"$TMP_DIR/cycle-a.out" 2>&1 & CYCLE_A=$!
invoke_cycle >"$TMP_DIR/cycle-b.out" 2>&1 & CYCLE_B=$!
if wait "$CYCLE_A"; then CYCLE_A_STATUS=0; else CYCLE_A_STATUS=$?; fi
if wait "$CYCLE_B"; then CYCLE_B_STATUS=0; else CYCLE_B_STATUS=$?; fi
if [[ "$CYCLE_A_STATUS" -ne 0 || "$CYCLE_B_STATUS" -ne 0 ]]; then
  cat "$TMP_DIR/cycle-a.out" "$TMP_DIR/cycle-b.out" >&2
  echo "Concurrent identical Chief selection-cycle requests did not both succeed" >&2
  exit 1
fi
CYCLE_A_ID="$(last_value "$TMP_DIR/cycle-a.out")"
CYCLE_B_ID="$(last_value "$TMP_DIR/cycle-b.out")"
if [[ "$CYCLE_A_ID" != "$CYCLE_ID" || "$CYCLE_B_ID" != "$CYCLE_ID" ]]; then
  cat "$TMP_DIR/cycle-a.out" "$TMP_DIR/cycle-b.out" >&2
  echo "Concurrent selection-cycle requests did not return the same cycle identity" >&2
  exit 1
fi
invoke_assessment() {
  "\${PSQL[@]}" -c "
    SELECT pg_sleep(1);
    SELECT sw_police.record_chief_interview_assessment(
      '$ASSESSMENT_ID','$CYCLE_ID','$PERSONNEL_ID','$PERSONNEL_ID',
      '$METRICS'::jsonb,'$ASSESSMENT_SOURCE'
    );
  "
}
invoke_assessment >"$TMP_DIR/assessment-a.out" 2>&1 & ASSESS_A=$!
invoke_assessment >"$TMP_DIR/assessment-b.out" 2>&1 & ASSESS_B=$!
if wait "$ASSESS_A"; then ASSESS_A_STATUS=0; else ASSESS_A_STATUS=$?; fi
if wait "$ASSESS_B"; then ASSESS_B_STATUS=0; else ASSESS_B_STATUS=$?; fi
if [[ "$ASSESS_A_STATUS" -ne 0 || "$ASSESS_B_STATUS" -ne 0 ]]; then
  cat "$TMP_DIR/assessment-a.out" "$TMP_DIR/assessment-b.out" >&2
  echo "Concurrent identical Chief interview requests did not both succeed" >&2
  exit 1
fi
ASSESS_A_ID="$(last_value "$TMP_DIR/assessment-a.out")"
ASSESS_B_ID="$(last_value "$TMP_DIR/assessment-b.out")"
if [[ "$ASSESS_A_ID" != "$ASSESSMENT_ID" || "$ASSESS_B_ID" != "$ASSESSMENT_ID" ]]; then
  cat "$TMP_DIR/assessment-a.out" "$TMP_DIR/assessment-b.out" >&2
  echo "Concurrent interview requests did not return the same assessment identity" >&2
  exit 1
fi
"\${PSQL[@]}" -c "
DO \$assert\$
BEGIN
  IF (SELECT count(*) FROM sw_police.chief_selection_cycle WHERE cycle_id='$CYCLE_ID')<>1
     OR (SELECT count(*) FROM sw_police.chief_interview_assessment WHERE assessment_id='$ASSESSMENT_ID')<>1
     OR (SELECT count(*) FROM sw_core.simulation_event WHERE source_ref='$CYCLE_SOURCE')<>1
     OR (SELECT count(*) FROM sw_core.simulation_event WHERE source_ref='$ASSESSMENT_SOURCE')<>1 THEN
    RAISE EXCEPTION 'concurrent Chief cycle/interview requests left duplicate or missing canonical records';
  END IF;
END
\$assert\$;
"
echo "BP05 Chief cycle concurrency acceptance passed: cycle $CYCLE_ID and assessment $ASSESSMENT_ID each have one canonical row."
