"""BP26 durable custody episode adapter over BP38 canonical records."""
from __future__ import annotations

from dataclasses import asdict
from hashlib import sha256
import json
from typing import Any

from runtime.bp26_custody_detention import CustodyRecord, CustodyEvent, WelfareCheck
from runtime.bp26_custody_controls import CustodyCellProfile, HandoverDecision


class BP26StoreError(ValueError):
    """Invalid or inaccessible durable BP26 custody record."""


class PostgresBP26CustodyStore:
    OWNER_DOMAIN = "custody"
    RECORD_TYPE = "custody.episode"
    HANDOVER_RECORD_TYPE = "custody.handover_offer"

    def __init__(self, record_store):
        required = ("create_record", "correct_record", "find_by_reference",
                    "list_records", "get_record")
        if any(not callable(getattr(record_store, name, None)) for name in required):
            raise BP26StoreError("BP38 record store does not support BP26 persistence")
        self._records = record_store

    @staticmethod
    def _reference(custody_id: str) -> str:
        if not isinstance(custody_id, str) or not custody_id.strip():
            raise BP26StoreError("custody identity is required")
        digest = sha256(custody_id.strip().encode("utf-8")).hexdigest()[:32]
        return f"bp26:custody:{digest}"

    @staticmethod
    def _decode(payload: dict[str, Any]) -> CustodyRecord:
        try:
            value = dict(payload)
            value["checks"] = tuple(WelfareCheck(**item) for item in value.get("checks", ()))
            value["contact_refs"] = tuple(value.get("contact_refs", ()))
            value["events"] = tuple(CustodyEvent(**item) for item in value.get("events", ()))
            value["control_records"] = tuple(dict(item) for item in value.get("control_records", ()))
            return CustodyRecord(**value)
        except (KeyError, TypeError, ValueError) as exc:
            raise BP26StoreError("stored BP26 custody record is invalid") from exc

    @staticmethod
    def _tick(record: CustodyRecord) -> int:
        return max((event.tick for event in record.events), default=0)

    def save(self, record: CustodyRecord, *, actor_ref: str) -> CustodyRecord:
        if not isinstance(record, CustodyRecord):
            raise BP26StoreError("a valid BP26 CustodyRecord is required")
        reference = self._reference(record.custody_id)
        payload = json.loads(json.dumps(asdict(record), ensure_ascii=False, sort_keys=True))
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            self._records.create_record(
                owner_domain=self.OWNER_DOMAIN, record_type=self.RECORD_TYPE,
                schema_version=1, payload=payload, references=(reference,),
                source_ref=reference, actor_ref=actor_ref,
                authorization_actor_ref=actor_ref, recorded_tick=self._tick(record),
                idempotency_key=f"bp26:create:{sha256(record.custody_id.encode()).hexdigest()[:24]}",
            )
            return record
        latest = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        if latest.payload() == payload:
            return record
        self._records.correct_record(
            latest.record_id, payload=payload, references=(reference,),
            source_ref=reference, actor_ref=actor_ref,
            authorization_actor_ref=actor_ref, recorded_tick=self._tick(record),
            reason=f"BP26 custody episode {record.custody_id} progression",
            idempotency_key=f"bp26:save:{sha256(record.custody_id.encode()).hexdigest()[:18]}:{latest.version + 1}",
        )
        return record

    def save_handover_offer(self, decision: HandoverDecision, *, person_ref: str,
                            facility_ref: str, cell_ref: str, actor_ref: str) -> dict[str, Any]:
        """Persist the final attributed NPC decision for one BP25 handover offer.

        The offer record is separate from a custody episode: REJECTED and
        REDIRECTED outcomes are durable without creating a HELD person.
        """
        if not isinstance(decision, HandoverDecision):
            raise BP26StoreError("a typed BP26 handover decision is required")
        if decision.status not in {"ACCEPTED", "REJECTED", "REDIRECTED"}:
            raise BP26StoreError("only a resolved handover offer can be persisted")
        for value, field in (
            (person_ref, "person_ref"), (facility_ref, "facility_ref"),
            (cell_ref, "cell_ref"), (actor_ref, "actor_ref"),
            (decision.receiving_officer_ref, "receiving_officer_ref"),
            (decision.reason, "reason"),
        ):
            if not isinstance(value, str) or not value.strip():
                raise BP26StoreError(f"{field} is required for a durable handover offer")
        if not decision.receiving_officer_ref.startswith("npc-director:"):
            raise BP26StoreError("handover decision must be attributed to an NPC Director officer")
        if decision.status == "REDIRECTED" and not decision.redirect_to_ref:
            raise BP26StoreError("redirected handover must identify its destination")

        digest = sha256(decision.offer_ref.encode("utf-8")).hexdigest()[:32]
        reference = f"bp26:handover:{digest}"
        payload = {
            "offer_ref": decision.offer_ref,
            "arrest_ref": decision.arrest_ref,
            "person_ref": person_ref.strip(),
            "facility_ref": facility_ref.strip(),
            "cell_ref": cell_ref.strip(),
            "status": decision.status,
            "offered_tick": decision.offered_tick,
            "arrived_tick": decision.arrived_tick,
            "resolved_tick": decision.resolved_tick,
            "receiving_officer_ref": decision.receiving_officer_ref,
            "reason": decision.reason,
            "decision_actor_ref": decision.receiving_officer_ref,
        }
        if decision.redirect_to_ref:
            payload["redirect_to_ref"] = decision.redirect_to_ref

        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if matches:
            if len(matches) != 1:
                raise BP26StoreError("duplicate canonical BP26 handover-offer records exist")
            latest = self._records.get_record(matches[0].record_id, actor_ref=actor_ref)
            if latest.payload() != payload:
                raise BP26StoreError("a resolved BP26 handover offer is immutable")
            return payload

        self._records.create_record(
            owner_domain=self.OWNER_DOMAIN,
            record_type=self.HANDOVER_RECORD_TYPE,
            schema_version=1,
            payload=payload,
            references=(reference,),
            source_ref=reference,
            actor_ref=actor_ref,
            authorization_actor_ref=actor_ref,
            recorded_tick=decision.resolved_tick,
            idempotency_key=f"bp26:handover:{digest[:24]}",
        )
        return payload

    def get(self, custody_id: str, *, actor_ref: str) -> CustodyRecord | None:
        reference = self._reference(custody_id)
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            return None
        stored = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        record = self._decode(stored.payload())
        if record.custody_id != custody_id:
            raise BP26StoreError("stored BP26 identity does not match its reference")
        return record

    def list(self, *, actor_ref: str) -> tuple[CustodyRecord, ...]:
        rows = self._records.list_records(self.OWNER_DOMAIN, self.RECORD_TYPE, actor_ref=actor_ref)
        records = tuple(self._decode(row.payload()) for row in rows)
        identities = [item.custody_id for item in records]
        if len(identities) != len(set(identities)):
            raise BP26StoreError("duplicate BP26 custody identities are present")
        return tuple(sorted(records, key=lambda item: (self._tick(item), item.custody_id)))



class PostgresBP26CellProfileResolver:
    """Resolve current BP26 cell capacity, availability and assigned staffing.

    Occupancy is calculated from the latest durable BP38 custody episode
    versions. It is deliberately not read from BP09 resource-facility-use,
    which tracks staff/unit use rather than detainee occupancy.
    """

    def __init__(self, connect, custody_store: PostgresBP26CustodyStore, *,
                 actor_ref: str):
        if not callable(connect):
            raise BP26StoreError("a trusted PostgreSQL connection factory is required")
        if not isinstance(custody_store, PostgresBP26CustodyStore):
            raise BP26StoreError("a durable BP26 custody store is required")
        if not isinstance(actor_ref, str) or not actor_ref.strip():
            raise BP26StoreError("a trusted BP38 read actor is required")
        self._connect = connect
        self._custody = custody_store
        self._actor_ref = actor_ref.strip()

    def __call__(self, facility_ref: str, cell_ref: str) -> CustodyCellProfile | None:
        if not isinstance(facility_ref, str) or not facility_ref.strip():
            raise BP26StoreError("facility reference is required")
        if not isinstance(cell_ref, str) or not cell_ref.strip():
            raise BP26StoreError("cell reference is required")
        with self._connect() as conn:
            row = conn.execute("""
                SELECT f.facility_id,c.cell_id,c.capacity,c.accessible,
                       c.separation_groups,
                       (f.operational_state <> 'operational'
                        OR c.operational_state <> 'operational'
                        OR u.lifecycle_state <> 'active'
                        OR staffing.staffing_count < f.minimum_staffing_count) AS unavailable,
                       staffing.staffing_count,
                       f.source_ref || ':' || c.source_ref AS source_ref,
                       runtime.world_tick
                FROM sw_police.bp26_custody_facility_profile f
                JOIN sw_police.bp26_custody_cell_profile c
                  ON c.facility_id=f.facility_id
                JOIN sw_police.unit_profile u ON u.unit_id=f.staffing_unit_id
                CROSS JOIN sw_runtime.state runtime
                CROSS JOIN LATERAL (
                    SELECT count(*)::integer AS staffing_count
                    FROM sw_police.unit_membership m
                    JOIN sw_police.personnel p USING(personnel_id)
                    WHERE m.unit_id=f.staffing_unit_id
                      AND m.effective_from_tick <= runtime.world_tick
                      AND (m.planned_end_tick IS NULL OR m.planned_end_tick >= runtime.world_tick)
                      AND m.actual_end_tick IS NULL
                      AND p.dossier_state='serving'
                      AND p.identity_link_state='verified'
                ) staffing
                WHERE runtime.singleton=1
                  AND f.facility_id=%s AND c.cell_id=%s
            """, (facility_ref.strip(), cell_ref.strip())).fetchone()
        if row is None:
            return None

        active_records = self._custody.list(actor_ref=self._actor_ref)
        occupied = sum(
            1 for record in active_records
            if record.status in {"HELD", "TRANSFER_PENDING"}
            and record.facility_ref == facility_ref.strip()
            and record.cell_ref == cell_ref.strip()
        )
        return CustodyCellProfile(
            facility_ref=row[0],
            cell_ref=row[1],
            capacity=int(row[2]),
            occupied=occupied,
            staffing_count=int(row[6]),
            accessible=bool(row[3]),
            separation_groups=tuple(row[4] or ()),
            unavailable=bool(row[5]),
            source_ref=row[7],
            verified_tick=int(row[8]),
        )


class PostgresBP26NPCDirectorHandoverResolver:
    """NPC Director policy for selecting an actually assigned custody officer."""

    def __init__(self, connect, cell_profile_resolver):
        if not callable(connect) or not callable(cell_profile_resolver):
            raise BP26StoreError("trusted BP26 database and cell-profile providers are required")
        self._connect = connect
        self._cell_profile = cell_profile_resolver

    def __call__(self, offer: HandoverDecision, facility_ref: str,
                 cell_ref: str, tick: int) -> HandoverDecision:
        if not isinstance(offer, HandoverDecision) or offer.status != "OFFERED":
            raise BP26StoreError("NPC Director requires a newly offered custody handover")
        if type(tick) is not int or tick < offer.offered_tick:
            raise BP26StoreError("NPC Director handover tick is invalid")

        profile = self._cell_profile(facility_ref, cell_ref)
        if profile is None:
            raise BP26StoreError("NPC Director cannot resolve the requested custody cell")

        with self._connect() as conn:
            officer = conn.execute("""
                SELECT p.personnel_id
                FROM sw_police.bp26_custody_facility_profile f
                JOIN sw_police.unit_membership m ON m.unit_id=f.staffing_unit_id
                JOIN sw_police.personnel p USING(personnel_id)
                JOIN sw_police.unit_profile u ON u.unit_id=f.staffing_unit_id
                JOIN sw_runtime.state runtime ON runtime.singleton=1
                WHERE f.facility_id=%s
                  AND u.lifecycle_state='active'
                  AND m.effective_from_tick <= runtime.world_tick
                  AND (m.planned_end_tick IS NULL OR m.planned_end_tick >= runtime.world_tick)
                  AND m.actual_end_tick IS NULL
                  AND p.dossier_state='serving'
                  AND p.identity_link_state='verified'
                ORDER BY p.service_number NULLS LAST,p.personnel_id
                LIMIT 1
            """, (facility_ref,)).fetchone()
        if officer is None:
            raise BP26StoreError("NPC Director found no serving Custody Management officer to receive the offer")

        unavailable = (
            profile.unavailable
            or profile.staffing_count < 1
            or profile.occupied >= profile.capacity
        )
        outcome = "REJECTED" if unavailable else "ACCEPTED"
        reason = (
            "NPC Director rejected the offer because the authoritative custody cell is unavailable."
            if unavailable else
            "NPC Director selected a serving Custody Management officer who accepted the available cell."
        )
        return offer.arrive(tick).resolve(
            outcome=outcome,
            tick=tick,
            officer_ref=f"npc-director:personnel:{officer[0]}",
            reason=reason,
        )


def validate_bp26_checkpoint_records(record_store, report: dict, *,
                                     actor_ref: str = "npc-director:bp26-recovery-validator") -> dict:
    """BP26 owner gate for a BP39 checkpoint after physical restore.

    BP39 proves the canonical-record manifest digest. BP26 separately decodes
    each custody episode and checks its domain identity, event chronology and
    structured control snapshots without mutating records.
    """
    gates = report.get("gates") if isinstance(report, dict) else None
    manifest = gates.get("domain_record_manifest") if isinstance(gates, dict) else None
    if not isinstance(manifest, dict) or manifest.get("status") != "pass":
        return {"status": "fail", "reason": "bp38_domain_record_manifest_not_validated"}
    try:
        rows = record_store.list_records(
            PostgresBP26CustodyStore.OWNER_DOMAIN,
            PostgresBP26CustodyStore.RECORD_TYPE,
            actor_ref=actor_ref,
        )
        from runtime.bp26_custody_controls import validate_control_record
        checked_controls = 0
        for row in rows:
            if row.schema_version != 1:
                raise BP26StoreError("custody episode has an unsupported schema version")
            payload = row.payload()
            record = PostgresBP26CustodyStore._decode(payload)
            expected_reference = PostgresBP26CustodyStore._reference(record.custody_id)
            if expected_reference not in row.references:
                raise BP26StoreError("custody episode is missing its canonical BP26 typed reference")
            if record.status not in {"HELD", "TRANSFER_PENDING", "RELEASED", "TRANSFERRED"}:
                raise BP26StoreError("custody episode has an unsupported lifecycle state")
            if not record.events or record.events[0].kind != "CUSTODY_RECEIVED":
                raise BP26StoreError("custody episode is missing its originating handover event")
            event_ids = [event.event_id for event in record.events]
            ticks = [event.tick for event in record.events]
            if len(event_ids) != len(set(event_ids)) or ticks != sorted(ticks):
                raise BP26StoreError("custody event identity or chronology is invalid")
            if any(not event.actor_ref or not event.kind for event in record.events):
                raise BP26StoreError("custody event attribution is incomplete")
            for item in record.control_records:
                normalized = validate_control_record(item.get("kind"), item.get("value"))
                if normalized["reference"] != item.get("reference"):
                    raise BP26StoreError("custody control reference does not match its payload")
                if normalized["kind"] == "CLOCK" and normalized["value"]["start_tick"] > max(ticks):
                    raise BP26StoreError("custody clock begins after the recorded episode history")
                checked_controls += 1
        offer_rows = record_store.list_records(
            PostgresBP26CustodyStore.OWNER_DOMAIN,
            PostgresBP26CustodyStore.HANDOVER_RECORD_TYPE,
            actor_ref=actor_ref,
        )
        checked_offers = 0
        for row in offer_rows:
            if row.schema_version != 1:
                raise BP26StoreError("handover offer has an unsupported schema version")
            payload = row.payload()
            required = (
                "offer_ref", "arrest_ref", "person_ref", "facility_ref", "cell_ref",
                "status", "offered_tick", "arrived_tick", "resolved_tick",
                "receiving_officer_ref", "reason", "decision_actor_ref",
            )
            if any(not payload.get(field) for field in required):
                raise BP26StoreError("handover offer attribution or source references are incomplete")
            if payload["status"] not in {"ACCEPTED", "REJECTED", "REDIRECTED"}:
                raise BP26StoreError("handover offer has an unsupported final decision")
            if not payload["receiving_officer_ref"].startswith("npc-director:") or (
                payload["decision_actor_ref"] != payload["receiving_officer_ref"]
            ):
                raise BP26StoreError("handover offer receiving officer attribution is invalid")
            if not (
                type(payload["offered_tick"]) is int
                and type(payload["arrived_tick"]) is int
                and type(payload["resolved_tick"]) is int
                and payload["offered_tick"] <= payload["arrived_tick"] <= payload["resolved_tick"]
            ):
                raise BP26StoreError("handover offer tick chronology is invalid")
            if payload["status"] == "REDIRECTED" and not payload.get("redirect_to_ref"):
                raise BP26StoreError("redirected handover offer has no destination")
            checked_offers += 1
        return {
            "status": "pass",
            "custody_episode_count": len(rows),
            "handover_offer_count": checked_offers,
            "control_snapshot_count": checked_controls,
            "owner": "BP-26",
        }
    except Exception as exc:
        return {
            "status": "fail",
            "reason": "bp26_custody_record_validation_failed",
            "detail": type(exc).__name__,
        }


class PostgresBP26PlacementRequirementsResolver:
    """Resolve placement restrictions from the person's BP03-known facts.

    Only exact, source-attributed BP03 knowledge references are interpreted:
      custody:accessibility_required=true|false
      custody:separation_prohibited:<GROUP>
    The latest known observation wins. Unknown restrictions are not invented;
    the returned source_refs make the basis explicit to the BP26 caller.
    """

    def __init__(self, connect, resolve_person_id):
        if not callable(connect) or not callable(resolve_person_id):
            raise BP26StoreError("trusted BP03 person and knowledge providers are required")
        self._connect = connect
        self._resolve_person_id = resolve_person_id

    def __call__(self, person_ref: str) -> dict:
        if not isinstance(person_ref, str) or not person_ref.strip():
            raise BP26StoreError("a canonical BP03 person reference is required")
        person_id = self._resolve_person_id(person_ref.strip())
        if type(person_id) is not int or person_id < 1:
            raise BP26StoreError("BP26 placement requirements could not resolve the canonical BP03 person")
        with self._connect() as conn:
            row = conn.execute(
                "SELECT world_tick FROM sw_runtime.state WHERE singleton=1"
            ).fetchone()
            if row is None or type(row[0]) not in (int,):
                raise BP26StoreError("BP37 canonical world tick is unavailable")
            tick = int(row[0])
            items = conn.execute("""
                SELECT knowledge_kind,information_ref,source_ref,acquired_tick,
                       recorded_tick,confidence
                FROM sw_people.person_knowledge_item
                WHERE person_id=%s AND acquired_tick<=%s AND recorded_tick<=%s
                  AND knowledge_kind IN ('observed','received')
                ORDER BY acquired_tick DESC,knowledge_id DESC
            """, (person_id,tick,tick)).fetchall()

        accessibility = None
        separation: set[str] = set()
        seen_separation: set[str] = set()
        source_refs: list[str] = []
        for kind, information_ref, source_ref, acquired_tick, recorded_tick, confidence in items:
            if (kind not in {"observed", "received"}
                    or not isinstance(information_ref,str) or not isinstance(source_ref,str)
                    or float(confidence) < 0.5):
                continue
            ref=information_ref.strip()
            if ref.startswith("custody:accessibility_required=") and accessibility is None:
                value=ref.split("=",1)[1].casefold()
                if value not in {"true","false"}:
                    continue
                accessibility=(value=="true")
                source_refs.append(source_ref)
            elif ref.startswith("custody:separation_prohibited:"):
                group=ref.split(":",2)[2].strip()
                if group and group not in seen_separation:
                    seen_separation.add(group)
                    separation.add(group)
                    source_refs.append(source_ref)
        return {
            "required_accessibility": bool(accessibility),
            "prohibited_separation_groups": tuple(sorted(separation)),
            "source_refs": tuple(dict.fromkeys(source_refs)),
            "person_ref": person_ref.strip(),
            "person_id": person_id,
            "verified_tick": tick,
            "basis": "BP03 observed/received knowledge; no unrecorded requirements inferred",
        }
