"""BP18 owner restore and BP42 hidden-truth gates against disposable PostgreSQL."""
import os
import shutil
import subprocess
import unittest
from urllib.parse import urlsplit, urlunsplit
from uuid import uuid4

try:
    import psycopg
except ImportError:
    psycopg = None

from runtime.bp18_suspects_offenders import (
    SuspectError, create_role, add_alternative, transition, persist_role_bp38,
    persist_role_correction_bp38, validate_bp18_checkpoint_records,
    bind_bp03_identity_from_postgres, authorised_role_view_bp42,
)
from runtime.bp38_record_store import PostgresRecordStore
from runtime.bp42_game_access import (
    GameAccessPolicy, GameActor, GameActorKind, GameGrant,
    InMemoryGameAccessAudit, validate_hidden_truth_restore_gate,
)
from runtime.recovery import CheckpointSource, PostgresRecoveryStore


@unittest.skipUnless(os.getenv("DATABASE_URL") and psycopg, "disposable PostgreSQL is required")
class BP18BP39RestoreIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.connect = lambda: psycopg.connect(os.environ["DATABASE_URL"])
        self.store = PostgresRecordStore(self.connect)
        self.recovery = PostgresRecoveryStore(self.connect)
        self.prefix = uuid4().hex

    def create_bp18_record(self, suffix):
        role = create_role(
            role_id=f"role-{self.prefix}-{suffix}",
            person_ref=f"person-{self.prefix}-{suffix}",
            case_id=f"case-{self.prefix}-{suffix}",
            role="SUSPECT", basis="source-led allegation requiring investigation",
            source_refs=(f"source-{self.prefix}-{suffix}",),
            actor="npc-director:bp18-restore-test", tick=100 + len(suffix),
            event_id=f"bp18-event-{self.prefix}-{suffix}",
        )
        return persist_role_bp38(
            role, store=self.store, actor_ref="npc-director:bp18-restore-test",
            tick=100 + len(suffix), idempotency_key=f"bp18:restore:{self.prefix}:{suffix}",
        )

    def validate(self, checkpoint_id):
        return self.recovery.validate_checkpoint_with_domains(
            checkpoint_id,
            {"bp18_suspects_offenders": lambda report: validate_bp18_checkpoint_records(self.connect, report)},
            technical_gate_validators={
                "permission_hidden_truth": lambda report: validate_hidden_truth_restore_gate(),
            },
            validate_domain_record_manifest=True,
        )


    def test_bp03_identity_binding_reads_existing_person_without_materialising(self):
        source_ref = f"bp18:existing-person:{self.prefix}"
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            person_id = conn.execute(
                "SELECT sw_people.create_person(%s,%s,%s,%s,%s)",
                (f"BP18{self.prefix[:8]}", "Canonical", source_ref,
                 "test:bp18-identity", "Disposable BP18 identity binding fixture"),
            ).fetchone()[0]
        unresolved = create_role(
            role_id=f"role-identity-{self.prefix}",
            person_ref=source_ref,
            case_id=f"case-identity-{self.prefix}",
            role="PERSON_OF_INTEREST",
            basis="source-led identity review",
            source_refs=(f"identity-source-{self.prefix}",),
            actor="npc-director:bp18-identity-test",
            tick=10, event_id=f"identity-created-{self.prefix}",
        )
        from runtime.bp18_suspects_offenders import bind_bp03_identity_from_postgres
        bound = bind_bp03_identity_from_postgres(
            unresolved, connect=self.connect, actor="player",
            tick=11, event_id=f"identity-bound-{self.prefix}",
        )
        self.assertEqual(bound.identity_kind, "BP03_PERSON")
        self.assertEqual(bound.bp03_person_id, person_id)

        missing_ref = f"bp18:must-not-create:{self.prefix}"
        missing = create_role(
            role_id=f"role-missing-{self.prefix}",
            person_ref=missing_ref,
            case_id=f"case-missing-{self.prefix}",
            role="SUSPECT", basis="source-led unresolved identity",
            source_refs=(f"missing-source-{self.prefix}",),
            actor="npc-director:bp18-identity-test",
            tick=20, event_id=f"missing-created-{self.prefix}",
        )
        with self.assertRaisesRegex(SuspectError, "no existing BP03 canonical person"):
            bind_bp03_identity_from_postgres(
                missing, connect=self.connect, actor="player",
                tick=21, event_id=f"missing-bound-{self.prefix}",
            )
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            missing_count = conn.execute(
                "SELECT count(*) FROM sw_people.person WHERE source_ref=%s",
                (missing_ref,),
            ).fetchone()[0]
        self.assertEqual(missing_count, 0)


    def test_same_bp03_person_has_independent_case_roles_and_bp42_fails_closed(self):
        source_ref = f"bp18:cross-case-person:{self.prefix}"
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            person_id = conn.execute(
                "SELECT sw_people.create_person(%s,%s,%s,%s,%s)",
                (f"BP18{self.prefix[:8]}", "CrossCase", source_ref,
                 "test:bp18-cross-case", "Disposable cross-case BP03 identity fixture"),
            ).fetchone()[0]

        case_a = f"case-a-{self.prefix}"
        case_b = f"case-b-{self.prefix}"
        roles = []
        for suffix, case_id in (("a", case_a), ("b", case_b)):
            unresolved = create_role(
                role_id=f"role-cross-{self.prefix}-{suffix}",
                person_ref=source_ref, case_id=case_id,
                role="SUSPECT", basis=f"independent case source assessment {suffix}",
                source_refs=(f"cross-case-source-{self.prefix}-{suffix}",),
                actor="npc-director:bp18-cross-case", tick=30,
                event_id=f"cross-case-created-{self.prefix}-{suffix}",
            )
            bound = bind_bp03_identity_from_postgres(
                unresolved, connect=self.connect, actor="player", tick=31,
                event_id=f"cross-case-bound-{self.prefix}-{suffix}",
            )
            self.assertEqual(bound.bp03_person_id, person_id)
            roles.append(bound)

        keys = [f"bp18:cross-case:{self.prefix}:a", f"bp18:cross-case:{self.prefix}:b"]
        for role, key in zip(roles, keys):
            persist_role_bp38(
                role, store=self.store, actor_ref="npc-director:bp18-cross-case",
                tick=31, idempotency_key=key,
            )
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            rows = conn.execute(
                "SELECT payload_json,references_json FROM sw_core.canonical_record "
                "WHERE idempotency_key IN (%s,%s) ORDER BY idempotency_key",
                tuple(keys),
            ).fetchall()
        self.assertEqual(len(rows), 2)
        payloads = [row[0] for row in rows]
        self.assertEqual({item["bp03_person_id"] for item in payloads}, {person_id})
        self.assertEqual({item["case_id"] for item in payloads}, {case_a, case_b})
        self.assertTrue(all(f"case:{item['case_id']}" in row[1] for item, row in zip(payloads, rows)))
        self.assertTrue(all(f"person:{source_ref}" in row[1] for row in rows))

        player = GameActor("player:primary", GameActorKind.PLAYER)
        field_root = f"case/{case_a}/suspect-role/{roles[0].role_id}/field/"
        denied = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "suspect.read", field_root + "*", "active_play"),
            GameGrant(GameActorKind.PLAYER, "suspect.read", field_root + "bp03_person_id",
                      "active_play", False),
        ), InMemoryGameAccessAudit())
        with self.assertRaises(SuspectError):
            authorised_role_view_bp42(roles[0], actor=player, policy=denied)

        allowed = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "suspect.read", field_root + "*", "active_play"),
        ), InMemoryGameAccessAudit())
        view = authorised_role_view_bp42(roles[0], actor=player, policy=allowed)
        self.assertEqual(view["bp03_person_id"], person_id)
        self.assertEqual(view["case_id"], case_a)
        self.assertNotIn("generator_truth", view)


    def test_bp18_checkpoint_survives_physical_postgres_backup_and_restore(self):
        self.assertTrue(shutil.which("docker"), "Docker is required for PostgreSQL 16 backup/restore")
        self.create_bp18_record("physical-restore")
        checkpoint_id = self.recovery.capture_checkpoint(CheckpointSource(
            "disposable-ci", "saltwater", "main", "saltwater_test",
            "test:bp18-physical-restore", f"approval:bp18:physical:{self.prefix}",
        ))

        database_url = os.environ["DATABASE_URL"]
        parts = urlsplit(database_url)
        postgres_url = urlunsplit(parts._replace(path="/postgres"))
        restored_name = f"bp18_restore_{self.prefix[:12]}"
        restored_url = urlunsplit(parts._replace(path=f"/{restored_name}"))
        docker_ps = subprocess.run(
            ["docker", "ps", "--format", "{{.ID}} {{.Image}} {{.Names}}"],
            capture_output=True, text=True, check=True,
        )
        container_id = None
        for line in docker_ps.stdout.splitlines():
            fields = line.split(maxsplit=2)
            if len(fields) == 3 and (
                fields[1].startswith("postgres:16") or "postgres16" in fields[2]
            ):
                container_id = fields[0]
                break
        self.assertIsNotNone(container_id, "the disposable PostgreSQL 16 service container must be running")

        def in_pg16(*args):
            return subprocess.run(
                ["docker", "exec", container_id, *args],
                capture_output=True, text=True,
            )

        dump_path = f"/tmp/saltwater-bp18-{self.prefix[:12]}.dump"
        created = False
        try:
            dump = in_pg16(
                "pg_dump", "--format=custom", "--no-owner", "--no-acl",
                "--file", dump_path, "--dbname", database_url,
            )
            self.assertEqual(dump.returncode, 0, dump.stderr[-4000:])
            create_db = in_pg16("createdb", f"--maintenance-db={postgres_url}", restored_name)
            self.assertEqual(create_db.returncode, 0, create_db.stderr[-4000:])
            created = True
            restore = in_pg16(
                "pg_restore", "--exit-on-error", "--no-owner", "--no-acl",
                f"--dbname={restored_url}", dump_path,
            )
            self.assertEqual(restore.returncode, 0, restore.stderr[-4000:])

            restored_connect = lambda: psycopg.connect(restored_url)
            restored_recovery = PostgresRecoveryStore(restored_connect)
            report = restored_recovery.validate_checkpoint_with_domains(
                checkpoint_id,
                {
                    "bp18_suspects_offenders": lambda snapshot: validate_bp18_checkpoint_records(
                        restored_connect, snapshot
                    ),
                },
                technical_gate_validators={
                    "permission_hidden_truth": lambda snapshot: validate_hidden_truth_restore_gate(),
                },
                validate_domain_record_manifest=True,
            )
            self.assertEqual(report["gates"]["domain_record_manifest"]["status"], "pass")
            self.assertEqual(report["gates"]["permission_hidden_truth"]["status"], "pass")
            self.assertEqual(report["domain_owner_gates"]["bp18_suspects_offenders"]["status"], "pass")
            with restored_connect() as conn:
                count = conn.execute(
                    "SELECT count(*) FROM sw_core.canonical_record "
                    "WHERE owner_domain='investigations' AND record_type='suspect.role' "
                    "AND idempotency_key LIKE %s",
                    (f"bp18:restore:{self.prefix}:%",),
                ).fetchone()[0]
            self.assertEqual(count, 1)
        finally:
            if created:
                drop_db = in_pg16(
                    "dropdb", f"--maintenance-db={postgres_url}", "--if-exists",
                    "--force", restored_name,
                )
                self.assertEqual(drop_db.returncode, 0, drop_db.stderr[-4000:])
            in_pg16("rm", "-f", dump_path)


    def test_disputed_role_and_alternative_are_durably_versioned_in_bp38(self):
        role = create_role(
            role_id=f"role-disputed-{self.prefix}",
            person_ref=f"person-disputed-{self.prefix}",
            case_id=f"case-disputed-{self.prefix}",
            role="SUSPECT", basis="source-led allegation pending review",
            source_refs=(f"initial-source-{self.prefix}",),
            actor="npc-director:bp18-dispute-test", tick=20,
            event_id=f"dispute-created-{self.prefix}",
        )
        original = persist_role_bp38(
            role, store=self.store, actor_ref="npc-director:bp18-dispute-test",
            tick=20, idempotency_key=f"bp18:disputed-create:{self.prefix}",
        )
        disputed = add_alternative(
            role, explanation="Independent source places the person elsewhere at the relevant time",
            actor="player", tick=21, event_id=f"dispute-alternative-{self.prefix}",
            source_ref=f"alternative-source-{self.prefix}",
        )
        disputed = transition(
            disputed, state="DISPUTED", actor="player", tick=22,
            event_id=f"dispute-state-{self.prefix}",
            detail="Material contradictory source requires review",
        )
        kwargs = dict(
            record_id=original.record_id, store=self.store, actor_ref="player", tick=22,
            source_ref=f"source:alternative-source-{self.prefix}",
            reason="Append contradictory source and disputed designation",
            idempotency_key=f"bp18:disputed-correction:{self.prefix}",
        )
        corrected = persist_role_correction_bp38(disputed, **kwargs)
        replay = persist_role_correction_bp38(disputed, **kwargs)
        self.assertEqual(corrected.record_id, replay.record_id)
        self.assertEqual(corrected.version, 2)
        with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
            rows = conn.execute(
                "SELECT version,payload_json FROM sw_core.canonical_record "
                "WHERE record_id=%s OR supersedes_record_id=%s ORDER BY version",
                (original.record_id, original.record_id),
            ).fetchall()
            event_count = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record_event WHERE record_id=%s",
                (corrected.record_id,),
            ).fetchone()[0]
        self.assertEqual([row[0] for row in rows], [1, 2])
        self.assertEqual(rows[0][1]["state"], "PROPOSED")
        self.assertEqual(rows[1][1]["state"], "DISPUTED")
        self.assertIn("Independent source places the person elsewhere at the relevant time",
                      rows[1][1]["alternatives"])
        self.assertEqual(event_count, 1)

    def test_checkpoint_captures_bp18_history_and_rejects_post_checkpoint_change(self):
        self.create_bp18_record("first")
        checkpoint_id = self.recovery.capture_checkpoint(CheckpointSource(
            "disposable-ci", "saltwater", "main", "saltwater_test",
            "test:bp18-restore", f"approval:bp18:{self.prefix}",
        ))
        report = self.validate(checkpoint_id)
        self.assertEqual(report["gates"]["domain_record_manifest"]["status"], "pass")
        self.assertEqual(report["gates"]["permission_hidden_truth"]["status"], "pass")
        self.assertEqual(report["domain_owner_gates"]["bp18_suspects_offenders"]["status"], "pass")
        self.assertTrue(report["domain_owner_gates"]["bp18_suspects_offenders"]["checkpoint_digest_matches"])

        self.create_bp18_record("second")
        stale = self.validate(checkpoint_id)
        self.assertEqual(stale["gates"]["domain_record_manifest"]["status"], "fail")
        self.assertEqual(stale["domain_owner_gates"]["bp18_suspects_offenders"]["status"], "fail")
        self.assertFalse(stale["valid"])


if __name__ == "__main__":
    unittest.main()
