import unittest

from runtime.bp26_custody_detention import receive_handover
from runtime.bp26_justice_bridge import (
    BP26JusticeBridgeError, release_under_court_order,
)
from runtime.bp28_courts_outcomes import (
    receive_filing, list_hearing, record_hearing, issue_order,
)


def custody():
    return receive_handover(
        custody_id="CU-COURT", case_ref="CASE-COURT", arrest_ref="AR-COURT",
        person_ref="PERSON-COURT", facility_ref="FAC-1", cell_ref="CELL-1",
        receiving_npc_ref="npc-director:detention-officer",
        arrest_status="COMPLETED", actor_ref="npc-director:booking-officer",
        tick=1, event_id="CU-E1",
    )


def court_order(*, person_ref="PERSON-COURT", order_type="RELEASE"):
    proceeding = receive_filing(
        proceeding_id="COURT-1", court_ref="COURT-A",
        legal_filing_ref="FILING-1", legal_status="FILED",
        charge_ref="CHARGE-1", case_ref="CASE-COURT",
        person_ref=person_ref, actor_ref="npc-director:court-clerk",
        tick=2, event_id="COURT-E1", reason="Filed charge received",
    )
    proceeding = list_hearing(
        proceeding, hearing_ref="HEARING-1", actor_ref="npc-director:court-clerk",
        tick=3, event_id="COURT-E2", reason="Hearing listed",
    )
    proceeding = record_hearing(
        proceeding, outcome="HELD", actor_ref="npc-director:judge",
        tick=4, event_id="COURT-E3", reason="Hearing completed",
    )
    return issue_order(
        proceeding, order_ref="ORDER-1", order_type=order_type,
        actor_ref="npc-director:judge", tick=5, event_id="COURT-E4",
        reason="Court order issued",
    )


class BP26CourtOrderBridgeTests(unittest.TestCase):
    def test_matching_bp28_release_order_releases_bp26_episode(self):
        released = release_under_court_order(
            custody(), court_order(), order_ref="ORDER-1",
            actor_ref="npc-director:release-supervisor", tick=6,
            event_id="CU-E2", reason="Executed court release",
        )
        self.assertEqual(released.status, "RELEASED")
        self.assertIn("ORDER-1", released.events[-1].reason)

    def test_bail_order_is_accepted_as_release_authority(self):
        released = release_under_court_order(
            custody(), court_order(order_type="BAIL"), order_ref="ORDER-1",
            actor_ref="npc-director:release-supervisor", tick=6,
            event_id="CU-E2", reason="Bail conditions satisfied",
        )
        self.assertEqual(released.status, "RELEASED")

    def test_order_for_another_person_or_case_is_rejected(self):
        with self.assertRaisesRegex(BP26JusticeBridgeError, "does not match"):
            release_under_court_order(
                custody(), court_order(person_ref="PERSON-OTHER"),
                order_ref="ORDER-1", actor_ref="npc-director:release-supervisor",
                tick=6, event_id="CU-E2", reason="Wrong person",
            )

    def test_non_release_order_is_not_release_authority(self):
        with self.assertRaisesRegex(BP26JusticeBridgeError, "not a unique bail or release"):
            release_under_court_order(
                custody(), court_order(order_type="OTHER"),
                order_ref="ORDER-1", actor_ref="npc-director:release-supervisor",
                tick=6, event_id="CU-E2", reason="Wrong order type",
            )

    def test_release_cannot_predate_court_order(self):
        with self.assertRaisesRegex(BP26JusticeBridgeError, "before it was issued"):
            release_under_court_order(
                custody(), court_order(), order_ref="ORDER-1",
                actor_ref="npc-director:release-supervisor", tick=4,
                event_id="CU-E2", reason="Premature release",
            )


if __name__ == "__main__":
    unittest.main()
