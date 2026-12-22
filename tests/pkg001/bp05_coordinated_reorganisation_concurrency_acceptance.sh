#!/usr/bin/env bash
set -euo pipefail

PSQL=(psql -X -qAt -v ON_ERROR_STOP=1)
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

FIXTURE="$("${PSQL[@]}" -F '|' -c "
  SELECT target_tick,position_id,position_from_component_id,position_to_component_id,
         post_id,post_from_component_id,post_to_component_id,actor_ref,governance_decision_id
  FROM sw_test.bp05_reorganisation_concurrency_fixture
  WHERE fixture_id='BP05-REORG-CONCURRENCY'
")"
IFS='|' read -r TARGET_TICK POSITION_ID POSITION_FROM POSITION_TO POST_ID POST_FROM POST_TO ACTOR DECISION <<< "$FIXTURE"
if [[ -z "$TARGET_TICK" || -z "$POST_ID" ]]; then
  echo "BP05 concurrency fixture row is missing or incomplete" >&2
  exit 1
fi

MANIFEST_FORWARD="{\"open_cases_preserved\":true,\"assignments_preserved\":true,\"resources_preserved\":true,\"historical_records_preserved\":true,\"positions\":[{\"position_id\":\"$POSITION_ID\",\"from_component_id\":\"$POSITION_FROM\",\"to_component_id\":\"$POSITION_TO\"}],\"posts\":[{\"post_id\":\"$POST_ID\",\"from_component_id\":\"$POST_FROM\",\"to_component_id\":\"$POST_TO\"}],\"functions\":[]}"
MANIFEST_REVERSE="{\"open_cases_preserved\":true,\"assignments_preserved\":true,\"resources_preserved\":true,\"historical_records_preserved\":true,\"positions\":[{\"position_id\":\"$POSITION_ID\",\"from_component_id\":\"$POSITION_TO\",\"to_component_id\":\"$POSITION_FROM\"}],\"posts\":[{\"post_id\":\"$POST_ID\",\"from_component_id\":\"$POST_TO\",\"to_component_id\":\"$POST_FROM\"}],\"functions\":[]}"

invoke() {
  local reorg_id="$1" tick="$2" reason="$3" manifest="$4" source_ref="$5" key="$6"
  "${PSQL[@]}" -c "
    SELECT pg_sleep(1);
    SELECT sw_police.apply_coordinated_organisation_reorganisation(
      '$reorg_id',$tick,'$ACTOR','$DECISION','$reason',
      '$manifest'::jsonb,'$source_ref','$key'
    );
  "
}
last_value() { awk 'NF { value=$0 } END { print value }' "$1"; }

invoke "TEST-BP05-REORG-DUPLICATE" "$TARGET_TICK" "Concurrent identical request" "$MANIFEST_FORWARD" \
  "BP05:reorg-concurrent-duplicate" "test-bp05-reorg-concurrent-duplicate-0001" \
  >"$TMP_DIR/duplicate-a.out" 2>&1 &
DUP_A=$!
invoke "TEST-BP05-REORG-DUPLICATE" "$TARGET_TICK" "Concurrent identical request" "$MANIFEST_FORWARD" \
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
     OR (SELECT structure_change_event_id::text FROM sw_police.structure_change_event
         WHERE idempotency_key='test-bp05-reorg-concurrent-duplicate-0001')<>'$DUP_A_EVENT'
     OR (SELECT count(*) FROM sw_police.structure_version WHERE effective_tick=$TARGET_TICK)<>1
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
UPDATE sw_runtime.state SET world_tick=world_tick+1 WHERE singleton=1;
"

COMPETE_TICK=$((TARGET_TICK + 1))
invoke "TEST-BP05-REORG-COMPETE-A" "$COMPETE_TICK" "Competing request A" "$MANIFEST_REVERSE" \
  "BP05:reorg-compete-a" "test-bp05-reorg-compete-a-0001" \
  >"$TMP_DIR/compete-a.out" 2>&1 &
COMP_A=$!
invoke "TEST-BP05-REORG-COMPETE-B" "$COMPETE_TICK" "Competing request B" "$MANIFEST_REVERSE" \
  "BP05:reorg-compete-b" "test-bp05-reorg-compete-b-0001" \
  >"$TMP_DIR/compete-b.out" 2>&1 &
COMP_B=$!
if wait "$COMP_A"; then COMP_A_STATUS=0; else COMP_A_STATUS=$?; fi
if wait "$COMP_B"; then COMP_B_STATUS=0; else COMP_B_STATUS=$?; fi
if [[ "$COMP_A_STATUS" -eq "$COMP_B_STATUS" ]]; then
  cat "$TMP_DIR/compete-a.out" "$TMP_DIR/compete-b.out" >&2
  echo "Competing requests must produce exactly one success and one rejection" >&2
  exit 1
fi
if [[ "$COMP_A_STATUS" -ne 0 ]] && ! grep -Fq "reorganisation must create a later structure version" "$TMP_DIR/compete-a.out"; then
  cat "$TMP_DIR/compete-a.out" >&2
  echo "Competing request A failed for an unexpected reason" >&2
  exit 1
fi
if [[ "$COMP_B_STATUS" -ne 0 ]] && ! grep -Fq "reorganisation must create a later structure version" "$TMP_DIR/compete-b.out"; then
  cat "$TMP_DIR/compete-b.out" >&2
  echo "Competing request B failed for an unexpected reason" >&2
  exit 1
fi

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

"${PSQL[@]}" -c "
DO \$assert\$
DECLARE
  v_winner text := '$WINNER_ID';
  v_winner_key text := '$WINNER_KEY';
  v_winner_source text := '$WINNER_SOURCE';
  v_loser text := '$LOSER_ID';
  v_loser_key text := '$LOSER_KEY';
  v_loser_source text := '$LOSER_SOURCE';
BEGIN
  IF (SELECT count(*) FROM sw_police.organisation_reorganisation
      WHERE reorganisation_id IN (v_winner,v_loser))<>1
     OR NOT EXISTS (
       SELECT 1 FROM sw_police.organisation_reorganisation r
       WHERE r.reorganisation_id=v_winner
         AND r.structure_change_event_id::text='$WINNER_EVENT'
     )
     OR EXISTS (SELECT 1 FROM sw_police.organisation_reorganisation
                WHERE reorganisation_id=v_loser)
     OR (SELECT count(*) FROM sw_police.structure_change_event
         WHERE idempotency_key IN (v_winner_key,v_loser_key))<>1
     OR EXISTS (SELECT 1 FROM sw_police.structure_change_event
                WHERE idempotency_key=v_loser_key OR source_ref=v_loser_source)
     OR (SELECT count(*) FROM sw_police.structure_version WHERE effective_tick=$COMPETE_TICK)<>1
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
