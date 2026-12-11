"""BP42-authorised readers for BP10 contacts, traffic activity and patrol checkpoints."""
from __future__ import annotations

from typing import Any, Callable
from uuid import UUID

from runtime.redaction import FieldAccessRule, redact_record
from runtime.security import AuthorizationService, PrincipalKind


_CONTACT_FIELDS = (
    "contact_id","contact_kind","contact_state","person_ref","identity_status",
    "contact_basis","consent_state","detention_state","start_location_ref",
    "started_tick","ended_tick","end_location_ref","end_outcome",
)
_TRAFFIC_FIELDS = (
    "traffic_event_id","contact_id","vehicle_ref","observed_registration",
    "registration_check_ref","stop_reason","safe_location_ref","traffic_state",
    "started_tick","ended_tick","outcome","incident_ref",
)
_ASSISTANCE_FIELDS = ("assistance_request_id","request_kind","urgency","request_reason","location_ref","requested_tick","actor_ref")
_COVERAGE_FIELDS = (
    "plan_id","beat_id","beat_code","target_presence_minutes",
    "planned_checkpoint_count","reached_checkpoint_count","missed_checkpoint_count",
    "unverified_checkpoint_count","checkpoint_gap_count",
    "distinct_activities_with_presence","first_verified_tick","last_verified_tick",
    "checkpoint_coverage_percent","checkpoint_gap_percent","evidence_state",
)
_CHECKPOINT_FIELDS = (
    "checkpoint_event_id","beat_id","field_activity_id","checkpoint_ref",
    "checkpoint_result","effective_tick","reason",
)


class FieldActivityOperationsReadError(RuntimeError):
    """The bounded BP10 field-operations read model is unavailable."""


class PostgresFieldActivityOperationsReadPort:
    """Read BP10 operations only through bounded SECURITY DEFINER functions."""

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def _read(self, query: str, params: tuple, fields: tuple[str, ...]) -> list[dict]:
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(query, params)
                    rows = cur.fetchall()
            output=[]
            for row in rows:
                if not isinstance(row,(tuple,list)) or len(row)!=len(fields):
                    raise ValueError("BP10 operations reader returned a malformed row")
                output.append(dict(zip(fields,row,strict=True)))
            return output
        except Exception as exc:
            raise FieldActivityOperationsReadError("BP10 field operations history is unavailable.") from exc

    def read_contacts(self, field_activity_id: UUID, *, limit: int = 50) -> list[dict]:
        if not isinstance(field_activity_id,UUID):
            raise ValueError("field_activity_id must be a UUID")
        if type(limit) is not int or not 1<=limit<=100:
            raise ValueError("Contact history limit must be between 1 and 100")
        rows=self._read(
            "SELECT contact_id,contact_kind,contact_state,person_ref,identity_status,"
            "contact_basis,consent_state,detention_state,start_location_ref,started_tick,"
            "ended_tick,end_location_ref,end_outcome "
            "FROM sw_police.field_activity_contact_history(%s,%s)",
            (field_activity_id,limit),_CONTACT_FIELDS,
        )
        for row in rows:
            if (not isinstance(row["contact_id"],UUID)
                or row["contact_kind"] not in {"public_assistance","welfare_check","voluntary_enquiry","traffic_contact","other"}
                or row["contact_state"] not in {"open","ended"}
                or row["identity_status"] not in {"unknown","self_reported","document_supported","independently_confirmed"}
                or row["consent_state"] not in {"not_applicable","unknown","given","declined","withdrawn"}
                or row["detention_state"] not in {"not_detained","detained_under_separate_authority"}
                or (row["person_ref"] is None and row["identity_status"]!="unknown")
                or type(row["started_tick"]) is not int or row["started_tick"]<0
                or (row["ended_tick"] is not None and (type(row["ended_tick"]) is not int or row["ended_tick"]<row["started_tick"]))
                or not all(isinstance(row[k],str) and row[k].strip()
                           for k in ("contact_basis","start_location_ref"))):
                raise FieldActivityOperationsReadError("BP10 contact history returned invalid identity or state")
        order=[(r["started_tick"],str(r["contact_id"])) for r in rows]
        if order!=sorted(order):
            raise FieldActivityOperationsReadError("BP10 contact history is not in canonical order")
        return rows

    def read_traffic(self, field_activity_id: UUID, *, limit: int = 50) -> list[dict]:
        if not isinstance(field_activity_id,UUID):
            raise ValueError("field_activity_id must be a UUID")
        if type(limit) is not int or not 1<=limit<=100:
            raise ValueError("Traffic history limit must be between 1 and 100")
        rows=self._read(
            "SELECT traffic_event_id,contact_id,vehicle_ref,observed_registration,"
            "registration_check_ref,stop_reason,safe_location_ref,traffic_state,"
            "started_tick,ended_tick,outcome,incident_ref "
            "FROM sw_police.field_activity_traffic_history(%s,%s)",
            (field_activity_id,limit),_TRAFFIC_FIELDS,
        )
        for row in rows:
            if (not isinstance(row["traffic_event_id"],UUID) or not isinstance(row["contact_id"],UUID)
                or row["traffic_state"] not in {"active","ended","collision_referred","abandoned"}
                or type(row["started_tick"]) is not int or row["started_tick"]<0
                or (row["ended_tick"] is not None and (type(row["ended_tick"]) is not int or row["ended_tick"]<row["started_tick"]))
                or (row["traffic_state"]=="collision_referred" and not row["incident_ref"])
                or not all(isinstance(row[k],str) and row[k].strip()
                           for k in ("vehicle_ref","stop_reason","safe_location_ref"))):
                raise FieldActivityOperationsReadError("BP10 traffic history returned invalid identity or state")
        order=[(r["started_tick"],str(r["traffic_event_id"])) for r in rows]
        if order!=sorted(order):
            raise FieldActivityOperationsReadError("BP10 traffic history is not in canonical order")
        return rows

    def read_assistance(self, field_activity_id: UUID, *, limit: int = 50) -> list[dict]:
        if not isinstance(field_activity_id,UUID):
            raise ValueError("field_activity_id must be a UUID")
        if type(limit) is not int or not 1<=limit<=200:
            raise ValueError("Assistance history limit must be between 1 and 200")
        rows=self._read(
            "SELECT assistance_request_id,request_kind,urgency,request_reason,location_ref,requested_tick,actor_ref "
            "FROM sw_police.field_activity_assistance_history(%s,%s)",
            (field_activity_id,limit),_ASSISTANCE_FIELDS,
        )
        for row in rows:
            if (not isinstance(row["assistance_request_id"],UUID)
                or row["request_kind"] not in {"backup","medical","supervisor","specialist","distress","interagency"}
                or row["urgency"] not in {"routine","urgent","emergency"}
                or (row["request_kind"]=="distress" and row["urgency"]!="emergency")
                or type(row["requested_tick"]) is not int or row["requested_tick"]<0):
                raise FieldActivityOperationsReadError("BP10 assistance history returned invalid identity or state")
        order=[(r["requested_tick"],str(r["assistance_request_id"])) for r in rows]
        if order!=sorted(order):
            raise FieldActivityOperationsReadError("BP10 assistance history is not in canonical order")
        return rows

    def read_coverage_evidence(self, plan_id: UUID) -> list[dict]:
        if not isinstance(plan_id, UUID):
            raise ValueError("plan_id must be a UUID")
        rows = self._read(
            "SELECT plan_id,beat_id,beat_code,target_presence_minutes,"
            "planned_checkpoint_count,reached_checkpoint_count,missed_checkpoint_count,"
            "unverified_checkpoint_count,checkpoint_gap_count,distinct_activities_with_presence,"
            "first_verified_tick,last_verified_tick,checkpoint_coverage_percent,checkpoint_gap_percent,evidence_state "
            "FROM sw_police.patrol_coverage_evidence(%s)",
            (plan_id,), _COVERAGE_FIELDS,
        )
        for row in rows:
            if (row["plan_id"] != plan_id or not isinstance(row["beat_id"], UUID)
                or not isinstance(row["beat_code"], str) or not row["beat_code"].strip()
                or any(type(row[k]) is not int or row[k] < 0 for k in (
                    "target_presence_minutes","planned_checkpoint_count",
                    "reached_checkpoint_count","missed_checkpoint_count",
                    "unverified_checkpoint_count","checkpoint_gap_count",
                    "distinct_activities_with_presence"))
                or row["evidence_state"] not in {
                    "no_checkpoints_configured","no_verified_presence","verified_checkpoint_presence"
                }
                or row["reached_checkpoint_count"] + row["missed_checkpoint_count"] + row["unverified_checkpoint_count"] != row["planned_checkpoint_count"]
                or row["checkpoint_gap_count"] != row["planned_checkpoint_count"] - row["reached_checkpoint_count"]
                or (row["checkpoint_coverage_percent"] is not None and
                    not 0 <= float(row["checkpoint_coverage_percent"]) <= 100)
                or (row["checkpoint_gap_percent"] is not None and
                    not 0 <= float(row["checkpoint_gap_percent"]) <= 100)
                or (row["checkpoint_coverage_percent"] is not None and
                    round(float(row["checkpoint_coverage_percent"]) + float(row["checkpoint_gap_percent"]), 1) != 100.0)):
                raise FieldActivityOperationsReadError("BP10 coverage evidence returned invalid data")
            if row["evidence_state"] == "verified_checkpoint_presence" and row["first_verified_tick"] is None:
                raise FieldActivityOperationsReadError("BP10 coverage evidence lacks a verified tick")
        return rows

    def read_checkpoints(self, plan_id: UUID, *, limit: int = 100) -> list[dict]:
        if not isinstance(plan_id,UUID):
            raise ValueError("plan_id must be a UUID")
        if type(limit) is not int or not 1<=limit<=500:
            raise ValueError("Checkpoint history limit must be between 1 and 500")
        rows=self._read(
            "SELECT checkpoint_event_id,beat_id,field_activity_id,checkpoint_ref,"
            "checkpoint_result,effective_tick,reason "
            "FROM sw_police.patrol_checkpoint_history(%s,%s)",
            (plan_id,limit),_CHECKPOINT_FIELDS,
        )
        for row in rows:
            if (not isinstance(row["checkpoint_event_id"],UUID) or not isinstance(row["beat_id"],UUID)
                or not isinstance(row["field_activity_id"],UUID)
                or row["checkpoint_result"] not in {"reached","missed"}
                or type(row["effective_tick"]) is not int or row["effective_tick"]<0
                or not all(isinstance(row[k],str) and row[k].strip()
                           for k in ("checkpoint_ref","reason"))):
                raise FieldActivityOperationsReadError("BP10 checkpoint history returned invalid identity or state")
        order=[(r["effective_tick"],str(r["checkpoint_event_id"])) for r in rows]
        if order!=sorted(order):
            raise FieldActivityOperationsReadError("BP10 checkpoint history is not in canonical order")
        return rows


class PostgresAuthorisedFieldActivityOperationsReader:
    """Apply officer-only BP42 decisions and per-field redaction before disclosure."""

    def __init__(self, reader: Any, authorization: AuthorizationService, principal_id: UUID,
                 *, purpose: str = "police_workflow"):
        if not all(callable(getattr(reader,name,None)) for name in ("read_contacts","read_traffic","read_checkpoints","read_assistance","read_coverage_evidence")):
            raise TypeError("reader must implement contact, traffic and checkpoint history")
        if not isinstance(authorization,AuthorizationService):
            raise TypeError("authorization must be an AuthorizationService")
        if not isinstance(principal_id,UUID):
            raise TypeError("principal_id must be a UUID")
        if purpose!="police_workflow":
            raise ValueError("BP10 operations read purpose must be police_workflow")
        self._reader,self._authorization=reader,authorization
        self._principal_id,self._purpose=principal_id,purpose

    def _linked_resources(self, row: dict) -> tuple[str, ...]:
        kinds = {
            "person_ref": "person", "actor_ref": "person",
            "start_location_ref": "location", "end_location_ref": "location",
            "safe_location_ref": "location", "location_ref": "location",
            "checkpoint_ref": "location", "vehicle_ref": "vehicle",
            "incident_ref": "incident", "registration_check_ref": "source",
            "authority_ref": "authority", "beat_id": "beat",
            "field_activity_id": "field-activity", "contact_id": "contact",
            "plan_id": "coverage-plan",
        }
        resources = []
        for field_name, kind in kinds.items():
            value = row.get(field_name)
            if value is None:
                continue
            ref = str(value).strip()
            if not ref:
                continue
            if field_name == "actor_ref" and ref.startswith("officer-person:"):
                ref = ref[len("officer-person:"):]
            resource = ref if ref.startswith(f"{kind}:") else f"{kind}:{ref}"
            resources.append(resource)
        return tuple(dict.fromkeys(resources))

    def _linked_access_allowed(self, credential: str, row: dict) -> bool:
        for resource in self._linked_resources(row):
            decision = self._authorization.decide(
                credential, action="read", resource=resource,
                purpose=f"{self._purpose}:linked",
                expected_principal_id=self._principal_id,
                expected_principal_kind=PrincipalKind.OFFICER,
            )
            if not decision.allowed:
                return False
        return True

    def _read(self,credential:str,*,action:str,resource:str,read_call:Callable[[],list[dict]],identity_key:str,field_action:str)->list[dict]:
        decision=self._authorization.decide(
            credential,action=action,resource=resource,purpose=self._purpose,
            expected_principal_id=self._principal_id,expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not decision.allowed:
            raise PermissionError("Access denied.")
        rows=read_call()
        rules={name:FieldAccessRule(action=field_action) for name in rows[0]} if rows else {}
        output=[]
        for row in rows:
            record_id=row.get(identity_key)
            if not isinstance(record_id,UUID):
                raise ValueError("BP10 operations history returned an invalid record identity.")
            if not self._linked_access_allowed(credential, row):
                continue
            output.append(redact_record(
                row,credential=credential,resource=f"{resource}/{identity_key}:{record_id}",
                purpose=self._purpose,authorization=self._authorization,field_rules=rules,
            ))
        return output

    def read_contacts(self,credential:str,field_activity_id:UUID,*,limit:int=50)->list[dict]:
        if not isinstance(field_activity_id,UUID): raise ValueError("field_activity_id must be a UUID")
        return self._read(credential,action="bp10.field_activity.contact.read",
            resource=f"field-activity:{field_activity_id}/contacts",
            read_call=lambda:self._reader.read_contacts(field_activity_id,limit=limit),
            identity_key="contact_id",field_action="bp10.field_activity.contact.read_field")

    def read_traffic(self,credential:str,field_activity_id:UUID,*,limit:int=50)->list[dict]:
        if not isinstance(field_activity_id,UUID): raise ValueError("field_activity_id must be a UUID")
        return self._read(credential,action="bp10.field_activity.traffic.read",
            resource=f"field-activity:{field_activity_id}/traffic",
            read_call=lambda:self._reader.read_traffic(field_activity_id,limit=limit),
            identity_key="traffic_event_id",field_action="bp10.field_activity.traffic.read_field")

    def read_assistance(self,credential:str,field_activity_id:UUID,*,limit:int=50)->list[dict]:
        if not isinstance(field_activity_id,UUID): raise ValueError("field_activity_id must be a UUID")
        return self._read(credential,action="bp10.field_activity.assistance.read",
            resource=f"field-activity:{field_activity_id}/assistance",
            read_call=lambda:self._reader.read_assistance(field_activity_id,limit=limit),
            identity_key="assistance_request_id",field_action="bp10.field_activity.assistance.read_field")

    def read_coverage_evidence(self,credential:str,plan_id:UUID)->list[dict]:
        if not isinstance(plan_id,UUID): raise ValueError("plan_id must be a UUID")
        return self._read(credential,action="bp10.patrol.coverage.read",
            resource=f"coverage-plan:{plan_id}/evidence",
            read_call=lambda:self._reader.read_coverage_evidence(plan_id),
            identity_key="beat_id",field_action="bp10.patrol.coverage.read_field")

    def read_checkpoints(self,credential:str,plan_id:UUID,*,limit:int=100)->list[dict]:
        if not isinstance(plan_id,UUID): raise ValueError("plan_id must be a UUID")
        return self._read(credential,action="bp10.patrol.checkpoint.read",
            resource=f"coverage-plan:{plan_id}/checkpoints",
            read_call=lambda:self._reader.read_checkpoints(plan_id,limit=limit),
            identity_key="checkpoint_event_id",field_action="bp10.patrol.checkpoint.read_field")
