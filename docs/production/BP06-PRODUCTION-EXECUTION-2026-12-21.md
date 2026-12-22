# BP06 production execution record — 21 December 2026

**Repository:** `Joshuaogri/saltwater`  
**Source branch:** `bp06-production-upload-package-2026-12-21`  
**Production Neon:** project `misty-breeze-20463094`, branch `br-still-cloud-bdvaw8u4`, database `neondb`  
**Disposition:** BP06 personnel core, approved opening 500-person cohort and service-number replacement migration are installed and independently verified in production. The four-migration BP06 stream is complete.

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
| 4 | `bp06_production_service_number_replacement` | `be33189d6fb7ac156896fd229ba00812db7fb371bdc135a9ba3f378db8b3b5f2` |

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
| BP06 migration ledger versions | 4 |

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

The original production upload package was prepared on `bp06-production-upload-package-2026-12-21`. The corrected migration runner, guarded workflow, reserve-policy decision and final production execution record were subsequently reconciled and merged into `main` through [PR #10](https://github.com/Joshuaogri/saltwater/pull/10). The merge commit is `7881649d936d63675d81dc06fb93d372d21fc927`; post-merge validation run [#50860710769](https://github.com/Joshuaogri/saltwater/actions/runs/50860710769) passed.

The final production BP06 migration ledger is **4/4**, not 3/3. The 3/3 count was the required pre-migration-0004 baseline used by the guarded migration workflow; migration 0004 was then applied and independently verified, bringing the production ledger to 4/4.

No additional Vercel build, deployment or redeployment was requested or performed for the BP06 reconciliation. At the post-merge check, neither Saltwater Vercel project showed a deployment for the merge commit. This record does not authorize any future Vercel operation.

**Production result:** BP06 Stage A, BP03 Stage B and BP06 Stage C are complete and verified in Neon. This record covers the installed BP06 core and opening cohort; it does not claim that downstream BP07/BP08 or every later BP06 integration is complete.


## Migration 0004 installation and postflight — 21 December 2026

Migration 0004 is installed in production. The corrected, guarded workflow completed successfully in run [50858633067](https://github.com/Joshuaogri/saltwater/actions/runs/50858633067). A fresh direct read-only Neon verification confirms:
- database size: 128,753,664 bytes, with zero growth from the 0004 operation;
- BP06 migration ledger: 4 rows, latest version 4;
- 9,500 canonical people, 9,000 current residences and population counter 9,500;
- 524 BP05 authorised posts;
- 500 BP06 personnel, active engagements, appointment events, service-number history rows and cohort links;
- 34 BP32 Academy file references; zero person-to-person supervision links;
- replacement function present, owned by `sw_police_personnel_owner`;
- `sw_game_command` has EXECUTE and schema USAGE; `sw_game_readonly` and PUBLIC do not have EXECUTE;
- personnel owner has `UPDATE(singleton)` only for the runtime lock and cannot update world tick or bootstrap state.

The migration operation did not import another cohort or change population data. The opening cohort already provisioned remains unchanged.


## Final reconciliation addendum — 21 December 2026

### Migration runner and workflow

- The corrected migration runner now checks that the executing role is already a member of each required owner role. It does not attempt to grant itself membership or request ADMIN OPTION. Missing membership fails closed with an actionable error.
- The guarded production workflow checks out the selected GitHub ref rather than silently checking out `main`, ensuring the validated runner is the runner actually executed.
- The workflow's preflight expects BP06 ledger 3/3 before migration 0004; its postflight expects 4/4. This is intentional and reflects the single migration this workflow is permitted to apply.
- Regression tests cover existing role membership (accepted without GRANT) and missing membership (rejected without GRANT).

### Opening reserve policy cross-reference

The 20 reserve personnel are part of, not additional to, the approved 500-person opening cohort. The opening allocation is 398 sworn officers, 20 reserves and 82 civilian employees. The 20 reserve places are not assignments to additional authorised posts and do not create BP05 post-fill or BP08 unit-assignment records. See `docs/blueprint/decisions/SW-POL-002-opening-police-reserve-establishment.md` and the opening cohort manifest. This record documents the approved opening allocation only; changes to reserve strength or deployment require the owning policy/establishment process.

### Current verified production state

| Check | Result |
|---|---:|
| BP06 migration ledger | 4/4 |
| Personnel dossiers | 500 |
| Active engagements | 500 |
| Appointment events | 500 |
| Service-number history | 500 |
| Cohort-member links | 500 |
| Academy file references (BP32-owned) | 34 |
| Supervision links | 0; no supervisor identities fabricated |
| Replacement function | Present; BP06 owner; command-only EXECUTE |
| Database bytes | 128,753,664 |
| Migration 0004 database growth | 0 bytes |

Direct Neon read-only verification on 21 December 2026 independently confirmed the production state and access controls. No additional production write or personnel import is authorised by this documentation update.


## Final repository reconciliation record

- Reconciliation PR: [#10](https://github.com/Joshuaogri/saltwater/pull/10), merged.
- Merge commit on `main`: `7881649d936d63675d81dc06fb93d372d21fc927`.
- Post-merge validation: [GitHub Actions run #50860710769](https://github.com/Joshuaogri/saltwater/actions/runs/50860710769), successful.
- The production migration workflow's 3/3 preflight is a deliberate prerequisite check before applying migration 0004; the resulting production ledger is 4/4.
- This document correction is documentation-only. It makes no database changes, performs no personnel import and does not authorize a Vercel build or deployment.
