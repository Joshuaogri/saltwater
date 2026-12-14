#!/usr/bin/env bash
set -euo pipefail
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

psql -X -q -v ON_ERROR_STOP=1 -f tests/pkg001/bp11_dispatch_allocation_concurrency_fixture.sql

FIXTURE="$(psql -X -qAt -F '|' -v ON_ERROR_STOP=1 -c "
  SELECT fixture_status,incident_id,unit_id,array_to_string(membership_ids,','),effective_tick,capability_code
  FROM sw_test.bp11_dispatch_concurrency_fixture
  WHERE fixture_id='BP11-DISPATCH-ALLOCATION-RACE'
")"
IFS='|' read -r FIXTURE_STATUS INCIDENT_ID UNIT_ID MEMBERSHIP_CSV EFFECTIVE_TICK CAPABILITY_CODE <<< "$FIXTURE"
if [[ "$FIXTURE_STATUS" == "skipped_no_authoritative_unit" ]]; then
  echo "BP11 two-session allocation race SKIPPED: no real dispatch-eligible unit with current crew is present; no NPC or staffing fixture was invented."
  exit 0
fi
if [[ "$FIXTURE_STATUS" != "ready" || -z "$INCIDENT_ID" || -z "$UNIT_ID" || -z "$MEMBERSHIP_CSV" || -z "$EFFECTIVE_TICK" || -z "$CAPABILITY_CODE" ]]; then
  echo "BP11 concurrent allocation fixture is incomplete" >&2
  exit 1
fi

if [[ ! "$UNIT_ID" =~ ^[A-Za-z0-9][A-Za-z0-9._:-]{0,99}$ ]]; then
  echo "Fixture returned a malformed canonical unit ID" >&2
  exit 1
fi
if [[ ! "$CAPABILITY_CODE" =~ ^[a-z][a-z0-9_]{1,63}$ ]]; then
  echo "Fixture returned a malformed task capability code" >&2
  exit 1
fi

MEMBERS_SQL="ARRAY["
IFS=',' read -ra MEMBERS <<< "$MEMBERSHIP_CSV"
for membership in "${MEMBERS[@]}"; do
  if [[ ! "$membership" =~ ^[0-9a-fA-F-]{36}$ ]]; then
    echo "Fixture returned a malformed membership UUID" >&2
    exit 1
  fi
  MEMBERS_SQL+="'$membership'::uuid,"
done
MEMBERS_SQL="${MEMBERS_SQL%,}]"

invoke() {
  local key="$1" source="$2"
  psql -X -qAt -v ON_ERROR_STOP=1 -c "
    BEGIN;
    SELECT pg_sleep(2);
    SELECT deployment_id
    FROM sw_police.create_authorised_unit_deployment(
      '$UNIT_ID','$CAPABILITY_CODE',$INCIDENT_ID::integer,$MEMBERS_SQL,
      'Concurrent BP11 dispatch allocation acceptance',2::smallint,
      'npc-director:00000000-0000-0000-0000-000000000001',
      'bp11-dispatch-concurrency-test',
      '$source','$key',$EFFECTIVE_TICK::bigint
    );
    COMMIT;
  "
}

invoke "bp11-dispatch-race-a" "test:bp11:dispatch-race:a" >"$TMP_DIR/a.out" 2>&1 &
PID_A=$!
invoke "bp11-dispatch-race-b" "test:bp11:dispatch-race:b" >"$TMP_DIR/b.out" 2>&1 &
PID_B=$!
if wait "$PID_A"; then STATUS_A=0; else STATUS_A=$?; fi
if wait "$PID_B"; then STATUS_B=0; else STATUS_B=$?; fi

if [[ "$STATUS_A" -eq "$STATUS_B" ]]; then
  cat "$TMP_DIR/a.out" "$TMP_DIR/b.out" >&2
  echo "Concurrent dispatch allocation must yield exactly one winner and one rejected duplicate-unit allocation" >&2
  exit 1
fi
if [[ "$STATUS_A" -ne 0 ]] && ! grep -Fq "unit already has an active deployment" "$TMP_DIR/a.out"; then
  cat "$TMP_DIR/a.out" >&2
  echo "Dispatch allocation A failed for an unexpected reason" >&2
  exit 1
fi
if [[ "$STATUS_B" -ne 0 ]] && ! grep -Fq "unit already has an active deployment" "$TMP_DIR/b.out"; then
  cat "$TMP_DIR/b.out" >&2
  echo "Dispatch allocation B failed for an unexpected reason" >&2
  exit 1
fi

COUNT="$(psql -X -qAt -v ON_ERROR_STOP=1 -c "
  SELECT count(*) FROM sw_police.unit_deployment
  WHERE idempotency_key IN ('bp11-dispatch-race-a','bp11-dispatch-race-b')
")"
EVENT_COUNT="$(psql -X -qAt -v ON_ERROR_STOP=1 -c "
  SELECT count(*) FROM sw_core.simulation_event
  WHERE idempotency_key IN ('bp11-dispatch-race-a','bp11-dispatch-race-b')
")"
if [[ "$COUNT" != "1" || "$EVENT_COUNT" != "1" ]]; then
  cat "$TMP_DIR/a.out" "$TMP_DIR/b.out" >&2
  echo "Concurrent dispatch race left duplicate or inconsistent deployment/event records" >&2
  exit 1
fi

echo "BP11 two-session dispatch allocation race passed: exactly one deployment and one authorisation event for unit $UNIT_ID."
