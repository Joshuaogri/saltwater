# BP03 criterion-to-test evidence reconciliation — 2026-12-07

**Blueprint:** BP03 — Population and Individual Simulation  
**Source:** `docs/blueprint/divisions/BP-03-POPULATION-AND-INDIVIDUAL-SIMULATION.md`, section 18  
**Branch:** `main`  
**Purpose:** Map every original BP03 criterion to existing evidence and identify precise gaps. This is a conservative first-pass reconciliation, not a BP03 completion declaration.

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
| AC-A07 visitor/commuter/temporary category semantics | PARTIAL | SW-CANON-001 and population-union acceptance cover several inclusion/exclusion states, but the full defined category matrix is not individually exercised. |
| AC-A08 population reports reconcile to unique living included identities | PASS | Population qualification union acceptance includes a read-only population summary and unique-person union. |

## Atomicity and concurrency

| Criterion | Status | Evidence / limitation |
|---|---|---|
| AC-B01 arrival/birth at capacity rejected without partial records | PARTIAL | Capacity rejection and disposable transaction rollback are evidenced; the complete cross-record birth/arrival side-effect matrix is not shown in the retained test summary. |
| AC-B02 competing admissions for one remaining slot | PASS | 10,000-person concurrency acceptance proves one success and one rejection at 9,999. |
| AC-B03 failed transaction leaves all linked records unchanged | PARTIAL | Acceptance fixtures use rolled-back transactions and cap rejection, but no single retained assertion matrix proves every listed person/membership/employment/residence/event projection unchanged for all failure modes. |
| AC-B04 death/permanent departure releases capacity once | PASS | Population qualification union acceptance exercises death, qualification removal and identity preservation. |
| AC-B05 duplicate exit/retry cannot release capacity twice | PARTIAL | Idempotent source references and qualification history are present; direct retry coverage for every exit path is not established by the retained summary. |
| AC-B06 ledger/projection reconcile after commit, rollback and recovery | PARTIAL | Read-only summary and rollback/concurrency evidence exist; complete recovery/replay reconciliation is not demonstrated. |

## Identity and lifecycle

| Criterion | Status | Evidence / limitation |
|---|---|---|
| AC-C01 identity stable across name/address/employer/role/relationship changes | PARTIAL | Stable canonical person IDs and household/address/employment links exist; full cross-domain mutation sequence is not evidenced in one acceptance. |
| AC-C02 duplicate candidates do not auto-merge | PASS | Opening identity/SW-UNS preflight rejects duplicate candidate names; stable identity is not silently merged. |
| AC-C03 death preserves history and references | PASS | Population qualification union acceptance exercises death while preserving canonical identity/history. |
| AC-C04 temporary absence does not release resident capacity | UNVERIFIED | No direct retained acceptance for a resident temporarily outside Saltwater was identified. |
| AC-C05 permanent departure and later return transitions | PARTIAL | Qualification removal and requalification are covered in part; the full permanent-exit/return lifecycle is not evidenced. |
| AC-C06 unknown/conflicting attributes remain sourced | PASS | [Person attribute claims acceptance](test-evidence/BP03-person-attribute-claims-acceptance-0001.md) preserves conflicting claims, provenance and explicit supersession. |
| AC-C07 historical person links survive status changes | PARTIAL | Stable person identity and death history are covered; a complete set of BP04/BP06/BP15/BP17 historical references through lifecycle changes is not. |
| AC-C08 civil identity facts reference authoritative registration | UNVERIFIED | No direct civil-registration acceptance was identified in the reviewed BP03 evidence. |
| AC-C09 social/reported events cannot create civil registration | UNVERIFIED | No direct negative-path civil-registration acceptance was identified. |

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
| AC-E01 household/address/employer/police/case links use same person ID | PARTIAL | [Household membership acceptance](test-evidence/BP03-household-membership-acceptance-0003.md) proves canonical person/residence linkage; complete cross-domain identity union remains open. |
| AC-E02 address changes do not rewrite relationships | UNVERIFIED | No direct address-change relationship immutability acceptance was identified. |
| AC-E03 multiple roles do not duplicate population count | PASS | Population qualification union acceptance directly exercises overlapping inclusion qualifications. |
| AC-E04 conflicting shifts/locations rejected or explained | UNVERIFIED | No direct conflict-resolution acceptance identified. |
| AC-E05 planned roster, attendance, observed location and verified presence remain distinct | PARTIAL | Routine/movement acceptance distinguishes planned routines from movement evidence; BP08/BP33 attendance integration remains a separate owner boundary. |
| AC-E06 movement respects topology and supported travel time | PARTIAL | [Person routines/movement acceptance](test-evidence/BP03-person-routines-movement-acceptance-0001.md) validates chronological movement references and certainty; BP02 topology/BP37 travel integration is not fully demonstrated by this BP03 evidence. |

## Knowledge, security and persistence

| Criterion | Status | Evidence / limitation |
|---|---|---|
| AC-F01 NPC knowledge follows source and acquisition chronology | PARTIAL | [Person knowledge boundary acceptance](test-evidence/BP03-person-knowledge-boundary-acceptance-0001.md) rejects acquisition before source event/future tick; complete NPC reasoning/knowledge propagation remains open. |
| AC-F02 player-visible personal data respects BP42 | UNVERIFIED | BP42 has separate security tests, but a BP03 personal-profile read matrix across BP42 permissions was not identified. |
| AC-F03 hidden perpetrator cannot leak through profile/dialogue before bingo | PARTIAL | BP01 hidden-truth firewall and BP42 access tests exist; complete BP03 profile and generated-dialogue channel acceptance is not demonstrated. |
| AC-F04 original claims and corrections remain distinguishable | PASS | Person attribute claims acceptance retains conflicting claims and explicit supersession without overwrite. |
| AC-F05 material changes are attributable and effective-dated | PARTIAL | Population, claim, tier, routine and movement events retain provenance/effective ticks; the complete BP03 material-change catalogue is not covered by one acceptance. |
| AC-F06 reconciliation identifies every seeded discrepancy | UNVERIFIED | Opening-world reconciliation exists, but a complete seeded-discrepancy detection matrix was not identified. |

## Health and care-history references

| Criterion | Status | Evidence / limitation |
|---|---|---|
| AC-HLTH-01 health/injury/death/care facts link to canonical person and source | UNVERIFIED | No direct health/care reference acceptance identified. |
| AC-HLTH-02 allegation/observation/clinical/forensic/court findings remain distinct | UNVERIFIED | No direct BP03 health-evidence separation acceptance identified. |
| AC-HLTH-03 sensitive health details are proportionate and BP42-protected | UNVERIFIED | No direct BP03 health-profile privacy acceptance identified. |
| AC-HLTH-04 medical evidence links to BP23/BP24 without BP03 owning interpretation | UNVERIFIED | No direct health-to-evidence reference acceptance identified. |

## Education participation and qualification history

| Criterion | Status | Evidence / limitation |
|---|---|---|
| AC-EDU-01 learner links to one canonical person ID | UNVERIFIED | No general education enrolment acceptance identified. |
| AC-EDU-02 provider/programme/status/effective dates retained | UNVERIFIED | No direct education-history acceptance identified. |
| AC-EDU-03 attendance distinct from enrolment/completion | UNVERIFIED | No direct education attendance acceptance identified. |
| AC-EDU-04 issuing body/award date retained; unknowns preserved | UNVERIFIED | No direct education award acceptance identified. |
| AC-EDU-05 provider, schedule and staff resolve to BP04/BP37/BP33 | UNVERIFIED | No direct cross-owner education integration acceptance identified. |
| AC-EDU-06 police training remains BP32-owned | UNVERIFIED | BP32 is the police training owner; a BP03 general-education versus BP32 police-training boundary acceptance was not identified. |

## Current reconciliation result

| State | Criteria |
|---|---:|
| PASS — bounded criterion | 20 |
| PARTIAL | 14 |
| UNVERIFIED | 17 |
| **Total** | **51** |

This is a first-pass evidence map. The 20 PASS entries refer only to their bounded wording and cited retained acceptance. The 14 PARTIAL and 17 UNVERIFIED entries remain open. No BP03 completion or production population materialisation is claimed.

**Next BP03 closeout targets:** complete AC-A07/B01/B03/B05/B06 category and transaction matrix; close temporary absence/return and civil registration (AC-C04/C05/C08/C09); prove address/history and roster/presence interfaces; close knowledge/security and discrepancy reconciliation; then implement or explicitly scope the health and general-education interfaces. Any change to approved scope remains subject to BP44 and user approval.

No production Neon connection, migration, seed, import or write was performed.
