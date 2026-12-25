"""Register and activate the player-approved BP37-04 Gregorian UTC calendar at tick zero."""
from __future__ import annotations

import calendar
import json
import os
import psycopg

CONFIG_ID = "saltwater-gregorian"
CONFIG_VERSION = 1
ACTOR = "domain:opening-establishment"
REGISTER_APPROVAL = "BP30:OPENING:DECISION:REGISTER_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1"
ACTIVATE_APPROVAL = "BP30:OPENING:DECISION:ACTIVATE_TEMPORAL_CONFIGURATION:SALTWATER-GREGORIAN-V1"
SOURCE = "docs/implementation/design-decisions/BP37-04-gregorian-calendar-and-utc.md"
ACTIVATION_IDEMPOTENCY = "BP37:OPENING:CALENDAR:ACTIVATION:SALTWATER-GREGORIAN-V1"


def gregorian_month_cycle() -> list[list[int]]:
    cycle = []
    for year in range(2026, 2426):
        leap = year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)
        cycle.append([31, 29 if leap else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31])
    return cycle


def main() -> None:
    if os.environ.get("SALTWATER_PRODUCTION_IMPORT_AUTHORIZED", "").lower() != "true":
        raise SystemExit("BP37-04 calendar registration requires the controlled BP08 opening authorisation")
    payload = {
        "format": "saltwater.temporal-configuration",
        "format_version": 1,
        "configuration_id": CONFIG_ID,
        "configuration_version": CONFIG_VERSION,
        "epoch_tick": 0,
        "ticks_per_day": 1440,
        "calendar": {
            "calendar_id": CONFIG_ID,
            "version": CONFIG_VERSION,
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
    with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
        with conn.cursor() as cur:
            db = cur.execute("SELECT current_database()").fetchone()[0]
            if db != "neondb":
                raise SystemExit(f"Refusing calendar activation outside neondb: {db}")
            runtime = cur.execute(
                "SELECT state,player_present,bootstrap_open,world_tick FROM sw_runtime.state WHERE singleton=1"
            ).fetchone()
            if runtime != (0, False, False, 0):
                raise SystemExit(f"BP37-04 calendar requires stopped, player-absent, bootstrap-closed tick zero: {runtime}")
            authorised = cur.execute(
                """SELECT
                  sw_governance.decision_authorises(%s,%s,'register_temporal_configuration',
                    'temporal_configuration',%s,0)
                  AND
                  sw_governance.decision_authorises(%s,%s,'activate_temporal_configuration',
                    'temporal_configuration',%s,0)""",
                (REGISTER_APPROVAL, ACTOR, f"{CONFIG_ID}:{CONFIG_VERSION}",
                 ACTIVATE_APPROVAL, ACTOR, f"{CONFIG_ID}:{CONFIG_VERSION}"),
            ).fetchone()[0]
            if not authorised:
                raise SystemExit("BP30 register/activate authority is not approved for this exact calendar")
            cur.execute("SET ROLE sw_runtime_owner")
            cur.execute(
                """SELECT sw_runtime.register_temporal_configuration(
                     %s,%s,%s::jsonb,%s,%s,%s
                   )""",
                (CONFIG_ID, CONFIG_VERSION, json.dumps(payload, separators=(",", ":"), sort_keys=True),
                 ACTOR, REGISTER_APPROVAL, SOURCE),
            )
            fingerprint = cur.fetchone()[0]
            cur.execute(
                """SELECT sw_runtime.activate_temporal_configuration(
                     %s,%s,0,%s,%s,%s
                   )""",
                (CONFIG_ID, CONFIG_VERSION, ACTIVATION_IDEMPOTENCY, ACTOR, ACTIVATE_APPROVAL),
            )
            activation_event_id = cur.fetchone()[0]
            cur.execute("RESET ROLE")
            date_at_zero = cur.execute("SELECT sw_runtime.world_date_at_tick(0)").fetchone()[0]
            five_year_term_end = cur.execute("SELECT sw_runtime.anniversary_tick(0,5)").fetchone()[0]
            active = cur.execute(
                """SELECT configuration_id,configuration_version,activated_tick,activation_event_id
                   FROM sw_runtime.active_temporal_configuration WHERE singleton=1"""
            ).fetchone()
            if active != (CONFIG_ID, CONFIG_VERSION, 0, activation_event_id):
                raise SystemExit(f"Active calendar pointer did not reconcile: {active}")
            conn.commit()
    if date_at_zero.get("year") != 2026 or date_at_zero.get("month") != 1 or date_at_zero.get("day") != 1:
        raise SystemExit(f"BP37-04 epoch mismatch: {date_at_zero}")
    print(json.dumps({
        "status": "passed",
        "configuration_id": CONFIG_ID,
        "configuration_version": CONFIG_VERSION,
        "content_sha256": fingerprint,
        "activation_event_id": activation_event_id,
        "epoch": date_at_zero,
        "five_calendar_year_chief_term_end_exclusive_tick": five_year_term_end,
        "ticks_per_day": 1440,
        "timezone": "UTC+0",
        "production_write": True,
    }, sort_keys=True))


if __name__ == "__main__":
    main()
