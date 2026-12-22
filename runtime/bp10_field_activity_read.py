"""Officer-authorised, field-redacted BP10 operational read model."""
from __future__ import annotations
from typing import Any, Callable
from uuid import UUID
from runtime.redaction import FieldAccessRule, redact_record
from runtime.security import AuthorizationService, PrincipalKind

def _source_read_allowed(authorization: AuthorizationService, credential: str,
                         principal_id: UUID, source_ref: str, purpose: str) -> bool:
    if not isinstance(source_ref, str) or not source_ref.strip():
        return False
    resource = source_ref if source_ref.startswith("source:") else f"source:{source_ref}"
    decision = authorization.decide(
        credential, action="read", resource=resource,
        purpose=f"{purpose}:source", expected_principal_id=principal_id,
        expected_principal_kind=PrincipalKind.OFFICER,
    )
    return decision.allowed


_FIELDS = (
    "field_activity_id", "deployment_id", "unit_id", "activity_type", "status",
    "started_tick", "arrived_tick", "start_location_ref", "arrival_location_ref",
    "actor_ref", "authority_ref", "paused_tick",
)
_RULES = {name: FieldAccessRule(action="bp10.field_activity.read_field") for name in _FIELDS}


class FieldActivityReadError(RuntimeError):
    """The current BP10 operational projection is unavailable."""


class PostgresFieldActivityReadPort:
    """Read through BP10's bounded SECURITY DEFINER projection, never its tables."""
    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def read_one(self, field_activity_id: UUID) -> dict | None:
        if not isinstance(field_activity_id, UUID):
            raise ValueError("field_activity_id must be a UUID")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT field_activity_id,deployment_id,unit_id,activity_type,"
                        "status,started_tick,arrived_tick,completed_tick,start_location_ref,"
                        "arrival_location_ref,actor_ref,authority_ref "
                        "FROM sw_police.field_activity_review(%s)", (field_activity_id,)
                    )
                    rows = cur.fetchall()
            if not rows:
                return None
            if len(rows) != 1 or not isinstance(rows[0], (tuple, list)) or len(rows[0]) != 12:
                raise ValueError("BP10 activity review returned a malformed result.")
            keys = (
                "field_activity_id","deployment_id","unit_id","activity_type","status",
                "started_tick","arrived_tick","completed_tick","start_location_ref",
                "arrival_location_ref","actor_ref","authority_ref",
            )
            record = dict(zip(keys, rows[0], strict=True))
            if (
                record["field_activity_id"] != field_activity_id
                or not isinstance(record["field_activity_id"], UUID)
                or not isinstance(record["deployment_id"], UUID)
                or not isinstance(record["unit_id"], str) or not record["unit_id"].strip()
                or record["status"] not in {"en_route","on_scene","completed","cancelled","handed_over","unable"}
                or type(record["started_tick"]) is not int or record["started_tick"] < 0
                or (record["arrived_tick"] is not None and type(record["arrived_tick"]) is not int)
                or (record["completed_tick"] is not None and type(record["completed_tick"]) is not int)
                or (record["status"] == "completed" and record["completed_tick"] is None)
                or (record["status"] in {"en_route", "on_scene"} and record["completed_tick"] is not None)
            ):
                raise ValueError("BP10 activity review returned invalid identity or state.")
            return record
        except Exception as exc:
            raise FieldActivityReadError("Field activity review is unavailable.") from exc

    def read_current(self, *, limit: int = 50) -> list[dict]:
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("Field activity limit must be between 1 and 100.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT field_activity_id,deployment_id,unit_id,activity_type,"
                        "status,started_tick,arrived_tick,start_location_ref,"
                        "arrival_location_ref,actor_ref,authority_ref,paused_tick "
                        "FROM sw_police.current_field_activities(%s)", (limit,)
                    )
                    rows = cur.fetchall()
            result = []
            for row in rows:
                if not isinstance(row, (tuple, list)) or len(row) != len(_FIELDS):
                    raise ValueError("BP10 field-activity reader returned a malformed row.")
                record = dict(zip(_FIELDS, row, strict=True))
                if (not isinstance(record["field_activity_id"], UUID)
                    or not isinstance(record["deployment_id"], UUID)
                    or not isinstance(record["unit_id"], str) or not record["unit_id"].strip()
                    or record["status"] not in {"en_route", "on_scene", "paused"}
                    or type(record["started_tick"]) is not int
                    or (record["arrived_tick"] is not None and type(record["arrived_tick"]) is not int)
                    or (record["paused_tick"] is not None and type(record["paused_tick"]) is not int)
                    or (record["status"] == "paused" and type(record["paused_tick"]) is not int)):
                    raise ValueError("BP10 field-activity reader returned invalid identity or state.")
                result.append(record)
            return result
        except Exception as exc:
            raise FieldActivityReadError("Current field activity is unavailable.") from exc


class PostgresAuthorisedFieldActivityReader:
    """Apply record-level and recipient-specific field grants before disclosure."""
    def __init__(self, reader: Any, authorization: AuthorizationService, principal_id: UUID,
                 *, purpose: str = "police_workflow"):
        if not all(callable(getattr(reader, name, None)) for name in ("read_current", "read_one")):
            raise TypeError("reader must implement read_current and read_one")
        if not isinstance(authorization, AuthorizationService):
            raise TypeError("authorization must be an AuthorizationService")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        if purpose != "police_workflow":
            raise ValueError("field activity purpose must be police_workflow")
        self._reader, self._authorization = reader, authorization
        self._principal_id, self._purpose = principal_id, purpose

    def read_one(self, credential: str, field_activity_id: UUID) -> dict | None:
        if not isinstance(field_activity_id, UUID):
            raise ValueError("field_activity_id must be a UUID")
        decision = self._authorization.decide(
            credential, action="bp10.field_activity.review.read",
            resource=f"field-activity:{field_activity_id}/review",
            purpose=self._purpose, expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not decision.allowed:
            raise PermissionError("Access denied.")
        row = self._reader.read_one(field_activity_id)
        if row is None:
            return None
        if not isinstance(row, dict) or row.get("field_activity_id") != field_activity_id:
            raise ValueError("BP10 activity review returned a mismatched identity.")
        rules = dict(_RULES)
        rules["completed_tick"] = FieldAccessRule(action="bp10.field_activity.read_field")
        return redact_record(
            row, credential=credential, resource=f"field-activity:{field_activity_id}",
            purpose=self._purpose, authorization=self._authorization, field_rules=rules,
        )

    def read_current(self, credential: str, *, limit: int = 50) -> list[dict]:
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("Field activity limit must be between 1 and 100.")
        decision = self._authorization.decide(
            credential, action="bp10.field_activity.board.read",
            resource="field-activities:current", purpose=self._purpose,
            expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not decision.allowed:
            raise PermissionError("Access denied.")
        rows = self._reader.read_current(limit=limit)
        output = []
        for row in rows:
            if not isinstance(row, dict):
                raise ValueError("BP10 field-activity reader returned an invalid row.")
            activity_id = row.get("field_activity_id")
            if not isinstance(activity_id, UUID):
                raise ValueError("BP10 field-activity reader returned an invalid identity.")
            output.append(redact_record(
                row, credential=credential, resource=f"field-activity:{activity_id}",
                purpose=self._purpose, authorization=self._authorization, field_rules=_RULES,
            ))
        return output


_MOVEMENT_FIELDS = (
    "movement_event_id", "field_activity_id", "sequence_no",
    "from_location_ref", "to_location_ref", "effective_tick",
    "actor_ref", "authority_ref", "reason", "source_ref",
)
_MOVEMENT_RULES = {
    name: FieldAccessRule(action="bp10.field_activity.movement.read_field")
    for name in _MOVEMENT_FIELDS
}


class PostgresFieldActivityMovementReadPort:
    """Read bounded movement history through its SECURITY DEFINER projection."""
    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def read_history(self, field_activity_id: UUID, *, limit: int = 50) -> list[dict]:
        if not isinstance(field_activity_id, UUID):
            raise ValueError("field_activity_id must be a UUID")
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("Movement history limit must be between 1 and 100.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT movement_event_id,field_activity_id,sequence_no,"
                        "from_location_ref,to_location_ref,effective_tick,actor_ref,"
                        "authority_ref,reason,source_ref "
                        "FROM sw_police.current_field_activity_movements(%s,%s)",
                        (field_activity_id, limit),
                    )
                    rows = cur.fetchall()
            output = []
            for row in rows:
                if not isinstance(row, (tuple, list)) or len(row) != len(_MOVEMENT_FIELDS):
                    raise ValueError("BP10 movement reader returned a malformed row.")
                item = dict(zip(_MOVEMENT_FIELDS, row, strict=True))
                if (
                    type(item["movement_event_id"]) is not int or item["movement_event_id"] < 1
                    or item["field_activity_id"] != field_activity_id
                    or type(item["sequence_no"]) is not int or item["sequence_no"] < 1
                    or type(item["effective_tick"]) is not int or item["effective_tick"] < 0
                    or not all(isinstance(item[k], str) and item[k].strip()
                               for k in ("from_location_ref","to_location_ref","actor_ref",
                                         "authority_ref","reason","source_ref"))
                ):
                    raise ValueError("BP10 movement reader returned invalid identity or fields.")
                output.append(item)
            if [x["sequence_no"] for x in output] != sorted(
                (x["sequence_no"] for x in output), reverse=True
            ):
                raise ValueError("BP10 movement reader returned unordered history.")
            return output
        except Exception as exc:
            raise FieldActivityReadError("Field activity movement history is unavailable.") from exc


class PostgresAuthorisedFieldActivityMovementReader:
    """Officer-only movement history with per-field BP42 redaction."""
    def __init__(self, reader: Any, authorization: AuthorizationService, principal_id: UUID,
                 *, purpose: str = "police_workflow"):
        if not callable(getattr(reader, "read_history", None)):
            raise TypeError("reader must implement read_history")
        if not isinstance(authorization, AuthorizationService):
            raise TypeError("authorization must be an AuthorizationService")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        if purpose != "police_workflow":
            raise ValueError("movement history purpose must be police_workflow")
        self._reader, self._authorization = reader, authorization
        self._principal_id, self._purpose = principal_id, purpose

    def read_history(self, credential: str, field_activity_id: UUID, *, limit: int = 50) -> list[dict]:
        if not isinstance(field_activity_id, UUID):
            raise ValueError("field_activity_id must be a UUID")
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("Movement history limit must be between 1 and 100.")
        decision = self._authorization.decide(
            credential, action="bp10.field_activity.movement.read",
            resource=f"field-activity:{field_activity_id}/movement",
            purpose=self._purpose, expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not decision.allowed:
            raise PermissionError("Access denied.")
        rows = self._reader.read_history(field_activity_id, limit=limit)
        output = []
        for row in rows:
            if not isinstance(row, dict) or row.get("field_activity_id") != field_activity_id:
                raise ValueError("BP10 movement history returned a mismatched activity.")
            event_id = row.get("movement_event_id")
            if type(event_id) is not int or event_id < 1:
                raise ValueError("BP10 movement history returned an invalid event identity.")
            if not _source_read_allowed(
                self._authorization, credential, self._principal_id,
                row.get("source_ref"), self._purpose,
            ):
                continue
            output.append(redact_record(
                row, credential=credential,
                resource=f"field-activity:{field_activity_id}/movement-event:{event_id}",
                purpose=self._purpose, authorization=self._authorization,
                field_rules=_MOVEMENT_RULES,
            ))
        return output


_OBSERVATION_FIELDS = (
    "observation_id", "field_activity_id", "observation_type", "description",
    "subject_ref", "location_ref", "observed_tick", "actor_ref",
    "authority_ref", "reason", "source_ref", "source_event_id",
)
_OBSERVATION_RULES = {
    name: FieldAccessRule(action="bp10.field_activity.observation.read_field")
    for name in _OBSERVATION_FIELDS
}


class PostgresFieldActivityObservationReadPort:
    """Read one bounded observation history through its SECURITY DEFINER projection."""
    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def read_history(self, field_activity_id: UUID, *, limit: int = 50) -> list[dict]:
        if not isinstance(field_activity_id, UUID):
            raise ValueError("field_activity_id must be a UUID")
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("Observation history limit must be between 1 and 100.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT observation_id,field_activity_id,observation_type,"
                        "description,subject_ref,location_ref,observed_tick,actor_ref,"
                        "authority_ref,reason,source_ref,source_event_id "
                        "FROM sw_police.field_activity_observation_history(%s,%s)",
                        (field_activity_id, limit),
                    )
                    rows = cur.fetchall()
            output = []
            for row in rows:
                if not isinstance(row, (tuple, list)) or len(row) != len(_OBSERVATION_FIELDS):
                    raise ValueError("BP10 observation reader returned a malformed row.")
                item = dict(zip(_OBSERVATION_FIELDS, row, strict=True))
                if (
                    not isinstance(item["observation_id"], UUID)
                    or item["field_activity_id"] != field_activity_id
                    or item["observation_type"] not in {
                        "community_contact", "suspicious_activity", "vehicle_observation",
                        "premises_observation", "road_hazard", "public_safety_hazard",
                        "welfare_concern", "traffic_condition", "other",
                    }
                    or not isinstance(item["description"], str) or not item["description"].strip()
                    or not isinstance(item["location_ref"], str) or not item["location_ref"].strip()
                    or type(item["observed_tick"]) is not int or item["observed_tick"] < 0
                    or not all(isinstance(item[k], str) and item[k].strip()
                               for k in ("actor_ref","authority_ref","reason","source_ref"))
                    or type(item["source_event_id"]) is not int or item["source_event_id"] < 1
                    or (item["subject_ref"] is not None and
                        (not isinstance(item["subject_ref"], str) or not item["subject_ref"].strip()))
                ):
                    raise ValueError("BP10 observation reader returned invalid identity or fields.")
                output.append(item)
            order = [(x["observed_tick"], str(x["observation_id"])) for x in output]
            if order != sorted(order, reverse=True):
                raise ValueError("BP10 observation history is not in canonical order.")
            return output
        except Exception as exc:
            raise FieldActivityReadError("Field observation history is unavailable.") from exc


class PostgresAuthorisedFieldActivityObservationReader:
    """Officer-only observation history with independent field-level redaction."""
    def __init__(self, reader: Any, authorization: AuthorizationService, principal_id: UUID,
                 *, purpose: str = "police_workflow"):
        if not callable(getattr(reader, "read_history", None)):
            raise TypeError("reader must implement read_history")
        if not isinstance(authorization, AuthorizationService):
            raise TypeError("authorization must be an AuthorizationService")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        if purpose != "police_workflow":
            raise ValueError("observation history purpose must be police_workflow")
        self._reader, self._authorization = reader, authorization
        self._principal_id, self._purpose = principal_id, purpose

    def read_history(self, credential: str, field_activity_id: UUID, *, limit: int = 50) -> list[dict]:
        if not isinstance(field_activity_id, UUID):
            raise ValueError("field_activity_id must be a UUID")
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("Observation history limit must be between 1 and 100.")
        decision = self._authorization.decide(
            credential, action="bp10.field_activity.observation.read",
            resource=f"field-activity:{field_activity_id}/observations",
            purpose=self._purpose, expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not decision.allowed:
            raise PermissionError("Access denied.")
        rows = self._reader.read_history(field_activity_id, limit=limit)
        output = []
        for row in rows:
            if not isinstance(row, dict) or row.get("field_activity_id") != field_activity_id:
                raise ValueError("BP10 observation history returned a mismatched activity.")
            observation_id = row.get("observation_id")
            if not isinstance(observation_id, UUID):
                raise ValueError("BP10 observation history returned an invalid identity.")
            if not _source_read_allowed(
                self._authorization, credential, self._principal_id,
                row.get("source_ref"), self._purpose,
            ):
                continue
            output.append(redact_record(
                row, credential=credential,
                resource=f"field-activity:{field_activity_id}/observation:{observation_id}",
                purpose=self._purpose, authorization=self._authorization,
                field_rules=_OBSERVATION_RULES,
            ))
        return output
