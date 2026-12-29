"""PostgreSQL-backed BP44 change-control register.

The in-memory BP44ControlRegister remains the lightweight test implementation.
This adapter is composed by the trusted durable player application and writes
only to BP44-owned records using the caller's restricted runtime database role.
"""
from __future__ import annotations

import re
from typing import Any

from psycopg.types.json import Jsonb

from runtime.bp44_change_control import (
    BP44ControlRegister, ChangeControlError, ChangeRequest, ChangeStatus,
    ConfigSnapshot, ConfigValue, _digest,
)


class PostgresBP44ControlRegister:
    """Persistent implementation of the BP44 register's application contract."""

    SOURCE_REF = "runtime:bp44_change_control"
    SCHEMA_KEY = "saltwater.runtime.configuration"

    def __init__(self, connect):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def _connection(self):
        return self._connect()

    @staticmethod
    def _event(conn, change_id: str, status: str, actor: str, reason: str,
               evidence_refs: tuple[str, ...] = ()) -> None:
        conn.execute(
            """INSERT INTO sw_change_control.change_event
               (change_id,status,actor_ref,authority_ref,reason,evidence_refs)
               VALUES (%s,%s,%s,%s,%s,%s)""",
            (change_id, status, actor, actor, reason, list(evidence_refs)),
        )

    @staticmethod
    def _change(conn, change_id: str) -> ChangeRequest:
        row = conn.execute(
            """SELECT requester_ref,reason,change_class,scope,affected_divisions,
                      proposed_content_sha256
               FROM sw_change_control.change_request WHERE change_id=%s""",
            (change_id,),
        ).fetchone()
        if row is None:
            raise ChangeControlError("unknown change request")
        events = conn.execute(
            """SELECT status,evidence_refs FROM sw_change_control.change_event
               WHERE change_id=%s ORDER BY event_id""",
            (change_id,),
        ).fetchall()
        if not events:
            raise ChangeControlError("change request has no lifecycle history")
        latest = events[-1][0]
        status_map = {
            "proposed": ChangeStatus.PROPOSED, "triaged": ChangeStatus.PROPOSED,
            "impact_assessed": ChangeStatus.IMPACT_ASSESSED,
            "reviewed": ChangeStatus.IMPACT_ASSESSED,
            "pending_approval": ChangeStatus.PENDING_APPROVAL,
            "approved": ChangeStatus.APPROVED, "scheduled": ChangeStatus.APPROVED,
            "implemented": ChangeStatus.IMPLEMENTED, "tested": ChangeStatus.IMPLEMENTED,
            "verified": ChangeStatus.VERIFIED, "released": ChangeStatus.RELEASED,
            "monitored": ChangeStatus.RELEASED, "closed": ChangeStatus.RELEASED,
            "rejected": ChangeStatus.REJECTED, "withdrawn": ChangeStatus.WITHDRAWN,
            "deferred": ChangeStatus.WITHDRAWN, "cancelled": ChangeStatus.WITHDRAWN,
        }
        status = status_map.get(latest)
        if status is None:
            raise ChangeControlError(f"unsupported persisted change status: {latest}")
        approval = conn.execute(
            """SELECT approver_ref,approved_content_sha256
               FROM sw_change_control.change_approval
               WHERE change_id=%s AND outcome='approved'
               ORDER BY approval_id DESC LIMIT 1""",
            (change_id,),
        ).fetchone()
        impact = conn.execute(
            """SELECT evidence_refs FROM sw_change_control.change_impact_assessment
               WHERE change_id=%s ORDER BY assessment_id DESC LIMIT 1""",
            (change_id,),
        ).fetchone()
        return ChangeRequest(
            change_id, row[0], row[1], row[2], tuple(row[3]), tuple(row[4]),
            status, row[5], approval[0] if approval else None,
            approval[1] if approval else None,
            tuple(event[0] for event in events),
            tuple(impact[0]) if impact else (),
        )

    def record_decision(self, decision_id: str, question: str, outcome: str,
                        authority: str) -> None:
        if not all((decision_id, question, outcome, authority)):
            raise ChangeControlError("decision ID, question, outcome and authority are required")
        digest = _digest((question, outcome, authority))
        with self._connection() as conn:
            existing = conn.execute(
                """SELECT question,outcome,authority_ref,content_sha256
                   FROM sw_change_control.decision_record WHERE decision_id=%s""",
                (decision_id,),
            ).fetchone()
            if existing:
                if existing != (question, outcome, authority, digest):
                    raise ChangeControlError("decision records are immutable")
                return
            conn.execute(
                """INSERT INTO sw_change_control.decision_record
                   (decision_id,question,outcome,authority_ref,content_sha256)
                   VALUES (%s,%s,%s,%s,%s)""",
                (decision_id, question, outcome, authority, digest),
            )

    def create_change(self, change_id: str, requester: str, reason: str,
                      change_class: str, scope: tuple[str, ...],
                      affected_divisions: tuple[str, ...]) -> ChangeRequest:
        if not all((change_id, requester, reason, change_class)) or not scope or not affected_divisions:
            raise ChangeControlError("change identity, reason, scope and affected divisions are required")
        scope = tuple(scope)
        affected_divisions = tuple(affected_divisions)
        digest = _digest((change_id, requester, reason, change_class, scope, affected_divisions))
        with self._connection() as conn:
            conn.execute(
                """INSERT INTO sw_change_control.change_request
                   (change_id,requester_ref,reason,change_class,scope,affected_divisions,
                    proposed_content_sha256,source_ref)
                   VALUES (%s,%s,%s,%s,%s,%s,%s,%s)""",
                (change_id, requester, reason, change_class, Jsonb(list(scope)),
                 list(affected_divisions), digest, self.SOURCE_REF),
            )
            self._event(conn, change_id, "proposed", requester, "Change proposal recorded")
            return self._change(conn, change_id)

    def assess_impact(self, change_id: str, impact_refs: tuple[str, ...]) -> ChangeRequest:
        impact_refs = tuple(impact_refs)
        if not impact_refs or any(not ref for ref in impact_refs):
            raise ChangeControlError("impact assessment references are required")
        with self._connection() as conn:
            item = self._change(conn, change_id)
            if item.status != ChangeStatus.PROPOSED:
                raise ChangeControlError("impact assessment must follow a proposal")
            conn.execute(
                """INSERT INTO sw_change_control.change_impact_assessment
                   (change_id,assessor_ref,impact_summary,affected_divisions,evidence_refs)
                   VALUES (%s,%s,%s,%s,%s)""",
                (change_id, "runtime:bp44", Jsonb({"impact_refs": list(impact_refs)}),
                 list(item.affected_divisions), list(impact_refs)),
            )
            self._event(conn, change_id, "triaged", "runtime:bp44", "Change triaged")
            self._event(conn, change_id, "impact_assessed", "runtime:bp44",
                        "Impact assessment recorded", impact_refs)
            return self._change(conn, change_id)

    def submit_for_approval(self, change_id: str) -> ChangeRequest:
        with self._connection() as conn:
            item = self._change(conn, change_id)
            if item.status != ChangeStatus.IMPACT_ASSESSED or not item.impact_refs:
                raise ChangeControlError("documented impact assessment is required")
            self._event(conn, change_id, "pending_approval", item.requester,
                        "Submitted for approval")
            return self._change(conn, change_id)

    def approve(self, change_id: str, approver: str, approved_hash: str,
                *, explicit_user_approval: bool = False) -> ChangeRequest:
        with self._connection() as conn:
            item = self._change(conn, change_id)
            if item.status != ChangeStatus.PENDING_APPROVAL:
                raise ChangeControlError("change must be pending approval")
            if not approver or approved_hash != item.content_hash:
                raise ChangeControlError("approval must identify the exact change hash and approver")
            if item.change_class in BP44ControlRegister.PROTECTED_CLASSES and not explicit_user_approval:
                raise ChangeControlError("protected change requires explicit user approval")
            approval_ref = (
                f"explicit-user-approval:{approver}" if explicit_user_approval
                else f"application-approval:{approver}"
            )
            conn.execute(
                """INSERT INTO sw_change_control.change_approval
                   (change_id,approved_content_sha256,outcome,approver_ref,authority_ref,
                    rationale,approval_ref)
                   VALUES (%s,%s,'approved',%s,%s,%s,%s)""",
                (change_id, approved_hash, approver, approver,
                 "Approved the exact proposed content hash", approval_ref),
            )
            self._event(conn, change_id, "approved", approver,
                        "Approved exact proposed content hash", (approval_ref,))
            return self._change(conn, change_id)

    def mark_implemented(self, change_id: str) -> ChangeRequest:
        with self._connection() as conn:
            item = self._change(conn, change_id)
            if item.status != ChangeStatus.APPROVED:
                raise ChangeControlError("change must be approved")
            self._event(conn, change_id, "scheduled", item.approval_actor or item.requester,
                        "Implementation scheduled")
            self._event(conn, change_id, "implemented", item.approval_actor or item.requester,
                        "Implementation recorded")
            return self._change(conn, change_id)

    def mark_verified(self, change_id: str, evidence_ref: str) -> ChangeRequest:
        if not evidence_ref:
            raise ChangeControlError("verification evidence is required")
        with self._connection() as conn:
            item = self._change(conn, change_id)
            if item.status != ChangeStatus.IMPLEMENTED:
                raise ChangeControlError("change must be implemented")
            self._event(conn, change_id, "tested", "runtime:bp44", "Verification tests completed")
            self._event(conn, change_id, "verified", "runtime:bp44",
                        "Verification evidence recorded", (evidence_ref,))
            return self._change(conn, change_id)

    def mark_released(self, change_id: str, release_ref: str) -> ChangeRequest:
        if not release_ref:
            raise ChangeControlError("release evidence is required")
        with self._connection() as conn:
            item = self._change(conn, change_id)
            if item.status != ChangeStatus.VERIFIED:
                raise ChangeControlError("change must be verified")
            self._event(conn, change_id, "released", "runtime:bp44",
                        "Release evidence recorded", (release_ref,))
            return self._change(conn, change_id)

    def create_snapshot(self, snapshot_id: str, environment: str, schema_version: str,
                        source_commit: str, values: tuple[ConfigValue, ...],
                        mandatory_keys: tuple[str, ...] = (),
                        *, approval_ref: str | None = None) -> ConfigSnapshot:
        if not all((snapshot_id, environment, schema_version, source_commit)):
            raise ChangeControlError("snapshot metadata is required")
        if environment not in {"development", "test", "staging", "production"}:
            raise ChangeControlError("unsupported snapshot environment")
        if not re.fullmatch(r"[0-9a-f]{40}", source_commit):
            raise ChangeControlError("persistent snapshots require a 40-character source commit")
        if environment == "production" and not approval_ref:
            raise ChangeControlError("production snapshots require an explicit approval reference")
        try:
            version = int(schema_version)
        except (TypeError, ValueError) as exc:
            raise ChangeControlError("persistent schema version must be a positive integer") from exc
        if version < 1 or str(version) != str(schema_version):
            raise ChangeControlError("persistent schema version must be a positive integer")
        values = tuple(values)
        keys = [value.key for value in values]
        if len(set(keys)) != len(keys):
            raise ChangeControlError("configuration keys must be unique")
        missing = set(mandatory_keys) - set(keys)
        if missing:
            raise ChangeControlError("mandatory configuration keys are missing")
        digest = _digest([(v.key, v.value, v.owner, v.description, v.allowed_values,
                           v.minimum, v.maximum) for v in sorted(values, key=lambda x: x.key)])
        properties: dict[str, Any] = {}
        for value in values:
            definition: dict[str, Any] = {
                "description": value.description,
                "type": "boolean" if isinstance(value.value, bool) else
                        "integer" if isinstance(value.value, int) else
                        "number" if isinstance(value.value, float) else "string",
                "owner": value.owner,
            }
            if value.allowed_values:
                definition["enum"] = list(value.allowed_values)
            if value.minimum is not None:
                definition["minimum"] = value.minimum
            if value.maximum is not None:
                definition["maximum"] = value.maximum
            properties[value.key] = definition
        schema_document = {"type": "object", "properties": properties}
        schema_hash = _digest(schema_document)
        with self._connection() as conn:
            conn.execute(
                """INSERT INTO sw_change_control.configuration_schema
                   (schema_key,schema_version,owner_division,schema_document,mandatory_keys,
                    source_ref,schema_sha256)
                   VALUES (%s,%s,'BP44',%s,%s,%s,%s)
                   ON CONFLICT (schema_key,schema_version) DO NOTHING""",
                (self.SCHEMA_KEY, version, Jsonb(schema_document), list(mandatory_keys),
                 self.SOURCE_REF, schema_hash),
            )
            existing_schema = conn.execute(
                """SELECT schema_sha256 FROM sw_change_control.configuration_schema
                   WHERE schema_key=%s AND schema_version=%s""",
                (self.SCHEMA_KEY, version),
            ).fetchone()
            if existing_schema is None or existing_schema[0] != schema_hash:
                raise ChangeControlError("configuration schema version is immutable and already differs")
            conn.execute(
                """INSERT INTO sw_change_control.configuration_snapshot
                   (snapshot_id,environment,schema_key,schema_version,source_commit_sha,
                    approval_ref,content_sha256,created_by)
                   VALUES (%s,%s,%s,%s,%s,%s,%s,%s)""",
                (snapshot_id, environment, self.SCHEMA_KEY, version, source_commit,
                 approval_ref or "not-required:non-production-snapshot", digest, self.SOURCE_REF),
            )
            for value in values:
                import json
                conn.execute(
                    """INSERT INTO sw_change_control.configuration_snapshot_value
                       (snapshot_id,config_key,value_json,classification)
                       VALUES (%s,%s,%s,'internal')""",
                    (snapshot_id, value.key, Jsonb(value.value)),
                )
        return ConfigSnapshot(snapshot_id, environment, str(version), source_commit,\n                              tuple(sorted(values, key=lambda value: value.key)), digest)

    def get_change(self, change_id: str) -> ChangeRequest:
        with self._connection() as conn:
            return self._change(conn, change_id)

    def get_snapshot(self, snapshot_id: str) -> ConfigSnapshot:
        with self._connection() as conn:
            row = conn.execute(
                """SELECT s.environment,s.schema_version,s.source_commit_sha,s.content_sha256,
                          sc.schema_document,sc.mandatory_keys
                   FROM sw_change_control.configuration_snapshot s
                   JOIN sw_change_control.configuration_schema sc
                     ON sc.schema_key=s.schema_key AND sc.schema_version=s.schema_version
                   WHERE s.snapshot_id=%s""",
                (snapshot_id,),
            ).fetchone()
            if row is None:
                raise ChangeControlError("unknown configuration snapshot")
            stored = conn.execute(
                """SELECT config_key,value_json FROM sw_change_control.configuration_snapshot_value
                   WHERE snapshot_id=%s ORDER BY config_key""",
                (snapshot_id,),
            ).fetchall()
            definitions = row[4].get("properties", {})
            values = []
            for key, value in stored:
                definition = definitions.get(key, {})
                values.append(ConfigValue(
                    key, value, definition.get("owner", "BP44"),
                    definition.get("description", "Persisted configuration value"),
                    tuple(definition.get("enum", ())), definition.get("minimum"),
                    definition.get("maximum"),
                ))
            return ConfigSnapshot(snapshot_id, row[0], str(row[1]), row[2],
                                  tuple(values), row[3])
