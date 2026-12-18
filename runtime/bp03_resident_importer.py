"""Atomic, replay-safe BP03 opening resident importer.

Default mode is read-only preflight. Writes are allowed on saltwater_test, or on the
single pinned validation branch with --allow-validation. Production writes require
both explicit production opt-in flags and the pinned production branch.
No household membership or occupancy is inferred from dwelling allocation.
"""
from __future__ import annotations

import argparse
import gzip
import json
import os
from pathlib import Path

import psycopg

from runtime.opening_resident_dwelling_allocation import PROPERTY_PATH, build_opening_resident_dwelling_allocation
from runtime.bp03_resident_source_crosswalk import stable_id

ROOT = Path(__file__).resolve().parents[1]
CANDIDATE_PATH = ROOT / "data/people/saltwater-opening-civilian-resident-seed-v1.json.gz"
EXPECTED = 9000
PRODUCTION_PROJECT_ID = "misty-breeze-20463094"
PRODUCTION_BRANCH_ID = "br-still-cloud-bdvaw8u4"
VALIDATION_BRANCH_ID = "br-bitter-voice-bd4u05e4"
ACTOR = "BP03-opening-world-importer"
REASON = "Opening-world civilian identity and permanent address seed; no household composition inferred"
RESIDENCE_PREFIX = "SW-BP03:OPENING-RESIDENCE:"


def load_sources() -> tuple[dict, dict, bytes, bytes]:
    candidate_bytes = CANDIDATE_PATH.read_bytes()
    property_bytes = PROPERTY_PATH.read_bytes()
    allocation = build_opening_resident_dwelling_allocation()
    candidates = json.loads(gzip.decompress(candidate_bytes))
    if candidates.get("dataset_id") != "SW-OPENING-CIVILIAN-RESIDENT-SEED-V1":
        raise ValueError("unexpected BP03 civilian candidate dataset")
    if candidates.get("candidate_count") != EXPECTED or len(candidates.get("records", [])) != EXPECTED:
        raise ValueError("exactly 9,000 BP03 civilian candidates are required")
    if candidates.get("production_import_authorized") is not False:
        raise ValueError("source authority flag changed; do not rewrite it in the importer")
    if allocation.get("candidate_count") != EXPECTED or len(allocation.get("records", [])) != EXPECTED:
        raise ValueError("exactly 9,000 BP03 dwelling allocations are required")
    if allocation.get("production_seed_authorized") is not False:
        raise ValueError("source allocation authority flag changed unexpectedly")
    by_candidate = {r["candidate_ref"]: r for r in candidates["records"]}
    if len(by_candidate) != EXPECTED:
        raise ValueError("candidate references are not unique")
    for row in allocation["records"]:
        candidate = by_candidate.get(row["candidate_ref"])
        if candidate is None or candidate["source_ref"] != row["person_source_ref"]:
            raise ValueError(f"{row['allocation_ref']}: candidate identity crosswalk mismatch")
        if candidate["display_name"] != row["display_name"]:
            raise ValueError(f"{row['allocation_ref']}: candidate display name mismatch")
        if row["bp02_address_source_id"] != stable_id("SWA", row["bp04_address_id"]):
            raise ValueError(f"{row['allocation_ref']}: BP04/BP02 address identity hash mismatch")
        if row["bp02_parcel_source_id"] != stable_id("SWP", row["source_candidate_parcel_id"]):
            raise ValueError(f"{row['allocation_ref']}: BP04/BP02 parcel identity hash mismatch")
    return candidates, allocation, candidate_bytes, property_bytes


def stage_expected(conn, candidates: dict, allocation: dict) -> None:
    conn.execute("""
        CREATE TEMP TABLE bp03_opening_expected(
          allocation_ref text PRIMARY KEY,
          candidate_ref text NOT NULL UNIQUE,
          person_source_ref text NOT NULL UNIQUE,
          given_name text NOT NULL,
          middle_name text,
          family_name text NOT NULL,
          display_name text NOT NULL,
          unit_id text NOT NULL UNIQUE,
          bp04_address_id text NOT NULL,
          source_candidate_parcel_id text NOT NULL,
          bp04_address_source_ref text NOT NULL,
          bp02_address_source_id text NOT NULL,
          bp02_parcel_source_id text NOT NULL,
          neighbourhood_id text NOT NULL
        ) ON COMMIT DROP
    """)
    candidates_by_ref = {r["candidate_ref"]: r for r in candidates["records"]}
    rows = []
    for a in allocation["records"]:
        c = candidates_by_ref[a["candidate_ref"]]
        rows.append((
            a["allocation_ref"], a["candidate_ref"], c["source_ref"],
            c["given_name"], c.get("middle_name"), c["family_name"], c["display_name"],
            a["unit_id"], a["bp04_address_id"], a["source_candidate_parcel_id"],
            a["bp04_address_source_ref"], a["bp02_address_source_id"],
            a["bp02_parcel_source_id"], a["neighbourhood_id"],
        ))
    with conn.cursor() as cur:
        cur.executemany("""
          INSERT INTO bp03_opening_expected VALUES
          (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)
        """, rows)
    if conn.execute("SELECT count(*) FROM bp03_opening_expected").fetchone()[0] != EXPECTED:
        raise RuntimeError("BP03 expected source staging did not reconcile to 9,000")


def validate_database_crosswalk(conn, production: bool) -> dict:
    release = conn.execute("""
      SELECT gameplay_release_accepted,production_seed_approved,package_sha256
      FROM sw_geo.bp02_release
      WHERE release_id='SW-BP02-OPERATIONAL-GEOGRAPHY-V1'
    """).fetchone()
    if release is None or release[0] is not True:
        raise RuntimeError("accepted BP02 operational geography release is missing")
    if production and release[1] is not True:
        raise PermissionError("BP02 release does not authorise production seeding")
    mismatches = conn.execute("""
      SELECT count(*)
      FROM bp03_opening_expected e
      LEFT JOIN sw_geo.bp02_address a
        ON a.source_id=e.bp02_address_source_id
       AND a.parcel_source_id=e.bp02_parcel_source_id
       AND a.operational_status='ACTIVE_IN_GAME'
       AND a.record->>'source_address_id'=e.bp04_address_id
       AND a.record->>'source_candidate_parcel_id'=e.source_candidate_parcel_id
       AND a.record->'source_address_attributes'->>'source_ref'=e.bp04_address_source_ref
      LEFT JOIN sw_geo.bp02_parcel p
        ON p.source_id=e.bp02_parcel_source_id
       AND p.operational_status='ACTIVE_IN_GAME'
       AND p.record->>'source_candidate_parcel_id'=e.source_candidate_parcel_id
      WHERE a.source_id IS NULL OR p.source_id IS NULL
    """).fetchone()[0]
    if mismatches:
        examples = conn.execute("""
          SELECT e.allocation_ref,e.bp04_address_id,e.bp02_address_source_id,
                 e.bp02_parcel_source_id
          FROM bp03_opening_expected e
          LEFT JOIN sw_geo.bp02_address a
            ON a.source_id=e.bp02_address_source_id
           AND a.parcel_source_id=e.bp02_parcel_source_id
           AND a.operational_status='ACTIVE_IN_GAME'
       AND a.record->>'source_address_id'=e.bp04_address_id
       AND a.record->>'source_candidate_parcel_id'=e.source_candidate_parcel_id
       AND a.record->'source_address_attributes'->>'source_ref'=e.bp04_address_source_ref
          LEFT JOIN sw_geo.bp02_parcel p
            ON p.source_id=e.bp02_parcel_source_id
           AND p.operational_status='ACTIVE_IN_GAME'
       AND p.record->>'source_candidate_parcel_id'=e.source_candidate_parcel_id
          WHERE a.source_id IS NULL OR p.source_id IS NULL
          ORDER BY e.allocation_ref LIMIT 10
        """).fetchall()
        raise RuntimeError(f"{mismatches} of 9,000 BP04/BP02 address-parcel links are invalid: {examples!r}")
    return {
        "bp02_release_package_sha256": release[2],
        "bp02_production_seed_approved": release[1],
        "allocation_rows_crosschecked": EXPECTED,
        "active_bp02_address_parcel_links": EXPECTED,
    }


def persistent_database_size_bytes(conn) -> int:
    """Measure persistent user relations only; exclude transaction-local staging tables."""
    return int(conn.execute("""
      SELECT COALESCE(sum(pg_total_relation_size(c.oid)),0)
      FROM pg_class c
      JOIN pg_namespace n ON n.oid=c.relnamespace
      WHERE c.relkind IN ('r','m','S')
        AND n.nspname NOT IN ('pg_catalog','information_schema')
        AND n.nspname NOT LIKE 'pg_toast%'
        AND n.nspname NOT LIKE 'pg_temp_%'
    """).fetchone()[0])


def validate_name_preflight(conn, candidates: dict) -> dict:
    """Read-only SW-UNS conflict check using the same 0.90 fuzzy threshold as reservation guards."""
    names = [r["display_name"] for r in candidates["records"]]
    conn.execute("SET LOCAL pg_trgm.similarity_threshold='0.90'")
    conn.execute("""
      CREATE TEMP TABLE bp03_candidate_name_stage(
        display_name text NOT NULL,
        normalized_key text NOT NULL
      ) ON COMMIT DROP
    """)
    conn.execute("""
      CREATE INDEX bp03_candidate_name_stage_trgm_idx
      ON bp03_candidate_name_stage USING gin(normalized_key sw_names.gin_trgm_ops)
    """)
    with conn.cursor() as cur:
        cur.executemany("""
          INSERT INTO bp03_candidate_name_stage(display_name,normalized_key)
          VALUES (%s,sw_names.normalize_name(%s))
        """, [(name,name) for name in names])
    duplicate_groups = conn.execute("""
      SELECT count(*) FROM (
        SELECT normalized_key FROM bp03_candidate_name_stage
        GROUP BY normalized_key HAVING count(*)>1
      ) duplicates
    """).fetchone()[0]
    exact_conflicts = conn.execute("""
      SELECT count(DISTINCT c.normalized_key)
      FROM bp03_candidate_name_stage c
      JOIN sw_names.name_reservation r ON r.normalized_key=c.normalized_key
    """).fetchone()[0]
    fuzzy_conflicts = conn.execute("""
      SELECT count(DISTINCT c.normalized_key)
      FROM bp03_candidate_name_stage c
      JOIN sw_names.name_reservation r
        ON r.normalized_key OPERATOR(sw_names.%) c.normalized_key
       AND r.normalized_key<>c.normalized_key
    """).fetchone()[0]
    internal_fuzzy = conn.execute("""
      SELECT count(*) FROM (
        SELECT a.normalized_key
        FROM bp03_candidate_name_stage a
        JOIN bp03_candidate_name_stage b
          ON b.normalized_key OPERATOR(sw_names.%) a.normalized_key
         AND a.normalized_key<b.normalized_key
        GROUP BY a.normalized_key
      ) collisions
    """).fetchone()[0]
    if duplicate_groups or exact_conflicts or fuzzy_conflicts or internal_fuzzy:
        samples = conn.execute("""
          SELECT DISTINCT c.display_name,r.display_name AS existing_name
          FROM bp03_candidate_name_stage c
          JOIN sw_names.name_reservation r
            ON r.normalized_key=c.normalized_key
            OR (r.normalized_key OPERATOR(sw_names.%) c.normalized_key
                AND r.normalized_key<>c.normalized_key)
          ORDER BY c.display_name LIMIT 10
        """).fetchall()
        raise RuntimeError(
            "SW-UNS read-only preflight found name collisions: "
            f"duplicate_groups={duplicate_groups}, exact_existing={exact_conflicts}, "
            f"fuzzy_existing={fuzzy_conflicts}, internal_fuzzy={internal_fuzzy}, "
            f"samples={samples!r}"
        )
    return {
        "candidate_names": len(names),
        "existing_registry_reservations": int(conn.execute(
            "SELECT count(*) FROM sw_names.name_reservation"
        ).fetchone()[0]),
        "duplicate_normalized_name_groups": int(duplicate_groups),
        "exact_existing_name_conflicts": int(exact_conflicts),
        "fuzzy_existing_name_conflicts": int(fuzzy_conflicts),
        "internal_fuzzy_name_conflicts": int(internal_fuzzy),
        "similarity_threshold": "0.90",
    }


def validate_runtime_and_population(conn, additional_residents: int) -> tuple[int, int, int]:
    """Accept a stopped or ready bootstrap world at tick zero with no player, or an
    already-running player-present world. Runtime state is never changed; the
    residence functions use the current committed tick.
    """
    runtime = conn.execute("""
      SELECT state,player_present,world_tick,bootstrap_open
      FROM sw_runtime.state WHERE singleton=1
    """).fetchone()
    bootstrap_ready = (
        runtime is not None
        and runtime[0] in (0, 1)
        and runtime[1] is False
        and int(runtime[2]) == 0
        and runtime[3] is True
    )
    live_ready = (
        runtime is not None
        and runtime[0] == 2
        and runtime[1] is True
        and runtime[3] is False
    )
    if not (bootstrap_ready or live_ready):
        raise RuntimeError(
            "resident import requires a stopped/ready tick-zero bootstrap "
            "world with no player or a running player-present world; runtime state is never changed: "
            f"{runtime!r}"
        )
    current = conn.execute("""
      SELECT living_included FROM sw_bp03.population_counter WHERE singleton=true
    """).fetchone()
    if current is None:
        raise RuntimeError("canonical population counter is missing")
    before = int(current[0])
    return before, before + additional_residents, int(runtime[2])


def existing_import_state(conn, batch_hash: bytes) -> tuple[int, int, int | None]:
    people = conn.execute("""
      SELECT count(*) FROM sw_bp03.person p
      JOIN bp03_opening_expected e ON e.person_source_ref=p.source_ref
    """).fetchone()[0]
    residences = conn.execute("""
      SELECT count(*) FROM sw_bp03.person_residence r
      JOIN bp03_opening_expected e
        ON r.source_ref=%s||e.allocation_ref
    """, (RESIDENCE_PREFIX,)).fetchone()[0]
    batch = conn.execute("""
      SELECT batch_id FROM sw_names.generation_batch WHERE manifest_sha256=%s
    """, (batch_hash,)).fetchone()
    return int(people), int(residences), int(batch[0]) if batch else None


def verify_complete_import(conn, batch_id: int) -> dict:
    result = conn.execute("""
      SELECT count(*),
             count(DISTINCT p.person_id),
             count(DISTINCT r.residence_id),
             count(*) FILTER (WHERE ps.usual_resident),
             count(*) FILTER (WHERE r.residence_kind='permanent' AND r.residence_status='current'),
             count(*) FILTER (WHERE nr.reservation_id IS NOT NULL
               AND nr.generation_batch_id=%s
               AND sw_names.latest_status(nr.reservation_id)='active')
      FROM bp03_opening_expected e
      JOIN sw_bp03.person p ON p.source_ref=e.person_source_ref
        AND p.given_name=e.given_name
        AND p.middle_name IS NOT DISTINCT FROM e.middle_name
        AND p.family_name=e.family_name
      JOIN sw_bp03.person_lifecycle pl ON pl.person_id=p.person_id
      AND pl.life_status=1
      JOIN sw_bp03.person_qualification ps ON ps.person_id=p.person_id
      JOIN sw_bp03.person_residence r ON r.person_id=p.person_id
        AND r.source_ref=%s||e.allocation_ref
        AND r.address_source_id=e.bp02_address_source_id
      LEFT JOIN sw_names.name_reservation nr ON nr.entity_type='PERSON'
        AND nr.entity_id=p.person_id AND nr.name_form='canonical'
        AND nr.normalized_key=sw_names.normalize_name(e.display_name)
      WHERE true
    """, (batch_id, RESIDENCE_PREFIX)).fetchone()
    expected = (EXPECTED, EXPECTED, EXPECTED, EXPECTED, EXPECTED, EXPECTED)
    if tuple(result) != expected:
        raise RuntimeError(f"BP03 full import reconciliation failed: actual={tuple(result)!r}, expected={expected!r}")
    return {
        "people": result[0],
        "distinct_people": result[1],
        "distinct_residence_records": result[2],
        "usual_residents": result[3],
        "current_permanent_residences": result[4],
        "active_name_reservations_in_generation_batch": result[5],
    }


def run(database_url: str, expected_database: str, apply: bool, allow_production: bool,
        confirm_production: bool, allow_validation: bool = False) -> dict:
    validation = expected_database == "neondb" and allow_validation
    production = expected_database == "neondb" and not validation
    if production and apply and not (allow_production and confirm_production):
        raise PermissionError("production writes require both --allow-production and --confirm-production-import")
    if expected_database == "neondb" and not (validation or production):
        raise PermissionError("neondb requires explicit validation or production mode")
    if expected_database not in ("saltwater_test", "neondb"):
        raise PermissionError("only saltwater_test or the explicitly pinned Neon branch is permitted")
    candidates, allocation, candidate_bytes, property_bytes = load_sources()
    batch_hash = bytes.fromhex(allocation["manifest_sha256"])
    with psycopg.connect(database_url) as conn:
        with conn.transaction():
            conn.execute("SET TRANSACTION ISOLATION LEVEL SERIALIZABLE")
            # Preflight uses transaction-local temporary staging tables. The dedicated
            # production role has TEMP and SELECT only; persistent writes remain denied
            # by PostgreSQL privileges rather than a transaction-wide READ ONLY flag.
            identity = conn.execute("""
              SELECT current_database(),
                     current_setting('neon.project_id',true),
                     current_setting('neon.branch_id',true)
            """).fetchone()
            dbname, project_id, branch_id = identity
            if dbname != expected_database:
                raise PermissionError(f"expected database {expected_database!r}, connected to {dbname!r}")
            if validation and (project_id != PRODUCTION_PROJECT_ID or branch_id != VALIDATION_BRANCH_ID):
                raise PermissionError(
                    "validation import target mismatch: "
                    f"expected isolated Neon project/branch {PRODUCTION_PROJECT_ID}/{VALIDATION_BRANCH_ID}, "
                    f"connected to {project_id}/{branch_id}"
                )
            if production and (project_id != PRODUCTION_PROJECT_ID or branch_id != PRODUCTION_BRANCH_ID):
                raise PermissionError(
                    "production import target mismatch: "
                    f"expected Neon project/branch {PRODUCTION_PROJECT_ID}/{PRODUCTION_BRANCH_ID}, "
                    f"connected to {project_id}/{branch_id}"
                )
            database_size_before = persistent_database_size_bytes(conn)
            stage_expected(conn, candidates, allocation)
            crosswalk = validate_database_crosswalk(conn, production)
            people, residences, batch_id = existing_import_state(conn, batch_hash)
            if people not in (0, EXPECTED) or residences not in (0, EXPECTED):
                raise RuntimeError(f"partial prior import is unsafe: people={people}, residences={residences}")
            if (people == 0) != (residences == 0):
                raise RuntimeError("person and residence replay states do not match")
            additional_residents = 0 if people == EXPECTED else EXPECTED
            before, projected, runtime_tick = validate_runtime_and_population(conn, additional_residents)
            population_limit_row = conn.execute("""
              SELECT living_population_limit FROM sw_core.world_config WHERE world_id=1
            """).fetchone()
            if population_limit_row is None:
                raise RuntimeError("canonical world population-limit record is missing")
            population_limit = (
                int(population_limit_row[0]) if population_limit_row[0] is not None else None
            )
            if population_limit is not None and projected > population_limit:
                raise RuntimeError(
                    f"opening population would exceed the configured limit: {projected} > {population_limit}"
                )
            name_preflight = None
            if people == 0:
                name_preflight = validate_name_preflight(conn, candidates)
            base = {
                "database": dbname,
                "neon_project_id": project_id,
                "neon_branch_id": branch_id,
                "mode": "apply" if apply else "preflight_only",
                "source_candidate_count": EXPECTED,
                "allocation_manifest_sha256": allocation["manifest_sha256"],
                "candidate_source_bytes": len(candidate_bytes),
                "candidate_source_mb": round(len(candidate_bytes) / 1_000_000, 3),
                "property_world_source_bytes": len(property_bytes),
                "property_world_source_mb": round(len(property_bytes) / 1_000_000, 3),
                "total_source_bytes": len(candidate_bytes) + len(property_bytes),
                "total_source_mb": round((len(candidate_bytes) + len(property_bytes)) / 1_000_000, 3),
                "persistent_database_size_before_bytes": database_size_before,
                "persistent_database_size_before_mb": round(database_size_before / 1_000_000, 3),
                "crosswalk": crosswalk,
                "name_preflight": name_preflight,
                "population_before": before,
                "population_after": projected,
                "population_limit": population_limit,
                "runtime_tick_preserved": runtime_tick,
            }
            if not apply:
                return {**base, "status": "PREFLIGHT_PASS_NO_CANONICAL_WRITES"}
            if people == EXPECTED:
                if batch_id is None:
                    raise RuntimeError("existing people have no matching immutable SW-UNS generation batch")
                verified = verify_complete_import(conn, batch_id)
                database_size_after = persistent_database_size_bytes(conn)
                return {**base, "status": "ALREADY_IMPORTED_EXACTLY", "batch_id": batch_id,
                        "persistent_database_size_after_bytes": database_size_after,
                        "persistent_database_size_after_mb": round(database_size_after / 1_000_000, 3),
                        "persistent_database_growth_mb": round((database_size_after - database_size_before) / 1_000_000, 3),
                        **verified}

            batch_id = conn.execute("""
              SELECT sw_names.record_generation_batch(
                'PERSON',1::smallint,1::smallint,'SW-OPENING-CIVILIAN-RESIDENT-SEED-V1',
                9000::bigint,%s,9000,'SW-BP03:OPENING-RESIDENTS:V1',%s,%s
              )
            """, (batch_hash, ACTOR, REASON)).fetchone()[0]
            names = [r["display_name"] for r in candidates["records"]]
            conn.execute("SET LOCAL pg_trgm.similarity_threshold='0.90'")
            preflighted = conn.execute(
                "SELECT sw_names.preflight_generation_batch(%s,%s::text[])",
                (batch_id, names),
            ).fetchone()[0]
            if preflighted != EXPECTED:
                raise RuntimeError(f"SW-UNS preflight returned {preflighted}, expected {EXPECTED}")
            conn.execute("SELECT set_config('sw_names.generation_batch_id',%s,true)", (str(batch_id),))

            # Run the canonical domain functions inside PostgreSQL. This keeps all
            # event, name-reservation, population and residence side effects while
            # avoiding 18,000 sequential client/database round trips.
            conn.execute("""
              DO $bp03_opening_import$
              DECLARE
                allocation_row record;
                created_person_id integer;
              BEGIN
                FOR allocation_row IN
                  SELECT given_name,middle_name,family_name,person_source_ref,
                         bp02_address_source_id,allocation_ref
                  FROM bp03_opening_expected
                  ORDER BY allocation_ref
                LOOP
                  created_person_id := sw_bp03.create_person(
                    allocation_row.given_name,
                    allocation_row.family_name,
                    allocation_row.person_source_ref,
                    'BP03-opening-world-importer',
                    'Opening-world civilian identity and permanent address seed; no household composition inferred',
                    allocation_row.middle_name
                  );
                  PERFORM sw_bp03.set_person_residence(
                    created_person_id,
                    allocation_row.bp02_address_source_id,
                    'permanent',
                    'SW-BP03:OPENING-RESIDENCE:' || allocation_row.allocation_ref,
                    'BP03-opening-world-importer',
                    'Opening-world civilian identity and permanent address seed; no household composition inferred'
                  );
                END LOOP;
              END
              $bp03_opening_import$
            """)

            verified = verify_complete_import(conn, batch_id)
            after = conn.execute("""
              SELECT living_included FROM sw_bp03.population_counter WHERE singleton=true
            """).fetchone()[0]
            if int(after) != before + EXPECTED:
                raise RuntimeError(f"population counter did not increase by exactly 9,000: {before} -> {after}")
            database_size_after = persistent_database_size_bytes(conn)
            return {**base, "status": "IMPORTED_ATOMICALLY", "batch_id": batch_id,
                    "population_after": int(after),
                    "persistent_database_size_after_bytes": database_size_after,
                    "persistent_database_size_after_mb": round(database_size_after / 1_000_000, 3),
                    "persistent_database_growth_mb": round((database_size_after - database_size_before) / 1_000_000, 3),
                    **verified}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database-url", default=os.environ.get("DATABASE_URL"))
    parser.add_argument("--expected-database", required=True)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-production", action="store_true")
    parser.add_argument("--confirm-production-import", action="store_true")
    parser.add_argument("--allow-validation", action="store_true", help="permit writes only to the pinned isolated BP03 validation branch")
    args = parser.parse_args()
    if not args.database_url:
        parser.error("DATABASE_URL or --database-url is required")
    result = run(args.database_url,args.expected_database,args.apply,
                 args.allow_production,args.confirm_production_import,args.allow_validation)
    print(json.dumps(result,indent=2,sort_keys=True))


if __name__ == "__main__":
    main()
