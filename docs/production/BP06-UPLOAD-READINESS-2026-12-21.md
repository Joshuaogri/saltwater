# BP06 upload readiness — 21 December 2026

## Scope

This package prepares the BP06 Police Personnel structural core for a guarded
production Neon migration. It does not import the 500-person cohort. The
production workflow defaults to read-only preflight and requires an explicit
boolean confirmation, an exact database-size baseline, an approval reference
and a hard storage ceiling before it can write.

## Verified production baseline (read-only)

- Database: \`neondb\`, PostgreSQL \`180007\`, connected role \`neondb_owner\`.
- Database size: \`125,943,808\` bytes.
- BP03 people: \`9,000\`; current residences: \`9,000\`.
- BP05 authorised posts: \`524\`.
- BP06 migration ledger, personnel table and owner role: absent.
- No BP06 production writes were performed during this check.

The production workflow requires this exact byte baseline. If the database
changes before a run, the preflight stops and requires a new read-only review.

## Disposable validation

- GitHub Actions run: [BP06 disposable core validation #1](https://github.com/Joshuaogri/saltwater/actions/runs/50785042678).
- Result: success.
- PostgreSQL 18 disposable database growth: \`557,056\` bytes (\`0.5312 MiB\`).
- Production workflow growth ceiling: \`1,048,576\` bytes (\`1 MiB\`), providing a measured buffer above disposable growth.

## 500-person / Academy identity reconciliation

The seed-builder source code is prepared to map APF-001 through APF-034 one-to-one to the 34 candidate
slots \`SWPSEED-000419\` through \`SWPSEED-000452\` inside the existing 82 civilian
candidates. It preserves all 500 identities, the 418 sworn / 82 civilian split,
and keeps titles such as Dr. and Captain as display metadata rather than
canonical name components. The manual seed-build workflow regenerates the BP03 SQL materialisation from
that same canonical manifest so the JSON seed and SQL payload cannot drift.
The generated police JSON, Academy crosswalk, category-source checksum and BP03
SQL payload have not yet been refreshed on this branch; they remain gated on a
successful run of that seed-build workflow. Do not import the 500-person cohort
until its generated artifacts and tests pass.

The existing BP08 staffing lottery is not compatible with the Academy
crosswalk yet: it assigns those 34 candidate references to six non-Academy
civilian classifications and allocates the 10 \`SWPS-POS-TRAINING\` posts to
sworn officers, while BP05 says all 34 Academy incumbents are civilian. The
seed build therefore marks the staffing allocation blocked and the runtime
assignment runner fails closed until BP05/BP08 Academy post and civilian
classification mappings are reconciled. This does not block the empty BP06
schema migration; it blocks later staffing appointments.

## Explicit exclusions

- No 500-person BP03 identity import.
- No BP06 personnel dossier rows or service appointments.
- No change to the 9,000 residents/current residences.
- No filling of BP05 posts or BP08 unit memberships.
- No BP07 career, BP32 training enrolment or BP33 recruitment/HR records.
- No changes to BP01–BP05 migration ledgers.

## State

The repository work is on branch
\`bp06-production-upload-package-2026-12-21\`. It has not been merged to
\`main\`, and the guarded production workflow has not been run. A production
apply remains a separate explicit approval step.
