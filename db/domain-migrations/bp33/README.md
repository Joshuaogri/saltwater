# BP33 SQL source proposal archive

This directory preserves the recovered historical BP33 PostgreSQL source proposals. It is not an ordered BP33 production migration chain and must not be applied by filename order.

Recovered files:
- `0111_bp33_minimum_hr_leave_attendance_interface.sql`
- `0132_bp33_work_rest_policy_registry.sql`
- `0134_bp33_controlled_work_rest_policy_writer.sql`
- `0262_bp33_opening_police_employment_baseline.sql`
- `0268_bp33_opening_police_work_rest_policy.sql`
- `0285_bp33_civilian_assignment_attributes.sql`
- `0286_bp33_civilian_employment_start_writer.sql`
- `0287_bp33_civilian_requisition_register.sql`
- `0288_bp33_civilian_candidate_evidence.sql`
- `0289_bp33_civilian_weekly_shift_register.sql`

All ten files were recovered byte-for-byte from historical parent commit `777ad61ff589f2f9b25702c05934d281531dba91`. This proves historical source recovery only, not current-schema compatibility or production approval.

The prior `.github/workflows/bp33-civilian-postgres.yml` is explicitly disabled and references legacy `db/proposals/` paths. BP33 needs a reconciled owner migration chain, dependency/ACL review, a current disposable PostgreSQL workflow and its SQL acceptance tests before any production installation. No BP33 production schema or records are changed by this archive.

## Recovered historical employment foundation

The historical global migration `db/migrations/0030_bp33_npc_employment_population_integration.sql` has been recovered byte-for-byte from historical parent commit `777ad61ff589f2f9b25702c05934d281531dba91` into `source-proposals/0030_bp33_npc_employment_population_integration.sql` (Git blob `442d95bdf064d862686cbd15ceaa9df13ba1b338`). This closes the source-recovery gap only. The historical migration also alters BP04 staff-role objects; that cross-owner section must be separated before it can become a BP33-owned migration.

## Recovered historical employment foundation

The historical global migration `db/migrations/0030_bp33_npc_employment_population_integration.sql` has been recovered byte-for-byte from historical parent commit `777ad61ff589f2f9b25702c05934d281531dba91` into `source-proposals/0030_bp33_npc_employment_population_integration.sql` (Git blob `442d95bdf064d862686cbd15ceaa9df13ba1b338`). This closes the source-recovery gap only. The historical migration also alters BP04 staff-role objects; that cross-owner section must be separated before it can become a BP33-owned migration.

## Unresolved foundation dependency

The recovered 0111 HR interface explicitly preflights for `sw_hr.employment` and `sw_hr.employment_event`; it does not create either relation. The recovered 0030 source supplies those relations, but it is a historical mixed-owner migration, not yet an approved BP33 owner migration. The recovered 0030 source supplies those relations, but it is a historical mixed-owner migration, not yet an approved BP33 owner migration. The recovered 0262 opening police employment writer and 0286 civilian employment writer also write to `sw_hr.employment`, while 0262 requires matching `employment_started` events. The current BP04 staff-role link is not a substitute: it stores a `bp33_employment_ref` string but does not own employment episodes. No BP33 employment-base migration is present in this archive or the current numbered owner-migration tree.

Therefore do not apply 0111, 0262, 0285–0289, or BP08's HR-dependent readers until the canonical BP33 employment/employment-event foundation is recovered or designed, schema-reviewed, and validated in disposable PostgreSQL. The base contract must reconcile all referenced columns, keys, employment lifecycle semantics, event immutability, employer/person foreign keys, temporal rules, and access grants. Do not infer a production schema from runtime query fragments.
