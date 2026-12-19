# BP03 production runtime privilege recheck — 2026-12-19

Target: production project `misty-breeze-20463094`, branch `br-small-frog-bdu9xqr9`, database `neondb`.
Method: read-only PostgreSQL privilege checks using `has_table_privilege`, `has_schema_privilege`, and `has_function_privilege` for `saltwater_runtime_app`. No grants or application objects were changed.

## Findings

- Effective INSERT, UPDATE and DELETE access exists on **67 base tables and 8 views** (75 relations total). There are 76 relations with SELECT access. No TRUNCATE, REFERENCES or TRIGGER privileges were found. The earlier 66-permission summary needs reconciliation: this fresh catalog query counts 67 base tables and should supersede that provisional count pending source-query comparison.
- The role has no CREATE privilege in any of the 11 non-system schemas inspected.
- It has USAGE on 9 schemas; it lacks USAGE on `sw_governance` and `sw_names`.
- It can EXECUTE 49 of 120 user-schema functions, distributed as follows:

| Schema | Executable | Total |
|---|---:|---:|
| sw_auth | 1 | 7 |
| sw_core | 4 | 4 |
| sw_geo | 0 | 4 |
| sw_governance | 0 | 3 |
| sw_names | 31 | 45 |
| sw_people | 1 | 23 |
| sw_player | 1 | 2 |
| sw_police | 4 | 14 |
| sw_runtime | 7 | 18 |

## Writable relation inventory

The following 75 relations return effective INSERT, UPDATE, DELETE, or TRUNCATE privilege for `saltwater_runtime_app`:

| Schema | Relations |
|---|---|
| sw_auth | audit, oauth_authorization_code, permission_grant, policy_version, principal, principal_role, session |
| sw_core | blueprint_owner_registry, canonical_record, canonical_record_current, canonical_record_event, canonical_record_integrity, canonical_record_outbox, event_person_ref, event_spatial_ref, event_type, record_reference_namespace_contract, record_schema_contract, simulation_event, world_config |
| sw_geo | bp02_access_point, bp02_address, bp02_bridge_connector, bp02_district, bp02_feature, bp02_neighbourhood, bp02_node, bp02_parcel, bp02_release, bp02_road, bp02_route, bp02_route_node, bp02_route_segment, bp02_schema_migration, bp02_segment, entity, source_archive, version |
| sw_ops | schema_migration, storage_operation |
| sw_people | person, person_movement_summary, person_relevance_promotion, person_residence, person_residence_history, person_routine, person_routine_current, person_simulation_history, person_simulation_state, person_simulation_summary, population_counter, population_history, population_qualification_history, population_state, population_summary, profile_history, residence |
| sw_player | identity_binding, profile |
| sw_police | bp10_access_point_mapping_resolution, bp10_access_point_mapping_review, bp10_release_gameworld_approval, career_episode, lifecycle_event, patrol_access_node_connector, personnel, player_career_status, recruit_intake, recruit_supervisor_authorisation |
| sw_runtime | bp02_identity_map, event_work, event_work_attempt, event_work_prerequisite, schedule, state |

## Interpretation and remaining work

This confirms the broad effective write surface, but does not establish that every privilege is unnecessary. Some writes may be required by current runtime flows or SECURITY DEFINER function call paths. The repository's runtime SQL must be mapped to this inventory before proposing a least-privilege change. In particular, BP03's canonical person/residence writers must be assessed separately from legacy `sw_people` relations and from unrelated BP02, authentication, police, and runtime tables.

No permission changes are authorized or performed. Do not revoke privileges based only on this inventory. The schema-only dump and full migration-baseline reconciliation remain independent cutover blockers.
