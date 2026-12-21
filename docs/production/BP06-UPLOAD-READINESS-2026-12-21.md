# BP06 upload readiness — 21 December 2026

**Repository:** Joshuaogri/saltwater  
**Work branch:** bp06-production-upload-package-2026-12-21  
**Production Neon:** project misty-breeze-20463094, branch br-still-cloud-bdvaw8u4, database neondb  
**Disposition:** BP06 implementation and full disposable PostgreSQL 18 validation passed. The guarded Stage A schema restore is prepared for production upload; it has not been applied. No BP06 or BP03 production write has been made.

## 1. Opening 500-person reconciliation

The police cohort is exactly 500 identities, not 500 plus the Academy staff.

| Cohort | Count | BP06 personnel category |
|---|---:|---|
| Sworn officers excluding reserves | 398 | sworn_officer |
| Reserves | 20 | reserve |
| Civilian employees | 82 | civilian_employee |
| **Total** | **500** | |
| Academy employees included within civilian 82 | 34 | civilian_employee |
| Other civilian employees | 48 | civilian_employee |

The BP03 category allocation remains 418 sworn and 82 civilian. BP06 refines 20 of the 418 sworn identities as reserves; it does not create 20 additional people.

The 34 Academy personnel records APF-001–APF-034 are crosswalked to civilian candidate identities SWPSEED-000419–SWPSEED-000452. Their canonical, title-free names are reconciled to the BP03 identity seed. Honorifics remain in the Academy source record; they do not create additional people or become name components.

## 2. Repository assets now prepared

- data/people/saltwater-opening-police-person-seed-v1.json — 500 canonical identity candidates.
- data/people/saltwater-opening-police-person-category-allocation-v1.json — 418 sworn / 82 civilian overlay bound to the exact seed blob.
- data/people/saltwater-opening-academy-personnel-seed-v1.json — 34 APF-to-candidate crosswalk.
- data/people/saltwater-opening-police-initial-staffing-allocation-v1.json — 500-person staffing source; post assignment remains separately gated.
- data/people/saltwater-opening-bp06-personnel-cohort-v1.json — deterministic 500-member BP06 manifest, including 20 reserves, 34 APF references and service numbers SWP-00000001–SWP-00000500.
- db/seed/bp03_opening_police_identity_materialisation.sql — regenerated embedded 500-person payload, with production baseline, approval and growth guards.
- runtime/build_bp06_opening_personnel_cohort_manifest.py and tests/pkg001/test_bp06_opening_personnel_cohort_manifest.py — deterministic builder and tests.
- scripts/preflight_bp03_opening_police_identities.py — read-only production preflight for BP03/BP01 identity materialisation.
- scripts/provision_bp06_opening_cohort.py — read-only preflight and guarded BP06 cohort provisioner.

The live BP01 name registry was checked against the 500 police candidate names using its own normalizer and similarity function. The check found **0 exact collisions and 0 near-collisions above 0.90** against the active person-name registry. The repository preflight repeats that check immediately before any future BP03 import.

## 3. BP06 schema stream

Independent BP06 migration stream:

1. db/domain-migrations/bp06/0001_bp06_personnel_dossier_and_service_history.sql
   - personnel dossiers, service engagements/events, service-number history, supervision links and personnel-file reference index;
   - current service number is a projection of append-only service-number history.
2. db/domain-migrations/bp06/0002_bp06_opening_personnel_cohort.sql
   - opening cohort manifest and 500-member crosswalk;
   - guarded, idempotent sw_police.provision_opening_personnel_cohort(...);
   - links only to existing BP03 police identities;
   - creates 500 personnel dossiers, 500 active service engagements, 500 appointment events, 500 service-number history rows and 34 Academy file references.

The BP06 owner receives only the read/reference access required to link BP03 people and read population state. It can lock the BP05 runtime singleton through column-level UPDATE(singleton) only; it cannot update world_tick or bootstrap_open. The cohort function requires untouched tick-zero bootstrap.

## 4. Guarded production workflows

### Stage A — BP06 schema restore

.github/workflows/bp06-production-restore.yml

- Manual dispatch only; confirmation defaults false.
- Applies BP06 migrations 0001–0002 only.
- No 500-person cohort import and no BP03 population changes.
- Uses the recorded Neon baseline of 125,943,808 bytes and a 1 MiB growth ceiling; the baseline must be rechecked before dispatch.
- Postflight expects the BP06 tables and function to exist but all BP06 personnel/cohort tables to remain empty.

### Stage B — BP03 police identities and BP01 name reservations

.github/workflows/bp03-production-police-identity-import.yml

- Manual dispatch only; confirmation defaults false.
- Requires the existing 9,000-person/9,000-residence baseline, population counter 9,000, 524 BP05 posts, no existing police identity source refs, 9,000 active person-name reservations, no name collisions and tick-zero bootstrap.
- Imports 500 canonical BP03 people and reserves their canonical names through the BP01 owner function.
- The SQL checks the exact database-size baseline, records the approval reference in event reasons and enforces the supplied growth ceiling.
- The default expected size is only the pre-BP06-schema baseline. If Stage A has run first, the operator must supply the exact current byte size from a fresh read-only check.

### Stage C — BP06 personnel cohort

.github/workflows/bp06-production-cohort-provisioning.yml

- Manual dispatch only; confirmation defaults false.
- Requires BP06 migrations 0001–0002 and all 500 BP03 police identities to exist and be active.
- For production, it verifies 9,500 people, 9,000 current residences, population counter 9,500, 524 BP05 posts, 500 active police identities, the runtime tick-zero gate and the BP06 owner privilege boundary.
- The 5 MiB ceiling applies to the BP06 cohort transaction.
- It creates no BP03 people, no residences, no population-counter changes, no BP05 post assignments and no BP08 unit memberships.

All three stages are separate guarded actions. A confirmation for one stage does not authorise another.

## 5. Important remaining boundary

The 500-person BP03 identity import is a separate prerequisite. It is not yet present in production: current Neon still has the 9,000-person resident population, not the 9,500-person combined opening population. The BP06 cohort workflow will refuse to run until the 500 BP03 identities and BP01 name reservations are present.

The opening staffing allocation still has a separate BP08 post-mapping issue involving Academy posts and training positions. BP06 cohort provisioning deliberately does not fill posts or assign units; do not treat personnel creation as proof that BP08 staffing allocation is complete.

## 6. Validation and production status

- Current two-migration BP06 disposable workflow passed on PostgreSQL 18 in GitHub Actions run [#50798028478](https://github.com/Joshuaogri/saltwater/actions/runs/50798028478).
- Both BP06 migrations applied; schema growth measured **745,472 bytes (0.7109 MiB)**, below the 1 MiB schema ceiling.
- BP06 integrity checks passed for canonical BP03 person references, append-only service events and service-number history, temporal supervision constraints, owner boundaries and immutable personnel identity.
- Invalid cohort cases (499 members, incorrect category split, wrong service number and missing BP03 identity) were rejected without leaving partial personnel rows.
- The exact 500-member manifest then provisioned successfully in disposable PostgreSQL: 500 personnel dossiers, 500 active service engagements, 500 appointment events, 500 service-number history rows, 34 Academy file references, one cohort record and 500 cohort-member links.
- Cohort transaction growth measured **1,458,176 bytes (1.3906 MiB)**, below the 5 MiB cohort ceiling. The read-only rerun recognised the exact manifest and was idempotent.
- The disposable fixtures confirmed BP06 did not create or modify canonical BP03 people as part of schema migration; the cohort provisioning test linked only the 500 pre-existing BP03 identities.
- A postflight signature mismatch in the BP06 production restore workflow was corrected to the actual six-argument function. The core integrity test's dollar quoting and two invalid-input test calls were also corrected before the passing run.
- Current Neon was rechecked read-only: **125,943,808 bytes**, 9,000 people, 9,000 current residences, population counter 9,000, 524 BP05 authorised posts; BP06 ledger and personnel table are absent. No production rows or schemas were written.

**Disposition:** the BP06 package is disposable-validated and ready for the guarded schema-upload stage after the branch is merged to `main`. Production Stage A remains a separate manually confirmed operation; Stage B BP03 identity materialisation and Stage C 500-person BP06 cohort provisioning remain separately gated. The disposable measurements are guard evidence, not a guarantee that production growth will be identical.
