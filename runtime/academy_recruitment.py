"""NPC-led Academy recruitment workflow.

Submission is routed to a staffed Academy HR NPC. HR recommends; the Academy
Head NPC alone makes the final decision. This service deliberately delegates
persistence, NPC identity/authority, and appointment to trusted adapters.
It never creates NPC identities or bypasses the canonical appointment guard.
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from typing import Any, Protocol


class AcademyWorkflowError(RuntimeError):
    """The Academy recruitment workflow could not safely progress."""


ACADEMY_HR_QUEUE_REFERENCE = "academy-hr-queue:pending"


def academy_application_reference(application_id: str) -> str:
    """Stable typed reference for one application embedded in its Personnel File."""
    if (not isinstance(application_id, str)
            or not application_id.strip()
            or len(application_id) > 128
            or any(ch not in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:._/-" for ch in application_id)
            or not application_id[0].isalnum()):
        raise ValueError("application_id is not a valid canonical reference value")
    return f"academy-application:{application_id}"


def academy_application_record_references(
    person_ref: str, application_id: str,
    existing: tuple[str, ...] | list[str] = (),
) -> tuple[str, ...]:
    """Preserve existing links while adding the durable Academy task references."""
    if (not isinstance(person_ref, str)
            or not person_ref.startswith("person:")
            or len(person_ref) > 160):
        raise ValueError("a canonical applicant person reference is required")
    if not isinstance(existing, (tuple, list)):
        raise ValueError("existing references must be a list or tuple")
    if any(not isinstance(item, str) or not item.strip() for item in existing):
        raise ValueError("record references must be non-empty text")
    if len(existing) != len(set(existing)):
        raise ValueError("duplicate Personnel File references are not accepted")
    values = list(existing)
    for item in (
        person_ref,
        academy_application_reference(application_id),
        ACADEMY_HR_QUEUE_REFERENCE,
    ):
        if item not in values:
            values.append(item)
    return tuple(values)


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
    def list_due_application_ids(self, *, now: datetime, limit: int) -> tuple[str, ...]: ...
    def enqueue_for_hr(self, application_id: str, *, due_at: datetime, idempotency_key: str) -> None: ...
    def record_hr_recommendation(self, application_id: str, *, npc_ref: str, recommendation: HRRecommendation, recorded_at: datetime) -> None: ...
    def record_head_decision(self, application_id: str, *, npc_ref: str, decision: HeadDecision, recorded_at: datetime) -> None: ...


class AcademyStaffDirectory(Protocol):
    def resolve_active_npc(self, role: str) -> str | None: ...


class Bp32AcademyStaffDirectory:
    """Resolve the named, active NPCs assigned to BP32 Academy posts."""

    HR_ROLE_REF = "NPC-ACADEMY-REGISTRAR"
    HEAD_ROLE_REF = "NPC-ACADEMY-COMMANDANT"

    def __init__(self):
        from runtime.bp32_academy_programmes import ACADEMY_PERSONNEL_BY_POST
        self._staff = ACADEMY_PERSONNEL_BY_POST

    def resolve_active_npc(self, role: str) -> str | None:
        staff_ref = {
            AcademyRecruitmentWorkflow.HR_ROLE: self.HR_ROLE_REF,
            AcademyRecruitmentWorkflow.HEAD_ROLE: self.HEAD_ROLE_REF,
        }.get(role)
        if staff_ref is None:
            return None
        member = self._staff.get(staff_ref)
        if member is None or not member.active or member.player_controlled:
            return None
        return member.npc_ref


class AcademyHRNPC(Protocol):
    def review(self, application: dict, *, npc_ref: str) -> HRRecommendation: ...


class AcademyHeadNPC(Protocol):
    def decide(self, application: dict, recommendation: HRRecommendation, *, npc_ref: str) -> HeadDecision: ...


class RecruitAppointment(Protocol):
    def appoint_after_academy_approval(self, application_id: str, *, academy_head_ref: str, idempotency_key: str) -> Any: ...


def initial_academy_review_fields(application_id: str, submitted_at: datetime) -> dict[str, str]:
    """Fields embedded in the submitted application on its existing Personnel File."""
    if not isinstance(application_id, str) or not application_id.strip():
        raise ValueError("application_id is required")
    if submitted_at.tzinfo is None or submitted_at.utcoffset() is None:
        raise ValueError("submission time must be timezone-aware")
    submitted = submitted_at.astimezone(timezone.utc)
    due = submitted + timedelta(hours=24)
    return {
        "academy_application_id": application_id,
        "academy_workflow_status": "awaiting_hr",
        "academy_dispatch_status": "queued",
        "academy_hr_role": "academy_registrar",
        "academy_head_role": "academy_commandant",
        "academy_review_due_at": due.isoformat(),
        "academy_queue_idempotency_key": f"academy-hr-intake:{application_id}",
    }


class AcademyRecruitmentWorkflow:
    """Coordinate one submitted application through HR and Academy Head NPCs."""

    # BP32 institutional roles: Academic Registrar handles admissions review;
    # Academy Commandant is the Academy Head and makes the final decision.
    HR_ROLE = "academy_registrar"
    HEAD_ROLE = "academy_commandant"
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

    def run_cycle(self, *, world_tick: int, now: datetime | None = None,
                  max_applications: int = 1) -> dict[str, Any]:
        """Process a bounded batch from the repository's durable Academy queue.

        The Director supplies the committed game tick for traceability; the
        24-hour deadline is wall-clock UTC and is therefore evaluated using
        an aware timestamp, not by assuming game ticks equal real time.
        """
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        if type(max_applications) is not int or not 1 <= max_applications <= 10:
            raise ValueError("max_applications must be between 1 and 10")
        instant = self._now(now)
        due_ids = self.repository.list_due_application_ids(
            now=instant, limit=max_applications,
        )
        if not isinstance(due_ids, (tuple, list)) or any(
            not isinstance(item, str) or not item.strip() for item in due_ids
        ):
            raise AcademyWorkflowError("durable Academy queue returned invalid application identifiers")
        results = []
        for application_id in due_ids:
            try:
                status = self.process_application(application_id, now=instant)
                results.append({
                    "application_id": application_id,
                    "status": status,
                })
            except AcademyWorkflowError as exc:
                # A missing authorised appointment provider or a transient
                # Personnel File failure must not stop other Director work.
                # The durable queue reference remains for a later retry.
                results.append({
                    "application_id": application_id,
                    "status": "retry_required",
                    "reason": str(exc),
                })
        return {
            "status": "PROCESSED" if results else "IDLE",
            "world_tick": world_tick,
            "processed_count": len(results),
            "applications": tuple(results),
        }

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
            mark_appointed = getattr(self.repository, "mark_appointed", None)
            if callable(mark_appointed):
                mark_appointed(application_id, academy_head_ref=head_ref)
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
                # The player-facing recruitment workflow must end in the
                # Commandant's accept/reject decision, not an indefinite
                # Registrar follow-up state. Convert a legacy/custom referral
                # into a negative HR recommendation; the Commandant still
                # independently makes and records the final decision.
                recommendation = HRRecommendation(
                    "recommend_reject",
                    "Registrar follow-up is not available in the recruit application workflow. "
                    "The application is referred to the Academy Commandant for a final decision; "
                    "the Registrar has not made the final decision.",
                    recommendation.evidence_refs,
                )
                self.repository.record_hr_recommendation(
                    application_id, npc_ref=hr_ref, recommendation=recommendation,
                    recorded_at=instant,
                )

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
