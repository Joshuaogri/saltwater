"""Read-only audit of Saltwater's production migration baseline.

This tool never applies SQL, changes migration rows, imports data, or updates grants.
It reports ledger checksums and explicitly leaves unledgered migrations UNVERIFIED.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path

import psycopg

from scripts.migrate import discover, ledger_rows

ROOT = Path(__file__).resolve().parents[1]
HISTORICAL_LEDGER_ALIASES = {
    102: {
        "ledger_name": "0102_player_command_authorization_lookup",
        "checksum_sha256": "cfd3fad84c3a5def430736427be8db07b56084be0e857232c84f3bf188abb288",
        "current_source": "db/migrations/0111_player_command_authorization_lookup.sql",
    }
}

CRITICAL_OBJECTS = {
    "0045": ["sw_runtime.schedule"],
    "0046": ["sw_runtime.event_work", "sw_runtime.event_work_attempt", "sw_runtime.event_work_prerequisite"],
    "0047": ["sw_runtime.checkpoint_manifest", "sw_runtime.event_claim_recovery"],
    "0048": ["sw_names.generation_batch", "sw_names.name_reservation", "sw_names.generation_batch_candidate"],
    "0049": ["sw_people.population_qualification_history", "sw_people.create_person", "sw_people.set_population_qualifications"],
    "0050": ["sw_people.person_residence", "sw_people.set_person_residence"],
    "0051": ["sw_geo.bp04_bp02_address_link", "sw_people.household", "sw_people.household_member"],
    "0052": ["sw_people.person_simulation_state"],
    "0053": ["sw_people.person_routine", "sw_people.person_movement_event"],
    "0054": ["sw_people.person_knowledge_item"],
    "0055": ["sw_people.person_attribute_claim"],
    "0056": ["sw_runtime.bp02_identity_map"],
    "0117": ["sw_people.maintain_population_counter"],
    "0118": ["sw_bp03.person", "sw_bp03.person_lifecycle", "sw_bp03.person_residence"],
    "0119": ["sw_bp03.person", "sw_bp03.person_residence", "sw_bp03.person_simulation_profile"],
    "0120": ["sw_bp03.set_population_qualifications", "sw_bp03.set_person_residence"],
    "0121": ["sw_bp03.create_household", "sw_bp03.add_household_member"],
    "0122": ["sw_bp03.record_person_movement", "sw_bp03.person_routine_current"],
    "0123": ["sw_bp03.acquire_person_knowledge", "sw_bp03.claim_person_attribute"],
    "0124": ["sw_bp03.create_person"],
    "0125": ["sw_names.guard_reservation"],
    "0126": ["sw_bp03.record_person_death"],
    "0127": ["sw_auth.principal", "sw_player.identity_binding", "sw_police.personnel"],
    "0128": ["sw_police.accept_recruit_intake", "sw_police.link_recruit_application_to_intake"],
    "0129": ["sw_bp03.person_lifecycle_event", "sw_bp03.person_population_state_at_tick"],
    "0130": ["sw_bp03.person_profile_event"],
    "0131": ["sw_bp03.person"],
}


def _checksum(value) -> str | None:
    if value is None:
        return None
    if isinstance(value, memoryview):
        value = value.tobytes()
    if isinstance(value, bytes):
        return value.hex()
    text = str(value).strip()
    return text[2:] if text.startswith("\\x") else text


def audit(database_url: str) -> dict:
    migrations = discover(ROOT / "db/migrations")
    with psycopg.connect(database_url) as conn:
        with conn.transaction():
            conn.execute("SET TRANSACTION READ ONLY")
            database = conn.execute("SELECT current_database()").fetchone()[0]
            exists = conn.execute(
                "SELECT to_regclass('sw_ops.schema_migration') IS NOT NULL"
            ).fetchone()[0]
            if not exists:
                raise RuntimeError("sw_ops.schema_migration is absent; baseline audit cannot proceed")
            rows = ledger_rows(conn)
            by_version = {m.version: m for m in migrations}
            ledger = []
            recorded = set()
            historical_alias_source_versions = set()
            for version, name, checksum, fingerprint in rows:
                recorded.add(version)
                source = by_version.get(version)
                source_checksum = source.checksum if source else None
                stored_checksum = _checksum(checksum)
                historical = HISTORICAL_LEDGER_ALIASES.get(version)
                if historical and name == historical["ledger_name"] and stored_checksum == historical["checksum_sha256"]:
                    source_filename = historical["current_source"] + " (historical version-0102 alias)"
                    source_checksum = None
                    checksum_status = "HISTORICAL_ALIAS_CHECKSUM_MATCH"
                    historical_alias_source_versions.add(
                        int(historical["current_source"].split("/")[-1][:4])
                    )
                else:
                    source_filename = source.filename if source else None
                    checksum_status = (
                        "EXACT_MATCH" if source_checksum and stored_checksum == source_checksum
                        else "MISMATCH_OR_SOURCE_MISSING"
                    )
                ledger.append({
                    "version": version,
                    "ledger_name": name,
                    "source_filename": source_filename,
                    "stored_checksum_sha256": stored_checksum,
                    "source_checksum_sha256": source_checksum,
                    "checksum_status": checksum_status,
                    "schema_fingerprint_sha256": _checksum(fingerprint),
                })
            unledgered = []
            for migration in migrations:
                if migration.version in historical_alias_source_versions:
                    unledgered.append({
                        "version": migration.version,
                        "filename": migration.filename,
                        "status": "HISTORICAL_ALIAS_ALREADY_RECORDED_AT_OLD_VERSION",
                        "instruction": "Do not replay this SQL; the exact historical body is already represented by its legacy ledger row."
                    })
                elif migration.version in recorded:
                    alias = HISTORICAL_LEDGER_ALIASES.get(migration.version)
                    if alias and alias["ledger_name"] != migration.name:
                        unledgered.append({
                            "version": migration.version,
                            "filename": migration.filename,
                            "status": "CURRENT_SOURCE_VERSION_COLLIDES_WITH_HISTORICAL_LEDGER_ALIAS",
                            "instruction": "This current migration is not the migration recorded at this version; resolve the version collision through a reviewed forward-only baseline."
                        })
                else:
                    unledgered.append({
                        "version": migration.version,
                        "filename": migration.filename,
                        "status": "UNVERIFIED_NOT_STAMPED",
                        "instruction": "Do not infer application from object names; compare complete live definitions first."
                    })
            objects = {}
            for version, names in CRITICAL_OBJECTS.items():
                objects[version] = {}
                for name in names:
                    present = conn.execute(
                        "SELECT to_regclass(%s) IS NOT NULL", (name,)
                    ).fetchone()[0]
                    if not present:
                        schema, object_name = name.split(".", 1)
                        present = conn.execute("""
                          SELECT EXISTS(
                            SELECT 1 FROM pg_proc p
                            JOIN pg_namespace n ON n.oid=p.pronamespace
                            WHERE n.nspname=%s AND p.proname=%s
                          )
                        """, (schema, object_name)).fetchone()[0]
                    objects[version][name] = bool(present)
            counts = {}
            for key, relation in {
                "people": "sw_people.person",
                "population_state": "sw_people.population_state",
                "person_residences": "sw_people.person_residence",
                "legacy_population_history": "sw_people.population_history",
                "legacy_profile_history": "sw_people.profile_history",
                "legacy_residence": "sw_people.residence",
                "canonical_people": "sw_bp03.person",
                "canonical_residences": "sw_bp03.person_residence",
                "canonical_lifecycle_events": "sw_bp03.person_lifecycle_event",
                "canonical_profile_events": "sw_bp03.person_profile_event",
                "canonical_population_counter": "sw_bp03.population_counter",
                "name_reservations": "sw_names.name_reservation",
                "bp02_addresses": "sw_geo.bp02_address",
                "bp02_parcels": "sw_geo.bp02_parcel",
                "bp04_import_datasets": "sw_property.import_dataset",
                "bp04_import_releases": "sw_property.import_release",
            }.items():
                if conn.execute("SELECT to_regclass(%s) IS NOT NULL", (relation,)).fetchone()[0]:
                    counts[key] = int(conn.execute(f"SELECT count(*) FROM {relation}").fetchone()[0])
                else:
                    counts[key] = None
            legacy_schema_present = conn.execute(
                "SELECT to_regnamespace('sw_people') IS NOT NULL"
            ).fetchone()[0]
            population_cap = {
                "world_config_limit": conn.execute(
                    "SELECT living_population_limit FROM sw_core.world_config WHERE world_id=1"
                ).fetchone()[0],
                "world_config_cap_constraint_present": bool(conn.execute("""
                    SELECT EXISTS(
                      SELECT 1 FROM pg_constraint
                      WHERE conrelid='sw_core.world_config'::regclass
                        AND conname='world_config_living_population_limit_check'
                    )
                """).fetchone()[0]),
                "legacy_counter_hard_cap_check": bool(conn.execute("""
                    SELECT EXISTS(
                      SELECT 1 FROM pg_constraint
                      WHERE conrelid=to_regclass('sw_people.population_counter')
                        AND contype='c' AND pg_get_constraintdef(oid) ILIKE '%10000%'
                    )
                """).fetchone()[0]),
                "legacy_cap_trigger_present": bool(conn.execute("""
                    SELECT EXISTS(
                      SELECT 1 FROM pg_trigger
                      WHERE tgrelid=to_regclass('sw_people.population_state')
                        AND tgname='population_cap_guard' AND NOT tgisinternal
                    )
                """).fetchone()[0]),
                "legacy_cap_function_present": bool(conn.execute(
                    "SELECT to_regprocedure('sw_people.enforce_population_cap()') IS NOT NULL"
                ).fetchone()[0]),
                "canonical_counter_hard_cap_check": bool(conn.execute("""
                    SELECT EXISTS(
                      SELECT 1 FROM pg_constraint
                      WHERE conrelid=to_regclass('sw_bp03.population_counter')
                        AND contype='c' AND pg_get_constraintdef(oid) ILIKE '%10000%'
                    )
                """).fetchone()[0]),
            }
            runtime = None
            if conn.execute("SELECT to_regclass('sw_runtime.state') IS NOT NULL").fetchone()[0]:
                runtime = conn.execute("""
                  SELECT state,player_present,bootstrap_open,world_tick
                  FROM sw_runtime.state WHERE singleton=1
                """).fetchone()
                runtime = list(runtime) if runtime else None
            return {
                "database": database,
                "mode": "READ_ONLY",
                "main_migration_file_count": len(migrations),
                "main_ledger_entry_count": len(ledger),
                "main_ledger": ledger,
                "unledgered_migrations": unledgered,
                "critical_object_presence": objects,
                "record_counts": counts,
                "legacy_schema_present": bool(legacy_schema_present),
                "population_cap": population_cap,
                "runtime_state": runtime,
                "automatic_baseline_adoption": False,
                "production_write_performed": False,
                "interpretation": (
                    "Only exact ledger/file checksum matches are confirmed by this report. "
                    "Unledgered migrations remain unverified even when some related objects exist. "
                    "No migration rows are fabricated or adopted."
                ),
            }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database-url", default=os.environ.get("DATABASE_URL"))
    args = parser.parse_args()
    if not args.database_url:
        parser.error("DATABASE_URL or --database-url is required")
    print(json.dumps(audit(args.database_url), indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
