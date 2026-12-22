import unittest

from runtime.security_incidents import (
    SecurityIncidentError,
    open_security_incident,
    record_containment,
    record_recovery,
    record_incident_review,
)


class SecurityIncidentLifecycleTests(unittest.TestCase):
    def _open(self, **changes):
        values = dict(
            incident_id="SEC-INC-001",
            category="suspicious_activity",
            severity="high",
            description="Repeated denied privileged access attempts.",
            actor_ref="service:security-monitor",
            tick=10,
            event_id="SEC-INC-001:DISCOVERY",
            reason="Thresholded monitoring signal requires investigation.",
            evidence_ref="audit-window:2026-12-11T12:00Z",
        )
        values.update(changes)
        return open_security_incident(**values)

    def test_discovery_containment_recovery_and_independent_review(self):
        incident = self._open()
        incident = record_containment(
            incident, actor_ref="npc-director:main", tick=11,
            event_id="SEC-INC-001:CONTAIN", reason="Suspend affected session and preserve evidence.",
            evidence_ref="session-revocation:123",
        )
        incident = record_recovery(
            incident, actor_ref="npc-director:main", tick=12,
            event_id="SEC-INC-001:RECOVER", reason="Restore access after credentials were verified.",
            evidence_ref="session-reissue:456",
        )
        incident = record_incident_review(
            incident, reviewer_ref="player:primary", tick=13,
            event_id="SEC-INC-001:REVIEW", outcome="contained_and_recovered",
            reason="Containment and restoration evidence reviewed independently.",
            evidence_ref="review-record:789",
        )
        self.assertEqual(incident.status, "reviewed")
        self.assertEqual(
            [event.phase for event in incident.events],
            ["discovery", "containment", "recovery", "review"],
        )
        self.assertEqual(incident.events[-1].actor_ref, "player:primary")

    def test_invalid_phase_order_and_nonindependent_review_fail_closed(self):
        incident = self._open()
        with self.assertRaisesRegex(SecurityIncidentError, "contained incident"):
            record_recovery(
                incident, actor_ref="npc-director:main", tick=11,
                event_id="SEC-INC-001:RECOVER", reason="Premature recovery.",
                evidence_ref="evidence:premature",
            )
        with self.assertRaisesRegex(SecurityIncidentError, "independent"):
            record_incident_review(
                record_recovery(
                    record_containment(
                        incident, actor_ref="npc-director:main", tick=11,
                        event_id="SEC-INC-001:CONTAIN", reason="Contain.",
                        evidence_ref="evidence:contain",
                    ),
                    actor_ref="npc-director:main", tick=12,
                    event_id="SEC-INC-001:RECOVER", reason="Recover.",
                    evidence_ref="evidence:recover",
                ),
                reviewer_ref="npc-director:main", tick=13,
                event_id="SEC-INC-001:REVIEW", outcome="confirmed",
                reason="Self-review.", evidence_ref="evidence:review",
            )

    def test_event_ids_ticks_categories_and_evidence_are_validated(self):
        with self.assertRaises(SecurityIncidentError):
            self._open(category="unknown")
        incident = self._open()
        with self.assertRaises(SecurityIncidentError):
            record_containment(
                incident, actor_ref="npc-director:main", tick=9,
                event_id="SEC-INC-001:CONTAIN", reason="Backdated.",
                evidence_ref="evidence:contain",
            )
        contained = record_containment(
            incident, actor_ref="npc-director:main", tick=11,
            event_id="SEC-INC-001:CONTAIN", reason="Contain.",
            evidence_ref="evidence:contain",
        )
        with self.assertRaises(SecurityIncidentError):
            record_recovery(
                contained, actor_ref="npc-director:main", tick=12,
                event_id="SEC-INC-001:CONTAIN", reason="Duplicate event ID.",
                evidence_ref="evidence:recover",
            )
        with self.assertRaises(SecurityIncidentError):
            record_recovery(
                contained, actor_ref="npc-director:main", tick=12,
                event_id="SEC-INC-001:RECOVER", reason="Missing evidence.",
                evidence_ref="",
            )

    def test_incident_record_contains_metadata_and_references_not_payloads(self):
        incident = self._open()
        self.assertEqual(incident.category, "suspicious_activity")
        self.assertEqual(incident.events[0].evidence_ref, "audit-window:2026-12-11T12:00Z")
        self.assertFalse(hasattr(incident, "raw_payload"))
        self.assertFalse(hasattr(incident, "credential"))


if __name__ == "__main__":
    unittest.main()
