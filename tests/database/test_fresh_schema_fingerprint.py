import json
import tempfile
import unittest
from types import SimpleNamespace
from pathlib import Path

from scripts.fresh_migrate import _is_known_bp20_bp39_overlay
from scripts.fresh_schema_fingerprint import (
    FingerprintError, canonical_json, load_manifest, sha256_json,
    _strip_acl_entries, _strip_acl_privilege, _normalise_pre_0012_acl_overlay, _normalise_bp02_domain_routine_acl,
    _exclude_bp01_bp03_owner_ledgers, _exclude_bp03_sw_uns_verifier, PRE_0012_DOMAIN_SCHEMAS,
    PRE_0012_DOMAIN_SCHEMA_ACL_REMOVALS, PRE_0012_DOMAIN_ROLES, BP37_DOMAIN_ROUTINES,
    BP02_DOMAIN_ROUTINES, _normalise_bp39_runtime_read_grants,
    _exclude_bp39_domain_objects, BP39_DOMAIN_ROUTINES,
)


class FreshSchemaFingerprintTests(unittest.TestCase):

    def test_bp26_v20_accepts_only_the_exact_production_bp39_overlay(self):
        migration = SimpleNamespace(
            version=20,
            name="bp26_custody_handover_offer_records",
        )
        row = (
            20,
            "bp26_custody_handover_offer_records",
            "89142bd8bca08bb8b762036b41a5f7064533edba1d8ed6739bca2325ec0b3fb4",
            "18d9c56a15d1e7e33cddf6ab9e711c54446774d4489eedb546c04a8d825e1587",
            "8a0484bc2e01afeadaec553fbd51aa9db2ac7fe9",
            1322,
            "03d728e2a3aebec10442fa70a9bceaca580b65a639c790e82fb345d46ce58e80",
        )
        target = {
            "project_id": "misty-breeze-20463094",
            "branch_id": "br-still-cloud-bdvaw8u4",
            "database": "neondb",
            "connection_mode": "direct",
        }
        self.assertTrue(_is_known_bp20_bp39_overlay(
            migration, row, row[6],
            "2efda9a05611a063240e44cc355ac430db747858a7e7501e434a97a49737beb0",
            target,
        ))
        self.assertFalse(_is_known_bp20_bp39_overlay(
            migration, row, row[6],
            "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
            target,
        ))
        self.assertFalse(_is_known_bp20_bp39_overlay(
            migration, row, row[6],
            "2efda9a05611a063240e44cc355ac430db747858a7e7501e434a97a49737beb0",
            {**target, "connection_mode": "pooled"},
        ))

    def test_bp29_v21_accepts_only_the_same_exact_production_bp39_overlay(self):
        migration = SimpleNamespace(
            version=21,
            name="bp29_sentence_execution_record_contract",
        )
        row = (
            21,
            "bp29_sentence_execution_record_contract",
            "placeholder-checksum-validated-by-ledger",
            "placeholder-manifest-validated-by-ledger",
            "0123456789012345678901234567890123456789",
            1500,
            "03d728e2a3aebec10442fa70a9bceaca580b65a639c790e82fb345d46ce58e80",
        )
        target = {
            "project_id": "misty-breeze-20463094",
            "branch_id": "br-still-cloud-bdvaw8u4",
            "database": "neondb",
            "connection_mode": "direct",
        }
        self.assertTrue(_is_known_bp20_bp39_overlay(
            migration, row, row[6],
            "2efda9a05611a063240e44cc355ac430db747858a7e7501e434a97a49737beb0",
            target,
        ))
        self.assertFalse(_is_known_bp20_bp39_overlay(
            migration, row, row[6],
            "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
            target,
        ))
        self.assertFalse(_is_known_bp20_bp39_overlay(
            migration, row, row[6],
            "2efda9a05611a063240e44cc355ac430db747858a7e7501e434a97a49737beb0",
            {**target, "connection_mode": "pooled"},
        ))

    def test_bp39_read_grants_are_normalized_only_for_exact_runtime_consumer(self):
        catalogue = {
            "schemas": [
                ["sw_people", "sw_people_owner",
                 "{sw_people_owner=UC/sw_people_owner,sw_runtime_owner=U/sw_people_owner}"],
                ["sw_property", "sw_property_owner",
                 "{sw_property_owner=UC/sw_property_owner,sw_runtime_owner=U/sw_property_owner}"],
            ],
            "relations": [
                ["sw_core", "schema_migration", "r", "p", "sw_core_owner",
                 "{sw_core_owner=arwdDxtm/sw_core_owner,sw_runtime_owner=r/sw_core_owner}"],
                ["sw_core", "simulation_event", "r", "p", "sw_core_owner",
                 "{sw_core_owner=arwdDxtm/sw_core_owner,sw_runtime_owner=arx/sw_core_owner}"],
                ["sw_people", "population_counter", "r", "p", "sw_people_owner",
                 "{sw_people_owner=arwdDxtm/sw_people_owner,sw_runtime_owner=r/sw_people_owner}"],
            ],
        }
        _normalise_bp39_runtime_read_grants(catalogue)
        self.assertEqual(catalogue["schemas"][0][2], "{sw_people_owner=UC/sw_people_owner}")
        self.assertEqual(catalogue["schemas"][1][2], "{sw_property_owner=UC/sw_property_owner}")
        self.assertEqual(catalogue["relations"][0][5], "{sw_core_owner=arwdDxtm/sw_core_owner}")
        self.assertEqual(catalogue["relations"][1][5], "{sw_core_owner=arwdDxtm/sw_core_owner,sw_runtime_owner=ax/sw_core_owner}")
        self.assertEqual(catalogue["relations"][2][5], "{sw_people_owner=arwdDxtm/sw_people_owner}")

    def test_bp39_domain_overlay_requires_complete_table_and_routine_inventory(self):
        empty = {"relations": [], "routines": []}
        self.assertEqual(_exclude_bp39_domain_objects(empty), empty)
        partial = {
            "relations": [["sw_runtime", "checkpoint_manifest", "r", "p", "sw_runtime_owner",
                           "{sw_runtime_owner=arwdDxtm/sw_runtime_owner}"]],
            "routines": [],
        }
        with self.assertRaisesRegex(FingerprintError, "BP39 runtime overlay is incomplete"):
            _exclude_bp39_domain_objects(partial)
        self.assertEqual(len(BP39_DOMAIN_ROUTINES), 10)

    def test_canonical_json_is_independent_of_mapping_insertion_order(self):
        left = {"b": 2, "a": {"y": 1, "x": 0}}
        right = {"a": {"x": 0, "y": 1}, "b": 2}
        self.assertEqual(canonical_json(left), canonical_json(right))
        self.assertEqual(sha256_json(left), sha256_json(right))

    def test_loads_versioned_bootstrap_manifest(self):
        manifest = load_manifest()
        self.assertEqual(manifest["migration_version"], 1)
        self.assertEqual(manifest["schemas"], ["public", "sw_core"])
        self.assertEqual(
            sorted(manifest["roles"]),
            ["sw_core_owner", "sw_game_command", "sw_game_readonly",
             "sw_migration_executor", "sw_schema_verifier"],
        )
        self.assertEqual(manifest["extensions"], ["plpgsql"])
        self.assertEqual(manifest["pg_catalog_collations"], ["und-x-icu"])
        self.assertTrue(all(
            role["replication"] is False and role["bypassrls"] is False
            for role in manifest["roles"].values()
        ))

    def test_manifest_preserves_multiple_grants_for_one_role_pair(self):
        value = {
            "manifest_version": 1,
            "migration_version": 1,
            "schemas": ["public", "sw_core"],
            "roles": {"sw_core_owner": {}, "sw_migration_executor": {}},
            "role_memberships": [
                {"granted_role": "sw_core_owner", "member": "sw_migration_executor",
                 "admin_option": False, "inherit_option": False, "set_option": True},
                {"granted_role": "sw_core_owner", "member": "sw_migration_executor",
                 "admin_option": True, "inherit_option": False, "set_option": False},
            ],
            "extensions": ["plpgsql"],
            "pg_catalog_collations": ["und-x-icu"],
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "manifest.json"
            path.write_text(json.dumps(value), encoding="utf-8")
            self.assertEqual(len(load_manifest(path)["role_memberships"]), 2)

    def test_committed_manifests_preserve_expected_role_membership_grants(self):
        root = Path(__file__).resolve().parents[2]
        for version, expected_count in ((2, 3), (3, 3), (4, 5)):
            manifest_path = root / "db/schema-manifests" / f"{version:04d}.json"
            with self.subTest(manifest=manifest_path.name):
                manifest = load_manifest(manifest_path)
                self.assertEqual(len(manifest["role_memberships"]), expected_count)

    def test_rejects_unsorted_or_duplicate_schema_allowlist(self):
        value = {
            "manifest_version": 1,
            "migration_version": 1,
            "schemas": ["sw_core", "public"],
            "roles": {},
            "role_memberships": [],
            "extensions": ["plpgsql"],
            "pg_catalog_collations": ["und-x-icu"],
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "manifest.json"
            path.write_text(json.dumps(value), encoding="utf-8")
            with self.assertRaisesRegex(FingerprintError, "unique and sorted"):
                load_manifest(path)


    def test_pre_0012_overlay_removes_only_exact_reviewed_acl_entries(self):
        original = "{owner=UC/owner,sw_police_owner=U/sw_runtime_owner,reader=U/owner}"
        self.assertEqual(
            _strip_acl_entries(original, {"sw_police_owner=U/sw_runtime_owner"}, "schema sw_runtime"),
            "{owner=UC/owner,reader=U/owner}",
        )
        with self.assertRaisesRegex(FingerprintError, "Expected exactly one reviewed ACL entry"):
            _strip_acl_entries(original, {"sw_auth_owner=U/sw_people_owner"}, "schema sw_people")


    def test_bp02_geography_police_and_people_acl_overlays_are_removed(self):
        catalogue = {
            "relations": [
                ["sw_geo", "bp02_access_point", "r", "p", "sw_geo_owner", "{sw_police_owner=rx/sw_geo_owner}"],
                ["sw_geo", "bp02_node", "r", "p", "sw_geo_owner", "{sw_police_owner=rx/sw_geo_owner}"],
                ["sw_geo", "bp02_address", "r", "p", "sw_geo_owner", "{sw_police_owner=r/sw_geo_owner,sw_people_owner=rx/sw_geo_owner}"],
                ["sw_geo", "bp02_release", "r", "p", "sw_geo_owner", "{sw_police_owner=rx/sw_geo_owner}"],
                ["sw_geo", "bp02_segment", "r", "p", "sw_geo_owner", "{sw_police_owner=rx/sw_geo_owner}"],
            ],
            "database": [], "schemas": [], "columns": [], "types": [],
            "routines": [], "default_privileges": [], "languages": [],
        }
        _normalise_pre_0012_acl_overlay(catalogue, set(), only_groups={"relations"})
        self.assertEqual([row[5] for row in catalogue["relations"]], ["", "", "{sw_people_owner=rx/sw_geo_owner}", "", ""])

    def test_v12_keeps_bp35_core_grants_inside_global_fingerprint_projection(self):
        catalogue = {
            "schemas": [
                ["sw_core", "sw_core_owner", "{sw_police_owner=U/sw_core_owner,sw_police_personnel_owner=U/sw_core_owner,sw_hr_owner=U/sw_core_owner,sw_police_career_owner=U/sw_core_owner,sw_incident_owner=U/sw_core_owner,sw_professional_standards_owner=U/sw_core_owner,sw_people_owner=U/sw_core_owner}"],
                ["sw_runtime", "sw_runtime_owner", "{sw_police_owner=U/sw_runtime_owner,sw_police_personnel_owner=U/sw_runtime_owner,sw_training_owner=U/sw_runtime_owner,sw_hr_owner=U/sw_runtime_owner,sw_police_career_owner=U/sw_runtime_owner,sw_comms_owner=U/sw_runtime_owner,sw_incident_owner=U/sw_runtime_owner,sw_occurrence_owner=U/sw_runtime_owner,sw_professional_standards_owner=U/sw_runtime_owner,sw_people_owner=U/sw_runtime_owner}"],
            ],
            "relations": [
                ["sw_core", "event_type", "r", "p", "sw_core_owner", "{sw_police_owner=ar/sw_core_owner,sw_police_personnel_owner=ar/sw_core_owner,sw_hr_owner=ar/sw_core_owner,sw_police_career_owner=r/sw_core_owner,sw_incident_owner=ar/sw_core_owner,sw_professional_standards_owner=ar/sw_core_owner,sw_people_owner=r/sw_core_owner}"],
                ["sw_core", "simulation_event", "r", "p", "sw_core_owner", "{sw_police_owner=arx/sw_core_owner,sw_runtime_owner=ax/sw_core_owner,sw_police_personnel_owner=a/sw_core_owner,sw_hr_owner=arx/sw_core_owner,sw_police_career_owner=arx/sw_core_owner,sw_incident_owner=arx/sw_core_owner,sw_professional_standards_owner=a/sw_core_owner,sw_people_owner=arx/sw_core_owner}"],
                ["sw_core", "event_type_event_type_id_seq", "S", "p", "sw_core_owner", "{sw_core_owner=rwU/sw_core_owner,sw_police_personnel_owner=rU/sw_core_owner,sw_hr_owner=rU/sw_core_owner,sw_police_owner=rU/sw_core_owner}"],
                ["sw_core", "simulation_event_event_id_seq", "S", "p", "sw_core_owner", "{sw_runtime_owner=rU/sw_core_owner,sw_police_personnel_owner=rU/sw_core_owner,sw_police_owner=rU/sw_core_owner,sw_hr_owner=rU/sw_core_owner,sw_police_career_owner=rU/sw_core_owner,sw_incident_owner=rU/sw_core_owner,sw_people_owner=rU/sw_core_owner}"],
                ["sw_runtime", "state", "r", "p", "sw_runtime_owner", "{sw_police_owner=r/sw_runtime_owner,sw_police_personnel_owner=r/sw_runtime_owner,sw_training_owner=r/sw_runtime_owner,sw_hr_owner=r/sw_runtime_owner,sw_police_career_owner=r/sw_runtime_owner,sw_comms_owner=r/sw_runtime_owner,sw_incident_owner=r/sw_runtime_owner,sw_occurrence_owner=r/sw_runtime_owner,sw_professional_standards_owner=r/sw_runtime_owner,sw_people_owner=r/sw_runtime_owner}"],
            ],
            "columns": [
                ["sw_core", "simulation_event", 1, "event_id", "bigint", True, "", "", "", "", "", "{sw_police_owner=rx/sw_core_owner,sw_runtime_owner=r/sw_core_owner,sw_police_personnel_owner=rx/sw_core_owner,sw_professional_standards_owner=rx/sw_core_owner}", ""],
                ["sw_runtime", "state", 1, "singleton", "smallint", True, "", "", "", "", "", "{sw_police_owner=w/sw_runtime_owner,sw_police_personnel_owner=w/sw_runtime_owner,sw_hr_owner=w/sw_runtime_owner,sw_police_career_owner=w/sw_runtime_owner,sw_training_owner=w/sw_runtime_owner,sw_professional_standards_owner=w/sw_runtime_owner}", ""],
            ],
            "database": [["neondb", "neondb_owner", 0, "", "", "", "", "{sw_property_owner=C/neondb_owner,saltwater_website_reader=c/neondb_owner,saltwater_player_api=c/neondb_owner}"]],
            "types": [], "routines": [], "default_privileges": [], "languages": [],
        }
        _normalise_pre_0012_acl_overlay(catalogue, {"sw_police_owner"})
        self.assertEqual(catalogue["schemas"][0][2], "{sw_police_owner=U/sw_core_owner,sw_people_owner=U/sw_core_owner}")
        self.assertEqual(catalogue["relations"][0][5], "{sw_police_owner=r/sw_core_owner,sw_people_owner=r/sw_core_owner}")
        self.assertEqual(catalogue["relations"][1][5], "{sw_police_owner=a/sw_core_owner,sw_runtime_owner=x/sw_core_owner,sw_people_owner=arx/sw_core_owner}")
        self.assertEqual(catalogue["relations"][2][5], "{sw_police_owner=rU/sw_core_owner}")
        self.assertEqual(catalogue["relations"][3][5], "{sw_police_owner=rU/sw_core_owner,sw_people_owner=rU/sw_core_owner}")
        self.assertEqual(catalogue["columns"][0][11], "{sw_police_owner=rx/sw_core_owner}")
        self.assertEqual(catalogue["database"][0][7], "{saltwater_website_reader=c/neondb_owner,saltwater_player_api=c/neondb_owner}")
        self.assertEqual(catalogue["schemas"][1][2], "{sw_people_owner=U/sw_runtime_owner}")
        self.assertEqual(catalogue["columns"][1][11], "")


    def test_v11_removes_the_preexisting_police_owner_event_type_acl_completely(self):
        catalogue = {
            "schemas": [],
            "relations": [
                ["sw_core", "event_type", "r", "p", "sw_core_owner", "{sw_police_owner=a/sw_core_owner,sw_police_personnel_owner=ar/sw_core_owner,sw_hr_owner=ar/sw_core_owner,sw_police_career_owner=r/sw_core_owner,sw_incident_owner=ar/sw_core_owner,sw_professional_standards_owner=ar/sw_core_owner,sw_people_owner=r/sw_core_owner}"],
            ],
            "database": [], "columns": [], "types": [], "routines": [],
            "default_privileges": [], "languages": [],
        }
        _normalise_pre_0012_acl_overlay(catalogue, set())
        self.assertEqual(catalogue["relations"][0][5], "{sw_people_owner=r/sw_core_owner}")

    def test_bp03_sw_uns_schema_grant_is_retained_in_global_baseline(self):
        acl = "{sw_people_owner=UC/sw_people_owner,sw_game_command=U/sw_people_owner,sw_game_readonly=U/sw_people_owner,sw_schema_verifier=U/sw_people_owner,sw_names_owner=U/sw_people_owner,sw_police_personnel_owner=U/sw_people_owner,sw_auth_owner=U/sw_people_owner,sw_hr_owner=U/sw_people_owner,sw_comms_owner=U/sw_people_owner,sw_incident_owner=U/sw_people_owner,sw_occurrence_owner=U/sw_people_owner,sw_professional_standards_owner=U/sw_people_owner}"
        catalogue = {
            "schemas": [["sw_people", "sw_people_owner", acl]],
            "database": [], "relations": [], "columns": [], "types": [],
            "routines": [], "default_privileges": [], "languages": [],
        }
        _normalise_pre_0012_acl_overlay(catalogue, set(), only_groups={"schemas"})
        self.assertEqual(
            catalogue["schemas"][0][2],
            "{sw_people_owner=UC/sw_people_owner,sw_game_command=U/sw_people_owner,sw_game_readonly=U/sw_people_owner,sw_schema_verifier=U/sw_people_owner,sw_names_owner=U/sw_people_owner}",
        )

    def test_bp03_sw_uns_verifier_is_removed_only_when_exact(self):
        definition = """CREATE OR REPLACE FUNCTION sw_people.assert_sw_uns_person_exists(p_person_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'sw_people'
AS $function$
BEGIN
  IF p_person_id IS NULL THEN
    RAISE EXCEPTION 'BP03 SW-UNS person identity must be a numeric person ID'
      USING ERRCODE='22023';
  END IF;

  PERFORM 1 FROM sw_people.person WHERE person_id=p_person_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'BP03 person does not exist: person ID %',p_person_id
      USING ERRCODE='23503';
  END IF;
END
$function$
"""
        row = ["sw_people", "assert_sw_uns_person_exists", "p_person_id bigint",
            "f", "void", "plpgsql", "v", False, True, False,
            ["search_path=pg_catalog, sw_people"], "sw_people_owner",
            "{sw_people_owner=X/sw_people_owner,sw_names_owner=X/sw_people_owner}",
            definition]
        catalogue = {"routines": [row]}
        _exclude_bp03_sw_uns_verifier(catalogue)
        self.assertEqual(catalogue["routines"], [])

        row[13] = definition + "\\n-- unexpected change"
        catalogue = {"routines": [row]}
        with self.assertRaisesRegex(FingerprintError, "BP03 SW-UNS person verifier"):
            _exclude_bp03_sw_uns_verifier(catalogue)

    def test_bp02_location_record_schema_usage_is_normalized_exactly(self):
        catalogue = {
            "schemas": [[
                "sw_geo", "sw_geo_owner",
                "{sw_geo_owner=UC/sw_geo_owner,sw_game_command=U/sw_geo_owner,sw_game_readonly=U/sw_geo_owner,sw_schema_verifier=U/sw_geo_owner,sw_names_owner=U/sw_geo_owner,sw_people_owner=U/sw_geo_owner,sw_police_owner=U/sw_geo_owner,sw_incident_owner=U/sw_geo_owner,sw_occurrence_owner=U/sw_geo_owner}",
            ]],
            "database": [], "relations": [], "columns": [], "types": [],
            "routines": [], "default_privileges": [], "languages": [],
        }
        _normalise_pre_0012_acl_overlay(catalogue, {"sw_police_owner"}, only_groups={"schemas"})
        self.assertEqual(
            catalogue["schemas"][0][2],
            "{sw_geo_owner=UC/sw_geo_owner,sw_game_command=U/sw_geo_owner,sw_game_readonly=U/sw_geo_owner,sw_schema_verifier=U/sw_geo_owner,sw_names_owner=U/sw_geo_owner,sw_people_owner=U/sw_geo_owner}",
        )

    def test_bp37_removes_only_its_added_core_event_insert_privilege(self):
        original = "{sw_core_owner=arwdDxtm/sw_core_owner,sw_runtime_owner=ax/sw_core_owner}"
        self.assertEqual(
            _strip_acl_privilege(original, "sw_runtime_owner", "sw_core_owner", "a", "relation sw_core.simulation_event"),
            "{sw_core_owner=arwdDxtm/sw_core_owner,sw_runtime_owner=x/sw_core_owner}",
        )
        with self.assertRaisesRegex(FingerprintError, "Expected exactly one a privilege"):
            _strip_acl_privilege("{sw_runtime_owner=x/sw_core_owner}", "sw_runtime_owner", "sw_core_owner", "a", "relation sw_core.simulation_event")


    def test_bp01_and_bp03_owner_ledger_tables_are_outside_global_projection(self):
        catalogue = {
            "relations": [
                ["sw_names", "bp01_schema_migration", "r", "p", "sw_names_owner", "{}"],
                ["sw_names", "bp01_schema_migration_pkey", "i", "p", "sw_names_owner", "{}"],
                ["sw_names", "entity_type_contract", "r", "p", "sw_names_owner", "{}"],
                ["sw_people", "bp03_schema_migration", "r", "p", "sw_people_owner", "{}"],
                ["sw_people", "bp03_schema_migration_pkey", "i", "p", "sw_people_owner", "{}"],
            ],
            "columns": [
                ["sw_names", "bp01_schema_migration", 1, "version"],
                ["sw_names", "entity_type_contract", 1, "entity_type"],
                ["sw_people", "bp03_schema_migration", 1, "version"],
            ],
            "constraints": [["sw_names", "bp01_schema_migration", "bp01_pk"], ["sw_people", "bp03_schema_migration", "bp03_pk"]],
            "indexes": [["sw_names", "bp01_schema_migration", "bp01_schema_migration_pkey"], ["sw_people", "bp03_schema_migration", "bp03_schema_migration_pkey"]],
            "triggers": [], "policies": [], "rules": [], "partitioned_tables": [],
            "sequences": [], "types": [["sw_names", "bp01_schema_migration"], ["sw_people", "bp03_schema_migration"]],
            "enum_labels": [], "partitions": [], "publication_tables": [],
        }
        _exclude_bp01_bp03_owner_ledgers(catalogue)
        self.assertEqual([(r[0], r[1]) for r in catalogue["relations"]], [("sw_names", "entity_type_contract")])
        self.assertEqual([(r[0], r[1]) for r in catalogue["columns"]], [("sw_names", "entity_type_contract")])
        self.assertEqual(catalogue["constraints"], [])
        self.assertEqual(catalogue["indexes"], [])
        self.assertEqual(catalogue["types"], [])

    def test_bp02_resolver_routines_have_exact_definition_hashes_and_owner_acls(self):
        self.assertEqual(
            BP02_DOMAIN_ROUTINES[("sw_geo", "resolve_bp02_location", "p_location_ref text")],
            {
                "return_type": "integer",
                "owner": "sw_geo_owner",
                "acl": "{sw_geo_owner=X/sw_geo_owner,sw_game_command=X/sw_geo_owner,sw_game_readonly=X/sw_geo_owner}",
                "definition_sha256": "8281004e032382ec363386802f3224c17597b6910e59f64c84d35cc67bedda03",
            },
        )
        self.assertEqual(
            BP02_DOMAIN_ROUTINES[("sw_geo", "resolve_bp02_location_record", "p_location_ref text")]["return_type"],
            "jsonb",
        )

    def test_bp02_people_consumer_acl_overlay_is_normalized_only_for_location_resolver(self):
        key = ("sw_geo", "resolve_bp02_location", "p_location_ref text")
        base = BP02_DOMAIN_ROUTINES[key]["acl"]
        with_people = base[:-1] + ",sw_people_owner=X/sw_geo_owner}"
        self.assertEqual(_normalise_bp02_domain_routine_acl(key, with_people), base)
        with self.assertRaises(FingerprintError):
            _normalise_bp02_domain_routine_acl(key, base[:-1] + ",unexpected=X/sw_geo_owner}")

    def test_bp37_bp08_temporal_reader_grant_is_exact(self):
        self.assertEqual(
            BP37_DOMAIN_ROUTINES[("get_active_temporal_configuration", "")],
            "{sw_runtime_owner=X/sw_runtime_owner,sw_game_command=X/sw_runtime_owner,sw_game_readonly=X/sw_runtime_owner,sw_police_owner=X/sw_runtime_owner}",
        )

    def test_bp33_hr_schema_is_an_exact_reviewed_domain_overlay(self):
        owner, acl = PRE_0012_DOMAIN_SCHEMAS["sw_hr"]
        self.assertEqual(owner, "sw_hr_owner")
        self.assertEqual(acl, {
            "sw_hr_owner=UC/sw_hr_owner",
            "sw_game_command=U/sw_hr_owner",
            "sw_game_readonly=U/sw_hr_owner",
            "sw_police_owner=U/sw_hr_owner",
        })
        self.assertEqual(
            PRE_0012_DOMAIN_SCHEMA_ACL_REMOVALS["sw_police"],
            {"sw_hr_owner=U/sw_police_owner", "sw_game_readonly=U/sw_police_owner", "sw_comms_owner=U/sw_police_owner", "sw_incident_owner=U/sw_police_owner", "sw_occurrence_owner=U/sw_police_owner", "sw_professional_standards_owner=U/sw_police_owner", "sw_police_investigation_owner=UC/sw_police_owner"},
        )

    def test_bp03_knowledge_writer_grants_on_shared_objects_are_normalized(self):
        catalogue = {
            "schemas": [
                ["sw_core", "sw_core_owner", "{sw_core_owner=UC/sw_core_owner,sw_police_personnel_owner=U/sw_core_owner,sw_hr_owner=U/sw_core_owner,sw_police_career_owner=U/sw_core_owner,sw_incident_owner=U/sw_core_owner,sw_professional_standards_owner=U/sw_core_owner,sw_people_owner=U/sw_core_owner}"],
                ["sw_runtime", "sw_runtime_owner", "{sw_runtime_owner=UC/sw_runtime_owner,sw_police_owner=U/sw_runtime_owner,sw_police_personnel_owner=U/sw_runtime_owner,sw_training_owner=U/sw_runtime_owner,sw_hr_owner=U/sw_runtime_owner,sw_police_career_owner=U/sw_runtime_owner,sw_comms_owner=U/sw_runtime_owner,sw_incident_owner=U/sw_runtime_owner,sw_occurrence_owner=U/sw_runtime_owner,sw_professional_standards_owner=U/sw_runtime_owner,sw_people_owner=U/sw_runtime_owner}"],
            ],
            "relations": [
                ["sw_core", "event_type", "r", "p", "sw_core_owner", "{sw_core_owner=arwdDxtm/sw_core_owner,sw_police_owner=ar/sw_core_owner,sw_police_personnel_owner=ar/sw_core_owner,sw_hr_owner=ar/sw_core_owner,sw_police_career_owner=r/sw_core_owner,sw_incident_owner=ar/sw_core_owner,sw_professional_standards_owner=ar/sw_core_owner,sw_people_owner=r/sw_core_owner}"],
                ["sw_core", "simulation_event", "r", "p", "sw_core_owner", "{sw_core_owner=arwdDxtm/sw_core_owner,sw_runtime_owner=ax/sw_core_owner,sw_police_owner=arx/sw_core_owner,sw_police_personnel_owner=a/sw_core_owner,sw_hr_owner=arx/sw_core_owner,sw_police_career_owner=arx/sw_core_owner,sw_incident_owner=arx/sw_core_owner,sw_professional_standards_owner=a/sw_core_owner,sw_people_owner=arx/sw_core_owner}"],
                ["sw_core", "simulation_event_event_id_seq", "S", "p", "sw_core_owner", "{sw_core_owner=rwU/sw_core_owner,sw_runtime_owner=rU/sw_core_owner,sw_police_owner=rU/sw_core_owner,sw_police_personnel_owner=rU/sw_core_owner,sw_hr_owner=rU/sw_core_owner,sw_police_career_owner=rU/sw_core_owner,sw_incident_owner=rU/sw_core_owner,sw_people_owner=rU/sw_core_owner}"],
                ["sw_runtime", "state", "r", "p", "sw_runtime_owner", "{sw_runtime_owner=arwdDxtm/sw_runtime_owner,sw_police_owner=r/sw_runtime_owner,sw_police_personnel_owner=r/sw_runtime_owner,sw_training_owner=r/sw_runtime_owner,sw_hr_owner=r/sw_runtime_owner,sw_police_career_owner=r/sw_runtime_owner,sw_comms_owner=r/sw_runtime_owner,sw_incident_owner=r/sw_runtime_owner,sw_occurrence_owner=r/sw_runtime_owner,sw_professional_standards_owner=r/sw_runtime_owner,sw_people_owner=r/sw_runtime_owner}"],
            ],
        }
        _normalise_pre_0012_acl_overlay(catalogue, set(), only_groups={"schemas", "relations"})
        self.assertIn("sw_people_owner=U/sw_core_owner", catalogue["schemas"][0][2])
        self.assertIn("sw_people_owner=U/sw_runtime_owner", catalogue["schemas"][1][2])
        self.assertTrue(all("sw_people_owner=" in row[5] for row in catalogue["relations"]))

    def test_player_api_default_select_grant_is_removed_from_pre_v12_baseline(self):
        catalogue = {"default_privileges": [
            ["neondb_owner", "public", "r", "{saltwater_player_api=r/neondb_owner}"]
        ]}
        _normalise_pre_0012_acl_overlay(catalogue, set(), only_groups={"default_privileges"})
        self.assertEqual(catalogue["default_privileges"], [])

    def test_player_api_public_schema_grant_is_removed_from_pre_v12_baseline(self):
        catalogue = {"schemas": [
            ["public", "pg_database_owner",
             "{pg_database_owner=UC/pg_database_owner,=U/pg_database_owner,saltwater_player_api=U/pg_database_owner}"]
        ]}
        _normalise_pre_0012_acl_overlay(catalogue, set(), only_groups={"schemas"})
        self.assertEqual(
            catalogue["schemas"][0][2],
            "{pg_database_owner=UC/pg_database_owner,=U/pg_database_owner}",
        )

    def test_missing_pre_v12_police_event_grants_are_tolerated(self):
        catalogue = {"relations": [
            ["sw_core", "simulation_event", "r", "p", "sw_core_owner", "{sw_core_owner=arwdDxtm/sw_core_owner,sw_people_owner=arx/sw_core_owner,sw_police_personnel_owner=a/sw_core_owner,sw_hr_owner=arx/sw_core_owner,sw_police_career_owner=arx/sw_core_owner,sw_incident_owner=arx/sw_core_owner,sw_professional_standards_owner=a/sw_core_owner,sw_runtime_owner=ax/sw_core_owner}"],
        ]}
        _normalise_pre_0012_acl_overlay(catalogue, set(), only_groups={"relations"})
        self.assertEqual(catalogue["relations"][0][5], "{sw_core_owner=arwdDxtm/sw_core_owner,sw_people_owner=arx/sw_core_owner,sw_runtime_owner=x/sw_core_owner}")

    def test_bp02_routine_acl_overlay_is_normalized_by_exact_signature(self):
        row = ["sw_geo", "resolve_bp02_location", "p_location_ref text"] + [""] * 9 + [
            "{sw_geo_owner=X/sw_geo_owner,sw_game_command=X/sw_geo_owner,sw_game_readonly=X/sw_geo_owner,sw_occurrence_owner=X/sw_geo_owner,sw_people_owner=X/sw_geo_owner}"
        ]
        catalogue = {"routines": [row]}
        _normalise_pre_0012_acl_overlay(catalogue, set(), only_groups={"routines"})
        self.assertEqual(
            catalogue["routines"][0][12],
            "{sw_geo_owner=X/sw_geo_owner,sw_game_command=X/sw_geo_owner,sw_game_readonly=X/sw_geo_owner}",
        )

    def test_domain_overlay_includes_new_investigation_and_professional_standards_owners(self):
        self.assertEqual(
            set(PRE_0012_DOMAIN_SCHEMAS),
            {"sw_auth", "sw_comms", "sw_crime", "sw_governance", "sw_hr",
             "sw_incident", "sw_police", "sw_professional_standards",
             "sw_property", "sw_training"},
        )
        self.assertTrue({
            "sw_comms_owner", "sw_crime_owner", "sw_incident_owner",
            "sw_occurrence_owner", "sw_police_investigation_owner",
            "sw_professional_standards_owner",
        }.issubset(PRE_0012_DOMAIN_ROLES))

    def test_v12_manifest_declares_exact_production_owner_catalogue(self):
        root = Path(__file__).resolve().parents[2]
        manifest = load_manifest(root / "db/schema-manifests/0012.json")
        self.assertEqual(manifest["migration_version"], 12)
        self.assertEqual(
            manifest["schemas"],
            ["public", "sw_core", "sw_geo", "sw_names", "sw_people", "sw_runtime"],
        )
        self.assertEqual(
            sorted(manifest["roles"]),
            ["sw_core_owner", "sw_game_command", "sw_game_readonly", "sw_geo_owner",
             "sw_migration_executor", "sw_names_owner", "sw_people_owner",
             "sw_police_owner", "sw_runtime_owner", "sw_schema_verifier"],
        )
        self.assertEqual(manifest["extensions"], ["pg_trgm", "plpgsql"])
        self.assertEqual(len(manifest["role_memberships"]), 9)

    def test_rejects_unknown_manifest_version(self):
        value = {
            "manifest_version": 2,
            "migration_version": 1,
            "schemas": ["public", "sw_core"],
            "roles": {},
            "role_memberships": [],
            "extensions": ["plpgsql"],
        }
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "manifest.json"
            path.write_text(json.dumps(value), encoding="utf-8")
            with self.assertRaisesRegex(FingerprintError, "Unsupported"):
                load_manifest(path)


if __name__ == "__main__":
    unittest.main()
