"""Officer-authorised, field-redacted BP10 operational read model."""
from __future__ import annotations
from typing import Any, Callable
from uuid import UUID
from runtime.redaction import FieldAccessRule, redact_record
from runtime.security import AuthorizationService, PrincipalKind

_FIELDS = (
    "field_activity_id", "deployment_id", "unit_id", "activity_type", "status",
    "started_tick", "arrived_tick", "start_location_ref", "arrival_location_ref",
    "actor_ref", "authority_ref",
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

    def read_current(self, *, limit: int = 50) -> list[dict]:
        if type(limit) is not int or not 1 <= limit <= 100:
            raise ValueError("Field activity limit must be between 1 and 100.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT field_activity_id,deployment_id,unit_id,activity_type,"
                        "status,started_tick,arrived_tick,start_location_ref,"
                        "arrival_location_ref,actor_ref,authority_ref "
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
                    or record["status"] not in {"en_route", "on_scene"}
                    or type(record["started_tick"]) is not int
                    or (record["arrived_tick"] is not None and type(record["arrived_tick"]) is not int)):
                    raise ValueError("BP10 field-activity reader returned invalid identity or state.")
                result.append(record)
            return result
        except Exception as exc:
            raise FieldActivityReadError("Current field activity is unavailable.") from exc


class PostgresAuthorisedFieldActivityReader:
    """Apply record-level and recipient-specific field grants before disclosure."""
    def __init__(self, reader: Any, authorization: AuthorizationService, principal_id: UUID,
                 *, purpose: str = "police_workflow"):
        if not callable(getattr(reader, "read_current", None)):
            raise TypeError("reader must implement read_current")
        if not isinstance(authorization, AuthorizationService):
            raise TypeError("authorization must be an AuthorizationService")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        if purpose != "police_workflow":
            raise ValueError("field activity purpose must be police_workflow")
        self._reader, self._authorization = reader, authorization
        self._principal_id, self._purpose = principal_id, purpose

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
