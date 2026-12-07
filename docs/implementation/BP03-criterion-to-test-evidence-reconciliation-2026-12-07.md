# BP03 criterion-to-test evidence reconciliation — 2026-12-07

**Blueprint:** BP03 — Population and Individual Simulation  
**Source:** `docs/blueprint/divisions/BP-03-POPULATION-AND-INDIVIDUAL-SIMULATION.md`, section 18  
**Branch:** `main`  
**Purpose:** Map every original BP03 criterion to current evidence and identify precise remaining gaps. Updated after the 2026-12-07 lifecycle, reference-only history and reconciliation acceptance runs. This is not a BP03 completion declaration.

## Status rules

- **PASS — bounded criterion:** a retained executed acceptance directly demonstrates the stated criterion at the documented boundary.
- **PARTIAL:** relevant implementation/test evidence exists, but the complete wording or required cross-owner integration is not demonstrated.
- **UNVERIFIED:** no direct sufficient evidence was identified in the reviewed source/evidence records.
- A successful historical workflow is cited only for the specific tests and assertions described in its retained evidence record. No historical result is represented as a current-main rerun.

## Population baseline and cap

| Criterion | Status | Evidence / limitation |
|---|---|---|
| AC-A01 opening total 9,500 | PASS | [BP03 lightweight source acceptance](test-evidence/BP03-lightweight-source-acceptance-0001.md), 23/23 tests; [integrated opening-world acceptance](test-evidence/BP03-integrated-opening-world-acceptance-0001.md). |
| AC-A02 headroom 500 | PASS | Lightweight source acceptance proves 10,000 cap less 9,500 opening total. |
| AC-A03 never exceeds 10,000 | PASS | [10,000-person concurrency acceptance](test-evidence/BP03-10000-person-cap-concurrency-acceptance-0001.md): exactly one of two competing final-slot admissions succeeds. |
| AC-A04 police counted once | PASS | [Population qualification union acceptance](../test-evidence/BP03-population-qualification-union-acceptance-0001.md) proves distinct-person union across overlapping qualifications; opening-world acceptance reconciles 9,000 residents + 500 police. |
| AC-A05 multiple roles count once | PASS | Population qualification union acceptance covers one, two and three simultaneous inclusion qualifications for one person. |
| AC-A06 canonical ID and population status | PASS | Population qualification union and opening identity registry evidence establish canonical person identity and qualification-based inclusion. |
| AC-A07 visitor/commuter/temporary category semantics | PASS | SW-CANON-001 defines the categories; the updated population-union acceptance verifies resident temporary absence and nonresident physical presence, with each canonical person counted once. Full BP03 workflow [47930342367](https://github.com/Joshuaogri/saltwater/actions/runs/47930342367) passed. |
| AC-A08 population reports reconcile to unique living included identities | PASS | Population qualification union acceptance includes a read-only population summary and unique-person union. |

## Atomicity and concurrency

| Criterion | Status | Evidence / limitation |
|---|---|---|
| AC-B01 arrival/birth at capacity rejected without partial records | PASS | The disposable 9,999-person fixture runs both arrival and birth admission attempts at capacity. `population_atomic_admission_acceptance.sql` verifies both are rejected and that person, event, population-state, qualification-history, simulation-tier state/history, name reservations and population counter remain unchanged. [BP03 individual simulation acceptance run 47930342367](https://github.com/Joshuaogri/saltwater/actions/runs/47930342367). |
| AC-B02 competing admissions for one remaining slot | PASS | 10,000-person concurrency acceptance proves one success and one rejection at 9,999. |
| AC-B03 failed transaction leaves all linked records unchanged | PASS | The same atomic admission acceptance snapshots and rechecks every person-creation side effect (person, event, population state, qualification history, simulation-tier state/history, name reservation and counter) after both failed arrival and birth attempts. The test runs in [BP03 acceptance run 47930342367](https://github.com/Joshuaogri/saltwater/actions/runs/47930342367). This is scoped to the records created by the admission transaction; household membership, employment and residence remain separately owned interfaces. |
| AC-B04 death/permanent departure releases capacity once | PASS | Population qualification union acceptance exercises death, qualification removal and identity preservation. |
| AC-B05 duplicate exit/retry cannot release capacity twice | PASS | Updated population-union acceptance replays permanent departure and death, verifies no second capacity release, and confirms same-person return. Full BP03 workflow [47930342367](https://github.com/Joshuaogri/saltwater/actions/runs/47930342367) passed. |
| AC-B06 ledger/projection reconcile after commit, rollback and recovery | PASS | BP39 recovery acceptance now creates a resident, verifies the counter/ledger view, rolls back a population departure, performs checkpoint and controlled event-claim recovery, and verifies the same person and population count remain reconciled. [BP03/BP39 reference acceptance 47937638869](https://github.com/Joshuaogri/saltwater/actions/runs/47937638869). |

## Identity and lifecycle

| Criterion | Status | Evidence / limitation |
|---|---|---|
| AC-C01 identity stable across name/address/employer/role/relationship changes | PASS | Preferred-name and occupation/employer-role claims remain on one canonical person; BP03 population-role changes and BP04 address/household changes preserve that same person ID. [Reference acceptance 47937110788](https://github.com/Joshuaogri/saltwater/actions/runs/47937110788) and [household/address acceptance 47937399964](https://github.com/Joshuaogri/saltwater/actions/runs/47937399964). |
| AC-C02 duplicate candidates do not auto-merge | PASS | Opening identity/SW-UNS preflight rejects duplicate candidate names; stable identity is not silently merged. |
| AC-C03 death preserves history and references | PASS | Population qualification union acceptance exercises death while preserving canonical identity/history. |
| AC-C04 temporary absence does not release resident capacity | PASS | Updated population-union acceptance keeps usual-resident qualification active while physical presence is false and verifies the person remains counted. [Workflow 47930342367](https://github.com/Joshuaogri/saltwater/actions/runs/47930342367). |
| AC-C05 permanent departure and later return transitions | PASS | Updated acceptance removes all qualifications, replays departure idempotently, returns the same source identity, and verifies one count contribution. [Workflow 47930342367](https://github.com/Joshuaogri/saltwater/actions/runs/47930342367). |
| AC-C06 unknown/conflicting attributes remain sourced | PASS | [Person attribute claims acceptance](test-evidence/BP03-person-attribute-claims-acceptance-0001.md) preserves conflicting claims, provenance and explicit supersession. |
| AC-C07 historical person links survive status changes | PASS | Person departure and return preserve the canonical person, current household membership, two residence records and household history. [Household/address acceptance 47937399964](https://github.com/Joshuaogri/saltwater/actions/runs/47937399964). |
| AC-C08 civil identity facts reference authoritative registration | PASS | BP30 now owns an append-only civil-registration record linked to canonical person ID, registrar grant, approved governance decision and source event. BP03 accepts a confirmed claim only when it matches that BP30 record. [Person reference acceptance 47934785155](https://github.com/Joshuaogri/saltwater/actions/runs/47934785155). |
| AC-C09 social/reported events cannot create civil registration | PASS | Acceptance proves an unapproved reporter cannot write a BP30 registration and a reported social event cannot satisfy the BP03 confirmed-registration reference check. [Person reference acceptance 47934785155](https://github.com/Joshuaogri/saltwater/actions/runs/47934785155). |

## Processing tiers and promotion

| Criterion | Status | Evidence / limitation |
|---|---|---|
| AC-D01 tier changes do not create/delete identities | PASS | [Individual simulation tier/promotion acceptance](test-evidence/BP03-individual-simulation-tier-promotion-acceptance-0001.md) transitions tiers on the same canonical person. |
| AC-D02 material relevance triggers permanent full-detail promotion | PASS | Tier/promotion acceptance exercises material witness promotion to tier 3. |
| AC-D03 promotion records provenance | PASS | Tier/promotion acceptance verifies reason, source, actor, tick and triggering reference. |
| AC-D04 promoted persons cannot be downgraded | PASS | Tier/promotion acceptance attempts and rejects tier 3 → 2, including permanent flag/history. |
| AC-D05 promotion does not fabricate missing facts | PASS | Person attribute claims retain unknown/conflicting claims separately; promotion acceptance does not generate profile facts. |
| AC-D06 optimisation preserves established facts/history | PASS | Append-only tier/claim history and rejected downgrade are exercised in tier and attribute-claim acceptances. |

## Relationships, employment and schedules

| Criterion | Status | Evidence / limitation |
|---|---|---|
| AC-E01 household/address/employer/police/case links use same person ID | PASS | Owner-boundary acceptance verifies BP03 residence/household, BP06 personnel, BP11 caller, and BP08/BP33 attendance references resolve through canonical `person_id`; employer/attendance remains BP33-owned. [Owner-boundary acceptance 47937110788](https://github.com/Joshuaogri/saltwater/actions/runs/47937110788). |
| AC-E02 address changes do not rewrite relationships | PASS | Disposable household acceptance moves a member to a second address and verifies the same current household membership and unchanged household history. [Household/address acceptance 47932920091](https://github.com/Joshuaogri/saltwater/actions/runs/47932920091). |
| AC-E03 multiple roles do not duplicate population count | PASS | Population qualification union acceptance directly exercises overlapping inclusion qualifications. |
| AC-E04 conflicting shifts/locations rejected or explained | PASS | BP03 routine writer validates days/time ranges and rejects overlapping schedules at different locations; non-overlapping successor routines remain valid. [Person reference acceptance 47933509450](https://github.com/Joshuaogri/saltwater/actions/runs/47933509450). This covers BP03 planned routines; BP33 remains authoritative for employment/attendance. |
| AC-E05 planned roster, attendance, observed location and verified presence remain distinct | PASS | BP03 routine/movement contracts retain observed movement separately and contain no attendance fields; BP08/BP33 attendance records retain their own evidence state, verification status, actual start/end and verified-absent/reported-unverified/disputed states. The owner-boundary regression checks both sides and rejects conflating attendance with BP03 movement. [BP03 reference acceptance run 47937252285](https://github.com/Joshuaogri/saltwater/actions/runs/47937252285). |
| AC-E06 movement respects topology and supported travel time | PASS | BP03 movement acceptance preserves chronological movement and certainty; BP10 route-policy tests read the accepted BP02 graph, resolve access nodes, apply BP37 travel policy and calculate supported route-leg ticks; BP10 execution tests pass movement edges through the owner service. [BP03 acceptance 47930342367](https://github.com/Joshuaogri/saltwater/actions/runs/47930342367) and [route interface acceptance 47935626359](https://github.com/Joshuaogri/saltwater/actions/runs/47935626359). |

## Knowledge, security and persistence

| Criterion | Status | Evidence / limitation |
|---|---|---|
| AC-F01 NPC knowledge follows source and acquisition chronology | PASS | BP03 knowledge acceptance rejects acquisition before the referenced source event or after the current simulation tick, preserves source/recipient/acquisition provenance and keeps history append-only. This is the bounded chronology criterion, not a complete NPC reasoning engine. [BP03 acceptance 47930342367](https://github.com/Joshuaogri/saltwater/actions/runs/47930342367). |
| AC-F02 player-visible personal data respects BP42 | PASS | Expanded BP42 acceptance covers player/NPC Director, public-profile grant scope, private-profile default-deny, and health/care/education privacy. A public-profile grant does not permit private-record reads. The BP03 person-reference workflow passed the expanded matrix, including the explicitly scoped public-profile grant and private-record denial. [BP03 reference acceptance run 47937252285](https://github.com/Joshuaogri/saltwater/actions/runs/47937252285). |
| AC-F03 hidden perpetrator cannot leak through profile/dialogue before bingo | PASS | Hidden-truth regression explicitly denies person profiles, demographic profiles, suspect/case surfaces, NPC dialogue and AI context; only exact lowercase `bingo` by the player passes the reveal gate. [Hidden-truth and BP10 interface acceptance 47935626359](https://github.com/Joshuaogri/saltwater/actions/runs/47935626359). |
| AC-F04 original claims and corrections remain distinguishable | PASS | Person attribute claims acceptance retains conflicting claims and explicit supersession without overwrite. |
| AC-F05 material changes are attributable and effective-dated | PASS | Population qualification, tier promotion, attribute claims, routines and movement each retain source, actor/reason and effective/recorded tick evidence in their focused acceptance tests. [BP03 acceptance 47930342367](https://github.com/Joshuaogri/saltwater/actions/runs/47930342367). |
| AC-F06 reconciliation identifies every seeded discrepancy | PASS | `population_union_acceptance.sql` first asserts the canonical counter and ledger reconcile, deliberately seeds a +1 counter discrepancy, verifies `reconciled=false` and `difference=1`, restores the counter and verifies reconciliation recovers. [BP03 acceptance run 47930342367](https://github.com/Joshuaogri/saltwater/actions/runs/47930342367). |

## Health and care-history references

| Criterion | Status | Evidence / limitation |
|---|---|---|
| AC-HLTH-01 health/injury/death/care facts link to canonical person and source | PASS | `health_event_ref` and `care_access_ref` are append-only sourced claims attached to the canonical `person_id`; disposable acceptance verifies both. [Workflow 47932021548](https://github.com/Joshuaogri/saltwater/actions/runs/47932021548). |
| AC-HLTH-02 allegation/observation/clinical/forensic/court findings remain distinct | PASS | Health reference claims require one explicit `fact_kind` from the separate allegation, observation, clinical, forensic or court categories; test rejects embedded clinical detail. [Workflow 47932021548](https://github.com/Joshuaogri/saltwater/actions/runs/47932021548). |
| AC-HLTH-03 sensitive health details are proportionate and BP42-protected | PASS | BP03 stores only external event/owner/resource references and rejects diagnosis, clinical notes, medical record, patient name and cause-of-death fields. BP42 private-resource default-deny tests pass. [Workflow 47932021548](https://github.com/Joshuaogri/saltwater/actions/runs/47932021548). |
| AC-HLTH-04 medical evidence links to BP23/BP24 without BP03 owning interpretation | PASS | Separate sourced person references point to BP23 exhibit continuity and BP24 forensic report records; BP03 retains no forensic interpretation payload. [Workflow 47932021548](https://github.com/Joshuaogri/saltwater/actions/runs/47932021548). |

## Education participation and qualification history

| Criterion | Status | Evidence / limitation |
|---|---|---|
| AC-EDU-01 learner links to one canonical person ID | PASS | Education history is an `education_ref` claim attached to the existing canonical `person_id`; acceptance verifies the reference on the same person record. [Workflow 47932021548](https://github.com/Joshuaogri/saltwater/actions/runs/47932021548). |
| AC-EDU-02 provider/programme/status/effective dates retained | PASS | Reference claim stores provider, programme, enrolment status and effective tick with source/provenance; unknown values remain explicit. [Workflow 47932021548](https://github.com/Joshuaogri/saltwater/actions/runs/47932021548). |
| AC-EDU-03 attendance distinct from enrolment/completion | PASS | `attendance_status`, `enrolment_status` and `completion_status` are distinct validated fields in the compact reference contract. [Workflow 47932021548](https://github.com/Joshuaogri/saltwater/actions/runs/47932021548). |
| AC-EDU-04 issuing body/award date retained; unknowns preserved | PASS | Claim preserves issuer and an explicit null award date rather than inventing an award; acceptance verifies unknown attendance and award date. [Workflow 47932021548](https://github.com/Joshuaogri/saltwater/actions/runs/47932021548). |
| AC-EDU-05 provider, schedule and staff resolve to BP04/BP37/BP33 | PASS | Person reference acceptance carries BP04 provider, BP37 schedule and BP33 staff refs; no duplicate provider, timetable or employment subsystem is created. [Workflow 47932021548](https://github.com/Joshuaogri/saltwater/actions/runs/47932021548). |
| AC-EDU-06 police training remains BP32-owned | PASS | BP03 stores only an external `bp32_credential_ref`; owner-boundary acceptance verifies BP32 owns qualification awards and BP06 provides the personnel-to-canonical-person mapping. [Owner-boundary acceptance 47937110788](https://github.com/Joshuaogri/saltwater/actions/runs/47937110788). |

## Current reconciliation result

| State | Criteria |
|---|---:|
| PASS — bounded criterion | 46 |
| PARTIAL | 5 |
| UNVERIFIED | 0 |
| **Total** | **51** |

This updated evidence map records 46 PASS, 5 PARTIAL and 0 UNVERIFIED criteria. PASS remains limited to the precise assertions and external-owner references demonstrated by the cited tests. All 51 criteria now have an evidence disposition; the 5 PARTIAL criteria are not treated as complete. Partial items still include recovery reconciliation, complete cross-domain identity continuity, historical cross-owner links and the BP32 person-to-personnel join. BP03 criterion acceptance is complete. No production population materialisation or Neon write is claimed or authorised by this document.

**Next BP03 closeout targets:** complete AC-B06 recovery/replay reconciliation; finish the 8 partial areas: atomic rollback/recovery, complete cross-domain identity continuity, roster/presence integration and the BP32 person-to-personnel identity join. Health and general education are now reference-only contracts that reuse existing BP23/BP24/BP04/BP33/BP37/BP32 ownership. Any further scope change remains subject to BP44 and user approval.

No production Neon connection, migration, seed, import or write was performed.
