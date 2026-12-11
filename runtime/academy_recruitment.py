"""NPC-led Academy recruitment workflow.

Submission is routed to a staffed Academy HR NPC. HR recommends; the Academy
Head NPC alone makes the final decision. This service deliberately delegates
persistence, NPC identity/authority, and appointment to trusted adapters.
It never creates NPC identities or bypasses the canonical appointment guard.
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Any, Mapping, Protocol


class AcademyWorkflowError(RuntimeError):
    """The Academy recruitment workflow could not safely progress."""


@dataclass(frozen=True, slots=True)
class HRRecommendation:
    outcome: str
    rationale: str
    evidence_refs: tuple[str, ...] = ()


@dataclass(frozen=True, slots=True)
class HeadDecision:
    outcome: str
    rationale: str


class AcademyRecruitmentRepository(Protocol):
    def get_submitted_application(self, application_id: str) -> dict | None: ...
    def enqueue_for_hr(self, application_id: str, *, due_at: datetime, idempotency_key: str) -> None: ...
    def record_hr_recommendation(self, application_id: str, *, npc_ref: str, recommendation: HRRecommendation, recorded_at: datetime) -> None: ...
    def record_head_decision(self, application_id: str, *, npc_ref: str, decision: HeadDecision, recorded_at: datetime) -> None: ...


class AcademyStaffDirectory(Protocol):
    def resolve_active_npc(self, role: str) -> str | None: ...


class PostgresAcademyStaffDirectory:
    """Resolve Academy HR/Head from effective BP05/BP08 authorised posts.

    Position codes and the Academy component ID are supplied by trusted
    deployment configuration after they have been verified against the
    authoritative organisation register. No NPC or post is created here.
    """

    def __init__(self, connect, *, academy_component_id: str,
                 role_position_codes: Mapping[str, str]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        if not isinstance(academy_component_id, str) or not academy_component_id.strip():
            raise ValueError("the authoritative Academy component ID is required")
        expected = {AcademyRecruitmentWorkflow.HR_ROLE, AcademyRecruitmentWorkflow.HEAD_ROLE}
        if set(role_position_codes) != expected:
            raise ValueError("configure exactly the Academy HR and Academy Head position codes")
        codes = {}
        for role, code in role_position_codes.items():
            if not isinstance(code, str) or not code.strip() or len(code) > 80:
                raise ValueError(f"a verified position code is required for {role}")
            codes[role] = code.strip()
        if len(set(codes.values())) != len(codes):
            raise ValueError("Academy HR and Academy Head must resolve to distinct authorised position codes")
        self._connect = connect
        self._academy_component_id = academy_component_id.strip()
        self._role_position_codes = codes

    def resolve_active_npc(self, role: str) -> str | None:
        position_code = self._role_position_codes.get(role)
        if position_code is None:
            return None
        conn = self._connect()
        try:
            with conn.cursor() as cur:
                cur.execute(
                    """
                    WITH current_tick AS (
                      SELECT world_tick FROM sw_runtime.state WHERE singleton=true
                    )
                    SELECT DISTINCT person.person_id
                    FROM sw_police.position_definition position
                    JOIN sw_police.authorised_post post
                      ON post.position_id=position.position_id
                    JOIN sw_police.career_post_appointment appointment
                      ON appointment.post_id=post.post_id
                     AND appointment.appointment_type='substantive'
                    JOIN sw_police.career_episode career
                      ON career.career_id=appointment.career_id
                     AND career.personnel_id=appointment.personnel_id
                     AND career.player_id IS NULL
                     AND career.career_status='active'
                    JOIN sw_police.personnel_service_engagement service
                      ON service.personnel_id=appointment.personnel_id
                     AND service.is_primary
                     AND service.service_state='active'
                    JOIN sw_police.personnel personnel
                      ON personnel.personnel_id=appointment.personnel_id
                    JOIN sw_people.person person
                      ON person.person_id=personnel.person_id
                    CROSS JOIN current_tick tick
                    WHERE position.position_code=%s
                      AND sw_police.authorised_post_component_owner_at(
                            post.post_id,tick.world_tick
                          )=%s
                      AND appointment.effective_from_tick<=tick.world_tick
                      AND (appointment.effective_to_tick IS NULL
                           OR appointment.effective_to_tick>=tick.world_tick)
                      AND service.effective_from_tick<=tick.world_tick
                      AND (service.effective_to_tick IS NULL
                           OR service.effective_to_tick>=tick.world_tick)
                      AND NOT EXISTS (
                        SELECT 1 FROM sw_player.identity_binding binding
                        WHERE binding.person_id=person.person_id
                      )
                    ORDER BY person.person_id
                    """,
                    (position_code, self._academy_component_id),
                )
                rows = cur.fetchall()
            # Ambiguous staffing is treated as vacant; never choose arbitrarily.
            if len(rows) != 1:
                return None
            person_id = rows[0][0]
            if type(person_id) is not int or person_id < 1:
                return None
            return f"person:{person_id}"
        finally:
            conn.close()


class AcademyHRNPC(Protocol):
    def review(self, application: dict, *, npc_ref: str) -> HRRecommendation: ...


class AcademyHeadNPC(Protocol):
    def decide(self, application: dict, recommendation: HRRecommendation, *, npc_ref: str) -> HeadDecision: ...


class RecruitAppointment(Protocol):
    def appoint_after_academy_approval(self, application_id: str, *, academy_head_ref: str, idempotency_key: str) -> Any: ...


class AcademyRecruitmentWorkflow:
    """Coordinate one submitted application through HR and Academy Head NPCs."""

    HR_ROLE = "academy_hr_officer"
    HEAD_ROLE = "academy_head"
    DECISIONS = frozenset({"accept", "reject"})
    RECOMMENDATIONS = frozenset({"recommend_accept", "recommend_reject", "refer"})

    def __init__(self, repository: AcademyRecruitmentRepository,
                 staff: AcademyStaffDirectory, hr_npc: AcademyHRNPC,
                 head_npc: AcademyHeadNPC, appointment: RecruitAppointment,
                 *, decision_window: timedelta = timedelta(hours=24)):
        if decision_window != timedelta(hours=24):
            raise ValueError("Academy recruitment decision deadline must remain 24 hours")
        self.repository = repository
        self.staff = staff
        self.hr_npc = hr_npc
        self.head_npc = head_npc
        self.appointment = appointment
        self.decision_window = decision_window

    @staticmethod
    def _now(value: datetime | None) -> datetime:
        result = value or datetime.now(timezone.utc)
        if result.tzinfo is None or result.utcoffset() is None:
            raise ValueError("workflow timestamps must be timezone-aware")
        return result.astimezone(timezone.utc)

    def application_submitted(self, application_id: str, *, submitted_at: datetime | None = None) -> datetime:
        if not isinstance(application_id, str) or not application_id.strip():
            raise ValueError("application_id is required")
        application = self.repository.get_submitted_application(application_id)
        if application is None or application.get("decision_status") != "pending":
            raise AcademyWorkflowError("only a saved pending application can enter Academy HR review")
        submitted = self._now(submitted_at or datetime.fromisoformat(application["submitted_at"]))
        due_at = submitted + self.decision_window
        self.repository.enqueue_for_hr(
            application_id, due_at=due_at,
            idempotency_key=f"academy-hr-intake:{application_id}",
        )
        return due_at

    def process_application(self, application_id: str, *, now: datetime | None = None) -> str:
        """Run HR review, Head decision, and guarded appointment in that order.

        The repository methods must be append-only/idempotent. Missing NPC
        staffing or a referral leaves the application queued for retry.
        """
        instant = self._now(now)
        application = self.repository.get_submitted_application(application_id)
        if application is None:
            raise AcademyWorkflowError("application not found")
        status = application.get("academy_workflow_status", "awaiting_hr")
        if status in {"rejected", "appointed"}:
            return status
        if status == "accepted":
            # The Head's approval is durable before appointment. If the guarded
            # appointment adapter failed transiently, retry that same approval;
            # never ask HR or the Head to make a second decision.
            head_ref = application.get("academy_head_npc_ref")
            if not head_ref:
                raise AcademyWorkflowError("accepted application is missing its recorded Academy Head")
            self.appointment.appoint_after_academy_approval(
                application_id, academy_head_ref=head_ref,
                idempotency_key=f"academy-approved-appointment:{application_id}",
            )
            return "appointed"

        stored = application.get("academy_hr_recommendation")
        if status == "awaiting_academy_head":
            if isinstance(stored, HRRecommendation):
                recommendation = stored
            elif isinstance(stored, dict):
                recommendation = HRRecommendation(
                    stored.get("outcome", ""), stored.get("rationale", ""),
                    tuple(stored.get("evidence_refs") or ()),
                )
            else:
                raise AcademyWorkflowError("awaiting Academy Head status has no persisted HR recommendation")
            if recommendation.outcome not in self.RECOMMENDATIONS or recommendation.outcome == "refer":
                raise AcademyWorkflowError("persisted HR recommendation is invalid for Academy Head review")
        else:
            hr_ref = self.staff.resolve_active_npc(self.HR_ROLE)
            if not hr_ref:
                return "awaiting_hr_staff"
            recommendation = self.hr_npc.review(application, npc_ref=hr_ref)
            if not isinstance(recommendation, HRRecommendation) or recommendation.outcome not in self.RECOMMENDATIONS:
                raise AcademyWorkflowError("Academy HR NPC returned an invalid recommendation")
            self.repository.record_hr_recommendation(
                application_id, npc_ref=hr_ref, recommendation=recommendation,
                recorded_at=instant,
            )
            if recommendation.outcome == "refer":
                return "awaiting_hr_follow_up"

        head_ref = self.staff.resolve_active_npc(self.HEAD_ROLE)
        if not head_ref:
            return "awaiting_academy_head"
        # Reload after HR's append-only update so the Head sees the recorded file.
        reviewed_application = self.repository.get_submitted_application(application_id)
        decision = self.head_npc.decide(reviewed_application, recommendation, npc_ref=head_ref)
        if not isinstance(decision, HeadDecision) or decision.outcome not in self.DECISIONS:
            raise AcademyWorkflowError("Academy Head NPC returned an invalid final decision")
        self.repository.record_head_decision(
            application_id, npc_ref=head_ref, decision=decision,
            recorded_at=instant,
        )
        if decision.outcome == "reject":
            return "rejected"

        # Approval is recorded first. A retry can safely finish the guarded
        # appointment without repeating either NPC's judgement.
        return self.process_application(application_id, now=instant)
