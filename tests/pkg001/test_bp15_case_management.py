"""BP15 minimal case lifecycle acceptance tests."""
import unittest

from runtime.bp15_case_management import (
    CaseManagementError, assign_case, create_case, transition_case,
)


class BP15CaseManagementTests(unittest.TestCase):
    def setUp(self):
        self.case = create_case(
            case_id="SW-CASE-0001", title="Warehouse incident review",
            creation_basis="BP12 incident reported for investigation",
            actor_ref="npc-director:registrar", tick=12,
            owner_ref="npc-director:investigator-1",
            incident_refs=("BP12:INC-100", "BP12:INC-101", "BP12:INC-100"),
            classification_decision_id="BP13:DEC-44",
        )

    def test_case_creation_links_sources_without_copying_them(self):
        self.assertEqual(self.case.state, "REGISTERED")
        self.assertEqual(self.case.incident_refs, ("BP12:INC-100", "BP12:INC-101"))
        self.assertEqual(self.case.classification_decision_id, "BP13:DEC-44")
        self.assertEqual(self.case.owner_ref, "npc-director:investigator-1")
        self.assertEqual(self.case.events[0].event_type, "CASE_REGISTERED")

    def test_simple_case_lifecycle_and_reopening_preserve_history(self):
        case = transition_case(
            self.case, event_id="E002", new_state="ACTIVE",
            actor_ref="npc-director:supervisor", tick=13, reason="Allocated for action",
        )
        case = transition_case(
            case, event_id="E003", new_state="CLOSED",
            actor_ref="player", tick=20, reason="Authorised administrative closure",
        )
        case = transition_case(
            case, event_id="E004", new_state="ACTIVE",
            actor_ref="player", tick=24, reason="New material received",
        )
        self.assertEqual(case.state, "ACTIVE")
        self.assertEqual([e.event_type for e in case.events][-1], "CASE_REOPENED")
        self.assertEqual(len(case.events), 4)
        self.assertEqual(case.events[-2].new_state, "CLOSED")

    def test_owner_transfer_is_attributable_and_append_only(self):
        updated = assign_case(
            self.case, owner_ref="npc-director:investigator-2",
            actor_ref="npc-director:supervisor", tick=14,
            reason="Workload reassignment", event_id="E002",
        )
        self.assertEqual(updated.owner_ref, "npc-director:investigator-2")
        self.assertEqual(len(updated.events), 2)
        self.assertEqual(self.case.owner_ref, "npc-director:investigator-1")

    def test_invalid_transitions_and_duplicate_events_are_rejected(self):
        with self.assertRaises(CaseManagementError):
            transition_case(
                self.case, event_id="E002", new_state="ACTIVE",
                actor_ref="player", tick=11, reason="Bad chronology",
            )
        active = transition_case(
            self.case, event_id="E002", new_state="ACTIVE",
            actor_ref="player", tick=13, reason="Valid activation",
        )
        with self.assertRaises(CaseManagementError):
            transition_case(
                active, event_id="E002", new_state="CLOSED",
                actor_ref="player", tick=14, reason="Duplicate event",
            )

    def test_invalid_actor_and_missing_creation_basis_are_rejected(self):
        with self.assertRaises(PermissionError):
            create_case(
                case_id="C2", title="Test", creation_basis="Basis",
                actor_ref="untrusted:actor", tick=0,
            )
        with self.assertRaises(CaseManagementError):
            create_case(
                case_id="C2", title="Test", creation_basis="",
                actor_ref="player", tick=0,
            )

    def test_case_records_are_immutable(self):
        updated = transition_case(
            self.case, event_id="E002", new_state="ACTIVE",
            actor_ref="player", tick=13, reason="Begin work",
        )
        self.assertEqual(self.case.state, "REGISTERED")
        self.assertEqual(updated.state, "ACTIVE")


if __name__ == "__main__":
    unittest.main()
