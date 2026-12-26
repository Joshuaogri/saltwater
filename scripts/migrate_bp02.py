"""Independent, checksum-controlled BP02 domain migration runner.

Applies only db/domain-migrations/bp02/*.sql in version order. It never reads
or changes sw_ops.schema_migration and never applies BP04 migrations.
Default mode is a no-write plan. Production requires --apply and --allow-production.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MIGRATIONS = sorted((ROOT / "db/domain-migrations/bp02").glob("[0-9][0-9][0-9][0-9]_*.sql"))
MIGRATION = MIGRATIONS[0] if MIGRATIONS else None  # retired streams fail closed
LOCK_KEY = 0x4250303247454F31  # BP02GEO1


def migration_checksum(path: Path | None = MIGRATION) -> str:
    if path is None:
        raise RuntimeError("No BP02 domain migrations were found")
    return hashlib.sha256(path.read_bytes()).hexdigest()


def migration_plan() -> list[dict]:
    if not MIGRATIONS:
        raise RuntimeError("No BP02 domain migrations were found")
    plan = []
    for index, path in enumerate(MIGRATIONS, start=1):
        prefix, _, name = path.name.partition("_")
        if not prefix.isdigit() or int(prefix) != index:
            raise RuntimeError(f"BP02 migration sequence must be contiguous; found {path.name}")
        migration_name = path.stem if index < 7 else path.stem.split("_", 1)[1]
        plan.append({
            "version": index,
            "migration_name": migration_name,
            "checksum_sha256": migration_checksum(path),
            "path": path,
        })
    return plan


def _migration_body(path: Path) -> str:
    sql = path.read_text(encoding="utf-8")
    upper = sql.upper()
    begin = upper.find("BEGIN;")
    commit = upper.rfind("COMMIT;")
    prefix = sql[:begin] if begin >= 0 else sql
    if begin < 0 or commit <= begin or any(
        line.strip() and not line.lstrip().startswith("--") for line in prefix.splitlines()
    ):
        raise ValueError(f"{path.name} must have one outer BEGIN/COMMIT wrapper")
    return sql[begin + len("BEGIN;"):commit]


def apply_bp02(conn, expected_database: str, allow_production: bool = False,
               through_version: int | None = None) -> dict:
    actual = conn.execute("SELECT current_database()").fetchone()[0]
    if actual != expected_database:
        raise ValueError(f"Database mismatch: expected {expected_database!r}, connected to {actual!r}")
    if actual == "neondb" and not allow_production:
        raise PermissionError("Production requires --allow-production")
    if actual != "neondb" and allow_production:
        raise ValueError("--allow-production is valid only for neondb")
    has_geo_owner = conn.execute(
        "SELECT to_regrole('sw_geo_owner') IS NOT NULL"
    ).fetchone()[0]
    if not has_geo_owner:
        raise RuntimeError("BP02 migration requires the sw_geo_owner role")
    # Match production ownership in disposable PostgreSQL as well: BP02
    # domain objects and the private migration ledger must be owned by sw_geo_owner.
    conn.execute("SET ROLE sw_geo_owner")

    plan = migration_plan()
    if through_version is not None and not 1 <= through_version <= len(plan):
        raise ValueError(f"--through-version must be between 1 and {len(plan)}")
    selected_plan = plan if through_version is None else plan[:through_version]
    conn.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
    try:
        exists = conn.execute(
            "SELECT to_regclass('sw_geo.bp02_schema_migration') IS NOT NULL"
        ).fetchone()[0]
        rows = []
        if exists:
            rows = conn.execute(
                "SELECT version,migration_name,rtrim(checksum_sha256) FROM sw_geo.bp02_schema_migration ORDER BY version"
            ).fetchall()
        if len(rows) > len(plan):
            raise RuntimeError(f"BP02 migration ledger is ahead of source: {rows!r}")
        if len(rows) > len(selected_plan):
            raise RuntimeError(f"BP02 migration ledger is already beyond requested version {through_version}: {rows!r}")
        for expected, recorded in zip(plan, rows):
            wanted = (expected["version"], expected["migration_name"], expected["checksum_sha256"])
            if recorded != wanted:
                raise RuntimeError(f"BP02 migration ledger mismatch: expected {wanted!r}, found {recorded!r}")

        applied = []
        for migration in selected_plan[len(rows):]:
            with conn.transaction():
                # A prior BP02 migration may RESET ROLE after its own local
                # privilege block. Re-enter the domain owner inside every
                # migration transaction so subsequent migrations cannot
                # silently create domain objects as the connection login.
                conn.execute("SET LOCAL ROLE sw_geo_owner")
                conn.execute(_migration_body(migration["path"]))
                # Migration bodies may RESET ROLE before returning; keep the
                # private BP02 ledger write owned by sw_geo_owner as well.
                conn.execute("SET LOCAL ROLE sw_geo_owner")
                conn.execute(
                    "INSERT INTO sw_geo.bp02_schema_migration(version,migration_name,checksum_sha256) VALUES (%s,%s,%s)",
                    (migration["version"], migration["migration_name"], migration["checksum_sha256"]),
                )
                recorded = conn.execute(
                    "SELECT version,migration_name,rtrim(checksum_sha256) FROM sw_geo.bp02_schema_migration WHERE version=%s",
                    (migration["version"],),
                ).fetchone()
                wanted = (migration["version"], migration["migration_name"], migration["checksum_sha256"])
                if recorded != wanted:
                    raise RuntimeError(f"BP02 migration ledger verification failed: {recorded!r}")
            applied.append(migration["migration_name"])
        return {
            "status": "applied" if applied else "already_applied",
            "applied_migrations": applied,
            "current_version": len(rows) + len(applied),
            "pending_migrations": [item["migration_name"] for item in plan[len(rows) + len(applied):]],
            "migration_checksums": [
                {key: value for key, value in row.items() if key != "path"} for row in plan
            ],
            "independent_ledger": "sw_geo.bp02_schema_migration",
            "global_migration_ledger_touched": False,
        }
    finally:
        conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))



def verify_bp02(conn, expected_database: str) -> dict:
    """Read-only verification of the independent BP02 ledger and source checksums."""
    actual = conn.execute("SELECT current_database()").fetchone()[0]
    if actual != expected_database:
        raise ValueError(f"Database mismatch: expected {expected_database!r}, connected to {actual!r}")
    conn.execute("SET ROLE sw_geo_owner")
    try:
        schema_owner = conn.execute(
            "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_geo'"
        ).fetchone()
        if not schema_owner or schema_owner[0] != "sw_geo_owner":
            raise RuntimeError("BP02 sw_geo schema is not owned by sw_geo_owner")
        exists = conn.execute(
            "SELECT to_regclass('sw_geo.bp02_schema_migration') IS NOT NULL"
        ).fetchone()[0]
        if not exists:
            raise RuntimeError("BP02 migration ledger is absent")
        rows = conn.execute(
            "SELECT version,migration_name,rtrim(checksum_sha256) FROM sw_geo.bp02_schema_migration ORDER BY version"
        ).fetchall()
        plan = migration_plan()
        if len(rows) > len(plan):
            raise RuntimeError(f"BP02 migration ledger is ahead of source: {rows!r}")
        for expected, recorded in zip(plan, rows):
            wanted = (expected["version"], expected["migration_name"], expected["checksum_sha256"])
            if recorded != wanted:
                raise RuntimeError(f"BP02 migration ledger mismatch: expected {wanted!r}, found {recorded!r}")
        resolver_ready = False
        if len(rows) >= 4:
            resolver_state = conn.execute("""
              SELECT to_regprocedure('sw_geo.resolve_bp02_location(text)') IS NOT NULL,
                     has_function_privilege('sw_game_command','sw_geo.resolve_bp02_location(text)','EXECUTE'),
                     has_function_privilege('sw_game_readonly','sw_geo.resolve_bp02_location(text)','EXECUTE'),
                     has_function_privilege('public','sw_geo.resolve_bp02_location(text)','EXECUTE')
            """).fetchone()
            if resolver_state != (True, True, True, False):
                raise RuntimeError(f"BP02 spatial location resolver or least-privilege ACL failed: {resolver_state!r}")
            resolver_ready = True
        record_resolver_ready = False
        if len(rows) >= 5:
            record_resolver_state = conn.execute("""
              SELECT to_regprocedure('sw_geo.resolve_bp02_location_record(text)') IS NOT NULL,
                     has_function_privilege('sw_game_command','sw_geo.resolve_bp02_location_record(text)','EXECUTE'),
                     has_function_privilege('sw_game_readonly','sw_geo.resolve_bp02_location_record(text)','EXECUTE'),
                     has_function_privilege('sw_police_owner','sw_geo.resolve_bp02_location_record(text)','EXECUTE'),
                     has_function_privilege('public','sw_geo.resolve_bp02_location_record(text)','EXECUTE'),
                     pg_get_function_result(to_regprocedure('sw_geo.resolve_bp02_location_record(text)'))
            """).fetchone()
            if record_resolver_state != (True, True, True, True, False, "jsonb"):
                raise RuntimeError(f"BP02 canonical location-record resolver or least-privilege ACL failed: {record_resolver_state!r}")
            record_resolver_ready = True
        graph_reader_ready = False
        if len(rows) >= 6:
            graph_acl = conn.execute("""
              SELECT has_table_privilege('sw_game_command','sw_geo.bp02_release','SELECT'),
                     has_table_privilege('sw_game_command','sw_geo.bp02_segment','SELECT'),
                     has_table_privilege('sw_game_command','sw_geo.bp02_road','SELECT'),
                     has_table_privilege('sw_game_command','sw_geo.bp02_node','SELECT'),
                     has_table_privilege('sw_game_readonly','sw_geo.bp02_release','SELECT'),
                     has_table_privilege('sw_game_readonly','sw_geo.bp02_segment','SELECT'),
                     has_table_privilege('sw_game_readonly','sw_geo.bp02_road','SELECT'),
                     has_table_privilege('sw_game_readonly','sw_geo.bp02_node','SELECT')
            """).fetchone()
            if graph_acl != (True,True,True,True,False,False,False,False):
                raise RuntimeError(f"BP02 player graph reader ACL failed: {graph_acl!r}")
            graph_reader_ready = True
        address_reader_ready = False
        if len(rows) >= 8:
            address_acl = conn.execute("""
              SELECT has_table_privilege('sw_police_owner','sw_geo.bp02_address','SELECT'),
                     has_table_privilege('sw_police_owner','sw_geo.bp02_address','INSERT'),
                     has_table_privilege('sw_police_owner','sw_geo.bp02_address','UPDATE'),
                     has_table_privilege('sw_police_owner','sw_geo.bp02_address','DELETE')
            """).fetchone()
            if address_acl != (True, False, False, False):
                raise RuntimeError(f"BP02 corrected-destination address reader ACL failed: {address_acl!r}")
            address_reader_ready = True
        pending = [item["migration_name"] for item in plan[len(rows):]]
        return {
            "status": "verified",
            "current_version": len(rows),
            "pending_migrations": pending,
            "spatial_location_resolver_ready": resolver_ready,
            "canonical_location_record_resolver_ready": record_resolver_ready,
            "player_graph_reader_ready": graph_reader_ready,
            "corrected_destination_address_reader_ready": address_reader_ready,
            "independent_ledger": "sw_geo.bp02_schema_migration",
            "global_migration_ledger_touched": False,
            "database_write_performed": False,
        }
    finally:
        conn.execute("RESET ROLE")

def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database-url", default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--expected-database")
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--verify", action="store_true", help="verify the existing BP02 ledger without writing")
    parser.add_argument("--allow-production", action="store_true")
    parser.add_argument("--through-version", type=int, default=None,
                        help="apply only through this BP02 migration version")
    args = parser.parse_args()
    if not args.database_url:
        parser.error("DATABASE_URL or --database-url is required")
    if args.apply and args.verify:
        parser.error("--apply and --verify cannot be used together")
    if args.through_version is not None and not args.apply:
        parser.error("--through-version requires --apply")
    if not args.apply and not args.verify:
        print(json.dumps({
            "status": "dry_run_no_database_write",
            "migrations": [{key: value for key, value in row.items() if key != "path"} for row in migration_plan()],
            "independent_ledger": "sw_geo.bp02_schema_migration",
            "global_migration_ledger_touched": False,
        }, indent=2))
        return 0
    if not args.expected_database:
        parser.error("--expected-database is required with --apply or --verify")
    try:
        import psycopg  # Runtime dependency is needed only for actual database commands.
        with psycopg.connect(args.database_url, autocommit=True) as conn:
            if args.verify:
                result = verify_bp02(conn, args.expected_database)
            else:
                result = apply_bp02(conn, args.expected_database, args.allow_production,
                                    through_version=args.through_version)
        print(json.dumps(result, indent=2, sort_keys=True))
        return 0
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
