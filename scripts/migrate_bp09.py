#!/usr/bin/env python3
"""BP09 owner migration runner: checksum-verified and read-only by default.

This initial runner intentionally supports disposable PostgreSQL only. It has
no production-apply option; production installation requires a separate,
reviewed release implementation and explicit authorization.
"""
from __future__ import annotations

import argparse
import hashlib
import os
import re
from pathlib import Path

from neon_target_guard import TargetGuardError, verify_database, verify_provider_target

import psycopg

ROOT = Path(__file__).resolve().parents[1]
MIGRATION_DIR = ROOT / "db" / "domain-migrations" / "bp09"
LEDGER = "sw_police.bp09_schema_migration"
OWNER = "sw_police_owner"
LOCK_KEY = 0x425030395343484D
DISPOSABLE_DATABASES = {"saltwater_bp09_test", "saltwater_test"}


def migration_files(through_version=None):
    files = sorted(MIGRATION_DIR.glob("[0-9][0-9][0-9][0-9]_*.sql"))
    versions = [int(path.name[:4]) for path in files]
    if not files or versions != list(range(1, len(files) + 1)):
        raise RuntimeError(f"BP09 migrations must be contiguous from 0001; found {versions}")
    if through_version is not None:
        if through_version < 1 or through_version > len(files):
            raise RuntimeError(f"invalid BP09 through-version: {through_version}")
        files = files[:through_version]
    return [(path, hashlib.sha256(path.read_bytes()).hexdigest()) for path in files]


def migration_body(path: Path) -> str:
    source = path.read_text(encoding="utf-8")
    start = re.match(r"\A\s*(?:--[^\n]*\n)*\s*BEGIN\s*;", source, re.I)
    end = re.search(r"\bCOMMIT\s*;\s*\Z", source, re.I)
    if start and end and end.start() > start.end():
        payload = source[start.end():end.start()]
    elif not start and not end:
        payload = source
    else:
        raise RuntimeError(f"{path.name}: malformed outer transaction wrapper")
    if re.search(r"^\s*(BEGIN|COMMIT|ROLLBACK)\s*;", payload, re.I | re.M):
        raise RuntimeError(f"{path.name}: nested transaction control is prohibited")
    return payload


def ensure_owner(conn):
    role = conn.execute(
        "SELECT rolcanlogin,rolsuper,rolcreatedb,rolcreaterole,rolreplication,rolbypassrls,rolinherit "
        "FROM pg_roles WHERE rolname=%s",
        (OWNER,),
    ).fetchone()
    if role is None or any(role):
        raise RuntimeError("sw_police_owner must be pre-provisioned NOLOGIN, NOINHERIT and non-privileged")
    if not conn.execute("SELECT pg_has_role(current_user,%s,'MEMBER')", (OWNER,)).fetchone()[0]:
        raise RuntimeError("migration principal must be a member of sw_police_owner")
    schema_owner = conn.execute(
        "SELECT pg_get_userbyid(nspowner) FROM pg_namespace WHERE nspname='sw_police'"
    ).fetchone()
    if schema_owner is None or schema_owner[0] != OWNER:
        raise RuntimeError("BP09 requires the existing sw_police schema to remain owned by sw_police_owner")


def prerequisites(conn):
    checks = {
        "BP05 police unit catalogue": conn.execute(
            "SELECT to_regclass('sw_police.unit_profile') IS NOT NULL"
        ).fetchone()[0],
        "BP05 organisation component catalogue": conn.execute(
            "SELECT to_regclass('sw_police.organisation_component') IS NOT NULL"
        ).fetchone()[0],
        "BP08 unit resource attestation table": conn.execute(
            "SELECT to_regclass('sw_police.unit_resource_readiness') IS NOT NULL "
            "AND (SELECT relkind='r' FROM pg_class WHERE oid=to_regclass('sw_police.unit_resource_readiness'))"
        ).fetchone()[0],
        "BP08 attestation table ownership": conn.execute(
            "SELECT pg_get_userbyid(c.relowner)='sw_police_owner' "
            "FROM pg_class c WHERE c.oid=to_regclass('sw_police.unit_resource_readiness')"
        ).fetchone()[0],
        "BP35 canonical event ledger": conn.execute(
            "SELECT to_regclass('sw_core.event_type') IS NOT NULL AND to_regclass('sw_core.simulation_event') IS NOT NULL"
        ).fetchone()[0],
        "BP35 event schema and writer/reference grants": conn.execute(
            "SELECT has_schema_privilege('sw_police_owner','sw_core','USAGE') "
            "AND has_table_privilege('sw_police_owner','sw_core.event_type','INSERT') "
            "AND has_table_privilege('sw_police_owner','sw_core.simulation_event','INSERT') "
            "AND has_table_privilege('sw_police_owner','sw_core.simulation_event','REFERENCES') "
            "AND has_sequence_privilege('sw_police_owner',pg_get_serial_sequence('sw_core.event_type','event_type_id'),'USAGE') "
            "AND has_sequence_privilege('sw_police_owner',pg_get_serial_sequence('sw_core.simulation_event','event_id'),'USAGE')"
        ).fetchone()[0],
        "game roles": conn.execute(
            "SELECT to_regrole('sw_game_command') IS NOT NULL AND to_regrole('sw_game_readonly') IS NOT NULL"
        ).fetchone()[0],
        "BP30 decision authority for BP09 owner": conn.execute(
            "SELECT to_regprocedure('sw_governance.decision_authorises(text,text,text,text,text,bigint)') IS NOT NULL "
            "AND has_function_privilege(%s,'sw_governance.decision_authorises(text,text,text,text,text,bigint)','EXECUTE')",
            (OWNER,),
        ).fetchone()[0],
        "BP37 committed world tick lock": conn.execute(
            "SELECT to_regprocedure('sw_runtime.lock_committed_world_tick(bigint)') IS NOT NULL "
            "AND has_function_privilege(%s,'sw_runtime.lock_committed_world_tick(bigint)','EXECUTE')",
            (OWNER,),
        ).fetchone()[0],
        "BP37 world tick read projection": conn.execute(
            "SELECT to_regclass('sw_runtime.state') IS NOT NULL "
            "AND has_table_privilege(%s,'sw_runtime.state','SELECT')",
            (OWNER,),
        ).fetchone()[0],
        "BP42 verified resource writer session context": conn.execute(
            "SELECT to_regprocedure('sw_auth.resource_writer_session_context(uuid,uuid,timestamptz)') IS NOT NULL "
            "AND has_function_privilege(%s,'sw_auth.resource_writer_session_context(uuid,uuid,timestamptz)','EXECUTE')",
            (OWNER,),
        ).fetchone()[0],
        "BP42 permission reader for BP09 owner": conn.execute(
            "SELECT to_regprocedure('sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)') IS NOT NULL "
            "AND has_function_privilege(%s,'sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)','EXECUTE')",
            (OWNER,),
        ).fetchone()[0],
    }
    missing = [name for name, ok in checks.items() if not ok]
    if missing:
        raise RuntimeError("BP09 upstream contract barrier: " + "; ".join(missing))

    if conn.execute("SELECT to_regclass('sw_police.bp09_schema_migration') IS NOT NULL").fetchone()[0]:
        latest=conn.execute("SELECT COALESCE(max(version),0) FROM sw_police.bp09_schema_migration").fetchone()[0]
        if latest>=26:
            bp08_ready=conn.execute(
                "SELECT COALESCE(max(version),0)>=17 AND to_regclass('sw_police.unit_deployment_resource') IS NOT NULL "
                "FROM sw_police.bp08_schema_migration"
            ).fetchone()[0]
            if not bp08_ready:
                raise RuntimeError("BP09 0026 requires BP08 0017 deployment-resource table")


def verify(conn, items):
    if not conn.execute("SELECT to_regclass(%s) IS NOT NULL", (LEDGER,)).fetchone()[0]:
        print(f"BP09 ledger absent; {len(items)} migration(s) pending; read_only=true")
        return
    rows = conn.execute(
        f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version"
    ).fetchall()
    if [row[0] for row in rows] != list(range(1, len(rows) + 1)):
        raise RuntimeError("BP09 migration ledger contains a version gap")
    for version, name, digest in rows:
        if version > len(items) or items[version - 1][0].stem[5:] != name or items[version - 1][1] != digest:
            raise RuntimeError(f"BP09 migration checksum/identity mismatch at {version:04d}")
    if len(rows) == len(items):
        expected = [
            "sw_police.resource_category",
            "sw_police.resource_model",
            "sw_police.unit_resource_requirement",
            "sw_police.resource_asset",
            "sw_police.resource_asset_event",
            "sw_police.resource_allocation",
            "sw_police.resource_allocation_event",
            "sw_police.resource_asset_custody",
            "sw_police.resource_asset_custody_event",
            "sw_police.resource_asset_inspection",
            "sw_police.resource_asset_defect",
            "sw_police.resource_asset_defect_event",
            "sw_police.resource_asset_defect_status",
            "sw_police.resource_work_order",
            "sw_police.resource_work_order_event",
            "sw_police.resource_calibration_requirement",
            "sw_police.resource_asset_calibration",
            "sw_police.resource_asset_calibration_status",
            "sw_police.resource_vehicle_profile",
            "sw_police.resource_vehicle_operation_event",
            "sw_police.resource_vehicle_readiness",
            "sw_police.resource_stock_item",
            "sw_police.resource_stock_lot",
            "sw_police.resource_stock_event",
            "sw_police.resource_stock_balance",
            "sw_police.resource_recall",
            "sw_police.resource_recall_event",
            "sw_police.resource_stock_lot_event",
            "sw_police.resource_asset_recall_status",
            "sw_police.resource_asset_reservation",
            "sw_police.resource_asset_reservation_event",
            "sw_police.resource_asset_external_loan",
            "sw_police.resource_asset_external_loan_event",
            "sw_police.resource_asset_external_loan_status",
            "sw_police.resource_facility_profile",
            "sw_police.resource_facility_use",
            "sw_police.resource_facility_event",
            "sw_police.resource_facility_readiness",
            "sw_police.resource_exception_case",
            "sw_police.resource_exception_event",
            "sw_police.resource_disposition",
            "sw_police.resource_exception_status",
            "sw_police.resource_digital_entitlement",
            "sw_police.resource_digital_entitlement_event",
            "sw_police.resource_digital_entitlement_status",
            "sw_police.resource_model_data_policy",
            "sw_police.resource_asset_data_sanitization",
            "sw_police.resource_asset_data_sanitization_status",
            "sw_police.resource_asset_receipt",
            "sw_police.resource_asset_receipt_inspection",
            "sw_police.resource_asset_receipt_event",
            "sw_police.resource_asset_receipt_queue",
            "sw_police.resource_stock_receipt",
            "sw_police.resource_stock_receipt_inspection",
            "sw_police.resource_stock_receipt_event",
            "sw_police.resource_stock_receipt_status",
            "sw_police.resource_stock_request",
            "sw_police.resource_stock_request_line",
            "sw_police.resource_stock_request_commitment",
            "sw_police.resource_stock_request_event",
            "sw_police.resource_stock_request_status",
            "sw_police.resource_stocktake",
            "sw_police.resource_stocktake_event",
            "sw_police.resource_stocktake_status",
            "sw_police.resource_asset_diversion",
            "sw_police.resource_asset_diversion_event",
            "sw_police.resource_asset_effective_assignment",
            "sw_police.resource_asset_external_loan_escalation",
            "sw_police.resource_asset_external_loan_escalation_status",
            "sw_police.resource_stock_request_substitute_approval",
            "sw_police.resource_stock_request_substitute_history",
            "sw_police.digital_resource_catalog",
            "sw_police.digital_entitlement",
            "sw_police.digital_entitlement_event",
            "sw_police.digital_entitlement_status",
            "sw_police.digital_resource_capacity_status",
            "sw_police.unit_resource_inventory",
            "sw_police.unit_resource_readiness_projection",
            "sw_police.bp09_communications_console",
            "sw_police.bp09_communications_channel",
            "sw_police.bp09_communications_recipient",
            "sw_police.bp09_communications_fallback",
]
        missing = [
            name for name in expected
            if not conn.execute("SELECT to_regclass(%s) IS NOT NULL", (name,)).fetchone()[0]
        ]
        if missing:
            raise RuntimeError("BP09 installed objects missing: " + "; ".join(missing))
        for relation in (
            "sw_police.bp09_communications_console",
            "sw_police.bp09_communications_channel",
            "sw_police.bp09_communications_recipient",
            "sw_police.bp09_communications_fallback",
        ):
            owner = conn.execute(
                "SELECT pg_get_userbyid(relowner) FROM pg_class WHERE oid=to_regclass(%s)",
                (relation,),
            ).fetchone()[0]
            if owner != "sw_police_owner":
                raise RuntimeError(f"BP09 communications configuration owner mismatch: {relation}")
            if not conn.execute(
                "SELECT has_table_privilege('sw_comms_owner',%s,'SELECT')", (relation,)
            ).fetchone()[0]:
                raise RuntimeError(f"BP09 communications consumer grant missing: {relation}")
            for game_role in ("sw_game_command", "sw_game_readonly"):
                for privilege in ("INSERT", "UPDATE", "DELETE", "TRUNCATE"):
                    if conn.execute(
                        "SELECT has_table_privilege(%s,%s,%s)",
                        (game_role, relation, privilege),
                    ).fetchone()[0]:
                        raise RuntimeError(f"{game_role} has direct {privilege} on {relation}")
        relation_kind = conn.execute(
            "SELECT (SELECT relkind FROM pg_class WHERE oid='sw_police.unit_resource_readiness'::regclass),"
            "(SELECT relkind FROM pg_class WHERE oid='sw_police.unit_resource_readiness_projection'::regclass)"
        ).fetchone()
        if relation_kind != ("r", "v"):
            raise RuntimeError(f"BP09/BP08 readiness ownership boundary changed: {relation_kind}")
        acl = conn.execute(
            "SELECT has_table_privilege('sw_game_command','sw_police.unit_resource_inventory','SELECT'),"
            "has_table_privilege('sw_game_readonly','sw_police.unit_resource_readiness_projection','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset','DELETE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset','TRUNCATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset','REFERENCES'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset','TRIGGER'),"
            "has_table_privilege('sw_game_readonly','sw_police.resource_asset','SELECT'),"
            "has_table_privilege('sw_game_readonly','sw_police.resource_asset','INSERT'),"
            "has_table_privilege('sw_game_readonly','sw_police.resource_asset','UPDATE'),"
            "has_table_privilege('sw_game_readonly','sw_police.resource_asset','DELETE'),"
            "has_table_privilege('sw_game_readonly','sw_police.resource_asset','TRUNCATE')"
        ).fetchone()
        if acl != (True, True, True, False, False, False, False, False, False, True, False, False, False, False):
            raise RuntimeError(f"BP09 least-privilege asset/readiness ACL mismatch: {acl}")
        owner = conn.execute(
            "SELECT pg_get_userbyid(c.relowner) FROM pg_class c "
            "WHERE c.oid='sw_police.resource_asset'::regclass"
        ).fetchone()[0]
        if owner != OWNER:
            raise RuntimeError(f"BP09 resource table owner mismatch: {owner}")
        writer_acl = conn.execute(
            "SELECT has_function_privilege('sw_game_command','sw_police.bp09_register_asset(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_allocate_asset(uuid,uuid,text,bigint,text,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_move_asset(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_issue_asset(uuid,uuid,text,bigint,text,uuid,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_return_asset(uuid,uuid,text,bigint,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_custody','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_custody','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_custody','UPDATE')"
        ).fetchone()
        if writer_acl != (True, True, False, True, True, True, False, True, False, False):
            raise RuntimeError(f"BP09 writer ACL mismatch: {writer_acl}")
        writer_functions = [
            "sw_police.bp09_authorize_mutation(uuid,uuid,text,text,text,text,bigint)",
            "sw_police.bp09_emit_event(text,bigint,text,text,text,jsonb)",
            "sw_police.bp09_register_category(uuid,uuid,text,bigint,text,text,text,text)",
            "sw_police.bp09_register_model(uuid,uuid,text,bigint,text,text,text,text,text,text,boolean,boolean,boolean,text)",
            "sw_police.bp09_set_unit_requirement(uuid,uuid,text,bigint,text,text,integer,boolean,text)",
            "sw_police.bp09_register_asset(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text)",
            "sw_police.bp09_change_asset_state(uuid,uuid,text,bigint,text,text,text,text,text,text)",
            "sw_police.bp09_allocate_asset(uuid,uuid,text,bigint,text,text,text,text,text,text)",
            "sw_police.bp09_release_allocation(uuid,uuid,text,bigint,text,text,text,text)",
            "sw_police.bp09_move_asset(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_issue_asset(uuid,uuid,text,bigint,text,uuid,text,text,text)",
            "sw_police.bp09_return_asset(uuid,uuid,text,bigint,text,text,text,text)",
            "sw_police.bp09_record_asset_inspection(uuid,uuid,text,bigint,text,text,text,text,text,bigint,text,text,text)",
            "sw_police.bp09_report_asset_defect(uuid,uuid,text,bigint,text,text,text,text,text,text)",
            "sw_police.bp09_open_work_order(uuid,uuid,text,bigint,text,text,text,text,text,text,text)",
            "sw_police.bp09_start_work_order(uuid,uuid,text,bigint,text,text,text,text)",
            "sw_police.bp09_complete_work_order(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_accept_work_order(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_set_calibration_requirement(uuid,uuid,text,bigint,text,text,text,bigint,numeric,text,text,text)",
            "sw_police.bp09_record_asset_calibration(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,numeric,numeric,numeric,text,bigint,text,text,text)",
            "sw_police.bp09_register_vehicle_profile(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text,text,numeric,numeric,text,text,text)",
            "sw_police.bp09_record_vehicle_operation(uuid,uuid,text,bigint,text,text,numeric,numeric,text,text,text,bigint,text,text,text)",
            "sw_police.bp09_register_stock_item(uuid,uuid,text,bigint,text,text,text,text,boolean,boolean,numeric,boolean,text,text)",
            "sw_police.bp09_record_stock_movement(uuid,uuid,text,bigint,text,text,text,numeric,text,bigint,text,text,text,text)",
            "sw_police.bp09_open_recall(uuid,uuid,text,bigint,text,text,text,text,text,text,text)",
            "sw_police.bp09_close_recall(uuid,uuid,text,bigint,text,text,text,text)",
            "sw_police.bp09_set_stock_lot_state(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_reserve_asset(uuid,uuid,text,bigint,text,text,text,uuid,bigint,bigint,text,text,text,text)",
            "sw_police.bp09_complete_asset_reservation(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_issue_external_loan(uuid,uuid,text,bigint,text,text,text,text,bigint,text,text,text)",
            "sw_police.bp09_return_external_loan(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_register_facility(uuid,uuid,text,bigint,text,text,text,text,text,text,integer,text,text)",
            "sw_police.bp09_record_facility_operation(uuid,uuid,text,bigint,text,text,text,uuid,text,text,text,text,text)",
            "sw_police.bp09_record_resource_exception(uuid,uuid,text,bigint,text,text,text,text,text,text,text)",
            "sw_police.bp09_grant_digital_entitlement(uuid,uuid,text,bigint,text,text,uuid,bigint,integer,text,text,text)",
            "sw_police.bp09_consume_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text)",
            "sw_police.bp09_revoke_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text)",
            "sw_police.bp09_set_model_data_policy(uuid,uuid,text,bigint,text,boolean,boolean,text,bigint,text,text)",
            "sw_police.bp09_record_data_sanitization(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text)",
            "sw_police.bp09_stage_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text,text,text,text)",
            "sw_police.bp09_record_asset_receipt_inspection(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text)",
            "sw_police.bp09_accept_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_reject_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_stage_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,numeric,bigint,text,text,text,text,text)",
            "sw_police.bp09_record_stock_receipt_inspection(uuid,uuid,text,bigint,text,text,text,numeric,text,text,text,text,text)",
            "sw_police.bp09_accept_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_reject_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_record_stock_request(uuid,uuid,text,bigint,text,text,text,uuid,text,text,text,text,numeric,bigint,text,text,text,text)",
            "sw_police.bp09_approve_stock_request(uuid,uuid,text,bigint,text,numeric,text,text,text)",
            "sw_police.bp09_reserve_stock_request_line(uuid,uuid,text,bigint,text,text,text,text)",
            "sw_police.bp09_issue_stock_request_line(uuid,uuid,text,bigint,text,numeric,text,text,text)",
            "sw_police.bp09_decide_stock_request(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_open_stocktake(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_record_stocktake_count(uuid,uuid,text,bigint,text,numeric,text,text,text,text)",
            "sw_police.bp09_reconcile_stocktake(uuid,uuid,text,bigint,text,text,text,text)",
            "sw_police.bp09_divert_asset(uuid,uuid,text,bigint,text,text,text,text,bigint,text,text,text,text)",
            "sw_police.bp09_return_diverted_asset(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_escalate_external_loan(uuid,uuid,text,bigint,text,text,text,text,text,text,text)",
            "sw_police.bp09_approve_stock_request_substitute(uuid,uuid,text,bigint,text,text,text,text,text)",
            "sw_police.bp09_register_digital_resource(uuid,uuid,text,bigint,text,text,text,text,text,text,integer,boolean,text,text,text,text)",
            "sw_police.bp09_change_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text,text,text,text,bigint,bigint,text,text,text)",
            "sw_police.digital_entitlement_allows(text,text,text,text,bigint)",
]
        missing_functions = [
            signature for signature in writer_functions
            if not conn.execute("SELECT to_regprocedure(%s) IS NOT NULL", (signature,)).fetchone()[0]
        ]
        if missing_functions:
            raise RuntimeError("BP09 lifecycle writer functions missing: " + "; ".join(missing_functions))
        inspection_acl = conn.execute(
            "SELECT has_function_privilege('sw_game_command','sw_police.bp09_record_asset_inspection(uuid,uuid,text,bigint,text,text,text,text,text,bigint,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_report_asset_defect(uuid,uuid,text,bigint,text,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_inspection','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_inspection','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_inspection','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_defect','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_defect','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_defect','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_defect_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_defect_event','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_defect_event','UPDATE')"
        ).fetchone()
        if inspection_acl != (True, True, True, False, False, True, False, False, True, False, False):
            raise RuntimeError(f"BP09 inspection/defect ACL mismatch: {inspection_acl}")
        work_order_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_open_work_order(uuid,uuid,text,bigint,text,text,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_start_work_order(uuid,uuid,text,bigint,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_complete_work_order(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_accept_work_order(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_work_order','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_work_order','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_work_order','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_defect_status','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_defect_status','UPDATE')"
        ).fetchone()
        if work_order_acl != (True, True, True, True, True, False, False, True, False):
            raise RuntimeError(f"BP09 work-order ACL mismatch: {work_order_acl}")
        calibration_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_set_calibration_requirement(uuid,uuid,text,bigint,text,text,text,bigint,numeric,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_record_asset_calibration(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,numeric,numeric,numeric,text,bigint,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_calibration_requirement','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_calibration_requirement','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_calibration','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_calibration','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_calibration_status','SELECT')"
        ).fetchone()
        if calibration_acl != (True, True, True, False, True, False, True):
            raise RuntimeError(f"BP09 calibration ACL mismatch: {calibration_acl}")
        vehicle_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_register_vehicle_profile(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text,text,numeric,numeric,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_record_vehicle_operation(uuid,uuid,text,bigint,text,text,numeric,numeric,text,text,text,bigint,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_vehicle_profile','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_vehicle_profile','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_vehicle_profile','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_vehicle_operation_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_vehicle_operation_event','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_vehicle_readiness','SELECT')"
        ).fetchone()
        if vehicle_acl != (True, True, True, False, False, True, False, True):
            raise RuntimeError(f"BP09 vehicle ACL mismatch: {vehicle_acl}")
        stock_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_register_stock_item(uuid,uuid,text,bigint,text,text,text,text,boolean,boolean,numeric,boolean,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_record_stock_movement(uuid,uuid,text,bigint,text,text,text,numeric,text,bigint,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_item','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_item','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_lot','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_lot','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_event','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_balance','SELECT')"
        ).fetchone()
        if stock_acl != (True, True, True, False, True, False, True, False, True):
            raise RuntimeError(f"BP09 stock ACL mismatch: {stock_acl}")
        recall_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_open_recall(uuid,uuid,text,bigint,text,text,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_close_recall(uuid,uuid,text,bigint,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_set_stock_lot_state(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_recall','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_recall','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_recall_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_lot_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_lot_event','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_recall_status','SELECT')"
        ).fetchone()
        if recall_acl != (True, True, True, True, False, True, True, False, True):
            raise RuntimeError(f"BP09 recall ACL mismatch: {recall_acl}")
        recall_views = conn.execute(
            "SELECT has_table_privilege('sw_game_command','sw_police.unit_resource_inventory','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_vehicle_readiness','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_recall_status','SELECT')"
        ).fetchone()
        if recall_views != (True, True, True):
            raise RuntimeError(f"BP09 recall-aware readiness views are not readable: {recall_views}")
        reservation_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_reserve_asset(uuid,uuid,text,bigint,text,text,text,uuid,bigint,bigint,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_complete_asset_reservation(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_reservation','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_reservation','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_reservation','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_reservation_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_reservation_event','INSERT')"
        ).fetchone()
        if reservation_acl != (True, True, True, False, False, True, False):
            raise RuntimeError(f"BP09 reservation ACL mismatch: {reservation_acl}")
        loan_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_issue_external_loan(uuid,uuid,text,bigint,text,text,text,text,bigint,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_return_external_loan(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_external_loan','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_external_loan','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_external_loan_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_external_loan_event','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_external_loan_status','SELECT')"
        ).fetchone()
        if loan_acl != (True, True, True, False, True, False, True):
            raise RuntimeError(f"BP09 external loan ACL mismatch: {loan_acl}")
        facility_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_register_facility(uuid,uuid,text,bigint,text,text,text,text,text,text,integer,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_record_facility_operation(uuid,uuid,text,bigint,text,text,text,uuid,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_facility_profile','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_facility_profile','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_facility_use','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_facility_use','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_facility_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_facility_readiness','SELECT')"
        ).fetchone()
        if facility_acl != (True, True, True, False, True, False, True, True):
            raise RuntimeError(f"BP09 facility ACL mismatch: {facility_acl}")
        exception_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_record_resource_exception(uuid,uuid,text,bigint,text,text,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_exception_case','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_exception_case','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_exception_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_exception_event','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_disposition','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_exception_status','SELECT')"
        ).fetchone()
        if exception_acl != (True, True, False, True, False, True, True):
            raise RuntimeError(f"BP09 exception/disposition ACL mismatch: {exception_acl}")
        entitlement_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_grant_digital_entitlement(uuid,uuid,text,bigint,text,text,uuid,bigint,integer,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_consume_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_revoke_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_digital_entitlement','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_digital_entitlement','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_digital_entitlement_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_digital_entitlement_status','SELECT')"
        ).fetchone()
        if entitlement_acl != (True, True, True, True, False, True, True):
            raise RuntimeError(f"BP09 digital entitlement ACL mismatch: {entitlement_acl}")
        sanitization_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_set_model_data_policy(uuid,uuid,text,bigint,text,boolean,boolean,text,bigint,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_record_data_sanitization(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_model_data_policy','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_model_data_policy','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_data_sanitization','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_data_sanitization','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_data_sanitization_status','SELECT')"
        ).fetchone()
        if sanitization_acl != (True, True, True, False, True, False, True):
            raise RuntimeError(f"BP09 sanitisation ACL mismatch: {sanitization_acl}")
        receipt_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_stage_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_record_asset_receipt_inspection(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_accept_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_reject_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_receipt','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_receipt','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_receipt_queue','SELECT')"
        ).fetchone()
        if receipt_acl != (True, True, True, True, True, False, True):
            raise RuntimeError(f"BP09 asset receipt ACL mismatch: {receipt_acl}")
        stock_receipt_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_stage_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,numeric,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_record_stock_receipt_inspection(uuid,uuid,text,bigint,text,text,text,numeric,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_accept_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_reject_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_receipt','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_receipt','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_receipt_status','SELECT')"
        ).fetchone()
        if stock_receipt_acl != (True, True, True, True, True, False, True):
            raise RuntimeError(f"BP09 stock receipt ACL mismatch: {stock_receipt_acl}")
        stock_request_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_record_stock_request(uuid,uuid,text,bigint,text,text,text,uuid,text,text,text,text,numeric,bigint,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_approve_stock_request(uuid,uuid,text,bigint,text,numeric,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_reserve_stock_request_line(uuid,uuid,text,bigint,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_issue_stock_request_line(uuid,uuid,text,bigint,text,numeric,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_decide_stock_request(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_approve_stock_request_substitute(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_line','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_line','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_commitment','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_commitment','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_event','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_status','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_substitute_approval','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_substitute_approval','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_substitute_history','SELECT')"
        ).fetchone()
        if stock_request_acl != (True, True, True, True, True, True, True, False, False, True, False, True, False, True, False, True, True, False, True):
            raise RuntimeError(f"BP09 stock request ACL mismatch: {stock_request_acl}")
        stocktake_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_open_stocktake(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_record_stocktake_count(uuid,uuid,text,bigint,text,numeric,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_reconcile_stocktake(uuid,uuid,text,bigint,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stocktake','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stocktake','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stocktake','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stocktake_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stocktake_event','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stocktake_status','SELECT')"
        ).fetchone()
        if stocktake_acl != (True, True, True, True, False, False, True, False, True):
            raise RuntimeError(f"BP09 stocktake ACL mismatch: {stocktake_acl}")
        diversion_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_divert_asset(uuid,uuid,text,bigint,text,text,text,text,bigint,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_return_diverted_asset(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_diversion','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_diversion','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_diversion','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_diversion_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_diversion_event','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_effective_assignment','SELECT')"
        ).fetchone()
        if diversion_acl != (True, True, True, False, False, True, False, True):
            raise RuntimeError(f"BP09 diversion ACL mismatch: {diversion_acl}")
        loan_escalation_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_escalate_external_loan(uuid,uuid,text,bigint,text,text,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_external_loan_escalation','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_external_loan_escalation','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_external_loan_escalation','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_external_loan_escalation_status','SELECT')"
        ).fetchone()
        if loan_escalation_acl != (True, True, False, False, True):
            raise RuntimeError(f"BP09 loan escalation ACL mismatch: {loan_escalation_acl}")
        substitute_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_approve_stock_request_substitute(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_substitute_approval','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_substitute_approval','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_substitute_approval','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_substitute_history','SELECT')"
        ).fetchone()
        if substitute_acl != (True, True, False, False, True):
            raise RuntimeError(f"BP09 stock substitute ACL mismatch: {substitute_acl}")
        asset_read_acl = conn.execute(
            "SELECT has_table_privilege('sw_game_command','sw_police.resource_asset','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset','DELETE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset','TRUNCATE')"
        ).fetchone()
        if asset_read_acl != (True, False, False, False, False):
            raise RuntimeError(f"BP09 asset read-only ACL mismatch: {asset_read_acl}")
        digital_catalog_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_register_digital_resource(uuid,uuid,text,bigint,text,text,text,text,text,text,integer,boolean,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_change_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text,text,text,text,bigint,bigint,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.digital_entitlement_allows(text,text,text,text,bigint)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.digital_resource_catalog','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.digital_entitlement','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.digital_entitlement','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.digital_resource_capacity_status','SELECT')"
        ).fetchone()
        if digital_catalog_acl != (True, True, True, True, True, False, True):
            raise RuntimeError(f"BP09 digital catalogue ACL mismatch: {digital_catalog_acl}")
        stock_receipt_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_stage_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,numeric,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_record_stock_receipt_inspection(uuid,uuid,text,bigint,text,text,text,numeric,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_accept_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_reject_stock_receipt(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_receipt','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_receipt','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_receipt_status','SELECT')"
        ).fetchone()
        if stock_receipt_acl != (True, True, True, True, True, False, True):
            raise RuntimeError(f"BP09 stock receipt ACL mismatch: {stock_receipt_acl}")
        stock_request_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_record_stock_request(uuid,uuid,text,bigint,text,text,text,uuid,text,text,text,text,numeric,bigint,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_approve_stock_request(uuid,uuid,text,bigint,text,numeric,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_reserve_stock_request_line(uuid,uuid,text,bigint,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_issue_stock_request_line(uuid,uuid,text,bigint,text,numeric,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_decide_stock_request(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_stock_request_status','SELECT')"
        ).fetchone()
        if stock_request_acl != (True, True, True, True, True, True, False, True):
            raise RuntimeError(f"BP09 stock request ACL mismatch: {stock_request_acl}")
        digital_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_register_digital_resource(uuid,uuid,text,bigint,text,text,text,text,text,text,integer,boolean,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_change_digital_entitlement(uuid,uuid,text,bigint,text,text,text,text,text,text,text,bigint,bigint,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.digital_entitlement_allows(text,text,text,text,bigint)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.digital_resource_catalog','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.digital_resource_catalog','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.digital_entitlement','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.digital_entitlement','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.digital_entitlement_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.digital_entitlement_event','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.digital_entitlement_status','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.digital_resource_capacity_status','SELECT')"
        ).fetchone()
        if digital_acl != (True, True, True, True, False, True, False, True, False, True, True):
            raise RuntimeError(f"BP09 digital entitlement ACL mismatch: {digital_acl}")
        receipt_acl = conn.execute(
            "SELECT "
            "has_function_privilege('sw_game_command','sw_police.bp09_stage_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_record_asset_receipt_inspection(uuid,uuid,text,bigint,text,text,text,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_accept_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_function_privilege('sw_game_command','sw_police.bp09_reject_asset_receipt(uuid,uuid,text,bigint,text,text,text,text,text)','EXECUTE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_receipt','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_receipt','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_receipt','UPDATE'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_receipt_inspection','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_receipt_inspection','INSERT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_receipt_event','SELECT'),"
            "has_table_privilege('sw_game_command','sw_police.resource_asset_receipt_queue','SELECT')"
        ).fetchone()
        if receipt_acl != (True, True, True, True, True, False, False, True, False, True, True):
            raise RuntimeError(f"BP09 staged receipt ACL mismatch: {receipt_acl}")

    if len(rows)>=26:
        trigger=conn.execute("""
          SELECT EXISTS(
            SELECT 1 FROM pg_trigger t
            JOIN pg_class c ON c.oid=t.tgrelid
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname='sw_police'
              AND c.relname='unit_deployment_resource'
              AND t.tgname='unit_deployment_vehicle_bp09_readiness'
              AND NOT t.tgisinternal
          )
        """).fetchone()[0]
        function=conn.execute("SELECT to_regprocedure('sw_police.guard_deployment_vehicle_bp09_readiness()') IS NOT NULL").fetchone()[0]
        if not trigger or not function:
            raise RuntimeError("BP09 deployment vehicle readiness trigger/function is missing")
        owner=conn.execute("""
          SELECT pg_get_userbyid(p.proowner) FROM pg_proc p
          JOIN pg_namespace n ON n.oid=p.pronamespace
          WHERE n.nspname='sw_police' AND p.proname='guard_deployment_vehicle_bp09_readiness'
        """).fetchone()[0]
        if owner!='sw_police_owner':
            raise RuntimeError(f"BP09 vehicle guard owner mismatch: {owner}")
    print(f"BP09 ledger verified: {len(rows)} applied; pending={[p.name for p, _ in items if int(p.name[:4]) > len(rows)]}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--allow-disposable", action="store_true")
    parser.add_argument("--allow-production", action="store_true")
    parser.add_argument("--expected-database", default="saltwater_bp09_test")
    parser.add_argument("--approval-reference", default="")
    parser.add_argument("--max-growth-bytes", type=int)
    parser.add_argument("--through-version", type=int)
    args = parser.parse_args()
    if args.apply and (args.allow_disposable == args.allow_production or not args.approval_reference.strip()):
        raise SystemExit("--apply requires exactly one target guard and an approval reference")
    if args.allow_production and args.expected_database != "neondb":
        raise SystemExit("production target must be exactly neondb")
    if args.allow_production and (args.max_growth_bytes is None or args.max_growth_bytes < 0):
        raise SystemExit("production apply requires a non-negative storage growth ceiling")
    if not args.apply and (args.allow_disposable or args.allow_production or args.approval_reference.strip() or args.max_growth_bytes is not None):
        raise SystemExit("apply guards and approval reference require --apply")
    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        raise SystemExit("DATABASE_URL is required")
    if args.apply and args.allow_disposable and args.expected_database not in DISPOSABLE_DATABASES:
        raise SystemExit(f"refusing disposable apply to {args.expected_database!r}")
    if args.apply and args.allow_production:
        try:
            target = verify_provider_target(dsn, os.environ.get("NEON_API_KEY", ""))
            identity = verify_database(dsn)
        except TargetGuardError as exc:
            raise SystemExit(f"refusing BP09 production apply: {exc}") from exc
        if target["database"] != "neondb" or identity["database"] != "neondb":
            raise SystemExit("BP09 production target attestation mismatch")
    items = migration_files()
    with psycopg.connect(dsn, autocommit=True) as conn:
        database = conn.execute("SELECT current_database()").fetchone()[0]
        if database != args.expected_database:
            raise SystemExit(f"connected to {database!r}, expected {args.expected_database!r}")
        if args.apply and args.allow_disposable and database not in DISPOSABLE_DATABASES:
            raise SystemExit(f"refusing disposable apply to non-disposable database {database!r}")
        if args.apply and args.allow_production and database != "neondb":
            raise SystemExit(f"refusing production apply to database {database!r}")
        if not args.apply:
            conn.execute("SET default_transaction_read_only=on")
            ensure_owner(conn)
            conn.execute("SET ROLE " + OWNER)
            prerequisites(conn)
            verify(conn, items)
            conn.execute("RESET ROLE")
            return
        database_bytes_before = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
        if args.allow_production:
            if identity["database_bytes"] != database_bytes_before:
                raise RuntimeError("database size changed between provider identity check and migration session")
        ensure_owner(conn)
        conn.execute("SET ROLE " + OWNER)
        prerequisites(conn)
        conn.execute("SELECT pg_advisory_lock(%s)", (LOCK_KEY,))
        try:
            with conn.transaction():
                if not conn.execute("SELECT to_regclass(%s) IS NOT NULL", (LEDGER,)).fetchone()[0]:
                    conn.execute(
                        f"CREATE TABLE {LEDGER}("
                        "version integer PRIMARY KEY CHECK(version>0),"
                        "migration_name text NOT NULL UNIQUE,"
                        "checksum_sha256 char(64) NOT NULL CHECK(checksum_sha256 ~ '^[0-9a-f]{64}$'),"
                        "applied_at timestamptz NOT NULL DEFAULT transaction_timestamp())"
                    )
                    conn.execute(f"REVOKE ALL ON {LEDGER} FROM PUBLIC,sw_game_command,sw_game_readonly")
                rows = conn.execute(
                    f"SELECT version,migration_name,checksum_sha256 FROM {LEDGER} ORDER BY version"
                ).fetchall()
                if [row[0] for row in rows] != list(range(1, len(rows) + 1)):
                    raise RuntimeError("BP09 migration ledger contains a version gap")
                for version, name, digest in rows:
                    if version > len(items) or items[version - 1][0].stem[5:] != name or items[version - 1][1] != digest:
                        raise RuntimeError(f"BP09 migration checksum mismatch at {version:04d}")
                applied = {row[0] for row in rows}
                for version, (path, digest) in enumerate(items, 1):
                    if version in applied:
                        continue
                    conn.execute(migration_body(path), prepare=False)
                    conn.execute(
                        f"INSERT INTO {LEDGER}(version,migration_name,checksum_sha256) VALUES(%s,%s,%s)",
                        (version, path.stem[5:], digest),
                    )
                verify(conn, items)
                database_bytes_after = conn.execute("SELECT pg_database_size(current_database())").fetchone()[0]
                database_growth = max(0, database_bytes_after - database_bytes_before)
                if args.allow_production and database_growth > args.max_growth_bytes:
                    raise RuntimeError(
                        f"BP09 production storage growth {database_growth} exceeds approved ceiling {args.max_growth_bytes}"
                    )
            print(f"BP09 migrations applied and verified; database={database}; bytes_before={database_bytes_before}; bytes_after={database_bytes_after}; growth_bytes={database_growth}; approval={args.approval_reference}")
        finally:
            conn.execute("SELECT pg_advisory_unlock(%s)", (LOCK_KEY,))
            conn.execute("RESET ROLE")


if __name__ == "__main__":
    main()
