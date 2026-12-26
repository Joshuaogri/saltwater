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
        else:
            raise AssertionError(f"unexpected SQL in provider unit test: {sql}")

    def fetchone(self):
        return self._one

    def fetchall(self):
        return self._many


class _Connection:
    def __init__(self, *, world_tick=3, state=2, player_present=True, snapshot=None):
        self.world_tick = world_tick
        self.state = state
        self.player_present = player_present
        self.snapshot = snapshot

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
