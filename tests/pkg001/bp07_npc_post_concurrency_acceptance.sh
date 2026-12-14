#!/usr/bin/env bash
set -euo pipefail
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

psql -X -qAt -v ON_ERROR_STOP=1 -c "
  UPDATE sw_runtime.state
  SET state=2,player_present=true,bootstrap_open=false
  WHERE singleton=1 AND state=1 AND world_tick=0;
  DO \$runtime\$
  BEGIN
    IF (SELECT state FROM sw_runtime.state WHERE singleton=1)<>2
       OR NOT (SELECT player_present FROM sw_runtime.state WHERE singleton=1) THEN
      RAISE EXCEPTION 'NPC appointment concurrency test requires a running, player-present runtime';
    END IF;
  END
  \$runtime\$;
"

FIXTURE="$(psql -X -qAt -F '|' -v ON_ERROR_STOP=1 -c "
  SELECT effective_tick,retry_personnel_id,retry_post_id,
         compete_personnel_a,compete_personnel_b,compete_post_id
  FROM sw_test.bp07_npc_post_concurrency_fixture
  WHERE fixture_id='BP07-NPC-POST-CONCURRENCY'
")"
IFS='|' read -r TARGET_TICK RETRY_PERSON RETRY_POST COMPETE_A COMPETE_B COMPETE_POST <<< "$FIXTURE"
if [[ -z "$RETRY_PERSON" || -z "$RETRY_POST" || -z "$COMPETE_A" || -z "$COMPETE_B" || -z "$COMPETE_POST" ]]; then
  echo "BP07 NPC post concurrency fixture is missing or incomplete" >&2
  exit 1
fi

last_value() { awk 'NF { value=$0 } END { print value }' "$1"; }
invoke() {
  local personnel="$1" post="$2" actor="$3" authority="$4" reason="$5" source="$6" key="$7"
  psql -X -qAt -v ON_ERROR_STOP=1 -c "
    SELECT pg_sleep(1);
    SELECT sw_police.appoint_npc_to_authorised_post(
      '$personnel','$post','substantive',$TARGET_TICK,'$actor','$authority',
      '$reason','$source','$key'
    );
  "
}

# Simultaneous identical retries must both return one canonical appointment.
invoke "$RETRY_PERSON" "$RETRY_POST" "test:bp07-concurrency" "test:bp07-concurrency-authority" \
  "Concurrent identical NPC appointment" "BP07:NPC-POST-CONCURRENCY:RETRY" \
  "bp07-npc-post-concurrency-retry-0001" >"$TMP_DIR/retry-a.out" 2>&1 &
RETRY_A=$!
invoke "$RETRY_PERSON" "$RETRY_POST" "test:bp07-concurrency" "test:bp07-concurrency-authority" \
  "Concurrent identical NPC appointment" "BP07:NPC-POST-CONCURRENCY:RETRY" \
  "bp07-npc-post-concurrency-retry-0001" >"$TMP_DIR/retry-b.out" 2>&1 &
RETRY_B=$!
if wait "$RETRY_A"; then RETRY_A_STATUS=0; else RETRY_A_STATUS=$?; fi
if wait "$RETRY_B"; then RETRY_B_STATUS=0; else RETRY_B_STATUS=$?; fi
if [[ "$RETRY_A_STATUS" -ne 0 || "$RETRY_B_STATUS" -ne 0 ]]; then
  cat "$TMP_DIR/retry-a.out" "$TMP_DIR/retry-b.out" >&2
  echo "Concurrent identical NPC appointment retries did not both succeed" >&2
  exit 1
fi
RETRY_A_ID="$(last_value "$TMP_DIR/retry-a.out")"
RETRY_B_ID="$(last_value "$TMP_DIR/retry-b.out")"
if [[ ! "$RETRY_A_ID" =~ ^[0-9a-fA-F-]{36}$ || "$RETRY_A_ID" != "$RETRY_B_ID" ]]; then
  cat "$TMP_DIR/retry-a.out" "$TMP_DIR/retry-b.out" >&2
  echo "Concurrent retries did not return the same canonical appointment UUID" >&2
  exit 1
fi

# Different NPCs competing for one authorised post must yield one winner.
invoke "$COMPETE_A" "$COMPETE_POST" "test:bp07-concurrency-a" "test:bp07-concurrency-authority" \
  "Competing NPC appointment A" "BP07:NPC-POST-CONCURRENCY:COMPETE:A" \
  "bp07-npc-post-concurrency-compete-a" >"$TMP_DIR/compete-a.out" 2>&1 &
COMPETE_A_PID=$!
invoke "$COMPETE_B" "$COMPETE_POST" "test:bp07-concurrency-b" "test:bp07-concurrency-authority" \
  "Competing NPC appointment B" "BP07:NPC-POST-CONCURRENCY:COMPETE:B" \
  "bp07-npc-post-concurrency-compete-b" >"$TMP_DIR/compete-b.out" 2>&1 &
COMPETE_B_PID=$!
if wait "$COMPETE_A_PID"; then COMPETE_A_STATUS=0; else COMPETE_A_STATUS=$?; fi
if wait "$COMPETE_B_PID"; then COMPETE_B_STATUS=0; else COMPETE_B_STATUS=$?; fi
if [[ "$COMPETE_A_STATUS" -eq "$COMPETE_B_STATUS" ]]; then
  cat "$TMP_DIR/compete-a.out" "$TMP_DIR/compete-b.out" >&2
  echo "Competing NPC appointments must produce exactly one success and one rejection" >&2
  exit 1
fi
if [[ "$COMPETE_A_STATUS" -ne 0 ]] && ! grep -Fq "vacant authorised post" "$TMP_DIR/compete-a.out"; then
  cat "$TMP_DIR/compete-a.out" >&2
  echo "Competing NPC appointment A failed for an unexpected reason" >&2
  exit 1
fi
if [[ "$COMPETE_B_STATUS" -ne 0 ]] && ! grep -Fq "vacant authorised post" "$TMP_DIR/compete-b.out"; then
  cat "$TMP_DIR/compete-b.out" >&2
  echo "Competing NPC appointment B failed for an unexpected reason" >&2
  exit 1
fi

psql -X -qAt -v ON_ERROR_STOP=1 -c "
DO \$assert\$
BEGIN
  IF (SELECT count(*) FROM sw_police.career_post_appointment
      WHERE idempotency_key='bp07-npc-post-concurrency-retry-0001')<>1
     OR (SELECT count(*) FROM sw_core.simulation_event
         WHERE idempotency_key='bp07-npc-post-concurrency-retry-0001')<>1
     OR (SELECT position_appointment_id::text FROM sw_police.career_post_appointment
         WHERE idempotency_key='bp07-npc-post-concurrency-retry-0001')<>'$RETRY_A_ID'
     OR (SELECT count(*) FROM sw_police.career_post_appointment
         WHERE idempotency_key IN (
           'bp07-npc-post-concurrency-compete-a',
           'bp07-npc-post-concurrency-compete-b'
         ))<>1
     OR (SELECT count(*) FROM sw_core.simulation_event
         WHERE idempotency_key IN (
           'bp07-npc-post-concurrency-compete-a',
           'bp07-npc-post-concurrency-compete-b'
         ))<>1 THEN
    RAISE EXCEPTION 'concurrent NPC appointment calls left duplicate or inconsistent event/appointment state';
  END IF;
END
\$assert\$;
"
echo "BP07 NPC appointment concurrency passed: duplicate retries returned $RETRY_A_ID; one competing NPC won post $COMPETE_POST."
