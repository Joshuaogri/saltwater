from __future__ import annotations

import unittest

from runtime.bp26_custody_controls import (
    AccessArrangement, BookingIdentity, CustodyCellProfile, CustodyClock, CustodyControlError,
    CustodyMovement, DetentionAuthority, HandoverDecision, HealthcareEvent,
    Placement, PropertyEntry, SafeguardingEvent, SafeguardingReview, validate_owner_links,
)


class BP26HandoverControlTests(unittest.TestCase):
    def test_offer_arrival_acceptance_are_distinct(self):
        offer = HandoverDecision("offer-1", "arrest-1", "OFFERED", 4)
        arrived = offer.arrive(5)
        accepted = arrived.resolve(outcome="ACCEPTED", tick=6,
                                   officer_ref="npc-director:receiving",
                                   reason="Receiving officer accepted")
        self.assertEqual((offer.status, arrived.status, accepted.status),
                         ("OFFERED", "ARRIVED", "ACCEPTED"))

    def test_reject_and_redirect_require_arrival_and_destination(self):
        offer = HandoverDecision("offer-2", "arrest-2", "OFFERED", 1)
        with self.assertRaises(CustodyControlError):
            offer.resolve(outcome="REJECTED", tick=2, officer_ref="npc-director:x", reason="no")
        arrived = offer.arrive(2)
        rejected = arrived.resolve(outcome="REJECTED", tick=3,
                                   officer_ref="npc-director:x", reason="capacity")
        self.assertEqual(rejected.status, "REJECTED")
        with self.assertRaises(CustodyControlError):
            arrived.resolve(outcome="REDIRECTED", tick=3,
                            officer_ref="npc-director:x", reason="redirect")
        redirected = arrived.resolve(outcome="REDIRECTED", tick=3,
                                     officer_ref="npc-director:x", reason="redirect",
                                     redirect_to_ref="facility-2")
        self.assertEqual(redirected.redirect_to_ref, "facility-2")


class BP26BookingAndAuthorityTests(unittest.TestCase):
    def test_booking_correction_preserves_original_belief(self):
        booking = BookingIdentity("booking-1", "npc-director:booking", 3,
                                  "source-1", "DISPUTED", "belief-A", "belief-A",
                                  ("discrepancy-1",))
        corrected = booking.correct(correction_ref="correction-1",
                                    corrected_belief="belief-B", tick=4,
                                    reason="source reconciled")
        self.assertEqual(corrected.original_belief, "belief-A")
        self.assertEqual(corrected.current_belief, "belief-B")
        self.assertEqual(len(corrected.corrections), 1)

    def test_detention_authority_requires_review_and_valid_extension(self):
        authority = DetentionAuthority("authority-1", "decision-maker-1",
                                       "defined fictional scope", (), 10, 20, 40)
        with self.assertRaises(CustodyControlError):
            authority.review(tick=19, next_review_tick=30,
                            decision_ref="decision-1", continued=True)
        reviewed = authority.review(tick=20, next_review_tick=30,
                                    decision_ref="decision-1", continued=True)
        self.assertEqual(reviewed.review_due_tick, 30)
        ended = reviewed.review(tick=30, next_review_tick=31,
                                decision_ref="decision-2", continued=False)
        self.assertEqual(ended.status, "ENDED")

    def test_placement_enforces_capacity_staff_accessibility_and_separation(self):
        place = Placement("facility-1", "cell-1", 2, 1, True, True, "group-A")
        place.validate(required_accessibility=True,
                       prohibited_separation_groups=("group-B",))
        with self.assertRaises(CustodyControlError):
            Placement("facility-1", "cell-1", 1, 1, True, True, "group-A").validate()
        with self.assertRaises(CustodyControlError):
            place.validate(required_accessibility=True,
                           prohibited_separation_groups=("group-A",))


class BP26AuthoritativeCellProfileTests(unittest.TestCase):
    def test_cell_profile_requires_source_capacity_staff_and_tick(self):
        profile = CustodyCellProfile(
            "FAC-1", "CELL-1", 4, 2, 1, True, ("GENERAL",),
            False, "bp04-facility-cell-register:rev-12", 20,
        )
        profile.validate_for_admission(
            facility_ref="FAC-1", cell_ref="CELL-1", tick=21,
            required_accessibility=True,
            prohibited_separation_groups=("HIGH-RISK-SEPARATION",),
        )
        with self.assertRaises(CustodyControlError):
            profile.validate_for_admission(
                facility_ref="FAC-2", cell_ref="CELL-1", tick=21,
            )
        with self.assertRaises(CustodyControlError):
            profile.validate_for_admission(
                facility_ref="FAC-1", cell_ref="CELL-1", tick=19,
            )

    def test_cell_profile_fails_closed_for_full_unstaffed_or_inaccessible_cells(self):
        cases = (
            CustodyCellProfile("F", "C", 1, 1, 1, True, (), False, "src", 1),
            CustodyCellProfile("F", "C", 2, 0, 0, True, (), False, "src", 1),
            CustodyCellProfile("F", "C", 2, 0, 1, False, (), False, "src", 1),
            CustodyCellProfile("F", "C", 2, 0, 1, True, ("SEPARATE",), True, "src", 1),
        )
        for profile in cases:
            with self.subTest(profile=profile):
                with self.assertRaises(CustodyControlError):
                    profile.validate_for_admission(
                        facility_ref="F", cell_ref="C", tick=2,
                        required_accessibility=not profile.accessible,
                        prohibited_separation_groups=("SEPARATE",),
                    )


class BP26SafeguardAndWelfareTests(unittest.TestCase):
    def test_safeguarding_event_requires_basis_and_future_review(self):
        event = SafeguardingEvent("risk-1", "OBSERVATION", "npc-director:staff",
                                  8, "basis-1", "measure-1", 12)
        self.assertEqual(event.review_due_tick, 12)
        with self.assertRaises(CustodyControlError):
            SafeguardingEvent("risk-2", "OBSERVATION", "npc-director:staff",
                              8, "basis-1", "measure-1", 8)


    def test_safeguarding_review_requires_attributed_decision_and_future_deadline(self):
        review = SafeguardingReview(
            "review-1", "risk-1", "MITIGATE", "npc-director:staff",
            12, "review-basis-1", "mitigation-action-1", 18,
        )
        self.assertEqual(review.reviewed_tick, 12)
        self.assertEqual(review.next_review_due_tick, 18)
        closed = SafeguardingReview(
            "review-2", "risk-1", "CLOSE", "npc-director:staff",
            18, "closure-basis", "closure-action", None,
        )
        self.assertEqual(closed.decision, "CLOSE")
        with self.assertRaises(CustodyControlError):
            SafeguardingReview(
                "review-3", "risk-1", "MITIGATE", "npc-director:staff",
                12, "basis", "action", 12,
            )
        with self.assertRaises(CustodyControlError):
            SafeguardingReview(
                "review-4", "risk-1", "CLOSE", "npc-director:staff",
                18, "basis", "action", 20,
            )

    def test_healthcare_event_captures_response_without_diagnosis_field(self):
        event = HealthcareEvent("health-1", "concern-ref", "npc-director:staff",
                                9, "urgent referral initiated",
                                referral_ref="referral-1", emergency=True)
        self.assertTrue(event.emergency)
        self.assertEqual(event.referral_ref, "referral-1")

    def test_access_arrangement_is_authority_and_time_bounded(self):
        item = AccessArrangement("access-1", "LEGAL", "authority-1",
                                 "APPROVED", 10, 20)
        self.assertEqual(item.kind, "LEGAL")
        with self.assertRaises(CustodyControlError):
            AccessArrangement("access-2", "VISIT", "authority-1",
                              "APPROVED", 10, 10)


class BP26PropertyMovementClockTests(unittest.TestCase):
    def test_personal_property_and_bp23_exhibits_are_distinct(self):
        personal = PropertyEntry("property-1", "PERSONAL", "description-1", 1)
        self.assertEqual(personal.kind, "PERSONAL")
        with self.assertRaises(CustodyControlError):
            PropertyEntry("property-2", "EXHIBIT_REFERENCE", "description-2", 1)
        exhibit = PropertyEntry("property-3", "EXHIBIT_REFERENCE",
                                "description-3", 1, "bp23:exhibit:4")
        self.assertEqual(exhibit.sealed_or_exhibit_ref, "bp23:exhibit:4")

    def test_movement_requires_authority_and_acknowledgement_is_explicit(self):
        movement = CustodyMovement("move-1", "facility-1", "cell-1",
                                   "facility-2", "cell-2", "authority-1",
                                   "npc-director:escort", 12)
        self.assertIsNone(movement.receiving_ack_ref)

    def test_custody_clock_excludes_pause_time(self):
        clock = CustodyClock(start_tick=10)
        self.assertEqual(clock.elapsed(20, is_paused=False), 10)
        paused = CustodyClock(start_tick=10, paused_at_tick=15)
        self.assertEqual(paused.elapsed(20, is_paused=True), 5)
        resumed = CustodyClock(start_tick=10, accumulated_paused_ticks=5)
        self.assertEqual(resumed.elapsed(25, is_paused=False), 10)

    def test_owner_link_validation_rejects_mismatched_case_or_person(self):
        class Arrest:
            status = "COMPLETED"
            person_ref = "person-1"
            case_ref = "case-1"
        validate_owner_links(person_ref="person-1", arrest_ref="arrest-1",
                             case_ref="case-1",
                             person_exists=lambda ref: ref == "person-1",
                             arrest_lookup=lambda ref: Arrest())
        with self.assertRaises(CustodyControlError):
            validate_owner_links(person_ref="person-2", arrest_ref="arrest-1",
                                 case_ref="case-1",
                                 person_exists=lambda ref: ref == "person-1",
                                 arrest_lookup=lambda ref: Arrest())


if __name__ == "__main__":
    unittest.main()
