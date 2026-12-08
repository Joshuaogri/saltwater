"""Disposable PostgreSQL end-to-end acceptance for the approved opening BP05 Chief route."""
from __future__ import annotations

import os
import unittest
from uuid import UUID

import psycopg

from runtime.chief_appointment import PostgresChiefAppointmentService
from runtime.chief_selection_store import PostgresChiefSelectionStore
from runtime.bp07_service_year import PostgresServiceYearReader
from runtime.kernel import PostgresRuntimeStore, RuntimeKernel
from runtime.temporal import PostgresTemporalConfigurationStore


def connect():
    url = os.environ.get("DATABASE_URL")
    if not url:
        raise RuntimeError("DATABASE_URL is required for disposable opening Chief acceptance")
    if "saltwater_test" not in url:
        raise RuntimeError("opening Chief acceptance refuses databases other than saltwater_test")
    return psycopg.connect(url)


class OpeningChiefPostgresAcceptance(unittest.TestCase):
    def test_npc_director_opening_selection_and_appointment_use_actual_418_person_cohort(self):
        runtime = RuntimeKernel(PostgresRuntimeStore(connect))
        temporal = PostgresTemporalConfigurationStore(connect)
        service_years = PostgresServiceYearReader(connect, temporal, runtime)
        selection = PostgresChiefSelectionStore(connect, service_years, runtime)
        appointment = PostgresChiefAppointmentService(
            connect, selection, service_years, runtime, temporal
        )

        state = runtime.status()
        self.assertEqual(state.world_tick, 0)
        self.assertFalse(state.player_present)
        self.assertFalse(state.bootstrap_open)

        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("""
                    SELECT count(*)
                    FROM sw_police.personnel p
                    JOIN sw_police.personnel_service_at_tick(p.personnel_id,0) s
                      ON s.personnel_category='sworn_officer'
                     AND s.service_state='active'
                    JOIN sw_police.career_episode ce
                      ON ce.personnel_id=p.personnel_id
                     AND ce.player_id IS NULL
                     AND ce.career_status='active'
                    JOIN sw_police.career_rank_assignment ra
                      ON ra.personnel_id=p.personnel_id
                     AND ra.assignment_type='substantive'
                     AND ra.effective_from_tick<=0
                     AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>0)
                    JOIN sw_police.rank_definition rd
                      ON rd.rank_code=ra.rank_code AND rd.rank_order=1
                """)
                self.assertEqual(cur.fetchone()[0], 418)
                cur.execute("SELECT count(*) FROM sw_police.chief_term")
                self.assertEqual(cur.fetchone()[0], 0)

        result = appointment.appoint(opening_initialisation=True)
        self.assertIsNone(result.selection_cycle_id)
        self.assertEqual(result.effective_tick, 0)
        self.assertEqual(result.selection.selection_route, "highest_rank_below_30_years")
        self.assertEqual(result.selection.selected_service_year, 1)
        self.assertEqual(len(result.selection.shortlist_personnel_ids), 1)
        selected_id = UUID(result.selection.selected_personnel_id)

        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("""
                    SELECT t.term_number,t.starts_at_tick,t.ends_at_tick_exclusive,
                           t.temporal_configuration_id,t.temporal_configuration_version,
                           a.personnel_id,rd.rank_order
                    FROM sw_police.chief_term t
                    JOIN sw_police.career_post_appointment a
                      ON a.position_appointment_id=t.position_appointment_id
                    JOIN sw_police.career_rank_assignment ra
                      ON ra.personnel_id=a.personnel_id
                     AND ra.assignment_type='substantive'
                     AND ra.effective_from_tick<=0
                     AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>0)
                    JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
                """)
                row = cur.fetchone()
                self.assertIsNotNone(row)
                self.assertEqual(row[0], 1)
                self.assertEqual(row[1], 0)
                self.assertGreater(row[2], 0)
                self.assertEqual(row[3], "saltwater-gregorian")
                self.assertEqual(row[4], 1)
                self.assertEqual(row[5], selected_id)
                self.assertEqual(row[6], 1)
                cur.execute("""
                    SELECT count(*)
                    FROM sw_police.career_rank_assignment ra
                    JOIN sw_police.personnel_service_at_tick(ra.personnel_id,0) s
                      ON s.personnel_category='sworn_officer'
                    JOIN sw_police.rank_definition rd ON rd.rank_code=ra.rank_code
                    WHERE ra.assignment_type='substantive'
                      AND ra.effective_from_tick<=0
                      AND (ra.effective_to_tick IS NULL OR ra.effective_to_tick>0)
                      AND rd.rank_order=1
                """)
                self.assertEqual(cur.fetchone()[0], 418)
                cur.execute("SELECT count(*) FROM sw_police.chief_term")
                self.assertEqual(cur.fetchone()[0], 1)

        replay = appointment.appoint(opening_initialisation=True)
        self.assertEqual(replay.position_appointment_id, result.position_appointment_id)
        self.assertEqual(replay.event_id, result.event_id)
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT count(*) FROM sw_police.chief_term")
                self.assertEqual(cur.fetchone()[0], 1)


if __name__ == "__main__":
    unittest.main()
