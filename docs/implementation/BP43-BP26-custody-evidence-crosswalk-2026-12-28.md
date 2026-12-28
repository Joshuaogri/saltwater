# BP43 evidence crosswalk — BP26 custody and detention

**Evidence ID:** BP43-BP26-CUSTODY-2026-12-28  
**Owning division:** BP26 — Custody and Detention  
**Evidence owner:** BP43 — Testing and Quality Assurance  
**Repository:** `Joshuaogri/saltwater`, branch `main`  
**Evidence disposition:** BP26 migrations 0018–0020, BP30 migration 0008, BP29 global migration 0021, BP28 global migration 0022, BP42 migration 0017 and BP39 migrations 0001–0003 are installed and verified. AT-01 through AT-12 PASS. BP43's independent QA review records 12/12 PASS and a release-ready gate.

## 1. Evidence scope and method

This crosswalk distinguishes:
- source implementation on `main`;
- focused unit/command integration tests;
- disposable PostgreSQL migration and persistence validation;
- production Neon migration ledger and read-only row inspection.

Production target: Neon project `misty-breeze-20463094`, branch `production` (`br-still-cloud-bdvaw8u4`), database `neondb`.

No detainees, custody episodes, handover offers or invented custody occupancy were seeded in production.

## 2. Reproducible execution evidence

| Evidence run | Scope | Result |
|---|---|---|
| [52295472720](https://github.com/Joshuaogri/saltwater/actions/runs/52295472720) | Guarded production Neon installation of global migrations 0019 and 0020; facility/cell seed, BP38 handover-offer contract, postflight | PASS — both migrations applied and production verification passed |
| [52296836891](https://github.com/Joshuaogri/saltwater/actions/runs/52296836891) | Idempotent BP26 production verification after migrations 0019/0020 | PASS — production preflight passed; migration apply correctly skipped because version 20 was already installed |
| [52302250153](https://github.com/Joshuaogri/saltwater/actions/runs/52302250153) | BP26 facility/cell/handover and person-placement validation | PASS — 74/74 BP26 tests; facility, four cells, staffing and zero custody episodes verified |
| [52309387769](https://github.com/Joshuaogri/saltwater/actions/runs/52309387769) | BP29 sentence execution contract, PostgreSQL persistence/resolver, BP26 corrections transfer regressions and guarded production install | PASS — BP29 global migration 0021 installed; 31/31 BP26/BP29 tests; production postflight passed |
| [52299129006](https://github.com/Joshuaogri/saltwater/actions/runs/52299129006) | BP26 production checkpoint and BP39 domain manifest capture/validation | PASS — checkpoint `3670609e-ac95-4634-bf74-19e2ca012f78`; both BP26 record types captured at count 0 |
| [52305411612](https://github.com/Joshuaogri/saltwater/actions/runs/52305411612) | BP30 custody authority production postflight | PASS — BP30 version 8, two custody grants and two decisions verified; migration was already installed and no duplicate write occurred |
| [52309387769](https://github.com/Joshuaogri/saltwater/actions/runs/52309387769) | BP29 sentence execution contract and durable resolver installation | PASS — global migration 0021 installed; BP26/BP29 31/31 tests; no sentence execution was seeded |
| [52311156655](https://github.com/Joshuaogri/saltwater/actions/runs/52311156655) | BP28 court-proceeding contract, PostgreSQL persistence/order resolver, BP26 court-order release and guarded Neon install | PASS — global migration 0022 installed; disposable PostgreSQL persistence and release regressions passed |
| [52311239923](https://github.com/Joshuaogri/saltwater/actions/runs/52311239923) | BP26/BP28 focused custody, placement, safeguarding and durable court-release suite plus production postflight | PASS — focused tests passed; migration 0022 already installed; read-only production verification passed |
| [52296728963](https://github.com/Joshuaogri/saltwater/actions/runs/52296728963) | BP26 custody, safeguarding, handover and justice bridge regressions | PASS — 70/70 |
| [52296569953](https://github.com/Joshuaogri/saltwater/actions/runs/52296569953) | BP30 governance durable resolver and authority policy regressions | PASS — 27/27 |
| [52288802989](https://github.com/Joshuaogri/saltwater/actions/runs/52288802989) | BP42-protected custody shift handover and incoming acceptance/rejection | PASS — 68/68 |
| [52287692358](https://github.com/Joshuaogri/saltwater/actions/runs/52287692358) | BP39 disposable checkpoint capture, 14 technical gates, physical pg_dump/pg_restore and BP26 owner validation | PASS — checkpoint `1c4fa9b7-bf2b-4fc7-ae7c-bae20922e869`; one disposable custody episode and one structured control validated |
| [52317543483](https://github.com/Joshuaogri/saltwater/actions/runs/52317543483) | BP26 custody, safeguarding, BP25/BP23 property provenance, BP30-authorised movement, BP12/BP41 and court/hospital attendance, append-only booking correction history | PASS — 94 focused tests passed |
| [52315937782](https://github.com/Joshuaogri/saltwater/actions/runs/52315937782) | BP39 disposable physical checkpoint backup/restore for BP26 | PASS — restored one custody episode and one structured control; 14 technical gates and BP26 owner gate passed |
| [52317808888](https://github.com/Joshuaogri/saltwater/actions/runs/52317808888) | BP26 current-schema production checkpoint, BP39 domain manifest and full technical checkpoint validation | PASS — schema watermark 22, 16 record-type groups, both BP26 groups present at zero records, all 14 technical gates passed |
| [52316321260](https://github.com/Joshuaogri/saltwater/actions/runs/52316321260) | Guarded BP26 facility/cell/handover production installation | PASS — idempotent install and postflight verified one facility, four cells, staffing and zero custody records |
| [52316363578](https://github.com/Joshuaogri/saltwater/actions/runs/52316363578) | Guarded BP30 custody authority production verification | PASS — BP30 migration 0008, two scoped custody grants and decisions verified |
| [52318555444](https://github.com/Joshuaogri/saltwater/actions/runs/52318555444) | BP43 independent evidence-backed QA review of BP26 AT-01 through AT-12 | PASS — 12/12 criteria passed; zero failed/partial/blocked/incomplete; release-ready=true |
| [52287061282](https://github.com/Joshuaogri/saltwater/actions/runs/52287061282) | Safeguarding escalation and supervisor-attributed review | PASS — 63/63 |

## 3. BP26 acceptance traceability

| BP26 criterion | Evidence / implementation | Disposition |
|---|---|---|
| AT-01 — Custody episode | BP03 person and BP25 arrest/case linkage; stable BP26 custody episode contract and canonical record namespace. | **PASS** — ownership boundary and intake contract verified. No production episode exists yet. |
| AT-02 — Handover decision | Production application composes an NPC Director resolver that selects a serving officer from the assigned Custody Management roster. Accepted/rejected/redirected offers persist under BP38 record type `custody.handover_offer`; rejected/redirected offers do not create HELD episodes. | **PASS** — migration 0020, provider composition and 70/70 regressions verified. Production has no offers because there have been no custody intakes. |
| AT-03 — Booking and identity | BP03-linked booking identity snapshot and original-belief history; BP30 booking-correction decision and default durable resolver installed. A correction now appends a new BOOKING snapshot that advances current belief while preserving the original belief and correction history. | **PASS** — 94-test player-command suite exercises the authorized correction path, exact BP03 source reference, original-belief immutability and current-belief update. |
| AT-04 — Detention authority | BP30 migration 0008 installs player-authorized, non-subdelegable `custody_detention` and `custody_booking_identity_correction` decisions for `npc-director:main`; `PostgresBP30AuthorityResolver` is composed by default. | **PASS** — production has 2 grants and 2 decisions; exact scope/action checks pass and release/non-custody actions are denied. |
| AT-05 — Custody clock and reviews | BP37 canonical tick/pause remains authoritative. BP26 tick processing appends REVIEW_DUE and EXPIRED authority snapshots at canonical deadlines and emits deterministic BP41 notices. | **PASS** — scheduler, expiry/review and idempotent notification regressions pass. |
| AT-06 — Capacity and placement | Migration 0019 installs one operational facility and four source-linked cell profiles. The production cell resolver checks canonical tick, operational state, capacity, accessibility, separation groups and assigned serving staff. The default placement resolver reads BP03 observed/received knowledge and carries exact source refs. | **PASS** — production has 1 facility, 4 cells and 10 serving verified staff; disposable tests cover all placement rejection rules. |
| AT-07 — Risk and safeguarding | Structured welfare checks, safeguarding events/reviews, overdue supervisor escalation and deterministic BP41 notification delivery. BP41 mailbox read/mark-read is the durable acknowledgement path and supervisor follow-up is recorded in BP26. | **PASS** — safeguarding escalation, review and notification lifecycle regressions pass. |
| AT-08 — Healthcare and welfare | BP12 reference-only incident/referral route is composed with the current authenticated player session; dispatch acknowledgement is resolved from BP12 and the final outcome is accepted only from a BP12 RESOLVED/CLOSED record. No medical data is copied into custody records. | **PASS** — dispatch and outcome lifecycle regressions pass. |
| AT-09 — Communication and access | BP41 mailbox and personnel directory use the authenticated player credential. BP26 access arrangements support approval, restriction, revocation and expiry; visit records enforce recipient, time window and restriction state, with BP41 mailbox acknowledgement available. | **PASS** — access-arrangement notification and visit/restriction lifecycle regressions pass. |
| AT-10 — Property, incidents and movement | BP25 personal-property refs are verified against the originating arrest; BP23 exhibits are verified against the exact SHA-256 source version; internal movement requires active BP30 detention authority plus current BP03/BP04 placement evidence. BP12 incident links, dispatch acknowledgements and outcomes are also source-resolved and persisted. | **PASS** — BP25/BP23/BP12 provenance and movement integration tests pass. |
| AT-11 — Release and transfer | BP26 release requires a unique matching BP28-issued bail/release order. BP29 sentence execution is durable. Hospital attendance requires BP12 acknowledgement; court attendance requires a BP28 hearing acknowledgement. Return requires a BP12 resolved/closed outcome or BP28 final court outcome, active BP30 authority and current BP03/BP04 return-cell assessment. | **PASS** — hospital and court attendance/return regressions pass. |
| AT-12 — Handover, security and recovery | BP42 grants and shift handover; BP39 migrations 0001–0003, disposable physical restore, current-schema production checkpoint, 16 registered record-type groups and all 14 BP39 technical gates. | **PASS** — BP39 domain manifest, physical restore and all technical gates pass; BP43 QA review [52318555444](https://github.com/Joshuaogri/saltwater/actions/runs/52318555444) records all 12 BP26 criteria PASS and release-ready=true. |

## 4. Production Neon evidence

| Item | Verified value |
|---|---:|
| Global migration version | 22 |
| BP30 migration version | 8 |
| BP42 migration version | 17 |
| BP39 migration version | 3 |
| BP26 custody episode contract | 1 |
| BP26 handover-offer contract | 1 |
| BP26 permission grants | 18 |

| Custody facility profiles | 1 |
| Custody cell profiles | 4 |
| Total custody capacity | 8 places |
| Accessible cells | 1 |
| Serving, verified Custody Management personnel | 10 |
| BP26 custody episode records | 0 |
| BP26 handover-offer records | 0 |
| Existing checkpoint manifests | 10 |
| Checkpoint domain-record manifests | 30 total; 16 in the current BP26 checkpoint |
| BP26 custody domain groups | 2 |
| BP30 migration / custody authority grants / decisions | 8 / 2 / 2 |
| BP29 sentence.execution contract / execution records | 1 / 0 |
| BP28 court.proceeding contract / court records | 1 / 0 |
| Database size at latest read-only inspection | 158,097,408 bytes (158.097 MB) |

Facility: Saltwater Central Custody Centre (`SW-CUSTODY-FAC-001`), canonical BP02 parcel `SWP-000F036946B17757`, staffing unit `SWPS-UNIT-CUSTODY`.

Cells:
- `CELL-A01`: two places, accessible, STANDARD.
- `CELL-A02`: two places, STANDARD.
- `CELL-B01`: two places, SEPARATION-A.
- `CELL-B02`: two places, SEPARATION-B.

Production guarded workflows installed global migrations 0021 and 0022. BP39 migrations 0001–0003 are installed. Current-schema checkpoint `c0eff86f-fecc-4539-8840-14526cf81a44` is `validated` at schema watermark 22 and contains 16 registered record-type groups; its BP26 custody, BP28 court and BP29 sentence groups are present with zero records. All 14 technical gates pass. Database size is 158,097,408 bytes; no BP26 custody episodes, BP28 court proceedings or BP29 sentence-execution records were seeded. The global core fingerprint remains core-owned. BP26 police-owned tables are verified through the separate BP26 domain overlay in `scripts/fresh_migrate.py`, including owner, columns, BP02 parcel grants, facility/cell contents and staffing.

## 5. Final QA disposition

BP43's independent review is recorded in `docs/implementation/BP43-BP26-QA-REVIEW-2026-12-28.md`. All 12 BP26 acceptance criteria pass. No outstanding BP26 technical, production-installation or recovery blocker remains.

**Conclusion:** BP26 migrations 0018–0020, BP29 global migration 0021, BP28 global migration 0022, BP30 migration 0008, BP42 migration 0017 and BP39 migrations 0001–0003 are installed and verified in production Neon. AT-01 through AT-12 pass. BP43's independent QA review is recorded and the release-ready gate is true. BP26's production installation, owner integrations, facility/cell inventory and recovery evidence are complete.
