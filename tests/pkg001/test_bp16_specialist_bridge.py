import unittest

from runtime.bp30_governance import AuthorityRegister, grant_authority, revoke_authority, require_governance_authority
from runtime.bp16_investigation import (create_investigation, submit_specialist_request, record_specialist_response, record_decision, InvestigationError)
from runtime.bp16_specialist_bridge import (
    SpecialistDispatch, SpecialistDispatchError, SpecialistRegistry, dispatch_specialist_request as _dispatch_specialist_request, retrieve_specialist_record,
    progress_bp17_participant, progress_bp18_suspect_role, progress_bp22_scene, progress_bp26_custody,
    record_bp25_arrest_execution, progress_bp25_warrant, progress_bp25_search, progress_bp27_legal_referral, progress_bp28_court, progress_bp19_interview, progress_bp20_surveillance, assess_bp20_surveillance_coverage, progress_bp21_intelligence, progress_bp23_exhibit, progress_bp24_examination,
)
from runtime.bp42_game_access import GameAccessPolicy, GameGrant, GameActorKind, InMemoryGameAccessAudit


def dispatch_specialist_request(investigation, registry, **kwargs):
    """Test adapter: give each legacy fixture an explicit, real BP30 grant."""
    if "authority_register" not in kwargs:
        request_id = kwargs["request_id"]
        item = next(x for x in investigation.items if x.record_id == request_id)
        authority_ref = dict(item.attributes)["authority_ref"]
        actor_ref, tick = kwargs["actor_ref"], kwargs["tick"]
        register = grant_authority(AuthorityRegister(),
            authority_ref=authority_ref, holder_ref=actor_ref,
            action="specialist_dispatch",
            scope_ref=f"investigation:{investigation.investigation_id}",
            effective_from_tick=tick, expires_at_tick=None,
            actor_ref="npc-director:test-governor", tick=tick,
            event_id=f"TEST-GRANT-{request_id}",
            reason="Explicit BP30 grant for isolated bridge test")
        kwargs["authority_register"] = register
    return _dispatch_specialist_request(investigation, registry, **kwargs)



class BP16SpecialistBridgeTests(unittest.TestCase):
    def setUp(self):
        self.inv = create_investigation(investigation_id="INV-BRIDGE", case_id="CASE-BRIDGE",
            title="Bridge contract", actor_ref="player", tick=1)
        self.access_policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "dispatch_specialist",
                "investigation:INV-BRIDGE", "specialist_request", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "investigation:INV-BRIDGE", "specialist_source_retrieval", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "investigation:INV-BRIDGE", "view_investigation", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "source:*", "specialist_owner_record_read", True),
            GameGrant(GameActorKind.NPC_DIRECTOR, "dispatch_specialist",
                "investigation:INV-BRIDGE", "specialist_request", True),
        ), InMemoryGameAccessAudit(), policy_version="bp16-bridge-test")

    def _dispatch(self, owner, payload, authority="AUTH:BP16"):
        inv = submit_specialist_request(self.inv, request_id=f"REQ-{owner}",
            owner_division=owner, requested_action="Create owner record",
            scope="Explicit test scope", purpose="Verify owner workflow",
            authority_ref=authority, actor_ref="player", tick=2,
            reason="Player-directed specialist request")
        changed, registry, result = dispatch_specialist_request(
            inv, SpecialistRegistry(), request_id=f"REQ-{owner}", payload=payload,
            actor_ref="player", tick=3, event_id=f"EV-{owner}", access_policy=self.access_policy)
        self.assertEqual(result.owner_division, owner)
        expected_key = {
            "BP17":"participant_id","BP18":"role_id","BP19":"interview_id",
            "BP20":"operation_id","BP21":"item_id","BP22":"scene_id",
            "BP23":"exhibit_id","BP24":"examination_id","BP25":"warrant_id",
            "BP26":"custody_id","BP27":"referral_id",
        }[owner]
        if owner == "BP25" and payload["action"] != "warrant":
            expected_key = {"search":"search_id","arrest":"arrest_id"}[payload["action"]]
        self.assertEqual(result.record_ref, payload[expected_key])
        item = next(x for x in changed.items if x.record_id == f"REQ-{owner}")
        self.assertEqual(item.status, "SUBMITTED")
        self.assertEqual(dict(item.attributes)["dispatch_ref"], f"{owner}:{result.record_ref}")
        replay_inv, replay_registry, replay = dispatch_specialist_request(
            changed, registry, request_id=f"REQ-{owner}", payload=payload,
            actor_ref="player", tick=3, event_id=f"EV-{owner}", access_policy=self.access_policy)
        self.assertIs(replay, result)
        self.assertEqual(replay_inv, changed)
        self.assertEqual(replay_registry, registry)
        return changed, result


    def test_specialist_dispatch_without_a_bp30_register_is_denied(self):
        inv = submit_specialist_request(self.inv, request_id="REQ-NO-BP30",
            owner_division="BP19", requested_action="Interview",
            scope="One participant", purpose="Test missing authority",
            authority_ref="AUTH:ABSENT", actor_ref="player", tick=2,
            reason="Create request")
        payload = {"interview_id":"INT-NO-BP30","participants":["PERSON-1"],
                   "purpose":"Test missing authority"}
        with self.assertRaises(SpecialistDispatchError):
            _dispatch_specialist_request(inv, SpecialistRegistry(),
                request_id="REQ-NO-BP30", payload=payload,
                actor_ref="player", tick=3, event_id="EV-NO-BP30",
                access_policy=self.access_policy)
        # A prior dispatch must not make an idempotent replay bypass BP30.
        changed, registry, _ = dispatch_specialist_request(inv, SpecialistRegistry(),
            request_id="REQ-NO-BP30", payload=payload, actor_ref="player",
            tick=3, event_id="EV-NO-BP30-VALID", access_policy=self.access_policy)
        with self.assertRaises(SpecialistDispatchError):
            _dispatch_specialist_request(changed, registry,
                request_id="REQ-NO-BP30", payload=payload,
                actor_ref="player", tick=3, event_id="EV-NO-BP30-REPLAY",
                access_policy=self.access_policy)

    def test_specialist_dispatch_accepts_live_postgres_bp30_resolver_contract(self):
        class DurableResolver:
            def __init__(self):
                self.calls = []
            def require_authority(self, **kwargs):
                self.calls.append(kwargs)
        resolver = DurableResolver()
        inv = submit_specialist_request(self.inv, request_id="REQ-PERSISTENT-BP30",
            owner_division="BP19", requested_action="Interview",
            scope="One participant", purpose="Test durable authority",
            authority_ref="BP30:DECISION:INVESTIGATION",
            actor_ref="player", tick=2, reason="Create player request")
        changed, registry, dispatch = _dispatch_specialist_request(
            inv, SpecialistRegistry(), request_id="REQ-PERSISTENT-BP30",
            payload={"interview_id":"INT-PERSISTENT-BP30",
                     "participants":["PERSON-1"],"purpose":"Test durable authority"},
            actor_ref="player", tick=3, event_id="EV-PERSISTENT-BP30",
            access_policy=self.access_policy, authority_resolver=resolver)
        self.assertEqual(dispatch.record_ref, "INT-PERSISTENT-BP30")
        self.assertEqual(len(resolver.calls), 1)
        self.assertEqual(resolver.calls[0]["authority_ref"], "BP30:DECISION:INVESTIGATION")
        self.assertEqual(resolver.calls[0]["action"], "specialist_dispatch")
        self.assertEqual(resolver.calls[0]["scope_ref"], "investigation:INV-BRIDGE")
        self.assertEqual(resolver.calls[0]["tick"], 3)

    def test_bp30_authority_register_enforces_holder_action_scope_and_effective_dates(self):
        register = grant_authority(AuthorityRegister(), authority_ref="AUTH:INV",
            holder_ref="player", action="specialist_dispatch",
            scope_ref="investigation:INV-BRIDGE", effective_from_tick=3,
            expires_at_tick=9, actor_ref="npc-director:governor", tick=3,
            event_id="AUTH-GRANT-1", reason="Delegate specialist dispatch")
        self.assertEqual(require_governance_authority(register,
            authority_ref="AUTH:INV", holder_ref="player",
            action="specialist_dispatch", scope_ref="investigation:INV-BRIDGE",
            tick=3).status, "ACTIVE")
        for args in (
            dict(holder_ref="npc-director:unauthorised", action="specialist_dispatch", scope_ref="investigation:INV-BRIDGE", tick=4),
            dict(holder_ref="player", action="specialist_dispatch", scope_ref="investigation:OTHER", tick=4),
            dict(holder_ref="player", action="specialist_dispatch", scope_ref="investigation:INV-BRIDGE", tick=9),
        ):
            with self.subTest(args=args), self.assertRaises(PermissionError):
                require_governance_authority(register, authority_ref="AUTH:INV", **args)
        revoked = revoke_authority(register, authority_ref="AUTH:INV",
            actor_ref="npc-director:governor", tick=5, event_id="AUTH-REVOKE-1",
            reason="Delegation withdrawn")
        self.assertEqual(require_governance_authority(revoked,
            authority_ref="AUTH:INV", holder_ref="player",
            action="specialist_dispatch", scope_ref="investigation:INV-BRIDGE",
            tick=4).status, "REVOKED")
        with self.assertRaises(PermissionError):
            require_governance_authority(revoked, authority_ref="AUTH:INV",
                holder_ref="player", action="specialist_dispatch",
                scope_ref="investigation:INV-BRIDGE", tick=6)

    def test_bp16_specialist_dispatch_enforces_bp30_when_register_is_supplied(self):
        inv = submit_specialist_request(self.inv, request_id="REQ-BP19-AUTH",
            owner_division="BP19", requested_action="Interview", scope="One participant",
            purpose="Clarify account", authority_ref="AUTH:INV", actor_ref="player",
            tick=2, reason="Create request")
        register = grant_authority(AuthorityRegister(), authority_ref="AUTH:INV",
            holder_ref="player", action="specialist_dispatch",
            scope_ref="investigation:INV-BRIDGE", effective_from_tick=3,
            expires_at_tick=None, actor_ref="npc-director:governor", tick=3,
            event_id="AUTH-GRANT-2", reason="Delegate specialist dispatch")
        denied = revoke_authority(register, authority_ref="AUTH:INV",
            actor_ref="npc-director:governor", tick=3, event_id="AUTH-REVOKE-2",
            reason="Revoke before dispatch")
        with self.assertRaises(SpecialistDispatchError):
            dispatch_specialist_request(inv, SpecialistRegistry(),
                request_id="REQ-BP19-AUTH",
                payload={"interview_id":"INT-AUTH-1","participants":["PERSON-1"],"purpose":"Clarify"},
                actor_ref="player", tick=4, event_id="DISPATCH-AUTH",
                access_policy=self.access_policy, authority_register=denied)

    def test_decision_source_version_reader_resolves_typed_bp17_bp27_owner_versions(self):
        from runtime.postgres_bp16_specialist_workflow_service import (
            PostgresBP16SpecialistWorkflowService,
        )
        registry = SpecialistRegistry((
            SpecialistDispatch("REQ19", "BP19", "INT-1", "a" * 64,
                "player", 2, object()),
            SpecialistDispatch("REQ21", "BP21", "ITEM-1", "b" * 64,
                "player", 3, object()),
        ))
        versions = {"REQ19": 4, "REQ21": 2}

        class InvestigationPort:
            def get_versioned(self, investigation_id): return None
            def save_in_transaction(self, *args, **kwargs):
                raise AssertionError("decision version lookup must not write BP16")
        class OwnerPort:
            def load_registry(self, investigation_id, **kwargs):
                return registry, dict(versions)
            def save_dispatch_in_transaction(self, *args, **kwargs):
                raise AssertionError("decision version lookup must not write owner records")
        class Authority:
            def require_authority(self, **kwargs):
                raise AssertionError("player decision does not require NPC authority")

        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read",
                "investigation:INV-BRIDGE", "view_investigation", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "source:BP19:INT-1", "specialist_owner_record_read", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "source:BP21:ITEM-1", "specialist_owner_record_read", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "source:BP18:UNKNOWN", "specialist_owner_record_read", True),
        ), InMemoryGameAccessAudit(), "bp16-decision-owner-version")
        workflow = PostgresBP16SpecialistWorkflowService(
            lambda: None, InvestigationPort(), OwnerPort(), policy, Authority())
        reader = workflow.make_decision_source_version_reader("INV-BRIDGE")
        refs = ("BP19:INT-1", "BP21:ITEM-1")
        pinned = {ref: reader(ref) for ref in refs}
        self.assertEqual(pinned, {
            "BP19:INT-1": "BP19:INT-1:owner-v4",
            "BP21:ITEM-1": "BP21:ITEM-1:owner-v2",
        })
        decision = record_decision(
            self.inv, decision_id="DEC-OWNER-VERSIONS",
            question="Whether to retain the linked material",
            rationale="Both source owner versions were checked",
            decision="Retain for review", actor_ref="player", tick=4,
            reason="Pin exact specialist owner versions",
            source_refs=refs, source_versions=pinned,
            source_version_reader=reader,
        )
        stored = next(item for item in decision.items
                      if item.record_id == "DEC-OWNER-VERSIONS")
        self.assertEqual(dict(dict(stored.attributes)["source_versions"]), pinned)
        versions["REQ19"] = 5
        with self.assertRaisesRegex(InvestigationError, "does not match"):
            record_decision(
                self.inv, decision_id="DEC-STALE-OWNER-VERSION",
                question="Whether to retain the linked material",
                rationale="Attempt to reuse a stale owner version",
                decision="Retain for review", actor_ref="player", tick=4,
                reason="Reject stale owner version",
                source_refs=("BP19:INT-1",),
                source_versions={"BP19:INT-1": pinned["BP19:INT-1"]},
                source_version_reader=reader,
            )
        self.assertIsNone(reader("BP18:UNKNOWN"))

    def test_source_withdrawal_service_requires_bp42_and_bp30_then_persists_audit(self):
        from runtime.bp16_investigation import link_source
        from runtime.postgres_bp16_specialist_workflow_service import (
            PostgresBP16SpecialistWorkflowService,
        )
        investigation = link_source(
            self.inv, source_ref="BP19:WITHDRAWAL-SOURCE",
            source_version="INTERVIEW:V2", actor_ref="player", tick=2,
            reason="Link source before withdrawal", event_id="WITHDRAWAL-LINK")
        class InvestigationPort:
            def __init__(self):
                self.saved = None
                self.current = investigation
                self.version = investigation.version
                self.save_count = 0
            def get_versioned(self, investigation_id):
                return self.current, self.version
            def save(self, changed, **kwargs):
                self.saved = (changed, kwargs)
                self.current = changed
                self.version += 1
                self.save_count += 1
                return {"record_version": self.version, "replayed": False}
            def save_in_transaction(self, *args, **kwargs): raise AssertionError("not used")
        class OwnerPort:
            def load_registry(self, *args, **kwargs): return SpecialistRegistry(), {}
            def save_dispatch_in_transaction(self, *args, **kwargs): raise AssertionError("not used")
        class Authority:
            def __init__(self): self.calls = []
            def require_authority(self, **kwargs): self.calls.append(kwargs)
        port, authority = InvestigationPort(), Authority()
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.NPC_DIRECTOR, "write",
                "investigation:INV-BRIDGE", "source_withdrawal", True),
        ), InMemoryGameAccessAudit(), "bp16-source-withdrawal-service")
        workflow = PostgresBP16SpecialistWorkflowService(
            lambda: None, port, OwnerPort(), policy, authority)
        result = workflow.record_source_withdrawal(
            "INV-BRIDGE", source_ref="BP19:WITHDRAWAL-SOURCE",
            source_version="INTERVIEW:V2", disposition="WITHDRAWN",
            policy_ref="BP19:POLICY:WITHDRAW-22",
            source_owner_ref="BP19:SOURCE-OWNER",
            actor_ref="npc-director:source-owner",
            authority_ref="BP30:AUTH:SOURCE-WITHDRAWAL",
            tick=4, reason="BP19 owner withdrew the linked source",
            event_id="SOURCE-WITHDRAWAL-SERVICE",
            idempotency_key="bp16:source-withdrawal:service")
        self.assertEqual(result["disposition"], "WITHDRAWN")
        self.assertFalse(result["replayed"])
        self.assertEqual(len(authority.calls), 1)
        self.assertEqual(authority.calls[0]["action"], "source_withdrawal")
        self.assertEqual(authority.calls[0]["scope_ref"], "source:BP19:WITHDRAWAL-SOURCE")
        self.assertEqual(authority.calls[0]["tick"], 4)
        self.assertEqual(dict(next(
            item for item in port.saved[0].items
            if item.record_id == "SOURCE-WITHDRAWAL:SOURCE-WITHDRAWAL-SERVICE"
        ).attributes)["authority_ref"], "BP30:AUTH:SOURCE-WITHDRAWAL")
        replay = workflow.record_source_withdrawal(
            "INV-BRIDGE", source_ref="BP19:WITHDRAWAL-SOURCE",
            source_version="INTERVIEW:V2", disposition="WITHDRAWN",
            policy_ref="BP19:POLICY:WITHDRAW-22",
            source_owner_ref="BP19:SOURCE-OWNER",
            actor_ref="npc-director:source-owner",
            authority_ref="BP30:AUTH:SOURCE-WITHDRAWAL",
            tick=4, reason="BP19 owner withdrew the linked source",
            event_id="SOURCE-WITHDRAWAL-SERVICE",
            idempotency_key="bp16:source-withdrawal:service")
        self.assertTrue(replay["replayed"])
        self.assertEqual(port.save_count, 1)

        denied_authority = Authority()
        def deny(**kwargs): raise PermissionError("not authorised")
        denied_authority.require_authority = deny
        denied = PostgresBP16SpecialistWorkflowService(
            lambda: None, port, OwnerPort(), policy, denied_authority)
        with self.assertRaisesRegex(SpecialistDispatchError, "BP30 denied"):
            denied.record_source_withdrawal(
                "INV-BRIDGE", source_ref="BP19:WITHDRAWAL-SOURCE",
                source_version="INTERVIEW:V2", disposition="RESTRICTED",
                policy_ref="BP19:POLICY:RESTRICT-23",
                source_owner_ref="BP19:SOURCE-OWNER",
                actor_ref="npc-director:source-owner",
                authority_ref="BP30:AUTH:DENIED", tick=5,
                reason="Denied withdrawal attempt",
                event_id="SOURCE-WITHDRAWAL-DENIED",
                idempotency_key="bp16:source-withdrawal:denied")

    def test_relevant_person_promotion_is_bp42_bp30_gated_and_atomic_with_bp16(self):
        from runtime.bp16_investigation import link_source
        from runtime.postgres_bp16_specialist_workflow_service import (
            PostgresBP16SpecialistWorkflowService,
        )
        investigation = link_source(
            self.inv, source_ref="BP19:PERSON-RECORD",
            source_version="BP19:PERSON-RECORD:owner-v3",
            actor_ref="player", tick=2, reason="Link verified person source",
            event_id="PERSON-PROMOTION-SOURCE")
        class Cursor:
            def __init__(self, connection): self.connection=connection; self.query=None
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def execute(self, query, params): self.query=query; self.connection.calls.append((query,params))
            def fetchone(self):
                if "is_player_person_bound" in self.query:
                    return (self.connection.player_bound,)
                if "promote_person_detail" in self.query:
                    return (733,)
                raise AssertionError(self.query)
        class Connection:
            def __init__(self, player_bound=False):
                self.player_bound=player_bound; self.calls=[]
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def cursor(self): return Cursor(self)
        class InvestigationPort:
            def __init__(self):
                self.current=investigation; self.version=investigation.version
                self.saved=None
            def get_versioned(self, investigation_id): return self.current,self.version
            def save_in_transaction(self, conn, changed, **kwargs):
                self.saved=(conn,changed,kwargs)
                self.current=changed; self.version+=1
                return {"record_version":self.version,"replayed":False}
        class OwnerPort:
            def load_registry(self, *args, **kwargs): return SpecialistRegistry(),{}
            def save_dispatch_in_transaction(self, *args, **kwargs): raise AssertionError("not used")
        class Authority:
            def __init__(self): self.calls=[]
            def require_authority(self, **kwargs): self.calls.append(kwargs)
        connection=Connection()
        port,authority=InvestigationPort(),Authority()
        policy=GameAccessPolicy((
            GameGrant(GameActorKind.NPC_DIRECTOR,"write",
                "investigation:INV-BRIDGE","person_detail_promotion",True),
            GameGrant(GameActorKind.NPC_DIRECTOR,"read",
                "source:BP19:PERSON-RECORD","person_detail_promotion_source",True),
        ),InMemoryGameAccessAudit(),"bp16-bp03-person-promotion")
        workflow=PostgresBP16SpecialistWorkflowService(
            lambda: connection,port,OwnerPort(),policy,authority)
        args=dict(
            person_id=73,source_ref="BP19:PERSON-RECORD",
            source_version="BP19:PERSON-RECORD:owner-v3",
            actor_ref="npc-director:bp16",authority_ref="BP30:AUTH:PERSON-DETAIL",
            tick=5,reason="Investigation established a relevant canonical person",
            event_id="BP16-PERSON-PROMOTION",
            idempotency_key="bp16:person-promotion:73",
        )
        result=workflow.promote_relevant_person("INV-BRIDGE",**args)
        self.assertEqual(result["detail_level"],"FULL")
        self.assertEqual(result["promotion_id"],733)
        self.assertEqual(connection.calls[0][0],"SELECT sw_auth.is_player_person_bound(%s)")
        self.assertIn("sw_people.promote_person_detail",connection.calls[1][0])
        self.assertEqual(connection.calls[1][1][-1],5)
        self.assertIs(port.saved[0],connection)
        item=next(x for x in port.current.items
                  if x.record_id=="PERSON-PROMOTION:BP16-PERSON-PROMOTION")
        self.assertEqual(dict(item.attributes)["person_id"],73)
        self.assertEqual(dict(item.attributes)["detail_level"],"FULL")
        self.assertTrue(dict(item.attributes)["monotonic"])
        replay=workflow.promote_relevant_person("INV-BRIDGE",**args)
        self.assertTrue(replay["replayed"])
        self.assertEqual(len(connection.calls),2)

        player_bound_connection=Connection(player_bound=True)
        blocked=PostgresBP16SpecialistWorkflowService(
            lambda: player_bound_connection,port,OwnerPort(),policy,Authority())
        args2=dict(args,event_id="BP16-PLAYER-PROMOTION-BLOCKED",
                   idempotency_key="bp16:player-promotion:blocked")
        with self.assertRaisesRegex(SpecialistDispatchError,"player-bound"):
            blocked.promote_relevant_person("INV-BRIDGE",**args2)
        self.assertEqual(len(player_bound_connection.calls),1)

    def test_bp17_bp18_bp22_bp26_owner_lifecycle_adapters_enforce_bp42_and_update_typed_records(self):
        from runtime import bp17_victims_witnesses as bp17
        from runtime import bp18_suspects_offenders as bp18
        from runtime import bp22_crime_scenes as bp22
        from runtime import bp26_custody_detention as bp26
        participant = bp17.create_participant(participant_id="PART-17",
            person_ref="PERSON-17", case_id="CASE-BRIDGE", role="WITNESS",
            source_ref="BP21:SOURCE-17", actor_ref="player", tick=2)
        reg = SpecialistRegistry((SpecialistDispatch("REQ-17","BP17","PART-17",
            "a"*64,"player",2,participant),))
        reg, participant = progress_bp17_participant(self.inv, reg, request_id="REQ-17",
            actor_ref="player", tick=3, access_policy=self.access_policy,
            operation="NEEDS_STATE", event_id="EV-17-NEEDS", reason="Record needs state",
            needs_state="ASSESSED_NONE")
        self.assertEqual(participant.needs_state, "ASSESSED_NONE")
        reg, participant = progress_bp17_participant(self.inv, reg, request_id="REQ-17",
            actor_ref="player", tick=4, access_policy=self.access_policy,
            operation="NEED_DETAIL", event_id="EV-17-NEED-DETAIL",
            reason="Participant requested interpreter", need_category="LANGUAGE",
            need_detail="Interpreter requested", source_ref="BP19:STATEMENT-17",
            attributed_to="PARTICIPANT")
        self.assertEqual(participant.needs_details[0].category, "LANGUAGE")
        reg, participant = progress_bp17_participant(self.inv, reg, request_id="REQ-17",
            actor_ref="player", tick=5, access_policy=self.access_policy,
            operation="CONTACT_OUTCOME", event_id="EV-17-CONTACT",
            reason="Participant declined a call", outcome="REFUSED",
            purpose="Arrange a voluntary account", channel="PHONE",
            authority_ref="AUTH:BP30:CONTACT-17", source_ref="BP19:CALL-17",
            source_version=2)
        self.assertEqual(participant.events[-1].source_version, 2)
        reg, participant = progress_bp17_participant(self.inv, reg, request_id="REQ-17",
            actor_ref="player", tick=6, access_policy=self.access_policy,
            operation="SAFEGUARDING", event_id="EV-17-SAFE",
            reason="Record reported concern", concern_id="SAFE-17",
            safeguarding_basis="Participant reported unwanted contact",
            uncertainty="UNVERIFIED", source_ref="BP19:STATEMENT-17",
            source_version=4, authority_ref="AUTH:BP30:SAFEGUARD-17")
        self.assertEqual(participant.safeguarding[0].source_version, 4)
        self.assertIn(("BP19:STATEMENT-17", 4), participant.source_versions)
        reg, participant = progress_bp17_participant(self.inv, reg, request_id="REQ-17",
            actor_ref="player", tick=7, access_policy=self.access_policy,
            operation="SAFEGUARDING_STATUS", event_id="EV-17-SAFE-REVIEW",
            reason="Review concern", concern_id="SAFE-17", new_status="REVIEWED",
            authority_ref="AUTH:BP30:SAFEGUARD-17")
        self.assertEqual(participant.safeguarding[0].status, "REVIEWED")
        reg, participant = progress_bp17_participant(self.inv, reg, request_id="REQ-17",
            actor_ref="player", tick=8, access_policy=self.access_policy,
            operation="REFERRAL_CREATE", event_id="EV-17-REF",
            reason="Participant accepted support", referral_id="REF-17",
            provider_ref="BP04:PROVIDER:SUPPORT-1", referral_purpose="Offer support",
            consent_state="GIVEN", authority_ref="AUTH:BP30:REFERRAL-17",
            disclosure_refs=("BP19:STATEMENT-17",))
        reg, participant = progress_bp17_participant(self.inv, reg, request_id="REQ-17",
            actor_ref="player", tick=9, access_policy=self.access_policy,
            operation="REFERRAL_STATUS", event_id="EV-17-REF-SENT",
            reason="Send minimum disclosure", referral_id="REF-17",
            referral_status="SENT")
        self.assertEqual(participant.referrals[0].status, "SENT")
        reg, participant = progress_bp17_participant(self.inv, reg, request_id="REQ-17",
            actor_ref="player", tick=10, access_policy=self.access_policy,
            operation="REFERRAL_STATUS", event_id="EV-17-REF-DELIVERED",
            reason="Provider received referral", referral_id="REF-17",
            referral_status="DELIVERED")
        self.assertEqual(participant.referrals[0].status, "DELIVERED")
        reg, participant = progress_bp17_participant(self.inv, reg, request_id="REQ-17",
            actor_ref="player", tick=11, access_policy=self.access_policy,
            operation="CONFIDENTIALITY", event_id="EV-17-RESTRICT",
            reason="Restrict participant details", confidentiality_state="RESTRICTED",
            authority_ref="AUTH:BP30:CONFIDENTIAL-17")
        self.assertEqual(participant.confidentiality_state, "RESTRICTED")

        suspect = bp18.create_role(role_id="ROLE-18", person_ref="PERSON-18",
            case_id="CASE-BRIDGE", role="SUSPECT", basis="Source-linked test basis",
            source_refs=("BP21:SOURCE-18",), actor="player", tick=2, event_id="EV-18-CREATE")
        reg = SpecialistRegistry((SpecialistDispatch("REQ-18","BP18","ROLE-18",
            "b"*64,"player",2,suspect),))
        reg, suspect = progress_bp18_suspect_role(self.inv, reg, request_id="REQ-18",
            actor_ref="player", tick=3, access_policy=self.access_policy,
            operation="SOURCE", event_id="EV-18-SOURCE", source_ref="BP21:SOURCE-18B",
            reason="Add an independent source")
        self.assertIn("BP21:SOURCE-18B", suspect.source_refs)

        scene = bp22.create_scene(scene_id="SCENE-22", scene_type="RESIDENCE",
            location_ref="SW-GEO-TEST-22", authority_ref="AUTH:SCENE-22",
            purpose="Test scene notes", actor_ref="player", tick=2,
            event_id="EV-22-CREATE", case_refs=("CASE-BRIDGE",))
        reg = SpecialistRegistry((SpecialistDispatch("REQ-22","BP22","SCENE-22",
            "c"*64,"player",2,scene),))
        reg, scene = progress_bp22_scene(self.inv, reg, request_id="REQ-22",
            actor_ref="player", tick=3, access_policy=self.access_policy,
            operation="NOTE", event_id="EV-22-NOTE", note_id="NOTE-22",
            description="Boundary condition recorded", certainty="OBSERVED",
            limitation="Limited to the documented area", reason="Record scene note")
        self.assertEqual(scene.notes[0].note_id, "NOTE-22")

        custody = bp26.receive_handover(custody_id="CUSTODY-26",
            case_ref="CASE-BRIDGE", arrest_ref="ARREST-26", person_ref="PERSON-26",
            facility_ref="FACILITY-26", cell_ref="CELL-26",
            receiving_npc_ref="npc-director:custody-officer", arrest_status="COMPLETED",
            actor_ref="player", tick=2, event_id="EV-26-CREATE")
        reg = SpecialistRegistry((SpecialistDispatch("REQ-26","BP26","CUSTODY-26",
            "d"*64,"player",2,custody),))
        reg, custody = progress_bp26_custody(self.inv, reg, request_id="REQ-26",
            actor_ref="player", tick=3, access_policy=self.access_policy,
            operation="CONTACT", event_id="EV-26-CONTACT", contact_ref="CONTACT-26",
            outcome="RECORDED", reason="Record authorised contact")
        self.assertIn("CONTACT-26", custody.contact_refs)

        with self.assertRaises(SpecialistDispatchError):
            progress_bp17_participant(self.inv, reg, request_id="REQ-26",
                actor_ref="npc-director:unauthorised", tick=4,
                access_policy=GameAccessPolicy((), InMemoryGameAccessAudit(), "deny"),
                operation="CONTACT_OUTCOME", event_id="EV-DENIED", outcome="NO_ANSWER")

    def test_bp19_interview_dispatch_can_progress_through_owner_lifecycle_and_turns(self):
        investigation, registry, dispatch = dispatch_specialist_request(
            submit_specialist_request(self.inv, request_id="REQ-BP19-PROGRESS",
                owner_division="BP19", requested_action="Conduct interview",
                scope="One registered participant", purpose="Clarify account",
                authority_ref="AUTH:BP16", actor_ref="player", tick=2,
                reason="Player-directed interview request"),
            SpecialistRegistry(), request_id="REQ-BP19-PROGRESS",
            payload={"interview_id":"INT19-PROGRESS",
                     "participants":["PERSON-19"],"purpose":"Clarify account"},
            actor_ref="player", tick=3, event_id="EV-BP19-PROGRESS",
            access_policy=self.access_policy)
        registry, active = progress_bp19_interview(investigation, registry,
            request_id="REQ-BP19-PROGRESS", actor_ref="npc-director:interviewer",
            tick=4, access_policy=self.access_policy, operation="STATE",
            state="ACTIVE", event_id="INT19-ACTIVE", detail="Interview commenced")
        registry, with_turn = progress_bp19_interview(investigation, registry,
            request_id="REQ-BP19-PROGRESS", actor_ref="npc-director:interviewer",
            tick=5, access_policy=self.access_policy, operation="TURN",
            turn_id="TURN-1", speaker_ref="PERSON-19", kind="ANSWER",
            content="I arrived after the meeting had started.",
            source_ref="SOURCE:NOTE-1")
        registry, completed = progress_bp19_interview(investigation, registry,
            request_id="REQ-BP19-PROGRESS", actor_ref="npc-director:interviewer",
            tick=6, access_policy=self.access_policy, operation="STATE",
            state="COMPLETED", event_id="INT19-COMPLETE",
            detail="Interview concluded")
        self.assertEqual(active.state, "ACTIVE")
        self.assertEqual(len(with_turn.turns), 1)
        self.assertEqual(with_turn.turns[0].source_ref, "SOURCE:NOTE-1")
        self.assertEqual(completed.state, "COMPLETED")
        owner, ref, persisted = retrieve_specialist_record(investigation, registry,
            request_id="REQ-BP19-PROGRESS", actor_ref="player",
            access_policy=self.access_policy)
        self.assertEqual((owner, ref), ("BP19", "INT19-PROGRESS"))
        self.assertEqual(persisted.state, "COMPLETED")
        self.assertEqual(persisted.turns[0].content,
            "I arrived after the meeting had started.")

    def test_bp20_surveillance_operation_progresses_sources_and_observations(self):
        investigation, registry, _ = dispatch_specialist_request(
            submit_specialist_request(self.inv, request_id="REQ-BP20-PROGRESS",
                owner_division="BP20", requested_action="Create surveillance operation",
                scope="Defined fictional area", purpose="Test limited observation",
                authority_ref="AUTH:BP20", actor_ref="player", tick=2,
                reason="Player-directed surveillance request"),
            SpecialistRegistry(), request_id="REQ-BP20-PROGRESS",
            payload={"operation_id":"OP20-PROGRESS","purpose":"Test limited observation",
                     "scope":"One defined fictional source area"},
            actor_ref="player", tick=3, event_id="EV20-CREATE",
            access_policy=self.access_policy)
        registry, operation = progress_bp20_surveillance(investigation, registry,
            request_id="REQ-BP20-PROGRESS", actor_ref="npc-director:surveillance-lead",
            tick=4, access_policy=self.access_policy, operation="SOURCE",
            event_id="EV20-SOURCE", source_id="CAMERA-1",
            source_type="FIXED_SOURCE", description="Fictional fixed source",
            location_ref="SW-SPATIAL-1",
            limitations="Partial field of view; no inference beyond recorded coverage")
        registry, operation = progress_bp20_surveillance(investigation, registry,
            request_id="REQ-BP20-PROGRESS", actor_ref="npc-director:surveillance-lead",
            tick=5, access_policy=self.access_policy, operation="STATE",
            event_id="EV20-ACTIVE", state="ACTIVE", reason="Approved operation begins")
        registry, operation = progress_bp20_surveillance(investigation, registry,
            request_id="REQ-BP20-PROGRESS", actor_ref="npc-director:surveillance-observer",
            tick=6, access_policy=self.access_policy, operation="OBSERVATION",
            event_id="EV20-OBS", observation_id="OBS-1", source_id="CAMERA-1",
            observer_ref="npc-director:surveillance-observer",
            description="A vehicle entered the recorded field of view.",
            certainty="DIRECTLY_OBSERVED",
            limitations="The source does not cover adjacent streets.")
        self.assertEqual(operation.status, "ACTIVE")
        self.assertEqual(len(operation.sources), 1)
        self.assertEqual(len(operation.observations), 1)
        self.assertIn("does not cover adjacent streets", operation.observations[0].limitation)
        owner, ref, persisted = retrieve_specialist_record(investigation, registry,
            request_id="REQ-BP20-PROGRESS", actor_ref="player",
            access_policy=self.access_policy)
        self.assertEqual((owner, ref), ("BP20", "OP20-PROGRESS"))
        self.assertEqual(persisted.observations[0].observation_id, "OBS-1")
        assessment = assess_bp20_surveillance_coverage(
            investigation, registry, request_id="REQ-BP20-PROGRESS",
            actor_ref="player", access_policy=self.access_policy)
        self.assertEqual(assessment.coverage_state,
                         "OBSERVATIONS_WITHIN_LIMITED_COVERAGE")
        self.assertIn("Only the recorded observations", assessment.conclusion)


    def test_bp20_coverage_reports_unknown_without_coverage_or_observation_and_requires_source_read(self):
        investigation, registry, _ = dispatch_specialist_request(
            submit_specialist_request(self.inv, request_id="REQ-BP20-UNKNOWN",
                owner_division="BP20", requested_action="Create surveillance operation",
                scope="One defined fictional area", purpose="Assess bounded coverage",
                authority_ref="AUTH:BP20", actor_ref="player", tick=2,
                reason="Player-directed surveillance request"),
            SpecialistRegistry(), request_id="REQ-BP20-UNKNOWN",
            payload={"operation_id":"OP20-UNKNOWN","purpose":"Assess bounded coverage",
                     "scope":"One defined fictional source area"},
            actor_ref="player", tick=3, event_id="EV20-UNKNOWN",
            access_policy=self.access_policy)
        denied = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read",
                "investigation:INV-BRIDGE", "view_investigation", True),
        ), InMemoryGameAccessAudit(), policy_version="bp20-deny-source")
        with self.assertRaisesRegex(SpecialistDispatchError, "BP42 denied surveillance owner-record read"):
            assess_bp20_surveillance_coverage(
                investigation, registry, request_id="REQ-BP20-UNKNOWN",
                actor_ref="player", access_policy=denied)
        assessment = assess_bp20_surveillance_coverage(
            investigation, registry, request_id="REQ-BP20-UNKNOWN",
            actor_ref="player", access_policy=self.access_policy)
        self.assertEqual(assessment.coverage_state, "NO_AVAILABLE_COVERAGE")
        self.assertIn("no conclusion about absence", assessment.conclusion)

        registry, _operation = progress_bp20_surveillance(
            investigation, registry, request_id="REQ-BP20-UNKNOWN",
            actor_ref="npc-director:surveillance-lead", tick=4,
            access_policy=self.access_policy, operation="SOURCE",
            event_id="EV20-UNKNOWN-SOURCE", source_id="CAMERA-UNKNOWN",
            source_type="FIXED_SOURCE", description="Fictional fixed source",
            location_ref="SW-SPATIAL-2",
            limitations="No coverage beyond the defined field of view.")
        assessment = assess_bp20_surveillance_coverage(
            investigation, registry, request_id="REQ-BP20-UNKNOWN",
            actor_ref="player", access_policy=self.access_policy)
        self.assertEqual(assessment.coverage_state,
                         "COVERAGE_WITH_NO_RECORDED_OBSERVATIONS")
        self.assertIn("not evidence", assessment.conclusion)
        self.assertIn("absent", assessment.conclusion)


    def test_bp21_intelligence_item_retains_separate_source_grading_and_links(self):
        investigation, registry, _ = dispatch_specialist_request(
            submit_specialist_request(self.inv, request_id="REQ-BP21-PROGRESS",
                owner_division="BP21", requested_action="Receive intelligence",
                scope="One source report", purpose="Evaluate report reliability",
                authority_ref="AUTH:BP21", actor_ref="player", tick=2,
                reason="Player-directed intelligence request"),
            SpecialistRegistry(), request_id="REQ-BP21-PROGRESS",
            payload={"item_id":"INTEL21-PROGRESS","source_ref":"REPORT-21",
                     "source_type":"REPORT","information":"Unverified account from a named source",
                     "handling":"RESTRICTED"},
            actor_ref="player", tick=3, event_id="EV21-RECEIVE",
            access_policy=self.access_policy)
        registry, evaluated = progress_bp21_intelligence(investigation, registry,
            request_id="REQ-BP21-PROGRESS", actor_ref="npc-director:intelligence-analyst",
            tick=4, access_policy=self.access_policy, operation="EVALUATE",
            event_id="EV21-EVALUATE", evaluation_id="EVAL-RELIABILITY",
            dimension="SOURCE_RELIABILITY", grade="C",
            framework="Fictional source grading framework",
            caveat="Single-source reporting; independent corroboration absent.")
        registry, evaluated = progress_bp21_intelligence(investigation, registry,
            request_id="REQ-BP21-PROGRESS", actor_ref="npc-director:intelligence-analyst",
            tick=5, access_policy=self.access_policy, operation="EVALUATE",
            event_id="EV21-CREDIBILITY", evaluation_id="EVAL-CREDIBILITY",
            dimension="INFORMATION_CREDIBILITY", grade="UNKNOWN",
            framework="Fictional information grading framework",
            caveat="Claim not independently verified.")
        registry, evaluated = progress_bp21_intelligence(investigation, registry,
            request_id="REQ-BP21-PROGRESS", actor_ref="npc-director:intelligence-analyst",
            tick=6, access_policy=self.access_policy, operation="LINK",
            event_id="EV21-LINK", source_ref="BP19:INT19-1",
            reason="Related interview reference; not corroboration by itself.")
        self.assertEqual(evaluated.__class__.__name__, "IntelligenceItem")
        request_item = next(x for x in investigation.items
                            if x.record_id == "REQ-BP21-PROGRESS")
        self.assertEqual(request_item.kind, "SPECIALIST_REQUEST")
        self.assertNotEqual(request_item.kind, "EVIDENCE")
        self.assertEqual(evaluated.handling, "RESTRICTED")
        self.assertEqual({x.dimension for x in evaluated.evaluations},
                         {"SOURCE_RELIABILITY", "INFORMATION_CREDIBILITY"})
        self.assertEqual(evaluated.linked_refs, ("BP19:INT19-1",))
        self.assertIn("not corroboration", evaluated.events[-1].detail)
        owner, ref, persisted = retrieve_specialist_record(investigation, registry,
            request_id="REQ-BP21-PROGRESS", actor_ref="player",
            access_policy=self.access_policy)
        self.assertEqual((owner, ref), ("BP21", "INTEL21-PROGRESS"))
        self.assertEqual(len(persisted.evaluations), 2)

    def test_bp23_exhibit_custody_transfer_and_condition_remain_owner_controlled(self):
        investigation, registry, _ = dispatch_specialist_request(
            submit_specialist_request(self.inv, request_id="REQ-BP23-PROGRESS",
                owner_division="BP23", requested_action="Register exhibit",
                scope="One exhibit", purpose="Preserve exhibit continuity",
                authority_ref="AUTH:BP23", actor_ref="player", tick=2,
                reason="Player-directed evidence request"),
            SpecialistRegistry(), request_id="REQ-BP23-PROGRESS",
            payload={"exhibit_id":"EXH23-PROGRESS","description":"Sealed paper document",
                     "category":"DOCUMENT","source_refs":["BP22:SCENE-1"]},
            actor_ref="player", tick=3, event_id="EV23-REGISTER",
            access_policy=self.access_policy)
        registry, exhibit = progress_bp23_exhibit(investigation, registry,
            request_id="REQ-BP23-PROGRESS", actor_ref="npc-director:evidence-officer",
            tick=4, access_policy=self.access_policy, operation="INITIAL_CUSTODY",
            event_id="EV23-CUSTODY", custodian_ref="npc-director:evidence-officer",
            location_ref="EVIDENCE-STORE-1", reason="Initial receipt recorded")
        registry, exhibit = progress_bp23_exhibit(investigation, registry,
            request_id="REQ-BP23-PROGRESS", actor_ref="npc-director:evidence-officer",
            tick=5, access_policy=self.access_policy, operation="TRANSFER_DISPATCH",
            event_id="EV23-DISPATCH", transfer_id="TRANSFER-1",
            from_ref="npc-director:evidence-officer",
            to_ref="npc-director:forensic-courier", reason="Transfer to secure lab")
        registry, exhibit = progress_bp23_exhibit(investigation, registry,
            request_id="REQ-BP23-PROGRESS", actor_ref="npc-director:forensic-receiver",
            tick=6, access_policy=self.access_policy, operation="TRANSFER_RESOLVE",
            event_id="EV23-ACCEPT", transfer_id="TRANSFER-1", accepted=True,
            receiving_location_ref="LAB-RECEIPT-1", reason="Receipt acknowledged")
        registry, exhibit = progress_bp23_exhibit(investigation, registry,
            request_id="REQ-BP23-PROGRESS", actor_ref="npc-director:forensic-receiver",
            tick=7, access_policy=self.access_policy, operation="CONDITION",
            event_id="EV23-CONDITION", condition_id="COND-1",
            description="Seal intact on receipt",
            limitation="External inspection only; contents not examined",
            assessor_ref="npc-director:forensic-receiver")
        self.assertEqual(exhibit.current_custodian_ref, "npc-director:forensic-courier")
        self.assertEqual(exhibit.current_location_ref, "LAB-RECEIPT-1")
        self.assertEqual(len(exhibit.conditions), 1)
        self.assertEqual(exhibit.custody[-1].kind, "CONDITION_CHANGED")
        owner, ref, persisted = retrieve_specialist_record(investigation, registry,
            request_id="REQ-BP23-PROGRESS", actor_ref="player",
            access_policy=self.access_policy)
        self.assertEqual((owner, ref), ("BP23", "EXH23-PROGRESS"))
        self.assertEqual(len(persisted.custody), 5)


    def test_bp24_examination_progresses_findings_review_report_and_addendum(self):
        investigation, registry, _ = dispatch_specialist_request(
            submit_specialist_request(self.inv, request_id="REQ-BP24-PROGRESS",
                owner_division="BP24", requested_action="Examine exhibit",
                scope="One BP23 exhibit", purpose="Document examination",
                authority_ref="AUTH:BP24", actor_ref="player", tick=2,
                reason="Player-directed forensic request"),
            SpecialistRegistry(), request_id="REQ-BP24-PROGRESS",
            payload={"examination_id":"EXAM24-PROGRESS",
                     "exhibit_refs":["BP23:EXH-24"],
                     "purpose":"Examine a fictional document",
                     "question":"What visible features can be recorded?",
                     "discipline":"DOCUMENT","method_ref":"METHOD:DOC-1",
                     "submission_refs":["BP23:SUB-24"],
                     "exhibit_version_refs":["BP23:EXH-24:v1"],
                     "condition_refs":["BP23:COND-24"]},
            actor_ref="player", tick=3, event_id="EV24-REQUEST",
            access_policy=self.access_policy)
        registry, accepted = progress_bp24_examination(investigation, registry,
            request_id="REQ-BP24-PROGRESS", actor_ref="npc-director:forensic-lead",
            tick=4, access_policy=self.access_policy, operation="STATE",
            event_id="EV24-ACCEPT", new_status="ACCEPTED",
            examiner_ref="npc-director:document-examiner",
            method_ref="METHOD:DOC-1", method_version="1.0",
            equipment_ref="EQUIPMENT:DOC-1",
            reference_standard_ref="STANDARD:DOC-1",
            competence_ref="COMPETENCE:DOC-1",
            validation_ref="VALIDATION:DOC-1",
            method_limitations="Visual document examination only.",
            reason="Qualified examiner accepts scoped request")
        registry, active = progress_bp24_examination(investigation, registry,
            request_id="REQ-BP24-PROGRESS", actor_ref="npc-director:forensic-lead",
            tick=5, access_policy=self.access_policy, operation="STATE",
            event_id="EV24-START", new_status="IN_PROGRESS",
            reason="Examination begins")
        registry, with_finding = progress_bp24_examination(investigation, registry,
            request_id="REQ-BP24-PROGRESS", actor_ref="npc-director:document-examiner",
            tick=6, access_policy=self.access_policy, operation="FINDING",
            event_id="EV24-FINDING", finding_id="FIND-24-1",
            finding_kind="OBSERVATION",
            finding_text="Two pages bear visible handwritten annotations.",
            limitation="Visual description only; authorship and date are not established.",
            raw_result="Recorded visible features: two pages with handwritten annotations.")
        registry, completed = progress_bp24_examination(investigation, registry,
            request_id="REQ-BP24-PROGRESS", actor_ref="npc-director:forensic-lead",
            tick=7, access_policy=self.access_policy, operation="STATE",
            event_id="EV24-COMPLETE", new_status="COMPLETED",
            reason="Scoped examination completed")
        registry, quality_reviewed = progress_bp24_examination(investigation, registry,
            request_id="REQ-BP24-PROGRESS", actor_ref="npc-director:reviewer",
            tick=8, access_policy=self.access_policy, operation="QUALITY_REVIEW",
            event_id="EV24-QA", review_id="QA-24-1",
            reviewer_ref="npc-director:reviewer",
            checklist_ref="CHECKLIST:DOC-1", review_result="PASS",
            validation_refs=("VALIDATION:DOC-1",),
            deviations="No deviations recorded.",
            corrective_action="None required.")
        registry, reviewed = progress_bp24_examination(investigation, registry,
            request_id="REQ-BP24-PROGRESS", actor_ref="npc-director:reviewer",
            tick=9, access_policy=self.access_policy, operation="STATE",
            event_id="EV24-REVIEW", new_status="REVIEWED",
            reason="Independent technical review completed")
        registry, issued = progress_bp24_examination(investigation, registry,
            request_id="REQ-BP24-PROGRESS", actor_ref="npc-director:forensic-lead",
            tick=10, access_policy=self.access_policy, operation="REPORT",
            event_id="EV24-REPORT", report_id="REPORT-24-1")
        registry, amended = progress_bp24_examination(investigation, registry,
            request_id="REQ-BP24-PROGRESS", actor_ref="npc-director:forensic-lead",
            tick=11, access_policy=self.access_policy, operation="ADDENDUM",
            event_id="EV24-ADDENDUM", report_id="REPORT-24-1",
            addendum_text="Clarification: annotations were not attributed to a named author.")
        self.assertEqual(accepted.status, "ACCEPTED")
        self.assertEqual(accepted.method_record.equipment_ref, "EQUIPMENT:DOC-1")
        self.assertEqual(accepted.method_record.reference_standard_ref, "STANDARD:DOC-1")
        self.assertEqual(accepted.method_record.validation_ref, "VALIDATION:DOC-1")
        self.assertEqual(active.status, "IN_PROGRESS")
        self.assertEqual(with_finding.findings[0].limitation,
                         "Visual description only; authorship and date are not established.")
        self.assertEqual(with_finding.findings[0].raw_result,
                         "Recorded visible features: two pages with handwritten annotations.")
        self.assertEqual(completed.status, "COMPLETED")
        self.assertEqual(quality_reviewed.quality_reviews[0].result, "PASS")
        self.assertEqual(reviewed.status, "REVIEWED")
        self.assertEqual(issued.status, "ISSUED")
        self.assertEqual(issued.reports[0].source_exhibit_version_refs, ("BP23:EXH-24:v1",))
        self.assertEqual(amended.reports[0].version, 2)
        self.assertEqual(len(amended.reports[0].finding_ids), 1)
        owner, ref, persisted = retrieve_specialist_record(investigation, registry,
            request_id="REQ-BP24-PROGRESS", actor_ref="player",
            access_policy=self.access_policy)
        self.assertEqual((owner, ref), ("BP24", "EXAM24-PROGRESS"))
        self.assertEqual(persisted.reports[0].addenda[0],
                         "Clarification: annotations were not attributed to a named author.")


    def test_dispatch_calls_ten_specialist_owners_with_bp26_separately_gated(self):
        payloads = {
            "BP17": {"participant_id":"P17-1","person_ref":"PERSON-1","role":"WITNESS","source_ref":"BP19:STMT-1"},
            "BP18": {"role_id":"R18-1","person_ref":"PERSON-2","role":"SUSPECT","basis":"Unverified allegation","source_refs":["BP19:STMT-2"]},
            "BP19": {"interview_id":"INT19-1","participants":["PERSON-1"],"purpose":"Clarify chronology"},
            "BP20": {"operation_id":"SURV20-1","purpose":"Test scope","scope":"Defined fictional source area"},
            "BP21": {"item_id":"INTEL21-1","source_ref":"REPORT-21-1","source_type":"REPORT","information":"Unverified report","handling":"RESTRICTED"},
            "BP22": {"scene_id":"SCENE22-1","scene_type":"PREMISES","location_ref":"SW-SPATIAL-1","purpose":"Record scene request"},
            "BP23": {"exhibit_id":"EXH23-1","description":"Unexamined item","category":"DOCUMENT","source_refs":["BP22:SCENE-1"]},
            "BP24": {"examination_id":"EXAM24-1","exhibit_refs":["BP23:EXH-1"],"purpose":"Examination request","question":"What can be observed?","discipline":"DOCUMENT","method_ref":"METHOD:1"},
            "BP25": {"action":"warrant","warrant_id":"WARRANT25-1","target_ref":"PROPERTY-1","target_kind":"PREMISES","scope":["Defined premises only"],"expiry_ref":"TICK:100"},
            "BP27": {"referral_id":"LEGAL27-1","person_ref":"PERSON-2","offence_ref":"BP13:OFFENCE-1","source_refs":["BP19:STMT-2"],"reason":"Submit a source-linked legal referral"},
        }
        for owner, payload in payloads.items():
            with self.subTest(owner=owner):
                changed, result = self._dispatch(owner, payload)
                self.assertEqual(result.source_record.__class__.__module__, f"runtime.{owner.lower()}_" + {
                    "BP17":"victims_witnesses","BP18":"suspects_offenders","BP19":"interviews",
                    "BP20":"surveillance","BP21":"intelligence","BP22":"crime_scenes",
                    "BP23":"evidence_management","BP24":"forensic_examination",
                    "BP25":"arrests_warrants","BP26":"custody_detention","BP27":"legal_processes",
                }[owner])

    def test_dispatch_response_closes_only_bp16_request_with_owner_reference(self):
        changed, result = self._dispatch("BP19", {
            "interview_id":"INT19-2","participants":["PERSON-4"],"purpose":"Follow-up"
        })
        updated = record_specialist_response(changed, request_id="REQ-BP19",
            outcome="FULFILLED", actor_ref="npc-director:interview-lead", tick=4,
            reason="BP19 returned its interview record", event_id="RESP-19",
            response_ref="BP19:INT19-2", source_version="v1")
        item = next(x for x in updated.items if x.record_id=="REQ-BP19")
        self.assertEqual(item.status, "FULFILLED")
        self.assertEqual(dict(item.attributes)["response_ref"], "BP19:INT19-2")
        self.assertEqual(updated.events[-1].source_refs, ("BP19:INT19-2",))


    def test_retrieval_returns_owner_record_only_after_bp42_read_grant(self):
        inv = submit_specialist_request(self.inv, request_id="REQ-BP19",
            owner_division="BP19", requested_action="Interview",
            scope="One participant", purpose="Clarify account",
            authority_ref="AUTH:19", actor_ref="player", tick=2,
            reason="Create request")
        inv, registry, result = dispatch_specialist_request(inv, SpecialistRegistry(),
            request_id="REQ-BP19", payload={"interview_id":"INT-READ-1",
                "participants":["PERSON-1"],"purpose":"Clarify account"},
            actor_ref="player", tick=3, event_id="DISPATCH-READ",
            access_policy=self.access_policy)
        owner, record_ref, record = retrieve_specialist_record(inv, registry,
            request_id="REQ-BP19", actor_ref="player", access_policy=self.access_policy)
        self.assertEqual(owner, "BP19")
        self.assertEqual(record_ref, "INT-READ-1")
        self.assertIs(record, result.source_record)
        denied = GameAccessPolicy((), InMemoryGameAccessAudit())
        with self.assertRaises(SpecialistDispatchError):
            retrieve_specialist_record(inv, registry, request_id="REQ-BP19",
                actor_ref="player", access_policy=denied)


    def test_bp25_search_and_arrest_requests_use_distinct_owner_records(self):
        _, search = self._dispatch("BP25", {
            "action":"search","search_id":"SEARCH-25-1","target_ref":"PROPERTY-1",
            "target_kind":"PREMISES","scope":["Defined premises only"]})
        _, arrest = self._dispatch("BP25", {
            "action":"arrest","arrest_id":"ARREST-25-1","person_ref":"PERSON-1",
            "grounds_refs":["BP19:STATEMENT-1"],"purpose":"Record an arrest consideration"})
        self.assertEqual(search.source_record.__class__.__name__, "SearchRecord")
        self.assertEqual(search.source_record.status, "PLANNED")
        self.assertEqual(arrest.source_record.__class__.__name__, "ArrestRecord")
        self.assertEqual(arrest.source_record.status, "CONSIDERED")




    def test_bp27_legal_referral_decision_disclosure_and_bp28_filing(self):
        inv = submit_specialist_request(self.inv, request_id="REQ-BP27-PROGRESS",
            owner_division="BP27", requested_action="Refer case for legal review",
            scope="One named person and offence", purpose="Legal sufficiency review",
            authority_ref="AUTH:LEGAL-27", actor_ref="player", tick=2,
            reason="Player-directed legal referral")
        inv, registry, dispatch = dispatch_specialist_request(inv, SpecialistRegistry(),
            request_id="REQ-BP27-PROGRESS", payload={
                "referral_id":"REFERRAL-27-1","person_ref":"PERSON-27-1",
                "offence_ref":"OFFENCE:SIM-1",
                "source_refs":["BP19:INTERVIEW-27","BP23:EXHIBIT-27"],
                "reason":"Refer for fictional legal review"},
            actor_ref="player", tick=3, event_id="REFERRAL-CREATE",
            access_policy=self.access_policy)
        registry, submitted = progress_bp27_legal_referral(inv, registry,
            request_id="REQ-BP27-PROGRESS", actor_ref="player", tick=4,
            access_policy=self.access_policy, operation="SUBMIT",
            event_id="REFERRAL-SUBMIT", reason="Submit complete referral")
        registry, decided = progress_bp27_legal_referral(inv, registry,
            request_id="REQ-BP27-PROGRESS", actor_ref="npc-director:prosecutor",
            tick=5, access_policy=self.access_policy, operation="DECISION",
            event_id="REFERRAL-DECISION", decision="CHARGE",
            decision_ref="DECISION:LEGAL-27-1", charge_ref="CHARGE:SIM-1",
            reason="Fictional charging decision")
        registry, disclosed = progress_bp27_legal_referral(inv, registry,
            request_id="REQ-BP27-PROGRESS", actor_ref="npc-director:disclosure-officer",
            tick=6, access_policy=self.access_policy, operation="DISCLOSURE",
            event_id="REFERRAL-DISCLOSURE", source_ref="BP23:EXHIBIT-27",
            reason="Record disclosure source reference")
        registry, filed = progress_bp27_legal_referral(inv, registry,
            request_id="REQ-BP27-PROGRESS", actor_ref="npc-director:prosecutor",
            tick=7, access_policy=self.access_policy, operation="FILE",
            event_id="REFERRAL-FILE", court_ref="BP28:COURT-1",
            filing_ref="FILING:27-1", reason="Transfer filing to BP28")
        self.assertEqual(dispatch.record_ref, "REFERRAL-27-1")
        self.assertEqual(submitted.status, "SUBMITTED")
        self.assertEqual(decided.status, "CHARGE_AUTHORISED")
        self.assertEqual(decided.charge_ref, "CHARGE:SIM-1")
        self.assertEqual(disclosed.disclosure_refs, ("BP23:EXHIBIT-27",))
        self.assertEqual(filed.status, "FILED")
        self.assertEqual(filed.court_ref, "BP28:COURT-1")
        owner, ref, stored = retrieve_specialist_record(inv, registry,
            request_id="REQ-BP27-PROGRESS", actor_ref="player",
            access_policy=self.access_policy)
        self.assertEqual((owner, ref), ("BP27", "REFERRAL-27-1"))
        self.assertEqual(stored.events[-1].kind, "FILED_WITH_BP28")

        # BP28 owns hearings and verdicts; BP16 keeps its investigative record unchanged.
        investigation_before_court = inv
        registry, proceeding = progress_bp28_court(inv, registry,
            request_id="COURT-28-1", legal_request_id="REQ-BP27-PROGRESS",
            legal_filing_ref="FILING:27-1", court_request_id="COURT-28-1",
            actor_ref="npc-director:court-clerk", tick=8,
            access_policy=self.access_policy, operation="RECEIVE_FILING",
            event_id="COURT-FILING-RECEIVED", reason="BP28 receives filed BP27 charge")
        registry, proceeding = progress_bp28_court(inv, registry,
            request_id="COURT-28-1", actor_ref="npc-director:court-clerk",
            tick=9, access_policy=self.access_policy, operation="LIST_HEARING",
            event_id="COURT-HEARING-LISTED", hearing_ref="HEARING:28-1",
            reason="BP28 lists hearing")
        registry, proceeding = progress_bp28_court(inv, registry,
            request_id="COURT-28-1", actor_ref="npc-director:judge",
            tick=10, access_policy=self.access_policy, operation="HEARING",
            event_id="COURT-HEARING-HELD", outcome="HELD",
            reason="BP28 records hearing as held")
        registry, proceeding = progress_bp28_court(inv, registry,
            request_id="COURT-28-1", actor_ref="npc-director:judge",
            tick=11, access_policy=self.access_policy, operation="VERDICT",
            event_id="COURT-VERDICT-NOT-GUILTY", verdict="NOT_GUILTY",
            judicial_decision_ref="JUDICIAL-DECISION:28-1",
            reason="BP28 records fictional judicial verdict")
        self.assertEqual(proceeding.verdict, "NOT_GUILTY")
        self.assertEqual(proceeding.status, "DECIDED")
        self.assertEqual(inv, investigation_before_court)
        self.assertFalse(any(event.event_id.startswith("COURT-")
            for event in inv.events))


    def test_bp25_warrant_and_search_progression_preserves_bp23_seizure_link(self):
        inv = submit_specialist_request(self.inv, request_id="REQ-WARRANT",
            owner_division="BP25", requested_action="Apply for warrant",
            scope="Named premises and listed items", purpose="Fictional warrant application",
            authority_ref="AUTH:WARRANT", actor_ref="player", tick=2,
            reason="Player-directed warrant request")
        inv, registry, _ = dispatch_specialist_request(inv, SpecialistRegistry(),
            request_id="REQ-WARRANT", payload={"action":"warrant",
                "warrant_id":"WARRANT-25-1","target_ref":"PROPERTY-25-1",
                "target_kind":"PREMISES","scope":["Premises at PROPERTY-25-1 only"],
                "expiry_ref":"EXPIRY:DAY-1"}, actor_ref="player", tick=3,
            event_id="WARRANT-CREATE", access_policy=self.access_policy)
        registry, issued = progress_bp25_warrant(inv, registry,
            request_id="REQ-WARRANT", actor_ref="player", tick=4,
            access_policy=self.access_policy, operation="DECISION",
            event_id="WARRANT-ISSUE", decision="ISSUED",
            reason="Fictional authority approves defined scope")
        registry, suspended = progress_bp25_warrant(inv, registry,
            request_id="REQ-WARRANT", actor_ref="player", tick=5,
            access_policy=self.access_policy, operation="UPDATE",
            event_id="WARRANT-SUSPEND", new_status="SUSPENDED",
            reason="Execution temporarily suspended")
        registry, reinstated = progress_bp25_warrant(inv, registry,
            request_id="REQ-WARRANT", actor_ref="player", tick=6,
            access_policy=self.access_policy, operation="UPDATE",
            event_id="WARRANT-REINSTATE", new_status="ISSUED",
            new_expiry_ref="EXPIRY:DAY-2",
            reason="Fictional authority varies expiry and reinstates warrant")
        self.assertEqual(issued.status, "ISSUED")
        self.assertEqual(suspended.status, "SUSPENDED")
        self.assertEqual(reinstated.version, 2)
        self.assertEqual(reinstated.expiry_ref, "EXPIRY:DAY-2")

        inv = submit_specialist_request(inv, request_id="REQ-SEARCH",
            owner_division="BP25", requested_action="Execute search",
            scope="Same named premises", purpose="Record search activity",
            authority_ref="AUTH:SEARCH", actor_ref="player", tick=7,
            reason="Player-directed search request")
        inv, registry, _ = dispatch_specialist_request(inv, registry,
            request_id="REQ-SEARCH", payload={"action":"search",
                "search_id":"SEARCH-25-LINK","target_ref":"PROPERTY-25-1",
                "target_kind":"PREMISES","scope":["Premises at PROPERTY-25-1 only"]},
            actor_ref="player", tick=8, event_id="SEARCH-CREATE",
            access_policy=self.access_policy)
        inv = submit_specialist_request(inv, request_id="REQ-EXHIBIT",
            owner_division="BP23", requested_action="Register recovered item",
            scope="One item", purpose="Preserve recovered exhibit",
            authority_ref="AUTH:EXHIBIT", actor_ref="player", tick=9,
            reason="Player-directed exhibit registration")
        inv, registry, _ = dispatch_specialist_request(inv, registry,
            request_id="REQ-EXHIBIT", payload={"exhibit_id":"EXHIBIT-25-1",
                "description":"Fictional recovered paper item","category":"DOCUMENT",
                "source_refs":["SEARCH:SEARCH-25-LINK"]},
            actor_ref="player", tick=10, event_id="EXHIBIT-CREATE",
            access_policy=self.access_policy)
        registry, authorised = progress_bp25_search(inv, registry,
            request_id="REQ-SEARCH", actor_ref="player", tick=11,
            access_policy=self.access_policy, operation="STATE",
            event_id="SEARCH-AUTH", new_status="AUTHORISED",
            reason="Search authorised")
        registry, active = progress_bp25_search(inv, registry,
            request_id="REQ-SEARCH", actor_ref="player", tick=12,
            access_policy=self.access_policy, operation="STATE",
            event_id="SEARCH-START", new_status="IN_PROGRESS",
            reason="Search begins")
        registry, seized = progress_bp25_search(inv, registry,
            request_id="REQ-SEARCH", actor_ref="player", tick=13,
            access_policy=self.access_policy, operation="SEIZURE",
            event_id="SEARCH-SEIZURE", exhibit_ref="EXHIBIT-25-1",
            authority_ref="AUTH:SEARCH", reason="Item recorded as seized")
        registry, completed = progress_bp25_search(inv, registry,
            request_id="REQ-SEARCH", actor_ref="player", tick=14,
            access_policy=self.access_policy, operation="STATE",
            event_id="SEARCH-COMPLETE", new_status="COMPLETED",
            reason="Search completed")
        self.assertEqual(authorised.status, "AUTHORISED")
        self.assertEqual(active.status, "IN_PROGRESS")
        self.assertEqual(seized.seized_exhibit_refs, ("EXHIBIT-25-1",))
        self.assertEqual(completed.status, "COMPLETED")
        owner, ref, stored = retrieve_specialist_record(inv, registry,
            request_id="REQ-SEARCH", actor_ref="player",
            access_policy=self.access_policy)
        self.assertEqual((owner, ref), ("BP25", "SEARCH-25-LINK"))
        self.assertEqual(stored.seized_exhibit_refs, ("EXHIBIT-25-1",))


    def test_bp26_custody_intake_requires_actual_completed_bp25_arrest_record(self):
        inv = submit_specialist_request(self.inv, request_id="REQ-ARREST",
            owner_division="BP25", requested_action="Consider arrest",
            scope="Named person", purpose="Record arrest consideration",
            authority_ref="AUTH:ARREST", actor_ref="player", tick=2,
            reason="Player request")
        inv, registry, arrest_dispatch = dispatch_specialist_request(inv, SpecialistRegistry(),
            request_id="REQ-ARREST", payload={"action":"arrest",
                "arrest_id":"ARREST-25-REAL","person_ref":"PERSON-25",
                "grounds_refs":["BP19:STATEMENT-25"],"purpose":"Record arrest consideration"},
            actor_ref="player", tick=3, event_id="ARREST-CREATE",
            access_policy=self.access_policy)
        registry, arrest = record_bp25_arrest_execution(inv, registry,
            request_id="REQ-ARREST", decision="AUTHORISED",
            decision_ref="BP30:AUTH-25", execution_outcome="COMPLETED",
            actor_ref="player", tick=4, event_id="ARREST-EXECUTE",
            reason="BP25 authorised and completed arrest", access_policy=self.access_policy)
        self.assertEqual(arrest.status, "COMPLETED")
        inv = submit_specialist_request(inv, request_id="REQ-CUSTODY",
            owner_division="BP26", requested_action="Receive custody",
            scope="Completed arrest handover", purpose="Book person into custody",
            authority_ref="AUTH:CUSTODY", actor_ref="player", tick=5,
            reason="Player requests custody intake")
        inv, registry, custody = dispatch_specialist_request(inv, registry,
            request_id="REQ-CUSTODY", payload={
                "custody_id":"CUSTODY-26-REAL","arrest_ref":"ARREST-25-REAL",
                "person_ref":"PERSON-25","facility_ref":"FACILITY-1",
                "cell_ref":"CELL-1","receiving_npc_ref":"npc-director:custody-1"},
            actor_ref="player", tick=6, event_id="CUSTODY-INTAKE",
            access_policy=self.access_policy)
        self.assertEqual(custody.source_record.__class__.__name__, "CustodyRecord")

    def test_bp26_refuses_intake_without_completed_bp25_arrest(self):
        with self.assertRaises(SpecialistDispatchError):
            self._dispatch("BP26", {
                "custody_id":"CUSTODY26-2","arrest_ref":"BP25:ARREST-2",
                "person_ref":"PERSON-5","facility_ref":"FACILITY-1","cell_ref":"CELL-1",
                "receiving_npc_ref":"npc-director:custody-1","arrest_status":"ATTEMPTED"
            })

    def test_dispatch_rejects_missing_authority_and_payload_conflict(self):
        inv = submit_specialist_request(self.inv, request_id="REQ-BP20",
            owner_division="BP20", requested_action="Create operation", scope="Scope",
            purpose="Purpose", authority_ref="AUTH:20", actor_ref="player", tick=2, reason="Request")
        with self.assertRaises(SpecialistDispatchError):
            dispatch_specialist_request(inv, SpecialistRegistry(), request_id="REQ-BP20",
                payload={"operation_id":"OP-1","purpose":"Purpose"},
                actor_ref="player", tick=3, event_id="E1", access_policy=self.access_policy)
        changed, registry, _ = dispatch_specialist_request(inv, SpecialistRegistry(),
            request_id="REQ-BP20", payload={"operation_id":"OP-1","purpose":"Purpose","scope":"Scope"},
            actor_ref="player", tick=3, event_id="E1", access_policy=self.access_policy)
        with self.assertRaises(SpecialistDispatchError):
            dispatch_specialist_request(changed, registry, request_id="REQ-BP20",
                payload={"operation_id":"OP-2","purpose":"Purpose","scope":"Scope"},
                actor_ref="player", tick=4, event_id="E2", access_policy=self.access_policy)


if __name__ == "__main__":
    unittest.main()
