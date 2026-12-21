# BP06 production execution record — 21 December 2026

**Repository:** `Joshuaogri/saltwater`  
**Source branch:** `bp06-production-upload-package-2026-12-21`  
**Production Neon:** project `misty-breeze-20463094`, branch `br-still-cloud-bdvaw8u4`, database `neondb`  
**Disposition:** BP06 personnel core and the approved opening 500-person cohort are installed and independently verified in production.

## 1. Production sequence

- **Stage A — schema foundation:** completed. BP06 migrations 0001 and 0002 installed the personnel dossier, service engagement/event history, service-number history, supervision link, file-reference index and opening-cohort structures.
- **Stage B — BP03 canonical police identities:** completed separately. Exactly 500 canonical police identities were added to BP03, bringing total people from 9,000 to 9,500. Current residences remain 9,000 and BP05 authorised posts remain 524.
- **Guard correction — migration 0003:** completed. The production world is in runtime state 0, not state 1. The BP06 provisioning guard and read-only preflight now accept runtime state 0 or 1, while still requiring no player, bootstrap open and world tick 0. The already-applied migration 0002 was preserved byte-for-byte and its checksum was verified against the production ledger.
- **Stage C — BP06 personnel cohort:** completed after the corrected guard passed read-only checks. The exact approved 500-member manifest was provisioned.

## 2. BP06 production migration ledger

| Version | Migration | SHA-256 |
|---:|---|---|
| 1 | `bp06_personnel_dossier_and_service_history` | `5a106bd962f0304d7bb828be46576b95ebf82a67c36571d42860681737cc1efd` |
| 2 | `bp06_opening_personnel_cohort` | `673d238cc4141a475a306073156418a85019d19a87c1398a0ceb0efe09288d63` |
| 3 | `bp06_stopped_bootstrap_guard` | `93e17c6563ec5e1fc1563dda99821e05c6f9eb5c8aadc54a3e0088387f5bf6d4` |

Migration 0002 remains unchanged after application. Migration 0003 is an additive, separately checksummed `CREATE OR REPLACE FUNCTION` correction.

## 3. Exact Stage C result

The approved manifest has 500 members:
- 398 sworn officers;
- 20 reserves;
- 82 civilian employees, including 34 Academy employees;
- 34 Academy personnel-file references, APF-001 through APF-034.

Production now contains:
- 500 BP06 personnel dossiers;
- 500 active service engagements;
- 500 appointment service events;
- 500 issued service-number history rows;
- 34 BP32 Academy personnel-file references;
- 1 opening cohort record;
- 500 opening cohort-member links.

Service numbers run from `SWP-00000001` through `SWP-00000500`; all 500 personnel projections match their cohort-member service numbers.

## 4. Production postflight

Read-only verification after the committed Stage C transaction confirmed:

| Check | Verified result |
|---|---:|
| Total canonical people | 9,500 |
| Current residences | 9,000 |
| Population counter | 9,500 |
| BP05 authorised posts | 524 |
| BP03 opening police identities | 500 |
| BP06 personnel dossiers | 500 |
| Active service engagements | 500 |
| Appointment events | 500 |
| Service-number history rows | 500 |
| Academy file references | 34 |
| Opening cohort records | 1 |
| Cohort-member links | 500 |
| Supervision links | 0 |
| BP06 migration ledger versions | 3 |

Runtime remained unchanged and safe: state 0, no player present, bootstrap open, world tick 0. The provisioning function remains owned by `sw_police_personnel_owner`.

Database size immediately before Stage C was 127,115,264 bytes and after was 128,745,472 bytes. Measured growth was **1,630,208 bytes (1.55 MiB)**, below the 5 MiB cohort guard.

## 5. Ownership and scope boundaries preserved

- BP03 remains the owner of canonical person identity and population. Stage C created no people and changed no population counters or residences.
- BP05 remains the owner of ranks, positions, hierarchy and authorised posts. No post was filled or assigned.
- BP08 unit assignments were not created.
- No personnel supervision links were fabricated.
- The 34 Academy staff are included within the 82 civilian employees; they are not additional people.
- BP06 created personnel dossiers and service records only.

## 6. Repository and deployment boundary

The corrected source is held on the feature branch named above. The production database has the complete three-migration BP06 stream and the verified 500-person cohort. The feature PR remains separate from `main`; no Vercel build, deployment, redeployment or merge-triggered Vercel operation was performed as part of this production sequence.

**Production result:** BP06 Stage A, BP03 Stage B and BP06 Stage C are complete and verified in Neon. This record covers the installed BP06 core and opening cohort; it does not claim that downstream BP07/BP08 or every later BP06 integration is complete.


## Additive migration 0004 readiness — read-only check, 21 December 2026

The repository now contains BP06 migration 0004 for controlled service-number replacement. Its PostgreSQL 18 disposable acceptance has passed, including exact replay, conflicting replay rejection, historical-number reservation, current-tick/runtime checks and command-only ACL verification.

Production has **not** received migration 0004. A fresh read-only Neon check found:
- database size: 128,753,664 bytes;
- BP06 migration ledger: 3 rows, latest version 3;
- 9,500 canonical people, 9,000 current residences and population counter 9,500;
- 524 BP05 authorised posts;
- 500 BP06 personnel, engagements, appointment events, service-number history rows and cohort links;
- 34 BP32 Academy file references; zero person-to-person supervision links;
- replacement function absent;
- `sw_game_command` does not yet have `USAGE` on `sw_police`; `sw_police_personnel_owner` already has only the required `UPDATE(singleton)` runtime lock privilege.

The updated guarded production workflow defaults to read-only. Applying 0004 requires its explicit confirmation input, exact current database-size baseline, growth ceiling and approval reference. No cohort import or other data change is part of that operation.
