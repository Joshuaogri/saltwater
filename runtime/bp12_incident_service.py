"""BP12 incident command service for authorised police operations.

This service owns the officer-facing incident intake and read surface. It uses
BP12's existing database functions and tables; it does not create a shadow CAD,
dispatch, or incident store. Dispatch assignment remains a BP11/BP08 workflow.
"""
from __future__ import annotations

from typing import Any, Callable
from uuid import UUID

from runtime.security import AuthorizationService, PrincipalKind
from runtime.bp11_emergency_override import (
    EmergencyOverrideRecord, authorise_emergency_override,
    review_emergency_override,
)
from runtime.bp30_governance import GovernanceDecision
from runtime.bp42_game_access import GameAccessPolicy, GameActor
from runtime.redaction import FieldAccessRule, redact_record


_SOURCE_TYPES = frozenset({
    "communications_contact", "police_call", "cad_event", "officer_report",
    "alarm", "interagency", "system", "other",
})
_CALLER_STATES = frozenset({
    "known", "claimed", "anonymous", "withheld", "unknown", "not_applicable",
})
_SEVERITIES = frozenset({"critical", "high", "moderate", "low", "unassessed"})
_LOCATION_TYPES = frozenset({
    "canonical_spatial", "property", "premises", "road", "landmark",
    "public_space", "raw", "external",
})
_CONFIDENCES = frozenset({"high", "medium", "low", "unverified", "unknown"})


_INCIDENT_LIST_FIELDS = (
    "incident_id", "incident_ref", "status", "source_type", "category_code",
    "priority", "severity_code", "priority_rationale", "received_tick",
    "created_tick", "updated_tick", "location_count", "source_count",
)
_INCIDENT_INSPECT_FIELDS = (
    "incident_id", "incident_ref", "record_version", "status", "source_type",
    "source_record_id", "caller_identity_state", "original_report_text",
    "operational_summary", "category_code", "priority", "severity_code",
    "priority_rationale", "received_tick", "created_tick", "updated_tick",
    "owning_function", "lead_unit_id", "commander_personnel_id",
    "resolution_code", "closure_reason", "duplicate_of_incident_id",
    "location_count", "source_count",
)
_INCIDENT_LOCATION_FIELDS = (
    "incident_location_id", "location_role", "location_type", "spatial_id",
    "location_ref", "raw_description", "confidence", "effective_tick",
    "source_event_id", "source_ref",
)


def _field_rules(fields: tuple[str, ...]) -> dict[str, FieldAccessRule]:
    return {
        field: FieldAccessRule(action="bp12.incident.read_field")
        for field in fields
    }


_INCIDENT_LIST_FIELD_RULES = _field_rules(_INCIDENT_LIST_FIELDS)
_INCIDENT_INSPECT_FIELD_RULES = _field_rules(_INCIDENT_INSPECT_FIELDS)
_INCIDENT_LOCATION_FIELD_RULES = _field_rules(_INCIDENT_LOCATION_FIELDS)


class IncidentServiceError(RuntimeError):
    """Incident operation failed without exposing database internals."""


class PostgresIncidentService:
    """Audited officer service over the canonical BP12 incident records."""

    def __init__(
        self,
        connect: Callable[[], Any],
        authorization: AuthorizationService,
        principal_id: UUID,
        *,
        purpose: str = "police_workflow",
    ):
        if not callable(connect):
            raise TypeError("connect must be a trusted connection factory")
        if not isinstance(authorization, AuthorizationService):
            raise TypeError("authorization must be an AuthorizationService")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        if purpose != "police_workflow":
            raise ValueError("incident service purpose must be police_workflow")
        self._connect = connect
        self._authorization = authorization
        self._principal_id = principal_id
        self._purpose = purpose

    def _require(self, credential: str, action: str, resource: str):
        decision = self._authorization.decide(
            credential,
            action=action,
            resource=resource,
            purpose=self._purpose,
            expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not decision.allowed:
            raise PermissionError("Access denied.")
        return decision

    @staticmethod
    def _positive_id(incident_id: int) -> int:
        if type(incident_id) is not int or incident_id < 1:
            raise ValueError("A positive incident ID is required.")
        return incident_id

    def list_open(self, credential: str, *, limit: int = 20) -> list[dict]:
        """Return a bounded operational queue, without exposing hidden case truth."""
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("Incident queue limit must be between 1 and 100.")
        self._require(credential, "bp12.incident.list", "incidents:open")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT incident_id, incident_ref, status, source_type,
                               category_code, priority, severity_code,
                               priority_rationale, received_tick, created_tick,
                               updated_tick, location_count, source_count
                        FROM sw_incident.incident_current
                        WHERE status NOT IN
                          ('CLOSED','CANCELLED','DUPLICATE_LINKED')
                        ORDER BY priority ASC NULLS LAST, created_tick,
                                 incident_id
                        LIMIT %s
                        """,
                        (limit,),
                    )
                    rows = cur.fetchall()
            keys = (
                "incident_id", "incident_ref", "status", "source_type",
                "category_code", "priority", "severity_code",
                "priority_rationale", "received_tick", "created_tick",
                "updated_tick", "location_count", "source_count",
            )
            records = []
            for row in rows:
                if not isinstance(row, (tuple, list)) or len(row) != len(keys):
                    raise ValueError("Incident queue returned a malformed record.")
                record = dict(zip(keys, row))
                if type(record["incident_id"]) is not int or record["incident_id"] < 1:
                    raise ValueError("Incident queue returned an invalid incident identity.")
                records.append(record)
            return [
                redact_record(
                    record,
                    credential=credential,
                    resource=f"incident:{record['incident_id']}",
                    purpose=self._purpose,
                    authorization=self._authorization,
                    field_rules=_INCIDENT_LIST_FIELD_RULES,
                )
                for record in records
            ]
        except PermissionError:
            raise
        except Exception as exc:
            raise IncidentServiceError("Incident queue is unavailable.") from exc

    def inspect(self, credential: str, incident_id: int) -> dict | None:
        """Read one incident and its recorded locations through separate grants."""
        incident_id = self._positive_id(incident_id)
        self._require(
            credential, "bp12.incident.inspect", f"incident:{incident_id}"
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT incident_id, incident_ref, record_version, status,
                               source_type, source_record_id, caller_identity_state,
                               original_report_text, operational_summary,
                               category_code, priority, severity_code,
                               priority_rationale, received_tick, created_tick,
                               updated_tick, owning_function, lead_unit_id,
                               commander_personnel_id, resolution_code,
                               closure_reason, duplicate_of_incident_id,
                               location_count, source_count
                        FROM sw_incident.incident_current
                        WHERE incident_id=%s
                        """,
                        (incident_id,),
                    )
                    row = cur.fetchone()
                    if row is None:
                        return None
                    keys = (
                        "incident_id", "incident_ref", "record_version", "status",
                        "source_type", "source_record_id", "caller_identity_state",
                        "original_report_text", "operational_summary",
                        "category_code", "priority", "severity_code",
                        "priority_rationale", "received_tick", "created_tick",
                        "updated_tick", "owning_function", "lead_unit_id",
                        "commander_personnel_id", "resolution_code",
                        "closure_reason", "duplicate_of_incident_id",
                        "location_count", "source_count",
                    )
                    if not isinstance(row, (tuple, list)) or len(row) != len(keys):
                        raise ValueError("Incident inspection returned a malformed record.")
                    incident = dict(zip(keys, row))
                    if incident.get("incident_id") != incident_id:
                        raise ValueError("Incident inspection returned a conflicting identity.")
                    cur.execute(
                        """
                        SELECT incident_location_id, location_role, location_type,
                               spatial_id, location_ref, raw_description,
                               confidence, effective_tick, source_event_id,
                               source_ref
                        FROM sw_incident.incident_location
                        WHERE incident_id=%s
                        ORDER BY effective_tick, incident_location_id
                        """,
                        (incident_id,),
                    )
                    location_rows = cur.fetchall()
            location_keys = (
                "incident_location_id", "location_role", "location_type",
                "spatial_id", "location_ref", "raw_description", "confidence",
                "effective_tick", "source_event_id", "source_ref",
            )
            safe_incident = redact_record(
                incident,
                credential=credential,
                resource=f"incident:{incident_id}",
                purpose=self._purpose,
                authorization=self._authorization,
                field_rules=_INCIDENT_INSPECT_FIELD_RULES,
            )
            safe_locations = []
            for item in location_rows:
                if not isinstance(item, (tuple, list)) or len(item) != len(location_keys):
                    raise ValueError("Incident location history returned a malformed record.")
                location = dict(zip(location_keys, item))
                if (type(location["incident_location_id"]) is not int
                        or location["incident_location_id"] < 1):
                    raise ValueError("Incident location history returned an invalid identity.")
                safe_location = redact_record(
                    location,
                    credential=credential,
                    resource=(
                        f"incident:{incident_id}/location:"
                        f"{location['incident_location_id']}"
                    ),
                    purpose=self._purpose,
                    authorization=self._authorization,
                    field_rules=_INCIDENT_LOCATION_FIELD_RULES,
                )
                if safe_location:
                    safe_locations.append(safe_location)
            safe_incident["locations"] = safe_locations
            return safe_incident
        except PermissionError:
            raise
        except Exception as exc:
            raise IncidentServiceError("Incident record is unavailable.") from exc


    def transition(
        self,
        credential: str,
        incident_id: int,
        *,
        new_status: str,
        reason: str,
        idempotency_key: str,
        duplicate_of_incident_id: int | None = None,
        resolution_code: str | None = None,
    ) -> int:
        """Apply one authorised, event-backed BP12 incident lifecycle transition."""
        incident_id = self._positive_id(incident_id)
        allowed_statuses = {
            "RECEIVED", "AWAITING_TRIAGE", "ASSESSED", "ALLOCATED",
            "DISPATCHED", "RESPONDING", "ATTENDED", "ACTIVE_MANAGEMENT",
            "MONITORING", "RESOLVED", "CLOSED", "CANCELLED",
            "DUPLICATE_LINKED", "REOPENED",
        }
        if not isinstance(new_status, str) or new_status not in allowed_statuses:
            raise ValueError("Unsupported incident lifecycle status.")
        if not isinstance(reason, str) or not reason.strip():
            raise ValueError("A transition reason is required.")
        if (not isinstance(idempotency_key, str)
                or not idempotency_key
                or len(idempotency_key) > 128
                or not idempotency_key[0].isalnum()
                or any(ch not in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:._/-"
                       for ch in idempotency_key)):
            raise ValueError("A valid transition idempotency key is required.")
        if duplicate_of_incident_id is not None:
            self._positive_id(duplicate_of_incident_id)
            if new_status != "DUPLICATE_LINKED":
                raise ValueError("A duplicate target is only valid for DUPLICATE_LINKED.")
            if duplicate_of_incident_id == incident_id:
                raise ValueError("An incident cannot be linked as its own duplicate.")
        elif new_status == "DUPLICATE_LINKED":
            raise ValueError("DUPLICATE_LINKED requires a target incident.")
        if resolution_code is not None and (
            not isinstance(resolution_code, str) or not resolution_code.strip()
        ):
            raise ValueError("Resolution code must be non-empty when supplied.")
        decision = self._require(
            credential, "bp12.incident.transition", f"incident:{incident_id}"
        )
        if type(decision.active_person_id) is not int or decision.active_person_id < 1:
            raise PermissionError("Access denied.")
        actor_ref = f"officer-person:{decision.active_person_id}"
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT sw_incident.transition_incident(
                          %s,%s,%s,%s,%s,%s,%s,%s
                        )
                        """,
                        (
                            incident_id, new_status, actor_ref,
                            f"officer-authority:{decision.active_person_id}",
                            reason, idempotency_key, duplicate_of_incident_id,
                            resolution_code,
                        ),
                    )
                    row = cur.fetchone()
                    if row is None or type(row[0]) is not int or row[0] < 1:
                        raise IncidentServiceError("Incident transition returned no event identity.")
                conn.commit()
            return row[0]
        except PermissionError:
            raise
        except IncidentServiceError:
            raise
        except Exception as exc:
            raise IncidentServiceError("Incident lifecycle transition could not be completed.") from exc


    def override_priority(
        self,
        credential: str,
        incident_id: int,
        *,
        priority: int,
        category_code: str,
        severity_code: str,
        confidence: str,
        rationale: str,
        idempotency_key: str,
        override_id: str,
        actor: GameActor,
        authority: GovernanceDecision,
        purpose: str,
        tick: int,
        access_policy: GameAccessPolicy,
    ) -> int:
        """Apply a priority override only after BP30 approval and BP42 authorisation."""
        incident_id = self._positive_id(incident_id)
        if type(priority) is not int or not 1 <= priority <= 5:
            raise ValueError("Incident priority must be between 1 and 5.")
        if not isinstance(category_code, str) or not category_code.strip():
            raise ValueError("Incident category is required.")
        if severity_code not in _SEVERITIES:
            raise ValueError("Unsupported incident severity.")
        if confidence not in {"high", "medium", "low", "unverified", "unknown"}:
            raise ValueError("Unsupported assessment confidence.")
        if not isinstance(rationale, str) or not rationale.strip():
            raise ValueError("An emergency priority rationale is required.")
        if (not isinstance(idempotency_key, str)
                or not idempotency_key
                or len(idempotency_key) > 128
                or not idempotency_key[0].isalnum()
                or any(ch not in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:._/-"
                       for ch in idempotency_key)):
            raise ValueError("A valid assessment idempotency key is required.")
        scope_ref = f"incident:{incident_id}/priority"
        decision = self._require(
            credential, "bp12.incident.assess", f"incident:{incident_id}"
        )
        if type(decision.active_person_id) is not int or decision.active_person_id < 1:
            raise PermissionError("Access denied.")
        permit = authorise_emergency_override(
            override_id=override_id,
            actor=actor,
            authority=authority,
            scope_ref=scope_ref,
            purpose=purpose,
            reason=rationale,
            tick=tick,
            access_policy=access_policy,
        )
        actor_ref = permit.actor_ref
        authority_ref = (
            f"BP30:{permit.authority_decision_ref}:{permit.authority_ref};"
            f"BP11:{permit.override_id};BP42:{permit.access_policy_version}"
        )
        persisted_rationale = (
            f"{rationale.strip()} [Emergency override {permit.override_id}; "
            f"BP30 decision {permit.authority_decision_ref}; "
            f"BP42 policy {permit.access_policy_version}]"
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT sw_incident.record_incident_assessment(
                          %s,%s,%s,%s,%s,%s,%s,%s,%s,%s
                        )
                        """,
                        (
                            incident_id, category_code.strip(), priority,
                            severity_code, confidence, persisted_rationale,
                            actor_ref, authority_ref, idempotency_key, None,
                        ),
                    )
                    row = cur.fetchone()
                    if row is None or type(row[0]) is not int or row[0] < 1:
                        raise IncidentServiceError("Emergency priority override returned no event identity.")
                    cur.execute(
                        """
                        INSERT INTO sw_incident.incident_decision(
                          incident_id,decision_type,decision_maker_personnel_id,
                          authority_ref,decision_tick,information_available,
                          options_considered,decision_text,rationale,risk_accepted,
                          review_trigger,source_event_id,source_ref
                        ) VALUES (
                          %s,'EMERGENCY_PRIORITY_OVERRIDE',NULL,%s,%s,%s,%s,%s,
                          %s,%s,%s,%s,%s
                        )
                        """,
                        (
                            incident_id, authority_ref, tick,
                            "Incident assessment available at override time: " + rationale.strip(),
                            "Retain existing priority or elevate to priority " + str(priority),
                            "Emergency priority changed to " + str(priority) + " under BP30/BP42 authority",
                            rationale.strip(),
                            "Priority override may divert finite response resources.",
                            "Independent post-event review required",
                            row[0],
                            f"incident-decision:{incident_id}:override:{override_id}",
                        ),
                    )
                conn.commit()
            return row[0]
        except PermissionError:
            raise
        except IncidentServiceError:
            raise
        except Exception as exc:
            raise IncidentServiceError("Emergency priority override could not be recorded.") from exc

    def record_emergency_override_review(
        self, credential: str, incident_id: int, override_record: EmergencyOverrideRecord,
        *, review_actor: GameActor, access_policy: GameAccessPolicy,
        reviewed_tick: int, outcome: str, reason: str,
    ) -> EmergencyOverrideRecord:
        """Persist an independent post-event review in BP12's immutable decision history."""
        incident_id = self._positive_id(incident_id)
        if not isinstance(override_record, EmergencyOverrideRecord):
            raise TypeError("a verified emergency override record is required")
        if override_record.scope_ref != f"incident:{incident_id}/priority":
            raise ValueError("review incident does not match the authorised override scope")
        decision = self._require(credential, "bp12.incident.assess", f"incident:{incident_id}")
        if type(decision.active_person_id) is not int or decision.active_person_id < 1:
            raise PermissionError("Access denied.")
        if not isinstance(review_actor, GameActor) or not isinstance(access_policy, GameAccessPolicy):
            raise TypeError("a BP42 review actor and game access policy are required")
        access_policy.require(
            review_actor,
            action="bp11.emergency_override.review",
            resource=f"bp11/emergency_override/{override_record.scope_ref}",
            purpose="post_event_review",
        )
        # Bind the reviewer to the authenticated BP12 officer session; never trust
        # a caller-supplied reviewer label for the independence check or audit.
        verified_reviewer_ref = f"person:{decision.active_person_id}"
        reviewed = review_emergency_override(
            override_record, reviewer_ref=verified_reviewer_ref,
            reviewed_tick=reviewed_tick, outcome=outcome, reason=reason,
        )
        review_key = f"{override_record.override_id}:review"
        if (len(review_key) > 128 or not review_key or not review_key[0].isalnum()
                or any(ch not in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:._/-" for ch in review_key)):
            raise ValueError("Override ID cannot form a valid review idempotency key.")
        authority_ref = (
            f"BP11:{override_record.override_id};BP30:{override_record.authority_decision_ref}:"
            f"{override_record.authority_ref};BP42:{override_record.access_policy_version};"
            f"reviewer:{reviewed.review.reviewer_ref}"
        )
        source_ref = f"incident-decision:{incident_id}:override-review:{override_record.override_id}"
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        INSERT INTO sw_core.simulation_event(
                          event_type_id,occurred_at,world_tick,subject_kind,subject_id,
                          source_ref,attributes,idempotency_key
                        )
                        SELECT et.event_type_id,now(),rs.world_tick,'incident',%s,%s,
                               jsonb_build_object(
                                 'decision_type','EMERGENCY_PRIORITY_OVERRIDE_POST_EVENT_REVIEW',
                                 'override_id',%s,'reviewer_ref',%s,'outcome',%s,
                                 'reason',%s,'reviewed_tick',%s
                               ),%s
                        FROM sw_core.event_type et CROSS JOIN sw_runtime.state rs
                        WHERE et.event_code='INCIDENT_DECISION_RECORDED'
                          AND rs.singleton=1 AND rs.state=2 AND rs.player_present
                        RETURNING event_id
                        """,
                        (incident_id, source_ref, override_record.override_id,
                         reviewed.review.reviewer_ref, reviewed.review.outcome,
                         reviewed.review.reason, reviewed.review.reviewed_tick, review_key),
                    )
                    event = cur.fetchone()
                    if event is None or type(event[0]) is not int or event[0] < 1:
                        raise IncidentServiceError("Emergency override review returned no event identity.")
                    cur.execute(
                        """
                        INSERT INTO sw_incident.incident_decision(
                          incident_id,decision_type,decision_maker_personnel_id,authority_ref,
                          decision_tick,information_available,options_considered,decision_text,
                          rationale,risk_accepted,review_trigger,source_event_id,source_ref
                        ) VALUES (
                          %s,'EMERGENCY_PRIORITY_OVERRIDE_POST_EVENT_REVIEW',NULL,%s,%s,
                          %s,%s,%s,%s,NULL,NULL,%s,%s
                        )
                        """,
                        (incident_id, authority_ref,
                         reviewed.review.reviewed_tick,
                         "Original override and BP30/BP42 authority are retained in preceding incident history.",
                         "CONFIRMED, REVERSED, or NO_FURTHER_ACTION",
                         "Post-event review outcome: " + reviewed.review.outcome,
                         reviewed.review.reason, event[0], source_ref),
                    )
                conn.commit()
            return reviewed
        except PermissionError:
            raise
        except (IncidentServiceError, ValueError, TypeError):
            raise
        except Exception as exc:
            raise IncidentServiceError("Emergency override post-event review could not be persisted.") from exc

    def create(
        self,
        credential: str,
        *,
        source_type: str,
        source_record_id: str,
        narrative: str,
        idempotency_key: str,
        caller_identity_state: str = "unknown",
        category_code: str = "unclassified",
        priority: int | None = None,
        severity_code: str = "unassessed",
        location_raw: str | None = None,
        location_ref: str | None = None,
        location_type: str = "raw",
        location_confidence: str = "unknown",
    ) -> int:
        """Create a canonical BP12 incident from an attributable operational source."""
        values = {
            "source_record_id": source_record_id,
            "narrative": narrative,
            "idempotency_key": idempotency_key,
            "category_code": category_code,
        }
        if not isinstance(source_type, str) or source_type not in _SOURCE_TYPES:
            raise ValueError("Unsupported incident source type.")
        if not isinstance(caller_identity_state, str) or caller_identity_state not in _CALLER_STATES:
            raise ValueError("Unsupported caller identity state.")
        if not isinstance(severity_code, str) or severity_code not in _SEVERITIES:
            raise ValueError("Unsupported incident severity.")
        if priority is not None and (type(priority) is not int or not 1 <= priority <= 5):
            raise ValueError("Incident priority must be between 1 and 5.")
        for name, value in values.items():
            if not isinstance(value, str) or not value.strip():
                raise ValueError(f"{name} is required.")
        if location_raw is not None:
            if not isinstance(location_raw, str) or not location_raw.strip():
                raise ValueError("Location description must be non-empty when supplied.")
            if not isinstance(location_type, str) or location_type not in _LOCATION_TYPES:
                raise ValueError("Unsupported incident location type.")
            if not isinstance(location_confidence, str) or location_confidence not in _CONFIDENCES:
                raise ValueError("Unsupported incident location confidence.")
            if location_type == "canonical_spatial":
                raise ValueError("Canonical spatial IDs are not accepted by this intake adapter.")
            if location_ref is not None and (
                not isinstance(location_ref, str) or not location_ref.strip()
            ):
                raise ValueError("Location reference must be non-empty when supplied.")
        elif location_ref is not None:
            raise ValueError("A location reference requires a location description.")

        decision = self._require(
            credential, "bp12.incident.create", "incidents:intake"
        )
        if type(decision.active_person_id) is not int or decision.active_person_id < 1:
            raise PermissionError("Access denied.")
        actor_ref = f"officer-person:{decision.active_person_id}"
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT sw_incident.create_incident(
                          %s,%s,%s,%s,%s,NULL,%s,%s,%s,%s,%s,%s,%s,%s,NULL
                        )
                        """,
                        (
                            source_type, source_record_id, narrative, actor_ref,
                            idempotency_key, caller_identity_state, category_code,
                            priority, severity_code, location_raw, location_ref,
                            location_type, location_confidence,
                        ),
                    )
                    row = cur.fetchone()
                    if row is None or type(row[0]) is not int or row[0] < 1:
                        raise IncidentServiceError("Incident creation returned no identity.")
                    incident_id = row[0]
                    # The BP35 work item is written in this same transaction. A
                    # failed enqueue therefore rolls back the incident as well.
                    event_key = f"bp12-incident-created:{incident_id}"
                    cur.execute(
                        "SELECT event_id FROM sw_runtime.event_work WHERE idempotency_key=%s",
                        (event_key,),
                    )
                    if cur.fetchone() is None:
                        cur.execute(
                            """
                            SELECT i.created_event_id, s.world_tick
                            FROM sw_incident.incident i
                            CROSS JOIN sw_runtime.state s
                            WHERE i.incident_id=%s AND s.singleton=1
                            """,
                            (incident_id,),
                        )
                        event_source = cur.fetchone()
                        if (event_source is None or type(event_source[0]) is not int
                                or event_source[0] < 1 or type(event_source[1]) is not int
                                or event_source[1] < 0):
                            raise IncidentServiceError("Incident event provenance is unavailable.")
                        cur.execute(
                            """
                            SELECT sw_runtime.submit_event_work(
                              %s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s
                            )
                            """,
                            (
                                "INCIDENT_CREATED", "police", "bp12:incident:created",
                                1, 1, event_source[1], 0, event_key, actor_ref,
                                "bp12", f"incident:{incident_id}", event_source[0],
                                None, "internal", 5,
                            ),
                        )
                        queued = cur.fetchone()
                        if queued is None or type(queued[0]) is not int or queued[0] < 1:
                            raise IncidentServiceError("Incident notification work was not queued.")
                conn.commit()
            return row[0]
        except PermissionError:
            raise
        except IncidentServiceError:
            raise
        except Exception as exc:
            raise IncidentServiceError("Incident intake could not be completed.") from exc
