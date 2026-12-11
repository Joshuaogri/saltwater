import unittest

from runtime.academy_npc_decisions import (
    RuleBasedAcademyCommandantNPC, RuleBasedAcademyHRNPC,
)


def complete_application():
    return {
        "academy_application_id": "recruit-application:42:2027",
        "age_at_application": 29,
        "identity": {
            "given_name": "Alex", "family_name": "Morgan",
            "email": "alex@example.test", "phone": "555-0100",
            "address": {"city": "Saltwater", "state": "New York"},
        },
        "education": "Bachelor degree",
        "candidate_assessment": {
            "motivation": "I want to serve the community and protect people.",
            "communication_style": "I listen carefully and explain decisions clearly.",
            "teamwork": "I support colleagues and share responsibility.",
            "learning_style": "I learn through practice and feedback.",
            "response_to_feedback": "I listen, reflect, and improve my work.",
            "responsibility_example": "I accepted responsibility, reported the issue, and corrected it.",
            "situational_judgement": "I would assess the risk, protect people, and request appropriate support.",
            "ethical_decision_making": "I would follow the law, preserve evidence, and report misconduct.",
            "written_communication_sample": "I would record facts clearly and distinguish evidence from opinion.",
            "role_interests": ["patrol", "investigations"],
        },
    }


class AcademyNpcDecisionTests(unittest.TestCase):
    def setUp(self):
        self.hr = RuleBasedAcademyHRNPC()
        self.head = RuleBasedAcademyCommandantNPC()

    def test_registrar_recommends_only_after_complete_job_related_evidence(self):
        application = complete_application()
        recommendation = self.hr.review(
            application, npc_ref="npc:academy:academy-registrar",
        )
        self.assertEqual(recommendation.outcome, "recommend_accept")
        self.assertIn("final decision", recommendation.rationale.lower())
        self.assertEqual(
            recommendation.evidence_refs,
            ("academy-application:recruit-application:42:2027",),
        )

    def test_registrar_recommends_rejection_for_incomplete_assessment(self):
        application = complete_application()
        application["candidate_assessment"]["ethical_decision_making"] = ""
        recommendation = self.hr.review(
            application, npc_ref="npc:academy:academy-registrar",
        )
        self.assertEqual(recommendation.outcome, "recommend_reject")
        decision = self.head.decide(
            application, recommendation,
            npc_ref="npc:academy:academy-commandant",
        )
        self.assertEqual(decision.outcome, "reject")

    def test_registrar_recommends_rejection_when_age_is_ineligible(self):
        application = complete_application()
        application["age_at_application"] = 36
        recommendation = self.hr.review(
            application, npc_ref="npc:academy:academy-registrar",
        )
        self.assertEqual(recommendation.outcome, "recommend_reject")
        decision = self.head.decide(
            application, recommendation,
            npc_ref="npc:academy:academy-commandant",
        )
        self.assertEqual(decision.outcome, "reject")
        self.assertIn("age", decision.rationale.lower())

    def test_commandant_alone_records_final_acceptance(self):
        application = complete_application()
        recommendation = self.hr.review(
            application, npc_ref="npc:academy:academy-registrar",
        )
        decision = self.head.decide(
            application, recommendation,
            npc_ref="npc:academy:academy-commandant",
        )
        self.assertEqual(decision.outcome, "accept")
        self.assertIn("BP06", decision.rationale)

    def test_age_alone_does_not_produce_acceptance(self):
        application = complete_application()
        application["candidate_assessment"]["ethical_decision_making"] = ""
        recommendation = self.hr.review(
            application, npc_ref="npc:academy:academy-registrar",
        )
        self.assertEqual(recommendation.outcome, "recommend_reject")
        decision = self.head.decide(
            application, recommendation,
            npc_ref="npc:academy:academy-commandant",
        )
        self.assertEqual(decision.outcome, "reject")

    def test_wrong_academy_npc_cannot_act_in_another_post(self):
        with self.assertRaises(ValueError):
            self.hr.review(complete_application(), npc_ref="npc:academy:academy-commandant")
        with self.assertRaises(ValueError):
            self.head.decide(
                complete_application(), self.hr.review(
                    complete_application(), npc_ref="npc:academy:academy-registrar",
                ), npc_ref="npc:academy:academy-registrar",
            )


if __name__ == "__main__":
    unittest.main()
