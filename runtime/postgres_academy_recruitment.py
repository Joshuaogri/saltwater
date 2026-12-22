"""BP38-backed Academy recruitment repository.

All application, CV, assessment, queue and NPC decision data stays inside the
applicant's existing Police Personnel File. The shared queue is a typed BP38
reference, not a separate applicant table or side register.
"""
from __future__ import annotations

from datetime import datetime, timezone
from typing import Callable

from runtime.academy_recruitment import (
    AcademyWorkflowError, ACADEMY_HR_QUEUE_REFERENCE,
    HRRecommendation, HeadDecision,
)
from runtime.bp38_record_store import CanonicalRecord, RecordStoreError


class AcademyPersonnelFileError(AcademyWorkflowError):
    """An Academy operation cannot be safely applied to a Personnel File."""


class PostgresAcademyRecruitmentRepository:
    """Persist Academy workflow state through the authorised BP38 record adapter."""

    OWNER_DOMAIN = "police_personnel"
    RECORD_TYPE = "personnel.file"
    SOURCE_REF = "source:recruitment-application"

    def __init__(
        self,
        record_store,
        *,
        tick_reader: Callable[[], int],
        actor_ref: str = "npc-director:main",
    ) -> None:
        if not callable(getattr(record_store, "find_by_reference", None)):
            raise TypeError("record_store must expose authorised BP38 reference lookup")
        if not callable(getattr(record_store, "correct_record", None)):
            raise TypeError("record_store must expose append-only BP38 correction")
        if not callable(tick_reader):
            raise TypeError("tick_reader must be callable")
        if actor_ref != "npc-director:main":
            raise ValueError("Academy workflow must use the trusted NPC Director game identity")
        self.record_store = record_store
        self.tick_reader = tick_reader
        self.actor_ref = actor_ref

    def _record_for_application(self, application_id: str) -> CanonicalRecord:
        if not isinstance(application_id, str) or not application_id.strip():
            raise ValueError("application_id is required")
        try:
            # Only applications carrying the pending Academy queue reference are
            # discoverable by the Director. This avoids collection-wide access
            # to unrelated serving-personnel files.
            records = self.record_store.find_by_reference(
                ACADEMY_HR_QUEUE_REFERENCE,
                actor_ref=self.actor_ref,
            )
        except (RecordStoreError, ValueError) as exc:
            raise AcademyPersonnelFileError("Academy application lookup was denied or invalid") from exc
        matches = []
        for item in records:
            if item.owner_domain != self.OWNER_DOMAIN or item.record_type != self.RECORD_TYPE:
                continue
            payload = item.payload()
            applications = payload.get("applications", [])
            if isinstance(applications, list) and any(
                isinstance(application, dict)
                and application.get("academy_application_id") == application_id
                for application in applications
            ):
                matches.append(item)
        if not matches:
            raise AcademyPersonnelFileError(
                "application does not resolve to a queued Police Personnel File"
            )
        if len(matches) != 1:
            raise AcademyPersonnelFileError(
                "application resolves to duplicate queued Police Personnel Files"
            )
        return matches[0]

    @staticmethod
    def _application(record: CanonicalRecord, application_id: str) -> tuple[dict, dict]:
        payload = record.payload()
        applications = payload.get("applications")
        if not isinstance(applications, list):
            raise AcademyPersonnelFileError("Personnel File has no application history")
        matches = [
            item for item in applications
            if isinstance(item, dict) and item.get("academy_application_id") == application_id
        ]
        if len(matches) != 1:
            raise AcademyPersonnelFileError("application is missing or duplicated in its Personnel File")
        return payload, matches[0]

    def get_submitted_application(self, application_id: str) -> dict | None:
        try:
            record = self._record_for_application(application_id)
        except AcademyPersonnelFileError as exc:
            if "does not resolve" in str(exc):
                return None
            raise
        _payload, application = self._application(record, application_id)
        result = dict(application)
        result["_person_id"] = record.payload().get("person_id")
        result["_personnel_file_record_id"] = str(record.record_id)
        result["_personnel_file_version"] = record.version
        return result

    def list_due_application_ids(
        self, *, now: datetime, limit: int,
    ) -> tuple[str, ...]:
        if not isinstance(now, datetime) or now.tzinfo is None or now.utcoffset() is None:
            raise ValueError("queue evaluation time must be timezone-aware")
        if type(limit) is not int or not 1 <= limit <= 10:
            raise ValueError("queue limit must be between 1 and 10")
        instant = now.astimezone(timezone.utc)
        try:
            records = self.record_store.find_by_reference(
                ACADEMY_HR_QUEUE_REFERENCE, actor_ref=self.actor_ref,
            )
        except (RecordStoreError, ValueError) as exc:
            raise AcademyPersonnelFileError("Academy queue lookup was denied") from exc
        due: list[tuple[datetime, str]] = []
        for record in records:
            if record.owner_domain != self.OWNER_DOMAIN or record.record_type != self.RECORD_TYPE:
                continue
            payload = record.payload()
            applications = payload.get("applications", [])
            if not isinstance(applications, list):
                continue
            for application in applications:
                if not isinstance(application, dict):
                    continue
                application_id = application.get("academy_application_id")
                if not isinstance(application_id, str) or not application_id:
                    continue
                # New reviews now produce a terminal HR recommendation rather
                # than an open-ended referral. Include legacy referrals once so
                # the Registrar can reassess them under the final accept/reject
                # policy and the Commandant can record the final decision.
                if application.get("academy_workflow_status", "awaiting_hr") not in {
                    "awaiting_hr", "awaiting_hr_follow_up",
                    "awaiting_academy_head", "accepted",
                }:
                    continue
                raw_due = application.get("academy_review_due_at")
                if not isinstance(raw_due, str):
                    continue
                try:
                    due_at = datetime.fromisoformat(raw_due.replace("Z", "+00:00"))
                except ValueError:
                    continue
                if due_at.tzinfo is not None:
                    # The 24-hour value is the decision deadline, not a delay
                    # before work may begin. Process immediately and order the
                    # queue by its recorded deadline.
                    due.append((due_at.astimezone(timezone.utc), application_id))
        due.sort(key=lambda item: (item[0], item[1]))
        return tuple(application_id for _due, application_id in due[:limit])

    def _correct_application(
        self,
        application_id: str,
        *,
        mutate: Callable[[dict], None],
        reason: str,
        idempotency_suffix: str,
        keep_queue_reference: bool = True,
        record_mutator: Callable[[dict], None] | None = None,
    ) -> None:
        record = self._record_for_application(application_id)
        payload, application = self._application(record, application_id)
        mutate(application)
        if record_mutator is not None:
            record_mutator(payload)
        references = list(record.references)
        if keep_queue_reference:
            if ACADEMY_HR_QUEUE_REFERENCE not in references:
                references.append(ACADEMY_HR_QUEUE_REFERENCE)
        else:
            references = [
                ref for ref in references if ref != ACADEMY_HR_QUEUE_REFERENCE
            ]
        tick = self.tick_reader()
        if type(tick) is not int or tick < record.recorded_tick:
            raise AcademyPersonnelFileError("current simulation tick is invalid or precedes the Personnel File")
        try:
            self.record_store.correct_record(
                record.record_id,
                payload=payload,
                references=tuple(references),
                source_ref=self.SOURCE_REF,
                actor_ref=self.actor_ref,
                authorization_actor_ref=self.actor_ref,
                recorded_tick=tick,
                reason=reason,
                idempotency_key=f"academy:{idempotency_suffix}:{application_id}",
            )
        except (RecordStoreError, ValueError) as exc:
            raise AcademyPersonnelFileError("Academy Personnel File append was denied or invalid") from exc

    def enqueue_for_hr(
        self, application_id: str, *, due_at: datetime, idempotency_key: str,
    ) -> None:
        if due_at.tzinfo is None or due_at.utcoffset() is None:
            raise ValueError("Academy queue deadline must be timezone-aware")
        if idempotency_key != f"academy-hr-intake:{application_id}":
            raise ValueError("Academy queue idempotency key is not canonical")
        current = self.get_submitted_application(application_id)
        if current is None:
            raise AcademyPersonnelFileError("saved application is not available for queueing")
        if current.get("academy_dispatch_status") == "queued":
            return

        def mutate(application: dict) -> None:
            application["academy_dispatch_status"] = "queued"
            application["academy_queue_idempotency_key"] = idempotency_key
            application["academy_review_due_at"] = due_at.astimezone(timezone.utc).isoformat()

        self._correct_application(
            application_id, mutate=mutate,
            reason="Routed the submitted application to the Academy Registrar queue.",
            idempotency_suffix="hr-enqueue",
        )

    def record_hr_recommendation(
        self, application_id: str, *, npc_ref: str,
        recommendation: HRRecommendation, recorded_at: datetime,
    ) -> None:
        if not npc_ref or not npc_ref.startswith("npc:academy:"):
            raise ValueError("HR recommendation must be attributed to an Academy NPC")
        if recorded_at.tzinfo is None or recorded_at.utcoffset() is None:
            raise ValueError("HR review timestamp must be timezone-aware")
        if not isinstance(recommendation, HRRecommendation):
            raise TypeError("a typed HR recommendation is required")
        if recommendation.outcome not in {"recommend_accept", "recommend_reject", "refer"}:
            raise ValueError("HR recommendation outcome is not recognised")

        def mutate(application: dict) -> None:
            application["academy_hr_recommendation"] = {
                "outcome": recommendation.outcome,
                "rationale": recommendation.rationale,
                "evidence_refs": list(recommendation.evidence_refs),
            }
            application["academy_hr_npc_ref"] = npc_ref
            application["academy_hr_recorded_at"] = recorded_at.astimezone(timezone.utc).isoformat()
            application["academy_workflow_status"] = (
                "awaiting_hr_follow_up"
                if recommendation.outcome == "refer"
                else "awaiting_academy_head"
            )

        self._correct_application(
            application_id, mutate=mutate,
            reason="Recorded the Academy Registrar's recommendation in the applicant's Police Personnel File.",
            idempotency_suffix="hr-recommendation",
        )

    def record_head_decision(
        self, application_id: str, *, npc_ref: str,
        decision: HeadDecision, recorded_at: datetime,
    ) -> None:
        if npc_ref != "npc:academy:academy-commandant":
            raise ValueError("only the Academy Commandant may record the final admissions decision")
        if recorded_at.tzinfo is None or recorded_at.utcoffset() is None:
            raise ValueError("Academy Head decision timestamp must be timezone-aware")
        if not isinstance(decision, HeadDecision):
            raise TypeError("a typed Academy Head decision is required")
        if decision.outcome not in {"accept", "reject"}:
            raise ValueError("Academy Head decision outcome must be accept or reject")

        def mutate(application: dict) -> None:
            application["academy_head_decision"] = {
                "outcome": decision.outcome,
                "rationale": decision.rationale,
            }
            application["academy_head_npc_ref"] = npc_ref
            application["academy_head_recorded_at"] = recorded_at.astimezone(timezone.utc).isoformat()
            application["academy_workflow_status"] = (
                "accepted" if decision.outcome == "accept" else "rejected"
            )
            # BP06's guarded accept_recruit_intake routine requires the
            # linked application to remain pending until the actual appointment
            # transaction succeeds. A Head approval is recorded separately.
            application["decision_status"] = (
                "pending" if decision.outcome == "accept" else "rejected"
            )

        self._correct_application(
            application_id, mutate=mutate,
            reason="Recorded the Academy Commandant's final admissions decision in the applicant's Police Personnel File.",
            idempotency_suffix="head-decision",
            keep_queue_reference=decision.outcome == "accept",
        )

    def mark_appointed(self, application_id: str, *, academy_head_ref: str) -> None:
        if academy_head_ref != "npc:academy:academy-commandant":
            raise ValueError("Recruit appointment must retain the approving Academy Commandant")

        def mutate(application: dict) -> None:
            if application.get("academy_workflow_status") != "accepted":
                raise AcademyPersonnelFileError("only an Academy-approved application may be appointed")
            application["academy_workflow_status"] = "appointed"
            application["decision_status"] = "accepted"

        def mark_file_active(payload: dict) -> None:
            payload["status"] = "active"

        self._correct_application(
            application_id, mutate=mutate,
            reason="Recorded completion of the authorised Recruit appointment in the Police Personnel File.",
            idempotency_suffix="appointment-complete",
            keep_queue_reference=False,
            record_mutator=mark_file_active,
        )

class PostgresAcademyRecruitAppointment:
    """Call BP06's guarded appointment routine after the Commandant approves.

    The Director has no credentials and is not the recruitment approver. The
    trusted host must resolve an already-authorised recruit supervisor and an
    active recruitment-approver principal. Missing authority fails closed.
    """

    def __init__(
        self,
        connect: Callable,
        repository: PostgresAcademyRecruitmentRepository,
        *,
        supervisor_person_id_for_application: Callable[[dict], int | None] | None = None,
        approver_principal_id_for_application: Callable[[dict], object] | None = None,
        authorize_appointment: Callable[[str, str], bool] | None = None,
    ) -> None:
        if not callable(connect):
            raise TypeError("a trusted PostgreSQL connection factory is required")
        if not callable(getattr(repository, "get_submitted_application", None)):
            raise TypeError("an Academy Personnel File repository is required")
        if (supervisor_person_id_for_application is not None
                and not callable(supervisor_person_id_for_application)):
            raise TypeError("supervisor resolver must be callable")
        if (approver_principal_id_for_application is not None
                and not callable(approver_principal_id_for_application)):
            raise TypeError("recruitment approver resolver must be callable")
        if authorize_appointment is not None and not callable(authorize_appointment):
            raise TypeError("BP42 appointment authorizer must be callable")
        self.connect = connect
        self.repository = repository
        self.supervisor_person_id_for_application = supervisor_person_id_for_application
        self.approver_principal_id_for_application = approver_principal_id_for_application
        self.authorize_appointment = authorize_appointment

    def appoint_after_academy_approval(
        self, application_id: str, *, academy_head_ref: str, idempotency_key: str,
    ):
        from uuid import UUID

        application = self.repository.get_submitted_application(application_id)
        if (application is None
                or application.get("academy_workflow_status") != "accepted"
                or application.get("academy_head_npc_ref") != "npc:academy:academy-commandant"
                or academy_head_ref != "npc:academy:academy-commandant"):
            raise AcademyPersonnelFileError(
                "BP06 appointment requires the recorded Academy Commandant approval"
            )
        if idempotency_key != f"academy-approved-appointment:{application_id}":
            raise ValueError("Academy appointment idempotency key is not canonical")
        if self.supervisor_person_id_for_application is not None:
            supervisor_id = self.supervisor_person_id_for_application(application)
        else:
            applicant_person_id = application.get("_person_id")
            conn = self.connect()
            try:
                with conn:
                    with conn.cursor() as cur:
                        cur.execute(
                            """
                            SELECT p.person_id
                            FROM sw_police.personnel p
                            JOIN sw_police.recruit_supervisor_authorisation a
                              ON a.person_id=p.person_id
                            WHERE p.service_status='active'
                              AND p.service_standing='established'
                              AND p.person_id<>%s
                            ORDER BY p.person_id
                            LIMIT 1
                            """,
                            (applicant_person_id,),
                        )
                        supervisor_row = cur.fetchone()
                supervisor_id = supervisor_row[0] if supervisor_row else None
            except Exception as exc:
                raise AcademyPersonnelFileError(
                    "authorised recruit supervisor lookup is unavailable"
                ) from exc
            finally:
                conn.close()
        if type(supervisor_id) is not int or supervisor_id <= 0:
            raise AcademyPersonnelFileError(
                "no active established recruit supervisor is authorised"
            )

        if self.approver_principal_id_for_application is not None:
            approver_id = self.approver_principal_id_for_application(application)
            try:
                approver_uuid = approver_id if isinstance(approver_id, UUID) else UUID(str(approver_id))
            except (TypeError, ValueError, AttributeError) as exc:
                raise AcademyPersonnelFileError(
                    "no valid recruitment-approver principal is configured"
                ) from exc
        else:
            # The pre-existing BP42 Director principal is audit-only: it has
            # no login credential or session. The database appointment guard
            # accepts it only when the matching BP42 approval audit exists.
            from runtime.bp42_game_access import NPC_DIRECTOR_AUDIT_PRINCIPAL_ID
            approver_uuid = NPC_DIRECTOR_AUDIT_PRINCIPAL_ID

        if self.authorize_appointment is None or self.authorize_appointment(application_id, idempotency_key) is not True:
            raise AcademyPersonnelFileError(
                "BP42 did not authorise the Academy-approved Recruit appointment"
            )

        conn = self.connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT intake_id FROM sw_police.recruit_intake "
                        "WHERE request_idempotency_key=%s FOR UPDATE",
                        (application_id,),
                    )
                    intake = cur.fetchone()
                    if intake is None:
                        raise AcademyPersonnelFileError(
                            "the approved application has no linked BP06 recruit intake"
                        )
                    cur.execute(
                        "SELECT sw_police.accept_recruit_intake(%s,%s,%s,%s,%s)",
                        (
                            intake[0],
                            supervisor_id,
                            "academy:commandant-approval",
                            idempotency_key,
                            approver_uuid,
                        ),
                    )
                    row = cur.fetchone()
                    if row is None or row[0] is None:
                        raise AcademyPersonnelFileError(
                            "BP06 did not return the authorised Recruit appointment"
                        )
                    return row[0]
        except AcademyPersonnelFileError:
            raise
        except Exception as exc:
            raise AcademyPersonnelFileError(
                "the guarded BP06 Recruit appointment could not be completed"
            ) from exc
        finally:
            conn.close()

