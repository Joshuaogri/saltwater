import unittest

from runtime.bp26_custody_controls import CustodyControlError, HandoverDecision
from runtime.bp26_custody_detention import receive_handover, release_person
from runtime.bp26_custody_store import (
    PostgresBP26CellProfileResolver,
    PostgresBP26CustodyStore,
    PostgresBP26NPCDirectorHandoverResolver,
    PostgresBP26PlacementRequirementsResolver,
)
from runtime.bp38_record_store import InMemoryRecordStore


FACILITY = "SW-CUSTODY-FAC-001"
CELL = "SW-CUSTODY-CELL-001"
MISSING = object()


def held(custody_id):
    return receive_handover(
        custody_id=custody_id,
        case_ref=f"CASE-{custody_id}",
        arrest_ref=f"ARREST-{custody_id}",
        person_ref=f"PERSON-{custody_id}",
        facility_ref=FACILITY,
        cell_ref=CELL,
        receiving_npc_ref="npc-director:custody-officer",
        arrest_status="COMPLETED",
        actor_ref="npc-director:booking-officer",
        tick=1,
        event_id=f"{custody_id}:received",
    )


class FakeConnection:
    def __init__(self, row):
        self.row = row

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def execute(self, _sql, _params):
        return self

    def fetchone(self):
        return self.row



class PlacementKnowledgeConnection:
    def __init__(self, items):
        self.items = items
        self.current = None

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def execute(self, sql, _params=None):
        if "SELECT world_tick" in sql:
            self.current = (12,)
        else:
            self.current = self.items
        return self

    def fetchone(self):
        return self.current

    def fetchall(self):
        return self.current


class BP26PlacementRequirementsResolverTests(unittest.TestCase):
    def resolver(self, items):
        return PostgresBP26PlacementRequirementsResolver(
            lambda: PlacementKnowledgeConnection(items),
            lambda ref: 42 if ref == "npc:42" else None,
        )

    def test_unknown_requirements_are_explicitly_empty_not_invented(self):
        result = self.resolver([])("npc:42")
        self.assertFalse(result["required_accessibility"])
        self.assertEqual(result["prohibited_separation_groups"], ())
        self.assertEqual(result["source_refs"], ())
        self.assertEqual(result["verified_tick"], 12)

    def test_observed_bp03_facts_produce_person_specific_requirements(self):
        items = [
            ("observed","custody:accessibility_required=true","BP03:FACT:ACCESS",9,10,1.0),
            ("received","custody:separation_prohibited:SEPARATION-A","BP03:FACT:SEPARATION",10,11,0.9),
            ("inferred","custody:separation_prohibited:IGNORED","BP03:FACT:INFERRED",11,11,1.0),
        ]
        result = self.resolver(items)("npc:42")
        self.assertTrue(result["required_accessibility"])
        self.assertEqual(result["prohibited_separation_groups"], ("SEPARATION-A",))
        self.assertEqual(
            result["source_refs"],
            ("BP03:FACT:ACCESS","BP03:FACT:SEPARATION"),
        )

    def test_unknown_or_player_identity_fails_closed(self):
        resolver = self.resolver([])
        with self.assertRaises(Exception):
            resolver("npc:999")
        with self.assertRaises(Exception):
            resolver("player:1")


class BP26CellProfileResolverTests(unittest.TestCase):
    def setUp(self):
        self.records = InMemoryRecordStore()
        self.store = PostgresBP26CustodyStore(self.records)
        self.actor = "npc-director:bp26-cell-profile-resolver"
        self.row = (
            FACILITY, CELL, 2, True, ["STANDARD"], False, 10,
            "BP26:CANONICAL:CUSTODY-FACILITY:001:BP26:CANONICAL:CUSTODY-CELL:001",
            12,
        )

    def resolver(self, row=MISSING):
        return PostgresBP26CellProfileResolver(
            lambda: FakeConnection(self.row if row is MISSING else row),
            self.store,
            actor_ref=self.actor,
        )

    def save(self, record):
        self.store.save(record, actor_ref=self.actor)

    def test_resolves_source_profile_staffing_and_live_occupancy(self):
        self.save(held("CU-1"))
        profile = self.resolver()(FACILITY, CELL)
        self.assertEqual(profile.capacity, 2)
        self.assertEqual(profile.occupied, 1)
        self.assertEqual(profile.staffing_count, 10)
        self.assertEqual(profile.verified_tick, 12)
        self.assertTrue(profile.accessible)
        profile.validate_for_admission(
            facility_ref=FACILITY, cell_ref=CELL, tick=12,
            required_accessibility=True,
        )

    def test_full_cell_is_rejected_from_durable_episode_occupancy(self):
        self.save(held("CU-1"))
        self.save(held("CU-2"))
        profile = self.resolver()(FACILITY, CELL)
        self.assertEqual(profile.occupied, 2)
        with self.assertRaises(CustodyControlError):
            profile.validate_for_admission(
                facility_ref=FACILITY, cell_ref=CELL, tick=12,
            )

    def test_unstaffed_or_closed_facility_fails_closed(self):
        no_staff = (*self.row[:5], True, 0, self.row[7], self.row[8])
        profile = self.resolver(no_staff)(FACILITY, CELL)
        with self.assertRaises(CustodyControlError):
            profile.validate_for_admission(
                facility_ref=FACILITY, cell_ref=CELL, tick=12,
            )

    def test_accessibility_and_separation_requirements_are_enforced(self):
        profile = self.resolver()(FACILITY, CELL)
        with self.assertRaises(CustodyControlError):
            profile.validate_for_admission(
                facility_ref=FACILITY, cell_ref=CELL, tick=12,
                required_accessibility=False,
                prohibited_separation_groups=("STANDARD",),
            )
        inaccessible = (*self.row[:3], False, *self.row[4:])
        profile = self.resolver(inaccessible)(FACILITY, CELL)
        with self.assertRaises(CustodyControlError):
            profile.validate_for_admission(
                facility_ref=FACILITY, cell_ref=CELL, tick=12,
                required_accessibility=True,
            )

    def test_released_records_do_not_occupy_cells(self):
        record = held("CU-RELEASED")
        record = release_person(
            record,
            authority_ref="AUTH-RELEASE-1",
            actor_ref="npc-director:supervisor",
            tick=2,
            event_id="CU-RELEASED:released",
            reason="Release authority confirmed",
        )
        self.save(record)
        profile = self.resolver()(FACILITY, CELL)
        self.assertEqual(profile.occupied, 0)

    def test_unknown_facility_or_cell_returns_no_profile(self):
        self.assertIsNone(self.resolver(None)(FACILITY, CELL))


    def test_npc_director_selects_a_serving_assigned_custody_officer(self):
        profile = self.resolver()(FACILITY, CELL)
        provider = PostgresBP26NPCDirectorHandoverResolver(
            lambda: FakeConnection(("6f224c4c-30fb-464c-92ac-985fd0945674",)),
            lambda facility, cell: profile,
        )
        offer = HandoverDecision(
            offer_ref="OFFER-NPC-1", arrest_ref="AR-NPC-1",
            status="OFFERED", offered_tick=12,
        )
        decision = provider(offer, FACILITY, CELL, 12)
        self.assertEqual(decision.status, "ACCEPTED")
        self.assertEqual(
            decision.receiving_officer_ref,
            "npc-director:personnel:6f224c4c-30fb-464c-92ac-985fd0945674",
        )

    def test_npc_director_rejects_unavailable_cell_and_fails_without_officer(self):
        profile = self.resolver()(FACILITY, CELL)
        unavailable = type(profile)(
            facility_ref=profile.facility_ref, cell_ref=profile.cell_ref,
            capacity=profile.capacity, occupied=profile.capacity,
            staffing_count=profile.staffing_count, accessible=profile.accessible,
            separation_groups=profile.separation_groups, unavailable=False,
            source_ref=profile.source_ref, verified_tick=profile.verified_tick,
        )
        provider = PostgresBP26NPCDirectorHandoverResolver(
            lambda: FakeConnection(("6f224c4c-30fb-464c-92ac-985fd0945674",)),
            lambda facility, cell: unavailable,
        )
        offer = HandoverDecision(
            offer_ref="OFFER-NPC-2", arrest_ref="AR-NPC-2",
            status="OFFERED", offered_tick=12,
        )
        self.assertEqual(provider(offer, FACILITY, CELL, 12).status, "REJECTED")
        no_officer = PostgresBP26NPCDirectorHandoverResolver(
            lambda: FakeConnection(None), lambda facility, cell: profile,
        )
        with self.assertRaises(Exception):
            no_officer(offer, FACILITY, CELL, 12)

    def test_profile_future_tick_is_rejected(self):
        profile = self.resolver()("SW-CUSTODY-FAC-001", CELL)
        with self.assertRaises(CustodyControlError):
            profile.validate_for_admission(
                facility_ref=FACILITY, cell_ref=CELL, tick=11,
            )


if __name__ == "__main__":
    unittest.main()
