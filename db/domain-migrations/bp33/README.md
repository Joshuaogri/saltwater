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
