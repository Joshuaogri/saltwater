# Saltwater BP01–BP44 Database Ownership and Persistence Matrix

**Version:** 0.1 — logical ownership baseline  
**Date:** 2026-12-19  
**Repository:** `Joshuaogri/saltwater`, `main`  
**Status:** DESIGN WORKING DOCUMENT — NOT APPROVED FOR MIGRATION  
**Target:** Neon production is the only eventual Neon target; all validation before approval uses disposable PostgreSQL.  
**Authority:** Active BP01–BP44 specifications, SW-CANON-003, SW-OPERATING-001 and the current 44-BP acceptance catalogues.

## 1. Purpose and status

This matrix assigns every active blueprint a logical data ownership boundary and a first-pass persistence classification. It is the bridge between the approved BP requirements and the eventual physical PostgreSQL table/column catalogue.

It is deliberately **not** a migration plan, schema DDL, or final table list. Names below describe logical record families. They must be normalized and reconciled against the exact specification and acceptance criterion before physical tables are approved. A row does not mean one table per concept; closely related records may share a relational table where ownership, lifecycle, security and history remain unambiguous.

### Persistence codes

| Code | Meaning | Rule |
|---|---|---|
| **D** | Durable authoritative domain record | Must survive pause/restart and recovery; domain owner controls writes and lifecycle. |
| **C** | Versioned configuration/reference catalogue | Durable, versioned and effective-dated; changes controlled under BP44. |
| **E** | Durable evidence/history | Append-preserving or correction-linked source record; no silent overwrite. |
| **P** | Derived projection/read model | Rebuildable from authoritative records; never a competing source of truth. |
| **T** | Transient execution/session state | May be in memory only while active; if it affects a durable decision, outcome, or recovery point, its required result/context must be committed to D/E before completion. |
| **X** | External/provider capability | Store only the minimum durable reference/configuration and verified result needed; do not pretend provider state is local authoritative data. |

**Global rule:** A domain's persistent record is not automatically its runtime projection. Store stable identities, authoritative state transitions, provenance, effective time, and the minimum evidence needed to reconstruct decisions. Avoid storing duplicate copies of another BP's master record.

## 2. Cross-domain relational rules

1. **One canonical person:** BP03 owns `person_id`, identity, life status, population scope and population accounting. Every other domain references it. BP06 owns a separate police personnel dossier linked 1:1 or 1:0..1 to the BP03 person, not a second person.
2. **One canonical geography:** BP02 owns jurisdictional and spatial IDs, parcels, addresses, road graph, access locators and geometry versions. Other domains store typed references, not their own address/road registries.
3. **One built-world authority:** BP04 owns property, building, premises, business, organisation, facility and operational site identities. BP02 owns their spatial locators; BP33 owns employment contracts; BP34 owns financial postings.
4. **Typed cross-domain references:** No polymorphic `entity_type + entity_id` foreign-key substitute for required integrity. Use typed foreign keys or explicit typed link tables. If a cross-domain FK cannot be declared because of ownership/schema boundaries, document and test the exact interface/integrity enforcement.
5. **No generic JSON authority:** JSON may hold bounded snapshots, flexible source payloads or non-authoritative metadata. It must not replace normalized people, case parties, incident links, custody events, money, geography, command authority or other typed relationships.
6. **Append-preserving decisions:** Corrections, reviews, supersession, withdrawal and handovers preserve prior values and the actor/source/reason/time. Mutable current-state projections may be rebuilt from the history.
7. **Canonical simulation time:** BP37 owns game calendar/tick and schedule semantics. BP35 owns event causality/execution. No second clock, event engine, NPC scheduler or durable queue is introduced.
8. **Single player / NPC world:** The player principal is a single controlled account/character binding. NPCs are game persons, not separate authenticated human users. NPC actions use the existing Simulation Director and explicit service identity.
9. **Hidden occurrence truth:** BP14 owns concealed occurrence truth. Player/NPC/reporting projections cannot query it directly. BP42 enforces the exact `bingo` reveal path and audit policy. No truth copy in ordinary case, suspect, intelligence, notification or report records.
10. **Physical persistence and recovery:** BP38 owns schema/data integrity standards and record envelope requirements; BP39 owns recovery, snapshots/export and restoration verification. Neither takes ownership of domain meaning.
11. **No gameplay data in migrations:** Schema migrations create structures and reference constraints only. BP02 geography, BP03 population, BP04 businesses, staffing and other game-world data are separately measured, approved, deterministic imports.
12. **No Neon branch proliferation:** Production only on Neon; disposable PostgreSQL for tests. No staging, development or PR Neon branches.

## 3. BP01–BP44 ownership and persistence matrix

| BP | Canonical owner and logical record families | Authoritative references / interfaces | Persistence |
|---|---|---|---|
| **01 — Game Identity, Foundations and Governing Rules** | Game identity; canon/rule catalogue; approved world-boundary values; design decisions; scope/authority decisions; effective-dated rule versions; player agency and world-mode settings. | References BP02–BP44; BP44 owns configuration/change approval; BP42 enforces permissions; BP43 verifies invariants. | **C/E/D** — approved canon/config and decision history durable; runtime values are projections. Never duplicate detailed domain rules. |
| **02 — Sovereign City-State and Geographical Architecture** | Territory/city boundary versions; districts/neighbourhoods/zones; parcels; addresses; roads, junctions, segments, connectors; terrain/natural features; landmarks; access locators; off-map references; source datasets and geometry version/provenance. | BP04 properties/premises link to parcel/address/access IDs; BP10–BP12 and BP17–BP24 link to locations; BP37 consumes travel/schedule semantics. | **D/C/E** — canonical geometry and stable IDs durable/versioned; route previews are **P/T**. Approved geography import is separate from migrations. |
| **03 — Population and Individual Simulation** | Canonical person; identity/name/alias history; life status; population-scope membership; birth/admission/death/exit events; residence history; demographic/attribute assertions with source/confidence; processing-tier and promotion history. | BP02 address; BP04 property/household premises; BP06 personnel; BP17–BP18 case roles; BP33 employment; BP36 relationships; BP35/BP37 simulation. | **D/E/P** — person and population ledger durable; counts and tier summaries derived. Maintain uncapped distinct-person accounting atomically; no upper population ceiling applies. |
| **04 — Built World, Property, Businesses and Organisations** | Property/building/premises/unit/room/access; business/organisation/facility/site; ownership/management/lease/occupancy; operator/service; asset/stock snapshots where required; opening-hours and service profiles; business lifecycle. | BP02 parcel/address/geometry; BP03 people; BP33 staff/employment; BP34 accounting/procurement; BP09 police facilities/resources link to BP04 assets. | **D/C/E/P** — entity identities and effective relationships durable; operating summaries may be projections. 10,000+ distinct businesses are a separately approved data import. |
| **05 — Police Architecture** | Department identity/mandate; organisational hierarchy; rank/grade/position/authority/clearance catalogues; division/unit-type structure; establishment and command-post definitions; effective-dated structural changes. | BP06 personnel; BP07 career; BP08 units/assignments; BP30 governance; BP42 access policy. | **C/D/E** — structure and controlled catalogues durable/versioned; current hierarchy projection rebuildable. |
| **06 — Police Personnel** | Police personnel dossier; service identifiers; personnel category; service/employment episodes; appointment/confirmation/probation/separation/return; personnel-file sections; verified supervisor/mentor/association history; correction history. | One canonical BP03 person; BP05 structure; BP07 career; BP08 posting; BP32 qualifications; BP33 HR transactions; BP31 final outcomes. | **D/E** — authoritative personnel file and service history durable; must not duplicate BP03 person or BP33 HR ledger. |
| **07 — Career System** | Career episodes; recruit/application/eligibility assessment; probation; substantive rank and position episodes; promotion/selection/appeal decisions; acting/secondment; credited service; retirement/separation/re-entry history; performance evidence references. | BP06 personnel; BP05 rank/position/authority; BP08 deployment; BP32 qualification; BP31 final findings; BP33 HR; BP34 pay effects; BP37 time. | **D/E/P** — career decisions/history durable; eligibility and forecast are derived projections. |
| **08 — Units and Deployment** | Unit catalogue and hierarchy links; authorised establishment/posts; unit command/supervision appointments; personnel membership/attachment episodes; planned duty rosters; deployment orders, acknowledgements, relief, cancellation and completion; remit/beat assignments. | BP05 structure; BP06 personnel; BP07 career; BP09 resource readiness; BP10 patrol; BP11 dispatch; BP12 incident; BP32 qualification; BP33 actual attendance; BP37 clock/schedule. | **C/D/E/P** — unit and roster/deployment records durable; readiness/availability projections are derived. BP37 owns schedule engine; BP08 owns roster content. |
| **09 — Police Resources** | Resource model/catalogue; serialized asset and fleet identity; stock item/lot; issue/return custody; location; inspection/defect; maintenance/work order; calibration; vehicle usage/energy; facility use; loss/recovery/write-off/disposal; recall; digital entitlement and licence. | BP04 property/facility; BP08 allocation; BP30 authority; BP37 time; BP10/BP11 task suitability. | **C/D/E/P** — asset, custody and maintenance history durable; readiness projections rebuildable. Existing proposals are not applied migrations. |
| **10 — Patrol Operations** | Patrol plan/beat coverage; patrol shift execution; route/checkpoint; field activity; observation/contact; stop/encounter; risk/assessment/decision; assistance request; officer status updates; field report and handover. | BP02 geography; BP08 deployment; BP09 resources; BP11 dispatch; BP12 incident; BP13 classification; BP15/16 case/investigation; BP17–BP25 specialist owners. | **D/E/T/P** — material field actions and reports durable; active movement/session state may be transient; outcomes and handovers durable. |
| **11 — Emergency Communications** | Public call/contact; caller/source; call assessment/triage; CAD task; dispatch allocation/acknowledgement/reassignment; radio/channel/message/transmission; centre staffing references; interagency request/status; outage/continuity event. | BP02 location; BP03 person; BP04 organisation; BP08 unit; BP09 device; BP10 field response; BP12 incident master; BP37 time; BP42 security. | **D/E/T/P** — calls, dispatch and message chronology durable; active operator workspace/queue projections may be transient/rebuildable. |
| **12 — Incident Management** | Incident master; source/call links; incident classification/priority/severity; lead/commander assignment; command handover/acceptance; incident event links/timeline index; resolution/closure/reopening; duplicate/related incident links. | BP11 call/CAD; BP10 field activity; BP02 location; BP03 parties; BP14 occurrence; BP15 case. | **D/E/P** — one authoritative incident master and command history; timeline displays source events by reference rather than copying BP10/BP11 events. |
| **13 — Crime Architecture** | Versioned offence/non-offence taxonomy; category/family/element catalogue; classification rules; classification decisions, confidence and reclassification history; external reference crosswalks. | BP14 occurrence; BP10/BP12 provisional classification; BP15 case; BP27 legal charge references. | **C/D/E** — catalogue versioned; each classification decision and supersession durable. |
| **14 — Crime Generation** | Occurrence identity; archetype/source version; concealed fixed truth; contextual/time-gated facts; alternative explanations; generated actors/relationships; generator provenance; controlled reveal event. | BP13 taxonomy; BP03 people; BP02 location; BP04 context; BP36 relationships; BP12 incident; BP15 case; BP42 reveal security. | **D/E** — occurrence and truth durable in restricted owner-controlled storage; projections to ordinary domains are filtered. Generation execution itself may be transient. |
| **15 — Case Management** | Case master/status; occurrence/incident links; parties and role links; case ownership/assignment; objectives; case event history; review, referral, handover, closure/reopen; administrative snapshots. | BP12 incident; BP14 occurrence (restricted); BP16 investigation; BP17–BP29 specialist records; BP42 access; BP41 reporting. | **D/E/P** — case master and decisions durable; case timeline/progress summaries derived. |
| **16 — Investigation** | Investigation/workstream; lead/hypothesis/alternative; task/action; request/response; decision/review; investigative handover; progression and closure; typed references to specialist owner records. | BP15 case; BP17–BP24 source domains; BP18 person roles; BP25–BP29 legal handoffs; BP35 event causality. | **D/E/T/P** — completed actions, decisions and handovers durable; active work queue/session state can be transient if recoverable and no outcome is lost. |
| **17 — Victims and Witnesses** | Case participant role episodes; source-backed identity resolution; contact points/preferences; contact attempts; needs/accessibility assertions; safeguarding/risk assessments; support referrals and acknowledgements; correction/dispute history. | BP03 person; BP15 case; BP19 statements; BP23 exhibits; BP27 disclosure; BP04/BP30 support provider. | **D/E** — roles, contacts, safeguarding, referrals and corrections durable and restricted. |
| **18 — Suspects and Offenders** | Case-scoped POI/suspect/offender roles; allegation/involvement links; identity association and disputed matches; status decisions/reviews; exculpatory/alternative assertions; correction history. | BP03 person; BP15 case; BP16 investigation; BP19 interviews; BP25 arrests; BP27 charges; BP28 verdict. | **D/E** — case-scoped status and source history durable; never equate generator truth with suspect designation or guilt. |
| **19 — Interviews and Interrogations** | Interview session; participants/roles; ordered turns; breaks/notices; statement/record versions; translation/derivative links; disputes, corrections and review. | BP03 participants; BP15 case; BP17/BP18 roles; BP16 investigative tasks; BP27 disclosure; BP42 restrictions. | **D/E/T** — completed turn sequence and source/version history durable; live interview session may be transient only while active, with checkpoints required by recovery policy. |
| **20 — Surveillance** | Surveillance operation/scope/authority; registered source/device and availability; observation records/effective periods/limitations; retrieval events; derivative material and operation summary. | BP02 location; BP04 premises; BP09 device/resource; BP15 case; BP16 task; BP23 exhibit; BP42 access. | **D/E** — authority, observation and retrieval provenance durable; live feed itself is external/transient (**X/T**) unless a captured item is registered as evidence. |
| **21 — Intelligence** | Intelligence report; source identity/reference and handling restriction; reliability and information-credibility assessments separately; analytical product/hypothesis; dissemination; review/supersession/withdrawal history. | BP03 person; BP15 case; BP16 task; BP18 role; BP20 observation; BP23 evidence; BP42 security. | **D/E** — reports, source grading and dissemination durable/restricted; analytical summaries are versioned and attributable. |
| **22 — Crime Scenes** | Scene master/control state; boundary/version; access events; search area/coverage/progress; notes; examination/recovery requests; scene release/reopen history. | BP02 geography; BP04 premises; BP12 incident; BP15 case; BP23 exhibit; BP24 forensic request. | **D/E** — scene control, access and search history durable; live scene workspace may be transient. |
| **23 — Evidence Management** | Exhibit identity/intake/registration; item description/source; packaging/seal/condition; custody/location; transfer dispatch/accept/reject; quarantine; forensic submission/return; disclosure references; disposition. | BP22 scene; BP24 forensic; BP15 case; BP16 investigation; BP25 seizure; BP27 disclosure; BP42 security. | **D/E** — chain of custody and all state transitions durable, append-preserving; never only a mutable current-custodian field. |
| **24 — Forensics** | Examination request/assignment; discipline/method; sample/submission references; findings; limitations; quality review; report/addendum; interpretation version history. | BP23 exhibit/submission; BP15 case; BP16 task; BP27 disclosure; BP42 access. | **D/E** — request, method, result, limitation and report history durable; instrument/provider state may be **X**. |
| **25 — Arrests and Warrants** | Arrest consideration/decision/execution; grounds/authority; warrant application/issue/refusal/variation/expiry; search authority/execution; seizure references and outcomes. | BP03 person; BP15 case; BP16 investigation; BP18 suspect role; BP23 seizure; BP26 custody; BP27 legal review. | **D/E** — decisions, authority and execution chronology durable; no arrest status inferred solely from a suspect record. |
| **26 — Custody Management** | Custody episode/intake; receiving acknowledgement; detainee property references; facility/cell placement; welfare/contact/review events; transfer pending/accepted/rejected; release authority/execution. | BP03 person; BP25 arrest; BP04 facility; BP09 resource; BP27 legal; BP28 court order; BP29 sentence; BP42 restricted access. | **D/E** — custody and transfer acknowledgements durable; current location/status projection rebuildable. |
| **27 — Legal Processes** | Legal referral; review/outcome; charge record/reference; disclosure package and exact source versions; filing and acknowledgement; prosecution/procedural decisions; appeal interface. | BP15 case; BP18 role; BP23 evidence; BP24 forensic; BP25 arrest; BP26 custody; BP28 court. | **D/E** — legal decisions, source manifests and filing acknowledgements durable. |
| **28 — Courts and Outcomes** | Proceeding; hearing/session; filed material and treatment; rulings/orders; verdict; sentence reference; appeal and outcome history. | BP27 filing/charge; BP23/BP24 evidence; BP03 person; BP26 custody; BP29 sentence execution. | **D/E** — court record and orders durable; hearing workspace may be transient while active but outcome and record must commit. |
| **29 — Corrections** | Sentence receipt/validation; custodial admission acknowledgement; correction episode; community supervision; rehabilitation/programme; compliance events; completion/release/recall execution. | BP28 sentence/order; BP26 custody; BP03 person; BP04 facility/provider; BP32 qualification/programme references. | **D/E** — sentence execution and supervision history durable; routine schedule projections derived from BP37. |
| **30 — Department Governance** | Governance body/mandate; policy/decision; delegation/authority grant; review/stay/remedy; approval and acknowledgement; institutional oversight actions. | BP05 structure; BP06 personnel; BP09 resource authority; BP31 standards; BP32 training; BP34 budget; BP44 configuration/change. | **C/D/E** — policy and decision records durable/versioned; no generic authority bypass. |
| **31 — Professional Standards** | Complaint/matter; allegation; source links; screening/investigation/review; allegation-level finding; hearing/decision/outcome; appeal and personnel disposition reference. | BP03 person; BP06 personnel; BP15 case; BP16 investigation; BP30 governance; BP42 restrictions. | **D/E** — restricted matter, evidence and outcome history durable; BP06 stores only authorised final personnel outcomes. |
| **32 — Training and Development** | Course/catalogue/version; school/office; enrolment; session/attendance; assessment; competency/qualification award/expiry/suspension; honours referral/decision. | BP03 person; BP06 personnel; BP07 career; BP08 eligibility; BP33 attendance; BP37 schedule. | **C/D/E/P** — course definitions and awards durable; progress/eligibility summaries derived. |
| **33 — Human Resources** | Workforce employment/contract; civilian occupation/skills/specialisation; requisition/vacancy/hiring; roster; attendance/leave; welfare/payroll handoff; employment change and separation. | BP03 person; BP04 employer/site; BP05 post; BP06 personnel dossier; BP07 career; BP08 duty plan; BP34 payroll/finance. | **D/E/P** — employment, contracts and actual attendance durable; roster/availability views may be derived from BP08/BP37. |
| **34 — Finance and Procurement** | Budget and approved allocation; commitment/reservation; balanced journal header/lines; account catalogue; invoice/payment/settlement/cancellation; payroll posting; procurement request/order/receipt; supplier record. | BP04 business/supplier; BP06/BP33 employment/payroll; BP09 asset/stock receipt; BP30 approval; BP44 config. | **C/D/E** — money is durable, balanced and append-preserving; financial projections reconcile to journal, not free-form transaction JSON. |
| **35 — Simulation Engine** | Canonical event envelope; event identity/idempotency; causal parent/child links; execution outcome; Director action result; event processing checkpoints and durable effect references. | Domain-owned records in BP01–BP44; BP37 tick; BP42 service identity. | **D/E/P/T** — causal event/result records and checkpoints durable; execution workers/queues transient or rebuildable. One shared Simulation Director/event engine only. |
| **36 — Relationships and Social Context** | Relationship assertion; participants/type/source/confidence; effective periods; verification/dispute/retraction; household identity; membership episodes; social-context links. | BP03 canonical people; BP04 premises; BP15 cases; BP17/BP18 roles; BP35 causal events. | **D/E/P** — relationship/household assertions and membership history durable; social graph summaries derived. |
| **37 — Time and Scheduling** | Canonical game calendar; tick/clock state; pause/resume state; schedule definitions/versions; recurrence/exception; schedule instances; execution outcomes and missed/held occurrences. | BP35 event engine; BP08 rosters; BP04 opening hours; BP33 attendance; all domains' effective-time fields. | **D/C/E/P** — single canonical clock/calendar and schedule semantics durable; next-run/time-window projections derived. No wall-clock advancement while player absent. |
| **38 — Records and Databases** | Schema/version registry; migration ledger; record envelopes/provenance contract; identifier/constraint standards; integrity exceptions; controlled schema ownership metadata; database audit metadata. | All BP domains own meaning and records; BP39 recovery; BP42 roles; BP43 validation. | **C/D/E** — schema and migration metadata durable; domain tables remain domain-owned. One global migration authority/ledger from fresh 0001. |
| **39 — Persistence and Recovery** | Backup/export manifests; snapshot/checkpoint metadata; restore-point inventory; recovery execution; restore validation; RPO/RTO decisions; retention and recovery test evidence. | BP38 schema/version metadata; all domain records; Neon provider capabilities. | **D/E/X** — recovery manifests and test evidence durable; provider backup/restore operations are **X** and must be verified, not assumed. |
| **40 — Interface** | Player account/character binding; saved player preferences where approved; command/session state; UI navigation/read-model configuration; interaction receipts where needed. | BP03 player person; BP06/BP07 player officer; domain services; BP42 authentication/authorization; BP37 pause. | **D/P/T** — durable player/career binding and essential session checkpoint; transient UI state otherwise. No game truth or domain authority owned here. |
| **41 — Notifications and Reporting** | Notification definition/recipient/delivery/acknowledgement; inbox item; report definition/run/version; report snapshot/source manifest; delivery and read history. | Domain events and typed source records; BP42 visibility; BP37 timestamps; BP43 evidence/reporting boundaries. | **D/E/P** — notification and report provenance/delivery durable; report content may be a reproducible snapshot or rebuildable projection according to retention policy. |
| **42 — Security and Permissions** | Principal/service identity; player-to-character binding; role/permission/policy versions; scoped grants; access decision/audit metadata; restricted-data classification; reveal authorization/event. | BP03 person; BP14 hidden truth; BP38 schemas; BP40 player interface; all domain records. | **C/D/E** — identity bindings, policy versions and security events durable; never trust caller-supplied player IDs or UI-only hiding. |
| **43 — Testing and Quality Assurance** | Test/criterion catalogue; test execution/run; fixtures/source fingerprints; assertion result; evidence manifest; defect/waiver/N-A decision; verification links to commit and environment. | All BP owners; GitHub commit/workflow; disposable PostgreSQL; BP44 approval records. | **C/D/E** — acceptance and execution evidence durable/versioned; ephemeral test workers/fixtures may be transient. |
| **44 — Configuration and Change Control** | Configuration key/schema/version; proposed/approved/rejected change; decision authority; impact assessment; release manifest; migration approval; rollout/rollback/compensation record. | BP01 canon; all BP owners; BP30 governance; BP38 migration ledger; BP43 evidence; explicit user authority. | **C/D/E** — controlled config and change/approval history durable; a deployment or migration is not approved by mere commit. |

## 4. Explicit transient-versus-durable decision rules

The following must not be lost in an application restart or recovery:
- Any completed player action that changes world state.
- Any NPC action that changes world state, resource, assignment, custody, legal status, finance, evidence, incident/case, relationship, schedule outcome or other authoritative domain state.
- Any command/authority decision, acknowledgement, refusal, handover, arrest/search/custody transfer, evidence transfer, financial posting or disclosure decision.
- Any source material or version used to justify a consequential decision.
- The exact state required to resume an active player session without duplicating or losing a committed action.
- The state of the single canonical clock and causal event checkpoint.

May remain transient/rebuildable where no authoritative result is lost:
- Search/filter/sort and navigation state.
- Read-only report/query caches.
- Derived current counts, status summaries and next-schedule projections.
- In-flight NPC reasoning text that has not been accepted as an action or changed world state.
- An active UI panel or unsubmitted command draft.
- A live external feed that has not been captured as a domain record/evidence item.

A transient operation that has already caused an authoritative side effect must have an idempotent durable receipt/event before it can be considered complete.

## 5. Security and data-minimisation overlays

| Data class | Minimum treatment |
|---|---|
| Public fictional world reference data | Read access according to player-facing scope; controlled write via owning domain. |
| Personnel, employment and private person attributes | Purpose-limited field/resource permissions; avoid broad exports. |
| Victim/witness contact and safeguarding | Restricted access, audited purpose and minimal notification/report exposure. |
| Intelligence sources and covert observation | Compartmented access; source identity not leaked through summaries or reports. |
| Evidence/custody/legal material | Immutable source/version links, exact access history, controlled disclosure. |
| Concealed occurrence truth | BP14-owned restricted store; no ordinary player/NPC/report access; narrow BP42 reveal operation only. |
| Credentials/service secrets | Never stored as ordinary game data or exposed in audit logs. |
| Financial records | Typed monetary values, balanced journal controls and role-limited write/read. |
| Test fixtures | Synthetic fictional data; no production secrets or live sensitive records. |

## 6. Design blockers before physical schema catalogue

1. **Criterion traceability:** each formal criterion and preserved original specification requirement must map to one owner, one logical record family or explicit no-persistence rationale, its interfaces and at least one acceptance test/evidence item. The current matrix is not yet criterion-complete.
2. **Crosswalk semantic closure:** the whole-blueprint audit §17 confirms all 168 source requirements and 60 source tests are semantically represented in the 44 draft specifications at specification-draft level; the crosswalk checklist has now been reconciled to that final audit. This does not mean every division is approved, implemented or accepted.
3. **BP14/BP42 hidden-truth design:** define the exact principal binding, selected-case session, command-context validation, narrow reveal provider, audit event and no-leak tests. No direct table grants.
4. **BP35/BP37 runtime:** reconcile current runtime implementation and event/clock contracts; one Director, one event engine, one clock and one scheduler.
5. **BP38/BP39:** approve a single fresh global migration ledger/runner, schema ownership metadata, migration transaction rules, backup/restore capability and tested recovery objective.
6. **Production source-of-truth discrepancy:** live production on 2026-12-19 had only `public`, zero user tables/routines and no global/BP02 ledger; repository legacy workflows/docs were superseded/disabled. The fresh target design must not claim it migrates an existing application schema.
7. **Physical storage decisions:** choose PostgreSQL-native types, nullability, PK/FK, uniqueness, exclusion/check constraints, indexes and retention per actual query and lifecycle. Do not invent table counts or add partitioning without measured need.
8. **Approved imports:** geography, population, businesses, staffing and any other game-world data remain separate data operations with exact source fingerprint, row counts, referential preflight, idempotency/tamper rejection, rollback, artifact size and explicit approval.
9. **Retention/recovery:** verify Neon plan and provider capabilities; user-approved RPO/RTO and retention values are required. A six-hour Neon history-retention setting is not proof of a backup or restore test.
10. **Application compatibility:** inspect existing runtime adapters, repository queries and tests before finalizing physical names. Preserve working implementation; do not design a schema that requires needless rewrites.

## 7. Review status and next sequence

| Work item | Status |
|---|---|
| Active BP01–BP44 structure and owners | Inspected from current master blueprint and register |
| BP01–BP12 original specifications | Inspected for first-pass domain ownership |
| BP13–BP34 original specifications | Inspected in architecture review second pass |
| BP35–BP44 original specifications | Inspected in first review pass |
| BP17–BP44 formal acceptance catalogue | Inspected; 299 formal criteria |
| 52→44 crosswalk and specification-level semantic audit | 228/228 IDs mapped; 52/52 source divisions reviewed; semantic audit complete at draft-specification level |
| First-pass BP01–BP44 logical ownership/persistence matrix | This document |
| Criterion-to-code-to-test-to-evidence mapping | Outstanding; separate from completed source semantic audit |
| Existing runtime/query/test compatibility audit | Outstanding |
| Physical table/column/constraint/index catalogue | Not started |
| Architecture v2 approval | Not approved |
| New migration files / Neon writes | Not started / not authorised |

Next work: produce the criterion-level traceability matrix (criterion → owner → logical record → typed interface → persistence class → test/evidence), then inspect application SQL/runtime dependencies before writing Architecture v2's physical catalogue. The source-level semantic audit is complete and must not be repeated unless new contradictory evidence appears. No migration or production write is part of this step.


### Acceptance-catalogue baseline

The active BP17–BP44 streamlined acceptance catalogue contains **299 formal criteria** across those 28 divisions (verified from the current file on `main`). These criteria are not yet individually mapped to logical records, interfaces, tests and evidence in this matrix. BP01–BP16 use their original division-specific catalogues and reconciliation records; their denominators must be taken from those active sources, not inferred from the BP17–BP44 count. The criterion-level matrix must preserve each source catalogue's approved formal denominator and distinguish formal criteria from subtests.


### Persistence adapter verification note — BP17–BP20

A first runtime/test source review (2026-12-19) refined the persistence status for specialist domains. BP17 currently has typed encode/decode round-trip coverage but no BP17-specific PostgreSQL persistence adapter or cross-store PostgreSQL recovery test in the inspected runtime module. BP18 persists through the BP38 injected record-store interface; BP19 and BP20 provide adapters over that same BP38 store. BP38's PostgreSQL implementation currently expects `sw_core.canonical_record` and `sw_core.canonical_record_event`, neither of which exists in live production. Therefore BP17 durable persistence remains an open implementation requirement, and the BP38 envelope is a runtime dependency requiring an explicit Architecture v2 decision. See the criterion-level locator and finding in [the BP17–BP44 traceability register](SALTWATER-BP17-44-CRITERION-DATABASE-TRACEABILITY-V1.md). This is a source inspection finding, not a test-run result.


### Persistence adapter verification note — BP21–BP24

The next runtime/test source review found that BP21 explicitly describes itself as database-free with persistence delegated to BP38/BP39; BP22 explicitly states no database persistence; BP23 explicitly states no persistence/Neon writes; and BP24 explicitly states no persistence/Neon writes. Their inspected owning tests do not demonstrate BP38-backed save/restore across independent store instances. This leaves formal recovery requirements BP21-AT-09, BP22-AT-09, BP23-AT-10 and BP24-AT-09 unproven by the inspected adapters/tests. A repository-wide caller/writer search remains necessary before implementation. See the BP17–BP44 traceability register §2. This is not a claim that no external caller persists these objects; it is an identified gap in the owning runtime modules.


### Persistence adapter verification note — BP25–BP28

Static review of the current BP25–BP28 runtime modules found no persistence/store adapter for BP25; BP26 explicitly declares no persistence; BP27 declares no I/O or persistence; and BP28 declares no I/O or persistence. Their inspected owning tests exercise domain transitions and interfaces but do not prove BP38-backed save/restore. This leaves BP25-AT-10, BP26-AT-12, BP27-AT-10 and BP28-AT-09 recovery requirements unproven by the inspected adapters/tests. Connect existing records to the canonical BP38 persistence interface and test continuity across recovery; do not introduce a second store. See traceability register §3. This is not yet a repository-wide proof that no caller persists these records.


### Persistence adapter verification note — BP29–BP32

Static review found BP29 and BP30 explicitly declare no I/O or persistence; BP31 declares no I/O; BP32 declares no I/O. Their inspected runtime modules have no BP38-backed save/restore adapter or independent-store recovery test. This leaves BP29-AT-09, BP30-AT-10, BP31-AT-10 and BP32-AT-10 unproven by the inspected adapters/tests. Some legacy/SQL acceptance scripts exist and need schema/runner/evidence reconciliation; their existence does not prove current runtime persistence or live production schema. See traceability register §4.


### Persistence adapter verification note — BP33–BP36

BP33 persistence is partial: separate civilian employment/roster PostgreSQL adapters exist and depend on `sw_people`, `sw_property` and `sw_hr`; the compact core HR module remains reference-only. BP34 explicitly has no I/O/database persistence. BP35 has a PostgreSQL event-work adapter expecting `sw_runtime.claim_due_event_work()` and durable event receipts. BP36 has PostgreSQL relationship/household/membership writers in `runtime/bp36_postgres.py` and BP39 restore validation, expecting `sw_social` structures. None of the expected schemas exist in live production. See traceability register §5. These are code-level persistence interfaces, not production persistence evidence.


### Persistence adapter verification note — BP37–BP40

BP37 has a PostgreSQL schedule adapter calling four `sw_runtime` functions; BP38 has a PostgreSQL canonical record store writing `sw_core.canonical_record` and `canonical_record_event`; BP39 has a PostgreSQL recovery store calling checkpoint/domain-manifest/event-claim functions in `sw_runtime`; BP40's player context resolver reads `sw_player.identity_binding` and `sw_police.career_episode`. These are concrete runtime dependencies, but all required schemas/functions are absent in live production. Existing tests provide substantive adapter evidence, including BP18 physical backup/restore, but do not yet establish approved RPO/RTO, full-domain restore coverage or live production persistence. See traceability register §6.


### Persistence adapter verification note — BP41–BP44

BP41 notifications/reports are an in-memory reference service; mailbox is built over BP38 but production durability is explicitly disabled in its module. BP42 has a PostgreSQL audit sink, but that is not full durable policy/grant/delegation storage. BP43 records QA evidence but does not execute tests; BP44's change/configuration register is in-memory and does not apply migrations or authorise production writes. See traceability register §7. All production database structures remain absent from the live Neon baseline.
