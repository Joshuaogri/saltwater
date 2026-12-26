from __future__ import annotations

import unittest

from runtime.bp16_investigation import (
    add_task,
    assign_team_member,
    create_investigation,
    investigation_snapshot,
    update_task,
)
from runtime.bp16_npc_director_providers import PostgresBP16NPCDirectorProviders
from runtime.bp16_player_service import player_investigation_access_policy
from runtime.bp42_game_access import GameActor, GameActorKind


class _Cursor:
    def __init__(self, connection):
        self.connection = connection
        self._one = None
        self._many = []

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def execute(self, sql, params=()):
        if "FROM sw_runtime.state" in sql:
            self._one = (
                self.connection.world_tick,
                self.connection.state,
                self.connection.player_present,
            )
            self._many = []
        elif "FROM sw_police.investigation_record" in sql:
            self._one = None
            self._many = [(self.connection.snapshot,)] if self.connection.snapshot else []
        elif "FROM sw_police.personnel_service_current" in sql:
            service_number, world_tick = params
            self._one = None
            identity = self.connection.personnel.get((service_number, world_tick))
            self._many = [identity] if identity else []
        elif "FROM sw_governance.bp30_authorised_decision_refs" in sql:
            actor_ref, action, scope_ref, world_tick = params
            self.connection.last_authority_params = (
                actor_ref, action, scope_ref, world_tick
            )
            self._one = self.connection.decisions.get(
                (actor_ref, action, scope_ref, world_tick)
            )
            self._many = []
        else:
            raise AssertionError(f"unexpected SQL in provider unit test: {sql}")

    def fetchone(self):
        return self._one

    def fetchall(self):
        return self._many


class _Connection:
    def __init__(
        self, *, world_tick=3, state=2, player_present=True, snapshot=None,
        personnel=None, decisions=None,
    ):
        self.world_tick = world_tick
        self.state = state
        self.player_present = player_present
        self.snapshot = snapshot
        self.personnel = personnel or {}
        self.decisions = decisions or {}
        self.last_authority_params = None

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def cursor(self):
        return _Cursor(self)


class BP16NPCDirectorProviderTests(unittest.TestCase):
    def _investigation(self, *, task_status="IN_PROGRESS"):
        inv = create_investigation(
            investigation_id="INV-PROVIDER-1",
            case_id="CASE-PROVIDER-1",
            title="Provider acceptance investigation",
            actor_ref="player",
            tick=0,
        )
        inv = assign_team_member(
            inv,
            member_ref="npc-director:officer-1",
            role="investigator",
            actor_ref="player",
            tick=0,
            reason="Explicit investigation team membership",
            event_id="TEAM-MEMBER-1",
            capability_refs=("records",),
            authority_refs=("case-read",),
        )
        inv = add_task(
            inv,
            task_id="TASK-PROVIDER-1",
            description="Review an explicitly linked source",
            actor_ref="player",
            tick=1,
            reason="Player created an investigative task",
            required_capabilities=("records",),
            required_authorities=("case-read",),
        )
        inv = update_task(
            inv,
            task_id="TASK-PROVIDER-1",
            new_status="ASSIGNED",
            owner_ref="npc-director:officer-1",
            actor_ref="player",
            tick=2,
            reason="Player approved the team assignment",
            event_id="TASK-ASSIGNED-1",
        )
        if task_status == "IN_PROGRESS":
            inv = update_task(
                inv,
                task_id="TASK-PROVIDER-1",
                new_status="IN_PROGRESS",
                actor_ref="npc-director:officer-1",
                tick=3,
                reason="Task started",
                event_id="TASK-STARTED-1",
            )
        return inv

    def test_paused_or_absent_player_freezes_proposals(self):
        connection = _Connection(state=0, player_present=False)
        providers = PostgresBP16NPCDirectorProviders(lambda: connection)
        self.assertIsNone(providers.next_assignment(3))
        self.assertIsNone(providers.next_task_action(3))

    def test_no_investigation_means_no_assignment(self):
        connection = _Connection(snapshot=None)
        providers = PostgresBP16NPCDirectorProviders(lambda: connection)
        self.assertIsNone(providers.next_assignment(3))

    def test_authorised_open_task_produces_one_explicit_assignment(self):
        inv = create_investigation(
            investigation_id="INV-PROVIDER-ASSIGN",
            case_id="CASE-PROVIDER-ASSIGN",
            title="Assignment provider acceptance",
            actor_ref="player",
            tick=0,
        )
        inv = assign_team_member(
            inv, member_ref="npc-director:SWP-00000001",
            role="investigator", actor_ref="player", tick=0,
            reason="Recorded team membership", event_id="TEAM-ASSIGN-1",
            capability_refs=("records",), authority_refs=("case-read",),
        )
        inv = add_task(
            inv, task_id="TASK-PROVIDER-ASSIGN",
            description="Complete an administrative source review",
            actor_ref="player", tick=1, reason="Explicit task",
            required_capabilities=("records",),
            required_authorities=("case-read",),
        )
        connection = _Connection(
            snapshot=investigation_snapshot(inv),
            personnel={
                ("SWP-00000001", 3): (
                    "00000000-0000-4000-8000-000000000101", 18001
                )
            },
            decisions={
                (
                    "npc-director:main", "investigative_task_assignment",
                    "investigation:INV-PROVIDER-ASSIGN", 3,
                ): ("BP30:ASSIGNMENT-DECISION",)
            },
        )
        providers = PostgresBP16NPCDirectorProviders(lambda: connection)
        self.assertTrue(providers._world_is_active(3))
        loaded = providers._investigations()
        self.assertEqual(len(loaded), 1)
        members = providers._team_members(loaded[0], 3)
        self.assertEqual(len(members), 1)
        self.assertTrue(providers._eligible(loaded[0].tasks[0], members[0], assigned=True))
        self.assertEqual(
            providers._personnel_identity("npc-director:SWP-00000001", 3),
            ("00000000-0000-4000-8000-000000000101", 18001),
        )
        self.assertEqual(
            providers._authority_ref(
                "npc-director:main", "investigative_task_assignment",
                "INV-PROVIDER-ASSIGN", 3,
            ),
            "BP30:ASSIGNMENT-DECISION",
        )
        self.assertEqual(
            connection.last_authority_params,
            (
                "npc-director:main", "investigative_task_assignment",
                "investigation:INV-PROVIDER-ASSIGN", 3,
            ),
        )
        proposal = providers.next_assignment(3)
        self.assertIsNotNone(proposal)
        self.assertEqual(proposal["npc_ref"], "npc-director:SWP-00000001")
        self.assertEqual(
            proposal["personnel_id"],
            "00000000-0000-4000-8000-000000000101",
        )
        self.assertEqual(proposal["actor_ref"], "npc-director:main")
        self.assertEqual(proposal["authority_ref"], "BP30:ASSIGNMENT-DECISION")
        self.assertEqual(proposal["asset_reservations"], ())
        self.assertEqual(
            providers.director_context(
                "INV-PROVIDER-ASSIGN", "npc-director:SWP-00000001", 3
            )["capabilities"],
            ("records",),
        )

    def test_assigned_task_produces_authorised_start_action(self):
        inv = self._investigation(task_status="ASSIGNED")
        connection = _Connection(
            snapshot=investigation_snapshot(inv),
            personnel={
                ("officer-1", 3): (
                    "00000000-0000-4000-8000-000000000101", 18001
                )
            },
            decisions={
                (
                    "npc-director:officer-1", "investigative_task_start",
                    "investigation:INV-PROVIDER-1", 3,
                ): ("BP30:START-DECISION",)
            },
        )
        providers = PostgresBP16NPCDirectorProviders(lambda: connection)
        self.assertTrue(providers._world_is_active(3))
        loaded = providers._investigations()
        self.assertEqual(len(loaded), 1)
        members = providers._team_members(loaded[0], 3)
        self.assertEqual(len(members), 1)
        self.assertTrue(providers._eligible(loaded[0].tasks[0], members[0], assigned=False))
        self.assertEqual(
            providers._personnel_identity("npc-director:officer-1", 3),
            ("00000000-0000-4000-8000-000000000101", 18001),
        )
        self.assertEqual(
            providers._authority_ref(
                "npc-director:officer-1", "investigative_task_start",
                "INV-PROVIDER-1", 3,
            ),
            "BP30:START-DECISION",
        )
        self.assertEqual(
            connection.last_authority_params,
            (
                "npc-director:officer-1", "investigative_task_start",
                "investigation:INV-PROVIDER-1", 3,
            ),
        )
        action = providers.next_task_action(3)
        self.assertIsNotNone(action)
        self.assertEqual(action["action"], "START_TASK")
        self.assertEqual(action["authority_ref"], "BP30:START-DECISION")
        self.assertEqual(action["npc_ref"], "npc-director:officer-1")

    def test_in_progress_task_does_not_receive_a_synthetic_result(self):
        inv = self._investigation(task_status="IN_PROGRESS")
        connection = _Connection(snapshot=investigation_snapshot(inv))
        providers = PostgresBP16NPCDirectorProviders(lambda: connection)
        self.assertIsNone(providers.next_task_action(3))

    def test_task_requiring_unavailable_knowledge_or_assets_is_not_eligible(self):
        inv = self._investigation(task_status="ASSIGNED")
        member = PostgresBP16NPCDirectorProviders._team_members(inv, 3)[0]
        task = inv.tasks[0]
        from dataclasses import replace

        knowledge_task = replace(task, knowledge_refs=("BP19:SOURCE-1",))
        asset_task = replace(task, required_asset_refs=("ASSET-1",))
        self.assertFalse(
            PostgresBP16NPCDirectorProviders._eligible(
                knowledge_task, member, assigned=False
            )
        )
        self.assertFalse(
            PostgresBP16NPCDirectorProviders._eligible(
                asset_task, member, assigned=False
            )
        )

    def test_bp42_policy_allows_only_the_explicit_npc_investigation_write_purposes(self):
        policy = player_investigation_access_policy()
        actor = GameActor("npc-director:main", GameActorKind.NPC_DIRECTOR)
        for purpose in (
            "npc_task_assignment",
            "assign_investigative_task",
            "start_npc_task",
            "record_npc_task_result",
        ):
            self.assertTrue(
                policy.require(
                    actor, action="write",
                    resource="investigation:INV-POLICY-1",
                    purpose=purpose,
                )
            )

    def test_team_membership_is_effective_dated_and_explicit(self):
        inv = self._investigation(task_status="ASSIGNED")
        members = PostgresBP16NPCDirectorProviders._team_members(inv, 3)
        self.assertEqual(len(members), 1)
        self.assertEqual(members[0]["npc_ref"], "npc-director:officer-1")
        self.assertEqual(members[0]["capabilities"], ("records",))
        self.assertEqual(members[0]["authorities"], ("case-read",))
        self.assertEqual(
            PostgresBP16NPCDirectorProviders._team_members(inv, 0)[0]["npc_ref"],
            "npc-director:officer-1",
        )


if __name__ == "__main__":
    unittest.main()
