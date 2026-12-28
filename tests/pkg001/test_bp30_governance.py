import unittest

from runtime.bp41_notifications_reporting import (
    BP41Error, DeliveryState, InteractionState, NotificationReportService,
)
from runtime.bp30_governance import (
    GovernanceError, record_decision, change_decision_status, decision_is_active,
    file_promotion_review, order_promotion_review_stay,
    determine_promotion_review, acknowledge_promotion_review_handover,
    issue_promotion_review_notice, issue_promotion_review_handover_notifications,
    file_promotion_review_with_notice, acknowledge_review_handover_with_notice,
    require_governance_authority,
)


def decision(status="APPROVED"):
    return record_decision(decision_id="D1", decision_type="POLICY",
        scope_ref="POLICE_SERVICE", status=status, authority_ref="AUTH1",
        effective_tick=2, actor_ref="npc-director:governor",
        event_id="E1", reason="Fictional policy approved")


class BP30GovernanceTests(unittest.TestCase):

    def test_custody_authority_uses_trusted_durable_bp30_resolver(self):
        class DurableResolver:
            def __init__(self):
                self.arguments = None
            def require_authority(self, **kwargs):
                self.arguments = kwargs

        resolver = DurableResolver()
        grant = require_governance_authority(
            resolver, authority_ref="BP30-CUSTODY-1",
            holder_ref="npc-director:custody-supervisor",
            action="custody_detention", scope_ref="custody:CU-1", tick=8,
        )
        self.assertEqual(resolver.arguments["scope_kind"], "custody")
        self.assertEqual(resolver.arguments["actor_ref"], "npc-director:custody-supervisor")
        self.assertEqual(resolver.arguments["action"], "custody_detention")
        self.assertEqual(grant.authority_ref, "BP30-CUSTODY-1")

    def test_durable_bp30_resolver_denial_is_not_overridden(self):
        class DenyingResolver:
            def require_authority(self, **kwargs):
                raise PermissionError("no effective BP30 grant")

        with self.assertRaises(PermissionError):
            require_governance_authority(
                DenyingResolver(), authority_ref="BP30-MISSING",
                holder_ref="npc-director:custody-supervisor",
                action="custody_detention", scope_ref="custody:CU-1", tick=8,
            )

    def test_records_approved_governance_decision(self):
        d = decision()
        self.assertEqual(d.status, "APPROVED")
        self.assertEqual(d.scope_ref, "POLICE_SERVICE")

    def test_refused_decision_is_not_active(self):
        self.assertFalse(decision("REFUSED") and decision_is_active(decision("REFUSED"), tick=3))

    def test_future_decision_is_not_active(self):
        self.assertFalse(decision_is_active(decision(), tick=1))

    def test_approved_decision_becomes_active(self):
        self.assertTrue(decision_is_active(decision(), tick=2))

    def test_suspend_and_reactivate(self):
        d = change_decision_status(decision(), status="SUSPENDED",
            authority_ref="AUTH2", actor_ref="npc-director:governor",
            tick=3, event_id="E2", reason="Review pending")
        self.assertFalse(decision_is_active(d, tick=3))
        d = change_decision_status(d, status="APPROVED",
            authority_ref="AUTH3", actor_ref="npc-director:governor",
            tick=4, event_id="E3", reason="Review complete")
        self.assertTrue(decision_is_active(d, tick=4))

    def test_revoked_decision_cannot_be_reactivated(self):
        d = change_decision_status(decision(), status="REVOKED",
            authority_ref="AUTH2", actor_ref="player",
            tick=3, event_id="E2", reason="Revoked")
        with self.assertRaises(GovernanceError):
            change_decision_status(d, status="APPROVED",
                authority_ref="AUTH3", actor_ref="player",
                tick=4, event_id="E3", reason="Attempt")

    def test_invalid_transition_rejected(self):
        with self.assertRaises(GovernanceError):
            change_decision_status(decision("REFUSED"), status="APPROVED",
                authority_ref="AUTH2", actor_ref="player",
                tick=3, event_id="E2", reason="Invalid")

    def test_duplicate_events_and_bad_actor_rejected(self):
        d = decision()
        with self.assertRaises(GovernanceError):
            change_decision_status(d, status="SUSPENDED",
                authority_ref="AUTH2", actor_ref="player",
                tick=3, event_id="E1", reason="Duplicate")
        with self.assertRaises(PermissionError):
            record_decision(decision_id="D2", decision_type="ORDER",
                scope_ref="UNIT1", status="APPROVED", authority_ref="AUTH",
                effective_tick=2, actor_ref="unknown",
                event_id="E2", reason="Bad actor")




class BP07PromotionReviewTests(unittest.TestCase):
    def _file(self, **overrides):
        values = dict(
            review_id="REV-001",
            promotion_decision_ref="PROMO-001",
            candidate_ref="npc:officer:001",
            notice_ref="BP07:NOTICE:001",
            original_panel_refs=("npc:panel:chair", "npc:panel:member"),
            excluded_refs=("npc:board-secretary",),
            reviewer_ref="npc:independent-reviewer",
            notice_tick=10,
            filed_tick=12,
            filing_deadline_tick=20,
            determination_deadline_tick=35,
            grounds=("material_procedural_error",),
            evidence_refs=("evidence:notice", "evidence:board-record"),
            required_handover_owners=("BP05", "BP06", "BP08", "BP32", "BP42", "BP44"),
            actor_ref="npc-director:director",
            event_id="REV-EVENT-001",
            reason="NPC candidate requests review of a material process error",
        )
        values.update(overrides)
        return file_promotion_review(**values)

    def test_npc_review_stay_determination_and_all_owner_handovers(self):
        case = self._file()
        self.assertEqual(case.status, "filed")
        self.assertEqual(case.outcome, None)
        stayed = order_promotion_review_stay(
            case, actor_ref="npc-director:director", tick=12, until_tick=16,
            authority_ref="BP30:STAY-AUTH", event_id="REV-EVENT-002",
            reason="Preserve the position while a potentially material error is reviewed",
        )
        determined = determine_promotion_review(
            stayed, reviewer_ref="npc:independent-reviewer", outcome="remitted",
            actor_ref="npc-director:director", tick=14,
            authority_ref="BP30:REVIEW-AUTH", event_id="REV-EVENT-003",
            reason="Material procedural error established; remit to a newly constituted Board",
            remedy_ref="BP07:NEW-BOARD-REF",
        )
        self.assertEqual(determined.status, "handover_pending")
        self.assertEqual(determined.outcome, "remitted")
        self.assertEqual(determined.remedy_ref, "BP07:NEW-BOARD-REF")
        for index, owner in enumerate(determined.required_handover_owners, start=4):
            determined = acknowledge_promotion_review_handover(
                determined, owner=owner, handover_ref=f"{owner}:HANDOVER-001",
                actor_ref="npc-director:director", tick=14 + index,
                event_id=f"REV-EVENT-{index:03d}",
                reason=f"{owner} acknowledged the linked review outcome",
            )
        self.assertEqual(determined.status, "complete")
        self.assertEqual(len(determined.handover_acks), 6)

    def test_review_rejects_late_filing_and_conflicted_reviewer(self):
        with self.assertRaises(GovernanceError):
            self._file(filed_tick=21)
        with self.assertRaises(GovernanceError):
            self._file(reviewer_ref="npc:panel:chair")

    def test_player_must_file_their_own_review(self):
        with self.assertRaises(PermissionError):
            self._file(candidate_ref="player")
        case = self._file(candidate_ref="player", actor_ref="player",
                          reviewer_ref="npc:independent-reviewer")
        self.assertEqual(case.candidate_ref, "player")

    def test_only_appointed_reviewer_can_determine_and_substitution_needs_delegation(self):
        case = self._file()
        with self.assertRaises(GovernanceError):
            determine_promotion_review(
                case, reviewer_ref="npc:original-panel-chair", outcome="upheld",
                actor_ref="npc-director:director", tick=13,
                authority_ref="BP30:REVIEW-AUTH", event_id="REV-EVENT-X",
                reason="Wrong reviewer",
            )
        with self.assertRaises(GovernanceError):
            determine_promotion_review(
                case, reviewer_ref="npc:independent-reviewer", outcome="substituted",
                actor_ref="npc-director:director", tick=13,
                authority_ref="BP30:REVIEW-AUTH", event_id="REV-EVENT-Y",
                reason="Substitution without delegated authority",
                remedy_ref="BP07:SUBSTITUTE",
            )

    def test_review_stay_is_not_automatic_and_expires(self):
        case = self._file()
        self.assertEqual(case.status, "filed")
        stayed = order_promotion_review_stay(
            case, actor_ref="npc-director:director", tick=12, until_tick=15,
            authority_ref="BP30:STAY-AUTH", event_id="REV-EVENT-002",
            reason="A time-limited stay is justified",
        )
        with self.assertRaises(GovernanceError):
            determine_promotion_review(
                stayed, reviewer_ref="npc:independent-reviewer", outcome="upheld",
                actor_ref="npc-director:director", tick=16,
                authority_ref="BP30:REVIEW-AUTH", event_id="REV-EVENT-003",
                reason="Attempt after stay expiry",
            )




class BP07ReviewNotificationTests(unittest.TestCase):
    def setUp(self):
        self.notifications = NotificationReportService(
            authorize=lambda actor, action, resource, purpose: True,
            authorize_service=lambda actor, action, resource: actor == "service:bp41-delivery",
        )

    def test_review_notice_is_delivered_and_recipient_acknowledges_separately(self):
        delivery = issue_promotion_review_notice(
            self.notifications, review_id="REV-NOTICE-001",
            promotion_decision_ref="PROMOTION-DECISION-001",
            candidate_ref="npc:officer:001", filing_deadline_tick=30,
            notice_tick=10, actor_ref="npc-director:director",
        )
        self.assertEqual(delivery.delivery_state, DeliveryState.DELIVERED)
        self.assertEqual(delivery.interaction_state, InteractionState.UNREAD)
        notice = self.notifications.get_notification(
            delivery.notification_id, actor_ref="npc-director:director",
        )
        self.assertIn("tick 30", notice.body)
        ack = self.notifications.interact(
            delivery.notification_id, "npc:officer:001", InteractionState.ACKNOWLEDGED,
            actor_ref="npc-director:director",
        )
        self.assertEqual(ack.interaction_state, InteractionState.ACKNOWLEDGED)
        replay = issue_promotion_review_notice(
            self.notifications, review_id="REV-NOTICE-001",
            promotion_decision_ref="PROMOTION-DECISION-001",
            candidate_ref="npc:officer:001", filing_deadline_tick=30,
            notice_tick=10, actor_ref="npc-director:director",
        )
        self.assertEqual(replay.notification_id, delivery.notification_id)
        self.assertEqual(replay.delivery_state, DeliveryState.DELIVERED)

    def test_review_handover_notifications_cover_only_affected_blueprint_owners(self):
        deliveries = issue_promotion_review_handover_notifications(
            self.notifications, review_id="REV-HANDOVER-001", outcome="remitted",
            owners=("BP05", "BP06", "BP08", "BP42"), notice_tick=20,
            actor_ref="npc-director:director",
        )
        self.assertEqual(len(deliveries), 4)
        self.assertTrue(all(n.delivery_state == DeliveryState.DELIVERED for n in deliveries))
        notices = tuple(
            self.notifications.get_notification(
                item.notification_id, actor_ref="npc-director:director",
            )
            for item in deliveries
        )
        self.assertEqual(
            tuple(n.recipient_ref for n in notices),
            ("npc:owner:BP05", "npc:owner:BP06", "npc:owner:BP08", "npc:owner:BP42"),
        )
        replay = issue_promotion_review_handover_notifications(
            self.notifications, review_id="REV-HANDOVER-001", outcome="remitted",
            owners=("BP05", "BP06", "BP08", "BP42"), notice_tick=20,
            actor_ref="npc-director:director",
        )
        self.assertEqual(tuple(n.notification_id for n in replay),
                         tuple(n.notification_id for n in deliveries))

    def test_review_notice_fails_closed_when_bp42_denies_delivery(self):
        notifications = NotificationReportService(
            authorize=lambda actor, action, resource, purpose: False,
            authorize_service=lambda actor, action, resource: True,
        )
        with self.assertRaises(BP41Error):
            issue_promotion_review_notice(
                notifications, review_id="REV-DENIED-001",
                promotion_decision_ref="PROMOTION-DECISION-001",
                candidate_ref="npc:officer:001", filing_deadline_tick=30,
                notice_tick=10, actor_ref="npc-director:director",
            )
        self.assertEqual(notifications._notifications, {})
    def test_review_notice_requires_player_or_npc_director_actor(self):
        with self.assertRaises(PermissionError):
            issue_promotion_review_notice(
                self.notifications, review_id="REV-NOTICE-002",
                promotion_decision_ref="PROMOTION-DECISION-002",
                candidate_ref="npc:officer:002", filing_deadline_tick=30,
                notice_tick=10, actor_ref="npc:officer:002",
            )




    def test_notice_delivery_is_required_before_review_filing(self):
        case, notice = file_promotion_review_with_notice(
            self.notifications, review_id="REV-NOTICE-FILE-001",
            promotion_decision_ref="PROMOTION-DECISION-001",
            candidate_ref="npc:officer:001",
            original_panel_refs=("npc:panel:chair",),
            excluded_refs=("npc:board-secretary",),
            reviewer_ref="npc:independent-reviewer",
            notice_tick=10, filed_tick=10, filing_deadline_tick=20,
            determination_deadline_tick=35,
            grounds=("material_procedural_error",),
            evidence_refs=("evidence:board-record",),
            required_handover_owners=("BP05", "BP06"),
            actor_ref="npc-director:director", event_id="REV-NOTICE-FILE-EVENT",
            reason="NPC candidate files after confirmed in-game notice delivery",
        )
        self.assertEqual(case.notice_ref, str(notice.notification_id))
        self.assertEqual(notice.delivery_state, DeliveryState.DELIVERED)

    def test_owner_notification_ack_is_linked_to_review_handover(self):
        case = BP07PromotionReviewTests()._file(
            review_id="REV-HANDOVER-NOTICE-001",
            required_handover_owners=("BP05", "BP06"),
        )
        case = determine_promotion_review(
            case, reviewer_ref="npc:independent-reviewer", outcome="remitted",
            actor_ref="npc-director:director", tick=13,
            authority_ref="BP30:REVIEW-AUTH", event_id="REV-HANDOVER-NOTICE-DET",
            reason="Remit to a newly constituted Board", remedy_ref="BP07:NEW-BOARD",
        )
        deliveries = issue_promotion_review_handover_notifications(
            self.notifications, review_id=case.review_id, outcome="remitted",
            owners=case.required_handover_owners, notice_tick=14,
            actor_ref="npc-director:director",
        )
        for i, delivery in enumerate(deliveries, start=1):
            notice = self.notifications.get_notification(
                delivery.notification_id, actor_ref="npc-director:director",
            )
            owner = notice.recipient_ref.rsplit(":", 1)[1]
            case, ack = acknowledge_review_handover_with_notice(
                self.notifications, case, notification_id=delivery.notification_id,
                owner=owner, recipient_ref=notice.recipient_ref,
                actor_ref="npc-director:director", tick=14,
                event_id=f"REV-HANDOVER-NOTICE-ACK-{i}",
                reason=f"{owner} acknowledged the delivered review handover",
            )
            self.assertEqual(ack.interaction_state, InteractionState.ACKNOWLEDGED)
        self.assertEqual(case.status, "complete")


class BP30PlayerGovernanceAuthorizationTests(unittest.TestCase):
    def setUp(self):
        from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
        from runtime.player_interface import PlayerCommandInterface, PlayerProfile
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def test_governance_record_requires_action_and_scope_permissions(self):
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "bp30.governance.record"
        )
        denied_scope = self.interface.execute(
            'governance record GOV-1 POLICY POLICE_SERVICE APPROVED AUTH-1 "Policy decision"'
        )
        self.assertFalse(denied_scope.ok)
        self.assertIn("BP42 access denied", denied_scope.message)
        self.assertNotIn("GOV-1", self.interface._governance_decisions)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        created = self.interface.execute(
            'governance record GOV-1 POLICY POLICE_SERVICE APPROVED AUTH-1 "Policy decision"'
        )
        self.assertTrue(created.ok, created.message)

    def test_governance_show_list_and_status_are_independently_scoped(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(self.interface.execute(
            'governance record GOV-2 ORDER UNIT-7 APPROVED AUTH-2 "Unit order"'
        ).ok)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource == "governance:GOV-2"
            )
        )
        denied_scope = self.interface.execute("governance show GOV-2")
        self.assertFalse(denied_scope.ok)
        self.assertIn("BP42 access denied", denied_scope.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "list" and resource == "governance:register"
        )
        hidden = self.interface.execute("governance list")
        self.assertNotIn("GOV-2", hidden.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource in {"governance:GOV-2", "scope:UNIT-7"}
            )
        )
        denied_status = self.interface.execute(
            'governance status GOV-2 SUSPENDED AUTH-3 "Review pending"'
        )
        self.assertFalse(denied_status.ok)
        self.assertEqual(self.interface._governance_decisions["GOV-2"].status, "APPROVED")

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        shown = self.interface.execute("governance show GOV-2")
        self.assertTrue(shown.ok, shown.message)
        self.assertIn("UNIT-7", shown.message)
        self.assertIn("GOV-2", self.interface.execute("governance list").message)


if __name__ == "__main__":
    unittest.main()
