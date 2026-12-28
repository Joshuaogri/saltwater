# BP26 — Custody and Detention: criterion evidence register

**Updated:** 28 December 2026  
**Repository:** `Joshuaogri/saltwater`, `main`  
**Production target:** Neon project `misty-breeze-20463094`, branch `production` (`br-still-cloud-bdvaw8u4`), database `neondb`

## Production installation

- Global migration 0018 remains installed and contains the original BP26 custody-episode record contract.
- BP42 migrations 0016 and 0017 remain installed. BP39 domain migration 0002 is now installed.
- Global migration **0019** is installed. It creates the BP26-owned custody facility and cell-profile tables, seeds one fictional facility and four cells, and grants only the BP02 parcel access required by the BP26 owner.
- Global migration **0020** is installed. It registers the restricted BP26 `custody.handover_offer` record contract in the canonical BP38 record store. BP39 migration **0002** is installed and includes registered record types with zero current records in checkpoint domain manifests.
- The global core-owned fingerprint deliberately excludes the police-owned `sw_police` schema. `scripts/fresh_migrate.py` now verifies the BP26 police-owner overlay separately: table owner and column contract, BP02 parcel SELECT/REFERENCES grants, exact facility/cell inventory, source parcel status, and serving Custody Management staffing.
- Guarded BP26 facility/cell/handover installation and verification workflow [52302250153](https://github.com/Joshuaogri/saltwater/actions/runs/52302250153) completed successfully. It revalidated migrations 0019/0020 and the production facility, cells, staffing and zero-custody-record state; applying migration 0020 was correctly skipped because it was already installed. Read-only production preflight [52301920419](https://github.com/Joshuaogri/saltwater/actions/runs/52301920419) also passed.

## Verified production state

| Item | Neon result |
|---|---:|
| Global migration | 20 |
| BP42 migration | 17 |
| BP39 migration | 2 |
| BP26 record-schema contracts | 2 |
| BP26 permission grants | 18 |
| BP26 custody facility profiles | 1 |
| BP26 cell profiles | 4 |
| Facility capacity | 8 places |
| Accessible cells | 1 |
| Serving, verified Custody Management staff | 10 |
| BP26 custody episode records | 0 |
| BP26 handover-offer records | 0 |
| BP39 checkpoint manifests | 9 |
| BP39 domain-record manifests | 14 |
| BP39 custody domain groups | 2 |
| BP30 custody authority grants / decisions | 0 / 0 |
| Database size at latest read-only check | 158,089,216 bytes (158.089 MB) |

**Facility:** Saltwater Central Custody Centre (`SW-CUSTODY-FAC-001`), linked to canonical BP02 parcel `SWP-000F036946B17757` and unit `SWPS-UNIT-CUSTODY`.

**Cell inventory:**
- `CELL-A01`: capacity 2, accessible, STANDARD.
- `CELL-A02`: capacity 2, STANDARD.
- `CELL-B01`: capacity 2, SEPARATION-A.
- `CELL-B02`: capacity 2, SEPARATION-B.

No detainees, custody episodes, or handover offers were fabricated or seeded.

## Test evidence

- Latest BP26 disposable migration, persistence, cell-profile and placement-resolver suite: **74/74 passed**, workflow [52302250153](https://github.com/Joshuaogri/saltwater/actions/runs/52302250153). Earlier BP26 custody, safeguarding and justice bridge suite: **70/70 passed**, workflow [52296728963](https://github.com/Joshuaogri/saltwater/actions/runs/52296728963).
- BP30 governance focused suite: **27/27 passed**, workflow [52296569953](https://github.com/Joshuaogri/saltwater/actions/runs/52296569953).
- BP39 registered-record-type manifest validation: PASS in disposable PostgreSQL, workflow [52298059478](https://github.com/Joshuaogri/saltwater/actions/runs/52298059478).
- BP39 guarded production migration 0002: PASS, workflow [52298474800](https://github.com/Joshuaogri/saltwater/actions/runs/52298474800).
- BP26 production checkpoint and BP39 domain-manifest verification: PASS, workflow [52299129006](https://github.com/Joshuaogri/saltwater/actions/runs/52299129006).
- Disposable PostgreSQL validation applied migrations 0019 and 0020, verified the facility/cell owner overlay and handover-offer contract, ran the BP26 custody-store/player-interface/cell-profile and person-placement resolver regressions (**74/74 passed**), and compiled the runtime modules.
- Read-only production SQL exercised the same cell-profile and NPC receiving-officer selection queries used by the runtime. The selected cell was operational and the query resolved a serving, verified custody officer.

## Acceptance criteria

| Criterion | Status | Evidence and remaining limitation |
|---|---|---|
| AT-01 Custody episode and arrest linkage | **PASS** | Stable BP26 custody contract links BP03 person, case and BP25 arrest. Existing canonical record namespace and grants are installed. No live episode is present because no legitimate custody intake has occurred. |
| AT-02 Handover decision | **PASS** | Production application composition now supplies an NPC Director resolver that selects an actually assigned, serving Custody Management officer. Accepted, rejected and redirected offers are persisted under the BP38 `custody.handover_offer` contract; rejected/redirected outcomes do not create HELD episodes. |
| AT-03 Booking and identity | **PARTIAL** | BP03-linked identity snapshot and BP30 correction gate remain. A live custody authority grant and a production identity-discrepancy reconciliation sample are absent. |
| AT-04 Detention authority | **PARTIAL** | BP30 durable decision-authorisation resolver is now composed by default and fails closed. Production currently has no custody-scoped BP30 authority grants, so no detention authority can be accepted until a properly approved governance grant exists. |
| AT-05 Custody clock and reviews | **PARTIAL** | Canonical BP37 tick/pause remains authoritative. BP26 schedules REVIEW_DUE and EXPIRED authority snapshots on canonical ticks and emits BP41 review/expiry notices; the latest 74-test disposable suite covers idempotent notifications. No custody-scoped BP30 grant or production custody episode exists, so live authority review remains unexercised. |
| AT-06 Capacity and placement | **PARTIAL** | Production has 1 authoritative facility, 4 cells and 10 active Custody Management memberships. The default person-requirements resolver now reads BP03 observed/received knowledge for accessibility and separation restrictions, carries source refs and canonical verification tick, and rejects unresolved persons. The 74-test suite covers these rules. No custody-specific BP03 knowledge facts or live custody episode exist in production, so a person-specific live admission is not yet evidenced. |
| AT-07 Risk and safeguarding | **PARTIAL** | Welfare checks, safeguarding events/reviews and canonical-tick overdue escalation persist. BP41 reference-only notification calls are integrated and covered by mailbox-stub tests. Production mailbox authorization/acknowledgement and a live custody sample remain outstanding. |
| AT-08 Healthcare and welfare | **PARTIAL** | BP12 reference-only incident/referral route exists. Responder dispatch acknowledgement and downstream healthcare outcome closure remain. |
| AT-09 Communication and access | **PARTIAL** | BP41 mailbox service and production personnel directory are composed; custody notifications carry references only. Player mailbox read/send still depends on a host-supplied BP36 player credential/authorization provider. Visit execution and restriction lifecycle remain incomplete. |
| AT-10 Property, incidents and movement | **PARTIAL** | Property/movement snapshots and BP12 incident references exist. Durable BP23 exhibit linkage and production incident acknowledgements remain. |
| AT-11 Release and transfer | **PARTIAL** | Authority-gated release and BP28/BP29 bridge logic exist. Durable BP29 sentence-execution resolver and hospital/court attendance transfer workflows remain. |
| AT-12 Handover, security and recovery | **PARTIAL** | BP42 grants and BP39 migrations 0001/0002 are installed. Production checkpoint `3670609e-ac95-4634-bf74-19e2ca012f78` contains 14 domain-record groups, including both BP26 types at zero records; BP39 domain-manifest validation passes. BP42 shift handover and the 74/74 focused suite pass. Full BP39 technical checkpoint validation and BP43 formal acceptance review remain outstanding. |

## Remaining completion work

1. Create and approve the required BP30 custody-scoped governance grants; do not invent authority holders or bypass the decision register.
2. Exercise the BP03-backed person-specific placement resolver with actual source-attributed knowledge in a disposable custody intake; do not invent production person facts.
3. Complete durable BP41 mailbox, notification, acknowledgement and visit workflows.
4. Complete BP12 responder dispatch acknowledgement and healthcare outcome closure.
5. Complete BP23 exhibit linkage and BP29 durable sentence execution plus hospital/court attendance transfers.
6. Resolve the separate BP39 business-minimum gate and run full technical checkpoint validation; BP26 domain-record capture itself is now installed and validated.
7. Complete BP43 formal evidence review and acceptance.

**Verdict:** BP26 migrations 0018, 0019 and 0020 are installed and independently verified in production Neon. Production has 2 BP26 contracts, 1 facility, 4 cells, 10 custody-unit memberships and 18 BP26 permission grants; no custody episodes or handover offers were fabricated. Custody intake, source-backed placement resolution, NPC handover and handover-offer persistence pass disposable validation. The blueprint remains **not fully complete**: AT-03 through AT-12 are still partial for the owner-integration and live-evidence gaps above.
