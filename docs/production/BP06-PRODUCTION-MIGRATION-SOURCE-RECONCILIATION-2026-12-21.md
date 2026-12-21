# BP06 production migration-source reconciliation — 21 December 2026

**Repository:** `Joshuaogri/saltwater`, audited `main` HEAD `4b14ce89ba89df356d7ead0bcdcd16f86facf815`  
**Neon:** project `misty-breeze-20463094`, production branch `br-still-cloud-bdvaw8u4`, database `neondb`  
**Branch for recovery work:** `bp06/reconcile-production-migration-source`  
**Disposition:** production contains the 500-person BP06 cohort and three BP06 ledger entries; current repository migration source is not reproducible against that ledger. Read-only inspection only; no Neon writes.

## 1. Live production facts

The BP06 ledger contains these contiguous entries:

| Version | Migration name | Recorded SHA-256 |
|---|---|---|
| 1 | `bp06_personnel_dossier_and_service_history` | `5a106bd962f0304d7bb828be46576b95ebf82a67c36571d42860681737cc1efd` |
| 2 | `bp06_opening_personnel_cohort` | `673d238cc4141a475a306073156418a85019d19a87c1398a0ceb0efe09288d63` |
| 3 | `bp06_stopped_bootstrap_guard` | `93e17c6563ec5e1fc1563dda99821e05c6f9eb5c8aadc54a3e0088387f5bf6d4` |

The current `main` tree contains only `0001_bp06_personnel_dossier_and_service_history.sql` and its README in `db/domain-migrations/bp06/`. The current file's independently calculated SHA-256 is `06ce6bf97740af4db9dc475065bca1c7594f9cc17d4c5492a897793da71aca57`, which does **not** match the production v1 ledger checksum. Source files for production versions 2 and 3 are absent from the current BP06 migration directory.

Production catalogue checks establish:

- 500 `sw_police.personnel` rows, 500 canonical BP03 person links and 500 distinct current service numbers.
- 500 service engagements, 500 service events and 500 service-number history rows.
- One `OPENING-POLICE-500` cohort with 500 manifest entries and 500 member rows.
- Cohort composition: 398 `sworn_officer`, 20 `reserve`, 82 `civilian_employee`.
- 34 academy file references, all classified as `academy_personnel_file`, owned by BP32.
- Zero current rows in `personnel_supervision_link`; do not infer that recruit supervision is populated.
- The live personnel table has a `service_number` projection column and a history-insert trigger/function `apply_service_number_projection()`. The current repository v1 SQL does not define that column or projection trigger.
- The production cohort provisioner has six parameters: members, source, actor, authority, approval reference and manifest SHA-256. The current repository has no matching provisioner source file.

## 2. Confirmed missing production capability

The original BP06 acceptance `tests/pkg001/bp06_service_career_continuity_acceptance.sql` explicitly calls:

`sw_police.replace_personnel_service_number(uuid,text,bigint,text,text,text,text,text)`

A read-only `to_regprocedure` check confirms that function is **absent** from production. The old service-number history and projection exist, but controlled replacement is not installed. The historical source is `db/proposals/0116_bp06_controlled_service_number_replacement.sql` at source commit `7b4bb87ecf4d77b1520f34167883da344e2bf5c7`. It must be dependency-reviewed before extraction; do not apply it directly.

Further live-interface checks show why the historical function cannot be replayed unchanged:

- Production `personnel_service_event` has no `event_id` column; the historical proposal inserts one.
- Production has no `PERSONNEL_SERVICE_CHANGED` event type.
- `sw_police_personnel_owner` owns BP06 tables and can read, but cannot insert into, `sw_core.event_type` or `sw_core.simulation_event`. No BP01 event-writer function is exposed in the inspected `sw_core`/ `sw_runtime` function catalogue.
- The historical acceptance references `personnel_service_current` and `career_episode`; both are absent from the inspected production schema. That acceptance is therefore not a direct production-schema test as currently written.

A safe implementation must use an approved BP01 event-writing contract or explicitly define a bounded BP06-local event boundary with owner approval. Do not silently grant BP06 broad write access to BP01 tables or skip the event-provenance requirement.

## 3. Recovered historical BP06 source evidence

At historical source commit `7b4bb87ecf4d77b1520f34167883da344e2bf5c7`, the following BP06 proposals exist:

- `0024_bp06_personnel_service_records.sql` — service engagement, service event, BP03 population qualification trigger, service-number history and supervision links. It references `sw_auth.principal` and the BP03 population writer; extract only after owner-interface review.
- `0033_bp06_opening_personnel_cohort.sql` — opening cohort and bootstrap logic. Its historical provisioner signature and manifest contract do not match the six-argument production function. It also replaces the shared runtime event guard; do not replay wholesale.
- `0116_bp06_controlled_service_number_replacement.sql` — controlled number replacement; production function is currently absent.
- `0233_bp06_personnel_file_reference_index.sql` — metadata-only personnel-file reference index. Its permission, event and retention dependencies must be reconciled against BP38/BP42.
- `0004_recruit_entry.sql` — mixed PKG-003 source creating schemas, player/recruitment/career structures and personnel. It is not a safe BP06 migration and must not be replayed.

## 4. Required recovery order

1. Recover the exact source that produced production ledger v1, or explicitly design a forward-only replacement after recording why exact source cannot be recovered. Do not overwrite checksums or fabricate historical ledger entries.
2. Recover and reconcile the exact v2 opening-cohort and v3 stopped-bootstrap-guard sources. Compare their SQL and function signatures with the live catalogue; historical proposal `0033` is evidence, not proof of exact production source.
3. Reconcile the current migration runner and tests so a disposable run verifies all three applied versions, owner/grant boundaries, current schema fingerprint and idempotent replay.
4. Restore controlled service-number replacement as a separately reviewed BP06 migration, including current-number uniqueness, historical-number reservation, idempotency, current-tick/runtime rules, command-role-only execution and the existing AT03 acceptance.
5. Reconcile the 34 BP32 academy file references to their authoritative academy personnel files; preserve BP32 ownership and do not copy source documents into BP06.
6. Verify the full 500-member manifest and all personnel rows without creating duplicate BP03 people or changing BP05 posts.
7. Run a read-only production preflight only after repository source and live schema parity pass.

## 5. Hard safety boundary

This branch records recovery evidence. It does not modify Neon. No production migration, import, personnel update, service-number replacement, role change, or schema change is authorised by this document. Do not make the schema manifest pass by omitting legitimate `sw_police` or `sw_property` schemas. Keep BP01–BP05 ledgers untouched.


## 6. Checksum recovery result

The recovered historical candidate files were independently hashed as raw UTF-8 SQL. None matches any of the three production ledger checksums:

| Candidate source | Raw SHA-256 |
|---|---|
| Historical `0024_bp06_personnel_service_records.sql` | `01157dc9dce401f1d8cc053135a2c47f9c6a4b14a1bad3d7b3b747c6105a5167` |
| Historical `0033_bp06_opening_personnel_cohort.sql` | `df1c7da3ad821338291d0cd9df2c3a550feb28362cee76300967fe2b1ed0f412` |
| Historical `0116_bp06_controlled_service_number_replacement.sql` | `6e9a1bece518c792ba27538e768f9071eae4d8507be9dc1ec56922166b7b918a` |
| Historical `0233_bp06_personnel_file_reference_index.sql` | `45998eb18f6dfd8a78142996b89c32396398d9b1c381745d147ddbcbe5e61ff0` |
| Current repository `0001_bp06_personnel_dossier_and_service_history.sql` | `06ce6bf97740af4db9dc475065bca1c7594f9cc17d4c5492a897793da71aca57` |

The exact source for production versions 1–3 was subsequently recovered from the existing branch `bp06-production-upload-package-2026-12-21`. All three source files were independently hashed and exactly match the production ledger checksums. The earlier conclusion in this section is superseded by the recovery recorded below.


## 7. Exact source recovery and restoration

The source branch `bp06-production-upload-package-2026-12-21` contains the exact applied files:

| Production version | Recovered source file | Verified raw SHA-256 |
|---|---|---|
| 1 | `db/domain-migrations/bp06/0001_bp06_personnel_dossier_and_service_history.sql` | `5a106bd962f0304d7bb828be46576b95ebf82a67c36571d42860681737cc1efd` |
| 2 | `db/domain-migrations/bp06/0002_bp06_opening_personnel_cohort.sql` | `673d238cc4141a475a306073156418a85019d19a87c1398a0ceb0efe09288d63` |
| 3 | `db/domain-migrations/bp06/0003_bp06_stopped_bootstrap_guard.sql` | `93e17c6563ec5e1fc1563dda99821e05c6f9eb5c8aadc54a3e0088387f5bf6d4` |

These exact files, the matching README, and the BP06 runner have been restored to `bp06/reconcile-production-migration-source`. The cohort manifest builder, provisioning script, academy crosswalk data, relevant SQL/Python acceptance fixtures and guarded BP06 workflows were also restored from that package branch.

The restored disposable workflow initially expected three contiguous BP06 ledger rows. The service-number replacement capability was then added as migration 0004. The cohort provisioner is intentionally compatible with either the production three-migration baseline or the four-migration validation baseline: cohort creation depends only on 0001–0003, while 0004 is an independent runtime capability. The disposable validation applies all four and exercises the replacement function before running the 500-member manifest and cohort integration tests.

No Neon operation was performed during source recovery. No Vercel or Render operation was performed. This branch is a recovery/PR candidate; `main` has not been changed or merged.
