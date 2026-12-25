"""Register and activate the user-approved BP37-04 Saltwater Gregorian UTC calendar.

This is a one-time, idempotent opening-world operation. It does not start the
world, create a player, or advance world_tick.
"""
from __future__ import annotations

import json
import os
import psycopg
from psycopg.types.json import Jsonb

try:
    from runtime.temporal import temporal_configuration_from_payload
except ModuleNotFoundError:
    from temporal import temporal_configuration_from_payload

CONFIGURATION_ID = "saltwater-gregorian"
CONFIGURATION_VERSION = 1
ACTOR_REF = "domain:opening-establishment"
DESIGN_REF = "BP37-04"
SOURCE_DECISION_REF = "BP30:OPENING-WORLD-BASELINE:BP08:2026-12-08"
REGISTER_GRANT_ID = "BP30:OPENING:GRANT:REGISTER_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1"
REGISTER_DECISION_ID = "BP30:OPENING:DECISION:REGISTER_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1"
ACTIVATE_GRANT_ID = "BP30:OPENING:GRANT:ACTIVATE_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1"
ACTIVATE_DECISION_ID = "BP30:OPENING:DECISION:ACTIVATE_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1"
SOURCE_REF = "BP37-04:APPROVED-USER-DECISION:2026-12-04"


def gregorian_month_cycle() -> list[list[int]]:
    cycle: list[list[int]] = []
    for year in range(2026, 2426):
        leap = year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)
        cycle.append([31, 29 if leap else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31])
    if len(cycle) != 400 or sum(1 for y in range(2026, 2426) if y % 4 == 0 and (y % 100 != 0 or y % 400 == 0)) != 97:
        raise SystemExit("Gregorian 400-year cycle construction failed")
    return cycle


def build_payload() -> dict:
    return {
        "format": "saltwater.temporal-configuration",
        "format_version": 1,
        "configuration_id": CONFIGURATION_ID,
        "configuration_version": CONFIGURATION_VERSION,
        "epoch_tick": 0,
        "ticks_per_day": 1440,
        "calendar": {
            "calendar_id": "saltwater-gregorian",
            "version": 1,
            "epoch_year": 2026,
            "month_cycle": gregorian_month_cycle(),
            "weekday_names": ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"],
            "weekday_epoch_index": 3,
        },
        "timezone": {
            "timezone_id": "UTC",
            "version": 1,
            "initial_offset_ticks": 0,
            "transitions": [],
        },
    }


def ensure_governance_decision(cur, action: str, grant_id: str, decision_id: str) -> None:
    scope_kind = "temporal_configuration"
    scope_ref = f"{CONFIGURATION_ID}:{CONFIGURATION_VERSION}"
    rationale = (
        "User-approved BP37-04 opening-world temporal configuration: "
        "2026-01-01 00:00 UTC epoch, one minute per tick, Gregorian 400-year cycle, "
        "fixed UTC, no DST, and no world-tick advancement."
    )
    conditions = {
        "approved_design_ref": DESIGN_REF,
        "player_approved": True,
        "production_neon_write_authorized": True,
        "world_tick": 0,
        "world_state": "stopped",
        "player_present": False,
        "bootstrap_open": False,
        "epoch_utc": "2026-01-01T00:00:00Z",
        "ticks_per_day": 1440,
        "calendar_id": "saltwater-gregorian",
        "calendar_version": 1,
        "timezone_id": "UTC",
        "timezone_version": 1,
        "daylight_saving": False,
        "normal_runtime_controls_unchanged": True,
    }
    cur.execute(
        """
        INSERT INTO sw_governance.authority_grant(
          authority_grant_id,grantor_ref,recipient_ref,authority_code,
          permitted_action,scope_kind,scope_ref,effective_from_tick,
          effective_to_tick,subdelegation_allowed,source_decision_ref,source_ref
        ) VALUES (
          %s,'player:world-creator',%s,'OPENING_WORLD_BASELINE_APPROVAL',
          %s,%s,%s,0,NULL,false,%s,%s
        )
        ON CONFLICT DO NOTHING
        """,
        (grant_id, ACTOR_REF, action, scope_kind, scope_ref, SOURCE_DECISION_REF, grant_id),
    )
    cur.execute(
        """
        INSERT INTO sw_governance.governance_decision(
          decision_id,decision_class,decision_status,proposer_ref,approver_ref,
          authority_grant_id,scope_kind,scope_ref,effective_tick,expires_tick,
          rationale,conditions,source_ref,idempotency_key
        ) VALUES (
          %s,%s,'approved','player:world-creator',%s,%s,%s,%s,0,NULL,
          %s,%s,%s,%s
        )
        ON CONFLICT DO NOTHING
        """,
        (
            decision_id, action, ACTOR_REF, grant_id, scope_kind, scope_ref,
            rationale, Jsonb(conditions), decision_id, decision_id,
        ),
    )
    cur.execute(
        """
        SELECT
          g.recipient_ref,g.permitted_action,g.scope_kind,g.scope_ref,
          g.effective_from_tick,g.effective_to_tick,g.source_decision_ref,
          d.decision_class,d.decision_status,d.approver_ref,d.scope_kind,
          d.scope_ref,d.effective_tick,d.conditions->>'approved_design_ref'
        FROM sw_governance.authority_grant g
        JOIN sw_governance.governance_decision d
          ON d.authority_grant_id=g.authority_grant_id
        WHERE g.authority_grant_id=%s AND d.decision_id=%s
        """,
        (grant_id, decision_id),
    )
    actual = cur.fetchone()
    expected = (
        ACTOR_REF, action, scope_kind, scope_ref, 0, None, SOURCE_DECISION_REF,
        action, "approved", ACTOR_REF, scope_kind, scope_ref, 0, DESIGN_REF,
    )
    if actual != expected:
        raise SystemExit(f"BP37-04 governance decision/grant conflict for {action}: {actual!r}")
    cur.execute(
        "SELECT sw_governance.decision_authorises(%s,%s,%s,%s,%s,0)",
        (decision_id, ACTOR_REF, action, scope_kind, scope_ref),
    )
    if cur.fetchone()[0] is not True:
        raise SystemExit(f"BP30 does not authorise {action} for {scope_ref}")


def main() -> None:
    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")
    payload = build_payload()
    configuration = temporal_configuration_from_payload(payload)
    anniversary_tick = configuration.anniversary_tick(0, 5)
    if anniversary_tick != 2_629_440:
        raise SystemExit(f"Gregorian five-year anniversary mismatch: {anniversary_tick}")

    with psycopg.connect(dsn) as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT current_database()")
            database_name = cur.fetchone()[0]
            if database_name != "neondb":
                raise SystemExit(f"Refusing calendar activation outside neondb: {database_name!r}")
            cur.execute(
                "SELECT state,player_present,bootstrap_open,world_tick "
                "FROM sw_runtime.state WHERE singleton=1 FOR UPDATE"
            )
            runtime = cur.fetchone()
            if runtime != (0, False, False, 0):
                raise SystemExit(f"BP37-04 calendar activation requires stopped, player-absent tick zero: {runtime!r}")
            cur.execute(
                """
                SELECT decision_status FROM sw_governance.governance_decision
                WHERE decision_id=%s
                """,
                (SOURCE_DECISION_REF,),
            )
            baseline = cur.fetchone()
            if baseline != ("approved",):
                raise SystemExit("Approved BP30 opening-world baseline decision is missing")

            cur.execute("SET ROLE sw_governance_owner")
            ensure_governance_decision(cur, "register_temporal_configuration", REGISTER_GRANT_ID, REGISTER_DECISION_ID)
            ensure_governance_decision(cur, "activate_temporal_configuration", ACTIVATE_GRANT_ID, ACTIVATE_DECISION_ID)
            cur.execute("RESET ROLE")

            cur.execute("SET ROLE sw_runtime_owner")
            cur.execute(
                """
                SELECT sw_runtime.register_temporal_configuration(
                  %s,%s,%s,%s,%s,%s
                )
                """,
                (
                    CONFIGURATION_ID, CONFIGURATION_VERSION, Jsonb(payload),
                    ACTOR_REF, REGISTER_DECISION_ID, SOURCE_REF,
                ),
            )
            fingerprint = cur.fetchone()[0]
            cur.execute(
                """
                SELECT sw_runtime.activate_temporal_configuration(
                  %s,%s,0,%s,%s,%s
                )
                """,
                (
                    CONFIGURATION_ID, CONFIGURATION_VERSION,
                    "BP37-04:ACTIVATION:SALTWATER-GREGORIAN-V1",
                    ACTOR_REF, ACTIVATE_DECISION_ID,
                ),
            )
            activation_event_id = cur.fetchone()[0]
            cur.execute("RESET ROLE")

            cur.execute("SELECT sw_runtime.world_date_at_tick(0)")
            world_date = cur.fetchone()[0]
            cur.execute("SELECT sw_runtime.anniversary_tick(0,5)")
            stored_anniversary = cur.fetchone()[0]
            cur.execute(
                """
                SELECT c.configuration_id,c.configuration_version,a.activated_tick
                FROM sw_runtime.active_temporal_configuration a
                JOIN sw_runtime.temporal_configuration c
                  USING(configuration_id,configuration_version)
                WHERE a.singleton=1
                """
            )
            active = cur.fetchone()
            cur.execute(
                "SELECT state,player_present,bootstrap_open,world_tick "
                "FROM sw_runtime.state WHERE singleton=1"
            )
            final_runtime = cur.fetchone()
            if active != (CONFIGURATION_ID, CONFIGURATION_VERSION, 0):
                raise SystemExit(f"Active temporal configuration mismatch: {active!r}")
            if stored_anniversary != anniversary_tick:
                raise SystemExit(f"Stored Chief term anniversary differs: {stored_anniversary} != {anniversary_tick}")
            if final_runtime != (0, False, False, 0):
                raise SystemExit(f"Calendar activation changed runtime lifecycle/tick: {final_runtime!r}")
            print(json.dumps({
                "result": "PASS",
                "configuration_id": CONFIGURATION_ID,
                "configuration_version": CONFIGURATION_VERSION,
                "content_sha256": fingerprint,
                "activation_event_id": activation_event_id,
                "tick_zero_utc": "2026-01-01T00:00:00Z",
                "world_date_at_tick_zero": world_date,
                "five_year_anniversary_tick": stored_anniversary,
                "runtime_state": "stopped",
                "player_present": False,
                "bootstrap_open": False,
                "world_tick": 0,
            }, sort_keys=True, default=str))


if __name__ == "__main__":
    main()
