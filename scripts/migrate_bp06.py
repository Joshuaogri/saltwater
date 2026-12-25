#!/usr/bin/env python3
"""BP06 local migration runner: read-only by default; guarded disposable/production apply."""
from __future__ import annotations

import argparse
import hashlib
import os
import re
from pathlib import Path

import psycopg

ROOT = Path(__file__).resolve().parents[1]
MIGRATION_DIR = ROOT / "db" / "domain-migrations" / "bp06"
LEDGER = "sw_police.bp06_schema_migration"
LOCK_KEY = 0x425030365343484D


def migration_files():
    files = sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    if not files or [int(p.name[:4]) for p in files] != list(range(1, len(files) + 1)):
        raise RuntimeError("BP06 migrations must be contiguous from 0001")
    return [(p, hashlib.sha256(p.read_bytes()).hexdigest()) for p in files]


def body(path: Path) -> str:
    source = path.read_text(encoding="utf-8")
    start = re.match(r"\A\s*(?:--[^\n]*\n)*\s*BEGIN\s*;", source, re.I)
    end = re.search(r"\bCOMMIT\s*;\s*\Z", source, re.I)
    if not start or not end or end.start() <= start.end():
        raise RuntimeError(f"{path.name}: expected one outer BEGIN/COMMIT")
    payload = source[start.end():end.start()]
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;", payload, re.I | re.M):
        raise RuntimeError(f"{path.name}: nested transaction control")
    return payload


def ensure_current_user_role_membership(conn, role: str):
    """Require existing membership; never attempt an unapproved role grant."""
    is_member = conn.execute(
        "SELECT pg_has_role(current_user, %s, 'MEMBER')", (role,)
    ).fetchone()[0]
    if not is_member:
        raise RuntimeError(
            f"current migration user is not a member of required role {role}; "
            "refusing to issue GRANT (membership must be provisioned separately)"
        )


def ensure_roles(conn):
    for role in ("sw_police_owner", "sw_police_career_owner", "sw_people_owner", "sw_runtime_owner", "sw_core_owner", "sw_auth_owner", "sw_governance_owner", "sw_police_personnel_owner"):
        exists = conn.execute("SELECT to_regrole(%s) IS NOT NULL", (role,)).fetchone()[0]
        if not exists:
            if role != "sw_police_personnel_owner":
                raise RuntimeError(f"required existing owner role {role} is absent")
            conn.execute("""CREATE ROLE sw_police_personnel_owner NOLOGIN NOSUPERUSER
                            NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION NOBYPASSRLS""")
        profile = conn.execute(
            "SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit "
            "FROM pg_roles WHERE rolname=%s", (role,)
        ).fetchone()
        if profile is None or any(profile):
            raise RuntimeError(f"{role} must be NOLOGIN, NOINHERIT and non-privileged")
        ensure_current_user_role_membership(conn, role)

    schema = conn.execute(
        "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_police'"
    ).fetchone()
    if not schema or schema[0] != "sw_police_owner":
        raise RuntimeError("existing sw_police schema must remain owned by sw_police_owner")
    conn.execute("SET ROLE sw_police_owner")
    conn.execute("GRANT USAGE ON SCHEMA sw_police TO sw_game_command")
    conn.execute("GRANT USAGE,CREATE ON SCHEMA sw_police TO sw_police_personnel_owner")
    conn.execute("GRANT USAGE ON SCHEMA sw_police TO sw_hr_owner")
    conn.execute("RESET ROLE")

    people_schema = conn.execute(
        "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_people'"
    ).fetchone()
    person_table = conn.execute("SELECT to_regclass('sw_people.person')").fetchone()[0]
    if not people_schema or people_schema[0] != "sw_people_owner" or person_table is None:
        raise RuntimeError("BP06 requires the existing BP03-owned sw_people.person table")
    conn.execute("SET ROLE sw_people_owner")
    conn.execute("GRANT USAGE ON SCHEMA sw_people TO sw_police_personnel_owner")
    conn.execute("GRANT SELECT,REFERENCES ON TABLE sw_people.person TO sw_police_personnel_owner")
    conn.execute("GRANT SELECT ON TABLE sw_people.population_state TO sw_police_personnel_owner")
    conn.execute("RESET ROLE")

    runtime_schema = conn.execute(
        "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_runtime'"
    ).fetchone()
    runtime_state = conn.execute("SELECT to_regclass('sw_runtime.state')").fetchone()[0]
    if not runtime_schema or runtime_schema[0] != "sw_runtime_owner" or runtime_state is None:
        raise RuntimeError("BP06 cohort provisioning requires the existing BP05-owned sw_runtime.state")
    conn.execute("SET ROLE sw_runtime_owner")
    conn.execute("GRANT USAGE ON SCHEMA sw_runtime TO sw_police_personnel_owner")
    conn.execute("GRANT SELECT ON TABLE sw_runtime.state TO sw_police_personnel_owner")
    conn.execute("GRANT UPDATE(singleton) ON TABLE sw_runtime.state TO sw_police_personnel_owner")
    conn.execute("RESET ROLE")

    core_schema = conn.execute(
        "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_core'"
    ).fetchone()
    core_event_type = conn.execute("SELECT to_regclass('sw_core.event_type')").fetchone()[0]
    core_event = conn.execute("SELECT to_regclass('sw_core.simulation_event')").fetchone()[0]
    if not core_schema or core_schema[0] != "sw_core_owner" or core_event_type is None or core_event is None:
        raise RuntimeError("BP06 qualification history requires the existing BP01-owned sw_core event tables")
    conn.execute("SET ROLE sw_core_owner")
    conn.execute("GRANT USAGE ON SCHEMA sw_core TO sw_police_personnel_owner")
    conn.execute("GRANT SELECT,INSERT ON TABLE sw_core.event_type TO sw_police_personnel_owner")
    conn.execute("GRANT INSERT ON TABLE sw_core.simulation_event TO sw_police_personnel_owner")
    conn.execute("GRANT SELECT(event_id),REFERENCES(event_id) ON TABLE sw_core.simulation_event TO sw_police_personnel_owner")
    conn.execute("GRANT USAGE,SELECT ON SEQUENCE sw_core.event_type_event_type_id_seq TO sw_police_personnel_owner")
    conn.execute("GRANT USAGE,SELECT ON SEQUENCE sw_core.simulation_event_event_id_seq TO sw_police_personnel_owner")
    conn.execute("RESET ROLE")
    # Migration 0016 grants for career tables are deferred until those tables
    # exist; the shared schema visibility and rank FK grant can be prepared now.
    conn.execute("SET ROLE sw_police_owner")
    conn.execute("GRANT USAGE ON SCHEMA sw_police TO sw_police_career_owner")
    conn.execute("GRANT REFERENCES ON TABLE sw_police.rank_definition TO sw_police_personnel_owner")
    conn.execute("RESET ROLE")

    auth_schema = conn.execute(
        "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_auth'"
    ).fetchone()
    if not auth_schema or auth_schema[0] != "sw_auth_owner":
        raise RuntimeError("BP06 requires the existing BP42-owned sw_auth schema")
    conn.execute("SET ROLE sw_auth_owner")
    conn.execute("GRANT USAGE ON SCHEMA sw_auth TO sw_police_personnel_owner")
    conn.execute("GRANT EXECUTE ON FUNCTION sw_auth.is_player_person_bound(integer) TO sw_police_personnel_owner")
    conn.execute("RESET ROLE")

    governance_schema = conn.execute(
        "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_governance'"
    ).fetchone()
    if not governance_schema or governance_schema[0] != "sw_governance_owner":
        raise RuntimeError("BP06 requires the existing BP30-owned sw_governance schema")
    conn.execute("SET ROLE sw_governance_owner")
    conn.execute("GRANT USAGE ON SCHEMA sw_governance TO sw_police_personnel_owner")
    conn.execute("GRANT EXECUTE ON FUNCTION sw_governance.decision_authorises(text,text,text,text,text,bigint) TO sw_police_personnel_owner")
    conn.execute("RESET ROLE")

    conn.execute("SET ROLE sw_police_personnel_owner")


def verify(conn, migrations):
    exists = conn.execute("SELECT to_regclass(%s) IS NOT NULL", (LEDGER,)).fetchone()[0]
    if not exists:
        print(f"BP06 ledger absent; {len(migrations)} migration(s) pending; read-only")
        return
    rows = conn.execute(
        f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version"
    ).fetchall()
    by_version = {int(p.name[:4]): (p, digest) for p, digest in migrations}
    if [r[0] for r in rows] != list(range(1, len(rows) + 1)):
        raise RuntimeError("BP06 ledger contains a version gap")
    for version, name, digest in rows:
        item = by_version.get(version)
        if item is None or item[0].stem[5:] != name or item[1] != digest:
            raise RuntimeError(f"BP06 migration checksum/identity mismatch at {version:04d}")
    pending = [p.name for p, _ in migrations if int(p.name[:4]) > len(rows)]
    print(f"BP06 ledger verified: {len(rows)} applied; pending={pending}")
    if len(rows) >= 9:
        fn="sw_police.record_personnel_qualification_reference(uuid,text,text,text,text,bigint,bigint,text,text,text,text,text)"
        acl=conn.execute("""
          SELECT to_regclass('sw_police.personnel_qualification_reference') IS NOT NULL,
                 to_regprocedure(%s) IS NOT NULL,
                 (SELECT pg_get_userbyid(relowner) FROM pg_class WHERE oid='sw_police.personnel_qualification_reference'::regclass),
                 has_function_privilege('sw_game_command',%s,'EXECUTE'),
                 has_function_privilege('sw_game_readonly',%s,'EXECUTE'),
                 has_function_privilege('public',%s,'EXECUTE'),
                 has_table_privilege('sw_game_command','sw_police.personnel_qualification_reference','SELECT'),
                 has_table_privilege('sw_game_command','sw_police.personnel_qualification_reference','INSERT'),
                 has_table_privilege('sw_game_readonly','sw_police.personnel_qualification_reference','SELECT')
        """,(fn,fn,fn,fn)).fetchone()
        expected=(True,True,"sw_police_personnel_owner",True,False,False,False,False,False)
        if acl!=expected:
            raise RuntimeError(f"BP06 qualification-reference ACL mismatch: {acl} != {expected}")
    if len(conn.execute(f"SELECT version FROM {LEDGER}").fetchall()) >= 12:
        reader="sw_police.personnel_service_at_tick(uuid,bigint)"
        temporal=conn.execute("""
          SELECT to_regprocedure(%s) IS NOT NULL,
                 (SELECT pg_get_userbyid(proowner) FROM pg_proc WHERE oid=to_regprocedure(%s)),
                 has_function_privilege('sw_police_career_owner',%s,'EXECUTE'),
                 has_function_privilege('sw_hr_owner',%s,'EXECUTE'),
                 has_table_privilege('sw_police_career_owner','sw_police.personnel','SELECT'),
                 has_table_privilege('sw_hr_owner','sw_police.personnel','SELECT'),
                 has_table_privilege('sw_police_career_owner','sw_police.personnel_service_engagement','SELECT'),
                 has_table_privilege('sw_hr_owner','sw_police.personnel_service_engagement','SELECT')
        """,(reader,reader,reader,reader)).fetchone()
        expected=(True,"sw_police_personnel_owner",True,True,True,True,True,False)
        if temporal!=expected:
            raise RuntimeError(f"BP06 BP07/BP33 temporal service-reader contract mismatch: {temporal} != {expected}")
    if len(conn.execute(f"SELECT version FROM {LEDGER}").fetchall()) >= 14:
        reader="sw_police.personnel_service_at_tick(uuid,bigint)"
        acl=conn.execute("""
          SELECT has_table_privilege('sw_police_owner','sw_police.personnel_service_current','SELECT'),
                 has_function_privilege('sw_police_owner',%s,'EXECUTE'),
                 has_table_privilege('sw_police_owner','sw_police.personnel_service_engagement','SELECT'),
                 has_table_privilege('sw_police_owner','sw_police.personnel_service_current','INSERT'),
                 has_table_privilege('sw_police_owner','sw_police.personnel_service_current','UPDATE')
        """,(reader,)).fetchone()
        expected=(True,True,False,False,False)
        if acl!=expected:
            raise RuntimeError(f"BP06 BP08 service-reader ACL mismatch: {acl} != {expected}")
    if len(conn.execute(f"SELECT version FROM {LEDGER}").fetchall()) >= 15:
        acl=conn.execute("""
          SELECT has_table_privilege('sw_police_owner','sw_police.personnel_qualification_reference','SELECT'),
                 has_table_privilege('sw_police_owner','sw_police.personnel_qualification_reference','INSERT'),
                 has_table_privilege('sw_police_owner','sw_police.personnel_qualification_reference','UPDATE'),
                 has_table_privilege('sw_police_owner','sw_police.personnel_qualification_reference','DELETE')
        """).fetchone()
        expected=(True,False,False,False)
        if acl!=expected:
            raise RuntimeError(f"BP06 BP08 qualification-reference ACL mismatch: {acl} != {expected}")
    if len(conn.execute(f"SELECT version FROM {LEDGER}").fetchall()) >= 18:
        rank_acl=conn.execute("""
          SELECT has_table_privilege('sw_police_personnel_owner','sw_police.career_rank_assignment','SELECT'),
                 has_table_privilege('sw_police_personnel_owner','sw_police.career_rank_assignment','UPDATE'),
                 has_table_privilege('sw_game_command','sw_police.career_rank_assignment','UPDATE')
        """).fetchone()
        expected=(True,True,False)
        if rank_acl!=expected:
            raise RuntimeError(f"BP06 controlled rank-writer assignment ACL mismatch: {rank_acl} != {expected}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-disposable", action="store_true")
    parser.add_argument("--approval-reference", default="")
    parser.add_argument("--expected-database", default="saltwater_test")
    parser.add_argument("--allow-production", action="store_true")
    parser.add_argument("--max-growth-bytes", type=int)
    parser.add_argument("--through-version", type=int, help="apply no later than this BP06 version; use when an owner dependency must be installed between migration batches")
    args = parser.parse_args()

    if args.apply and not args.approval_reference.strip():
        raise SystemExit("apply requires a non-empty approval reference")
    if not args.apply and (args.allow_disposable or args.allow_production or args.max_growth_bytes is not None):
        raise SystemExit("apply guards are meaningful only with --apply")
    if args.allow_disposable and args.allow_production:
        raise SystemExit("choose exactly one apply environment")
    if args.allow_production and args.expected_database != "neondb":
        raise SystemExit("--allow-production is valid only with --expected-database neondb")
    if args.expected_database == "neondb" and args.apply and not args.allow_production:
        raise SystemExit("production Neon requires --allow-production explicitly")
    if args.apply and not (args.allow_disposable or args.allow_production):
        raise SystemExit("apply requires --allow-disposable or --allow-production")
    if args.through_version is not None and not args.apply:
        raise SystemExit("--through-version is valid only with --apply")
    if args.max_growth_bytes is not None and args.max_growth_bytes < 0:
        raise SystemExit("--max-growth-bytes must be non-negative")
    if args.allow_production and args.max_growth_bytes is None:
        raise SystemExit("production apply requires --max-growth-bytes")

    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")
    migrations = migration_files()
    if args.through_version is not None and not 1 <= args.through_version <= len(migrations):
        raise SystemExit(f"--through-version must be between 1 and {len(migrations)}")
    apply_migrations = migrations[:args.through_version] if args.through_version is not None else migrations
    with psycopg.connect(dsn, autocommit=True) as conn:
        dbname = conn.execute("SELECT current_database()").fetchone()[0]
        if dbname != args.expected_database:
            raise SystemExit(f"connected to {dbname!r}, expected {args.expected_database!r}")
        if not args.apply:
            conn.execute("SET default_transaction_read_only = on")
            if conn.execute("SELECT to_regclass(%s) IS NOT NULL", (LEDGER,)).fetchone()[0]:
                can_assume = conn.execute(
                    "SELECT to_regrole('sw_police_personnel_owner') IS NOT NULL "
                    "AND pg_has_role(current_user,'sw_police_personnel_owner','MEMBER')"
                ).fetchone()[0]
                if can_assume:
                    conn.execute("SET ROLE sw_police_personnel_owner")
            verify(conn, migrations)
            return

        if args.allow_disposable and dbname not in ("postgres", "saltwater_test", "neondb_disposable"):
            raise SystemExit(f"refusing disposable apply to unexpected database {dbname!r}")
        if args.allow_production and dbname != "neondb":
            raise SystemExit("production apply target must be exactly neondb")

        conn.execute("SET default_transaction_read_only = off")
        size_before = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        ensure_roles(conn)
        conn.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
        try:
            # Schema objects and ledger rows are one atomic batch. Any migration,
            # checksum or growth failure rolls the entire BP06 batch back.
            with conn.transaction():
                if conn.execute("SELECT to_regclass(%s) IS NULL", (LEDGER,)).fetchone()[0]:
                    conn.execute(f"""CREATE TABLE {LEDGER} (
                        version integer PRIMARY KEY,
                        migration_name text NOT NULL UNIQUE,
                        checksum_sha256 text NOT NULL,
                        applied_at timestamptz NOT NULL DEFAULT now()
                    )""")
                rows = conn.execute(
                    f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version"
                ).fetchall()
                if [r[0] for r in rows] != list(range(1, len(rows) + 1)):
                    raise RuntimeError("BP06 ledger contains a version gap")
                for version, name, checksum in rows:
                    if version > len(migrations):
                        raise RuntimeError(f"BP06 ledger contains unknown version {version}")
                    path, expected_checksum = migrations[version - 1]
                    if name != path.stem[5:] or checksum != expected_checksum:
                        raise RuntimeError(f"BP06 checksum/identity mismatch at {version:04d}")
                applied = {r[0] for r in rows}
                for version, (path, digest) in enumerate(apply_migrations, start=1):
                    if version in applied:
                        continue
                    if version == 16:
                        # Migration 0016 adds FKs to career-domain tables. Grant
                        # REFERENCES only now, after earlier migrations created them.
                        conn.execute("RESET ROLE")
                        conn.execute("SET ROLE sw_police_career_owner")
                        conn.execute("GRANT REFERENCES ON TABLE sw_police.career_episode, sw_police.career_event TO sw_police_personnel_owner")
                        conn.execute("RESET ROLE")
                        conn.execute("SET ROLE sw_police_personnel_owner")
                    if version in (18, 19, 21):
                        # Migrations 0018/0019 change an ACL on the BP07-owned career table;
                        # 0021 updates the shared append-only assignment guard owned by the career domain.
                        conn.execute("RESET ROLE")
                        conn.execute("SET ROLE sw_police_career_owner")
                        conn.execute(body(path), prepare=False)
                        conn.execute("RESET ROLE")
                        conn.execute("SET ROLE sw_police_personnel_owner")
                    elif version == 24:
                        # 0024 updates the sw_police_owner-owned NPC civilian classification writer.
                        conn.execute("RESET ROLE")
                        conn.execute("SET ROLE sw_police_owner")
                        conn.execute(body(path), prepare=False)
                        conn.execute("RESET ROLE")
                        conn.execute("SET ROLE sw_police_personnel_owner")
                    else:
                        conn.execute(body(path), prepare=False)
                    conn.execute(
                        f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",
                        (version, path.stem[5:], digest)
                    )
                verify(conn, migrations)
                size_after = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
                growth = max(0, size_after - size_before)
                if args.max_growth_bytes is not None and growth > args.max_growth_bytes:
                    raise RuntimeError(
                        f"BP06 storage guard exceeded: growth {growth} bytes > "
                        f"limit {args.max_growth_bytes} bytes; all BP06 migrations rolled back"
                    )
            print(
                f"BP06 database size before={size_before} after={size_after} "
                f"growth={growth} bytes"
                + (f" limit={args.max_growth_bytes} bytes" if args.max_growth_bytes is not None else "")
            )
            print(f"BP06 apply approval reference: {args.approval_reference}")
        finally:
            conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))
            conn.execute("RESET ROLE")


if __name__ == "__main__":
    main()
