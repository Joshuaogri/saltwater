> **Active BP-08 division specification — restored under SW-CANON-003 on 2026-12-01.** This original division remains independently active within BP01–BP44. The BP01–BP15 consolidation is historical only; any evidence produced under it must be mapped to this division's original requirements and acceptance catalogue and cannot replace them.

# BP-08 — Units and Deployment

**Project:** Saltwater, fictional sovereign city-state; one city and one jurisdiction  
**Blueprint division:** BP-08 of the fixed 44-division structure  
**Specification:** DESIGNED_DRAFT | **Implementation:** PARTIAL | **Test:** PARTIAL | **Verification:** PARTIAL

## 1. Purpose

Define the police organisational unit catalogue, unit lifecycle, command and supervisory assignment, establishment and staffing allocation, personnel-to-unit membership, posting, temporary attachment, specialist capability, deployment authority, operational availability, geographic responsibility, inter-unit coordination, deployment history and unit-level readiness.

BP-08 answers: **which police units exist, what they are authorised and equipped to do, who belongs to them, who commands them, and how personnel are assigned or deployed across the city**.

It must support a coherent, active police service across Saltwater's single city. It must support routine geographic patrol, response, investigation, specialist support, command, custody-related functions and administrative services without assuming every unit is simultaneously staffed or available. Unit names and final hierarchy are configurable policy, not invented canon.

## 2. Scope and authoritative boundaries

### In scope
- Unit catalogue, types, functions, mandates, geographic remit and lifecycle.
- Parent/child unit relationships and reporting structure.
- Commanding officer, deputy, supervisors and acting command assignments.
- Approved establishment: authorised posts, grades/ranks, staffing targets and capacity.
- Personnel membership, primary/secondary affiliation, posting and attachment intervals.
- Deployment eligibility, capability, availability and restriction evaluation.
- Routine, temporary, surge, event, emergency and cross-unit deployment.
- Geographic coverage, beat/sector responsibility and handover of responsibility.
- Unit readiness and capability summaries derived from personnel and resources.
- Deployment orders, acknowledgements, changes, cancellation, relief and completion.
- Unit history, audit, performance summaries and operational interfaces.

### Exclusions and owners

| Concern | Owner | BP-08 relationship |
|---|---|---|
| Overall institutional architecture and rank/position/authority catalogues | BP-05 | Uses approved structure and authority |
| Individual identity, personnel master and employment status | BP-06 | References personnel records |
| Career progression, substantive rank and acting-career history | BP-07 | Consumes career eligibility and appointment outcomes |
| Vehicles, equipment, facilities, communications devices and inventory | BP-09 | Consumes availability/capability references |
| Patrol activity, patrol task execution and field tactics | BP-10 | Receives deployment assignments and returns status |
| Call-taking, CAD queue, dispatcher workflow and radio | BP-11 | Receives resource availability and dispatch status |
| Incident command and incident lifecycle | BP-12 | Supplies incident-specific operational tasking |
| Case assignment and investigative direction | BP-15/BP-16 | Receives authorised investigative allocation |
| Specialist training and qualification awards | BP-32 | Consumes verified qualification status |
| HR transactions, leave and employment administration | BP-33 | Consumes authoritative status/availability events |
| Canonical time, calendar, recurrence and schedule execution | BP-37 | Consumes temporal services; BP-08 remains owner of police roster content and duty assignment |
| Unit/personnel persistence and records | BP-38/BP-39 | Stores canonical records and history |
| Permissions and protected assignments | BP-42 | Enforces visibility and action authority |

BP-08 owns the organisational membership, planned police duty roster and deployment assignment records. It does not own canonical clock/calendar or schedule-execution services (BP-37), personnel identity or service history (BP-06), actual attendance and leave records (BP-33), substantive career/rank progression (BP-07), resource inventory/readiness (BP-09), or the operational execution of a patrol/call/case task (BP-10/BP-11/BP-12). BP-37 supplies temporal and recurrence services; BP-08 owns the police roster's staffing and assignment content; BP-33 records actual attendance/leave, which may differ from the plan.

## 3. Governing invariants

1. Every unit has a stable unique ID, controlled type, mandate, lifecycle state and accountable parent or explicitly declared top-level status.
2. A unit's existence does not imply it is staffed, equipped, open, on duty or operationally available.
3. Every person assigned to a unit references one BP-06 personnel identity. No duplicate personnel are created by posting or attachment.
4. Substantive rank, position, career appointment, unit membership, supervisor relationship, operational command and temporary tasking remain separate records.
5. Unit membership does not itself confer rank, legal powers, clearance, qualification or authority.
6. No assignment may exceed approved establishment or bypass required rank, qualification, clearance, fitness, duty-status or resource constraints unless a recorded authorised exception permits it.
7. A unit cannot command itself through a circular hierarchy; parent-child relationships must be acyclic and valid.
8. A person cannot hold incompatible simultaneous primary postings. Secondary membership and temporary attachments require explicit compatibility rules and effective intervals.
9. Deployment is time-bounded or explicitly ongoing, has an authority/source, scope, destination/function and accountable supervisor, and is recorded in history.
10. An operational deployment cannot silently change the person's substantive rank, position or permanent unit.
11. Deployment orders cannot make an unavailable, suspended, deceased, separated or otherwise ineligible person operationally available.
12. A deployment must not exceed the authority of the issuing officer or the delegated powers of the deployed person.
13. Unit readiness is derived from current verified personnel/resource/qualification/availability inputs; it is never a manually asserted guarantee that a unit can perform every task.
14. Geography is limited to the single sovereign city-state of Saltwater. No unit may establish jurisdiction over another city, country or external territory.
15. No simulation time advances while the player is absent. Membership and deployment durations, rotation, temporary attachments and scheduled transitions freeze with the simulation clock.
16. Every material change is attributable, versioned and historically recoverable. Corrections supersede; they do not erase.
17. Player and NPC personnel are governed by the same unit and deployment rules.
18. The hard population cap remains 10,000 living people total, including police personnel. Unit creation does not create people; recruitment is controlled by BP-03/BP-33.
19. Hidden case facts and offender identities must not be exposed through unit rosters, deployment screens or operational summaries without legitimate access. The exact command bingo remains the only reveal trigger for culprit/accomplice/perpetrator identity.
20. The fixed 44-division blueprint structure is not changed by this specification.

## 4. Unit catalogue and organisational model

### 4.1 Unit record

Minimum fields:
- unit_id: stable opaque identifier;
- unit_code: human-readable controlled code, unique within its namespace;
- official_name and short_name;
- unit_type_id and functional_domain;
- mandate, authorised functions and prohibited functions;
- parent_unit_id, hierarchy path/projection and reporting destination;
- lifecycle_state and effective start/end;
- geographic remit references (citywide, district, sector, beat, facility or case/task scoped);
- command post/position reference from BP-05;
- authorised establishment reference and staffing capacity;
- capability profile and prerequisite qualifications;
- access classification and operational sensitivity;
- policy version, record version, provenance and audit metadata.

Names/codes may change under controlled change; unit_id does not. A disbanded unit is closed, not deleted. Re-establishing a unit may create a new unit ID or a formally versioned successor relationship; it must not silently reuse the old identity.

### 4.2 Unit types

The catalogue must support configurable unit types, not hard-code an exhaustive structure. Expected functional categories include:
- command and executive coordination;
- geographic/local policing;
- response and patrol;
- investigations and casework;
- specialist investigative or technical support;
- traffic/road policing;
- public order/event support;
- custody and prisoner-related functions;
- training and professional development;
- standards/oversight;
- intelligence and analytical support;
- communications/dispatch liaison;
- administration, logistics and staff support.

These are capability categories, not a mandate to create one unit for every label. BP-05 approves the actual structure and BP-44 governs catalogue changes.

### 4.3 Hierarchy

A unit may have one parent unit at a time unless an explicitly modelled matrix relationship is used. Matrix/reporting links must be typed (administrative, operational, specialist, oversight or support) and cannot be mistaken for command authority. The hierarchy must be acyclic. Each unit has a defined reporting destination and escalation path. A top-level unit must be explicitly identified as such.

### 4.4 Mandate and boundaries

Each unit's mandate defines:
- purpose and authorised functions;
- geographic or functional scope;
- services it provides and receives;
- command and escalation relationships;
- capabilities required to perform each function;
- functions it is prohibited from exercising;
- dependency and referral routes.

A unit label alone does not grant statutory power. Authority and legal powers are governed by BP-05 and applicable game canon.

## 5. Establishment, posts and staffing capacity

### 5.1 Establishment

The approved establishment is the authorised structure of posts by unit, role/position, rank/grade requirement and capacity. Fields include establishment_id, unit_id, post/position reference, authorised count, effective interval, approval reference, budget/grade reference where relevant, and policy version.

Establishment is not actual staffing. A unit may be:
- fully staffed;
- under-strength;
- over-strength only under authorised temporary exception;
- vacant/unfilled;
- suspended or not yet activated.

### 5.2 Capacity controls

Assignment checks the active establishment at the effective time. Over-strength assignment is rejected unless a competent authority records the exception, scope, reason, duration and funding/HR implications where required. Temporary surge capacity must be separately represented and expire or be reviewed; it must not permanently inflate establishment through repeated informal extensions.

The overall police headcount is constrained by the 10,000 total living-person cap and the approved population model. BP-08 cannot create a personnel identity or bypass BP-03 population admission.

### 5.3 Posts versus people

A post is an authorised organisational slot; a person is an individual employee. One post may have successive incumbents over time but not multiple simultaneous substantive incumbents unless explicitly designed as a shared/rotational post. A person may have a substantive post and a separately authorised temporary acting role. Vacant posts remain recorded.

## 6. Command, supervision and responsibility

### 6.1 Command assignments

A command assignment identifies the unit, command role/post, incumbent personnel ID, authority basis, start/end, substantive or acting status, delegated scope and approval reference. The unit's command post may be vacant. Command assignment does not automatically grant authority beyond BP-05.

### 6.2 Acting command and absence

Where a commander is absent, unavailable, conflicted or removed, the unit follows an approved succession/delegation order. Acting command must identify:
- appointing authority;
- acting incumbent;
- effective interval;
- command scope and limitations;
- handover/acknowledgement;
- expiry and reversion/successor.

No acting command is inferred merely because a person is the most senior present. If the chain is vacant or conflicted, use the authorised alternate in BP-05; do not permit self-appointment.

### 6.3 Supervisory links

A supervisory assignment is explicit and effective-dated. A supervisor may supervise personnel without being their substantive line manager only where a typed operational/specialist supervision relationship permits it. Supervisory responsibility, career reporting line and incident command are distinct. Multiple supervisors must have clearly scoped domains and no contradictory authority.

### 6.4 Span and continuity

BP-05 may define expected span-of-control limits. BP-08 validates configured limits and flags exceptions; it must not invent numerical thresholds. Vacancies, leave and absences trigger succession/coverage processes, not deletion of the unit or automatic authority transfer.

## 7. Personnel membership and posting

### 7.1 Membership record

Minimum fields:
- membership_id, personnel_id, unit_id;
- membership_type (primary, secondary, attachment, temporary task group, liaison);
- position/post reference where applicable;
- supervisor reference;
- start_at, planned_end_at, actual_end_at;
- assignment authority and source transaction;
- posting reason and geographic/function scope;
- eligibility validation snapshot;
- status, policy version, audit metadata.

A person has one primary operational posting at a time by default. Additional memberships require explicit permission and compatible workload/authority rules. A temporary task group membership must not overwrite the substantive primary posting.

### 7.2 Posting workflow

1. Identify operational/organisational requirement and authorised vacancy or temporary need.
2. Select candidate using verified personnel status, career eligibility, qualifications, clearance, restrictions and availability.
3. Validate establishment and post compatibility.
4. Obtain competent approval.
5. Set effective date and duration/conditions.
6. Create membership and command/supervisory links as needed.
7. Notify affected employee and units.
8. Transfer responsibilities, equipment and active work through owning systems.
9. Close prior membership at the correct effective time.
10. Record acknowledgement, handover and audit.

A failed validation leaves existing membership unchanged. No employee may be silently moved by a narrative event.

### 7.3 Transfers and attachments

Permanent transfer closes prior primary membership and starts the new one with no gap/overlap unless explicitly authorised. Temporary attachment retains the home unit and specifies host unit, purpose, authority, duration, supervision, equipment responsibility and return condition. Secondment to an external organisation is a BP-07/BP-33 employment arrangement; BP-08 records only the unit interface and must not create an external jurisdiction.

### 7.4 Restrictions and eligibility

Before membership/deployment, validate:
- active police employment/service status;
- duty and leave status;
- suspension/restriction;
- required rank/position eligibility;
- mandatory qualifications and currency;
- clearance/access;
- fitness or operational restrictions where represented;
- conflict of interest and incompatibility;
- workload and shift availability;
- establishment capacity.

A restriction may prohibit a function but permit another. Store the actual scope; do not reduce all restrictions to a generic unavailable flag. The system must not disclose confidential underlying reasons to unauthorised users.

## 8. Deployment model

### 8.1 Deployment record

A deployment is an operational assignment of a person, team or unit to a defined task, area, event, incident, case support function or temporary operational objective. Minimum fields:
- deployment_id and deployment type;
- subject type and subject ID (person/team/unit);
- originating unit and current accountable unit;
- task/incident/case/event reference where permitted;
- geographic scope or location reference within Saltwater;
- objective, authorised functions and restrictions;
- issuing authority and order/reference;
- start_at, planned_end_at, actual_end_at;
- operational supervisor/commander;
- personnel/resource composition references;
- acknowledgement/status and status history;
- priority, confidentiality and policy version.

### 8.2 Deployment types

Support routine beat/sector assignment, shift deployment, call/incident response, case support, planned operation, event/public-order support, specialist assistance, temporary reinforcement, mutual support between Saltwater units, protective/escort function where authorised, training exercise and emergency redeployment. Types are configurable and cannot extend Saltwater jurisdiction beyond the city-state.

### 8.3 Deployment lifecycle

Suggested states: proposed, awaiting approval, authorised, issued, acknowledged, mobilising, active, paused/held, reassigned, stood down, completed, cancelled, expired, rejected. The implementation must define legal transitions and distinguish order status from execution status.

A deployment order:
1. validates issuer authority and tasking scope;
2. validates unit/person availability, competence, clearance and resource needs;
3. checks conflicts with existing deployments and duty roster;
4. confirms operational supervisor and communications route;
5. records approval and issue;
6. obtains acknowledgement or records a controlled no-acknowledgement exception;
7. updates resource availability for BP-10/BP-11;
8. tracks changes, relief, handover and completion;
9. releases personnel/resources only when owning operational workflow confirms release.

### 8.4 Tasking and operational command

The originating authority, task commander, home-unit supervisor and incident commander may be different people. Each role is separately recorded with scope and precedence. An incident commander under BP-12 controls incident objectives within authorised remit; BP-08 records resulting deployment and accountability. A case investigator under BP-15/BP-16 may request support but cannot independently command a unit outside delegated authority.

### 8.5 Priority and conflicts

When demands exceed available capacity, prioritisation follows the relevant command/incident policy (BP-05/BP-12) and dispatch/operations workflow (BP-10/BP-11). BP-08 supplies truthful capacity and constraints; it does not fabricate resources or silently cancel lower-priority assignments. Conflict resolution records decision-maker, reason, affected tasks, risks, time and notifications.

## 9. Geographic responsibility and coverage

All unit geography is contained within Saltwater. A unit may have citywide remit, district/sector/beat responsibility, facility responsibility, specialist functional remit or task-specific location. Geographic objects are referenced from BP-02 and may not be duplicated as free-text geography.

Coverage records define area, effective interval, responsible unit, backup/support unit, boundary reference and service scope. Adjacent coverage areas may share boundary support but must have one clearly identified primary responsibility for each governed function/time interval, unless a documented joint arrangement applies.

Temporary boundary changes for an event, incident or emergency require authority, duration, map/spatial version, affected coverage, communications and restoration trigger. No unit may be assumed responsible for a location outside the city-state. If a task refers to an external place, it is recorded as external context/liaison only and does not create Saltwater police jurisdiction there.

## 10. Unit capability and readiness

Capability profiles define functions the unit is configured to perform and the minimum prerequisites: personnel roles/qualifications, command coverage, equipment/facility/vehicle references, communications, specialist support and authorisation. BP-08 computes readiness from current authoritative inputs and displays:
- authorised capability;
- staffed capability;
- currently available capability;
- degraded/limited capability;
- unavailable capability;
- reason category and data freshness.

Readiness is time-sensitive and must identify the calculation timestamp and source versions. A unit can be authorised for a function but not currently able to perform it. Missing data must be labelled unknown, not treated as ready. A readiness percentage, if later configured, must disclose denominator and weighting; no arbitrary percentage is introduced here.

## 11. Inputs, outputs and system contracts

### Inputs
- BP-05: unit hierarchy policy, command posts, authority, rank/position, establishment rules.
- BP-06: personnel identity and service state.
- BP-07: career rank, appointment and eligibility outcomes.
- BP-09: resource, equipment, vehicle, facility and communications availability.
- BP-10: patrol and field deployment execution/availability.
- BP-11: dispatch resource status and communications events.
- BP-12: incident command, objectives, priority and stand-down.
- BP-15/BP-16: authorised case/task support requests and assignment outcomes.
- BP-31: authorised restrictions that affect duties, subject to confidentiality.
- BP-32: qualifications and capability credentials.
- BP-33: leave, HR and employment status.
- BP-37: canonical clock, calendar, recurrence, temporal queries and schedule execution; BP-08 owns police planned-roster content and duty assignment, while BP-33 owns actual attendance/leave.
- BP-42: access and information classification.

### Outputs
- authoritative unit and hierarchy catalogue;
- current/historical unit membership and command assignments;
- authorised establishment and vacancy/strength summaries;
- deployment orders and assignment status;
- person/team/unit availability and capability projections;
- coverage and responsibility projections;
- events to patrol, dispatch, incident, case, resource, HR and reporting systems;
- audit trail and operationally filtered unit views.

### Event contract
Every event has unique ID, source, schema version, effective simulation time, recorded time, actor/authority, subject, prior/resulting version, idempotency key and visibility. Consumers tolerate retries and out-of-order delivery. A projection is rebuildable from authoritative records/events. Cross-system updates must be transactional where within one database boundary or use an outbox/inbox/idempotent event pattern across boundaries.

## 12. Permissions and confidentiality

BP-42 governs all access. Commanders see their unit's authorised operational information; supervisors see assigned personnel and duty information; dispatch sees availability and deployment facts needed for dispatch; case teams see only approved support assignment details; HR sees membership and posting facts needed for administration. Sensitive specialist capability, protected assignments, undercover identities, confidential case associations and personnel restrictions are not exposed by default.

A user may not infer a protected assignment from a generic unit roster. Administrative read access does not grant deployment authority. Only authorised command roles may create, amend, approve or cancel the relevant orders. Every denied or exceptional access/action is auditable.

## 13. Exceptions and edge cases

1. Unit exists but has no staff: retain unit; readiness is unstaffed/unavailable.
2. Unit has staff but no commander: flag command vacancy and apply approved succession; do not infer authority from seniority.
3. Parent unit is closed: child units require explicit transfer, closure or new parent; no orphaned silent hierarchy.
4. Attempt to create a hierarchy cycle: reject.
5. Person assigned to two primary units concurrently: reject unless explicit shared-post policy exists.
6. Temporary attachment expires: return/extension must be authorised; do not silently continue.
7. Person becomes suspended while deployed: notify responsible command and operations; apply authorised stand-down/replacement.
8. Person goes on leave during deployment: reconcile through roster/operational workflow; no assignment silently remains executable.
9. Required qualification expires: capability and eligibility are recalculated; remove only the affected capability.
10. Equipment unavailable: unit readiness degrades; do not represent unavailable capability as ready.
11. Unit is over establishment: reject absent documented temporary exception.
12. Emergency surge staffing: record source, scope, authoriser, expiry and review; do not convert into permanent establishment.
13. Unit renamed: preserve unit ID and historical name intervals.
14. Unit split or merger: create successor relationships and transfer memberships/tasks with effective dates; retain predecessor history.
15. Unit disbanded with active deployments: explicitly reassign, complete or cancel every active deployment.
16. Acting commander departs unexpectedly: use authorised succession chain and record handover.
17. Commander is conflicted: route to authorised alternate; no self-approval.
18. Cross-unit tasking is disputed: escalate under command hierarchy; preserve both request and decision.
19. Dispatch requests unavailable unit: return actual status and constraints, not a false acceptance.
20. Incident commander changes: update operational command assignment without rewriting home-unit membership.
21. Case support request is withdrawn: close or reassign support task; preserve investigative case ownership.
22. Geography boundary changes: apply versioned boundary and effective interval; do not rewrite past coverage.
23. Two units claim same primary coverage: reject or require explicit joint responsibility with lead unit.
24. Location lies outside Saltwater: no local jurisdiction/deployment authority is created.
25. Player is assigned elsewhere by organisational need: apply valid order; preference is not guaranteed.
26. Player is unavailable/offline: no simulated time or automatic career/deployment progression occurs while paused.
27. Duplicate deployment order arrives: idempotency prevents duplicate assignment.
28. Out-of-order membership events arrive: reconcile source version; do not guess current unit.
29. Unit readiness inputs are stale/missing: show unknown/degraded with freshness; never assume ready.
30. Deployment order exceeds issuer's authority: reject and audit.
31. Deployment asks person to exercise unqualified function: block or require authorised support/supervision.
32. Temporary task group ends: close group and memberships; preserve individual primary postings.
33. Unit has no approved establishment: it cannot receive substantive staffing until authorised.
34. Employee separates or dies: close membership/deployment through authoritative personnel event; retain history.
35. A confidential specialist assignment is queried by unauthorised player: deny without revealing existence where policy requires.
36. Population cap reached: unit structure changes cannot create extra people; any recruitment remains subject to population controls.
37. Unit is temporarily suspended: block new tasking and resolve active tasks under command decision.
38. Emergency redeployment conflicts with existing critical task: require explicit priority decision and record displaced risk.
39. A post changes but unit membership does not: preserve separate post and membership histories.
40. A person holds an acting role in one unit and substantive role in another: validate compatibility and authority; do not merge the records.

## 14. Cross-system effects

- BP-05 defines institutional hierarchy, unit authority, command posts and establishment policy.
- BP-06 provides person and employment identity; BP-07 provides career/appointment eligibility.
- BP-09 supplies resources and equipment status used in readiness.
- BP-10 executes patrol and field tasking; BP-11 uses availability for dispatch.
- BP-12 supplies incident command and emergency priorities.
- BP-15/BP-16 request and receive case support without taking unit command.
- BP-31/BP-32 supply authorised restrictions and qualifications.
- BP-33 supplies leave and HR status.
- BP-37 supplies roster/time and enforces pause.
- BP-38/BP-39 persist unit/membership/deployment histories.
- BP-40/BP-41 display and notify through authorised interfaces.
- BP-42 enforces information/action permissions.
- BP-43 validates hierarchy, staffing, deployment and readiness.

## 15. Acceptance tests and evidence

Each test stores fixture IDs, policy version, source events, expected/actual result, timestamps and reproducible pass/fail evidence. Use fictional data only.

| ID | Scenario | Required result |
|---|---|---|
| UNIT-001 | Create valid unit with mandate and parent | Stable ID and valid hierarchy |
| UNIT-002 | Create unit without mandate/type | Reject or remain draft; not operational |
| UNIT-003 | Parent-child cycle | Reject |
| UNIT-004 | Unit has no staff | Retain unit; report unstaffed |
| UNIT-005 | Unit has no commander | Flag vacancy; use authorised succession only |
| UNIT-006 | Create approved establishment | Posts/capacity distinct from actual staff |
| UNIT-007 | Assign beyond establishment | Reject absent authorised temporary exception |
| UNIT-008 | Assign person without valid BP-06 identity | Reject |
| UNIT-009 | Assign suspended employee | Reject operational membership/deployment as policy requires |
| UNIT-010 | Assign person to two primary units | Reject absent explicit shared-post rule |
| UNIT-011 | Add temporary attachment | Preserve home primary membership and record host/scope |
| UNIT-012 | Attachment expires | Close/return or require authorised extension |
| UNIT-013 | Transfer primary unit | Close prior interval and create new interval correctly |
| UNIT-014 | Unit rename | Same unit ID; historical names preserved |
| UNIT-015 | Unit merger/split | Successor links and prior history retained |
| UNIT-016 | Acting commander appointed | Authority and interval explicitly recorded |
| UNIT-017 | Commander absent with no approved successor | Do not infer command |
| UNIT-018 | Conflicted approval authority | Route to authorised alternate |
| UNIT-019 | Deployment order lacks issuer authority | Reject and audit |
| UNIT-020 | Deploy person without required qualification | Block or require authorised supervision |
| UNIT-021 | Deploy unavailable person | Reject; availability remains truthful |
| UNIT-022 | Duplicate deployment order | Apply once |
| UNIT-023 | Out-of-order deployment events | Reconcile without corrupting state |
| UNIT-024 | Deployment is stood down | Close assignment and release only on confirmed workflow |
| UNIT-025 | Incident commander changes | Update incident command; retain home unit |
| UNIT-026 | Case support is requested | Record support task without transferring case ownership |
| UNIT-027 | Two units claim exclusive coverage | Reject or require explicit joint lead |
| UNIT-028 | Coverage boundary changes | Versioned effective interval; history unchanged |
| UNIT-029 | External location task | No Saltwater jurisdiction created |
| UNIT-030 | Unit resource becomes unavailable | Readiness degrades; no false capability |
| UNIT-031 | Readiness data missing/stale | Mark unknown/stale, not ready |
| UNIT-032 | Emergency surge deployment | Authority, duration, review and displaced risk recorded |
| UNIT-033 | Unit suspended | Block new tasking and resolve active work |
| UNIT-034 | Employee separates | Close membership/deployment; retain history |
| UNIT-035 | Population cap reached | No additional living personnel admitted |
| UNIT-036 | Player preference conflicts with organisational order | Apply valid authorised order and record it |
| UNIT-037 | Simulation paused | No time-based deployment/membership transition |
| UNIT-038 | Unauthorised roster query | Deny protected information and audit |
| UNIT-039 | Unit dissolved with active deployments | Every deployment explicitly resolved |
| UNIT-040 | Rebuild membership/readiness projections | Deterministic result from canonical records/events |

Proposal `db/proposals/0048_bp08_effective_unit_membership.sql` aligns unit membership with effective-dated BP07 career post appointments. Memberships carry the post appointment's planned end tick, and overlap guards replace timeless partial-unique occupancy indexes. A successor may join the same unit post only after the prior membership interval ends; current readiness counts only memberships active at the current simulation tick. This preserves unit staffing continuity when career post occupants change.

## 16. Non-functional and operational requirements

- **Integrity:** enforce unique IDs, valid references, acyclic hierarchy, effective intervals and compatible membership.
- **Temporal correctness:** all durations use BP-37 simulation time; paused simulation has no elapsed deployment time.
- **Auditability:** all creation, approval, reassignment, exception, cancellation and closure actions are attributable.
- **Idempotency:** duplicate commands/events cannot create duplicate memberships or deployments.
- **Availability truthfulness:** unknown/stale inputs never imply available or ready.
- **Privacy:** protected units, rosters, restrictions and assignments are access-filtered.
- **Resilience:** rebuild projections from canonical unit, membership, command and deployment history.
- **Efficiency:** avoid duplicating personnel, rank, qualification, resource and geographic data; use references and compact event records without loss of meaning.
- **NPC consistency:** NPC assignment and deployment follow the same authority, capacity and eligibility rules as player personnel.
- **Operational clarity:** distinguish home unit, tasking unit, incident command, supervisor and dispatch status in every relevant view.

## 17. Source traceability

Primary sources: S23 police service governance and structure; S24 police personnel/career (membership interface); S25 police duty rosters, staffing and deployment; S26 police command, policy and internal governance; S16 utilities/communications (resource interface); S17 roads/transport and S18 facilities (geographic/resource interfaces); S22 emergency services/civil protection (coordination interface); S27 call-taking/CAD/dispatch; S28 patrol/response/field operations; S30 case management/investigative command; S35 intelligence and information handling (restricted support interface); S41 time/scheduling; S42 simulation causality; S43 AI/player agency; S45 maps/diagrams; S46 persistence; S48 permissions; S49 recovery; S50 testing; S51 operations/observability; S52 canon/change control. Requirement/test IDs and exact source pointers remain in SALTWATER-52-TO-44-CROSSWALK.md and must be semantically reconciled before approval.

## 18. Open decisions

1. Exact police unit hierarchy, names, codes and functional catalogue (BP-05/user canon).
2. Authorised establishment and staffing allocation by unit and shift.
3. Which units have geographic beats versus citywide or functional remit.
4. Command post titles, deputy structure, acting succession and span-of-control limits.
5. Rules for primary/secondary membership and matrix reporting.
6. Which rank, qualifications, clearance and experience prerequisites apply to each unit/function.
7. Temporary attachment and surge maximum durations and renewal controls.
8. Deployment priority hierarchy and conflict arbitration policy (BP-05/BP-12).
9. Unit readiness formula, data freshness thresholds and any display score.
10. Whether any specialist or confidential units require hidden existence as well as hidden membership.
11. Cross-unit joint responsibility and lead-unit rules.
12. External liaison/secondment boundaries; no external policing jurisdiction is implied.
13. Which establishment changes require budget approval and which are command-authorised (BP-34).
14. Final status vocabularies and event schema shared with BP-10/BP-11/BP-12/BP-37.

These are explicit policy decisions, not permission to invent permanent organisational canon. The architecture, boundaries and invariants above remain binding in the draft.

## 19. Completion criteria

BP-08 may move to DESIGNED only after every mapped source requirement and test is semantically reconciled; open canonical decisions are resolved or explicitly accepted as configurable policy; interfaces with BP-05/BP-06/BP-07/BP-09/BP-10/BP-11/BP-12/BP-15/BP-16/BP-31/BP-32/BP-33/BP-37/BP-38/BP-39/BP-42 are reconciled; and the user reviews and approves the full specification.

Implementation, testing and verification remain separate states. This document authorises no Neon schema change, migration, seed, import or database write.


## BP-05 effective-dated ownership integration

BP08's current implementation consumes BP05's authorised-post ownership history. Unit establishment counts each post against `authorised_post_component_owner_at(post_id, committed_tick)`, not the immutable opening `authorised_post.component_id`. Staffing readiness resolves a membership's owning unit through the same function at the current BP37 tick; the membership identity and appointment interval remain unchanged when a post transfers between units. Career-post membership creation also resolves the owner at the appointment's effective tick and creates a unit membership only when that owner is a registered unit. The PostgreSQL NPC dispatch workforce reader resolves the active primary membership's current unit from its post at the committed tick and applies membership/appointment effective intervals; the stored membership unit_id is not treated as current ownership after a reorganisation.

Source: proposal/migration 0070. Acceptance: the BP05 coordinated-reorganisation test verifies that a post transfer moves unit establishment counts at the effective tick; the BP08 temporal-reader acceptance reconciles all 31 unit rows and 480 unit-authorised posts against the resolved ownership ledger. BP06 and BP42 access-filtered reader integration remains outstanding.


## 20. Implementation and acceptance reconciliation (2026-11-30)

**Current state: PARTIAL.** The existing implementation is a structural and temporal foundation, not a complete operational unit/deployment system.

### Verified implementation

- The BP08 unit catalogue and profiles are provisioned for 31 organisational units.
- Unit establishment is reconciled against BP05's effective-dated post-owner ledger. The disposable BP05 architecture acceptance passed in workflow [46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407).
- The BP08 temporal ownership acceptance verifies all 31 unit rows and all 480 unit-authorised posts against `authorised_post_component_owner_at(post_id, committed_tick)`.
- BP07 career post appointments can create BP08 memberships through the BP08 appointment trigger; migration 0070 replaces the opening component lookup with effective-tick BP05 ownership resolution.
- Proposal 0048 adds effective-tick membership intervals, post/person overlap guards, planned-end propagation, and current-tick membership counting for readiness.
- Unit readiness consumes BP09 resource readiness and distinguishes staffing eligibility from dispatch eligibility.

### Command-role reconciliation added (2026-12-05; acceptance pending)

- Proposal 0123 and migration 0076 add `unit_command_roles_at_tick(p_tick)`, a read-only BP08 projection of the existing Branch Head and Unit Supervisor authorised posts.
- It resolves post ownership at the requested simulation tick and keeps substantive NPC post incumbency, post-level direct-line supervisor occupancy and separately authorised BP05 acting-command appointments distinct.
- The projection excludes player-bound career episodes and does not create appointments, infer command from seniority, or fill vacant posts.
- Substantive and direct-line supervisor holders are resolved against BP06 primary service-engagement intervals at the requested tick, not the current-service view; the acceptance test checks this historical-time contract.
- The disposable acceptance checks the existing 20 Branch Head and 45 Unit Supervisor posts and verifies that an empty opening fixture remains unfilled. This check is wired into the disposable PostgreSQL workflow; it has not yet been executed.

### Not yet accepted / intentionally unpopulated

- The opening 500 BP06 personnel records and 500 BP07 NPC career episodes exist in disposable acceptance, but no substantive rank or individual authorised-post allocation was invented. Consequently, there are no opening-cohort BP08 unit memberships to claim as populated.
- The new command-role reconciliation is a read model only; operational command appointments, deputies, substantive command occupancy and complete person-to-person supervisory assignments still require authoritative NPC appointments and verified source records.
- Duty roster content, shift allocation, geographic coverage, temporary attachments, full deployment lifecycle, and operational interfaces to BP10/BP11/BP12 remain incomplete or require their owning blueprint decisions.
- BP42 protected unit-roster reader exists in proposal 0122 and has a dedicated security acceptance test wired into disposable PostgreSQL CI. Its current execution result is pending the repaired workflow run. The separate BP06 personnel reader remains outstanding.
- The BP08 temporal test is a post-ownership reconciliation test; it is not evidence that the full UNIT-001–UNIT-040 acceptance suite has passed.
- The open decisions in section 18 remain unresolved. This status update does not approve or invent unit staffing allocations, command assignments, shift patterns, deployment priorities, or readiness thresholds.

### Completion boundary

Do not mark BP08 complete until the remaining unit/membership/deployment workflows and owner interfaces are implemented and tested. Personnel-to-post/rank assignment must use an explicit, auditable allocation decision; category totals alone do not authorise individual assignments. No production Neon changes were made for this reconciliation.



## 21. NPC unit governance, command continuity and player boundary

BP08 operates as a living NPC police organisation. The user is the sole player; every officer, commander, supervisor, dispatcher, administrator, Board member and other institutional actor is an NPC. The simulation must not create additional human players, assume that the user personally occupies an NPC post, or convert routine NPC decisions into out-of-world approval prompts. The player's available actions and visibility derive only from the player's explicitly assigned in-game role and permissions.

### 21.1 NPC organisational agency

- Each active unit has an authorised mandate, reporting route, accountable command role and effective organisational state. A unit is not treated as an autonomous legal authority beyond its approved mandate.
- NPC commanders and supervisors make routine decisions within their BP05 authority, unit mandate, current policy and available resources. They may delegate only where delegation is permitted, scoped, time-bounded and recorded.
- NPC personnel may raise operational concerns, request support, submit availability changes through the owning BP33 process, report hazards, request transfer or attachment, and acknowledge or challenge an order through the defined in-world process. These are simulated NPC actions, not additional player accounts or human-facing forms.
- NPC decisions must be causally grounded in known records, role authority, information available at the time, simulation state and policy. Do not invent retrospective knowledge or use hidden case facts to justify a unit action.
- NPC agency does not override lawful orders, formal restrictions, qualification gates, establishment limits, command authority or the simulation's safety and canon rules.

### 21.2 Command accountability and succession

- The command chain is derived from BP05-authorised posts and effective-dated command assignments. Seniority, presence, rank label or unit membership alone does not create command authority.
- Each unit must resolve its current commander, any formally appointed deputy/acting commander, and its next authorised escalation route at the relevant simulation tick. If no valid incumbent exists, command status is vacant/unresolved; the system must not fabricate a successor.
- An acting commander requires a separate attributable appointment with scope, effective interval, appointing authority, limitations, handover and expiry. Acting rank, acting post, unit membership and incident command remain distinct.
- Conflicts, recusals, absence, suspension, separation and appointment expiry trigger the approved BP05 succession/delegation process. A conflicted or ineligible NPC cannot approve their own appointment or bypass an independent authority.
- Command handover records the outgoing and incoming accountable NPCs, effective tick, open operational responsibilities, outstanding deployments, resource constraints, unresolved risks and acknowledgement. If acknowledgement is unavailable, record the controlled exception and escalation; do not imply a completed handover.

### 21.3 Unit lifecycle and readiness decisions

- Unit establishment, activation, suspension, reorganisation, merger, split and disbandment require the competent BP05/BP44 authority and an effective tick. BP08 records the unit-side transition and preserves predecessor/successor history.
- A unit may remain established while inactive, unstaffed, under-strength, unequipped or suspended. Those states must not be collapsed into one generic status.
- NPC command may recommend a change or report a capability gap, but a recommendation does not itself alter establishment, unit mandate, authorised posts or budget.
- Readiness is derived from current, verified staffing, duty availability, required qualifications, command coverage and BP09 resources. Missing or stale inputs produce unknown/stale status; no NPC may manually declare the unit ready to bypass a failed dependency.
- A unit's readiness statement must identify its effective tick and the material input categories used. It is not a guarantee that a specific task can be safely undertaken; task-specific validation remains mandatory.

### 21.4 Deployment decisions and operational discretion

- Deployment requests, approvals, issue, acknowledgement, execution status, relief and stand-down are distinct stages with attributable NPC actors and authority.
- An NPC may decline or escalate an order only through a recognised lawful, safety, conflict, competence or availability route. The simulation records the reason and routes it to the proper command authority; it does not silently erase the order or presume misconduct.
- An NPC commander must consider current task priority, unit capability, staffing, workload, geographic remit, resource availability and conflicts with existing commitments. Any exception or displaced task records the approving authority, reason, risk and affected assignment.
- BP08 allocates and records personnel/unit deployment. BP10 owns patrol and field-task execution, BP11 owns dispatch workflow, BP12 owns incident command, and BP15/BP16 own case/investigative task direction. A request from one of those systems does not transfer the other's authority.
- NPC acknowledgement is evidence of receipt, not proof that the task was completed. Completion and resource release require the owning operational workflow's confirmation.

### 21.5 Player command boundary

- The user acts only through the current in-game role, its active appointment and BP42 permissions. The system must validate that authority at the action's effective tick.
- If the player is not appointed to a relevant command role, the player may observe only permitted information and cannot issue, approve, alter or override unit orders merely because they are the player.
- If the player holds an authorised command role, the player may exercise only the powers attached to that role, unit scope and active delegation. The simulation must continue to distinguish player orders from NPC recommendations and NPC execution.
- The simulation must not force the player to personally staff, supervise or acknowledge every unit. NPCs perform routine organisational work within their roles; unresolved decisions are surfaced only when they materially require the player's in-game authority or choice.
- Player instructions cannot bypass BP05 establishment, BP06 service status, BP07 career/rank, BP09 resources, BP32 qualification, BP37 time, BP42 permissions or BP44 change control.

### 21.6 Audit and simulation-time controls

All appointments, delegations, unit-state changes, readiness determinations, deployment decisions, exceptions, handovers and player-authorised actions record actor identity, role, authority, source, reason, effective tick, recorded tick, policy/configuration version and idempotency reference where applicable. NPC decisions and deadlines advance only while BP37 simulation time advances. Pausing the simulation freezes time-dependent membership, acting appointments, deployments, review windows and expiry; it does not erase an order or retroactively alter an NPC decision.

This section defines NPC organisational behaviour and authority boundaries; it does not invent the final unit hierarchy, unit names, individual staffing allocation, shift pattern, command-post titles, readiness formula, deployment priority values or external jurisdiction. Those remain subject to the open decisions in section 18 and the authoritative BP05/BP44 processes. No unit roster is populated and no production Neon write is authorised by this section.



## 22. Establishment governance, workforce allocation and capacity planning

This section defines how BP08 consumes and administers an approved police establishment and plans NPC workforce allocation without inventing permanent unit structure, staffing numbers or individual assignments. BP05 remains authoritative for posts, rank requirements and establishment approval; BP06 for personnel/service status; BP07 for substantive rank and career history; BP32 for verified qualifications; BP33 for HR matters; BP34 for budget authority; BP37 for simulation time; BP42 for permissions; and BP44 for controlled changes.

### 22.1 Establishment as the controlling capacity

- An establishment is a versioned, authorised set of posts and capacity limits with a competent approving authority, scope, effective interval and source decision.
- BP08 may read and operationalise the approved establishment but cannot create, abolish, re-grade, re-rank, fund or transfer an authorised post by changing a unit roster.
- Each post has one authoritative identity and effective owner at a given tick. Where BP05 supports effective-dated ownership transfers, unit establishment counts and workforce planning resolve the owner at the relevant effective tick rather than relying on a stale copied unit field.
- Distinguish authorised, funded, active, temporarily augmented, vacant, occupied, frozen and suspended capacity where the owning policy/data model supports those states. Do not collapse them into a single headcount.
- An establishment change is prospective and effective-dated. Existing occupants and historic ownership remain auditable; a reorganisation must not silently rewrite prior unit membership or command history.
- An unapproved proposed post or staffing figure is a planning scenario only and cannot be used to validate an appointment or deployment.

### 22.2 Workforce planning inputs

BP08 workforce planning consumes, by reference and effective tick:
- approved unit mandates and establishment/post ownership from BP05;
- active personnel identity, service, availability and restrictions from BP06 and its source authorities;
- substantive rank and career/post appointment state from BP07/BP05;
- verified mandatory qualification and currency outcomes from BP32;
- relevant HR constraints and approved workforce actions from BP33;
- resource/facility constraints from BP09;
- budget or funded-capacity decisions from BP34;
- geographic remit and operational demand context from the approved geography and operational owners; and
- current simulation time and pause state from BP37.

A missing, stale, contradictory or inaccessible input is marked unknown and escalated to its owner. It is not replaced with a guessed value, copied shadow record or favourable default.

### 22.3 NPC workforce allocation workflow

1. **Plan:** an authorised NPC workforce planner or command authority prepares a proposed allocation against the current approved establishment, unit mandate and forecast demand.
2. **Validate:** the proposal checks post identity/ownership, available capacity, personnel service status, substantive rank, required qualification, restrictions, availability, conflicts and any budget/HR conditions.
3. **Resolve:** the competent NPC authority resolves competing unit needs, fairness and continuity constraints under the approved policy. BP08 does not invent a universal priority score or permit a unit commander to bypass another unit's lawful establishment.
4. **Approve:** the correct BP05/BP06/BP33/BP34 authority approves each action within its delegation. A planning recommendation is not an appointment, transfer or deployment order.
5. **Execute:** the owning controlled interface records the effective-dated appointment/membership or HR action. BP08 consumes the confirmed result and updates derived staffing/readiness projections.
6. **Reconcile:** failed, delayed, duplicate or out-of-order dependent actions remain visible as pending/failed reconciliation. A partial workflow is not reported as a completed allocation.
7. **Review:** NPC command reviews under-strength, over-strength exceptions, vacancies and unmet capability requirements at the policy-defined cadence. No cadence is invented here.

### 22.4 Person-to-post and unit membership safeguards

- A person is not assigned to a post solely because the unit has a vacancy or a category-level headcount target.
- The assignment must reference a real NPC personnel identity, active service/career episode, approved post, valid authority and effective interval.
- Substantive rank, acting rank, substantive post, acting post, home/primary unit, temporary attachment, incident command and tasking unit remain distinct dimensions.
- A single primary membership is enforced unless an explicitly approved shared/rotational arrangement permits otherwise. Temporary attachment does not silently replace the home membership.
- Successive incumbents may occupy a post at non-overlapping effective intervals. Overlap is rejected unless the post's approved model expressly permits shared/rotational occupancy.
- A transfer closes the prior interval and opens the successor interval through the owner-controlled workflow. It must not erase the prior membership or change the NPC's substantive rank.
- A vacant post remains vacant until the authorised appointment is effective. A pending selection, offer, recommendation or NPC acknowledgement does not count as occupied.
- Service separation, suspension, leave, return, retirement or death is consumed from the source owner and reconciled to membership/deployment state through the approved interface; BP08 does not independently determine personnel status.

### 22.5 Capacity exceptions and temporary surge

- Any over-strength, temporary surge, shared post or exceptional staffing arrangement requires an explicit competent authority, reason, scope, affected posts/personnel, start/end ticks, review/expiry rule and any budget/HR conditions.
- A temporary exception does not amend the permanent establishment. Repeated extensions require fresh review and approval; expiry cannot be bypassed by leaving a stale membership open.
- A surge allocation must identify its source capacity and any unit whose staffing or capability is displaced. The risk and approval must be recorded.
- If the exception expires while the simulation is paused, it remains in force only according to its effective-tick rule; no time-based expiry occurs until BP37 advances.
- An emergency does not confer authority to create permanent posts, ignore eligibility or conceal a capacity breach.

### 22.6 Planning outputs and decision records

Planning outputs may include authorised-versus-occupied post counts, vacancies, under-strength indicators, verified capability gaps, proposed allocations, pending approvals, expiring exceptions and forecast scenarios. Every output must identify its as-of tick, source versions and whether it is authoritative, derived, proposed or unknown.

The allocation decision record references the approved establishment version, affected post and unit IDs, NPC personnel IDs, owning decisions, effective interval, validating criteria, exceptions, source evidence, actor/authority, reason, idempotency reference and resulting membership/deployment events. BP08 stores only its own membership/deployment facts and references; it does not duplicate personnel, rank, qualification, HR, budget or post ledgers.

### 22.7 NPC and player authority boundary

All planners, workforce officers, commanders, HR staff, assessors and personnel are NPCs. NPCs may propose, review and approve actions only within their formally delegated authority. The user is the sole player and may intervene only through the active in-game role and BP42 permissions. No human roster-management account, multiplayer approval route or automatic player appointment is created. Routine planning and staffing administration are performed by NPCs; the player is prompted only when a material decision is reserved to the player's in-game authority.

### 22.8 Acceptance and release boundary

Acceptance must prove, in disposable environments and against exact source versions, that:
- unit capacity is derived from approved BP05 establishment at the correct effective tick;
- proposed/unapproved posts cannot be occupied;
- no person can be assigned without valid service, career, rank/post and qualification conditions;
- overlapping primary memberships and post incumbencies are rejected unless expressly permitted;
- transfers, attachments, expiry and personnel lifecycle changes preserve interval history;
- capacity exceptions are authorised, bounded, reviewed and auditable;
- duplicate/replayed commands are idempotent and conflicting replays are rejected;
- stale/missing source data cannot produce false staffing or readiness claims; and
- cross-blueprint partial failures are visible and reconciled by the owning authority.

Existing temporal ownership reconciliation of 31 units and 480 authorised posts remains evidence only for that tested ownership/counting scope. It does not prove individual NPC allocation, a populated opening roster, full UNIT-001–UNIT-040 acceptance or operational workforce planning. No existing passing evidence is invalidated, no acceptance status is upgraded by this specification, and no tests are rerun merely because this section was added.

No final unit-by-unit headcount, individual NPC posting, shift allocation, establishment expansion, readiness threshold or permanent organisational hierarchy is created here. Those require the relevant approved canon and source-owner decisions. This section authorises no production Neon write, migration, seed or import.



## 23. Command structure, supervisory responsibilities and span of control

This section operationalises the command and supervisory framework in sections 6 and 21. It defines how BP08 resolves and validates accountable command and supervision at a simulation tick. It does not create new command posts, rank authority or numerical span limits. BP05 remains authoritative for command-post establishment, appointment authority, delegation, succession and rank; BP06/BP07 own personnel and career status; BP32 owns qualifications; BP37 owns simulation time; BP42 owns permissions; BP44 governs controlled changes.

### 23.1 Command structure as an effective-dated relationship

- The command structure is a time-specific view of approved BP05 command posts and valid appointments, not a free-standing hierarchy editable by BP08.
- Each command relationship resolves to an established post or expressly authorised acting/delegated role, its incumbent NPC, unit scope, authority source, effective interval and any limitations.
- A command post may be vacant. A vacant post remains visible as a governance gap; the system must not promote the most senior available NPC, infer authority from presence, or assign command to a unit member by default.
- A person may hold substantive rank without holding a command post. Holding a command post does not itself change substantive rank, career history or qualification record.
- Where the approved model supports deputy, alternate or cross-unit command, each relationship must state its type, scope, precedence and effective interval. BP08 must not infer a universal deputy structure or matrix hierarchy.

### 23.2 Command resolution and validation

At any requested simulation tick, BP08 resolves command through the following controlled sequence:

1. Identify the unit's approved command post(s) and the BP05 establishment version effective at that tick.
2. Resolve the effective appointment and confirm the incumbent's BP06 service status and BP07 career/rank state.
3. Confirm that the appointment, acting authority or delegation was made by the competent authority and remains within its scope and interval.
4. Apply any BP05 succession, absence, conflict, suspension, separation or restriction rules.
5. Resolve the accountable commander and any valid alternate route without silently skipping a vacant or conflicted level.
6. Return the result with source references, effective tick, authority type and any unresolved condition.

The result is one of: valid accountable command, valid limited acting/delegated command, vacant, unresolved, conflicted, expired or invalid. These are semantic outcomes for this resolution process, not a mandate to impose new global status codes on BP10/BP11/BP12/BP37. Shared event/status vocabularies remain an open cross-blueprint decision.

### 23.3 Supervisory responsibility model

- A supervisory relationship is typed and scoped. Its type must distinguish at minimum line/career supervision, operational supervision, specialist/technical supervision and temporary task supervision where those relationships are authorised by the owning policy.
- Every relationship identifies supervisor NPC, supervised person or group, scope, source authority, effective interval, limitations and escalation route.
- Supervisory responsibility does not automatically confer appointment authority, disciplinary authority, promotion authority, command of the unit, incident command or access to confidential records.
- A person may have more than one supervisor only where the relationship types and scopes are non-conflicting and the approved policy permits the arrangement.
- Where two supervisors issue incompatible directions, the system applies the approved precedence and escalation policy. If no applicable rule exists, the conflict is surfaced as unresolved; BP08 does not invent a hierarchy to settle it.
- Supervisors may recommend staffing, training, welfare or performance action. The owning BP06/BP07/BP32/BP33 process retains decision and record ownership.

### 23.4 Span-of-control validation

- BP08 evaluates span only against an approved, versioned BP05 policy applicable to the unit, role and effective interval.
- The calculation uses the policy's defined population and relationship types. It must not count temporary task supervision as line management, or count inactive, ended or future relationships as current.
- Any limit, exception, risk band or review cadence must come from the approved source policy. No default numerical threshold, universal ratio or automatic staffing recommendation is created by this section.
- A result records the policy version, effective tick, included relationship set, excluded relationship set, computed value where defined, threshold where defined and exception/approval reference.
- Missing policy, ambiguous relationship types, stale assignments or incomplete source data produce an unknown/unvalidated result, not an assumed pass.
- An exception is attributable, scoped, time-bounded and reviewable. It does not amend the permanent command structure or establish precedent for other units.

### 23.5 Absence, vacancy, conflict and continuity

- A commander or supervisor becoming unavailable does not automatically transfer their authority. BP05's approved succession or delegation route must produce the replacement relationship.
- An absence event is consumed from its owning personnel/HR source. BP08 identifies affected command/supervisory relationships and opens the required coverage or escalation workflow without changing the underlying HR fact.
- If the appointed incumbent becomes ineligible, separated, suspended, conflicted or reaches appointment expiry, the relationship is no longer treated as valid beyond the source-defined effective tick.
- An acting appointment must have an appointing authority, reason, scope, start/end tick, limitations, handover requirements and expiry/reversion route. It is not inferred from seniority or temporary tasking.
- Handover records outgoing and incoming accountable NPCs, effective tick, delegated matters, active deployments, unresolved decisions, resource constraints, material risks and acknowledgement or controlled non-acknowledgement.
- If no eligible successor exists, command is recorded as vacant/unresolved and routed to the authorised higher-level escalation. The unit may remain established while command coverage is deficient; readiness and deployment eligibility must consume that deficiency through their owning rules.

### 23.6 NPC decisions and player intervention

All command incumbents, deputies, supervisors, appointing authorities and escalation recipients are NPCs unless the user is explicitly appointed to an in-game role with the relevant BP42 permission. NPCs resolve routine supervisory and command matters within their delegated authority. The player is not made the default unit commander, supervisor, HR approver or handover recipient. A player intervention is available only where the player's active role and scope authorise it; it must be recorded distinctly from NPC decisions. No additional human players or out-of-game approval actors are introduced.

### 23.7 Evidence, audit and reconciliation

Each command/supervisory change and each resolution result records the source post/relationship, incumbent and scope, appointing or delegating authority, effective and recorded ticks, source policy version, validation outcome, reason, handover/acknowledgement state and idempotency reference. Derived command views are reproducible from authoritative source records. Rebuilds must not rewrite historical assignments or produce duplicate active relationships.

Acceptance evidence must cover valid and invalid appointment resolution, vacant posts, expired acting appointments, succession, conflicts/recusals, multiple typed supervisors, incompatible directions, span-policy boundaries, stale/missing inputs, paused simulation time, handover and access filtering. Existing evidence is reused where its exact assertions apply; the full BP08 acceptance catalogue is not inferred from a narrow cross-domain test.

### 23.8 Explicit exclusions and completion boundary

This section does not decide the final unit hierarchy, command-post titles, deputy structure, succession order, individual supervisors, rank/qualification prerequisites, numerical span limits, exception thresholds or shared status/event vocabulary. These remain open under section 18 until approved by the relevant source owner. No command appointments or supervisory relationships are populated by this specification. No acceptance status changes, tests are not rerun solely for this specification, and no production Neon write, migration, seed or import is authorised.



## 24. Unit membership, transfers, attachments and posting lifecycle

This section operationalises section 7's membership and posting model. It defines lifecycle controls and source-owner hand-offs; it does not create personnel, career, post, HR, qualification or deployment records outside BP08's ownership. BP05 owns authorised posts and post ownership; BP06 owns personnel identity/service status; BP07 owns career and rank history; BP32 owns qualification outcomes; BP33 owns HR absence and employment actions; BP37 owns simulation time; BP42 owns permissions; BP44 governs controlled change.

### 24.1 Membership is a time-bounded relationship

- A membership links an existing NPC personnel identity to an existing unit for a defined purpose, type, scope and effective interval. It is not a personnel record, career appointment, rank, authorised post or deployment order.
- Every membership references its source authority/transaction, membership type, unit and personnel IDs, effective start, planned end where applicable, actual end when closed, validation evidence, approving authority and audit metadata.
- Membership status is derived from its effective interval and source lifecycle events. Future-dated, active, ended, cancelled, suspended and disputed records must not be collapsed into one current-membership count.
- The system distinguishes primary posting, secondary membership, temporary attachment, task-group assignment and liaison membership. Only an approved policy may permit a person to hold multiple concurrent memberships or more than one primary posting.
- A membership may reference an authorised post where the assignment occupies one. A task-group or attachment record must not manufacture a permanent post or change the person's substantive career record.
- Membership history is append-only in effect: corrections use attributable superseding/correction events and preserve the original decision and recorded/effective times.

### 24.2 Preconditions for creating or changing membership

Before an NPC membership is created, transferred, extended or materially changed, the owning workflow validates at the proposed effective tick:

1. The personnel identity exists and BP06 confirms eligible service status.
2. The target unit exists, is in a state that can accept the membership, and its mandate permits the proposed function.
3. Any referenced post exists, is authorised and is owned by the target unit under BP05 at that tick.
4. BP07 confirms the relevant career/rank and appointment state; BP32 confirms required qualification outcomes and currency.
5. BP33 status, availability, restrictions and any employment conditions are current and may be disclosed to the validating authority.
6. Required clearance/access and function-specific eligibility are satisfied by their authoritative source.
7. Existing memberships, post incumbency, workload and any policy-defined concurrency restrictions do not conflict.
8. The competent approval exists and the proposed effective interval does not exceed its authority.
9. Any required resource, funding or establishment condition has been confirmed by BP09/BP34.

A missing, stale, contradictory or inaccessible source is not treated as a pass. Validation records the failed or unknown condition and routes it to its owner. A failed proposal leaves the current effective membership unchanged.

### 24.3 Primary posting and permanent transfer

- A permanent transfer is a controlled transition between primary postings, not a direct edit of unit_id.
- The workflow validates the destination and obtains approval before committing the transition. It records the outgoing and incoming units, reason, authority, effective tick, referenced post where applicable, and handover obligations.
- The outgoing primary membership is closed and the new primary membership opened at the approved effective tick within one atomic business transaction or a recoverable orchestration with explicit pending state. The system must never expose an unintended gap or overlap as a successful completed transfer.
- If the approved transition cannot complete, the source membership remains authoritative until the owning transaction confirms the effective change. Partial downstream failures are visible and reconciled; they do not silently roll back an already effective source-owner decision.
- Transfer does not itself change substantive rank, career seniority, service credit, qualification outcomes or employment status. Those remain with BP06/BP07/BP32/BP33.
- Open deployments, cases, equipment, confidential access and supervisory responsibilities are handed over or reassigned through their owning systems. BP08 records references and completion state, not copied case or asset ledgers.
- A transfer may be scheduled for a future simulation tick. It must not affect current membership before that tick; paused BP37 time does not advance the effective date.

### 24.4 Temporary attachment and task-group membership

- An attachment records a home unit and host unit, purpose, authorised scope, appointing authority, start tick, planned end/review tick, supervisor, workload/capacity impact, equipment/resource responsibility and return condition.
- The home primary membership remains in force unless an explicit approved transaction changes it. Host attachment must not be represented as a second primary posting.
- A task-group assignment is limited to its approved objective and duration. It does not confer general command, permanent unit membership, promotion eligibility or access beyond the task's authorised scope.
- The attachment host may exercise only the operational supervision expressly delegated for the attachment. Career reporting, discipline, employment and substantive command remain with their owning authorities.
- Extensions require a fresh review and competent approval before the existing authorised interval expires. Repeated extensions must not convert an attachment into a de facto permanent transfer.
- Early return, host-unit suspension, home-unit reorganisation, personnel unavailability or task completion triggers a controlled closure/reconciliation. The system records the actual end tick and return/next assignment outcome.
- External secondment remains an employment arrangement owned by BP07/BP33. BP08 may record only the authorised internal unit interface and cannot imply external police jurisdiction.

### 24.5 End, suspension, cancellation and correction

- A planned end date is not an actual end event. Membership remains effective until the authoritative closure or expiry rule takes effect at the relevant BP37 tick.
- A future-dated membership may be cancelled before commencement by its competent authority. Cancellation preserves the proposal and decision history and does not create a false historical active interval.
- Suspension of a membership is distinct from suspension of employment or professional status. BP08 may restrict a unit relationship only on an authorised source event and must preserve the reason's confidentiality.
- Personnel separation, retirement, death, leave, suspension or return is consumed from BP06/BP33 and reconciled to membership through an attributable event. BP08 must not independently declare a person's service status.
- Corrections to erroneous dates, unit references or source links require a correction/supersession event, reason, authority and audit trail. Historical rows are not silently overwritten.
- Duplicate commands with the same idempotency key and payload return the original outcome. Reuse of a key with a different payload is rejected and audited.

### 24.6 Handover, notification and continuity

A posting change identifies required handover items, responsible NPCs, deadlines measured in BP37 simulation time, acknowledgement state and escalation route. Handover may include open deployments, active operational responsibilities, equipment custody, access changes, confidential information, outstanding training/qualification actions and supervisory relationships. Each item is acknowledged or recorded as a controlled exception; a notification sent is not proof that the receiving NPC accepted responsibility.

Notifications are role- and confidentiality-filtered. The personnel member, home unit, host unit, command authority and relevant owning systems receive only the information needed for their role. A transfer does not grant the destination unit retrospective access to records created under a prior assignment.

### 24.7 Reconciliation and derived views

- Current membership, primary posting, attachments, vacancy and unit strength are derived from effective-dated membership and post ownership plus authoritative personnel/career/HR sources.
- Projections identify their as-of tick and source freshness. A stale or failed projection is labelled accordingly and cannot be used to claim current staffing or deployment eligibility.
- Reconciliation compares membership intervals with BP05 post ownership, BP06 service status, BP07 career appointments and BP33 employment events. It reports mismatches to the owning system without rewriting its authoritative data.
- Rebuilds are deterministic and idempotent. They preserve event provenance and historical intervals and cannot create duplicate current memberships.
- Access-filtered roster reads enforce BP42 and source confidentiality. A hidden or restricted record must not leak through counts, error details, exports or derived views to an unauthorised role.

### 24.8 Acceptance and evidence boundary

Acceptance must demonstrate primary-posting uniqueness, valid and invalid transfer, no-gap/no-overlap transition semantics, future-dated change, attachment with preserved home posting, extension approval, early return, expiry under paused simulation time, personnel lifecycle reconciliation, qualification/restriction failure, concurrent conflicting changes, idempotent replay, correction history, handover exceptions, projection rebuild and access filtering.

Existing evidence for effective-tick BP05 post ownership, membership intervals, overlap guards and planned-end propagation is reused only for the exact assertions it proves. The existing 31-unit/480-post reconciliation does not prove that individual NPC memberships are populated or that all transfer/attachment lifecycle cases pass. No acceptance status is upgraded by this specification.

### 24.9 Explicit exclusions and release boundary

This section does not invent individual NPC postings, unit staffing allocations, shift patterns, attachment duration limits, permanent unit hierarchy, qualification matrix, external secondment rules or shared event/status vocabulary. Those remain governed by the open decisions and source blueprints. No live roster is populated, no migration or seed is created, no tests are rerun solely for this specification, and no production Neon write/import is authorised.


## 25. Planned duty-roster and shift-allocation contract

This section defines the implementation boundary for the BP08 roster subsystem. It does not publish a live roster or allocate any of the 500 opening police personnel.

### 25.1 Separate roster plan, shift definition and person assignment

The implementation must keep these records distinct:

1. **Roster plan/version:** the approved planning window, owning unit or command scope, policy version, author, approval authority, publication state and effective BP37 tick interval.
2. **Shift definition:** a reusable, versioned shift pattern or one-off duty interval. It stores a stable identifier, local-calendar reference, start/end instants or BP37 tick boundaries, applicable unit/coverage scope, and required staffing/role slots. Recurrence is delegated to BP37; BP08 stores the police-specific pattern and resulting roster instances.
3. **Roster assignment:** one named BP06 personnel identity assigned to one roster slot for a bounded interval, with home membership, unit, duty function, supervisor, approval, source and audit references.
4. **Coverage requirement:** the approved minimum capability/role coverage for a unit and geographic/service period. It is a requirement, not evidence that a person or resource exists.
5. **Attendance/availability outcome:** actual attendance, absence, leave and employment availability remain BP33 facts. BP08 consumes them and records roster reconciliation, not a competing HR ledger.

A roster plan or shift definition cannot count as staffed coverage. Only valid, current, individually assigned and eligible NPC personnel can contribute to planned staffing.

### 25.2 Assignment validation and conflict controls

Before publication or amendment, validate at the proposed effective ticks:

- BP06 identity and active police service;
- effective BP07 career episode, substantive rank and authorised post;
- current BP08 primary membership or explicitly authorised attachment;
- BP05 authority for the post, approving officer and any acting command;
- BP32 required qualifications and currency for the duty function;
- BP33 availability, leave, restrictions and working-time constraints;
- BP42 access to the roster and protected personnel details;
- interval conflicts, minimum rest, maximum planned hours, concurrent duties and incompatible assignments under the approved employment policy;
- unit establishment, required supervisor coverage and applicable resource/geographic constraints.

A missing, stale, contradictory or inaccessible authoritative source is **unknown/fail-closed**, never an assumed pass. Concurrent publication attempts must be serialised or protected by database constraints so one person cannot be successfully assigned to overlapping incompatible duties. An authorised exception is explicit, scoped, time-limited and auditable; it does not erase the underlying conflict.

### 25.3 Publication lifecycle and change control

Use a controlled lifecycle: draft, validation_failed, awaiting_authorisation, authorised, published, superseded, withdrawn and archived. A published roster is immutable as a historical version. Changes create a successor version or attributable amendment with effective tick, reason, authority, affected assignments and notification/handover state. Replays are idempotent. A failed amendment leaves the previously published roster authoritative.

The system distinguishes planned duty from actual attendance, deployment and dispatch status. A published assignment is not proof of attendance, operational readiness, dispatch availability or task completion.

### 25.4 Coverage and resilience

Coverage is evaluated by approved unit, geographic remit, capability, role and time interval. Report separately:
- required coverage;
- planned eligible coverage;
- confirmed attendance (from BP33);
- currently deployable/dispatch-eligible capacity (from BP08/BP09/BP10/BP11);
- uncovered intervals and the reason category.

Do not count vacant posts, unassigned personnel, unverified qualifications, absent personnel, unavailable resources or duplicate assignments as coverage. A unit may remain active while a shift is understaffed; the projection must expose the shortfall rather than manufacture a replacement. Any relief, reserve, overtime, surge or cross-unit reinforcement is a separately authorised assignment with capacity and rest checks.

Geographic coverage uses versioned BP02 spatial identifiers and effective boundaries. No beat, sector, boundary or travel-time claim is created from a unit name or a map illustration. Overlapping coverage requires an explicit lead/responsibility rule; otherwise the conflict is surfaced for command resolution.

### 25.5 NPC scheduling and player boundary

All roster planning, approval, publication, acknowledgement, absence management and routine adjustment are actions by authorised NPC roles. The user remains the sole player and interacts only through the in-game role and permissions actually assigned. The system must not create another human scheduler, require out-of-world approval for routine NPC administration, or silently assume that the player occupies a police post.

NPC scheduling decisions are deterministic, explainable and auditable from available eligible personnel and approved constraints. When no valid assignment exists, the roster remains short and reports the uncovered requirement. It must not invent identities, ranks, appointments, attendance or qualifications to fill a slot.

### 25.6 Required acceptance evidence

Disposable PostgreSQL acceptance must cover: interval boundaries and time-zone/calendar conversion through BP37; no overlapping incompatible duties; minimum rest and maximum-hours policy; rank/post/membership/qualification/clearance/availability checks; fail-closed stale-source handling; supervisor coverage; publication and immutable version history; amendment, withdrawal and replay; concurrency; attendance reconciliation with BP33; uncovered coverage reporting; protected BP42 reads; and proof that vacant posts and unassigned personnel do not contribute to coverage.

This contract is a design baseline only. Shift lengths, rotation patterns, minimum rest and maximum-hours values must be supplied by the authoritative BP33/BP37 employment and calendar policies before executable roster rules are activated. No roster rows, personnel assignments, migrations, seeds or production writes are authorised by this specification.


## Implementation update — effective-tick post staffing reconciliation

**Status:** Source implementation added; disposable PostgreSQL acceptance pending.

Proposal `0124` and migration `0077` add `sw_police.unit_post_staffing_at_tick(p_tick)`. It reconciles every authorised post currently owned by a BP08 unit against BP05 effective post ownership and occupancy, then separately identifies a substantive holder only when an active non-player career and effective primary BP06 service engagement support that NPC holder at the requested tick.

The projection classifies each post as vacant, occupied by a verified active NPC, or occupied without a verified active NPC substantive holder. It does not select candidates, infer rank eligibility, create personnel, appoint anyone, or alter unit membership. The 500-person opening cohort therefore remains unallocated until authoritative rank and appointment decisions exist.

Acceptance is wired into the disposable PostgreSQL workflow. It has not yet been executed; this is not a passing-test claim. No production Neon write or migration was performed.


## Implementation update — NPC vacancy rank-fit candidate projection

**Status:** Source implementation and disposable acceptance wiring added; SQL acceptance pending.

Proposal `0125` and migration `0078` add `sw_police.unit_vacancy_rank_fit_candidates_at_tick(p_tick)`. It screens vacant sworn unit posts against NPCs who have an active non-player career, effective active primary sworn service, and an effective substantive rank within the authorised position's rank range. NPCs already holding a substantive post at that tick are excluded.

This is deliberately a **rank-fit candidate screen only**. It does not claim full eligibility: qualifications, training currency, suitability, command approval and any other post-specific requirements remain separate. It does not rank candidates by merit, select anyone, reserve a vacancy, or make an appointment. An empty result is valid and does not trigger invented staffing.

A disposable PostgreSQL acceptance test is wired into the existing manual/scheduled workflow. It has not yet been executed. No production Neon write or migration was performed.


## Implementation update — post-specific NPC vacancy qualification evidence

**Status:** Source implementation and disposable acceptance wiring added; SQL acceptance pending.

Proposal `0126` and migration `0079` add `sw_police.unit_vacancy_qualification_candidates_at_tick(p_tick)`. It extends the existing rank-fit vacancy candidate projection with the effective qualification requirements attached to each position and the candidate's latest authoritative BP06 qualification outcome at the requested simulation tick.

The projection distinguishes **verified**, **qualification_gap**, and **not_configured**. Missing, unverified, suspended, revoked or expired outcomes remain a gap; a position with no configured requirements is explicitly not configured and is never treated as qualified. The reader does not create qualifications, infer training completion, rank candidates by merit, select anyone, or appoint anyone. BP06/BP32 remain the owners of qualification evidence and standards.

A disposable PostgreSQL acceptance test is wired into the manual/scheduled validation workflow. It has not yet been executed. No production Neon write or migration was performed.


## Implementation update — roster planning foundation

**Status:** Schema proposal, migration, acceptance test and disposable workflow wiring added; SQL acceptance pending.

Proposal `0127` and migration `0080` establish three distinct BP08 records:

- Versioned duty-roster plans scoped to an existing unit and effective simulation-tick interval.
- Concrete shift instances linked to BP37 calendar occurrence references; BP08 stores tick boundaries and does not duplicate calendar/time-zone recurrence logic.
- Coverage slots describing required duty functions, positions or capabilities and staffing counts.

The schema validates plan/shift interval containment and prevents coverage slots being added to cancelled or completed shifts. It creates no roster assignments, NPC staffing, shift patterns, attendance or policy thresholds. Coverage requirements are not evidence of staffed or deployable capacity. Direct table writes are not granted to game roles; controlled NPC authorisation/publication and person-to-slot assignment remain subsequent work once BP33/BP37 policy interfaces are ready.

The acceptance test is wired into the disposable PostgreSQL workflow but has not run. No production Neon write or migration was performed.


## Implementation update — roster-slot NPC candidate readiness

**Status:** Read-only candidate projection, migration, acceptance test and disposable workflow wiring added; SQL acceptance pending.

Proposal `0128` / migration `0081` add `sw_police.roster_slot_npc_candidates_at_tick(p_tick)`. For authorised or published roster plans and active planned shifts, it connects coverage slots to unit-owned authorised posts, then reuses BP08's existing rank-fit and verified-qualification projection and checks effective unit membership.

The result deliberately says `rank_qualification_membership_fit_only`; it is not a full eligibility decision and does not assign an NPC. It does not yet establish BP33 leave/availability or actual attendance, nor does it establish duty-hour limits, rest periods, supervisor approval or deployment authority. Those remain prerequisites for a controlled assignment writer. No NPCs or player records are created or assigned.


## BP33 roster availability integration

**Status:** BP08/BP33 read-only availability integration, migration and acceptance test added; disposable SQL acceptance pending.

Proposal `0129` / migration `0082` extends `sw_police.roster_slot_npc_candidates_at_tick(p_tick)` to resolve each NPC's canonical BP03 person identity and reuse `sw_hr.employment_availability_at_tick(p_tick)`. Candidate output now exposes the employment reference and availability state, distinguishing `on_approved_leave`, `employment_availability_unverified`, and `rank_qualification_membership_availability_fit_only`.

**Important boundary:** availability is checked at the requested simulation tick only. It does not prove availability throughout a future shift, working-time/rest compliance, actual attendance, supervisor approval or deployment authority. No leave, employment, attendance or roster assignments are fabricated. Those controls must be resolved before a roster assignment writer is introduced.


## BP33 actual-attendance evidence integration

**Status:** Read-only source implementation, migration and disposable acceptance wiring added; SQL acceptance pending.

Proposal `0130` / migration `0083` extends `sw_police.roster_slot_npc_candidates_at_tick(p_tick)` with BP33 actual-attendance evidence. It reuses the protected `sw_hr.actual_attendance_reference` view and matches records by the canonical employment episode plus the BP08 shift reference (`employment_id` + `planned_shift_ref=shift_ref`). Evidence recorded after the requested simulation tick is excluded.

The projection exposes `attendance_evidence_state`, `attendance_status`, `attendance_verification_status` and `attendance_ref`. It distinguishes `not_yet_recorded`, `verified`, `verified_absent`, `verified_excused`, `reported_unverified` and `disputed`. No attendance record is written or fabricated. Missing attendance is neutral and does not fail a candidate; attendance is evidence, not future availability or assignment authority.

The disposable PostgreSQL workflow now installs proposal `0130` after BP08/BP33 availability integration and runs its acceptance test. The test has not yet been executed. No production Neon write or migration was performed.


## Completed-shift attendance reconciliation

**Status:** Read-only source implementation, migration and disposable acceptance wiring added; SQL acceptance pending.

Proposal `0131` / migration `0084` adds `sw_police.completed_shift_attendance_at_tick(p_tick)`. This is a separate historical reader: it returns BP33 attendance records matched to BP08 shifts by `planned_shift_ref=shift_ref`, but only when the shift is marked completed, its end tick has passed, and the attendance record was recorded by the requested tick.

It exposes the canonical employment/person references, attendance and verification statuses, actual start/end ticks, record tick and source reference. Verified absence, excused attendance, unverified reports and disputed records remain distinguishable. The reader returns recorded evidence only; it does not infer that an NPC was absent when no attendance record exists, and it does not claim that a completed shift was fully staffed or that a person was formally assigned.

Execution is granted to `sw_game_readonly` only; it is not exposed to `sw_game_command`. The disposable PostgreSQL workflow now installs proposal `0131` after proposal `0130` and runs its acceptance test. Acceptance has not yet been executed. No production Neon write or migration was performed.


## BP33 working-time/rest policy dependency

**Status:** BP33 policy registry foundation added; BP08 compliance evaluation and assignment gate remain pending.

BP33 proposal 0132 / migration 0085 adds the authoritative versioned work/rest policy registry. It supports maximum consecutive work, minimum rest between shifts and a rolling work-duration limit, all expressed in BP-37 simulation ticks. No default values or policy rows are invented.

BP08 must not publish or assign NPC shifts as compliant until an approved BP33 policy version exists and a subsequent evaluator checks the proposed shift against the NPC's relevant prior and planned work intervals. The registry alone is not a compliance calculation and does not certify any roster candidate.


## Full-shift working-time/rest readiness

**Status:** Proposal 0133 / migration 0086 and disposable acceptance test added; SQL execution pending.

The read-only reader sw_police.roster_slot_work_rest_readiness_at_tick(p_tick) evaluates the complete planned shift interval against exactly one approved BP33 work/rest policy effective for that entire interval. It uses verified BP33 attendance intervals to assess prior overlap, minimum inter-shift rest, rolling-window work and the preceding consecutive-work streak. Missing/ambiguous policy and missing verified history fail closed; a fit result is explicitly limited to the verified history available.

This remains a readiness projection, not a roster assignment or a complete future-schedule guarantee. It does not invent work history, create NPC assignments, or treat an absent attendance record as proof of rest. The disposable PostgreSQL workflow installs proposal 0133 and runs its acceptance test after BP33 proposal 0132.


## Exact BP33 work/rest policy binding

**Status:** Proposal 0135 / migration 0088 added; disposable acceptance wired; SQL execution pending.

Each BP08 roster plan now carries an explicit BP33 `work_rest_policy_ref` and `work_rest_policy_version`, protected by a composite foreign key to the immutable BP33 policy registry. A plan cannot enter authorised or published state without both values. The evaluator uses only that exact bound version and requires it to be approved and effective across the complete shift interval. Unbound, missing, draft, retired or out-of-interval policy versions block readiness; unrelated approved policies are never selected or counted as ambiguous.

No policy thresholds, policy rows, NPC assignments or roster records are seeded. Existing draft plans may remain unbound, but cannot be authorised or published until a valid policy version is explicitly selected.


## Full-shift BP33 leave coverage

**Status:** Proposal 0136 / migration 0089 and disposable acceptance test added and wired; SQL execution pending.

The read-only `sw_police.roster_slot_leave_coverage_at_tick(p_tick)` evaluates the full proposed shift interval against BP33 approved leave intervals, not merely availability at the current tick or shift endpoints. It applies cancellation effective ticks, so leave cancelled before a shift does not block it, while leave overlapping any part of the shift does. It also checks that the candidate's BP33 employment episode covers the entire shift.

The result distinguishes `approved_leave_overlaps_shift`, `employment_episode_does_not_cover_full_shift` and `no_approved_leave_overlap_full_shift`. It returns the conflicting leave references for audit. This is a separate read-only gate; the existing candidate projection and work/rest projection are not silently represented as having consumed it yet. No leave, employment or NPC roster assignments are created.


## Consolidated NPC roster eligibility

**Status:** Proposal 0137 / migration 0090 and disposable acceptance test added and wired; SQL execution pending.

The single read-only projection `sw_police.roster_slot_eligibility_at_tick(p_tick)` combines the existing BP08 rank/qualification and unit-membership candidate result with BP33 employment availability, full-shift leave coverage and full-shift work/rest readiness. It returns explicit blocker codes and the conflicting leave references. Missing leave or work/rest evaluation is a blocker, not a pass.

A result of `eligible_for_controlled_assignment_only` means the NPC has passed these current evidence gates for a subsequent controlled assignment decision. It does not assign the NPC, authorise or publish a roster, prove future attendance, or grant deployment authority. The leave reader also now respects cancellation effective ticks when evaluating historical simulation time.

The consolidated SQL acceptance has been added to the disposable PostgreSQL workflow but has not yet run. No production Neon write or migration was performed.


## Active and upcoming shift candidate coverage

**Status:** Proposal 0138 / migration 0091 and disposable acceptance test added and wired; SQL execution pending.

The candidate reader now includes every authorised/published planned shift whose end tick is after the evaluation tick: active shifts and future shifts are both included. It no longer requires the evaluation tick to fall inside the shift.

The evaluation tick is the knowledge boundary for recorded attendance. Rank/qualification, post ownership, unit membership and BP33 employment availability are evaluated against the shift's start; unit membership and plan effectiveness must cover the complete shift interval. The existing full-shift leave and work/rest projections therefore receive upcoming shifts as well.

Completed shifts are excluded. Cancelled shifts are excluded. No NPC assignments or production records are created.


## Controlled individual NPC roster assignment

**Status:** Proposal 0139 / migration 0092, acceptance test and disposable PostgreSQL workflow wiring added; SQL execution pending.

The new `sw_police.duty_roster_assignment` ledger records one NPC against one concrete coverage slot and shift. The controlled writer `sw_police.assign_npc_to_roster_slot(...)` requires:

- An authorised or published roster plan and a still-upcoming or active planned shift.
- An active NPC career; player-bound identities are rejected for both assignee and authorising actor.
- An effective substantive or acting command authority for the same unit, with the supplied authority reference matching the command appointment.
- A positive result from the consolidated BP08/BP33 full-shift eligibility projection.
- No overlapping active roster assignment for the NPC and remaining capacity in the target coverage slot.
- Explicit reason, source and idempotency references.

The writer serialises competing requests for the same NPC and slot, records a simulation event and assignment row in one transaction, and exposes no direct table mutation to game roles. It creates no personnel, ranks, qualifications, post appointments, leave, attendance or policy records. Assignment is not attendance or deployment.

The writer does not yet provide release, cancellation, reassignment, roster amendment/publication, attendance confirmation or deployment lifecycle actions. Those remain separate controlled workflows. Existing missing verified work/rest history and missing policy binding continue to block assignment; the writer does not bypass them.

### Controlled NPC roster assignment lifecycle

- Proposal 0140 / migration 0093 add an audited release/cancellation writer for individual NPC roster assignments.
- Future assignments may be cancelled before shift commencement; active or upcoming assignments may be released. Each terminal action records actor, command authority, reason, source/idempotency references, simulation event and closure tick.
- Assignment history is retained. A partial unique index permits a released/cancelled NPC to be assigned again to the same shift coverage slot while preventing duplicate active assignments.
- Direct table mutation remains revoked. The writer is command-role-only and requires effective NPC unit command authority.
- SQL acceptance is wired into the disposable PostgreSQL workflow; it is not considered passed until a successful run is observed.

### Controlled roster-plan authorisation and publication

- Proposal 0141 / migration 0094 adds a command-authorised plan lifecycle: draft → awaiting authorisation → authorised → published.
- Submission requires at least one shift. Authorisation requires the exact BP33 work/rest policy version to be approved and effective for the full plan interval, plus valid planned shifts.
- Publication requires every shift to have coverage slots, every slot to be staffed to its required count, and every assigned NPC to pass the consolidated BP08/BP33 eligibility projection at publication time.
- Every transition records an NPC actor, unit command authority, reason, source/idempotency references and simulation event. Direct table mutation remains revoked.
- Acceptance is wired into disposable PostgreSQL; no passing result is claimed until CI completes successfully.

### BP33 attendance reconciliation for assigned NPCs

- Proposal 0142 / migration 0095 adds the read-only `sw_police.roster_assignment_attendance_at_tick(p_tick)` projection.
- It links each formal BP08 assignment to BP33 attendance by the canonical person identity and BP08 shift reference / BP33 planned-shift reference, then checks the employment episode effective at shift start.
- It distinguishes no attendance recorded, unverified evidence, disputed evidence, verified presence, verified absence, verified excused status and employment-reference mismatch. It only exposes records known by the requested simulation tick.
- BP33 remains the sole authority for attendance creation and verification. BP08 does not infer absence, write attendance, or convert attendance into deployment.
- Acceptance is included in disposable PostgreSQL; not yet verified as passing.
