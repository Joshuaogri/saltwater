# BP06 opening police cohort provisioning

**Purpose:** link the 500-person opening police cohort to existing BP03 canonical identities, preserving the 34 Academy personnel files inside the 82-person civilian cohort.

## Authoritative source and category reconciliation

The opening police population is exactly 500:

- 398 sworn officers;
- 20 reserves (a BP06 personnel refinement of the BP03 sworn cohort);
- 82 civilian employees;
- 34 Academy employees within those 82 civilians, leaving 48 other civilian employees.

The Academy seed maps APF-001–APF-034 one-to-one to civilian BP03 candidate refs SWPSEED-000419–SWPSEED-000452. Canonical name components are title-free and match the BP03 seed. Honorifics remain in the Academy source record. The BP06 cohort manifest carries the APF reference for each of those 34 candidates.

## Repository implementation

- db/domain-migrations/bp06/0001_bp06_personnel_dossier_and_service_history.sql creates the BP06 dossier, service engagement/event, service-number history, supervision and personnel-file-reference structures. The current service number is projected from append-only service-number history.
- db/domain-migrations/bp06/0002_bp06_opening_personnel_cohort.sql creates the opening cohort register/member crosswalk and the guarded provisioning function.
- runtime/build_bp06_opening_personnel_cohort_manifest.py builds the deterministic 500-member manifest from the police seed, category overlay, Academy crosswalk and staffing allocation.
- data/people/saltwater-opening-bp06-personnel-cohort-v1.json contains the generated manifest and source checksums.
- scripts/provision_bp06_opening_cohort.py performs read-only preflight and a separate explicitly guarded transaction.
- .github/workflows/bp06-production-restore.yml applies only the BP06 schema.
- .github/workflows/bp06-production-cohort-provisioning.yml provisions the 500 BP06 dossiers only after the BP03 identities already exist.
- .github/workflows/bp06-disposable-core-validation.yml validates the two-migration stream and provisions the exact generated manifest on disposable PostgreSQL.

## Provisioning behaviour

The function requires exactly 500 unique candidate refs and service numbers, the 418/82 high-level split, exactly 20 reserves, and exactly 34 APF file references mapped to civilian candidates 419–452. It requires every candidate to resolve to an existing BP03 person with active police-service population state. It requires the BP05 runtime singleton to remain at tick zero with bootstrap open.

For each member it creates:
- one BP06 personnel dossier;
- one active primary service engagement;
- one append-only appointment event;
- one service-number history event, which updates the current service-number projection;
- one cohort member crosswalk row.

For each of the 34 Academy members it also creates one restricted BP06 personnel-file reference to the BP32-owned APF record. The approval reference, actor and authority references are retained in the cohort register and service provenance.

The operation is atomic and idempotent. A changed manifest, changed provenance, incomplete existing cohort or partial pre-existing BP06 records is rejected.

## Explicit exclusions

This operation does not:
- create or rename BP03 people;
- alter BP03 population state or population counters;
- create residences;
- fill BP05 authorised posts;
- create BP07 career episodes or progression decisions;
- create BP08 unit membership or duty assignments;
- create BP32 courses, enrolments, attendance or qualifications;
- create BP33 HR/payroll/recruitment records;
- create empty owner schemas or replay historical mixed-domain migrations.

The 110-person progression pool and BP08 post assignments remain separate staffing decisions. The Academy cohort is not an additional 34 people.

## Production gates

1. BP06 schema restore (migrations 0001–0002) — manual workflow, confirmation false by default, exact Neon baseline and 1 MiB schema-growth guard.
2. BP03 identity materialisation plus BP01 canonical name reservations — separate manual workflow, confirmation false by default, 9,000-person baseline, exact name-collision preflight and 5 MiB growth guard.
3. BP06 cohort provisioning — separate manual workflow, confirmation false by default, requires all 500 BP03 identities and tick-zero bootstrap, 5 MiB growth guard.

No production write has been made. The current two-migration disposable workflow has not yet run, so this package is prepared but not yet verified for production upload.
