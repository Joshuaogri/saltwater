"""Real PostgreSQL acceptance for BP33 NPC vacancy generation.

Runs only in the disposable PostgreSQL workflow. Never targets production Neon.
"""
from __future__ import annotations

import os

import psycopg

from runtime.bp33_civilian_vacancy_generator import (
    PostgresBP33CivilianVacancyGenerator,
    staffing_demand_from_employee_band,
)


def main() -> None:
    database_url = os.environ.get("DATABASE_URL")
    if not database_url:
        raise RuntimeError("DATABASE_URL is required for disposable BP33 acceptance")

    business_id = "SWBIZ-BP33-VACANCY-TEST"
    establishment_id = "SWEST-BP33-VACANCY-TEST"
    requisition_id = "CIVREQ-SWBIZ-BP33-VACANCY-TEST-50"

    with psycopg.connect(database_url) as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                INSERT INTO sw_property.business
                  (business_id,display_name,sector,status,primary_establishment_id,
                   source_dataset,employee_band)
                VALUES (%s,%s,%s,%s,NULL,%s,%s)
                """,
                (business_id, "BP33 vacancy test employer", "retail_trade",
                 "active", "bp33:vacancy-test", "1-4"),
            )
            cur.execute(
                """
                INSERT INTO sw_property.establishment
                  (establishment_id,business_id,display_name,establishment_type,
                   status,source_dataset)
                VALUES (%s,%s,%s,%s,%s,%s)
                """,
                (establishment_id, business_id, "BP33 vacancy test establishment",
                 "retail", "active", "bp33:vacancy-test"),
            )
            cur.execute(
                "UPDATE sw_property.business SET primary_establishment_id=%s WHERE business_id=%s",
                (establishment_id, business_id),
            )
            cur.execute(
                """
                INSERT INTO sw_property.business_daily_schedule
                  (business_schedule_id,business_id,establishment_id,day_of_week,
                   day_number,operating_status,is_open_to_customers,
                   customer_open_time,customer_close_time,service_window,
                   staff_shift_pattern,delivery_window_start,delivery_window_end,
                   emergency_contact_route,valid_from_tick,valid_to_tick,
                   source_generator,source_dataset)
                VALUES
                  ('BP33-VACANCY-TEST-MON',%s,%s,'monday',0,'open',true,
                   '09:00','17:00','customer_service','weekday',NULL,NULL,
                   'business_contact',1,NULL,'bp33-test','bp33:vacancy-test')
                """,
                (business_id, establishment_id),
            )

    generator = PostgresBP33CivilianVacancyGenerator(
        read_connect=lambda: psycopg.connect(database_url),
        command_connect=lambda: psycopg.connect(database_url),
        authorize=lambda action, resource, purpose: (
            action == "npc.employment.requisition.open"
            and resource == f"employer:{business_id}"
            and purpose == "bp33_staffing_generation"
        ),
        staffing_demand_for=staffing_demand_from_employee_band,
    )
    result = generator.run_cycle(world_tick=50)
    assert result["status"] == "vacancy_opened", result
    assert result["opened"] == 1, result
    assert result["requisition_id"] == requisition_id, result

    replay = generator.run_cycle(world_tick=50)
    # Existing open vacancy is counted before planning; the second cycle does
    # not call the writer or create a duplicate requisition.
    assert replay["status"] == "no_vacancy_needed", replay
    assert replay["opened"] == 0, replay

    with psycopg.connect(database_url) as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT count(*),min(requisition_status),min(occupation_id),
                       min(career_level),min(schedule_template_id),
                       min(weekly_hours),min(actor_ref),
                       (SELECT skill_ids FROM sw_hr.civilian_requisition WHERE requisition_id=%s)
                FROM sw_hr.civilian_requisition
                WHERE requisition_id=%s
                """,
                (requisition_id, requisition_id),
            )
            row = cur.fetchone()
    assert row == (1,"open","OCC-RET-001","entry","standard_day",40,"npc-director:main",["customer_service","communication","teamwork","food_safety"]), row
    print("PASS: actual BP04 business employee band and schedule produced one idempotent BP33 NPC vacancy in PostgreSQL")


if __name__ == "__main__":
    main()
