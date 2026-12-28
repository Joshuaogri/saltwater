# BP26 — Custody and Detention: criterion evidence register

**Updated:** 28 December 2026  
**Repository:** `Joshuaogri/saltwater`, `main`  
**Production target:** Neon project `misty-breeze-20463094`, branch `production` (`br-still-cloud-bdvaw8u4`), database `neondb`

## Production installation

- Global migration 0018 remains installed and contains the original BP26 custody-episode record contract.
- BP42 migrations 0016 and 0017 remain installed.
- Global migration **0019** is installed. It creates the BP26-owned custody facility and cell-profile tables, seeds one fictional facility and four cells, and grants only the BP02 parcel access required by the BP26 owner.
- Global migration **0020** is installed. It registers the restricted BP26 `custody.handover_offer` record contract in the canonical BP38 record store.
- The global core-owned fingerprint deliberately excludes the police-owned `sw_police` schema. `scripts/fresh_migrate.py` now verifies the BP26 police-owner overlay separately: table owner and column contract, BP02 parcel SELECT/REFERENCES grants, exact facility/cell inventory, source parcel status, and serving Custody Management staffing.
- Guarded installation workflow [52295472720](https://github.com/Joshuaogri/saltwater/actions/runs/52295472720) completed successfully. The later idempotent verification workflow [52296836891](https://github.com/Joshuaogri/saltwater/actions/runs/52296836891) passed and correctly skipped reapplying migration 0020.

## Verified production state

| Item | Neon result |
|---|---:|
| Global migration | 20 |
| BP42 migration | 17 |
| BP26 custody facility profiles | 1 |
| BP26 cell profiles | 4 |
| Facility capacity | 8 places |
| Accessible cells | 1 |
| Serving, verified Custody Management staff | 10 |
| BP26 custody episode records | 0 |
| BP26 handover-offer records | 0 |
| BP39 checkpoint manifests | 8 |
| BP39 domain-record manifests | 0 |
| Database size at latest read-only check | 158,072,832 bytes (158.073 MB) |

**Facility:** Saltwater Central Custody Centre (`SW-CUSTODY-FAC-001`), linked to canonical BP02 parcel `SWP-000F036946B17757` and unit `SWPS-UNIT-CUSTODY`.

**Cell inventory:**
- `CELL-A01`: capacity 2, accessible, STANDARD.
- `CELL-A02`: capacity 2, STANDARD.
- `CELL-B01`: capacity 2, SEPARATION-A.
- `CELL-B02`: capacity 2, SEPARATION-B.

No detainees, custody episodes, or handover offers were fabricated or seeded.

## Test evidence

- BP26 custody, safeguarding and justice bridge: **70/70 passed**, workflow [52296728963](https://github.com/Joshuaogri/saltwater/actions/runs/52296728963).
- BP30 governance focused suite: **27/27 passed**, workflow [52296569953](https://github.com/Joshuaogri/saltwater/actions/runs/52296569953).
- Disposable PostgreSQL validation applied migrations 0019 and 0020, verified the facility/cell owner overlay and handover-offer contract, ran BP26 custody-store/player-interface/cell-resolver regressions, and compiled the runtime modules.
- Read-only production SQL exercised the same cell-profile and NPC receiving-officer selection queries used by the runtime. The selected cell was operational and the query resolved a serving, verified custody officer.

## Acceptance criteria

| Criterion | Status | Evidence and remaining limitation |
|---|---|---|
| AT-01 Custody episode and arrest linkage | **PASS** | Stable BP26 custody contract links BP03 person, case and BP25 arrest. Existing canonical record namespace and grants are installed. No live episode is present because no legitimate custody intake has occurred. |
| AT-02 Handover decision | **PASS** | Production application composition now supplies an NPC Director resolver that selects an actually assigned, serving Custody Management officer. Accepted, rejected and redirected offers are persisted under the BP38 `custody.handover_offer` contract; rejected/redirected outcomes do not create HELD episodes. |
| AT-03 Booking and identity | **PARTIAL** | BP03-linked identity snapshot and BP30 correction gate remain. A live custody authority grant and a production identity-discrepancy reconciliation sample are absent. |
| AT-04 Detention authority | **PARTIAL** | BP30 durable decision-authorisation resolver is now composed by default and fails closed. Production currently has no custody-scoped BP30 authority grants, so no detention authority can be accepted until a properly approved governance grant exists. |
| AT-05 Custody clock and reviews | **PARTIAL** | Canonical BP37 tick/pause remains authoritative. BP26 now schedules REVIEW_DUE and EXPIRED authority snapshots on canonical ticks. Full review workflow, BP41 notification and production authority samples remain. |
| AT-06 Capacity and placement | **PARTIAL** | Facility/cell data and production cell resolver are installed and verified. Person-specific placement assessment source/resolver is not yet composed; special accessibility/separation requirements therefore cannot be claimed as fully evidenced. |
| AT-07 Risk and safeguarding | **PARTIAL** | Welfare checks, safeguarding events and overdue escalation persist. BP41 notifications and follow-up lifecycle are not yet durably connected. |
| AT-08 Healthcare and welfare | **PARTIAL** | BP12 reference-only incident/referral route exists. Responder dispatch acknowledgement and downstream healthcare outcome closure remain. |
| AT-09 Communication and access | **PARTIAL** | BP41 reference-only notice interface exists. Production mailbox authorization, recipient directory, durable message delivery and visit execution/restriction lifecycle remain. |
| AT-10 Property, incidents and movement | **PARTIAL** | Property/movement snapshots and BP12 incident references exist. Durable BP23 exhibit linkage and production incident acknowledgements remain. |
| AT-11 Release and transfer | **PARTIAL** | Authority-gated release and BP28/BP29 bridge logic exist. Durable BP29 sentence-execution resolver and hospital/court attendance transfer workflows remain. |
| AT-12 Handover, security and recovery | **PARTIAL** | BP42 grants and BP39 migration 0001 are installed; disposable checkpoint capture/restore evidence passes. Production still has no domain-record manifests (0) and BP43 formal acceptance review remains outstanding. |

## Remaining completion work

1. Create and approve the required BP30 custody-scoped governance grants; do not invent authority holders or bypass the decision register.
2. Add a person-specific custody placement assessment source and resolver.
3. Complete durable BP41 mailbox, notification, acknowledgement and visit workflows.
4. Complete BP12 responder dispatch acknowledgement and healthcare outcome closure.
5. Complete BP23 exhibit linkage and BP29 durable sentence execution plus hospital/court attendance transfers.
6. Extend BP39 domain-record checkpoint capture to include registered record types with zero records, then capture and validate a production BP26 checkpoint without fabricating detainees.
7. Complete BP43 formal evidence review and acceptance.

**Verdict:** BP26 migrations 0019 and 0020 are installed and independently verified in production Neon. Core custody intake, cell selection, NPC handover and handover-offer persistence are implemented and tested. The blueprint is **not yet fully complete**: AT-03 through AT-12 remain partial for the reasons above.
