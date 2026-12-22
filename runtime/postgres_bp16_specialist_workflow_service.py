"""Player/NPC-facing BP16 specialist workflow composition with durable owner records."""
from __future__ import annotations

from typing import Any, Mapping

from runtime.bp16_access import require_investigation_access, require_source_read
from runtime.bp16_investigation import (
    add_work_item, record_source_withdrawal, record_person_detail_promotion,
)
from runtime.bp16_specialist_bridge import (
    progress_bp17_participant,
    progress_bp18_suspect_role,
    progress_bp22_scene,
    progress_bp26_custody,
    SpecialistDispatchError,
    dispatch_specialist_request,
    progress_bp19_interview,
    progress_bp20_surveillance,
    progress_bp21_intelligence,
    progress_bp23_exhibit,
    progress_bp24_examination,
    record_bp25_arrest_execution,
    progress_bp25_warrant,
    progress_bp25_search,
    progress_bp27_legal_referral,
)
from runtime.postgres_investigation_port import PostgresInvestigationPort
from runtime.postgres_bp16_specialist_owner_port import PostgresBP16SpecialistOwnerPort


def _referenced_sources(values: Mapping[str, Any]) -> tuple[str, ...]:
    """Collect explicit source_ref/source_refs fields without treating arbitrary IDs as sources."""
    found: list[str] = []
    for key, value in values.items():
        if key == "source_ref":
            candidates = (value,)
        elif key == "source_refs":
            if not isinstance(value, (tuple, list)):
                raise SpecialistDispatchError("source_refs must be a sequence of references")
            candidates = tuple(value)
        else:
            continue
        for candidate in candidates:
            if not isinstance(candidate, str) or not candidate.strip():
                raise SpecialistDispatchError("source references must be non-empty strings")
            if candidate not in found:
                found.append(candidate)
    return tuple(found)


def _require_source_permissions(policy: Any, actor_ref: str,
                                sources: tuple[str, ...], purpose: str) -> None:
    for source_ref in sources:
        try:
            require_source_read(policy, actor_ref=actor_ref,
                                source_ref=source_ref, purpose=purpose)
        except PermissionError as exc:
            raise SpecialistDispatchError(
                f"BP42 denied access to specialist source {source_ref}"
            ) from exc


PROGRESS_OPERATIONS = {
    ("BP17", "PARTICIPANT"): (progress_bp17_participant, "participant_progress"),
    ("BP18", "SUSPECT_ROLE"): (progress_bp18_suspect_role, "suspect_role_progress"),
    ("BP22", "SCENE"): (progress_bp22_scene, "scene_progress"),
    ("BP26", "CUSTODY"): (progress_bp26_custody, "custody_progress"),
    ("BP19", "INTERVIEW"): (progress_bp19_interview, "interview_progress"),
    ("BP20", "SURVEILLANCE"): (progress_bp20_surveillance, "surveillance_progress"),
    ("BP21", "INTELLIGENCE"): (progress_bp21_intelligence, "intelligence_progress"),
    ("BP23", "EXHIBIT"): (progress_bp23_exhibit, "evidence_custody_progress"),
    ("BP24", "EXAMINATION"): (progress_bp24_examination, "forensic_examination_progress"),
    ("BP25", "ARREST"): (record_bp25_arrest_execution, "arrest_execution"),
    ("BP25", "WARRANT"): (progress_bp25_warrant, "warrant_progress"),
    ("BP25", "SEARCH"): (progress_bp25_search, "search_progress"),
    ("BP27", "LEGAL_REFERRAL"): (progress_bp27_legal_referral, "legal_referral_progress"),
}


class PostgresBP16SpecialistWorkflowService:
    """Atomically dispatch a specialist owner record with its BP16/BP15 link."""

    def __init__(self, connect, investigation_port: PostgresInvestigationPort,
                 owner_port: PostgresBP16SpecialistOwnerPort, access_policy: Any,
                 authority_resolver: Any):
        if not callable(connect):
            raise TypeError("trusted PostgreSQL connection factory required")
        if not callable(getattr(investigation_port, "get_versioned", None)) or not callable(
            getattr(investigation_port, "save_in_transaction", None)
        ):
            raise TypeError("versioned BP16 investigation port is required")
        if not callable(getattr(owner_port, "load_registry", None)) or not callable(
            getattr(owner_port, "save_dispatch_in_transaction", None)
        ):
            raise TypeError("transactional specialist owner port is required")
        if not callable(getattr(authority_resolver, "require_authority", None)):
            raise TypeError("durable BP30 authority resolver is required")
        self._connect = connect
        self._investigations = investigation_port
        self._owners = owner_port
        self._access = access_policy
        self._authority = authority_resolver

    def record_source_withdrawal(
        self, investigation_id: str, *, source_ref: str, source_version: str,
        disposition: str, policy_ref: str, source_owner_ref: str,
        actor_ref: str, authority_ref: str, tick: int, reason: str,
        event_id: str, idempotency_key: str,
    ) -> dict:
        """Apply an owner withdrawal only through BP42 and durable BP30 authority."""
        if not isinstance(actor_ref, str) or not actor_ref.startswith("npc-director:"):
            raise SpecialistDispatchError("source withdrawal must be processed by NPC Director")
        try:
            require_investigation_access(
                self._access, actor_ref=actor_ref, action="write",
                investigation_id=investigation_id, purpose="source_withdrawal",
            )
        except PermissionError as exc:
            raise SpecialistDispatchError("BP42 denied source-withdrawal processing") from exc
        try:
            self._authority.require_authority(
                authority_ref=authority_ref, actor_ref=actor_ref,
                action="source_withdrawal", scope_ref=f"source:{source_ref}",
                tick=tick, scope_kind="source",
            )
        except (PermissionError, ValueError) as exc:
            raise SpecialistDispatchError("BP30 denied source-withdrawal authority") from exc
        versioned = self._investigations.get_versioned(investigation_id)
        if versioned is None:
            raise SpecialistDispatchError("investigation not found")
        investigation, version = versioned
        prior_event = next(
            (event for event in investigation.events if event.event_id == event_id), None
        )
        if prior_event is not None:
            prior_notice = next(
                (item for item in investigation.items
                 if item.record_id == f"SOURCE-WITHDRAWAL:{event_id}"), None
            )
            prior_attributes = dict(prior_notice.attributes) if prior_notice else {}
            expected = {
                "source_ref": source_ref, "source_version": source_version,
                "disposition": disposition, "policy_ref": policy_ref,
                "source_owner_ref": source_owner_ref, "authority_ref": authority_ref,
            }
            if (
                prior_notice is not None
                and all(prior_attributes.get(key) == value for key, value in expected.items())
                and prior_event.actor_ref == actor_ref
                and prior_event.tick == tick
                and prior_event.reason == reason
                and prior_event.source_refs == (source_ref,)
            ):
                return {
                    "investigation_id": investigation_id, "source_ref": source_ref,
                    "disposition": disposition, "record_version": version,
                    "replayed": True,
                }
            raise SpecialistDispatchError("source-withdrawal event ID was reused with different content")
        try:
            changed = record_source_withdrawal(
                investigation, source_ref=source_ref, source_version=source_version,
                disposition=disposition, policy_ref=policy_ref,
                source_owner_ref=source_owner_ref, authority_ref=authority_ref,
                actor_ref=actor_ref, tick=tick, reason=reason, event_id=event_id,
            )
            saved = self._investigations.save(
                changed, expected_version=version, actor_ref=actor_ref,
                authority_ref=authority_ref, tick=tick, reason=reason,
                idempotency_key=idempotency_key,
            )
        except Exception as exc:
            if isinstance(exc, SpecialistDispatchError):
                raise
            raise SpecialistDispatchError(
                "BP16 source-withdrawal record failed; no partial update was committed"
            ) from exc
        return {
            "investigation_id": investigation_id,
            "source_ref": source_ref,
            "disposition": disposition,
            "record_version": saved["record_version"],
            "replayed": saved["replayed"],
        }

    def promote_relevant_person(
        self, investigation_id: str, *, person_id: int, source_ref: str,
        source_version: str, actor_ref: str, authority_ref: str,
        tick: int, reason: str, event_id: str, idempotency_key: str,
    ) -> dict:
        """Atomically promote a relevant canonical BP03 person and link the BP16 evidence."""
        if type(person_id) is not int or person_id <= 0:
            raise SpecialistDispatchError("canonical BP03 person_id must be a positive integer")
        if not isinstance(actor_ref, str) or not actor_ref.startswith("npc-director:"):
            raise SpecialistDispatchError("person-detail promotion must be processed by NPC Director")
        try:
            require_investigation_access(
                self._access, actor_ref=actor_ref, action="write",
                investigation_id=investigation_id, purpose="person_detail_promotion",
            )
        except PermissionError as exc:
            raise SpecialistDispatchError("BP42 denied person-detail promotion") from exc
        try:
            require_source_read(
                self._access, actor_ref=actor_ref, source_ref=source_ref,
                purpose="person_detail_promotion_source",
            )
        except PermissionError as exc:
            raise SpecialistDispatchError("BP42 denied person-detail promotion source") from exc
        try:
            self._authority.require_authority(
                authority_ref=authority_ref, actor_ref=actor_ref,
                action="person_detail_promotion", scope_ref=f"person:{person_id}",
                tick=tick, scope_kind="person",
            )
        except (PermissionError, ValueError) as exc:
            raise SpecialistDispatchError("BP30 denied person-detail promotion") from exc
        versioned = self._investigations.get_versioned(investigation_id)
        if versioned is None:
            raise SpecialistDispatchError("investigation not found")
        investigation, version = versioned
        prior_event = next(
            (event for event in investigation.events if event.event_id == event_id), None
        )
        if prior_event is not None:
            prior_item = next(
                (item for item in investigation.items
                 if item.record_id == f"PERSON-PROMOTION:{event_id}"), None
            )
            attributes = dict(prior_item.attributes) if prior_item else {}
            if (
                prior_item is not None
                and attributes.get("person_id") == person_id
                and attributes.get("source_ref") == source_ref
                and attributes.get("source_version") == source_version
                and attributes.get("authority_ref") == authority_ref
                and attributes.get("detail_level") == "FULL"
                and prior_event.actor_ref == actor_ref
                and prior_event.tick == tick
                and prior_event.reason == reason
                and prior_event.source_refs == (source_ref,)
            ):
                return {
                    "investigation_id": investigation_id, "person_id": person_id,
                    "detail_level": "FULL", "promotion_id": attributes["promotion_id"],
                    "record_version": version, "replayed": True,
                }
            raise SpecialistDispatchError("person-promotion event ID was reused with different content")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute("SELECT sw_auth.is_player_person_bound(%s)", (person_id,))
                    player_row = cur.fetchone()
                    if player_row is None:
                        raise SpecialistDispatchError("BP42 player-binding reader returned no result")
                    if player_row[0] is True:
                        raise SpecialistDispatchError(
                            "player-bound canonical person cannot be promoted as an NPC"
                        )
                    cur.execute(
                        "SELECT sw_people.promote_person_detail(%s,%s,%s,%s,%s,%s,%s)",
                        (person_id, source_ref, source_version, actor_ref, authority_ref, reason, tick),
                    )
                    promotion_row = cur.fetchone()
                    if promotion_row is None or type(promotion_row[0]) is not int:
                        raise SpecialistDispatchError("BP03 person-detail promotion returned no ID")
                    promotion_id = promotion_row[0]
                changed = record_person_detail_promotion(
                    investigation, person_id=person_id, source_ref=source_ref,
                    source_version=source_version, promotion_id=promotion_id,
                    authority_ref=authority_ref, actor_ref=actor_ref,
                    tick=tick, reason=reason, event_id=event_id,
                )
                saved = self._investigations.save_in_transaction(
                    conn, changed, expected_version=version, actor_ref=actor_ref,
                    authority_ref=authority_ref, tick=tick, reason=reason,
                    idempotency_key=idempotency_key,
                )
        except SpecialistDispatchError:
            raise
        except Exception as exc:
            raise SpecialistDispatchError(
                "BP03 promotion and BP16 source link failed; shared transaction rolled back"
            ) from exc
        return {
            "investigation_id": investigation_id, "person_id": person_id,
            "detail_level": "FULL", "promotion_id": promotion_id,
            "record_version": saved["record_version"], "replayed": saved["replayed"],
        }

    def dispatch(
        self, investigation_id: str, request_id: str, payload: Mapping[str, Any], *,
        actor_ref: str, tick: int, event_id: str, reason: str,
        investigation_idempotency_key: str,
        owner_event_id: str, owner_idempotency_key: str,
    ) -> dict:
        if not isinstance(payload, Mapping):
            raise SpecialistDispatchError("specialist payload must be a mapping")
        try:
            require_investigation_access(self._access, actor_ref=actor_ref,
                action="dispatch_specialist", investigation_id=investigation_id,
                purpose="specialist_request")
        except PermissionError as exc:
            raise SpecialistDispatchError("BP42 denied specialist dispatch before record retrieval") from exc
        _require_source_permissions(
            self._access, actor_ref, _referenced_sources(payload),
            "specialist_dispatch_source",
        )
        versioned = self._investigations.get_versioned(investigation_id)
        if versioned is None:
            raise SpecialistDispatchError("investigation not found")
        investigation, investigation_version = versioned
        request_item = next((item for item in investigation.items
                             if item.record_id == request_id and item.kind == "SPECIALIST_REQUEST"), None)
        request_authority_ref = dict(request_item.attributes).get("authority_ref") if request_item else None
        if not isinstance(request_authority_ref, str) or not request_authority_ref.strip():
            raise SpecialistDispatchError("specialist dispatch requires its stored BP30 authority basis")
        registry, owner_versions = self._owners.load_registry(
            investigation_id, access_policy=self._access, actor_ref=actor_ref,
            purpose="specialist_owner_record_read",
        )
        changed, updated_registry, dispatch = dispatch_specialist_request(
            investigation, registry, request_id=request_id, payload=payload,
            actor_ref=actor_ref, tick=tick, event_id=event_id,
            access_policy=self._access, authority_resolver=self._authority,
        )
        expected_owner_version = owner_versions.get(request_id, 0)
        if request_id in owner_versions:
            return {
                "investigation_id": investigation_id,
                "request_id": request_id,
                "owner_division": dispatch.owner_division,
                "owner_record_ref": dispatch.record_ref,
                "investigation_record_version": investigation_version,
                "owner_record_version": expected_owner_version,
                "replayed": True,
            }
        # One database transaction: BP16 snapshot, BP15 chronology projections,
        # and the typed BP17-BP27 source-owner record either all commit or all roll back.
        try:
            with self._connect() as conn:
                investigation_result = self._investigations.save_in_transaction(
                    conn, changed, expected_version=investigation_version,
                    actor_ref=actor_ref, authority_ref=request_authority_ref,
                    tick=tick, reason=reason, idempotency_key=investigation_idempotency_key,
                )
                owner_result = self._owners.save_dispatch_in_transaction(
                    conn, investigation_id, dispatch,
                    expected_version=expected_owner_version,
                    actor_ref=actor_ref, tick=tick, reason=reason,
                    event_id=owner_event_id,
                    idempotency_key=owner_idempotency_key,
                )
            return {
                "investigation_id": investigation_id,
                "request_id": request_id,
                "owner_division": dispatch.owner_division,
                "owner_record_ref": dispatch.record_ref,
                "investigation_record_version": investigation_result["record_version"],
                "owner_record_version": owner_result["record_version"],
                "replayed": investigation_result["replayed"] and owner_result["replayed"],
            }
        except Exception as exc:
            if isinstance(exc, SpecialistDispatchError):
                raise
            raise SpecialistDispatchError(
                "BP16/BP15 specialist dispatch transaction failed; no partial dispatch was committed"
            ) from exc

    def make_decision_source_version_reader(self, investigation_id: str, *,
                                             actor_ref: str = "player"):
        """Build a BP42-gated reader for immutable BP17-BP27 owner-record versions.

        BP16 stores only the typed owner reference and owner snapshot version.
        Unknown, ambiguous, inaccessible or unversioned sources return no version
        so record_decision fails closed.
        """
        try:
            require_investigation_access(
                self._access, actor_ref=actor_ref, action="read",
                investigation_id=investigation_id, purpose="view_investigation",
            )
        except PermissionError as exc:
            raise SpecialistDispatchError(
                "BP42 denied decision source-version access"
            ) from exc

        def read(source_ref: str) -> str | None:
            if not isinstance(source_ref, str) or ":" not in source_ref:
                return None
            owner, suffix = source_ref.split(":", 1)
            if owner not in {f"BP{number}" for number in range(17, 28)} or not suffix:
                return None
            try:
                require_source_read(
                    self._access, actor_ref=actor_ref, source_ref=source_ref,
                    purpose="specialist_owner_record_read",
                )
                registry, versions = self._owners.load_registry(
                    investigation_id, access_policy=self._access,
                    actor_ref=actor_ref, purpose="specialist_owner_record_read",
                )
            except Exception as exc:
                raise SpecialistDispatchError(
                    "BP42 denied or specialist owner source version could not be read"
                ) from exc
            matches = [
                item for item in registry.dispatches
                if item.owner_division == owner
                and (suffix == item.record_ref or suffix.endswith(f"-{item.record_ref}"))
            ]
            if len(matches) != 1:
                return None
            dispatch = matches[0]
            version = versions.get(dispatch.request_id)
            if type(version) is not int or version < 1:
                return None
            return f"{owner}:{dispatch.record_ref}:owner-v{version}"

        return read

    def read_interview_versioned(self, investigation_id: str, request_id: str, *,
                                 actor_ref: str = "player"):
        """Return the BP19-owned interview and its exact persisted owner snapshot version."""
        try:
            require_investigation_access(self._access, actor_ref=actor_ref,
                action="read", investigation_id=investigation_id,
                purpose="view_investigation")
        except PermissionError as exc:
            raise SpecialistDispatchError("BP42 denied interview access before record retrieval") from exc
        try:
            registry, versions = self._owners.load_registry(
                investigation_id, access_policy=self._access, actor_ref=actor_ref,
                purpose="specialist_owner_record_read",
            )
        except Exception as exc:
            raise SpecialistDispatchError("BP42 denied or BP19 interview record could not be read") from exc
        dispatch = next((item for item in registry.dispatches
            if item.request_id == request_id and item.owner_division == "BP19"), None)
        version = versions.get(request_id)
        if (dispatch is None or dispatch.source_record.__class__.__name__ != "Interview"
                or type(version) is not int or version < 1):
            raise SpecialistDispatchError("BP19 interview record or persisted version not found")
        return dispatch.source_record, version

    def read_interview(self, investigation_id: str, request_id: str, *,
                       actor_ref: str = "player"):
        """Backward-compatible BP19-owned interview read with BP42 checks."""
        return self.read_interview_versioned(
            investigation_id, request_id, actor_ref=actor_ref
        )[0]

    def progress(
        self, investigation_id: str, request_id: str, owner_workflow: str, *,
        operation: str | None = None, actor_ref: str, authority_ref: str,
        tick: int, reason: str, event_id: str, idempotency_key: str,
        **operation_args,
    ) -> dict:
        try:
            require_investigation_access(self._access, actor_ref=actor_ref,
                action="dispatch_specialist", investigation_id=investigation_id,
                purpose="specialist_request")
        except PermissionError as exc:
            raise SpecialistDispatchError("BP42 denied specialist progression before record retrieval") from exc
        _require_source_permissions(
            self._access, actor_ref, _referenced_sources(operation_args),
            "specialist_progress_source",
        )
        versioned = self._investigations.get_versioned(investigation_id)
        if versioned is None:
            raise SpecialistDispatchError('investigation not found')
        investigation, investigation_version = versioned
        registry, owner_versions = self._owners.load_registry(
            investigation_id, access_policy=self._access, actor_ref=actor_ref,
            purpose="specialist_owner_record_read",
        )
        dispatch = next((item for item in registry.dispatches
                         if item.request_id == request_id), None)
        if dispatch is None:
            raise SpecialistDispatchError('durable specialist owner record not found')
        mapped = PROGRESS_OPERATIONS.get((dispatch.owner_division, owner_workflow))
        if mapped is None:
            raise SpecialistDispatchError(
                f'no connected owner lifecycle adapter for {dispatch.owner_division}:{owner_workflow}'
            )
        progress_function, authority_action = mapped
        if set(operation_args).intersection({
            'request_id', 'actor_ref', 'tick', 'access_policy', 'investigation', 'registry',
            'event_id', 'reason', 'operation'
        }):
            raise SpecialistDispatchError('owner operation arguments cannot override governed context')
        try:
            require_investigation_access(self._access, actor_ref=actor_ref,
                action='dispatch_specialist', investigation_id=investigation_id,
                purpose='specialist_request')
            self._authority.require_authority(
                authority_ref=authority_ref, actor_ref=actor_ref,
                action=authority_action, scope_ref=f'investigation:{investigation_id}',
                tick=tick, scope_kind='investigation',
            )
            prior_activity = next((item for item in investigation.items
                if item.record_id == event_id and item.kind == 'SPECIALIST_PROGRESS'), None)
            if prior_activity is not None:
                attrs = dict(prior_activity.attributes)
                if attrs.get('idempotency_key') != idempotency_key:
                    raise SpecialistDispatchError('specialist progress idempotency conflict')
                return {
                    'investigation_id': investigation_id, 'request_id': request_id,
                    'owner_division': dispatch.owner_division,
                    'owner_record_ref': dispatch.record_ref,
                    'investigation_record_version': investigation_version,
                    'owner_record_version': owner_versions[request_id],
                    'replayed': True,
                }
            call_args = dict(operation_args)
            call_args.update({
                'request_id': request_id, 'actor_ref': actor_ref,
                'tick': tick, 'access_policy': self._access, 'event_id': event_id,
            })
            if owner_workflow != 'INTERVIEW':
                call_args['reason'] = reason
            if owner_workflow != 'ARREST':
                if operation is None:
                    raise SpecialistDispatchError('specialist owner operation is required')
                call_args['operation'] = operation
            updated_registry, source_record = progress_function(
                investigation, registry, **call_args,
            )
            updated_dispatch = next(item for item in updated_registry.dispatches
                                    if item.request_id == request_id)
            changed_investigation = add_work_item(
                investigation, record_id=event_id, kind='SPECIALIST_PROGRESS',
                actor_ref=actor_ref, tick=tick, reason=reason,
                attributes={
                    'request_id': request_id, 'owner_division': dispatch.owner_division,
                    'owner_record_ref': dispatch.record_ref, 'owner_workflow': owner_workflow,
                    'operation': operation or 'ARREST',
                    'owner_record_version': owner_versions[request_id] + 1,
                    'idempotency_key': idempotency_key,
                }, status='RECORDED', source_refs=(dispatch.record_ref,),
                event_id=f'{event_id}:BP16',
            )
            with self._connect() as conn:
                investigation_result = self._investigations.save_in_transaction(
                    conn, changed_investigation, expected_version=investigation_version,
                    actor_ref=actor_ref, authority_ref=authority_ref,
                    tick=tick, reason=reason,
                    idempotency_key=f'bp16-specialist-progress:{investigation_id}:{request_id}:{event_id}',
                )
                owner_result = self._owners.save_dispatch_in_transaction(
                    conn, investigation_id, updated_dispatch,
                    expected_version=owner_versions[request_id],
                    actor_ref=actor_ref, tick=tick, reason=reason,
                    event_id=event_id, idempotency_key=idempotency_key,
                )
            return {
                'investigation_id': investigation_id, 'request_id': request_id,
                'owner_division': dispatch.owner_division,
                'owner_record_ref': dispatch.record_ref,
                'investigation_record_version': investigation_result['record_version'],
                'owner_record_version': owner_result['record_version'],
                'replayed': investigation_result['replayed'] and owner_result['replayed'],
            }
        except SpecialistDispatchError:
            raise
        except Exception as exc:
            raise SpecialistDispatchError(
                'BP30/BP42 denied or specialist owner rejected the requested progression'
            ) from exc

