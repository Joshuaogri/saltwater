"""Import the compact BP04 business identity and operating-schedule bridge from verified archives."""
from __future__ import annotations
import argparse, gzip, hashlib, json
from datetime import time
from typing import Any
import psycopg

DATASETS = ("SW-BUSINESS-REGISTRY-V1", "SW-BUSINESS-OPERATIONS-V1")

def _load(conn, dataset_id: str):
    row = conn.execute("""
      SELECT a.compressed_payload, a.source_sha256, d.release_id
      FROM sw_property.import_dataset d
      JOIN sw_property.import_release r USING (release_id)
      JOIN sw_property.source_dataset_archive a ON a.source_sha256=d.source_sha256
      WHERE d.dataset_id=%s
      ORDER BY r.imported_at DESC, d.release_id DESC LIMIT 1
    """, (dataset_id,)).fetchone()
    if row is None: raise RuntimeError(f"Missing archived dataset {dataset_id}")
    payload, digest, release_id = bytes(row[0]), str(row[1]).strip(), row[2]
    if hashlib.sha256(payload).hexdigest() != digest:
        raise RuntimeError(f"Archive SHA-256 mismatch: {dataset_id}")
    doc = json.loads(gzip.decompress(payload))
    if doc.get("metadata", {}).get("dataset_id") != dataset_id or doc.get("storage_format") != "textual_json_columnar_v1":
        raise RuntimeError(f"Archive metadata mismatch: {dataset_id}")
    return doc, digest, release_id

def _rows(doc: dict, collection: str) -> list[dict[str, Any]]:
    item = doc.get("tables", {}).get(collection)
    if not isinstance(item, dict): raise RuntimeError(f"Missing collection {collection}")
    cols, rows = item.get("columns"), item.get("rows")
    if not isinstance(cols, list) or not isinstance(rows, list): raise RuntimeError(f"Malformed collection {collection}")
    out=[]
    for i, values in enumerate(rows):
        if len(values) != len(cols): raise RuntimeError(f"Malformed {collection}[{i}]")
        out.append(dict(zip(cols, values)))
    return out

def _clock(v):
    if v is None or isinstance(v, time): return v
    return time.fromisoformat(str(v))

def _insert_many(conn, sql: str, rows: list[tuple]) -> None:
    with conn.cursor() as cur:
        cur.executemany(sql, rows)

def import_bridge(conn, expected_registry_sha256: str | None = None, expected_operations_sha256: str | None = None) -> dict:
    with conn.transaction():
        conn.execute("SET LOCAL ROLE sw_property_owner")
        registry, registry_sha, registry_release = _load(conn, DATASETS[0])
        operations, operations_sha, operations_release = _load(conn, DATASETS[1])
        if registry_release != operations_release:
            raise RuntimeError("Registry and operations archives must belong to the same accepted release")
        if expected_registry_sha256 and registry_sha != expected_registry_sha256:
            raise RuntimeError("Registry archive SHA-256 differs from the approved BP04 runtime package")
        if expected_operations_sha256 and operations_sha != expected_operations_sha256:
            raise RuntimeError("Operations archive SHA-256 differs from the approved BP04 runtime package")
        businesses = _rows(registry, "businesses")
        establishments = _rows(registry, "establishments")
        profiles = _rows(operations, "weekly_profiles")
        schedules = _rows(operations, "daily_schedules")
        business_ids = {r["business_id"] for r in businesses}
        pairs = [(r["business_id"], r["establishment_id"]) for r in establishments]
        if len(pairs) != len(set(pairs)) or len({e for _,e in pairs}) != len(pairs):
            raise RuntimeError("Registry establishment identities are not unique")
        if any(b not in business_ids for b,_ in pairs):
            raise RuntimeError("An establishment references a missing business identity")
        pairset=set(pairs)
        if (len(businesses),len(pairs),len(profiles),len(schedules)) != (10000,10000,10000,70000):
            raise RuntimeError(f"Unexpected approved BP04 bridge cardinality: businesses={len(businesses)}, identities={len(pairs)}, weekly={len(profiles)}, daily={len(schedules)}")
        if any((r["business_id"],r["establishment_id"]) not in pairset for r in profiles+schedules):
            raise RuntimeError("A schedule references an unregistered business-establishment pair")
        if len({r["business_id"] for r in profiles}) != len(profiles):
            raise RuntimeError("Weekly profiles contain duplicate business identities")
        if len({(r["business_id"],r["day_number"]) for r in schedules}) != len(schedules):
            raise RuntimeError("Daily schedules contain duplicate business/day identities")
        _insert_many(conn,"""
          INSERT INTO sw_property.business_operational_identity
          (business_id,establishment_id,source_release_id,registry_source_sha256,operations_source_sha256)
          VALUES (%s,%s,%s,%s,%s) ON CONFLICT DO NOTHING
        """, [(b,e,registry_release,registry_sha,operations_sha) for b,e in pairs])
        _insert_many(conn,"""
          INSERT INTO sw_property.business_weekly_profile
          (business_id,establishment_id,weekly_open_days,weekly_closed_days,has_continuous_service,
           has_appointment_service,valid_from_tick,source_dataset,source_archive_sha256,source_release_id)
          VALUES (%s,%s,%s,%s,%s,%s,%s,'SW-BUSINESS-OPERATIONS-V1',%s,%s)
          ON CONFLICT (business_id) DO NOTHING
        """, [(r["business_id"],r["establishment_id"],r["weekly_open_days"],r["weekly_closed_days"],
               r["has_continuous_service"],r["has_appointment_service"],r["valid_from_tick"],
               operations_sha,operations_release) for r in profiles])
        _insert_many(conn,"""
          INSERT INTO sw_property.business_daily_schedule
          (business_schedule_id,business_id,establishment_id,day_of_week,day_number,operating_status,
           is_open_to_customers,customer_open_time,customer_close_time,service_window,staff_shift_pattern,
           delivery_window_start,delivery_window_end,emergency_contact_route,valid_from_tick,valid_to_tick,
           source_generator,source_dataset,source_archive_sha256,source_release_id)
          VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,'SW-BUSINESS-OPERATIONS-V1',%s,%s)
          ON CONFLICT (business_schedule_id) DO NOTHING
        """, [(r["business_schedule_id"],r["business_id"],r["establishment_id"],r["day_of_week"],r["day_number"],
               r["operating_status"],r["is_open_to_customers"],_clock(r.get("customer_open_time")),
               _clock(r.get("customer_close_time")),r["service_window"],r["staff_shift_pattern"],
               _clock(r.get("delivery_window_start")),_clock(r.get("delivery_window_end")),
               r["emergency_contact_route"],r["valid_from_tick"],r.get("valid_to_tick"),
               r["source_generator"],operations_sha,operations_release) for r in schedules])
        provenance_mismatches = conn.execute("""
          SELECT
            (SELECT count(*) FROM sw_property.business_operational_identity
             WHERE registry_source_sha256<>%s OR operations_source_sha256<>%s OR source_release_id<>%s) +
            (SELECT count(*) FROM sw_property.business_weekly_profile
             WHERE source_archive_sha256<>%s OR source_release_id<>%s) +
            (SELECT count(*) FROM sw_property.business_daily_schedule
             WHERE source_archive_sha256<>%s OR source_release_id<>%s)
        """, (registry_sha,operations_sha,registry_release,operations_sha,operations_release,
              operations_sha,operations_release)).fetchone()[0]
        if provenance_mismatches:
            raise RuntimeError(f"Existing bridge rows do not match the currently accepted source archive: {provenance_mismatches}")
        counts = {
          "registry_businesses": len(businesses), "establishment_identities": len(pairs),
          "weekly_profiles": len(profiles), "daily_schedules": len(schedules),
          "registry_sha256": registry_sha, "operations_sha256": operations_sha,
          "source_release_id": registry_release,
          "identity_rows": conn.execute("SELECT count(*) FROM sw_property.business_operational_identity").fetchone()[0],
          "weekly_rows": conn.execute("SELECT count(*) FROM sw_property.business_weekly_profile").fetchone()[0],
          "daily_rows": conn.execute("SELECT count(*) FROM sw_property.business_daily_schedule").fetchone()[0],
          "typed_business_rows": conn.execute("SELECT count(*) FROM sw_property.business").fetchone()[0],
          "typed_establishment_rows": conn.execute("SELECT count(*) FROM sw_property.establishment").fetchone()[0],
        }
        if counts["identity_rows"] != len(pairs) or counts["weekly_rows"] != len(profiles) or counts["daily_rows"] != len(schedules):
            raise RuntimeError(f"Bridge row counts do not reconcile: {counts}")
        if counts["typed_business_rows"] or counts["typed_establishment_rows"]:
            raise RuntimeError("Bridge must not create typed business or establishment rows")
        bad = conn.execute("""
          SELECT
            (SELECT count(*) FROM sw_property.business_weekly_profile p
             LEFT JOIN sw_property.business_operational_identity i USING (business_id,establishment_id)
             WHERE i.business_id IS NULL) +
            (SELECT count(*) FROM sw_property.business_daily_schedule s
             LEFT JOIN sw_property.business_operational_identity i USING (business_id,establishment_id)
             WHERE i.business_id IS NULL)
        """).fetchone()[0]
        if bad: raise RuntimeError(f"Orphan schedule identity references: {bad}")
    return counts

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--dsn", required=True)
    parser.add_argument("--expected-database", default="saltwater_test")
    parser.add_argument("--allow-production", action="store_true")
    parser.add_argument("--expected-registry-sha256")
    parser.add_argument("--expected-operations-sha256")
    args=parser.parse_args()
    if args.expected_database == "neondb" and not args.allow_production:
        raise RuntimeError("Production BP04 bridge import requires --allow-production after explicit approval")
    if args.expected_database != "neondb" and args.allow_production:
        raise RuntimeError("--allow-production is valid only for neondb")
    if args.expected_database == "neondb":
        for label,digest in (("registry",args.expected_registry_sha256),("operations",args.expected_operations_sha256)):
            if not digest or len(digest)!=64 or any(ch not in "0123456789abcdef" for ch in digest):
                raise RuntimeError(f"Production BP04 bridge import requires the exact reviewed {label} archive SHA-256")
    with psycopg.connect(args.dsn, autocommit=True) as conn:
        if conn.info.dbname != args.expected_database:
            raise RuntimeError(f"Connected database {conn.info.dbname!r}; expected {args.expected_database!r}")
        print(json.dumps(import_bridge(conn,args.expected_registry_sha256,args.expected_operations_sha256),sort_keys=True,default=str))
if __name__=="__main__": main()
