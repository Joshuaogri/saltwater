"""Deterministic Academy NPC screening and final-decision policies.

These are job-related administrative game rules, not psychological diagnoses.
The Registrar checks completeness and evidence quality; the Commandant makes
an independent final decision. Age is one eligibility gate, never the sole
acceptance criterion.
"""
from __future__ import annotations

from runtime.academy_recruitment import HRRecommendation, HeadDecision


_ASSESSMENT_FIELDS = (
    "motivation",
    "communication_style",
    "teamwork",
    "learning_style",
    "response_to_feedback",
    "responsibility_example",
    "situational_judgement",
    "ethical_decision_making",
    "written_communication_sample",
)


def _words(value: object) -> int:
    return len(value.split()) if isinstance(value, str) else 0


def _application_gaps(application: dict) -> tuple[str, ...]:
    identity = application.get("identity")
    if not isinstance(identity, dict):
        identity = {}
    address = identity.get("address")
    if not isinstance(address, dict):
        address = {}
    assessment = application.get("candidate_assessment")
    if not isinstance(assessment, dict):
        assessment = {}
    required = {
        "given name": identity.get("given_name"),
        "family name": identity.get("family_name"),
        "email": identity.get("email"),
        "phone": identity.get("phone"),
        "city": address.get("city"),
        "state": address.get("state"),
        "education": application.get("education"),
        "motivation": assessment.get("motivation"),
        "communication approach": assessment.get("communication_style"),
        "teamwork example": assessment.get("teamwork"),
        "learning approach": assessment.get("learning_style"),
        "response to feedback": assessment.get("response_to_feedback"),
        "responsibility example": assessment.get("responsibility_example"),
        "situational judgement": assessment.get("situational_judgement"),
        "ethical decision": assessment.get("ethical_decision_making"),
        "written communication": assessment.get("written_communication_sample"),
    }
    gaps = [name for name, value in required.items()
            if not isinstance(value, str) or not value.strip()]
    interests = assessment.get("role_interests")
    if not isinstance(interests, list) or not interests:
        gaps.append("role interests")
    return tuple(gaps)


class RuleBasedAcademyHRNPC:
    """Registrar NPC: completeness, age gate and minimum evidence-detail review."""

    def review(self, application: dict, *, npc_ref: str) -> HRRecommendation:
        if npc_ref != "npc:academy:academy-registrar":
            raise ValueError("only the named Academy Registrar may perform HR review")
        age = application.get("age_at_application")
        if type(age) is not int or age < 0 or age > 35:
            return HRRecommendation(
                "recommend_reject",
                "Registrar recommendation: reject. The submitted date-of-birth evidence does not establish recruit eligibility (maximum age 35). The Academy Commandant must record the final decision.",
            )
        gaps = _application_gaps(application)
        if gaps:
            return HRRecommendation(
                "recommend_reject",
                "Registrar recommendation: reject. Required application or assessment evidence is missing: " + ", ".join(gaps) + ". The Academy Commandant must record the final decision.",
            )
        assessment = application["candidate_assessment"]
        short_answers = [
            label for key, label in (
                ("situational_judgement", "situational judgement"),
                ("ethical_decision_making", "ethical decision"),
                ("responsibility_example", "responsibility example"),
            )
            if _words(assessment.get(key)) < 8
        ]
        if short_answers:
            return HRRecommendation(
                "recommend_reject",
                "Registrar recommendation: reject. Required job-related assessment responses do not meet the minimum detail standard: " + ", ".join(short_answers) + ". The Academy Commandant must record the final decision.",
            )
        application_id = application.get("academy_application_id")
        evidence_refs = (
            (f"academy-application:{application_id}",)
            if isinstance(application_id, str) and application_id else ()
        )
        return HRRecommendation(
            "recommend_accept",
            "Registrar review complete: eligibility, required application fields and minimum job-related assessment evidence are present. This is a recommendation only; the Academy Commandant retains the final decision.",
            evidence_refs,
        )


class RuleBasedAcademyCommandantNPC:
    """Commandant NPC: independently applies the final Academy admissions gate."""

    def decide(
        self, application: dict, recommendation: HRRecommendation, *, npc_ref: str,
    ) -> HeadDecision:
        if npc_ref != "npc:academy:academy-commandant":
            raise ValueError("only the Academy Commandant may make the final decision")
        age = application.get("age_at_application")
        if type(age) is not int or age < 0 or age > 35:
            return HeadDecision(
                "reject",
                "Final decision: the recruit age eligibility requirement was not met.",
            )
        if recommendation.outcome != "recommend_accept":
            return HeadDecision(
                "reject",
                "Final decision: the Registrar did not recommend the application for acceptance.",
            )
        gaps = _application_gaps(application)
        if gaps:
            return HeadDecision(
                "reject",
                "Final decision: required application or assessment evidence remains incomplete.",
            )
        assessment = application["candidate_assessment"]
        if any(_words(assessment.get(key)) < 8 for key in (
            "situational_judgement", "ethical_decision_making", "responsibility_example",
        )):
            return HeadDecision(
                "reject",
                "Final decision: the required job-related assessment responses did not meet the minimum detail standard.",
            )
        return HeadDecision(
            "accept",
            "Final decision: the application meets the recruit entry requirements and the Registrar's evidence-based recommendation is accepted. Appointment remains subject to the existing BP06 authorised supervisor and recruitment-approver safeguards.",
        )
