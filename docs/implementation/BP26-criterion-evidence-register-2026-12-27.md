# BP26 — Custody and Detention: criterion evidence register

**Updated:** 28 December 2026  
**Repository:** `Joshuaogri/saltwater`, `main`  
**Production target:** Neon project `misty-breeze-20463094`, branch `production` (`br-still-cloud-bdvaw8u4`), database `neondb`

## Production installation

- Global migration 0018 remains installed and contains the original BP26 custody-episode record contract. Global migrations **0021** and **0022** are installed: 0021 registers the BP29-owned `corrections/sentence.execution` contract, and 0022 registers the BP28-owned durable `courts.court.proceeding` contract consumed by BP26 release and BP29 sentence execution.
- BP42 migrations 0016 and 0017 remain installed. BP39 domain migrations 0001–0003 are installed; migration 0003 completes the registered-record checkpoint validation contract. BP30 owner migration **0008** is installed with the two player-authorized, narrowly scoped custody decisions for the Simulation Director.
- Global migration **0019** is installed. It creates the BP26-owned custody facility and cell-profile tables, seeds one fictional facility and four cells, and grants only the BP02 parcel access required by the BP26 owner.
- Global migration **0020** is installed. It registers the restricted BP26 `custody.handover_offer` record contract in the canonical BP38 record store. BP39 migration **0002** is installed and includes registered record types with zero current records in checkpoint domain manifests.
- The global core-owned fingerprint deliberately excludes the police-owned `sw_police` schema. `scripts/fresh_migrate.py` now verifies the BP26 police-owner overlay separately: table owner and column contract, BP02 parcel SELECT/REFERENCES grants, exact facility/cell inventory, source parcel status, and serving Custody Management staffing.
- Guarded BP26 facility/cell/handover installation and verification workflow [52302250153](https://github.com/Joshuaogri/saltwater/actions/runs/52302250153) completed successfully. It revalidated migrations 0019/0020 and the production facility, cells, staffing and zero-custody-record state; applying migration 0020 was correctly skipped because it was already installed. Read-only production preflight [52301920419](https://github.com/Joshuaogri/saltwater/actions/runs/52301920419) also passed.

## Verified production state

| Item | Neon result |
|---|---:|
| Global migration | 22 |
| BP30 migration | 8 |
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
| BP30 migration / custody authority grants / decisions | 8 / 2 / 2 |
| BP29 sentence-execution contracts / execution records | 1 / 0 |
| BP28 court-proceeding contract / court records | 1 / 0 |
| Database size at latest read-only check | 158,097,408 bytes (158.097 MB) |

**Facility:** Saltwater Central Custody Centre (`SW-CUSTODY-FAC-001`), linked to canonical BP02 parcel `SWP-000F036946B17757` and unit `SWPS-UNIT-CUSTODY`.

**Cell inventory:**
- `CELL-A01`: capacity 2, accessible, STANDARD.
- `CELL-A02`: capacity 2, STANDARD.
- `CELL-B01`: capacity 2, SEPARATION-A.
- `CELL-B02`: capacity 2, SEPARATION-B.

No detainees, custody episodes, or handover offers were fabricated or seeded.

## Test evidence

- BP26/BP29 disposable validation: **31/31 passed** across BP26 player-interface and BP29 resolver tests; BP29 migration and PostgreSQL create/read/version-progression validation passed, workflow [52309387769](https://github.com/Joshuaogri/saltwater/actions/runs/52309387769).
- BP28 durable court-order persistence plus BP26 court-release regression: disposable PostgreSQL migration, create/read/order lookup/version-history validation and guarded production migration 0022/postflight passed, workflow [52311156655](https://github.com/Joshuaogri/saltwater/actions/runs/52311156655).
- BP26 custody, safeguarding, BP25/BP23 property provenance, BP30-authorised movement, BP41 visit lifecycle, BP12 dispatch/outcome, BP28 court attendance and hospital/court return, plus append-only booking correction history: **94 tests passed**, workflow [52317543483](https://github.com/Joshuaogri/saltwater/actions/runs/52317543483).
- BP30 governance focused suite: **27/27 passed**, workflow [52296569953](https://github.com/Joshuaogri/saltwater/actions/runs/52296569953). Guarded production authority verification: PASS, workflow [52305411612](https://github.com/Joshuaogri/saltwater/actions/runs/52305411612); migration 0008 was already installed and the idempotent postflight passed.
- BP29 production contract installation: PASS, workflow [52309387769](https://github.com/Joshuaogri/saltwater/actions/runs/52309387769); database operation 24 records global migration 0021 success with zero measured database-size growth.
- BP39 registered-record-type manifest validation: PASS in disposable PostgreSQL, workflow [52298059478](https://github.com/Joshuaogri/saltwater/actions/runs/52298059478).
- BP39 guarded production migration 0002: PASS, workflow [52298474800](https://github.com/Joshuaogri/saltwater/actions/runs/52298474800).
- BP26 current-schema production checkpoint and full BP39 domain/technical validation: PASS, workflow [52317808888](https://github.com/Joshuaogri/saltwater/actions/runs/52317808888); checkpoint `c0eff86f-fecc-4539-8840-14526cf81a44`, schema 22, 16 registered groups, all 14 technical gates passed.
- BP39 physical backup/restore acceptance for BP26: PASS, workflow [52315937782](https://github.com/Joshuaogri/saltwater/actions/runs/52315937782); disposable PostgreSQL restore verified one custody episode, one structured control, 14 technical gates and BP26 owner gate.
- Disposable PostgreSQL validation applied migrations 0019 and 0020, verified the facility/cell owner overlay and handover-offer contract, ran the BP26 custody-store/player-interface/cell-profile and person-placement resolver regressions (**74/74 passed**), and compiled the runtime modules.
- Read-only production SQL exercised the same cell-profile and NPC receiving-officer selection queries used by the runtime. The selected cell was operational and the query resolved a serving, verified custody officer.

## Acceptance criteria

| Criterion | Status | Evidence and remaining limitation |
|---|---|---|
| AT-01 Custody episode and arrest linkage | **PASS** | Stable BP26 custody contract links BP03 person, case and BP25 arrest. Existing canonical record namespace and grants are installed. No live episode is present because no legitimate custody intake has occurred. |
| AT-02 Handover decision | **PASS** | Production application composition now supplies an NPC Director resolver that selects an actually assigned, serving Custody Management officer. Accepted, rejected and redirected offers are persisted under the BP38 `custody.handover_offer` contract; rejected/redirected outcomes do not create HELD episodes. |
| AT-03 Booking and identity | **PASS** | BP03-linked identity snapshot and original-belief history persist. BP30 booking-correction decision is installed. Correction requires the exact `BP03:PERSON:{person_ref}` source reference, preserves the canonical BP03 person and original booking belief, advances the current booking belief in a new immutable snapshot, and appends the correction history. The 94-test command suite verifies this complete player-command path; unverified free-text source references and person substitution are rejected. |
| AT-04 Detention authority | **PASS** | BP30 migration 0008 installs two player-authorized, non-subdelegable custody decisions for the Simulation Director: `custody_detention` and `custody_booking_identity_correction`. The BP30 resolver is composed by default; production SQL verifies exact actor/action/scope matching and denies release and non-custody scopes. No detainee or custody episode was fabricated. |
| AT-05 Custody clock and reviews | **PASS** | Canonical BP37 tick/pause remains authoritative. BP26 schedules REVIEW_DUE and EXPIRED authority snapshots on canonical ticks and emits deterministic, idempotent BP41 review/expiry notices. The latest BP26 regression suite passes; no production custody episode was fabricated. |
| AT-06 Capacity and placement | **PASS** | Production has 1 authoritative facility, 4 cells and 10 active Custody Management memberships. The default person-requirements resolver reads BP03 observed/received knowledge for accessibility and separation restrictions, carries source refs and canonical verification tick, and rejects unresolved persons. The 74-test disposable suite covers capacity, staffing, accessibility, separation and stale-profile rejection. |
| AT-07 Risk and safeguarding | **PASS** | Welfare checks, safeguarding events/reviews and canonical-tick overdue escalation persist. BP41 notices are delivered through the authenticated mailbox; BP41 read/mark-read is the durable acknowledgement path and supervisor follow-up is recorded in BP26. |
| AT-08 Healthcare and welfare | **PASS** | Emergency healthcare controls create and link BP12 incidents. BP26 resolves dispatch status from BP12 before recording acknowledgement and accepts healthcare outcome only from a BP12 RESOLVED/CLOSED record with its resolution code and closure reason. |
| AT-09 Communication and access | **PASS** | BP41 mailbox service and personnel directory are composed with the authenticated player credential. BP26 access arrangements support approval, restriction, revocation and expiry; visit records enforce recipient, time window and restriction state, with BP41 mailbox acknowledgement available. |
| AT-10 Property, incidents and movement | **PASS** | BP26 personal-property controls resolve to the originating BP25 arrest; exhibit controls verify the exact BP23 SHA-256 source version; internal cell movement requires active BP30 detention authority and current BP03/BP04 placement evidence. These snapshots persist in BP26. BP12 incident links, dispatch acknowledgements and resolved/closed outcomes are source-verified and persisted. |
| AT-11 Release and transfer | **PASS** | BP26 release requires a unique matching BP28-issued bail/release order. BP28 proceedings/orders persist through BP38; BP29 sentence-execution admission is durable and acknowledged. Hospital attendance requires a linked BP12 healthcare incident with a receiving-owner acknowledgement; court attendance requires a matching BP28 hearing acknowledgement. Return requires the BP12 resolved/closed outcome or BP28 final court outcome, active BP30 authority and a current BP03/BP04 return-cell assessment. |
| AT-12 Handover, security and recovery | **PASS** | BP42 grants and BP39 migrations 0001–0003 are installed. Current-schema production checkpoint `c0eff86f-fecc-4539-8840-14526cf81a44` has schema watermark 22, 16 registered domain-record groups, both BP26 custody types represented at zero records, and `validation_state=validated`. All 14 BP39 technical gates and the BP39 physical restore acceptance pass. BP42 shift handover and the 94/94 focused BP26 suite pass. BP43's independent evidence review records 12/12 criteria PASS, workflow [52318555444](https://github.com/Joshuaogri/saltwater/actions/runs/52318555444). | |

## Remaining completion work

No outstanding BP26 acceptance work. BP43's independent QA review is recorded in `BP43-BP26-QA-REVIEW-2026-12-28.md`; the BP43 focused review workflow passed with all 12 criteria PASS.

**Verdict:** BP26 migrations 0018–0020, BP29 global migration 0021, BP28 global migration 0022, BP30 migration 0008, BP42 migration 0017 and BP39 migrations 0001–0003 are installed and verified in production Neon. Production has one operational fictional custody facility, four cells, eight places and ten serving custody staff. AT-01 through AT-12 pass. BP43's independent QA review is recorded and its release-ready gate is true. BP26 is fully implemented, installed and verified in production Neon.
