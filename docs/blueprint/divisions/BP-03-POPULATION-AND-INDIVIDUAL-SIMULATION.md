# BP-03 — Population and Individual Simulation

> **Binding population policy — SW-CANON-003 (2026-12-17):** Saltwater has no fixed, temporary, configurable or dynamic citywide population admission ceiling. The 9,500 opening cohort is a target, not a maximum. Housing, infrastructure and service capacity are advisory or resource-specific; they cannot impose a global population limit. Every valid living person is counted once in the canonical ledger.


**Project:** Saltwater  
**Blueprint:** BP-01–BP-44  
**Version:** 0.1  
**Status:** `POPULATION AND RESIDENCE FOUNDATION + BP03 ROUTINE/MOVEMENT SCHEMA INSTALLED ON DEFAULT PRODUCTION; FULL GAMEPLAY NOT READY` — default production verifies 9,500 canonical people (9,000 residents and 500 active police-service identities), 9,000 current BP04 dwelling references, global migration 0029, BP02 domain migration 0010 and BP03 domain migration 0006. BP03 v6 routine/movement tables and writer permissions are installed and disposable acceptance passed. Household membership and BP04 operational property rows remain absent. The separate live `saltwater-game-runtime` branch remains at tick 68 with its 68 legacy movement rows preserved; the separately approved additive BP03 runtime compatibility bridge v1 has added 68 spatial identity mappings and current compatibility views without rewriting the legacy rows. The schema-aware NPC population reader now supports the legacy live schema and current schema, excludes the player through the authoritative binding table, and is covered by passing focused tests. A read-only activity-evidence method retrieves active BP03 routines and the latest movement from canonical tables or live compatibility views. The default NPC action evidence adapter uses only an explicit `sleep`/`sleep_period` routine whose configured weekday and scheduled end time have been reached on the current simulation day to satisfy `has_sleep_period`; missing, unknown, future-ending or unscheduled routines remain unavailable. Movement remains contextual evidence and does not prove route safety, attendance or destination presence. Live NPC Director end-to-end gameplay remains unproven; routine records are absent on both Neon branches, the live branch has only three police personnel identities versus 500 on default production, base NPC daily-life action prerequisites/executors are not wired to persistent owner-domain handlers, and BP36 household/membership record contracts are installed on default production but no records are seeded and those contracts are absent on the live branch; BP04 operational premises/occupancy records remain absent, so household-to-property linkage is not gameplay-ready. See [BP03 current gameplay-readiness and repository closeout](../../implementation/BP03-current-gameplay-readiness-and-repository-closeout-2026-12-29.md).
**Date:** 2026-11-22  
**Owner:** BP-03  
**Dependencies:** BP-01, BP-02, BP-04, BP-06–BP-08, BP-17–BP-18, BP-30, BP-33, BP-35–BP-39, BP-42–BP-44  
**Authority:** User-approved BP-03 design under the fixed BP-01–BP-44 master blueprint. SW-CANON-001 settles population scope and opening countability. One authoritative person identity and population ledger. Design approval is distinct from production-write approval; the separately authorised 2026-12-20 production civilian materialisation is recorded in the production evidence note.

---

## 1. Purpose

> **Binding policy amendment — SW-CANON-003 (2026-12-17):** The user discontinued the fixed 10,000-person population ceiling, including the former opening-phase/bootstrap limit. The opening cohort remains 9,000 civilian usual residents plus 500 active police personnel (9,500 unique living people); this is an opening count, not a maximum. No admission, birth, arrival or police appointment may be rejected solely because of total population, regardless of size. Distinct-person identity, atomic updates, nonnegative counter integrity, lifecycle history and reconciliation remain mandatory. The historical 10,000-cap acceptance results below are superseded for current policy. Migration `0028_bp03_uncapped_population.sql` removes the legacy database check and trigger; it has been tested only on disposable PostgreSQL and has not been applied to production Neon.


BP-03 defines the population accounting system and individual-person simulation architecture. It establishes the authoritative identity for every person in Saltwater's counted population, uncapped distinct-person accounting, lifecycle and demographic facts, population membership, residence and movement links, household interfaces, individual attributes, processing tiers, persistent promotion, and reconciliation controls.

The population is not a decorative headcount. People must be coherent individuals whose identities, histories, roles, schedules, needs, relationships, employment and relevant activities can support the police simulation and persistent city world.

BP-03 owns person identity and population accounting. It does not own:
- geographic identity/address topology (BP-02);
- properties, buildings, premises and tenancy (BP-04);
- police employee/career records (BP-05–BP-08);
- general employment contracts/payroll/HR (BP-33);
- relationship semantics and social networks (BP-36);
- simulation event execution and clock (BP-35,BP-37);
- physical database schemas and persistence implementation (BP-38,BP-39);
- permissions (BP-42).

Those divisions link to the canonical person ID; they must never create parallel person identities.

**Traceability:** S03.R01–R05; S04.R01–R03; S05.R01–R03; S08.R01–R03; S31.R01–R03; S39.R01–R02.

## 2. Binding population canon

| Rule | Binding value |
|---|---|
| Total living population ceiling | **No population admission ceiling** |
| Opening resident count | **9,000** |
| Opening police count | **500** |
| Opening total | **9,500** |
| Opening arithmetic difference | **500** (not a ceiling or reserved capacity) |
| Police accounting | Included in the distinct living-person count; never added separately |
| Person identity | One stable canonical identity per individual |
| Population count | Distinct living person identities, not roles or memberships |
| Population ledger updates | Atomic, validated and auditable |
| Persistent promotion | Permanent; never downgrade or erase established facts |

The opening population is 9,500 distinct people; no maximum, reserved admission capacity or second population exists. The initial total must reconcile exactly: 9,000 residents + 500 police = 9,500 living people.

A valid event may produce the 10,001st and later living countable persons. A failed admission/birth transaction must leave no partial person, membership, job, residence, relationship or downstream event.

## 3. Population scope and counting semantics

### 3.1 Canonical counting rule

At any authoritative in-game time, population count is the number of distinct living persons whose current population-scope status places them within Saltwater's population. Each person counts once, irrespective of the number of roles or memberships.

The population-scope model must explicitly distinguish:
- permanent resident;
- temporary resident;
- person physically present in Saltwater but not resident;
- commuter/worker physically present;
- visitor physically present;
- police employee;
- other public/private institutional employee;
- temporarily outside Saltwater but retaining resident status;
- deceased;
- permanently departed;
- off-map person/reference not part of Saltwater's current population.

A person may have multiple memberships but one person identity and one population count contribution.

### 3.2 Binding countability semantics

To prevent an uncounted-person loophole, this draft proposes:
1. A permanent or temporary Saltwater resident counts while alive, including during temporary travel outside the city-state.
2. A nonresident physically present inside Saltwater counts while present.
3. A nonresident worker/commuter counts while physically present; work membership does not create a second count.
4. A visitor counts while physically present.
5. A nonresident off-map person who is not physically present and has no current Saltwater resident status is not part of the local population ledger. If police-relevant, they may be represented by a restricted off-map reference or promoted case-linked person record, with explicit `population_scope=false`.
6. A deceased or permanently departed person remains in historical records but no longer contributes to the living count.
7. A person cannot evade counting through multiple addresses, jobs, roles, aliases, memberships or duplicate identities.

The binding population-scope rules are adopted in [SW-CANON-001](../decisions/SW-CANON-001-population-scope-and-foundational-geography.md). The categories below are implemented using that decision record; they are not provisional alternatives.

### 3.3 Counting formula

At time (t):

[
P(t)=\left|\{person\_id:\ status(t)=LIVING \land population\_scope(t)=INCLUDED\}\right|
]

Required invariant:

[
0\leq P(t)
]

Opening invariant:

[
P(t_0)=9{,}000+500=9{,}500
]

Population admission is uncapped; no headroom variable is defined.

Membership rows, role counts, employment counts, household counts and police strength summaries must never be summed to derive total population.

## 4. Canonical person identity

### 4.1 Single identity
Every person has one immutable `person_id`. All divisions reference this ID. Names, aliases, dates, employment, addresses, relationships, status and roles are attributes or linked history, not new identities.

Person identity must be independent of:
- name spelling or change;
- preferred name or alias;
- address/residence;
- employer or occupation;
- police/non-police role;
- relationship or household membership;
- case role or legal status;
- simulation processing tier.

### 4.2 Identity attributes

The canonical person profile supports, where known and relevant:
- stable person ID;
- legal/full name and preferred/display name;
- aliases and former names;
- date of birth or age range where exact DOB is unknown;
- nationality/citizenship/residency descriptors as fictional canon requires;
- sex/gender fields only where relevant to the simulation and explicitly defined;
- language(s);
- birth place/off-map reference where known;
- current life status;
- population-scope status;
- current residence and address references;
- household memberships;
- employment and role references;
- education/qualification references;
- skills and experience;
- schedules/routines;
- relationships;
- financial/asset references at proportionate depth;
- needs and support dependencies where relevant;
- behaviour/personality representation where justified;
- police relevance/promotion status;
- creation, source, provenance and effective dates.

Sensitive or highly personal attributes must not be generated or exposed without a defined gameplay purpose and permission model. BP-42 governs access. BP-03 defines the identity field semantics, not access rights.

### 4.3 Unknown, estimated and disputed attributes
Unknown values remain unknown. Do not invent exact DOBs, addresses, nationality, employment, relationship status or personal histories merely to fill fields.

Where an estimate is useful, store:
- estimated value/range;
- confidence;
- source;
- who recorded it;
- in-game time;
- basis/limitations;
- whether later confirmation supersedes it.

Conflicting values must coexist as sourced claims or be resolved through an attributed correction; do not silently overwrite the prior record.

### 4.4 Civil identity and registration references

Where Saltwater's configured civil registry recognises a fact, the canonical person record must link to its authoritative registration record and preserve the registered value, status, issuing/recording authority, effective date, recorded date, source, correction history and current validity. This includes birth and death registration and any configured civil-status, name, citizenship/residency or other legally registered life event; do not infer a registration from a social relationship, household membership, reported event or unverified claim. BP-30 owns the registry institution, mandate, authorised registrar roles and public-administration process; BP-38 owns common register/version/provenance/access standards; BP-36 owns the underlying social/family relationship semantics; BP-02/BP-04 own address, property and business source records. BP-03 owns the person-linked civil identity/life-status reference and population consequences. A correction to a register must not erase the prior value or silently rewrite historical case records.
Unknown values remain unknown. Do not invent exact DOBs, addresses, nationality, employment, relationship status or personal histories merely to fill fields.

Where an estimate is useful, store:
- estimated value/range;
- confidence;
- source;
- who recorded it;
- in-game time;
- basis/limitations;
- whether later confirmation supersedes it.

Conflicting values must coexist as sourced claims or be resolved through an attributed correction; do not silently overwrite the prior record.

## 5. Lifecycle and status model

### 5.1 Person lifecycle
A person's lifecycle supports:
- planned/not yet created;
- born/entered population;
- living and population-included;
- temporarily absent while retaining resident membership;
- deceased;
- permanently departed;
- historical/archived identity.

Exact status names and transitions must be enumerated in the schema specification. The lifecycle must not permit contradictory simultaneous terminal states.

### 5.2 Entry
Entry events include birth, migration/arrival, change of residence, or first physical presence for a nonresident person. Before entry:
1. resolve whether the person already exists;
2. check current population-scope status;
3. check whether the event changes the count;
4. atomically validate identity, lifecycle and counter integrity;
5. create or update the canonical person record;
6. create dated membership/address/role records;
7. emit an auditable event;
8. reconcile population totals.

If a specific dwelling or service resource is unavailable, preserve the valid person's admission and canonical identity; leave that resource assignment pending or record its unavailability. Do not reject a person because of citywide population size.

### 5.3 Exit
Exit events include permanent departure, death and other canon-defined removal from the living local population. Temporary travel does not automatically remove a resident from population count.

An exit must:
- identify the person and prior status;
- record event type, time, source and actor;
- close or update relevant memberships;
- preserve all historical records and relationships;
- decrement the distinct-person ledger only when the person's countable status actually ends; do not reserve or release admission capacity;
- trigger downstream updates without deleting identity.

### 5.4 Death
Death is a life-status transition, not deletion. It must preserve identity, relationships, employment history, property links, case links, records and all historical facts. The time and source of death may have different certainty levels. A reported death is not automatically a confirmed death.

### 5.5 Re-entry
A person returning after temporary absence retains the same identity. A permanently departed person who later returns has the same identity unless a genuinely distinct person is established. Re-entry increments the distinct-person ledger only if the person was not already counted; no admission capacity is consumed.

## 6. Atomic population ledger and uncapped admission policy

### 6.1 Authoritative ledger
Maintain one population ledger derived from canonical person identity and effective-dated population-scope/life-status transitions. Cached totals are projections and must reconcile to the authoritative records.

### 6.2 Transaction contract
Every count-changing event is one atomic transaction:
- lock or serialise the distinct-person ledger update;
- evaluate current authoritative count;
- validate unique person and state;
- determine count delta;
- reject if the resulting distinct-person counter would become negative or any identity/lifecycle invariant fails; do not impose a fixed 10,000 ceiling;
- apply person/lifecycle/membership changes;
- append immutable population event;
- update/rebuild projections safely;
- commit as one unit.

Concurrent valid admissions must all succeed, with serialised atomic counter updates and one count contribution per distinct person. There is no final available population slot or upper ceiling.

### 6.3 Reconciliation
Reconciliation must detect:
- duplicate person identities;
- duplicate count contribution;
- living included person omitted from ledger;
- deceased/departed person still counted;
- police counted outside or twice within population;
- membership status inconsistent with person status;
- invalid overlapping effective dates;
- cached total different from authoritative count;
- population ledger mismatch, duplicate contribution or missing count;
- failed/partial population event.

Any mismatch blocks further count-changing operations until resolved or placed under an explicit controlled recovery process. Reconciliation must not silently delete or merge people.

### 6.4 Population reports
Provide:
- total living included count;
- opening baseline and current delta;
- opening target and current population delta (there is no headroom metric);
- resident/nonresident breakdown;
- police subset count;
- temporary presence count;
- births, arrivals, deaths and permanent departures over a period;
- pending/ambiguous population status;
- reconciliation exceptions.

Category counts may overlap. Reports must label this and never imply that overlapping groups sum to the total.

## 7. Demographics, life history and individual attributes

Track relevant life facts with effective dates:
- birth and age calculation;
- residence and movement;
- household and family membership;
- education participation and qualification history, including school/college/training-provider enrolment, participation/attendance, completed programmes and awarded qualifications;
- employment and occupation;
- income/financial references at proportionate depth;
- relationships and dependants;
- injury, death, medical-evidence and care-access references only where necessary, sourced, effective-dated and permission-controlled; full clinical records are not duplicated in the population profile;
- skills, routines and activities;
- significant life events;
- death/permanent departure.

Age is calculated against canonical in-game date, not the real-world clock. If the fictional clock or date of birth is unknown, exact age remains unresolved. Historical age calculations use the date relevant to the event.

A person may have multiple concurrent roles (e.g. resident, employee, student, police officer, household member). Roles are linked records; they do not create additional identities or population counts.

Person-level education history includes school, college, vocational and other non-police education participation: provider/programme references, enrolment status and effective dates, attendance/participation facts or sourced summaries, completion/withdrawal, and qualification/award references with issuer and award date where known. This is a proportionate person-life record, not a full education simulator. BP-04 owns the provider, programme/facility and service-capacity profile; BP-37 owns the canonical calendar/schedule; BP-33 owns staff employment; BP-32 owns police training and its authoritative course/credential records. Unknown or disputed history remains explicit and sourced.

## 8. Households, residence and relationships interface

BP-03 owns person identity and links to household/address/relationship records. BP-36 owns household and relationship semantics; BP-02 owns geography/address identity; BP-04 owns property and occupancy.

Required interfaces:
- person ↔ household membership;
- person ↔ address/residence history;
- person ↔ property/premises occupancy reference;
- person ↔ relationship history;
- person ↔ employment;
- person ↔ education;
- person ↔ police personnel record;
- person ↔ case/incident roles.

An address change must not rewrite family relationships. A household is not automatically identical to a property. Multiple households may share an address; a person may have a changing or complex household history. Reciprocal relationship links must be maintained where the relationship type requires reciprocity.

## 9. Employment, police personnel and institutional roles

- Every employee is an existing canonical person.
- BP-33 owns general employment, contracts, payroll, leave, attendance and separation.
- BP-04 owns business/employer identity and business premises.
- BP-06 owns police employee/personnel records and police service history.
- BP-07 owns police career progression and training gates.
- BP-08 owns unit membership, qualification eligibility and deployment assignment.
- BP-32 owns training catalogue and qualification records.
- BP-30 owns institutional appointment/authority governance.

A police employee must not be represented by a separate person identity. The approximate 500 police personnel count is a distinct role/headcount view over the same population. All police personnel count once in the uncapped distinct-person population ledger.

Employment changes do not create new person identities. Simultaneous jobs are permitted only where schedules and attendance do not conflict or where an explicit explanation exists.

## 10. Individual simulation and processing tiers

### 10.1 Purpose
Processing tiers manage computational cost while preserving identity and continuity. They must not become different classes of person or permit deletion of facts.


### 10.1.1 Single-player NPC identity invariant

Saltwater is a single-player simulation. **Every canonical person other than the one person explicitly bound to the player identity is an NPC controlled by the NPC Director.** This applies without exception to civilians, police officers, command staff, recruits, reserve officers, academy personnel, employees, business owners, public officials, visitors, commuters and other represented people. Occupation, rank, employment, residency, household membership, police status and processing tier describe an NPC's roles or simulation detail; none makes that person a second human player or exempts them from NPC control. The player-bound person is excluded only through the authoritative player-identity binding. If that binding cannot be read, NPC discovery fails closed rather than risking control of the player character. A person outside the active simulation scope may be dormant/not currently scheduled for a cycle, but remains an NPC identity, not a human player. This rule does not transfer police personnel, employment, property, household, event or time ownership to the NPC Director: each domain retains its authoritative records and outcome handlers.

### 10.2 Required tier semantics
A tiered model may distinguish:
- **Tier 0 — registry:** stable identity, life status, core population memberships and essential links.
- **Tier 1 — routine:** ordinary schedule, employment/residence, routine movements and relevant life changes.
- **Tier 2 — detailed:** richer personal history, needs, relationships, behaviour, contacts and event-level activity.
- **Tier 3 — persistent full detail:** full relevant simulation, history and future continuity for police/case-connected persons and other explicitly promoted people.

These are processing/detail policies, not separate identity types. Exact computation budgets and promotion triggers are implementation decisions under BP-35/BP-43. No tier may remove or contradict established facts.

### 10.3 Permanent promotion
Any person materially connected to police activity or a case must be promoted to persistent full-detail status for the remainder of the simulation.

Material connection includes, at minimum:
- victim, witness, suspect, offender, complainant or reporting party;
- caller or person directly involved in an incident;
- person present at, near or otherwise materially connected to a relevant event/scene;
- employee, owner, tenant, operator or person whose role/records materially affect a case;
- person interviewed, observed, surveilled, searched, arrested, detained or otherwise directly processed by police;
- person whose relationship, communication, movement, access or transaction materially affects an investigation;
- person otherwise identified by a police process as materially relevant.

Promotion must be triggered by an auditable event with reason, time, source and triggering case/incident/activity. Promotion is irreversible. A person cannot be downgraded because a case closes, a lead is rejected, the person moves away, or processing resources are constrained.

### 10.4 Promotion effects
Promotion preserves/expands detail and future processing, including relevant:
- routines and schedule;
- residence/employment history;
- relationship and contact context;
- movements and location events;
- role-specific case links;
- known/unknown information boundaries;
- source records and provenance;
- subsequent life events.

Promotion must not fabricate retroactive facts. Missing historical detail remains unknown or is reconstructed only from supported sources.

## 11. Routines, schedules and movement

BP-03 stores person routine and movement references; BP-37 owns the clock/scheduling rules; BP-02 owns the spatial network; BP-35 executes permitted events.

A routine may include:
- work/education hours;
- home and regular destinations;
- recurring activities;
- travel mode and route preferences where known;
- availability and absence;
- household/care responsibilities;
- known schedule exceptions.

Movement events must be spatially and temporally plausible. Travel duration must be supported by route/network and mode information. A person cannot be simultaneously in incompatible places without a recorded explanation, communication mechanism or valid uncertainty.

Schedules are not proof of actual attendance. Planned shift, roster, location estimate, observed movement and verified presence are distinct facts. The NPC prerequisite adapter may use an explicit BP03 `sleep`/`sleep_period` routine for the `has_sleep_period` wake-up prerequisite only when the routine's configured weekday matches the current BP37 local simulation weekday and its scheduled end time has been reached. Routine existence alone, an upcoming end time, an unscheduled weekday, generic rest or a home location does not establish a completed sleep period. Missing or unknown routines remain unavailable.

No routine, movement, appointment or life event progresses while simulation time is paused/absent.

### 11.1 Sourced activity outcomes

A routine is a plan, not proof that an activity occurred. A completed activity must be represented by an append-only BP03 person-activity event with its canonical person, activity kind, referenced active routine, effective simulation tick, BP37-local day/weekday/time, unique source reference, actor and reason. The first implemented civilian cycle is deliberately narrow: `sleep_start` followed by `wake_up`, both linked to the same explicit active `sleep`/`sleep_period` routine. A routine plan alone never proves that the NPC slept, and wake-up is rejected unless a same-day sleep-start outcome already exists.

BP35 owns event scheduling and dispatch; the trusted event permission check authorizes dispatch; BP37 supplies the local simulation calendar and clock; BP03 validates the referenced sleep routine and persists each outcome; BP02 remains the location authority. The BP03 writer rejects player-bound identities through the authoritative BP42 player-binding interface, non-living or out-of-scope people, paused or stopped runtime, a mismatched world tick, a non-sleep or superseded routine, an unscheduled weekday, sleep-start outside the configured interval, wake-up before the configured end or without a same-day sleep-start, and duplicate sleep-start/wake-up outcomes for the same person/routine/local day. Exact source-reference retries return the original event; BP35 replay after an already-recorded same-day activity reads and returns that existing outcome rather than writing a duplicate. Reuse of a source reference with changed person/routine/day/actor/reason content fails. Direct table writes remain denied and activity history is immutable.

This sleep-cycle contract does not imply that the NPC travelled, attended work, ate, received healthcare or performed any other unimplemented action. It does not create a generic success counter. Other daily-life outcomes require their own owning-domain evidence and persistent handlers. BP03 v7 is present on `main` and is being revalidated in fresh-lineage disposable PostgreSQL after adding the required sleep-start outcome; it remains uninstalled on both Neon branches until separately authorized after production backup review. The application wiring is opt-in through `npc_action_bp03_sleep_cycle_enabled` (default false); it must not be enabled against a branch without BP03 v7.

## 12. Needs, behaviour, skills and finances

The person model may support needs, preferences, capabilities, habits, temperament, skills and financial context where they improve coherent simulation or police-relevant continuity.

Rules:
- Do not assign every person identical or generic traits.
- Do not infer a sensitive personal attribute without an explicit game-world basis.
- Behaviour is probabilistic/conditional only within the simulation's defined model; it is not a deterministic guilt marker.
- A personality profile is not proof of conduct.
- Financial records must link to BP-34 or relevant domain financial models; avoid duplicating account balances as competing truth.
- Health/welfare records are restricted and proportionate; BP-42 defines access.
- Skills and qualifications must have a source, level/status and validity period where relevant.
- Unknown information remains unknown.

## 13. NPC knowledge and information boundaries

Each person's knowledge must be limited by their experience, observation, role, communications and chronology. A person cannot know facts solely because those facts exist in hidden simulation state.

Store or derive, where relevant:
- observed event;
- received communication;
- source identity;
- time acquired;
- reliability/confidence;
- interpretation;
- knowledge sharing/dissemination;
- access restriction.

BP-21 owns intelligence-source grading and analytical dissemination. BP-17/BP-19 own statements/interviews. BP-42 owns permission and secret boundaries. BP-01 owns the absolute player-facing hidden-truth rule.

NPC knowledge must not reveal hidden perpetrator identities to the player through generated dialogue or indirect output before the exact `bingo` trigger.

## 14. Population activity and generation constraints

People and demographic changes must be generated only through valid causal events and approved population rules. Generation must consider:
- available dwelling/service resource availability (not a population limit);
- age/life-stage constraints;
- residence and movement;
- household relationships;
- employment/education availability;
- business and institutional staffing needs;
- schedules and location;
- existing person identity;
- prior events and continuity.

No bulk population generation may:
- be admitted above 10,000 while preserving identity, lifecycle and counter invariants;
- create duplicate identities;
- produce impossible ages/statuses;
- create contradictory employment/attendance;
- assign unsupported relationships;
- create population outside the one-city boundary;
- create people that cannot be reconciled to the ledger.

The opening baseline and any later population additions require explicit seed/generation design and measured storage approval before Neon writes.

## 15. Failure and edge cases

The system must explicitly handle:
- duplicate identity candidate;
- unknown or conflicting name/DOB;
- person with multiple aliases;
- multiple simultaneous roles;
- person with multiple residences or households;
- temporary absence vs permanent departure;
- person present without resident status;
- off-map case-linked person;
- valid birth/arrival when population already exceeds 10,000;
- concurrent final-slot admissions;
- death report not yet confirmed;
- missing/uncertain date of death;
- return after departure;
- identity merge request;
- identity split/false duplicate;
- promoted person whose case closes;
- processing-tier downgrade request;
- conflicting schedules or locations;
- missing historical information;
- stale population projection;
- partial transaction or database failure;
- invalid/overlapping effective dates;
- population count mismatch.

Identity merge/split must be exceptional, reviewed, attributable and reversible where technically possible. It must preserve aliases, source IDs, references and historical links. No automated fuzzy match may merge two real individuals without an explicit confidence/decision process.

## 16. Security, privacy and permissions

BP-03 defines data categories and sensitivity labels; BP-42 defines access controls.

- Public/civic identity information, restricted personal details and highly sensitive records must be distinguishable.
- A police role does not automatically grant access to every personal record.
- Access is purpose- and role-based within the fictional world.
- Sensitive health, welfare, financial and personal details are exposed only through the relevant authority/permission.
- All restricted reads, changes, exports and disclosures are attributable.
- Hidden world truth and NPC private knowledge are not exposed to the player merely because they exist in storage.
- Credentials and system secrets are never person attributes or narrative data.

## 17. Data and event contracts

BP-03 requires the following logical record families; BP-38 determines physical schema, types, constraints, indexes and transaction implementation.

| Record family | Core content | Owner |
|---|---|---|
| Person identity | Stable ID, core identity, life status, provenance | BP-03 |
| Person attribute history | Attribute, value/claim, source, confidence, effective dates | BP-03 |
| Population membership | Person, category, inclusion status, effective interval | BP-03 |
| Population event | Event type, person, count delta, actor/source, time, transaction reference | BP-03 |
| Residence/address link | Person, canonical address, role, effective dates | BP-03 + BP-02 |
| Household membership | Person, household, role, dates | BP-36 + BP-03 link |
| Relationship link | Person pair, type, status, source, dates | BP-36 |
| Employment link | Person, employer, job, status, dates | BP-33 |
| Education participation link | Person, provider/programme reference, enrolment state, effective interval, attendance/participation references, completion/withdrawal and source | BP-03 person history; BP-04 provider; BP-37 schedule |
| Education/qualification history | Person, qualification/award reference, issuing body, award date, scope/status, evidence/source and validity where known | BP-03 person history; BP-32 owns police-training credentials |
| Police personnel link | Person, officer/personnel record, service status | BP-06 |
| Routine/schedule link | Person, routine, time window, location reference | BP-03/BP-37 |
| Movement event | Person, from/to spatial IDs, time, mode, confidence/source | BP-03/BP-02 |
| Simulation tier | Person, tier, reason, effective time | BP-03/BP-35 |
| Promotion event | Person, trigger, reason, case/incident reference, actor/time | BP-03 |
| Person knowledge item | Person, information, source, acquired time, confidence/access | BP-03/BP-21 |
| Reconciliation result | Snapshot time, counts, exceptions, resolution links | BP-03/BP-38 |

Education history events include enrolment_started/changed/suspended/withdrawn/completed; attendance_recorded/corrected; education_programme_completed; qualification_recorded/verified/corrected/revoked. Each references the canonical person, provider/programme/issuer where applicable, source, actor, effective and recorded times, status and correction lineage. These events do not create or remove a person or alter the population count.

Event contract: each population-changing event includes unique event ID, person ID, event type, prior/new population status, count delta, effective in-game time, recorded time, actor/system, reason/source, transaction outcome and related entity IDs.

## 18. Acceptance criteria and test suite

### A. Population baseline and uncapped admission
- **AC-A01:** Opening count equals exactly 9,500: 9,000 residents + 500 police.
- **AC-A02:** Opening population reconciles to 9,500 distinct people (9,000 residents plus 500 police); no reserved population headroom or admission ceiling exists.
- **AC-A03:** The distinct living-person population counter remains accurate and nonnegative at any size; no fixed or dynamic citywide admission ceiling is enforced.
- **AC-A04:** Police are included exactly once in the population total.
- **AC-A05:** Multi-role persons count once.
- **AC-A06:** Every countable person has a canonical person ID and population status.
- **AC-A07:** All defined visitor/commuter/temporary categories have explicit countability semantics.
- **AC-A08:** Population reports reconcile to unique living included person identities.

### B. Atomicity and concurrency
- **AC-B01:** Valid arrival/birth above 10,000 is admitted atomically, with person identity, qualification history and population counters reconciled.
- **AC-B02:** Concurrent valid admissions all succeed; the distinct-person counter remains atomic and each canonical person contributes exactly once.
- **AC-B03:** Failed transaction leaves person, memberships, employment, residence and event ledger unchanged.
- **AC-B04:** Death/permanent departure decrements the distinct living-person ledger exactly once.
- **AC-B05:** Duplicate exit or retry does not decrement the distinct living-person ledger twice.
- **AC-B06:** Ledger and projection reconcile after commit, rollback and recovery.

### C. Identity and lifecycle
- **AC-C01:** Identity remains stable across name, address, employer, role and relationship changes.
- **AC-C02:** Duplicate identity candidates do not auto-merge.
- **AC-C03:** Death preserves history and references.
- **AC-C04:** Temporary absence does not incorrectly remove a resident from the distinct living-person ledger.
- **AC-C05:** Permanent departure and later return follow explicit count transitions.
- **AC-C06:** Unknown/conflicting attributes remain sourced and unresolved until supported correction.
- **AC-C07:** Historical person links remain valid after status changes.
- **AC-C08:** A person-linked civil identity/life-status fact references an authoritative registration record, registrar/issuing authority, effective and recorded times, source and current validity.
- **AC-C09:** A reported event or BP-36 social relationship cannot silently create or prove a civil registration; corrections preserve prior values and provenance.

### D. Processing tiers and promotion
- **AC-D01:** Tier changes do not create/delete person identities.
- **AC-D02:** Material police/case relevance triggers persistent full-detail promotion.
- **AC-D03:** Promotion records reason, source, actor/system, time and triggering reference.
- **AC-D04:** Promoted persons cannot be downgraded, including after case closure.
- **AC-D05:** Promotion does not fabricate missing historical facts.
- **AC-D06:** Processing optimisation cannot erase established facts or history.

### E. Relationships, employment and schedules
- **AC-E01:** Person links to household, address, employer, police record and case roles resolve to the same person ID.
- **AC-E02:** Address changes do not rewrite relationships.
- **AC-E03:** Multiple roles/memberships do not duplicate population count.
- **AC-E04:** Conflicting shifts/locations are rejected or explicitly explained.
- **AC-E05:** Planned roster, attendance, observed location and verified presence remain distinct.
- **AC-E06:** Movement respects spatial topology and supported travel time.

### F. Knowledge, security and persistence
- **AC-F01:** NPC knowledge is constrained by source and acquisition chronology.
- **AC-F02:** Player-visible personal data respects BP-42 access rules.
- **AC-F03:** Hidden perpetrator information cannot leak through person profile or generated dialogue before exact `bingo`.
- **AC-F04:** Original claims and later corrections remain distinguishable.
- **AC-F05:** Every material attribute/status change is attributable and effective-dated.
- **AC-F06:** Population reconciliation identifies and reports every seeded test discrepancy.

Required test classes: above-10,000 admission, duplicate identity, concurrency/race, lifecycle, promotion permanence, temporal history, cross-domain references, privacy, NPC knowledge, replay, recovery, large-population scale, storage-growth and regression.

### Health, injury, death and care-history references
- **AC-HLTH-01:** Injury, death and care-access facts link to the canonical person ID and an attributable source/event.
- **AC-HLTH-02:** Allegation, observation, clinical finding, forensic interpretation and court finding remain distinct; no injury or cause of death is inferred from an allegation.
- **AC-HLTH-03:** Sensitive health details are stored only where necessary and protected by BP-42; the person profile holds proportionate references, not a duplicate clinical chart.
- **AC-HLTH-04:** Medical evidence and exhibit continuity link to BP-23/BP-24; BP-03 does not take over forensic interpretation.

### Education participation and qualification history
- **AC-EDU-01:** A learner is linked to one canonical BP-03 person ID; enrolment does not create a duplicate person.
- **AC-EDU-02:** School, college and non-police education enrolment records preserve provider/programme, status and effective dates.
- **AC-EDU-03:** Attendance/participation is distinct from enrolment and completion; unknown or disputed attendance remains explicit.
- **AC-EDU-04:** Education history records issuing body and award date when known and preserves unknown values rather than inventing them.
- **AC-EDU-05:** Provider/facility identity resolves to BP-04 and schedules resolve to BP-37; staff employment resolves to BP-33.
- **AC-EDU-06:** Police training course and credential authority remains with BP-32; general education history is not duplicated there.

## 19. Source traceability

| Source IDs | BP-03 obligation |
|---|---|
| C03–C06 | Opening population target, reserve policy and uncapped counting |
| P04–P06 | Lossless identity, stable provenance and reconciliation |
| S03.R01–R05; S03.T01–T03 | Population ledger, demographics, uncapped admission and atomicity |
| S04.R01–R03; S04.T01–T02 | Individual identity, processing tiers and permanent promotion |
| S05.R01–R03; S05.T01 | Household/relationship interfaces |
| S08.R02; S08.T01 | Work/home routines and movement |
| S12.R01 | Person-linked civil identity and life-status references; authoritative registry process is BP-30 and common register controls are BP-38 |
| S13.R02 | Person-level injury, death and care-access references, with medical evidence kept distinct from clinical/forensic owners |
| S14.R01; S14.R03; S14.T01 | Person-level education enrolment, attendance and qualification history; issuer/date/prerequisite references |
| S31.R01–R03; S31.T01 | Case-role identity and promotion |
| S39.R01–R02; S39.T01 | Person continuity through sentence/release status |
| S42.R01–R03; S42.T01 | Event processing, relevance and state consistency |
| X01–X06 | Identity, source of truth, time, reconciliation, epistemic distinctions and original records |

## 20. Closed population canon and remaining implementation decisions

Population scope and opening arithmetic are closed by [SW-CANON-001](../decisions/SW-CANON-001-population-scope-and-foundational-geography.md). There are no unresolved canon questions about residents, police, visitors, commuters, temporary presence, temporary absence, permanent departure, death or the uncapped population policy (SW-CANON-003).

The binding formula is the distinct living-person union of: usual Saltwater residents; all persons physically present inside Saltwater; and active Saltwater Police Service members. Each canonical person ID counts once. The exact opening cohorts are 9,000 civilian usual residents plus 500 active police-service personnel, for 9,500 unique people. There is no unused shared capacity or population cap; all 500 police personnel are included once in the uncapped ledger.

The remaining work below is operational integration and future production provisioning, not an unresolved BP-03 design or source-acceptance blocker:
1. Extend person fields only where gameplay demonstrates a need; avoid unnecessary sensitive attributes.
2. Tune processing-tier budgets under BP-35/BP-43 as runtime load is measured.
3. Continue event-ledger, projection and recovery integration under BP-38/BP-39.
4. **Completed 2026-12-15:** materialised and reconciled all 9,000 resident-to-dwelling assignments in a disposable PostgreSQL database. The dedicated run rejected a tampered replay and proved idempotent repeat execution. This closes the disposable relational-fixture task; it does not constitute a production Neon import.
5. Integrate the 500 police-subset people with BP-05–BP-08 personnel, career and unit records when those divisions are implemented.

The fast source-acceptance route verifies the existing candidate manifests and allocation plan. The subsequent disposable integration run [49616857229](https://github.com/Joshuaogri/saltwater/actions/runs/49616857229) additionally materialised the full 9,000-row residence fixture and passed exact count reconciliation, tampered-allocation rejection and idempotent replay. These results do not alter the binding population scope, one-person-one-ID rule, uncapped population policy or permanent-promotion rule, and do not prove production provisioning.

## SW-NAM-001 — canonical person naming integration

The first naming implementation slice attaches a `PERSON` canonical full-name reservation to the existing `sw_people.person` identity. The full display name is composed from given, optional middle and family names; given and family names are required before person creation. Person IDs remain unchanged across rename, former names remain reserved and searchable, and aliases use separate registry entries. Recruit appointment requires a complete given/family name pair. Existing person lifecycle, uncapped population accounting and player identity rules remain authoritative. This bounded naming adapter passed the historical disposable PostgreSQL naming/restore suite in run `45409845359`; the suite's former population-boundary fixture is not a current admission limit. Final manifest-version verification passed in run `45410340222`. No Neon write is authorised.

## 21. Completion and acceptance status

**Design status:** `COMPLETE` — BP-03 is approved under the BP-01–BP-44 master blueprint; binding population canon is adopted by SW-CANON-001.  
**Source foundation:** `IMPLEMENTED BASELINE; UNCAPPED POLICY MIGRATION ON MAIN; DISPOSABLE ACCEPTANCE VERIFIED; PRODUCTION INSTALLATION PENDING` — canonical uncapped population accounting, person identity and naming, 9,000 civilian and 500 police-subset candidate identities, residence allocation, household interfaces, individual simulation tiers, routines/movement, knowledge boundary, sourced attribute claims, reference-only health/education history and population reconciliation are present on `main`.  
**Criterion acceptance:** `COMPLETE — 51/51 PASS` — the current criterion-to-test reconciliation records 0 partial and 0 unverified criteria. The full BP03 disposable PostgreSQL acceptance passed in [run 47930342367](https://github.com/Joshuaogri/saltwater/actions/runs/47930342367); reference-only health/education, BP42 privacy and population-reconciliation acceptance passed in [run 47932021548](https://github.com/Joshuaogri/saltwater/actions/runs/47932021548); household/address acceptance passed in [run 47932920091](https://github.com/Joshuaogri/saltwater/actions/runs/47932920091); routine conflict and reference regression passed in [run 47933509450](https://github.com/Joshuaogri/saltwater/actions/runs/47933509450); BP30 civil-registration authority and BP03 reference acceptance passed in [run 47934785155](https://github.com/Joshuaogri/saltwater/actions/runs/47934785155); the population ledger also reconciled across rollback and BP39 checkpoint recovery in [run 47937638869](https://github.com/Joshuaogri/saltwater/actions/runs/47937638869). Hidden-truth profile/dialogue and BP02/BP37/BP10 route interface regressions also passed in [run 47935626359](https://github.com/Joshuaogri/saltwater/actions/runs/47935626359); BP42 personal-profile access matrix and seeded population discrepancy reconciliation passed in [run 47937252285](https://github.com/Joshuaogri/saltwater/actions/runs/47937252285). These runs prove the stated test boundaries for all 51 criteria; BP03 criterion acceptance is complete.  
**Remaining criterion work:** none. All 51 BP03 acceptance criteria have passing evidence.
**Remaining operational work:** production readiness review (migration-ledger/schema reconciliation and verification of all 9,000 allocation references against active BP-02 addresses/parcels), any separately approved production Neon seeding, and downstream BP-05–BP-08 personnel integration. The 9,000-row residence materialisation itself is now proven in disposable PostgreSQL by [run 49616857229](https://github.com/Joshuaogri/saltwater/actions/runs/49616857229); it is no longer outstanding. No production write is authorised by this document.

No Neon schema, migration, seed, import, upload or database write is performed or authorised by this document.

## 21.1 Disposable 9,000-resident materialisation — passed (2026-12-15)

The dedicated [BP03 isolated 9,000-resident materialisation workflow](https://github.com/Joshuaogri/saltwater/actions/runs/49616857229) passed on `main` (source commit `36cb469d5d461d0e87227fa6ae7717c0f798861b`). It ran against a temporary PostgreSQL 16 database named `saltwater_test`; it did not connect to production Neon or Vercel.

The final SQL reconciliation proved 9,000 distinct resident identities, 9,000 active canonical name reservations, 9,000 current permanent residences, 9,000 distinct dwelling units, 9,000 usual-resident flags and a population counter of 9,500 (9,000 residents plus the 500-person police subset). The workflow also rejected and rolled back a tampered dwelling-allocation replay, then repeated materialisation idempotently without duplicate growth.

This closes the disposable 9,000-resident residence-materialisation proof. It does not close production deployment: production migration-history/schema reconciliation and verification of all 9,000 allocation references against active BP02 addresses/parcels remain prerequisites for any separately authorised production import. Production Neon remains unchanged; no production import is authorised.


## 20.1 Implemented BP03 service slices (2026-11-27)

The following source-only implementation slices are now present on `main`:

- `0010_bp03_population_qualification_union.sql`: distinct living-person union count, uncapped distinct-person accounting, qualification history, canonical person creation and death transition.
- `0034_bp03_person_residence.sql`: effective-dated person residence linked to BP02 canonical addresses.
- `0035_bp03_household_membership.sql`: dwelling-linked household and person membership, with exact BP04↔BP02 address crosswalk.
- `0036_bp03_individual_simulation_promotion.sql`: persisted tier 0 at person creation, event-backed tier history, permanent tier-3 police-relevance promotion.
- `0037_bp03_person_routines_and_movement.sql`: effective-dated routines, explicit supersession, sourced movement with certainty/confidence and chronology checks.
- `0038_bp03_person_knowledge_boundary.sql`: source-event-bound NPC knowledge acquisition with chronology and append-only history.
- `0039_bp03_person_attribute_claims.sql`: sourced, effective-dated non-sensitive attribute claims, retaining conflicting and disputed values without silent resolution.

Focused disposable PostgreSQL acceptance for proposals 0036–0039 passed in [run 46040104903](https://github.com/Joshuaogri/saltwater/actions/runs/46040104903). The routine/movement acceptance also passed with successor-chain and current-tick checks in [run 46039460668](https://github.com/Joshuaogri/saltwater/actions/runs/46039460668). The dedicated opening-identity workflow [46040287960](https://github.com/Joshuaogri/saltwater/actions/runs/46040287960) passed both the 500 police and 9,000 civilian SW-UNS registry preflights, with transaction rollback and no retained canonical people.

These are source and disposable acceptance results. The 9,000 civilian and 500 police cohorts remain candidate identities; no canonical opening population or BP03 production seed has been written. Residence/household materialisation depends on BP04 production property records and canonical address crosswalks. The 500 police cohort also depends on production BP05/BP06 service structures and subsequent BP07/BP08 assignments.


The earlier 9,999-to-10,000 final-slot test in [BP03 run 46042030165](https://github.com/Joshuaogri/saltwater/actions/runs/46042030165) was executed under the former ceiling and is now historical only. It is superseded by [BP43 uncapped population acceptance run 52546270697](https://github.com/Joshuaogri/saltwater/actions/runs/52546270697): two concurrent valid resident admissions above 10,000 both committed; resident and police-service admissions reconciled; rollback restored the exact baseline. The older 37,592,087-byte disposable database measurement remains a historical fixture measurement, not a Neon estimate. See [historical BP03 boundary evidence](../../implementation/test-evidence/BP03-10000-person-cap-concurrency-acceptance-0001.md).


The integrated disposable opening-world run [46041993980](https://github.com/Joshuaogri/saltwater/actions/runs/46041993980) passed: 9,500 canonical people (9,000 usual residents and 500 physically present police-subset cohort members), 10,000 businesses, lifecycle and qualification history, BP02-linked residence acceptance, final population reconciliation at 10,000, idempotency, backup/restore and zero clock advance. The police-subset people were not provisioned as BP06 personnel. The resident dwelling allocation remains candidate-only; the integrated world did not materialise all 9,000 residence/household rows. Evidence: [BP03 integrated opening world](../../implementation/test-evidence/BP03-integrated-opening-world-acceptance-0001.md).

## 20.2 Focused opening identity registry acceptance (2026-11-27)

The disposable acceptance workflow [46060309607](https://github.com/Joshuaogri/saltwater/actions/runs/46060309607) passed both opening identity cohorts on commit `04ae2929afd8c60ae332251399f8e2e1e01521f5`: all 500 police candidate identities and all 9,000 civilian candidate identities. The civilian PostgreSQL test verified its committed source manifest, 9,000 distinct normalized names, no normalized-name collision with the police cohort, authoritative SW-UNS batch preflight and reservations, expected duplicate-name rejection, and rollback of test records. These candidates are not thereby promoted to production people.

The workflow trigger was corrected on `main` in [d1ea709](https://github.com/Joshuaogri/saltwater/commit/d1ea7093d611c2bf8df85eccc90fc4f0b10a27bd) to include SW-UNS SQL and resident-materialiser inputs. The follow-up run [46060745398](https://github.com/Joshuaogri/saltwater/actions/runs/46060745398) passed on that commit, including all 500 police and 9,000 civilian identity tests. The full 9,000-person dwelling/residence materialisation, idempotent replay and tamper rejection remain unverified until SW-DB-001 completes those steps.

## 20.3 BP03 individual-simulation integrated disposable checks (2026-11-27)

In SW-DB-001 run [46060435097](https://github.com/Joshuaogri/saltwater/actions/runs/46060435097), disposable PostgreSQL successfully applied proposals 0036–0039 and passed all four acceptance scripts: individual tier and permanent promotion; sourced person attribute claims; person knowledge boundary; and person routines and movement. The parallel Python regression job passed 28/28. The run had not yet passed the BP02 operational-geography package build, so residence integration, resident materialisation, repeat-run integrity and full SW-DB-001 completion remain pending.

## 20.4 BP03 residence integration — passed (2026-11-27)

The integrated disposable PostgreSQL job in [SW-DB-001 run 46060435097](https://github.com/Joshuaogri/saltwater/actions/runs/46060435097) passed BP03 tier/promotion, attribute-claim, knowledge-boundary and routines/movement acceptance, then built and imported the current BP02 operational geography package and passed the BP03 residence integration acceptance. The Python regression job passed 28/28. The run has advanced to deterministic opening population/business fixture provisioning. It has not yet executed the 9,000-person resident materialisation, tampered dwelling replay rejection, resident materialisation idempotency, backup/restore or final reconciliation. This is not a BP03 completion declaration.

## BP03 Gemini independent review — completed (2026-11-27)

The active-blueprint engineering review [run 46061236478](https://github.com/Joshuaogri/saltwater/actions/runs/46061236478) completed successfully and produced the artifact `gemini-saltwater-project-review-46061236478`. Gemini was explicitly assigned **BP03 — Population and Individual Simulation**. It reviewed 27 changed files across 13 focused slices, including historical population accounting and the former cap enforcement (superseded by SW-CANON-003), SW-UNS identity registry, residence and household linkage, individual simulation tiers, routines/movement, knowledge and sourced attributes, candidate identity/dwelling allocation, and the disposable resident materialiser.

The report found **no confirmed defects** in the reviewed BP03 scope. It supports the architectural review of the candidate data and runtime code, but explicitly states that it is independent review evidence—not proof of test execution or live production inspection. Its recommendations include continued disposable integration verification of candidate-to-canonical identity foreign keys and downstream BP06 links. The integrated SW-DB-001 run [46060435097](https://github.com/Joshuaogri/saltwater/actions/runs/46060435097) has passed 25 of 33 PostgreSQL steps; the 9,000-resident materialisation and tampered-dwelling replay rejection are currently running. Resident idempotency, latency, backup/restore, population-ledger concurrency and final reconciliation remain pending. No BP03 completion is claimed, and production Neon remains untouched.


## 20.5 Latest opening identity registry acceptance — passed (2026-11-27)

The dedicated disposable PostgreSQL workflow [46076437297](https://github.com/Joshuaogri/saltwater/actions/runs/46076437297) passed on source commit `59cb251c48213ae90764ef38b53aaa34a96fa6c4`. Both opening identity tests passed: all 500 police candidates and all 9,000 civilian candidates were validated against SW-UNS. The civilian test checked the source manifest hash, normalized-name uniqueness, separation from the police cohort, authoritative batch preflight, 9,000 canonical name reservations, and expected rejection of duplicate candidate names. The transaction was rolled back; no production people were created. The civilian test took 105.073 seconds.

The same source commit separates exact equality and trigram-similarity candidate joins in the SW-UNS preflight query. The acceptance run proves functional compatibility of this change, but no comparative query-plan or performance improvement is claimed. Full integrated resident-to-dwelling materialisation, replay/tamper rejection, backup/restore and final population reconciliation remain pending in SW-DB-001. Production Neon remains untouched.


## 20.6 Gemini BP03 engineering review — completed, recommendations screened (2026-11-27)

Gemini completed all 13 focused review slices in [run 46076437303](https://github.com/Joshuaogri/saltwater/actions/runs/46076437303), producing [artifact 15235726422](https://github.com/Joshuaogri/saltwater/actions/runs/46076437303/artifacts/15235726422). The primary Gemini model was repeatedly unavailable due to capacity; the workflow completed using its `gemini-3.5-flash-lite` fallback. The report is advisory only. It contains stale/invented schema references and recommendations inconsistent with the current source and adopted population arithmetic. In particular, the proposed generation-batch existence check already exists in `sw_names.reserve_name`, and the current 9,000-civilian identity acceptance sets the transaction-local batch context and passed all reservation checks. The trigger suggestions in that review were not applied as Gemini changes; the later user-approved SW-CANON-003/BP03 migration 0028 independently removes the former ceiling. No Gemini code patch was accepted. This review does not establish BP03 completion or replace executable acceptance evidence.


## 20.7 Second Gemini BP03 engineering review — completed and screened (2026-11-27)

The active-blueprint Gemini workflow [run 46076882987](https://github.com/Joshuaogri/saltwater/actions/runs/46076882987) completed successfully on commit `24ca9ba94998f86654307886bb4b1922e2885119` and produced [review artifact 15235607287](https://github.com/Joshuaogri/saltwater/actions/runs/46076882987/artifacts/15235607287). The review covered 28 changed files in 14 slices. The report explicitly states that it is independent review evidence, not proof of execution or production state.

The useful finding is that the existing `runtime/sw_db_001_resident_residence_materializer.py` already implements the strict disposable-database guard, stable candidate-to-fixture crosswalk, exact 9,000-row manifest reconciliation, current BP02 address and residence checks, SW-UNS reservation checks, idempotent replay handling, and negative tampered-allocation replay. Gemini's slice 12 therefore recommends no code change to the materialiser. This is consistent with source inspection; the running SW-DB-001 integration job remains the executable proof still required.

Several other review slices proposed new population schemas, address tables, or replacement population-accounting triggers. Those proposals were rejected as stale or unsupported at the time. The legacy `sw_people.enforce_population_cap()` trigger has since been removed by BP03 migration `0028_bp03_uncapped_population.sql`; it is replaced by `sw_people.enforce_population_counter_nonnegative()`, which preserves serialized atomic counter updates and rejects negative counters only. The earlier 9,999 final-slot race is historical and superseded. Current disposable acceptance [run 52546270697](https://github.com/Joshuaogri/saltwater/actions/runs/52546270697) proves two concurrent valid admissions above 10,000 both commit and reconcile. No parallel population schema or weakened identity/lifecycle invariant was introduced.

This review produced no justified source-code patch. The active engineering task remains completion of the integrated disposable resident materialisation, replay/tamper, idempotency, backup/restore, and final population reconciliation. No production Neon writes were made.


## 20.8 Latest lightweight integrated regression — Python passed (2026-11-27)

SW-DB-001 run [46078348599](https://github.com/Joshuaogri/saltwater/actions/runs/46078348599), on workflow source commit `6d157295`, passed its complete Python regression job (28/28). This includes the BP03 runtime regression set and BP04-01/BP04-02 contract checks. Its disposable PostgreSQL job has already passed the BP03 individual tier/permanent-promotion, sourced attribute-claim, knowledge-boundary, and routines/movement SQL acceptances. It is currently executing the BP02 operational geography package build; the package import, BP03 residence integration acceptance, and final smoke check have not yet run. No full SW-DB-001 pass or 9,000-resident materialisation is claimed.

PKG-001 run [46078386662](https://github.com/Joshuaogri/saltwater/actions/runs/46078386662) separately passed both disposable jobs on commit `0bfc2b20`, including 40 Python regression steps/tests and 19 PostgreSQL job steps. This provides separate evidence for the corrected BP04 business-registry audit and fast database smoke checks, not a substitute for the still-running SW-DB-001 integrated geography/residence sequence. Production Neon remains untouched.


## 20.9 BP-03 lightweight source acceptance and completion boundary (2026-11-28)

The BP-03 completion route is deliberately bounded to the design and source data already required by the game. It does not wait for a second full 9,000-row relational materialisation when the same opening cohort and dwelling plan can be verified directly and deterministically.

The dedicated workflow [BP03 Lightweight Source Acceptance](https://github.com/Joshuaogri/saltwater/actions/runs/46172452301) passed on 2026-11-28. Its retained evidence is [BP03 lightweight source acceptance](../../implementation/test-evidence/BP03-lightweight-source-acceptance-0001.md). It ran four fast regression suites, all passing (23/23 tests), covering:
- exactly 500 police-subset identity candidates, stable references and unique names;
- exactly 9,000 civilian resident candidates, stable references, unique names and disjointness from the police subset;
- opening population arithmetic of 9,500 opening people, with no admission ceiling or reserved headroom;
- deterministic resident-to-dwelling allocation of 9,000 unique candidate references to 9,000 unique active dwelling units;
- current BP02/BP04 source-hash and address-provenance reconciliation;
- allocation manifest checksum, deterministic neighbourhood distribution, and proof that source acceptance itself creates no canonical person, residence, household or production rows.

The source acceptance is supported by historical disposable PostgreSQL evidence from the former 10,000 boundary; that cap-specific result is superseded and uncapped admission requires current disposable acceptance; the integrated opening-world fixture passed with 9,500 canonical people and 9,000 residents plus 500 police-subset people; the opening identity registry checks passed for all 9,500 candidates; and focused individual-simulation, residence and household acceptance has passed in its bounded test scope.

The full relational residence materialiser remains available for a later disposable operational integration run. Its absence does not invalidate the verified candidate identities, opening arithmetic, unique dwelling allocation, or BP-03 design/source implementation. Production Neon provisioning remains separate and is not authorised here. See the [retained acceptance evidence](../../implementation/test-evidence/BP03-lightweight-source-acceptance-0001.md).
