"""Compact BP12 NPC supervision extensions.

These adapters reuse BP12's canonical assessment/decision ledgers and durable
command-handover writer. They do not create duplicate incident or deployment
records. The shared Simulation Director invokes the supervisor once per cycle.
"""
from __future__ import annotations

import json
import re
from typing import Any, Callable

from runtime.bp12_incident_operational_events import (
    build_incident_command_handover_record,
)


_TERMINAL = {"RESOLVED", "CLOSED", "CANCELLED", "DUPLICATE_LINKED"}


class PostgresIncidentAssessmentWriter:
    """Apply an NPC escalation through BP12's existing assessment function."""

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted connection factory")
        self._connect = connect

    def record(self, *, incident_id: int, category_code: str, priority: int,
               severity_code: str, confidence: str, rationale: str,
               actor_ref: str, authority_ref: str, idempotency_key: str) -> int:
        if type(incident_id) is not int or incident_id < 1:
            raise ValueError("A positive incident ID is required.")
        if type(priority) is not int or not 1 <= priority <= 5:
            raise ValueError("Priority must be between 1 and 5.")
        for name, value in (("category_code", category_code), ("rationale", rationale),
                            ("actor_ref", actor_ref), ("authority_ref", authority_ref),
                            ("idempotency_key", idempotency_key)):
            if not isinstance(value, str) or not value.strip():
                raise ValueError(f"{name} is required.")
        if severity_code not in {"critical", "high", "moderate", "low", "unassessed"}:
            raise ValueError("Unsupported incident severity.")
        if confidence not in {"high", "medium", "low", "unverified", "unknown"}:
            raise ValueError("Unsupported assessment confidence.")
        conn = None
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT sw_incident.record_incident_assessment(%s,%s,%s,%s,%s,%s,%s,%s,%s,NULL)",
                        (incident_id, category_code, priority, severity_code, confidence,
                         rationale, actor_ref, authority_ref, idempotency_key),
                    )
                    row = cur.fetchone()
                conn.commit()
            if not row or type(row[0]) is not int or row[0] < 1:
                raise RuntimeError("BP12 returned no assessment event.")
            return row[0]
        except Exception as exc:
            try:
                if conn is not None:
                    conn.rollback()
            except Exception:
                pass
            raise RuntimeError("NPC incident escalation could not be recorded.") from exc


class PostgresIncidentDecisionWriter:
    """Append an NPC command decision to BP12's existing immutable decision ledger."""

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted connection factory")
        self._connect = connect

    def record(self, *, incident_id: int, decision_type: str, actor_ref: str,
               authority_ref: str, tick: int, information_available: str,
               options_considered: str, decision_text: str, rationale: str,
               idempotency_key: str) -> int:
        if type(incident_id) is not int or incident_id < 1 or type(tick) is not int or tick < 0:
            raise ValueError("Incident identity and non-negative tick are required.")
        fields = (decision_type, actor_ref, authority_ref, information_available,
                  options_considered, decision_text, rationale, idempotency_key)
        if any(not isinstance(value, str) or not value.strip() for value in fields):
            raise ValueError("Decision type and provenance fields are required.")
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9:._/-]{0,127}", idempotency_key):
            raise ValueError("A valid decision idempotency key is required.")
        source_ref = f"incident:{incident_id}:npc-decision:{idempotency_key}"
        attributes = json.dumps({
            "decision_type": decision_type, "actor_ref": actor_ref,
            "authority_ref": authority_ref, "decision_text": decision_text,
            "rationale": rationale,
        }, separators=(",", ":"), sort_keys=True)
        conn = None
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT pg_advisory_xact_lock(hashtextextended(%s,0))",
                        (idempotency_key,),
                    )
                    cur.execute(
                        """
                        SELECT se.event_id, se.subject_id, et.event_code, se.attributes
                        FROM sw_core.simulation_event se
                        JOIN sw_core.event_type et USING(event_type_id)
                        WHERE se.idempotency_key=%s
                        """,
                        (idempotency_key,),
                    )
                    prior = cur.fetchone()
                    if prior is not None:
                        if (prior[1] != incident_id or prior[2] != "INCIDENT_DECISION_RECORDED"
                                or prior[3] != json.loads(attributes)):
                            raise ValueError("NPC decision idempotency key conflicts with prior history.")
                        cur.execute(
                            "SELECT 1 FROM sw_incident.incident_decision "
                            "WHERE source_event_id=%s AND incident_id=%s AND decision_type=%s",
                            (prior[0], incident_id, decision_type),
                        )
                        if cur.fetchone() is None:
                            raise ValueError("NPC decision event has no matching immutable decision record.")
                        conn.commit()
                        return prior[0]
                    cur.execute(
                        """
                        INSERT INTO sw_core.simulation_event(
                          event_type_id,occurred_at,world_tick,subject_kind,subject_id,
                          source_ref,attributes,idempotency_key
                        )
                        SELECT et.event_type_id,now(),rs.world_tick,'incident',%s,%s,%s::jsonb,%s
                        FROM sw_core.event_type et CROSS JOIN sw_runtime.state rs
                        WHERE et.event_code='INCIDENT_DECISION_RECORDED'
                          AND rs.singleton=1 AND rs.state=2 AND rs.player_present
                          AND rs.world_tick >= %s
                        RETURNING event_id
                        """,
                        (incident_id, source_ref, attributes, idempotency_key, tick),
                    )
                    event = cur.fetchone()
                    if not event or type(event[0]) is not int or event[0] < 1:
                        raise RuntimeError("No eligible BP12 decision event was created.")
                    cur.execute(
                        """
                        INSERT INTO sw_incident.incident_decision(
                          incident_id,decision_type,decision_maker_personnel_id,authority_ref,
                          decision_tick,information_available,options_considered,decision_text,
                          rationale,risk_accepted,review_trigger,source_event_id,source_ref
                        ) VALUES (%s,%s,NULL,%s,%s,%s,%s,%s,%s,NULL,NULL,%s,%s)
                        """,
                        (incident_id, decision_type, authority_ref, tick,
                         information_available, options_considered, decision_text,
                         rationale, event[0], source_ref),
                    )
                conn.commit()
            return event[0]
        except Exception as exc:
            try:
                if conn is not None:
                    conn.rollback()
            except Exception:
                pass
            raise RuntimeError("NPC incident command decision could not be recorded.") from exc


class PostgresBP12IncidentSupervisionProvider:
    """Read bounded canonical BP12 incident snapshots for the shared NPC Director.

    This is a read-only adapter over the existing BP12 incident and event
    ledgers. It deliberately does not create a shadow queue or infer dispatch
    milestones from current status.
    """

    def __init__(self, connect: Callable[[], Any], *, limit: int = 100):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        if type(limit) is not int or not 1 <= limit <= 500:
            raise ValueError("incident supervision read limit must be 1..500")
        self._connect = connect
        self._limit = limit

    def __call__(self, world_tick: int) -> dict:
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("A non-negative current world tick is required.")
        sql = """
            SELECT i.incident_id, i.incident_ref, i.status, i.category_code,
                   i.priority, i.severity_code, i.received_tick,
                   i.created_tick, i.updated_tick,
                   loc.location_ref,
                   milestones.first_dispatch_tick,
                   milestones.first_arrival_tick,
                   i.commander_personnel_id::text
            FROM sw_incident.incident i
            LEFT JOIN LATERAL (
                SELECT l.location_ref
                FROM sw_incident.incident_location l
                WHERE l.incident_id=i.incident_id
                ORDER BY CASE l.location_role WHEN 'primary' THEN 0 ELSE 1 END,
                         l.effective_tick DESC, l.incident_location_id DESC
                LIMIT 1
            ) loc ON TRUE
            LEFT JOIN LATERAL (
                SELECT
                    MIN(se.world_tick) FILTER (
                        WHERE et.event_code='DISPATCH_ACKNOWLEDGED'
                    ) AS first_dispatch_tick,
                    MIN(se.world_tick) FILTER (
                        WHERE et.event_code='UNIT_ARRIVED'
                    ) AS first_arrival_tick
                FROM sw_core.simulation_event se
                JOIN sw_core.event_type et USING(event_type_id)
                WHERE se.subject_kind='incident'
                  AND se.subject_id=i.incident_id
                  AND et.event_code IN ('DISPATCH_ACKNOWLEDGED','UNIT_ARRIVED')
            ) milestones ON TRUE
            WHERE i.status NOT IN ('CLOSED','CANCELLED','DUPLICATE_LINKED')
              AND i.received_tick <= %s
            ORDER BY i.priority ASC NULLS LAST, i.created_tick, i.incident_id
            LIMIT %s
        """
        keys = (
            "incident_id", "incident_ref", "status", "category_code",
            "priority", "severity_code", "received_tick", "created_tick",
            "updated_tick", "location_ref", "first_dispatch_tick",
            "first_arrival_tick", "commander_personnel_id",
        )
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(sql, (world_tick, self._limit))
                    rows = cur.fetchall()
            snapshots = []
            for row in rows:
                if not isinstance(row, (tuple, list)) or len(row) != len(keys):
                    raise ValueError("Canonical BP12 incident query returned a malformed row.")
                item = dict(zip(keys, row))
                if (type(item["incident_id"]) is not int or item["incident_id"] < 1
                        or item["status"] not in {
                            "RECEIVED", "AWAITING_TRIAGE", "ASSESSED", "ALLOCATED",
                            "DISPATCHED", "RESPONDING", "ATTENDED", "ACTIVE_MANAGEMENT",
                            "MONITORING", "RESOLVED", "REOPENED",
                        }
                        or type(item["received_tick"]) is not int
                        or item["received_tick"] < 0 or item["received_tick"] > world_tick):
                    raise ValueError("Canonical BP12 incident snapshot failed validation.")
                item["commander_ref"] = (
                    f"personnel:{item['commander_personnel_id']}"
                    if item["commander_personnel_id"] else None
                )
                item.pop("commander_personnel_id")
                snapshots.append(item)
        except Exception as exc:
            # BP12 is an optional domain on runtime branches where its schema
            # has not yet been provisioned. Isolate only PostgreSQL's
            # undefined_table condition; connection, permission, and data
            # errors must still stop the cycle rather than be hidden.
            current = exc
            missing_relation = False
            while current is not None:
                sqlstate = (
                    getattr(current, "sqlstate", None)
                    or getattr(current, "pgcode", None)
                    or getattr(getattr(current, "diag", None), "sqlstate", None)
                )
                if sqlstate == "42P01":
                    missing_relation = True
                    break
                current = current.__cause__ or current.__context__
            if missing_relation:
                return {
                    "availability": "unavailable",
                    "unavailable_reason": "BP12 incident relations are not provisioned on this runtime database.",
                    "performance_incidents": [],
                    "related_incident_groups": [],
                    "escalations": [],
                    "major_incident_groups": [],
                    "shift_handover_contexts": [],
                    "post_incident_reviews": [],
                    "interagency_requests": [],
                    "interagency_updates": [],
                }
            raise RuntimeError("Canonical BP12 incident supervision read failed.") from exc

        # Only strong, deterministic candidate pairs are emitted. BP12 still
        # records them as candidates and never merges incidents automatically.
        related_groups = []
        used_pairs = set()
        for index, left in enumerate(snapshots):
            for right in snapshots[index + 1:]:
                if (left["location_ref"] and
                        left["location_ref"] == right["location_ref"] and
                        left["category_code"] == right["category_code"] and
                        abs(left["received_tick"] - right["received_tick"]) <= 2):
                    pair = (left["incident_id"], right["incident_id"])
                    if pair not in used_pairs:
                        used_pairs.add(pair)
                        related_groups.append({"incidents": [left, right]})

        return {
            "performance_incidents": snapshots,
            "related_incident_groups": related_groups,
            "escalations": [],
            "major_incident_groups": [],
            "shift_handover_contexts": [],
            "post_incident_reviews": [],
            "interagency_requests": [],
            "interagency_updates": [],
        }


class PostgresNPCCommanderSelector:
    """Select an active NPC from effective BP08 unit-command authority records.

    Selection is read-only and tick-bound. It never promotes, appoints, assigns,
    or fabricates personnel; the existing BP06/BP07/BP08 records remain authoritative.
    """

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def __call__(self, *, exclude_ref: str | None = None, purpose: str) -> str:
        if not isinstance(purpose, str) or not purpose.strip():
            raise ValueError("A commander-selection purpose is required.")
        if exclude_ref is not None and (
            not isinstance(exclude_ref, str) or not exclude_ref.startswith("personnel:")
        ):
            raise ValueError("Excluded commander must use a canonical personnel reference.")
        sql = """
            WITH command_holders AS (
                SELECT unit_id, substantive_holder_personnel_id AS personnel_id,
                       0 AS holder_order
                FROM sw_police.unit_command_roles_at_tick(%s)
                WHERE substantive_holder_personnel_id IS NOT NULL
                UNION ALL
                SELECT unit_id, acting_command_holder_personnel_id AS personnel_id,
                       1 AS holder_order
                FROM sw_police.unit_command_roles_at_tick(%s)
                WHERE acting_command_holder_personnel_id IS NOT NULL
            )
            SELECT p.personnel_id::text
            FROM command_holders h
            JOIN sw_police.personnel p ON p.personnel_id=h.personnel_id
            JOIN sw_police.career_episode ce
              ON ce.personnel_id=p.personnel_id
             AND ce.player_id IS NULL
             AND ce.career_status='active'
            WHERE p.service_status='active'
              AND NOT EXISTS (
                  SELECT 1 FROM sw_player.identity_binding ib
                  WHERE ib.person_id=p.person_id
              )
              AND (%s IS NULL OR 'personnel:'||p.personnel_id::text<>%s)
            ORDER BY h.holder_order, h.unit_id, p.personnel_id
            LIMIT 1
        """
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT world_tick FROM sw_runtime.state "
                        "WHERE singleton=1 AND state=2 AND player_present"
                    )
                    tick_row = cur.fetchone()
                    if not tick_row or type(tick_row[0]) is not int or tick_row[0] < 0:
                        raise RuntimeError("The live player-present simulation tick is unavailable.")
                    cur.execute(sql, (tick_row[0], tick_row[0], exclude_ref, exclude_ref))
                    row = cur.fetchone()
            if not row or not isinstance(row[0], str) or not row[0].strip():
                raise RuntimeError("No eligible active NPC holds effective unit-command authority.")
            return f"personnel:{row[0]}"
        except Exception as exc:
            raise RuntimeError(
                f"NPC commander selection failed for purpose {purpose!r}."
            ) from exc


class BP12IncidentSupervisor:
    """NPC-led escalation, major-incident command and shift handover coordinator."""

    def __init__(self, *, assessment_writer: Any, decision_writer: Any,
                 handover_writer: Any, select_commander: Callable[..., str],
                 cycle_provider: Callable[[int], dict] | None = None):
        for name, obj, method in (
            ("assessment_writer", assessment_writer, "record"),
            ("decision_writer", decision_writer, "record"),
            ("handover_writer", handover_writer, "record"),
        ):
            if not callable(getattr(obj, method, None)):
                raise TypeError(f"{name} must provide {method}()")
        if not callable(select_commander):
            raise TypeError("select_commander must be the NPC Director's selection function")
        self.assessment_writer = assessment_writer
        self.decision_writer = decision_writer
        self.handover_writer = handover_writer
        self.select_commander = select_commander
        if cycle_provider is not None and not callable(cycle_provider):
            raise TypeError("cycle_provider must be callable")
        self.cycle_provider = cycle_provider

    def run_cycle(self, *, world_tick: int) -> dict:
        """Run one bounded NPC supervision batch supplied by canonical BP12 readers."""
        if self.cycle_provider is None:
            raise RuntimeError("BP12 incident supervision has no canonical cycle provider")
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("A non-negative current tick is required.")
        batch = self.cycle_provider(world_tick)
        if not isinstance(batch, dict):
            raise ValueError("BP12 supervision provider must return a mapping.")
        escalations = []
        for item in batch.get("escalations", []):
            if not isinstance(item, dict) or not isinstance(item.get("incident"), dict):
                raise ValueError("Escalation batch item is invalid.")
            result = self.escalate(
                item["incident"], tick=world_tick,
                repeat_contact_count=item.get("repeat_contact_count", 0),
                response_wait_ticks=item.get("response_wait_ticks", 0),
            )
            if result is not None:
                escalations.append(result)
        major_commands = []
        for group in batch.get("major_incident_groups", []):
            result = self.declare_major_incident(group, tick=world_tick)
            if result is not None:
                major_commands.append(result)
        handovers = self.handover_shift(
            batch.get("shift_handover_contexts", []), tick=world_tick
        )
        related_incidents = self.detect_related_incidents(
            batch.get("related_incident_groups", []), tick=world_tick
        )
        performance = self.monitor_performance(
            batch.get("performance_incidents", []), tick=world_tick
        )
        post_reviews = self.review_closed_incidents(
            batch.get("post_incident_reviews", []), tick=world_tick
        )
        interagency = self.coordinate_agencies(
            batch.get("interagency_requests", []), tick=world_tick
        )
        interagency_updates = self.record_agency_updates(
            batch.get("interagency_updates", []), tick=world_tick
        )
        return {
            "world_tick": world_tick,
            "availability": batch.get("availability", "available"),
            "unavailable_reason": batch.get("unavailable_reason"),
            "escalations": escalations,
            "major_commands": major_commands,
            "shift_handovers": handovers,
            "related_incidents": related_incidents,
            "performance": performance,
            "post_incident_reviews": post_reviews,
            "interagency_requests": interagency,
            "interagency_updates": interagency_updates,
        }

    def escalate(self, incident: dict, *, tick: int,
                 repeat_contact_count: int = 0, response_wait_ticks: int = 0) -> dict | None:
        """Escalate one open incident on criticality, repeat contacts or delay."""
        if not isinstance(incident, dict):
            raise TypeError("incident must be a canonical incident snapshot")
        incident_id = incident.get("incident_id")
        status = incident.get("status")
        if type(incident_id) is not int or incident_id < 1:
            raise ValueError("A positive canonical incident ID is required.")
        if status not in {
            "RECEIVED", "AWAITING_TRIAGE", "ASSESSED", "ALLOCATED", "DISPATCHED",
            "RESPONDING", "ATTENDED", "ACTIVE_MANAGEMENT", "MONITORING",
            "RESOLVED", "CLOSED", "CANCELLED", "DUPLICATE_LINKED", "REOPENED",
        }:
            raise ValueError("Unsupported canonical incident status.")
        if status in _TERMINAL:
            return None
        if type(tick) is not int or tick < 0:
            raise ValueError("A non-negative current tick is required.")
        if type(repeat_contact_count) is not int or repeat_contact_count < 0:
            raise ValueError("repeat_contact_count must be non-negative.")
        if type(response_wait_ticks) is not int or response_wait_ticks < 0:
            raise ValueError("response_wait_ticks must be non-negative.")
        severity = incident.get("severity_code") or "unassessed"
        priority = incident.get("priority")
        if type(priority) is not int or not 1 <= priority <= 5:
            priority = 5
        reasons = []
        if severity == "critical":
            reasons.append("critical severity")
        if repeat_contact_count >= 3:
            reasons.append("three or more repeat contacts")
        if response_wait_ticks >= 3:
            reasons.append("response delay of at least three ticks")
        if not reasons or (priority == 1 and severity == "critical"):
            return None
        next_priority = max(1, priority - 1)
        next_severity = (
            "critical" if severity == "high" and (repeat_contact_count >= 3 or response_wait_ticks >= 3)
            else "high" if severity in {"moderate", "unassessed", "low"} else severity
        )
        rationale = "NPC supervisor escalation: " + "; ".join(reasons) + "."
        key = f"bp12-escalation:{incident_id}:{tick}:{next_priority}:{next_severity}"
        event_id = self.assessment_writer.record(
            incident_id=incident_id,
            category_code=str(incident.get("category_code") or "unclassified"),
            priority=next_priority, severity_code=next_severity, confidence="high",
            rationale=rationale, actor_ref="npc-director:main",
            authority_ref="BP42:npc.act;BP12:incident-escalation-policy-v1",
            idempotency_key=key,
        )
        return {"incident_id": incident_id, "event_id": event_id,
                "priority": next_priority, "severity_code": next_severity,
                "rationale": rationale}

    def declare_major_incident(self, incidents: list[dict], *, tick: int) -> dict | None:
        """Declare command coordination for a critical incident or a 3+ incident cluster."""
        if not isinstance(incidents, list) or not incidents:
            raise ValueError("At least one incident snapshot is required.")
        if type(tick) is not int or tick < 0:
            raise ValueError("A non-negative current tick is required.")
        active = []
        cluster_refs = {row.get("cluster_ref") for row in incidents
                        if isinstance(row, dict) and row.get("cluster_ref")}
        if len(incidents) > 1 and (
            len(cluster_refs) != 1
            or any(not isinstance(row, dict) or not row.get("cluster_ref") for row in incidents)
        ):
            raise ValueError("Major incident group must share one canonical cluster reference.")
        for row in incidents:
            if not isinstance(row, dict) or type(row.get("incident_id")) is not int:
                raise ValueError("Major incident group contains an invalid incident.")
            if row.get("status") not in _TERMINAL:
                active.append(row)
        if not active:
            return None
        critical = any(row.get("severity_code") == "critical" for row in active)
        if not critical and len(active) < 3:
            return None
        active.sort(key=lambda row: (
            row.get("priority") if type(row.get("priority")) is int else 5,
            row["incident_id"],
        ))
        lead = active[0]
        commander = self.select_commander(exclude_ref=None, purpose="major_incident")
        if not isinstance(commander, str) or not commander.strip():
            raise RuntimeError("NPC Director did not select a major-incident commander.")
        refs = [row.get("incident_ref") or f"incident:{row['incident_id']}" for row in active]
        rationale = (
            "Major incident declared by NPC Director: "
            + ("critical severity" if critical else "three or more related active incidents")
        )
        event_id = self.decision_writer.record(
            incident_id=lead["incident_id"],
            decision_type="MAJOR_INCIDENT_COMMAND_DECLARED",
            actor_ref="npc-director:main",
            authority_ref="BP42:npc.act;BP12:major-incident-command-v1",
            tick=tick,
            information_available="Active incident group: " + ", ".join(refs),
            options_considered="Continue separate local command or establish coordinated major-incident command",
            decision_text=f"Major incident command assigned to {commander}; linked incidents: {', '.join(refs)}",
            rationale=rationale,
            idempotency_key=f"bp12-major-command:{lead['incident_id']}:{tick}",
        )
        return {"lead_incident_id": lead["incident_id"], "incident_ids": [
            row["incident_id"] for row in active], "commander_ref": commander,
            "event_id": event_id, "tick": tick, "status": "DECLARED"}

    def handover_shift(self, contexts: list[dict], *, tick: int) -> list[dict]:
        """NPC Director selects incoming commanders and persists accepted BP12 handovers."""
        if not isinstance(contexts, list):
            raise TypeError("handover contexts must be a list")
        if type(tick) is not int or tick < 0:
            raise ValueError("A non-negative current tick is required.")
        results = []
        for context in contexts:
            if not isinstance(context, dict):
                raise ValueError("Shift handover context is invalid.")
            incident_id = context.get("incident_id")
            outgoing = context.get("outgoing_commander_ref")
            if type(incident_id) is not int or incident_id < 1 or not isinstance(outgoing, str) or not outgoing.strip():
                raise ValueError("Shift handover requires incident and outgoing commander references.")
            incoming = self.select_commander(exclude_ref=outgoing, purpose="shift_handover")
            if not isinstance(incoming, str) or not incoming.strip() or incoming == outgoing:
                raise RuntimeError("NPC Director did not select a different incoming commander.")
            handover_ref = f"SHIFT-{incident_id}-{tick}"
            source_ref = f"npc-shift-handover:{incident_id}:{tick}"
            actor = "npc-director:main"
            transfer = {
                "record_ref": f"{handover_ref}:transfer", "source_ref": source_ref,
                "world_tick": tick, "actor_ref": actor,
                "responsibility_ref": f"incident:{incident_id}",
                "from_ref": outgoing, "to_ref": incoming,
            }
            acknowledgement = {
                "record_ref": f"{handover_ref}:ack", "source_ref": source_ref,
                "world_tick": tick, "actor_ref": incoming,
                "handover_ref": handover_ref, "recipient_ref": incoming,
                "acknowledgement": "ACCEPTED",
                "notes": "Incoming NPC commander accepts responsibility for the new shift",
            }
            document = build_incident_command_handover_record(
                context["reconciliation"], handover_ref=handover_ref,
                outgoing_commander_ref=outgoing, incoming_commander_ref=incoming,
                prepared_by_ref=actor, authority_ref="BP42:npc.act;BP12:shift-handover-v1",
                source_ref=source_ref, effective_world_tick=tick,
                commander_decisions=context.get("commander_decisions", []),
                outstanding_actions=context.get("outstanding_actions", []),
                responsibility_transfers=[transfer],
                acknowledgements=[acknowledgement],
            )
            if not document["handover_ready"]:
                raise ValueError("Shift handover is not ready; unresolved deployments or actions remain.")
            record_id = self.handover_writer.record(
                document, idempotency_key=f"bp12-shift-handover:{incident_id}:{tick}"
            )
            results.append({"incident_id": incident_id, "handover_ref": handover_ref,
                            "incoming_commander_ref": incoming, "record_id": record_id})
        return results


    def detect_related_incidents(self, groups: list[dict], *, tick: int) -> list[dict]:
        """Identify strong candidate links; never merge or relabel incidents automatically."""
        if not isinstance(groups, list) or type(tick) is not int or tick < 0:
            raise ValueError("Related-incident input and current tick are invalid.")
        results = []
        for group in groups:
            if not isinstance(group, dict) or not isinstance(group.get("incidents"), list):
                raise ValueError("Related-incident group must contain canonical incident snapshots.")
            rows = group["incidents"]
            if len(rows) < 2:
                continue
            if any(not isinstance(row, dict) or type(row.get("incident_id")) is not int
                   or row["incident_id"] < 1 or row.get("status") in _TERMINAL
                   for row in rows):
                raise ValueError("Related-incident candidates must be valid open incidents.")
            cluster_ref = group.get("cluster_ref")
            if cluster_ref is not None and (not isinstance(cluster_ref, str) or not cluster_ref.strip()):
                raise ValueError("Canonical cluster reference must be non-empty.")
            # Without a source-issued cluster ID, require an exact common location,
            # category and bounded received-tick window. Similar wording is not enough.
            if not cluster_ref:
                locations = {row.get("location_ref") for row in rows}
                categories = {row.get("category_code") for row in rows}
                received = [row.get("received_tick") for row in rows]
                if (len(locations) != 1 or None in locations or len(categories) != 1
                        or None in categories or any(type(v) is not int or v < 0 for v in received)
                        or max(received) - min(received) > 2):
                    continue
                match_basis = "exact location, category and two-tick receipt window"
            else:
                match_basis = f"canonical cluster {cluster_ref}"
            ids = sorted({row["incident_id"] for row in rows})
            if len(ids) < 2:
                continue
            lead = next(row for row in rows if row["incident_id"] == ids[0])
            refs = [str(row.get("incident_ref") or f"incident:{row['incident_id']}")
                    for row in sorted(rows, key=lambda item: item["incident_id"])]
            event_id = self.decision_writer.record(
                incident_id=lead["incident_id"],
                decision_type="RELATED_INCIDENT_CANDIDATES_IDENTIFIED",
                actor_ref="npc-director:main",
                authority_ref="BP42:npc.act;BP12:related-incident-policy-v1",
                tick=tick,
                information_available="Candidate incidents: " + ", ".join(refs),
                options_considered="Keep separate, investigate relationship, or link after NPC review",
                decision_text="Related-incident candidates flagged; no automatic merge or duplicate transition.",
                rationale=match_basis,
                idempotency_key=f"bp12-related:{'-'.join(map(str, ids))}:{tick}",
            )
            results.append({"incident_ids": ids, "event_id": event_id,
                            "match_basis": match_basis, "automatic_merge": False})
        return results

    def monitor_performance(self, incidents: list[dict], *, tick: int,
                            intake_limit: int = 3, response_limit: int = 5,
                            stale_limit: int = 5) -> list[dict]:
        """Produce tick-based service indicators only from explicitly supplied timestamps."""
        if not isinstance(incidents, list) or type(tick) is not int or tick < 0:
            raise ValueError("Performance input and current tick are invalid.")
        if any(type(value) is not int or value < 1 for value in
               (intake_limit, response_limit, stale_limit)):
            raise ValueError("Performance thresholds must be positive integer ticks.")
        alerts = []
        for incident in incidents:
            if not isinstance(incident, dict) or type(incident.get("incident_id")) is not int:
                raise ValueError("Performance input must contain canonical incident snapshots.")
            if incident.get("status") in _TERMINAL:
                continue
            received = incident.get("received_tick")
            if type(received) is not int or received < 0 or received > tick:
                raise ValueError("Performance snapshot has an invalid received tick.")
            age = tick - received
            reasons = []
            dispatch_tick = incident.get("first_dispatch_tick")
            arrival_tick = incident.get("first_arrival_tick")
            last_update = incident.get("updated_tick")
            if dispatch_tick is None and age >= intake_limit:
                reasons.append("NO_DISPATCH_RECORDED")
            if dispatch_tick is not None:
                if type(dispatch_tick) is not int or not received <= dispatch_tick <= tick:
                    raise ValueError("Performance snapshot has an invalid dispatch tick.")
                if arrival_tick is None and tick - dispatch_tick >= response_limit:
                    reasons.append("NO_ARRIVAL_RECORDED")
                if arrival_tick is not None and (
                    type(arrival_tick) is not int or not dispatch_tick <= arrival_tick <= tick
                ):
                    raise ValueError("Performance snapshot has an invalid arrival tick.")
            if last_update is not None:
                if type(last_update) is not int or not received <= last_update <= tick:
                    raise ValueError("Performance snapshot has an invalid update tick.")
                if tick - last_update >= stale_limit:
                    reasons.append("STALE_INCIDENT_UPDATE")
            if not reasons:
                continue
            incident_id = incident["incident_id"]
            event_id = self.decision_writer.record(
                incident_id=incident_id,
                decision_type="INCIDENT_PERFORMANCE_EXCEPTION_RECORDED",
                actor_ref="npc-director:main",
                authority_ref="BP42:npc.act;BP12:performance-monitor-v1",
                tick=tick,
                information_available=f"Incident age {age} ticks; status {incident.get('status')}",
                options_considered="Maintain current handling or request supervisor intervention",
                decision_text="Performance exception: " + ", ".join(reasons),
                rationale="Thresholds: intake "
                          f"{intake_limit}, response {response_limit}, stale update {stale_limit} ticks.",
                idempotency_key=f"bp12-performance:{incident_id}:{tick}:{'-'.join(reasons)}",
            )
            alerts.append({"incident_id": incident_id, "age_ticks": age,
                           "exceptions": reasons, "event_id": event_id})
        return alerts

    def review_closed_incidents(self, reviews: list[dict], *, tick: int) -> list[dict]:
        """Record a separate NPC post-incident review after an incident reaches terminal state."""
        if not isinstance(reviews, list) or type(tick) is not int or tick < 0:
            raise ValueError("Post-incident review input and tick are invalid.")
        results = []
        for item in reviews:
            if not isinstance(item, dict) or not isinstance(item.get("incident"), dict):
                raise ValueError("Post-incident review requires a canonical incident snapshot.")
            incident = item["incident"]
            incident_id = incident.get("incident_id")
            if type(incident_id) is not int or incident_id < 1:
                raise ValueError("Post-incident review has an invalid incident ID.")
            if incident.get("status") not in _TERMINAL:
                raise ValueError("Post-incident review is only available after terminal status.")
            outcome = item.get("outcome_summary")
            if not isinstance(outcome, str) or not outcome.strip():
                raise ValueError("A sourced outcome summary is required for post-incident review.")
            reviewer = self.select_commander(
                exclude_ref=incident.get("commander_ref"), purpose="post_incident_review"
            )
            if not isinstance(reviewer, str) or not reviewer.strip() or reviewer == incident.get("commander_ref"):
                raise RuntimeError("NPC Director did not select an independent reviewer.")
            source_refs = item.get("source_refs", [])
            if not isinstance(source_refs, list) or any(
                not isinstance(ref, str) or not ref.strip() for ref in source_refs
            ):
                raise ValueError("Review source references must be explicit.")
            decision_id = self.decision_writer.record(
                incident_id=incident_id,
                decision_type="POST_INCIDENT_REVIEW_RECORDED",
                actor_ref=reviewer,
                authority_ref="BP42:npc.act;BP12:post-incident-review-v1",
                tick=tick,
                information_available="Outcome: " + outcome
                    + ("; sources: " + ", ".join(source_refs) if source_refs else ""),
                options_considered="Record lessons, identify follow-up, or refer a governance concern",
                decision_text=str(item.get("findings") or "NPC reviewer completed the post-incident review."),
                rationale=str(item.get("lessons") or "Review recorded against the supplied outcome and source references."),
                idempotency_key=f"bp12-post-review:{incident_id}:{tick}",
            )
            results.append({"incident_id": incident_id, "reviewer_ref": reviewer,
                            "decision_event_id": decision_id, "status": "RECORDED"})
        return results

    def coordinate_agencies(self, requests: list[dict], *, tick: int) -> list[dict]:
        """Request partner assistance through the BP12 decision ledger, not a shadow dispatch system."""
        if not isinstance(requests, list) or type(tick) is not int or tick < 0:
            raise ValueError("Interagency request input and tick are invalid.")
        results = []
        for request in requests:
            if not isinstance(request, dict) or type(request.get("incident_id")) is not int:
                raise ValueError("Interagency request must identify a canonical incident.")
            agency = request.get("agency")
            if not isinstance(agency, dict):
                raise ValueError("Interagency request requires a canonical partner registry entry.")
            agency_ref, availability, service = (
                agency.get("agency_ref"), agency.get("availability"), agency.get("service_type")
            )
            reason = request.get("request_reason")
            if not all(isinstance(v, str) and v.strip()
                       for v in (agency_ref, service, reason)):
                raise ValueError("Agency, service type and request reason are required.")
            if availability != "AVAILABLE":
                raise ValueError("Unavailable or unverified partner agencies cannot be requested.")
            incident_id = request["incident_id"]
            event_id = self.decision_writer.record(
                incident_id=incident_id,
                decision_type="INTERAGENCY_ASSISTANCE_REQUESTED",
                actor_ref="npc-director:main",
                authority_ref="BP42:npc.act;BP12:interagency-coordination-v1",
                tick=tick,
                information_available=f"Partner {agency_ref}; service {service}; availability {availability}",
                options_considered="Request partner assistance or continue police-only response",
                decision_text=f"Assistance requested from {agency_ref}: {reason}",
                rationale=str(request.get("rationale") or "NPC command coordination decision."),
                idempotency_key=f"bp12-interagency-request:{incident_id}:{agency_ref}:{tick}",
            )
            results.append({"incident_id": incident_id, "agency_ref": agency_ref,
                            "event_id": event_id, "status": "REQUESTED"})
        return results

    def record_agency_updates(self, updates: list[dict], *, tick: int) -> list[dict]:
        """Record sourced partner acknowledgements/progress while partner systems own their work."""
        allowed = {"ACKNOWLEDGED", "DECLINED", "EN_ROUTE", "ON_SCENE", "COMPLETED"}
        if not isinstance(updates, list) or type(tick) is not int or tick < 0:
            raise ValueError("Interagency update input and tick are invalid.")
        results = []
        for update in updates:
            if not isinstance(update, dict) or type(update.get("incident_id")) is not int:
                raise ValueError("Interagency update must identify a canonical incident.")
            agency_ref, state, source_ref = (
                update.get("agency_ref"), update.get("status"), update.get("source_ref")
            )
            if not all(isinstance(v, str) and v.strip()
                       for v in (agency_ref, state, source_ref)) or state not in allowed:
                raise ValueError("Partner update requires agency, supported status and source provenance.")
            incident_id = update["incident_id"]
            event_id = self.decision_writer.record(
                incident_id=incident_id,
                decision_type="INTERAGENCY_ASSISTANCE_STATUS_UPDATED",
                actor_ref=agency_ref,
                authority_ref="BP12:interagency-source-linked-update-v1",
                tick=tick,
                information_available=f"Partner source {source_ref}",
                options_considered="Partner assistance remains active or is concluded",
                decision_text=f"{agency_ref} reports assistance status {state}.",
                rationale=str(update.get("notes") or "Partner-supplied status update."),
                idempotency_key=f"bp12-interagency-update:{incident_id}:{agency_ref}:{state}:{tick}",
            )
            results.append({"incident_id": incident_id, "agency_ref": agency_ref,
                            "event_id": event_id, "status": state})
        return results
