# BP-05 — Police Architecture

> **Binding population policy — SW-CANON-003 (2026-12-17):** Saltwater has no fixed, temporary, configurable or dynamic citywide population admission ceiling. The 9,500 opening cohort is a target, not a maximum. Every valid living person, including police personnel, is counted once in BP-03's canonical ledger. Resource capacity remains domain-specific and advisory; it cannot impose a citywide population limit.


**Project:** Saltwater  
**Blueprint:** BP-01–BP-44  
**Version:** 0.2  
**Status:** `USER_DIRECTED_CANON` — 49/49 BP05 acceptance criteria verified at their stated boundaries; blueprint closeout complete  
**Date:** 2026-11-22  
**Owner:** BP-05  
**Dependencies:** BP-01–BP-04, BP-06–BP-12, BP-25–BP-27, BP-30–BP-33, BP-35, BP-37–BP-44  
**Authority:** Canonical design for the Saltwater Police Department as an institution: mandate, structure, command architecture, organisational hierarchy, rank/position/grade/authority/clearance distinctions, divisions, units, reporting lines, governance interfaces and institutional operating model.

---

## 1. Purpose

BP-05 defines the complete institutional architecture of the Saltwater Police Department (SPD). It establishes why the department exists, what it is responsible for, how it is organised, how authority flows, how command and supervision work, how its components relate, and how the institution remains coherent through routine operations, emergencies, vacancies, reorganisations and leadership changes.

The department is the primary deep-simulation institution in Saltwater. It must be an operationally functioning organisation, not merely a list of ranks and units. Its structure must support individual-officer gameplay while allowing the wider department to act credibly when the player is not directly involved. The player must be able to understand the organisation through persistent textual records and commands; no graphic interface is required for essential operation.

BP-05 owns the institutional structure and authority model. It does not own:
- individual officer identity, employment/personnel history or service record (BP-06);
- career progression, promotion eligibility and retirement calculations (BP-07);
- assignment, roster, unit deployment and duty allocation (BP-08);
- equipment/resource inventory and readiness (BP-09);
- patrol, dispatch, incident response and case operations (BP-10–BP-16);
- police policy/command decisions and institutional governance procedures (BP-30);
- discipline, complaints and professional standards casework (BP-31);
- training catalogues and qualification delivery (BP-32);
- general employment/HR transactions (BP-33);
- permissions enforcement (BP-42);
- schema and persistence implementation (BP-38/BP-39).

BP-05 defines the structural framework within which those divisions operate. It must not duplicate their authoritative records.

**Traceability:** S23.R01–R04; S26.R01–R03; S24.R01–R03; S25.R01–R03; S48.R01–R03; X01–X10.

## 2. Binding institutional canon

1. Saltwater has one police service for its single sovereign city-state and one playable city.
2. The police department is the deepest and primary institutional simulation.
3. The department must be alive, internally coherent, persistent and operationally functional.
4. The planning baseline is approximately **500 individually recorded police personnel**, all included once in the uncapped distinct-person population ledger. The police count is a subset, never an additional population.
5. Every officer/personnel member has one canonical BP-03 person identity and one authoritative BP-06 personnel record. A rank, post, position, assignment or role never creates another person.
6. Rank, position, grade, authority, powers, clearance, qualification, appointment and assignment are separate concepts. They must never be treated as interchangeable.
7. Organisational need may require deployment outside an officer's preference, but deployment must respect the applicable authority, competence, qualification, safety, staffing and other recorded constraints.
8. The organisation must continue to function when posts are vacant, personnel are absent, units are unavailable or a command role is temporarily unfilled.
9. The department's structure cannot be changed through uncontrolled narrative generation. Reorganisation is a versioned, authorised change under BP-30/BP-44.
10. No police staffing or personnel seed is authorised by this specification.
11. The user may participate through a police character or other supported character. Character control is independent of police employment status: the user's police character may be player-controlled or may operate autonomously as an NPC when the user chooses that mode.
12. Every police officer, including a user-associated character, is subject to the same substantive rank, service-year eligibility, retirement, shortlist, interview and Chief appointment rules. The Chief selection system must not give a user-associated character preferential or adverse treatment because of player association or control mode.
13. NPC police personnel act autonomously within their roles and simulation rules. Routine NPC appointments, staffing actions, command succession and ordinary institutional activity do not require player approval. A player-controlled character is asked only for decisions that genuinely belong to that character, such as accepting or rejecting a Chief renewal offer.
14. Every police officer must retire compulsorily on completing 35 years of police service. No extension or exception is created by rank or appointment.
15. Academy admission is permitted only at age 35 or younger on the admission date. Anyone older than 35 is ineligible to join the academy.
16. Police Chief selection follows the service-year cohort and interview process in section 6.5. The process is identical for player-controlled and NPC-controlled candidates; the user does not approve the selection outcome.

## 3. Institutional mandate and service scope

### 3.1 Mandate
The SPD's fictional mandate is to maintain public safety and order within Saltwater, prevent and detect crime, respond to incidents, protect people and property, investigate offences, preserve evidence, enforce applicable fictional law and support lawful judicial processes.

The exact constitutional/legal source of powers is owned by BP-01/BP-27/BP-30. BP-05 records the institutional scope and the source authority for each function; it does not invent unlimited police powers.

### 3.2 Functional responsibilities
The department's structure must provide accountable ownership for:
- command and strategic direction;
- local and specialist policing;
- patrol and response;
- emergency communications and dispatch;
- incident and crime recording;
- investigation and case supervision;
- specialist investigative and technical support;
- evidence, forensic and crime-scene interfaces;
- intelligence and analytical support;
- custody and arrest interfaces;
- traffic, roads and public-event policing where required;
- public protection and victim/witness support interfaces;
- professional standards and internal accountability;
- training, recruitment and development;
- personnel, welfare and workforce administration;
- finance, procurement, facilities and resources;
- information, records, technology and communications;
- audit, performance, planning and organisational resilience.

The existence of a function does not require a separate division or a fixed unit. The approved organisational design determines whether a function is a standalone command, division, branch, team, post or shared responsibility.

### 3.3 Jurisdiction
The department's operational jurisdiction is Saltwater's single city-state boundary. Off-map liaison or mutual assistance may be represented as a relationship with an external entity, but it does not create another local police district, territory or playable jurisdiction. Cross-boundary authority must be explicitly sourced and scoped.

## 4. Organisational hierarchy and component model

### 4.1 Supported hierarchy
The architecture must support a hierarchy of:
- department;
- command/portfolio;
- division/directorate;
- branch/section;
- unit/team;
- post/position;
- individual assignment.

Not every level must be used in every branch. A small specialist team may report directly to a division; a large operational division may contain several branches and units. Hierarchy depth is configurable through approved change, not hard-coded as a universal number.

### 4.2 Component identity
Every organisational component receives a stable ID:
- `department_id`;
- `command_id`;
- `division_id`;
- `branch_id`;
- `unit_id`;
- `team_id`;
- `position_id`;
- `post_id`;
- `reporting_link_id`;
- `delegation_id`;
- `structure_version_id`.

IDs are immutable and never reused. Names, reporting lines, scope and parent components may change with version history. A unit's closure does not erase its historical records or the cases/actions it owned.

### 4.3 Structure record
Each component record includes:
- stable ID and component type;
- official name, abbreviation and aliases;
- parent component;
- mission/purpose;
- functional remit;
- included and excluded responsibilities;
- geographic/operational scope;
- command owner and supervisor role;
- positions/posts authorised;
- minimum/target/maximum staffing where approved;
- authority and delegation references;
- required capabilities/qualifications;
- resource dependencies;
- service hours/on-call expectations;
- activation status and effective dates;
- predecessor/successor references;
- provenance and approving authority.

### 4.4 No false hierarchy
A person may hold a rank and occupy a position in a separate organisational branch. A unit may be operationally attached to one command while administratively supported by another. Such relationships must be explicit and typed; do not infer one from the other.

## 5. Rank, position, grade, authority and related distinctions

These concepts are independent dimensions.

| Concept | Meaning | Primary owner |
|---|---|---|
| Rank | Recognised police rank held by an officer | BP-06; progression BP-07 |
| Position | Organisational role/post occupied at a given time | BP-05 structure; appointment BP-06 |
| Grade | Pay/role classification or employment grade | BP-06/BP-33 |
| Authority | Decision/command power delegated by law, policy or appointment | BP-05 framework; BP-30 decision governance |
| Powers | Specific legal/operational powers and limits | BP-27/BP-30; referenced by BP-05 |
| Clearance | Information/system/facility access level | BP-42 |
| Qualification | Verified competence/credential for a task | BP-32 |
| Appointment | Formal placement into a post/acting role | BP-06/BP-30 |
| Assignment | Current operational tasking or deployment | BP-08 |
| Command relationship | Who directs, supervises or is accountable for whom | BP-05 |
| Seniority | Service/rank/appointment precedence under defined rules | BP-06/BP-07 |
| Acting status | Temporary assumption of a defined role with limits | BP-06/BP-30 |

An officer's rank alone does not automatically grant every command power, specialist qualification, clearance or position. A person occupying a senior post may have delegated authority within that post without changing substantive rank. An acting appointment must state its duration, scope, delegations, limits and authorising source.

## 6. Command architecture

### 6.1 Command roles
The department must define:
- chief executive police leadership role;
- deputy/assistant leadership roles if adopted;
- command portfolio owners;
- division heads;
- branch/unit commanders;
- first-line supervisors;
- operational incident commanders;
- specialist advisers and delegated authorities.

The head of service is the **Chief of Police (Police Chief)**. The existing approved organisational baseline defines the command portfolios, divisions, units, ranks and posts. The Police Chief selection procedure is fixed by section 6.5. BP-06/BP-07 own individual service and career records; BP-05 consumes those records without duplicating them.

### 6.2 Command dimensions
Each command role must specify:
- organisational scope;
- command authority;
- administrative responsibility;
- operational decision scope;
- supervision span;
- budget/resource delegation;
- policy approval/recommendation powers;
- emergency succession;
- acting appointment process;
- escalation route;
- accountability and review.

Administrative reporting and operational command may differ. A specialist officer may remain administratively within a specialist unit while temporarily operating under an incident commander. Both relationships must be recorded, with scope and time boundaries.

### 6.3 Command chain and escalation
Every active organisational component must have:
- a valid parent or explicitly approved direct-report relationship;
- an accountable command owner;
- a fallback/succession route;
- a means to escalate urgent operational or welfare concerns;
- a way to record an instruction, its authority, recipient, time and execution status.

No command chain may be circular. A person cannot simultaneously be the sole approver and sole independent reviewer of the same controlled decision where separation is required by the governing policy.

### 6.4 Acting and temporary command
Temporary command arrangements must identify:
- substantive post-holder;
- acting post-holder;
- authorising officer/body;
- start and expected end;
- scope and delegated powers;
- limitations and retained decisions;
- handover record;
- termination/extension event.

An acting role does not silently change the person's substantive rank, grade, clearance or career status.

**Ordinary command succession (all command posts except Police Chief):**

1. Use the current direct line-management reports of the vacant or unavailable command post as the successor pool. A post without an active substantive post-holder contributes no candidate.
2. Candidates must be serving sworn officers in active service, holding a current substantive rank and a current substantive career-post appointment. The substantive rank must fall within the target position's defined rank range.
3. Order eligible candidates by highest substantive rank first (canonical `rank_order`, descending); break equal-rank ties by stable personnel UUID. Acting rank never displaces substantive rank.
4. The first eligible candidate is the default acting command successor. If there is no eligible direct-report candidate, escalate to the next superior occupied command post; do not invent an outside appointee or change the target post's rank requirements.
5. An acting command appointment is an explicit, time-limited authority assignment. It records the acting officer's unchanged substantive post and career appointment, target command post, authorising superior and BP-30 authority reference, start and expected end ticks, scope, delegated authorities, limitations, handover reference, actor, reason and source.
6. The acting authority expires at its expected end tick. Early termination requires a separate append-only termination event and matching termination of its command-delegation record. Renewal is a new appointment with a new idempotency key and handover record.
7. The acting assignment does not promote the officer, change their substantive career post, confer additional clearance or qualifications, or transfer unrelated decision powers. The Police Chief post is excluded from this generic route and always uses section 6.5.

The NPC command process performs routine succession without player approval. BP-30 remains the authority source for governance/delegation decisions; this BP-05 record makes the resulting command assignment and its limits queryable.

### 6.5 Police Chief selection

The Chief of Police is selected from serving sworn officers through a simple, repeatable NPC process:

1. Identify serving sworn officers in the **35th service-year cohort**.
2. If that cohort is empty, move to the 34th service-year cohort, then 33rd, 32nd, 31st and 30th, in that exact order. Stop at the first cohort containing eligible serving officers.
3. Shortlist the **three highest substantive-ranked officers** in that cohort, ordered by the canonical BP-05 rank order. If the cohort contains fewer than three eligible officers, interview all available officers in it; do not pull additional candidates from a lower-priority cohort. Performance scores must not displace a higher-ranked officer from the shortlist.
4. Interview the shortlisted officers using the same six assessment dimensions: leadership and command, operational performance, integrity and professional conduct, decision-making, staff development and welfare, and strategic/administrative performance.
5. Appoint the strongest interview performer. If interview results are tied, use the higher substantive rank; if still tied, use stable personnel identity for a deterministic result.
6. If no serving officer is in any cohort from the 35th through the 30th service year, appoint the highest-ranked serving officer. If multiple officers hold that rank, use stable personnel identity to resolve the tie.

The service-year cohort is determined from the authoritative police service-start record owned by BP-06/BP-07. The 35th service year means the final service year before compulsory retirement on completion of 35 years. A Chief appointment does not cancel or extend the 35-year retirement rule. The Chief post is open to serving sworn officers across substantive ranks 1–9; selection is a position appointment, not an automatic rank promotion. The selected officer retains their substantive rank unless a separate BP-07 rank decision is recorded. The Chief position's delegated service-wide command authority derives from the position, not from the officer's substantive rank. The selection process is run by NPCs and does not require user approval.

The process is deliberately straightforward: one cohort at a time, up to three interviews, and one appointment. It must not create artificial challenges, extra approval gates or player-facing administrative tasks.

### 6.6 Police Chief tenure and renewable appointment

1. Each substantive Police Chief appointment has a **five-year term**.
2. On the **final day of the current five-year term**, the incumbent Chief is offered a further **renewable five-year term**.
3. The incumbent must either accept or reject the renewal offer. Acceptance creates the next five-year term consecutively from the end of the current term; it does not create an overlap or a gap.
4. If the incumbent rejects the offer, the Chief post becomes vacant at the end of the current term and the ordinary BP05 Chief-selection procedure in section 6.5 selects the successor.
5. The same offer-and-decision process repeats at the end of every accepted five-year term. There is no fixed maximum number of renewals.
6. The incumbent's control mode determines who makes the character decision: a player-controlled Chief personally accepts or rejects the offer; an NPC-controlled Chief decides through the established NPC decision system. The player is never asked to approve an NPC's decision.
7. The five-year term does **not** suspend, reset or extend the compulsory 35-year police-service retirement rule. If mandatory retirement, death or another terminal service event takes effect before the five-year term ends, that event ends the Chief's eligibility and the post is filled through the applicable succession/selection process. A renewal cannot carry an officer beyond the mandatory retirement boundary.
8. Term start, term end, offer, acceptance/rejection, resulting vacancy or renewed appointment must be recorded as attributable, effective-dated events using BP37's active temporal calendar. Do not assume a fixed number of ticks per year.

A renewal is a continuation of the same incumbent's Chief office under a new five-year term, not a new rank, promotion or change to substantive rank. The Chief retains their substantive rank and existing position-derived service-wide command authority. Player-control mode does not change eligibility, term length, renewal rules or retirement precedence.

## 7. Divisions and functional architecture

The organisational model must support, but does not force, the following functional portfolios:
1. executive command and strategic management;
2. uniformed/local policing and patrol;
3. emergency communications and dispatch;
4. investigations and specialist crime;
5. intelligence and analytical support;
6. crime scenes, evidence and forensic liaison;
7. custody and prisoner handling interfaces;
8. roads, traffic and public-event operations;
9. public protection and vulnerable-person response;
10. professional standards and complaints;
11. learning, training and development;
12. recruitment, personnel and workforce support;
13. finance, procurement and administration;
14. fleet, facilities, equipment and logistics;
15. information technology, records and communications;
16. planning, performance, inspection and organisational assurance.

These are functional domains, not a pre-approved list of 16 divisions. The final division/branch/unit structure, names and headcount must be recorded in the controlled organisational structure register. A function may be combined with another where scale justifies it, provided ownership and accountability remain unambiguous.

### 7.1 Functional coverage matrix
For every required police function, the register must state:
- accountable owner;
- operational performer;
- supervisor;
- supporting units;
- required competencies;
- resource dependencies;
- service coverage/hours;
- escalation route;
- source records;
- continuity arrangement when unavailable.

No critical function may be left ownerless. No two units may claim exclusive authority for the same decision without an explicit joint or delegated model.

## 8. Positions, posts and establishment

A position is an organisational role; a post is an authorised slot that may be filled or vacant. A position description defines duties and decision scope. A post record defines whether the slot is authorised, funded, active, vacant, frozen or abolished.

Each position/post should define:
- stable ID;
- parent unit;
- role title and purpose;
- duties and boundaries;
- supervisor/reporting line;
- rank/grade eligibility range if defined;
- mandatory qualifications and experience;
- authority and delegations;
- clearance requirements;
- staffing status;
- funding/resource reference;
- shift/on-call requirements;
- effective dates and approval.

A vacancy is an organisational state, not a person. Multiple people cannot simultaneously fill one exclusive post unless the post is explicitly job-shared or uses a defined rotation. A person may not occupy mutually exclusive full-time posts simultaneously without a valid part-time/acting arrangement.

The authorised establishment, filled posts and actual personnel count must reconcile but remain distinct measures.

## 9. Reporting lines, supervision and accountability

### 9.1 Relationship types
Support typed links:
- direct line management;
- operational command;
- professional supervision;
- administrative support;
- functional coordination;
- temporary attachment;
- incident command;
- acting/succession;
- independent oversight.

Each link has start/end time, source, scope and status. A single officer may have multiple relationship types, but the system must prevent ambiguity about who can issue which instruction.

### 9.2 Span of control
The structure should support realistic supervisory capacity without hard-coding a universal span. Each unit defines expected supervisory coverage, shift distribution, specialist complexity and contingency arrangements. Overloaded or unstaffed supervision is a visible organisational risk, not silently ignored.

### 9.3 Accountability
Every material function, post, decision class and record type must have an accountable owner. Responsibility may be delegated, but delegation does not erase the original accountable authority unless formally transferred.

## 10. Organisational lifecycle and change

### 10.1 Component lifecycle
Components support:
- proposed;
- approved;
- active;
- temporarily suspended;
- under reorganisation;
- merged;
- split;
- renamed;
- closed/retired;
- historical.

Only approved components may receive live assignments or command authority. A proposed unit cannot dispatch officers or own cases as an active unit unless explicitly authorised as a temporary task group.

### 10.2 Reorganisation
A reorganisation must include:
- reason and desired outcome;
- affected components and posts;
- old/new structure diagrams or textual hierarchy;
- authority and approval;
- effective in-game date/time;
- staff and command transfer plan;
- open case/incident ownership transfer;
- records and access permissions impact;
- resources, facilities and budget impact;
- temporary coverage and service continuity;
- training/qualification impacts;
- tests and post-change review.

The change must preserve historical reporting lines and command authority at the time of past decisions. It must not rewrite who supervised an officer or owned a case at an earlier date.

### 10.3 Closure and merger
Closing a unit does not close its cases automatically. Cases, incidents, personnel, resources, assets, records and responsibilities must be transferred to valid successors or explicitly retained under a historical custodian. No reference may point to a deleted component.

## 11. Department-wide staffing architecture

BP-05 defines authorised establishment and structural staffing requirements; BP-06 owns individual police personnel records; BP-07 career; BP-08 assignment/rosters; BP-09 resources; BP-33 employment/attendance.

The approximate 500-person police baseline must be represented as distinct individual personnel records, not anonymous headcount alone. All are part of the uncapped distinct-person population ledger. This specification does not seed or allocate those people.

Staffing measures must distinguish:
- authorised posts;
- funded posts;
- filled posts;
- active personnel;
- temporarily absent personnel;
- restricted/unavailable personnel;
- deployable personnel;
- personnel on duty;
- personnel assigned to a unit;
- personnel assigned to an incident;
- vacancies and frozen posts.

A department may have 500 personnel but fewer than 500 deployable officers at a given time. Staffing plans must account for leave, training, sickness, restrictions, command duties, specialist availability, shift coverage and minimum service obligations.

### 11.1 Structural staffing rules
- Every active post has a defined role and valid reporting line.
- Every filled post links to one canonical person/personnel record.
- A personnel record may have only one substantive primary post at a time unless an approved shared/dual-post arrangement exists.
- Temporary acting/attachment assignments are separately recorded.
- No post may be filled by a person who lacks a mandatory qualification or authority unless an explicitly valid supervised exception is recorded.
- Vacancy does not automatically create a replacement person.
- Staffing totals are projections from personnel/post relationships, not independent duplicate headcounts.

## 12. Operational command vs organisational command

Operational command is incident/task-specific and may temporarily supersede ordinary line direction for the scope of the operation. It does not automatically alter the permanent organisational chart.

An operational command record must identify:
- operation/incident ID;
- incident commander and command level;
- command start/end;
- geographic/functional scope;
- delegated authority;
- participating units;
- reporting/communications structure;
- safety and escalation arrangements;
- handover and termination.

An officer can therefore have:
- substantive line manager;
- unit commander;
- shift supervisor;
- incident commander;
- specialist technical supervisor.

The system must resolve which authority applies to a particular action and time. Conflicts must be surfaced and resolved by the relevant policy/command process, not by guessing based solely on rank.

## 13. Interagency and external relationships

The department may maintain structured liaison with:
- emergency-service agencies;
- government and public bodies;
- courts/prosecution/corrections;
- healthcare and welfare providers;
- transport and utility operators;
- educational institutions;
- businesses and property operators;
- community organisations;
- external police or specialist agencies for off-map assistance.

Each relationship defines purpose, contact/liaison role, information-sharing scope, authority, service interface, time validity and provenance. An external agency is an off-map entity reference unless explicitly represented as an in-city organisation under BP-04. No external liaison creates another playable jurisdiction.

BP-11/BP-12 own dispatch and incident handoffs; BP-27/BP-28 own legal process/court interfaces; BP-30 owns institutional agreements and authority.

## 14. Governance and policy interface

BP-05 defines the structural places where governance decisions are made. BP-30 owns policy lifecycle, command orders, delegation and institutional governance. BP-31 owns standards, complaints and discipline. BP-32 owns training and qualifications, including academy admission enforcement. BP-33 owns employment processes. Routine NPC decisions are resolved autonomously; no routine user approval is required.

The organisational architecture must provide:
- policy owner and approving authority;
- command authority register;
- delegation register;
- meeting/briefing and decision forums where used;
- audit/inspection access;
- complaints and escalation route;
- succession and continuity plan;
- controlled organisational chart versions.

A policy cannot be treated as valid solely because it appears in an officer's narrative. It must have a source, owner, approval state, effective time and version.

## 15. Security, clearance and information architecture

BP-05 specifies structural security roles and sensitivity needs; BP-42 owns actual permission enforcement.

The architecture must distinguish:
- public organisational information;
- internal operational information;
- confidential personnel/HR information;
- restricted intelligence/investigation information;
- sensitive operational plans and tactics;
- protected witness/victim information;
- executive/command material;
- system administration and security credentials.

A rank or position does not automatically grant unrestricted access. Clearance, task purpose, case assignment, role and explicit permissions must be evaluated by BP-42. The department's chart must not expose hidden case truth or confidential information through titles, unit names, staffing summaries or reporting metadata.

## 16. Department activity and institutional continuity

The department is a single-player institution. The user is the only player; all other people are NPCs. NPCs fill and perform their roles autonomously, and the department continues operating without the user having to approve routine internal decisions.

The department must function across:
- ordinary shifts;
- peak demand;
- simultaneous incidents;
- major emergencies;
- command vacancies;
- staff absence;
- specialist unavailability;
- unit suspension;
- resource shortage;
- system outage;
- investigation/case surges;
- reorganisation;
- leadership succession.

Continuity rules:
- command succession is explicit;
- urgent functions have fallback ownership;
- critical records remain accessible to authorised successors;
- open cases and incidents retain accountable owners;
- resource limitations are visible;
- staff cannot be double-booked;
- absence does not silently transfer authority;
- a closed unit's responsibilities are transferred or suspended explicitly;
- no operational command or event proceeds while the simulation clock is paused.

BP-35/BP-37 govern simulation activity and time. BP-05 supplies valid organisational state and authority relationships.

## 17. Data and event contracts

BP-05 defines logical records; BP-38 determines physical schemas and constraints.

| Record family | Required meaning | Owner |
|---|---|---|
| Department profile | Mandate, jurisdiction, status, version | BP-05 |
| Structure version | Complete effective-dated hierarchy | BP-05 |
| Organisational component | Unit/division/branch identity and remit | BP-05 |
| Position/post | Duties, authority, requirements and vacancy state | BP-05 |
| Reporting relationship | Typed, scoped, time-valid command/supervision link | BP-05 |
| Authority framework | Structural authority classes and delegation references | BP-05/BP-30 |
| Command succession | Primary/fallback/acting command and effective interval | BP-05/BP-30 |
| Establishment plan | Authorised/funded post totals and staffing assumptions | BP-05/BP-34 |
| Personnel occupancy link | Person/personnel ID filling a post | BP-06 |
| Career/rank history | Rank, service start, service-year and career transitions | BP-06/BP-07 |
| Retirement event | Mandatory retirement on completion of 35 years of police service | BP-06/BP-07 |
| Academy admission | Admission-age check; maximum age 35 inclusive on admission date | BP-32 |
| Police Chief selection | Ordered service-year cohort, top-three substantive-rank shortlist, interview and appointment | BP-05 using BP-06/BP-07 records |
| Duty/assignment link | Current operational deployment | BP-08 |
| Operational command record | Incident-specific command and handover | BP-08/BP-12 |
| Governance decision | Policy/order/delegation approval | BP-30 |
| Structural change event | Reorganisation, transfer, closure or creation | BP-05/BP-30/BP-44 |
| Structure audit | Reconciliation of posts, personnel and reporting lines | BP-05/BP-38 |

Every material structure/authority change records unique event ID, component IDs, prior/new state, effective in-game time, recorded time, actor, authority, reason, source, approvals, impact links and test evidence.

## 18. Failure modes and edge cases

The architecture must handle:
- vacant chief or senior command role;
- simultaneous absence of multiple commanders;
- acting appointment with limited authority;
- acting appointment expiry during an active operation;
- conflicting administrative and operational reporting lines;
- circular reporting relationship;
- officer assigned to a unit that has closed;
- post filled by an ineligible or unqualified person;
- one officer occupying incompatible exclusive posts;
- unit with no supervisor or insufficient coverage;
- unit with more cases/tasks than its staffing can support;
- command role held by a person whose rank differs from normal expectation;
- temporary task group without permanent chart status;
- interagency command handoff;
- emergency command succession;
- structure change while incidents/cases remain open;
- reorganisation with staff, resources and records in transit;
- duplicate component names or IDs;
- retired unit referenced by a historical record;
- unauthorised command/position change;
- authority claim unsupported by policy/appointment;
- rank incorrectly used as a proxy for clearance or power;
- staffing total inconsistent with BP-06/BP-08/BP-33;
- command decisions made while simulation time is paused.

The system must preserve the last valid structure, reject invalid authority transitions and record a resolvable exception. It must not invent a commander or transfer responsibility silently.

## 19. Acceptance criteria and test suite

### A. Institutional mandate and hierarchy
- **AC-A01:** Exactly one Saltwater Police Department institutional identity exists.
- **AC-A02:** Its jurisdiction resolves only to the approved Saltwater city-state.
- **AC-A03:** Every active component has a valid identity, parent/reporting structure and accountable owner.
- **AC-A04:** Hierarchy supports department, command, division, branch, unit, team and post without forcing unused levels.
- **AC-A05:** No circular command/reporting relationships are accepted.
- **AC-A06:** Every critical function has an accountable owner and continuity route.

### B. Authority distinctions
- **AC-B01:** Rank, position, grade, authority, powers, clearance, qualification, appointment and assignment are separately represented.
- **AC-B02:** Rank alone cannot grant a position, qualification, clearance or unrecorded delegation.
- **AC-B03:** Acting appointments include scope, start/end, authoriser and limitations.
- **AC-B04:** Administrative and operational command relationships can coexist without ambiguity.
- **AC-B05:** Every command decision resolves the authority applicable at its effective time.

### C. Posts and staffing
- **AC-C01:** Every authorised post has duties, eligibility, reporting line and status.
- **AC-C02:** Vacant, frozen, funded, filled and abolished posts are distinct.
- **AC-C03:** Every filled post links to one canonical BP-03 person and BP-06 personnel record.
- **AC-C04:** Approximately 500 individually recorded police personnel reconcile as a subset of the uncapped distinct-person population ledger.
- **AC-C05:** Staffing summaries reconcile to BP-06, BP-08 and BP-33 without duplicate counts.
- **AC-C06:** Ineligible/underqualified appointments are rejected or recorded only under a valid exception.
- **AC-C07:** Exclusive posts cannot be double-filled.

### D. Command, continuity and change
- **AC-D01:** Command succession resolves when a post-holder is absent or vacant.
- **AC-D02:** Temporary acting command expires or is renewed through an authorised event.
- **AC-D03:** Operational command is scoped to its incident/task and does not silently alter the permanent chart.
- **AC-D04:** Unit closure/reorganisation transfers or explicitly suspends open responsibilities.
- **AC-D05:** Historical command relationships remain queryable at the time of past decisions.
- **AC-D06:** Reorganisation records authority, reason, impact, effective time and evidence.
- **AC-D07:** No command/structure event executes while simulation time is paused.

### E. Governance and interagency
- **AC-E01:** Structural authority and policy approval are linked to BP-30 governance records.
- **AC-E02:** Professional standards and complaint ownership resolve to BP-31.
- **AC-E03:** Training/qualification requirements resolve to BP-32.
- **AC-E04:** Employment and attendance resolve to BP-33.
- **AC-E05:** Interagency relationships have defined purpose, authority, scope and time validity.
- **AC-E06:** External liaison cannot create a second playable jurisdiction.

### F. Security and quality
- **AC-F01:** Rank and position do not bypass BP-42 permission checks.
- **AC-F02:** Restricted personnel, intelligence and operational information are not exposed through organisational views.
- **AC-F03:** Every material structural change is attributable and auditable.
- **AC-F04:** Component identity, reporting lines and post occupancy reconcile across version changes.
- **AC-F05:** Historical references to retired components remain valid.
- **AC-F06:** All tests have source requirement links and reproducible evidence.

### G. Player/NPC and service-policy rules
- **AC-G01:** The user is the only player-controlled person; all other people are NPCs.
- **AC-G02:** NPC staffing, ordinary appointments and command succession proceed without routine user approval.
- **AC-G03:** Police retirement is compulsory at completion of 35 years of service, including for senior ranks and the Police Chief.
- **AC-G04:** Academy admission rejects applicants older than 35 on the admission date and permits applicants aged 35 or younger.
- **AC-G05:** Police Chief selection checks service-year cohorts in the order 35, 34, 33, 32, 31, 30 and stops at the first non-empty eligible cohort.
- **AC-G06:** The Chief shortlist contains up to three highest substantive-ranked officers from that cohort; performance scores cannot displace a higher-ranked officer. All available candidates are interviewed when fewer than three exist.
- **AC-G07:** If no serving officer exists in any cohort from 35 through 30, the highest-ranked serving officer is selected.
- **AC-G08:** Chief selection and retirement rules do not create an exception to the mandatory 35-year retirement point.
- **AC-G09:** Every substantive Police Chief appointment has a five-year term recorded against the active BP37 calendar.
- **AC-G10:** On the final day of each term, the incumbent NPC receives a renewable five-year offer and an attributable accept/reject decision is recorded; no player approval is requested.
- **AC-G11:** Acceptance creates a consecutive next five-year term; rejection creates a vacancy and invokes the existing Chief-selection procedure.
- **AC-G12:** No Chief term or renewal may extend police service beyond the mandatory 35-year retirement boundary; retirement takes precedence over an unexpired term or renewal.

Required test classes: hierarchy integrity, circularity, authority resolution, acting-role expiry, vacancy/succession, staffing reconciliation, reorganisation migration, historical query, interagency boundary, permission enforcement, concurrent command changes, paused-clock protection, scale and regression. The service-policy integration must additionally test every cohort fallback, fewer-than-three candidates, metric ties, the below-30 highest-rank fallback, age 35/36 academy boundaries, and 35-year retirement boundaries.

## 20. Source traceability

| Source IDs | BP-05 obligation |
|---|---|
| S23.R01–R04; S23.T01 | Mandate, ranks/positions/authority distinctions, hierarchy, appointment and organisational functionality |
| S24.R01–R03; S24.T01 | Personnel/career and competence interfaces |
| S25.R01–R03; S25.T01 | Roster, staffing, deployment and attendance interfaces |
| S26.R01–R03; S26.T01 | Command, policy, orders, supervision and accountable decisions |
| S48.R01–R03; S48.T01 | Role structure, least privilege, information boundaries and audit |
| X01–X10 | Stable identity, source of truth, time, reconciliation, epistemic distinction, originals, pause, text-first, police-depth and evidence-based completion |

The complete source wording and exact source pointers remain in the preserved 52-division JSON and crosswalk.

## 21. Resolved baseline and remaining interfaces

The initial organisational baseline is implemented in `db/proposals/0023_bp05_police_architecture.sql` and accepted by disposable PostgreSQL regression:

- one Saltwater Police Service department;
- four command portfolios;
- 12 divisions;
- 31 operational/support units;
- 48 canonical organisational components and 47 parent reporting relationships;
- nine substantive ranks (Recruit is a service standing, not a rank);
- 24 position definitions;
- 500 authorised posts, initially vacant and not falsely populated.

Follow-on proposal `db/proposals/0041_bp05_architecture_relationships_and_functional_coverage.sql` extends the baseline with effective-tick reporting snapshots, typed relationship scopes, overlap/cycle rejection for hierarchical reporting links, an immutable structure-change event ledger, and an accountable owner/performer/supervisor register for all 16 functional domains. The initial coverage map names the existing components; it does not create additional divisions, units, posts or personnel. The proposal also seeds 499 direct line-management links, one for every authorised post except the Chief post, without inventing occupants. Test coverage is in `tests/pkg001/bp05_architecture_controls_acceptance.sql`.

The service-policy decisions in sections 2 and 6.5 are fixed. BP-06/BP-07 own authoritative service-start, service-year, retirement, rank and post-appointment records; BP-32 owns academy admission-age enforcement. BP-05 owns the Police Chief selection procedure and the organisational meaning of the Chief position.

The pure NPC Chief decision function is implemented in `runtime/police_chief_selection.py` with tests in `tests/pkg001/test_police_chief_selection.py`. It consumes a supplied BP06/BP07 snapshot and returns the selected cohort, up-to-three shortlist and interview winner. It does not yet read the database or persist a Chief post appointment. The remaining Chief integration requires authoritative upstream service-year and interview-assessment records and the controlled post-appointment interface.

Proposal `db/proposals/0042_bp05_command_succession_and_acting_command.sql` implements ordinary non-Chief succession from occupied direct-report posts, substantive-rank eligibility and deterministic ordering, time-limited acting command authority, authorising-superior validation, handover/authority/limits provenance, early termination events and matching command-delegation termination. It explicitly excludes the Chief post. Acting command authority is an overlay on the officer's existing substantive career post and does not change rank or career history. BP07 proposal `0044_bp07_npc_career_episodes.sql` makes the shared career model available to NPC personnel without inventing player profiles. Empty-establishment acceptance is in `tests/pkg001/bp05_command_succession_acceptance.sql`; positive-path rank, eligibility, tie-break, authoriser, appointment, overlap, expiry and handover acceptance is in `tests/pkg001/bp05_command_succession_positive_path_acceptance.sql`. No command successor or acting appointment is fabricated in the unstaffed opening establishment.

Proposal `db/proposals/0045_bp05_historical_command_authority_resolution.sql` adds tick-specific BP06 service-state resolution and replaces non-Chief succession candidate resolution with an effective-time query over service events, career status events, substantive rank assignments, substantive post appointments and direct line-management relationships. Acting-command validation now checks the candidate, substantive source post and superior authoriser at the appointment tick rather than consulting current-state service/rank projections. The positive-path acceptance fixture includes a future-effective substantive promotion and proves that the officer remains ineligible before its effective tick and becomes eligible from that tick. Historical life/scope eligibility is not inferred from current BP03 population state; that requires a separate authoritative BP03 temporal-status interface.

Proposal `db/proposals/0050_bp05_command_authority_access_controls.sql` places the handover writer behind a fixed-search-path SECURITY DEFINER function granted only to `sw_game_command`. Game roles receive no direct ledger table privileges, and the BP35 enqueue trigger is not directly executable. Broad personnel/command read access is intentionally deferred to BP42's purpose- and scope-filtered read interface.

Proposal `db/proposals/0049_bp05_handover_event_dispatch.sql` connects accepted organisational handovers to the BP35 deterministic event-work queue. The handover record is persisted at the current committed tick while a confidential work item is scheduled for the handover's effective tick, using the canonical event ID, handler/version contract, source division, actor and idempotency key. The dispatcher owns due-time claiming, retries and completion; BP05 does not invent a separate clock or duplicate BP35's queue lifecycle.

Proposal `db/proposals/0046_bp05_organisational_command_handover.sql` adds an append-only organisational command handover ledger, distinct from BP12 incident command handover. It supports succession between substantive command-post appointments and between time-limited acting-command appointments, recording the command post, outgoing/incoming officers and appointment references, superior authoriser, accepted release/receipt acknowledgements, transferred responsibilities, outstanding actions, decision record, source and effective simulation tick. The handover writer verifies the outgoing authority immediately before the transfer tick, the incoming authority from that tick, and an active substantive holder in the target post's superior reporting chain. It is idempotent and produces a core simulation event. The dedicated Police Chief selection procedure remains separate; Chief appointments are not processed as ordinary organisational handovers.

Proposal `db/proposals/0043_bp05_controlled_structure_change_writer.sql` adds an idempotent, authority/provenance-controlled component change writer for rename, reparent, suspend, reactivate and close actions. It creates immutable structure/component versions and change events, terminates old reporting links through an append-only termination ledger, resolves reporting history at any tick, and rejects unsafe reparent/suspend/close operations while posts, positions, active children or critical functional responsibilities still require migration. Every request must include an impact manifest confirming preservation of open cases, assignments, resources and historical records. Acceptance is in `tests/pkg001/bp05_structure_change_acceptance.sql`. The writer deliberately blocks complex reorganisations until their post/position/functional migration is implemented; it does not silently move cases, personnel, posts or resources.

## 22. Completion statement

**Design status:** `USER_DIRECTED_CANON` — the institutional architecture, four-command structure, 12-division/31-unit establishment, nine-rank catalogue, 24 positions, 500-post establishment, functional ownership map and Chief-selection policy are specified.  
**Implementation status:** BP05's 49 criterion-level requirements are implemented and verified at their specified boundaries. This includes the structural baseline, command succession and acting authority, NPC appointment/retirement and Chief lifecycle, controlled organisational change/reorganisation, authority resolution, funded-post state separation, and the minimum BP30/BP31/BP32/BP33/BP34/BP37/BP42 owner interfaces required by the BP05 criteria. Wider lifecycle work owned by those divisions remains their responsibility and is not claimed as BP05 implementation.
**Test status:** the complete BP05 disposable PostgreSQL workflow [47379268088](https://github.com/Joshuaogri/saltwater/actions/runs/47379268088) and Python/runtime regression workflow [47379268080](https://github.com/Joshuaogri/saltwater/actions/runs/47379268080) passed. The BP04 off-map organisation containment acceptance [46174789209](https://github.com/Joshuaogri/saltwater/actions/runs/46174789209) and BP01 foundational canon suite [45864752181](https://github.com/Joshuaogri/saltwater/actions/runs/45864752181) also passed.
**Verification status:** **49/49 criteria Verified (100%)**. No criterion remains Partial, Blocked or Not evidenced. The criterion-level source/test/run evidence is recorded in `docs/implementation/BP05-criterion-to-test-traceability-2026-11-30.md`. This closes BP05 at the defined acceptance boundaries; it does not claim that all 44 blueprint divisions or every wider owner lifecycle is complete.

**Latest closeout evidence:** [BP05 disposable workflow 47379268088](https://github.com/Joshuaogri/saltwater/actions/runs/47379268088) passed on `main`.

No production Neon schema, migration, seed, import, upload or database write was performed or authorised by this closeout.


## Chief renewal actor-binding update (2026-11-30)

Proposal `db/proposals/0081_bp05_chief_term_decision_actor_binding.sql` replaces the lifecycle writer with an incumbent-bound decision guard. `renewal_accepted` and `renewal_rejected` must identify either (a) the active player principal whose immutable `sw_player.identity_binding` resolves to the incumbent Chief's canonical person, or (b) the incumbent personnel UUID when the person has no player identity binding. This prevents a player from deciding for another character and prevents an NPC decision from being attributed to a player-controlled Chief. The existing offer/terminal event path and append-only event ledger remain unchanged. Disposable BP05 acceptance is wired to apply the additive proposal and assert the guard; execution evidence is pending. Automatic offer scheduling, NPC renewal decision policy, next-term appointment, rejection-to-vacancy flow and retirement precedence remain outstanding.


## BP05 implementation verification — incumbent-bound Chief renewal actor attribution (2026-11-30)
Proposal `0081_bp05_chief_term_decision_actor_binding.sql` replaces the Chief term lifecycle writer with an incumbent-bound actor check for renewal acceptance/rejection. The actor must be the active player principal whose immutable identity binding resolves to the incumbent Chief's canonical person, or the incumbent personnel UUID where no player binding exists. Other, malformed and cross-character actor references are rejected. The proposal applies successfully in the BP05 disposable architecture workflow [run 46414951369](https://github.com/Joshuaogri/saltwater/actions/runs/46414951369), which passed all steps. The first run exposed and led to correction of a duplicate function declaration; the final run verifies proposal application and the existing writer contract. **Direct positive/negative renewal-decision execution tests remain outstanding, so this actor-attribution path is not yet fully verified.** Production Neon remains untouched.


## NPC renewal decision acceptance (2026-11-30)
The disposable BP05/BP07 positive-path fixture now creates a canonical Chief term and exercises the real lifecycle writer at the final tick: it records the offer, rejects an acceptance by another officer, accepts using the incumbent unbound NPC's personnel UUID, and confirms idempotent replay. The expanded BP05 disposable workflow [run 46415204326](https://github.com/Joshuaogri/saltwater/actions/runs/46415204326) passed all steps, including the new SQL decision path and the mandatory-retirement positive path. This verifies the NPC positive path and non-incumbent rejection. Player-bound Chief positive/negative calls remain outstanding, as do automatic offer scheduling, NPC decision policy, next-term creation, rejection-to-vacancy/selection, and retirement-precedence integration. Production Neon remains untouched.


## BP05 final closeout — 2026-12-04

**Final status: COMPLETE at the BP05 acceptance boundary.** The 49-criterion traceability register reports 49 Verified, 0 Partial, 0 Blocked and 0 Not evidenced. The final disposable PostgreSQL acceptance [47379268088](https://github.com/Joshuaogri/saltwater/actions/runs/47379268088) and Python/runtime regression [47379268080](https://github.com/Joshuaogri/saltwater/actions/runs/47379268080) both passed. The closeout reused existing implementations, added only the bounded BP30 agreement interface required by AC-E05, corrected overextended AC-C02/AC-E06/AC-F06 evidence classifications, and updated the traceability record. No production Neon write occurred. Further work belongs to the next blueprint and to wider owner-division scope; BP05 is not to be rebuilt or reopened absent a specific regression.
