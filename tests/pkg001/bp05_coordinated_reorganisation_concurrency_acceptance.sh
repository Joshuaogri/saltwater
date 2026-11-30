#!/usr/bin/env bash
set -euo pipefail

# Runs after the coordinated-reorganisation SQL acceptance fixture commits
# its disposable setup and first canonical reorganisation at tick 5.
PSQL=(psql -X -qAt -v ON_ERROR_STOP=1)
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

POST_ID="$("${PSQL[@]}" -c "
  SELECT post_id
  FROM sw_police.authorised_post
  WHERE position_id='SWPS-POS-RECRUIT'
    AND component_id='SWPS-UNIT-RECRUIT'
    AND post_status<>'abolished'
  ORDER BY slot_no,post_id
  LIMIT 1
")"
if [[ -z "$POST_ID" ]]; then
  echo "Could not resolve the canonical recruitment post for concurrency fixture" >&2
  exit 1
fi

"${PSQL[@]}" -c "
DO \$assert\$
BEGIN
  IF (SELECT world_tick FROM sw_runtime.state WHERE singleton=1)<>5 THEN
    RAISE EXCEPTION 'concurrency fixture expected committed world tick 5';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM sw_police.structure_version WHERE effective_tick=5
  ) THEN
    RAISE EXCEPTION 'concurrency fixture expected the tick-5 baseline reorganisation';
  END IF;
END
\$assert\$;
UPDATE sw_runtime.state SET world_tick=6 WHERE singleton=1;
"

MANIFEST_BACK="{\"open_cases_preserved\":true,\"assignments_preserved\":true,\"resources_preserved\":true,\"historical_records_preserved\":true,\"positions\":[{\"position_id\":\"SWPS-POS-RECRUIT\",\"from_component_id\":\"SWPS-UNIT-PERF\",\"to_component_id\":\"SWPS-UNIT-RECRUIT\"}],\"posts\":[{\"post_id\":\"$POST_ID\",\"from_component_id\":\"SWPS-UNIT-PERF\",\"to_component_id\":\"SWPS-UNIT-RECRUIT\"}],\"functions\":[]}"
MANIFEST_FORWARD="{\"open_cases_preserved\":true,\"assignments_preserved\":true,\"resources_preserved\":true,\"historical_records_preserved\":true,\"positions\":[{\"position_id\":\"SWPS-POS-RECRUIT\",\"from_component_id\":\"SWPS-UNIT-RECRUIT\",\"to_component_id\":\"SWPS-UNIT-PERF\"}],\"posts\":[{\"post_id\":\"$POST_ID\",\"from_component_id\":\"SWPS-UNIT-RECRUIT\",\"to_component_id\":\"SWPS-UNIT-PERF\"}],\"functions\":[]}"

invoke() {
  local reorg_id="$1" tick="$2" reason="$3" manifest="$4" source_ref="$5" key="$6"
  "${PSQL[@]}" -c "
    SELECT pg_sleep(1);
    SELECT sw_police.apply_coordinated_organisation_reorganisation(
      '$reorg_id',$tick,'TEST-REORG-ACTOR','TEST-BP05-REORG-DECISION',
      '$reason','$manifest'::jsonb,'$source_ref','$key'
    );
  "
}
last_value() { awk 'NF { value=$0 } END { print value }' "$1"; }

# Two independent PostgreSQL sessions issue the exact same fresh request.
invoke "TEST-BP05-REORG-DUPLICATE" 6 "Concurrent identical request" "$MANIFEST_BACK" \
  "BP05:reorg-concurrent-duplicate" "test-bp05-reorg-concurrent-duplicate-0001" \
  >"$TMP_DIR/duplicate-a.out" 2>&1 &
DUP_A=$!
invoke "TEST-BP05-REORG-DUPLICATE" 6 "Concurrent identical request" "$MANIFEST_BACK" \
  "BP05:reorg-concurrent-duplicate" "test-bp05-reorg-concurrent-duplicate-0001" \
  >"$TMP_DIR/duplicate-b.out" 2>&1 &
DUP_B=$!
if wait "$DUP_A"; then DUP_A_STATUS=0; else DUP_A_STATUS=$?; fi
if wait "$DUP_B"; then DUP_B_STATUS=0; else DUP_B_STATUS=$?; fi
if [[ "$DUP_A_STATUS" -ne 0 || "$DUP_B_STATUS" -ne 0 ]]; then
  cat "$TMP_DIR/duplicate-a.out" "$TMP_DIR/duplicate-b.out" >&2
  echo "Concurrent identical reorganisation requests did not both succeed" >&2
  exit 1
fi
DUP_A_EVENT="$(last_value "$TMP_DIR/duplicate-a.out")"
DUP_B_EVENT="$(last_value "$TMP_DIR/duplicate-b.out")"
if [[ ! "$DUP_A_EVENT" =~ ^[0-9]+$ || "$DUP_A_EVENT" != "$DUP_B_EVENT" ]]; then
  cat "$TMP_DIR/duplicate-a.out" "$TMP_DIR/duplicate-b.out" >&2
  echo "Concurrent duplicate requests did not return the same canonical event" >&2
  exit 1
fi

"${PSQL[@]}" -c "
DO \$assert\$
BEGIN
  IF (SELECT count(*) FROM sw_police.organisation_reorganisation
      WHERE reorganisation_id='TEST-BP05-REORG-DUPLICATE')<>1
     OR (SELECT count(*) FROM sw_police.structure_change_event
         WHERE idempotency_key='test-bp05-reorg-concurrent-duplicate-0001')<>1
     OR (SELECT count(*) FROM sw_police.structure_version WHERE effective_tick=6)<>1
     OR (SELECT count(*) FROM sw_police.organisation_reorganisation_item
         WHERE reorganisation_id='TEST-BP05-REORG-DUPLICATE')<>2
     OR (SELECT count(*) FROM sw_police.position_component_transfer
         WHERE reorganisation_id='TEST-BP05-REORG-DUPLICATE')<>1
     OR (SELECT count(*) FROM sw_police.authorised_post_component_transfer
         WHERE reorganisation_id='TEST-BP05-REORG-DUPLICATE')<>1 THEN
    RAISE EXCEPTION 'concurrent duplicate requests produced inconsistent or duplicate canonical ledger state';
  END IF;
END
\$assert\$;
UPDATE sw_runtime.state SET world_tick=7 WHERE singleton=1;
"

# Two different, competing requests target the same tick and same ownership.
# The advisory transaction lock must serialize them; the loser must fail before
# writing any structure or reorganisation ledger records.
invoke "TEST-BP05-REORG-COMPETE-A" 7 "Competing request A" "$MANIFEST_FORWARD" \
  "BP05:reorg-compete-a" "test-bp05-reorg-compete-a-0001" \
  >"$TMP_DIR/compete-a.out" 2>&1 &
COMP_A=$!
invoke "TEST-BP05-REORG-COMPETE-B" 7 "Competing request B" "$MANIFEST_FORWARD" \
  "BP05:reorg-compete-b" "test-bp05-reorg-compete-b-0001" \
  >"$TMP_DIR/compete-b.out" 2>&1 &
COMP_B=$!
if wait "$COMP_A"; then COMP_A_STATUS=0; else COMP_A_STATUS=$?; fi
if wait "$COMP_B"; then COMP_B_STATUS=0; else COMP_B_STATUS=$?; fi
if [[ "$COMP_A_STATUS" -eq "$COMP_B_STATUS" ]]; then
  cat "$TMP_DIR/compete-a.out" "$TMP_DIR/compete-b.out" >&2
  echo "Competing reorganisation requests must produce exactly one success and one rejection" >&2
  exit 1
fi

WINNER_ID=""
if [[ "$COMP_A_STATUS" -eq 0 ]]; then
  WINNER_ID="TEST-BP05-REORG-COMPETE-A"
  WINNER_KEY="test-bp05-reorg-compete-a-0001"
  WINNER_SOURCE="BP05:reorg-compete-a"
  WINNER_EVENT="$(last_value "$TMP_DIR/compete-a.out")"
  LOSER_ID="TEST-BP05-REORG-COMPETE-B"
  LOSER_KEY="test-bp05-reorg-compete-b-0001"
  LOSER_SOURCE="BP05:reorg-compete-b"
else
  WINNER_ID="TEST-BP05-REORG-COMPETE-B"
  WINNER_KEY="test-bp05-reorg-compete-b-0001"
  WINNER_SOURCE="BP05:reorg-compete-b"
  WINNER_EVENT="$(last_value "$TMP_DIR/compete-b.out")"
  LOSER_ID="TEST-BP05-REORG-COMPETE-A"
  LOSER_KEY="test-bp05-reorg-compete-a-0001"
  LOSER_SOURCE="BP05:reorg-compete-a"
fi
if [[ ! "$WINNER_EVENT" =~ ^[0-9]+$ ]]; then
  cat "$TMP_DIR/compete-a.out" "$TMP_DIR/compete-b.out" >&2
  echo "Winning concurrent request did not return a canonical event ID" >&2
  exit 1
fi

"${PSQL[@]}" -v winner_id="$WINNER_ID" -v winner_key="$WINNER_KEY" \
  -v winner_source="$WINNER_SOURCE" -v loser_id="$LOSER_ID" \
  -v loser_key="$LOSER_KEY" -v loser_source="$LOSER_SOURCE" -c "
DO \$assert\$
DECLARE
  v_winner text := :'winner_id';
  v_winner_key text := :'winner_key';
  v_winner_source text := :'winner_source';
  v_loser text := :'loser_id';
  v_loser_key text := :'loser_key';
  v_loser_source text := :'loser_source';
BEGIN
  IF (SELECT count(*) FROM sw_police.organisation_reorganisation
      WHERE reorganisation_id IN (v_winner,v_loser))<>1
     OR NOT EXISTS (SELECT 1 FROM sw_police.organisation_reorganisation
                    WHERE reorganisation_id=v_winner)
     OR EXISTS (SELECT 1 FROM sw_police.organisation_reorganisation
                WHERE reorganisation_id=v_loser)
     OR (SELECT count(*) FROM sw_police.structure_change_event
         WHERE idempotency_key IN (v_winner_key,v_loser_key))<>1
     OR EXISTS (SELECT 1 FROM sw_police.structure_change_event
                WHERE idempotency_key=v_loser_key OR source_ref=v_loser_source)
     OR (SELECT count(*) FROM sw_police.structure_version WHERE effective_tick=7)<>1
     OR (SELECT count(*) FROM sw_police.organisation_reorganisation_item
         WHERE reorganisation_id=v_winner)<>2
     OR EXISTS (SELECT 1 FROM sw_police.organisation_reorganisation_item
                WHERE reorganisation_id=v_loser)
     OR (SELECT count(*) FROM sw_police.position_component_transfer
         WHERE reorganisation_id=v_winner)<>1
     OR (SELECT count(*) FROM sw_police.authorised_post_component_transfer
         WHERE reorganisation_id=v_winner)<>1
     OR EXISTS (SELECT 1 FROM sw_police.position_component_transfer
                WHERE reorganisation_id=v_loser)
     OR EXISTS (SELECT 1 FROM sw_police.authorised_post_component_transfer
                WHERE reorganisation_id=v_loser) THEN
    RAISE EXCEPTION 'competing requests left an inconsistent winner or partial loser ledger';
  END IF;
END
\$assert\$;
"
echo "BP05 concurrency acceptance passed: duplicate sessions returned event $DUP_A_EVENT; competing winner $WINNER_ID returned event $WINNER_EVENT."
