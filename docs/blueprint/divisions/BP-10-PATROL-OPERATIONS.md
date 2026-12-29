# BP-10 — Patrol Operations

> **Binding population policy — SW-CANON-003 (2026-12-17):** Saltwater has no fixed, temporary, configurable or dynamic citywide population admission ceiling. The 9,500 opening cohort is a target, not a maximum. Every valid living person is counted once in BP-03's canonical ledger. Capacity indicators cannot impose a citywide population limit.


**Project:** Saltwater — fictional sovereign city-state, one city, one jurisdiction  
**Blueprint division:** BP-10 of the fixed 44-division structure  
**Specification:** COMPLETE | **Implementation:** COMPLETE | **Test:** PASS — fast feedback 7/7 jobs; disposable PostgreSQL 72/72 executed steps (2 conditional steps skipped); consolidated BP10 SQL gate PASS | **Verification:** PASS — NPC scheduling, BP02 route feasibility, evidence-gated access resolution, shift handover, coverage variance, field reports/review and PAT-001–PAT-090 reconciliation

## 1. Purpose

BP-10 defines how uniformed and specialist police personnel conduct patrol and field operations. It governs patrol presence, beat coverage, mobile/foot patrol, directed patrol, proactive activity, observation, public contact, traffic activity, initial response, arrival, dynamic assessment, field decisions, assistance requests, handover and return to availability.

The system must make the police service operationally alive and causally connected to the city. Patrol is grounded in geography, time, actual attendance, unit capability, resource readiness, traffic, weather, incident demand and prior events. NPC officers act according to their roles, knowledge, training, orders, current state and resources. The player controls their officer's decisions.

Patrol is not a narrative shortcut. Preserve what an officer observed, was told, inferred, decided and what objectively happened as distinct records. Do not turn suspicion into fact, a dispatch allegation into a verified offence, or a patrol contact into guilt.

## 2. Scope and boundaries

### In scope
- Patrol functions, modes, beats, sectors, coverage plans and directed areas.
- Patrol shift activation and operational handover interfaces.
- Officer/unit field status, availability and location consumption.
- Foot, vehicle, cycle and other approved patrol modes.
- Planned routes, dynamic routes, checkpoints and coverage objectives.
- Travel feasibility, response time and route constraints.
- Proactive patrol, visibility, observation and patrol-generated encounters.
- Public contacts, assistance, welfare checks and non-crime activity.
- Traffic patrol, stops, road incidents and scene-safety interfaces.
- Response to dispatched incidents and self-initiated events.
- On-scene assessment, risk, containment, assistance and escalation.
- Field actions, observations, statements, decisions and operational logs.
- Officer safety, distress/assistance requests and status monitoring.
- Pursuit/urgent-following interface without owning specialist pursuit policy.
- Task completion, referral, handover, report and return to service.
- Coverage, workload, operational reporting, NPC behaviour and player agency.

### Ownership boundaries

| Concern | Owner | BP-10 relationship |
|---|---|---|
| Police mandate, hierarchy, command authority and policy | BP-05/BP-30 | Consume authority, orders and policy |
| Personnel identity, rank, position, qualification and career | BP-06/BP-07 | Reference authoritative personnel/eligibility |
| Unit membership, duty assignment, roster, remit and deployment | BP-08 | Consume authoritative assignment and deployed unit |
| Vehicles, equipment, availability, issue, maintenance and facilities | BP-09 | Consume current capability/readiness |
| 911 intake, call recording, CAD, radio and dispatch | BP-11 | Receive tasks; return status and field updates |
| Incident master record, classification and command | BP-12 | Create/update through interface; BP-12 owns lifecycle |
| Crime definitions and offence elements | BP-13 | Record provisional classification; do not redefine taxonomy |
| Incident/crime generation | BP-14 | Supply encounters/observations; engine owns occurrence generation |
| Case ownership, objectives and investigative command | BP-15 | Refer and hand over material |
| Investigative methods and decisions | BP-16 | Preserve field actions and execute authorised tasks |
| Victim/witness records | BP-17 | Record contact and immediate needs; BP-17 owns roles |
| Suspect/offender records | BP-18 | Record observed/claimed role; guilt remains separate |
| Interviews/interrogations | BP-19 | Formal interview record belongs to BP-19 |
| Surveillance | BP-20 | Ordinary patrol observation is not covert surveillance |
| Intelligence | BP-21 | Submit observations; BP-21 owns analysis/source grading |
| Scene boundaries, entry log and scene control | BP-22 | Secure/hand over; BP-22 owns formal scene management |
| Exhibit identity and chain of custody | BP-23 | Preserve/hand over property; BP-23 owns continuity |
| Forensic methods and results | BP-24 | Do not infer forensic conclusions |
| Arrest/search/warrant authority | BP-25 | Act within authority; BP-25 owns formal action records |
| Detainee booking and custody | BP-26 | Transfer person and custody information |
| Legal procedure and prosecution | BP-27 | Preserve source records and handoffs |
| Court outcomes | BP-28 | Patrol record never establishes guilt |
| Corrections | BP-29 | No direct ownership |
| Professional standards and complaints | BP-31 | Supply auditable source material |
| Training/qualification | BP-32 | Consume current qualification/restrictions |
| General HR attendance/leave | BP-33 | Consume authoritative attendance/eligibility |
| Finance and procurement | BP-34 | No budget/purchase/payroll ownership |
| World causality and NPC processing | BP-35 | Execute through engine contracts |
| Relationships/social context | BP-36 | Consume relevant context without stereotyping |
| Authoritative clock, schedules and pause | BP-37 | Consume canonical simulation time |
| Records and persistence | BP-38/BP-39 | Store through canonical record contracts |
| Interface and optional maps | BP-40 | Supply structured data; text remains authoritative |
| Notifications and reporting | BP-41 | Publish field-status events |
| Security and permissions | BP-42 | Enforce role, knowledge and hidden-truth boundaries |
| QA and configuration | BP-43/BP-44 | Test and version patrol policy/configuration |

BP-10 owns patrol execution and field-operation records. It does not own dispatch, incident/case lifecycle, legal powers, evidence custody, staff identity, deployment, resource inventory, city geography or the authoritative clock.

## 3. Binding invariants

1. Saltwater is one fictional sovereign city-state, one city and one police jurisdiction. No patrol route or response creates another playable territory.
2. The living-person population is uncapped; all people, including police, callers, witnesses, bystanders and responders, are counted once. Patrol cannot create uncounted officers, callers, witnesses, bystanders or responders.
3. Police is the deepest simulation; supporting systems remain proportionate but causally credible.
4. Text is the complete primary interface. Maps/visuals are optional and derived from canonical records.
5. No simulation time advances while the player is outside the simulation. Movement, shifts, response clocks, weather, NPC activity and timers freeze.
6. The player controls their officer's consequential actions. No automatic case-solving or hidden-truth disclosure.
7. Never reveal a perpetrator, accomplice or culprit unless the player types exactly bingo. Do not provide unsolicited solution hints or tell the player what to investigate next.
8. Every material operational event has stable identity, provenance, actor/source, simulation time, location and chronology.
9. Observation, allegation, report, inference, intelligence, evidence and proven finding remain separate.
10. NPCs cannot know facts unavailable through observation, communication, authorised briefing or permitted records.
11. Officer location and availability reconcile with travel, assignment, attendance, vehicle and active tasks.
12. BP-09 is authoritative for resource readiness. A patrol plan cannot create a vehicle, equipment, communications coverage or staffing.
13. Dispatch does not erase existing commitments or make an unavailable unit available.
14. Routes and travel times are plausible under canonical roads, access, restrictions, conditions and time.
15. No officer occupies incompatible locations or duties. Planned roster, attendance, availability and current task are distinct.
16. Patrol presence may influence opportunity, reassurance, deterrence and discovery probabilistically; it guarantees none.
17. A field contact does not establish criminality. Personal characteristics cannot be automatic guilt indicators.
18. Corrections append attributable amendments; original content/history remain preserved.
19. Player and NPC officers use the same authority, capability and information rules.
20. This document authorises no Neon write, schema change, seed, import, bulk population or simulation-time advancement.

## 4. Operational concepts

### 4.1 Patrol assignment
An authoritative BP-08 deployment record consumed by BP-10. It identifies assigned officers, unit, duty period, supervisor, function, area/beat, capability and assignment state. BP-10 may hold task details but cannot independently change official posting or roster.

### 4.2 Patrol activity
A bounded action or period: beat patrol, directed patrol, foot/mobile patrol, public contact, welfare check, traffic patrol, static post, reassurance visit or response. Records purpose, actor(s), time, location, mode, tasking source and outcome.

### 4.3 Field task
A discrete operational commitment that can be assigned, accepted, underway, paused, escalated, completed, cancelled or handed over. It may originate from dispatch, supervisor, incident command, planned patrol, self-initiated encounter or authorised referral. It is not necessarily a separate incident or case.

### 4.4 Patrol presence
Actual or estimated operational presence derived from route, movement, status and location events. Planned presence is not actual presence. Confidence reflects source quality.

### 4.5 Field observation
A contemporaneous account of something perceived, with observer, sensory channel, location, time, conditions, description, confidence/limitations and source. It is not automatically a verified fact.

### 4.6 Encounter/contact
An interaction with persons, vehicles or organisations. Records why it occurred, initiator, participants, authority/purpose, timeline, information communicated, actions, outcome and referral. Contact does not imply detention or suspicion.

## 5. Entities and records

All identifiers are stable and non-semantic unless a display code is explicitly defined. Exact physical schema is deferred to implementation.

### 5.1 Beat/patrol area
Fields: beat_id, canonical geographic reference and boundary version, name/code, responsible unit/supervisor, coverage objectives, access restrictions, hazards, route dependencies, effective dates, configuration version and provenance. BP-02 owns geometry; BP-08 owns unit remit; BP-10 owns operational objectives/overlays only.

### 5.2 Patrol plan
Fields: plan_id/version, author/approver, effective duty/time window, assigned unit/officer, target beats, coverage priorities, mode, planned route/checkpoints, objectives, restrictions, risk notes, required capabilities/resources, dependencies, cancellation/review state, actual execution linkage and variance explanation. A plan is not proof of execution.

### 5.3 Patrol activity
Fields: activity_id/type/status, officer/unit, supervisor, assignment/task/incident links, start/end, event chronology, start/end location, route, mode, vehicle/resource references, objective, authority/policy version, observations, contacts, actions, outcome, interruptions, handovers and variance reasons.

### 5.4 Field task
Fields: task_id/type, origin (dispatch, supervisor, incident command, planned patrol, self-initiated or referral), priority/reason, requester/authoriser, assigned unit/officer, acceptance/status, required location/capability/resource, constraints, due/response target, linked incident/case/contact/scene, updates, completion, cancellation and handover.

### 5.5 Officer operational state
BP-10 consumes personnel, roster and deployment state and records field-operational state: available, assigned, en route, on scene, engaged, assisting, transporting, at station, authorised rest, temporarily unavailable, distress, off duty or unknown. This is not the authoritative employment/attendance record.

### 5.6 Movement event
Fields: event_id, officer/unit/vehicle, origin/destination or road-segment reference, start/end simulation time, mode, route, measured/estimated travel, source (officer, telemetry, dispatch or engine), confidence, limitations, interruption/deviation and reason.

### 5.7 Contact
Fields: contact_id/category, participants and roles, initiating source/purpose, location/time, interaction timeline, authority/policy reference, actions, attributed words/claims, observations, person/vehicle identifiers as known then, outcome, referral, linked records, source reliability and correction history.

### 5.8 Observation/field note
Fields: observation_id, observer/source, subject/event/object, time/location, observer's description, lighting/weather/distance/duration/obstruction/noise, sensory channel, recording method, certainty/limitations, contemporaneous/retrospective status, related task/incident/case, visibility class and access controls.

### 5.9 Traffic/roadside event
Fields: traffic_event_id/type, location/road segment/time, vehicle/person references, reason and initiating observation, authority/task, safety positioning, interaction, checks/results with provenance, warning/direction/enforcement/referral, hazards/obstruction/collision/assistance and closure.

### 5.10 Assistance/distress event
Fields: assistance_event_id, requesting and receiving officer/unit, location/time, urgency/reason, known risks/uncertainty, acknowledgement, response/arrival, support, stand-down/handover and communication failures.

## 6. Patrol modes

Support these configurable modes without assuming every unit has every capability:
1. General beat patrol.
2. Mobile patrol.
3. Foot patrol.
4. Cycle or other approved mode.
5. Directed patrol.
6. High-visibility patrol.
7. Reassurance/community patrol.
8. Traffic patrol.
9. Static post/guard.
10. Event patrol.
11. Specialist patrol.
12. Incident response.
13. Area search/containment support under authorised task and explicit boundaries.
14. Welfare/assistance patrol.
15. Self-initiated activity.
16. Training/familiarisation patrol, distinguished from live operational coverage.

A patrol label describes function, not legal authority. It never grants search, detention, entry, surveillance or enforcement powers.

## 7. Beats, coverage and planning

### 7.1 Beat model
A beat references canonical BP-02 geography and may represent a neighbourhood, sector, corridor, transport node, waterfront/industrial area or other grounded city area. Beats may overlap for specialist/time-limited purposes only with explicit ownership and boundary version.

Attributes: canonical area/geometry version, operational name/code, coverage unit/supervisor, demand context (not deterministic crime prediction), access/route constraints, priority periods, objectives, checkpoints, configured target presence, active state and effective dates.

### 7.2 Coverage planning
Consider actual staffed units and attendance; qualifications/team composition/supervision; resource readiness; geography/travel; historical demand without treating it as certainty; current incidents; public events, closures, hazards and weather; workload/fatigue; minimum service obligations; and command priorities. Show assumptions, constraints, uncovered areas and competing commitments. A nominal unit assignment does not prove beat coverage.

### 7.3 Planned versus actual route
A planned route may contain ordered road segments, checkpoints, zones and dwell targets. Actual route derives from movement events and may differ. Record deviations, interruptions, emergency tasking, road closures, access barriers and reasons where known. Route variance alone does not imply misconduct.

### 7.4 Checkpoints
A checkpoint is a location/time objective, not a teleport. Record planned window, arrival/absence, confirmation method, dwell, officer and exception. Missed checkpoints create reviewable exceptions only under policy; they do not prove neglect.

### 7.5 Presence effects
Visibility may probabilistically influence perception, reporting, deterrence opportunity or offender behaviour. Effects are bounded, causal and non-deterministic. Presence does not guarantee prevention, detection, reassurance or witness reporting. No recorded crime does not prove effectiveness.

## 8. Shift activation, briefing and handover

BP-08 owns assignment; BP-33 attendance; BP-37 time. BP-10 starts activity only after eligibility and attendance conditions are met.

Start-of-duty: confirm attendance/assignment, supervisor/command channel, vehicle/equipment readiness from BP-09, current commitments, area priorities, safety notices, briefing source and constraints. Acknowledgement does not imply comprehension beyond what is recorded.

Handover captures active tasks, locations, known risks, persons needing assistance, equipment/property custody, scene status, traffic hazards, outstanding calls, resource state and instructions. Identify outgoing/incoming personnel and time. Incoming personnel acknowledge receipt or record refusal/exception. Handover does not erase earlier accountability.

End of duty: active tasks are completed, handed over, returned or escalated under policy. Equipment return uses BP-09. BP-08/BP-33 own deployment/attendance closure. Do not force implausible task completion solely to end a shift.

## 9. Task intake, acceptance and prioritisation

Task origins include CAD/dispatch, incident command, supervisor direction, planned objective, self-initiated encounter, specialist request, authorised interagency request and case/investigation field task.

Acceptance records receiving unit/officer, time, task version, current state, estimated availability and limitation. Acknowledgement is not acceptance. Unaccepted, rejected, queued and reassigned tasks remain visible.

BP-11/BP-12 own authoritative priority/command decisions. BP-10 exposes actual commitments, travel and capability. Conflicts require an authorised choice: continue, reassign, defer, request assistance, split, cancel or hand over. A new task does not automatically cancel an existing one. Record displaced tasks and consequences.

Self-initiated tasks require an observable trigger, purpose, urgency, duration, authority, resource implications and required notification. Player chooses optional actions; NPCs act under policy and their knowledge.

## 10. Travel, response and arrival

Travel time derives from BP-02 geography, BP-17 road/transport state, BP-35 environmental/world effects and BP-37 time. Factors include road network, direction/turn restrictions, closures, congestion, collisions, hazards, mode/vehicle, access barriers, weather, visibility, response mode and starting-location confidence.

Travel estimates must be plausible and reproducible under identical authoritative state/configuration where deterministic calculation is required. Do not invent precise coordinates or second-level certainty from vague reports.

Support ordinary, priority and emergency response only under configured fictional policy. Response mode changes route/arrival estimates and risk; it does not bypass collisions, closures or resource limits. Special driving permissions, equipment and qualifications come from BP-05/BP-06/BP-08/BP-09/BP-32.

En route begins when an accepted task's movement actually commences. Record dispatch, acceptance, departure and arrival separately. Delays, diversions, stops and communication loss update status/ETA. Never backdate arrival.

Arrival records location/time, source/confidence and whether the officer is at reported address, access point or perimeter. Being at a street address is not proof of reaching the precise incident location.

## 11. Dynamic assessment and decision-making

Assess immediate threat to life/safety; ongoing violence/escalation; medical need/vulnerability; reported/observed weapons or hazards; number/location of persons; environmental/access hazards; scene integrity; need for police/ambulance/fire/specialist support; authority/policy limits; options; uncertainty and conflicting accounts.

Separate:
- directly observed fact;
- attributed statement/allegation;
- information received via radio/CAD;
- inference/risk assessment;
- unknown/not checked;
- decision and rationale.

Risk ratings are aids, not truth. Do not fabricate certainty or force an action. Player choices and NPC decisions retain their knowledge basis and consequences. Later information cannot be retroactively inserted into earlier knowledge.

## 12. Field workflows

Field actions are generic records with action type, actor, authority, time, location, purpose, participants, inputs, result, limits and linked record. Specific powers/process ownership remain elsewhere.

### 12.1 Initial attendance
Confirm task/location, assess safety and urgent needs, request support, identify persons as known, preserve observations, determine scene-control/referral need, update dispatch/command and record actions/decisions/status.

### 12.2 Public assistance and welfare
Record request/reason, identity/anonymous status as known, immediate need, communication, assistance, consent/refusal where relevant, referral, safeguarding concern and outcome. Do not invent diagnosis or sensitive detail. BP-17 owns victim/witness records where applicable.

### 12.3 Public order and conflict
Record observed behaviour, participants, location/time, communication/de-escalation, directions, support, actions, injuries/damage and referral. Distinguish peaceful assembly, disagreement, nuisance, disorder and violence. BP-12/BP-13/BP-25 own incident/offence/action classification.

### 12.4 Traffic and roadside
Record reason, observed vehicle identification, safe location, traffic conditions, interaction and result. A stop does not imply an offence. Checks/enforcement use authoritative systems and configured authority. Collision, injury or obstruction is handed to BP-12 and relevant emergency partners.

### 12.5 Suspicious circumstances
Record specific observable circumstances prompting attention. Avoid unsupported labels or claims such as known criminal. Preserve the person's account and officer observation separately. Protected or irrelevant characteristics cannot alone generate a contact.

### 12.6 Search for person or vehicle
BP-10 may represent an assigned search task, perimeter observation or area coverage. Grounds, authority, scope, warrant and execution belong to BP-25. A patrol plan/task label creates no search authority. Record areas covered, officers, time, limits, negative results and items/persons located; do not imply completeness if partial.

### 12.7 Scene security and preservation
Immediate protective steps within authority, support request, prevent avoidable disturbance and communicate access. Formal boundary, entry log and scene management pass to BP-22. Exhibit recovery/packaging/continuity pass to BP-23. Mentioning an object does not create an exhibit.

### 12.8 Arrest and detention handoff
BP-25 owns formal action/authority; BP-26 booking/custody. BP-10 preserves patrol timeline, observations, statements, actions, force/injury events and transfer. Task remains open until person and responsibilities are handed over.

### 12.9 Pursuit and urgent following
Record participation, observations, route, status, communications, risk updates, decision references and handover. Dedicated pursuit policy/authorisation/command belongs to BP-05/BP-30/BP-12. Following is not automatically pursuit; proximity/movement alone is insufficient.

### 12.10 Field referral
Refer to BP-12, BP-15/BP-16, BP-17, BP-21 or another owner with source records, urgency, outstanding actions, limitations and recipient. Referral is not accepted/ownership-transferred until acknowledged.

## 13. Officer safety and resilience

Operational status may be updated by officer, radio/CAD, authorised supervisor, approved telemetry or engine event. Record source/time/confidence. Missing or stale status is unknown, not available or safe.

Assistance requests record urgency, location, reason, risks, acknowledgement, response and arrival. Missing acknowledgement triggers configured escalation. Do not create a responder if none exists.

Injury/distress records source, time, response, medical referral and duty impact. Detailed medical records remain in appropriate restricted domains; patrol receives operational restrictions/handoff only.

Communications failure records last confirmed communication, fallback method, attempts and uncertainty. Do not simulate successful delivery. If task requires a partner/supervisor/specialist, check actual available personnel and capability. A lone officer is not silently treated as a team. Exceptions require authority and audit.

## 14. Contacts, observations and information quality

Attribute who said, saw, heard, reported or inferred each material detail. Preserve contemporaneous wording. Summaries cannot convert uncertainty into certainty. Corrections retain original and reason.

Person identity may be unknown, self-reported, document-supported, system-matched or independently confirmed. BP-03 owns identity; BP-18 suspect/offender role; BP-17 victim/witness role. Initial patrol identification is not automatically authoritative.

Vehicle registration/description as observed and check result are separate. Plates may be misread, duplicated or associated with another vehicle. Do not silently resolve uncertainty.

Negative observations are bounded by observer, place, time, duration, visibility and method. A short/obstructed observation cannot establish universal absence.

If body-worn or other recording is assigned and operational under BP-09/policy, record device ID, activation/deactivation, gaps, malfunction, upload/reference and access restrictions. BP-23 owns evidential continuity; BP-38 records. Recording does not prove completeness.

## 15. Task completion and closure

Statuses: completed with outcome; completed/no further action; partially completed; handed over; cancelled by authorised actor; superseded/reassigned; unable due to resource/access/safety/other constraint; suspended pending defined trigger.

Closure requires final status/time, participants, location/movement endpoint, actions/decisions, contact/observation/incident links, outstanding risks/actions, property/equipment custody, handover recipient, incomplete/cancelled reason and report/supervisor-review references.

Completing a patrol task does not close linked incident, case, investigation, custody or court process.

## 16. Performance, coverage and accountability

Reports may include planned versus actual patrol time/area, route/checkpoints, response/arrival intervals with clock definitions, workload/interruptions, resource/staffing constraints, contacts/assistance/referrals, incidents, public feedback, safety events and report completion.

Raw contact/stop counts, arrests or enforcement totals are not quality measures. Absence of reported crime is not proof of deterrence. Route compliance alone does not establish effectiveness. Response metrics disclose start/end definitions, hold states and data quality. Comparisons account for geography, task complexity, staffing and constraints. Supervisory metrics cannot infer misconduct from a single indicator; BP-31 owns formal conduct processes.

## 17. NPC behaviour and player agency

NPC actions depend on assignment, authority, training, policy, attendance, workload, resources, known tasking, briefings, observations, permitted records, geography, weather, risk and competing obligations. NPCs cannot access hidden case truth or records unavailable to them. Their actions may be imperfect, delayed or mistaken.

NPCs may conduct routine patrol, respond, seek help, make contacts, record observations and refer within authority. Consequential actions retain rationale and knowledge basis. They cannot silently solve a case, reveal a culprit or decide for the player.

The player interface presents current task, location, state, known information, resources, orders and options. Consequential actions require explicit player input. If an action is outside authority/capability/context, explain the constraint without silently substituting another action.

Do not append unsolicited advice such as investigate a named person next. Present only information and operational options legitimately available to the officer. The player determines investigative direction.

## 18. Inputs, outputs and event contracts

### Inputs
- BP-02: canonical location, roads, access points, geometry and boundaries.
- BP-05/BP-30: authority, command orders, policy and delegation.
- BP-06/BP-07/BP-08: identity, qualifications, duty, assignment, attendance and unit capability.
- BP-09: vehicle/equipment/facility readiness, custody and availability.
- BP-11: call, dispatch, radio, task and status messages.
- BP-12: incident details, priority, command and coordination.
- BP-13/BP-14: offence/incident classification and generated occurrences.
- BP-15/BP-16: case references, authorised field tasking and investigative handoffs.
- BP-17/BP-18/BP-19: person roles and formal interview/statement handoffs.
- BP-20/BP-21: surveillance/intelligence task references and restrictions.
- BP-22/BP-23/BP-24: scene, exhibit and forensic interfaces.
- BP-25/BP-26: arrest/search authority and custody transfer.
- BP-32/BP-33: qualification and attendance/leave restrictions.
- BP-35/BP-36: causal world activity and relevant social context.
- BP-37: canonical time and pause.
- BP-38/BP-39/BP-42: records, persistence and access contracts.

### Outputs
Patrol plans/activity/coverage; field task lifecycle; movement and operational status; arrival, contact, observation and field-note records; traffic/roadside events; assistance/distress; incident updates and field reports; scene/evidence/person/intelligence/case referrals; resource constraints; supervisory notifications and operational reports.

### Event envelope
Every event has event_id/type, schema_version, subject_id, source/actor, effective simulation time, recorded time, location, task/assignment reference, authority/policy version, provenance, visibility class, idempotency key and prior/resulting record version. Cross-division events use stable references and explicit acknowledgement where ownership changes.

Core event types: PatrolPlanCreated/Approved/Amended/Cancelled; PatrolActivityStarted/Updated/Interrupted/Completed; FieldTaskCreated/Assigned/Accepted/Rejected/Started/Paused/Resumed/Completed/Cancelled/HandedOver; OfficerStatusChanged; UnitStatusChanged; MovementStarted/Updated/Interrupted/Completed; CheckpointReached/Missed; FieldObservationRecorded/Amended; ContactStarted/Updated/Ended; TrafficEventStarted/Updated/Ended; AssistanceRequested/Acknowledged/Dispatched/Arrived/Closed; FieldAssessmentRecorded; IncidentUpdateRequested/Accepted/Rejected; SceneHandoverRequested/Acknowledged; CustodyHandoverRequested/Acknowledged; PatrolReportSubmitted/Reviewed.

## 19. Permissions and information boundaries

BP-42 owns access control. Roles include patrol officer, acting supervisor, shift supervisor, unit commander, dispatcher, incident commander, investigator, professional-standards reviewer, administrator and auditor.

- Officers view tasks/records necessary for current duty.
- Supervisors view operational status and records within command remit.
- Dispatch receives location/status/task information needed for coordination.
- Investigators receive referred field material under case access, not unrestricted patrol data.
- Professional standards access is purpose-limited and audited.
- Victim, witness, medical, intelligence and protected-location details retain domain permissions.
- Hidden culprit/accomplice truth is never exposed in player-facing views unless exact bingo condition is met.
- Player cannot inspect NPC private knowledge, sealed briefings or restricted records merely by being in the same unit.
- Read access does not grant amendment, deletion, cancellation or reassignment.
- Restricted access, overrides, reassignment, amendment and exceptional actions are audited.

## 20. Exceptions and edge cases

1. Officer rostered but absent: BP-33/BP-08 control availability; no patrol start.
2. Officer attends but assignment is stale: require authoritative confirmation.
3. Unit below minimum crew: mark constrained; no invented staff.
4. Officer lacks qualification: block restricted task/action.
5. Qualification expired/suspended: ineligible until updated.
6. Vehicle allocated but unserviceable: not dispatchable.
7. Equipment missing/not issued: record limitation; do not assume possession.
8. Communications device fails: degraded/unknown state and fallback.
9. Duplicate dispatch task: idempotency prevents duplicate execution.
10. Priority changes en route: preserve old/new priority, source and time.
11. Unit already committed: expose conflict; authorised decision required.
12. Dispatch location incomplete: clarify or preserve uncertainty; no invented address.
13. Address known but entrance unknown: record discrepancy and locate access within authority.
14. Road closed: recalculate route and preserve delay/source.
15. Travel estimate stale: mark stale and recompute.
16. Reported location conflicts with telemetry: preserve both sources.
17. Location update missing: show last known and age.
18. Route deviates: record known cause; no misconduct inference.
19. Checkpoint missed: configured review, not automatic neglect finding.
20. Plan approved but never started: planned-not-executed.
21. Plan partially executed: actual coverage and outstanding objectives retained.
22. Patrol interrupted by emergency: preserve interruption and original objective.
23. Weather changes: apply canonical event at correct location/time.
24. Poor visibility: qualify observations and estimates.
25. Crowd exceeds plan: report constraints and request support.
26. Person refuses voluntary contact: record refusal; proceed only under separate authority.
27. Anonymous caller/person: preserve anonymous status.
28. Conflicting identity claims: preserve claim and verification state.
29. Misidentification: retain original and correction.
30. Conflicting officer observations: retain both with conditions/time.
31. Auditory-only observation: distinguish from visual confirmation.
32. Partial negative observation: record coverage/limits.
33. Contact becomes formal interview: BP-19 owns process.
34. Contact reveals victim/witness role: refer BP-17; account not automatically verified.
35. Contact raises suspect status: BP-18 owns role; suspicion is not guilt.
36. Possible evidence observed: request BP-22/BP-23; no automatic exhibit.
37. Scene already contaminated: record condition and notify BP-22.
38. Scene handover unacknowledged: responsibility remains visible/open.
39. Arrest authority unclear: do not mark arrest complete; seek clarification.
40. Arrest occurs: BP-25 formal record and BP-26 custody acknowledgement.
41. Detainee transfer delayed: retain responsibility and task.
42. No assisting unit free: record unavailability and escalate.
43. Assistance not acknowledged: show unconfirmed and escalate.
44. Distress location stale: use last confirmed location and show uncertainty.
45. Two incompatible tasks: reject or record authorised reprioritisation.
46. Task outside authority: record refusal/escalation and order source.
47. Conflicting supervisor order: enforce configured precedence and audit.
48. Fatigue/unfitness: apply configured restriction; do not ignore HR/roster state.
49. Vehicle collision: create incident and require inspection.
50. Officer injured: welfare/medical and staffing effects; hand over task.
51. Camera not assigned/fails: record gap; no implied recording.
52. Recording interrupted: preserve gap/device state.
53. Late report: actual submission time; no backdating.
54. Report amended: original and amendment retained.
55. Network outage: durable delivery and replay without duplicate actions.
56. Duplicate event: apply once.
57. Out-of-order events: canonical ordering and received provenance retained.
58. Player exits: freeze patrol movement, timers, NPC actions and time.
59. Player resumes: continue from frozen state; no hidden elapsed time.
60. NPC receives information later: knowledge begins at receipt/observation time.
61. NPC internal hidden truth: never expose to player/officer.
62. Player requests unavailable action: explain constraint; no silent substitute.
63. Unauthorised lookup: deny and audit.
64. Duty ends with active task: hand over, extend under authority or retain active duty.
65. Equipment unreturned: BP-09 custody discrepancy.
66. Task references invalid location: resolve canonical ID or reject.
67. Map versions conflict: BP-02 canonical version prevails.
68. Public event cancelled/relocated: authorised update; preserve prior assignment.
69. Interagency request lacks authority/acceptance: queue or reject.
70. Off-map supplier reference: external context only; no patrol expansion.
71. New person would raise population above the former 10,000 threshold: BP-03 still admits the valid person and reconciles the ledger.
72. Police staffing counted separately: prevent population double count.
73. Patrol consumes stock: BP-09 movement; no negative stock.
74. Task requests absent resource: unavailable and escalated.
75. Handover recipient rejects: current authorised holder retains responsibility.
76. Unauthorised status override: reject and audit.
77. Location confidence low: approximate/unknown, no false precision.
78. Sensitive unrelated information: restrict/minimise dissemination while preserving source.
79. Report alleges officer misconduct: preserve source and refer BP-31; no adjudication.
80. Later review finds decision mistaken: preserve contemporaneous basis and append review.
81. Activity crosses beat boundary: record actual route without duplicate activity.
82. Task cancelled after travel: record cancellation; movement remains.
83. Fuel/charge insufficient: BP-09 readiness update.
84. Specialist capability absent: request specialist; no task-label capability grant.
85. Contact creates non-crime incident: BP-12/BP-13 distinguish it.
86. Call later false/unfounded: preserve call and later outcome.
87. Observation outside assigned beat: record location/reason; no teleport barrier.
88. Urgent task interrupts patrol: preserve lost coverage and rationale.
89. Briefing contains error: preserve source and correction; knowledge changes on receipt.
90. Restricted facility: verify access; no bypass of BP-04/BP-42.
91. Immediate hazard: protective action within authority and auditable referral.
92. Duty restriction changes mid-shift: re-evaluate active task and eligibility.
93. Route crosses private/inaccessible land: reject/recalculate.
94. Task closed with unresolved safety issue: block or require authorised exception.
95. Unsupported conclusion in report: retain as opinion, not fact.
96. Multi-unit task: explicit assignments and shared command.
97. Temporary beat detachment: record authority/time/coverage impact.
98. Approved plan changes: new version and authoriser/reason.
99. Actual presence unknown: do not mark area covered.
100. Person already registered: reuse stable person ID.
101. Materially relevant person: BP-03 permanent promotion; BP-10 references persistent identity.
102. Unverified allegation about business: attribute source; do not alter BP-04 facts.
103. Unsafe stop location: record repositioning and original location.
104. Contact interrupted by urgent task: preserve partial contact and handover.
105. Ambiguous radio message: record uncertainty and clarify.
106. Delayed supervisor instruction: preserve sent/received times.
107. Utility/weather hazard: consume BP-35 state at correct place/time.
108. Player action blocked by equipment/authority/time: explain reason.
109. Metric used to rank officers without context: disclose limitations/prevent unsupported conclusion.
110. Resource changes during task: update feasibility without rewriting task start.
111. Incident location changes after dispatch: preserve old/new and recalculate.
112. Training overlaps patrol: distinguish exercise from operational coverage.
113. Task lacks end condition: retain open and request direction; no auto-close.
114. Unresolved person/property handoff: task/handoff remains open.
115. Case team requests attendance: verify authority, scope and information boundary.
116. Map contradicts text: canonical event/text prevails; log rendering defect.
117. Clock correction: BP-37 owns; preserve original ordering/audit.
118. Incorrect visibility label: audited correction and access history.
119. Historical task references disposed asset: reference remains resolvable.
120. Vehicle/person/location status is stale: mark unknown/stale, not available/current.
121. Task requests multiple resources with one unavailable: partial fulfilment and unmet need visible.
122. Patrol vehicle is shared between shifts: custody and handover explicit.
123. Officer is suspended while on scene: safe relief/transfer and access restrictions.
124. Task is reassigned mid-action: preserve outgoing work and recipient acknowledgement.
125. Officer is sent to a location outside city canon: reject as playable destination.
126. A simulated caller is also an existing resident: reuse person identity and count once.
127. Patrol contact is later linked to a case: preserve source contact and create reference, not duplicate record.
128. NPC reports a fact they could not know: reject or flag knowledge-provenance violation.
129. A patrol route estimate crosses a blocked bridge/road: route engine recalculates or reports no feasible route.
130. A field action has no authority reference where one is required: block completion or mark exception pending review.

## 21. Cross-system effects

- BP-02 owns canonical spatial IDs, roads, access and geometry; BP-10 never authors a competing map.
- BP-05/BP-30 own orders, authority, policy, escalation and command precedence.
- BP-06/BP-07/BP-08/BP-32/BP-33 own identity, career, assignment, qualification and attendance separately.
- BP-09 owns vehicle/equipment/facility availability; BP-10 requests/consumes and reports usage.
- BP-11 owns intake/CAD/radio/dispatch; BP-10 returns acceptance, movement, arrival, updates and clear status.
- BP-12 owns incident priority, command and multi-agency coordination; patrol sends observations/actions and receives instructions.
- BP-13/BP-14 own taxonomy and occurrence generation; patrol discovers/reports, not offence elements.
- BP-15/BP-16 own case/investigation objectives; patrol preserves material and executes authorised tasks.
- BP-17/BP-18/BP-19 own person roles and formal interviews; patrol contact is a source record.
- BP-20/BP-21 own surveillance/intelligence rules; ordinary observation does not bypass them.
- BP-22/BP-23/BP-24 own scene, exhibit and forensic continuity.
- BP-25/BP-26 own arrest/search authority and custody.
- BP-31 consumes immutable source records for complaints/conduct.
- BP-35/BP-36/BP-37 own causality, social context and time; pause freezes all time-dependent activity.
- BP-38/BP-39 own records and persistence.
- BP-40/BP-41 present authorised views/notifications.
- BP-42 enforces security/hidden-truth boundaries; BP-43 tests; BP-44 controls configuration changes.

## 22. Acceptance tests and evidence

All tests use fictional fixtures and controlled simulation time. Evidence includes fixture IDs, policy/config version, source events, expected/actual state, actor, effective time, provenance and reproducible result.

| ID | Scenario | Required result |
|---|---|---|
| PAT-001 | Start with valid attendance/assignment/capability | Correct activity, officer, unit, time and location |
| PAT-002 | Rostered officer absent | No patrol start |
| PAT-003 | Stale assignment | Block pending authoritative resolution |
| PAT-004 | Approved plan never executed | Planned/actual distinct |
| PAT-005 | Amend patrol plan | Version, authority and history preserved |
| PAT-006 | Route uses canonical roads | Segments resolve to BP-02 |
| PAT-007 | Closed/inaccessible route | Reject/recalculate; no teleport |
| PAT-008 | Travel with congestion/weather | Plausible constraints applied |
| PAT-009 | Planned versus actual route | Deviation/source retained |
| PAT-010 | Checkpoint reached | Time/location/method recorded |
| PAT-011 | Checkpoint missed | Exception, not automatic misconduct |
| PAT-012 | No confirmed patrol presence | Area not marked covered |
| PAT-013 | Directed patrol | Purpose, authority, area and time |
| PAT-014 | Patrol visibility effect | Bounded probability, no guarantee |
| PAT-015 | Receive dispatch task | Acceptance and chronology recorded |
| PAT-016 | Duplicate dispatch | Idempotent; no duplicate execution |
| PAT-017 | Unit already committed | Conflict and authorised resolution |
| PAT-018 | Priority changes en route | Old/new source/time preserved |
| PAT-019 | Unit departs | Departure distinct from dispatch/acceptance |
| PAT-020 | At address, not access point | Arrival discrepancy retained |
| PAT-021 | Cancel after movement | Cancellation and movement preserved |
| PAT-022 | Self-initiate task | Trigger, purpose, authority, notification |
| PAT-023 | Self-initiate outside authority | Block/escalate |
| PAT-024 | Public assistance contact | Request, action, refusal/consent and outcome |
| PAT-025 | Anonymous person | No invented identity |
| PAT-026 | Voluntary contact refusal | No implied detention |
| PAT-027 | Suspicious circumstance | Observable basis, no guilt inference |
| PAT-028 | Conflicting observations | Both accounts retained |
| PAT-029 | Limited negative observation | Limits preserved |
| PAT-030 | Unverified identity | Claim/check remain distinct |
| PAT-031 | Uncertain registration | Observation and check separate |
| PAT-032 | Unsafe traffic stop | Reposition and chronology retained |
| PAT-033 | Roadside collision | BP-12 handoff and traffic status |
| PAT-034 | Specialist task | Capability checked; no fabrication |
| PAT-035 | Request assistance | Request/acknowledgement/dispatch/arrival distinct |
| PAT-036 | No assistance available | Constraint; no invented responder |
| PAT-037 | Assistance not acknowledged | Unconfirmed and escalation |
| PAT-038 | Stale officer status | Unknown/last confirmed, not available |
| PAT-039 | Officer distress | Assistance workflow and audit |
| PAT-040 | Communications outage | No false delivery; fallback recorded |
| PAT-041 | Missing qualification | Restricted task blocked |
| PAT-042 | Qualification suspended mid-task | Eligibility rechecked and handover |
| PAT-043 | Vehicle unserviceable | BP-09 readiness consumed |
| PAT-044 | Patrol consumes stock | BP-09 movement; no negative stock |
| PAT-045 | Missing equipment | Request unavailable |
| PAT-046 | Initial scene protection | BP-22 handoff; no duplicate scene |
| PAT-047 | Possible evidence | Observation; exhibit only via BP-23 |
| PAT-048 | Scene handover unacknowledged | Responsibility open/visible |
| PAT-049 | Arrest | BP-25 formal record; patrol timeline |
| PAT-050 | Custody transfer | BP-26 acknowledgement required |
| PAT-051 | Formal interview starts | BP-19 owns interview; contact retained |
| PAT-052 | Intelligence report | BP-21 source attribution; no conflation |
| PAT-053 | Surveillance task | BP-20 authorisation/ownership |
| PAT-054 | Case referral | Recipient acknowledgement and source refs |
| PAT-055 | Partial completion | Outstanding actions retained |
| PAT-056 | End shift with active task | Handover/extension/escalation |
| PAT-057 | Equipment not returned | BP-09 discrepancy |
| PAT-058 | Handover to incoming unit | Parties/time/content/acknowledgement |
| PAT-059 | Briefing received after event | Knowledge begins on receipt |
| PAT-060 | NPC chooses field action | Available knowledge/authority/resources only |
| PAT-061 | Player consequential choice | No execution without input |
| PAT-062 | Player asks unavailable action | Explain constraint; no substitute |
| PAT-063 | Unauthorised lookup | Deny and audit |
| PAT-064 | Hidden culprit exists internally | No player disclosure absent exact bingo |
| PAT-065 | Materially connected person | BP-03 permanent promotion/reference |
| PAT-066 | Population above former 10,000 threshold | Valid new person admitted; canonical identity and ledger reconciled |
| PAT-067 | Player exits | All patrol time/activity freezes |
| PAT-068 | Player resumes | No hidden elapsed time |
| PAT-069 | Duplicate event replay | Idempotent |
| PAT-070 | Out-of-order events | Deterministic reconciliation/provenance |
| PAT-071 | Engine replay | Same authoritative state when deterministic |
| PAT-072 | Report amended | Original and amendment retained |
| PAT-073 | Late report | Actual time; no backdating |
| PAT-074 | Conduct complaint | BP-31 source; no BP-10 adjudication |
| PAT-075 | Performance metric | Definition/context/limitations |
| PAT-076 | Map contradicts text | Canonical record prevails |
| PAT-077 | Low location confidence | Approximate/unknown, no false precision |
| PAT-078 | Multi-unit task | Assignments/command/chronology explicit |
| PAT-079 | Beat detachment | Authority/time/coverage impact |
| PAT-080 | Utility/weather disruption | BP-35 correct place/time |
| PAT-081 | Unauthorised interagency request | Queue/reject |
| PAT-082 | Valid person admitted above former 10,000 threshold | BP-03 validates identity/lifecycle and reconciles; no population ceiling applies |
| PAT-083 | Police headcount duplicated | Population reconciliation |
| PAT-084 | Invalid location | Resolve canonical ID or reject |
| PAT-085 | Duty restriction mid-shift | Re-evaluate task/eligibility |
| PAT-086 | Unverified claim in assessment | Attributed and unverified |
| PAT-087 | Later review finds error | Original basis preserved |
| PAT-088 | Handover rejected | Current owner retains responsibility |
| PAT-089 | Historical disposed vehicle | Reference remains resolvable |
| PAT-090 | Full task lifecycle | Auditable and reproducible |

## 23. Non-functional requirements

- Temporal integrity: one authoritative clock; distinct dispatch, acceptance, departure, arrival, action and report times.
- Spatial integrity: canonical geography and route constraints; no teleportation or external playable territory.
- Operational truthfulness: planned, assigned, dispatched, accepted, underway, arrived and completed are distinct.
- Epistemic integrity: source, observation, allegation, inference, intelligence, evidence and finding remain separate.
- Player agency: consequential player actions require explicit choice.
- NPC realism: knowledge, authority, capability, workload and resources bound behaviour.
- Population integrity: all persons counted once under BP-03; uncapped population, with all people counted once including police.
- Resource integrity: BP-09 controls actual vehicles, equipment, stock and facilities.
- Auditability: decisions, status changes, overrides, handovers and amendments have actor/time/reason.
- Replay safety: duplicate events do not duplicate tasks, movement, reports or stock consumption.
- Performance: relevance-based processing cannot erase records, break causality or downgrade permanently promoted persons.
- Storage efficiency: shared catalogues and stable references; do not duplicate personnel, person, property, road, vehicle, finance, evidence or case masters.
- Security: purpose-limited access; protected person/case data not exposed in general patrol views.
- Resilience: delayed messages/service failures are durable, visible and recoverable.
- Explainability: show why a task cannot start, route is delayed or unit unavailable.

## 24. Source traceability

Primary source mappings:
- S02 geography/spatial reference: canonical operational locations, roads, boundaries and optional maps.
- S17 roads/transport/mobility: route feasibility, movement and response constraints.
- S19 environment/weather/hazards: time/location-valid effects on visibility, travel and safety.
- S22 emergency services/civil protection: multi-agency handoffs and chronology.
- S23 police governance/structure: mandate, command and authority.
- S25 rosters/staffing/deployment: actual attendance, staffing and task compatibility.
- S27 911/CAD/dispatch: task intake and auditable status transitions.
- S28 patrol/response/field operations: patrol presence, proactive activity, response, contact, traffic and field decisions.
- S29 incident/crime taxonomy/generation: occurrence/report/allegation/offence distinctions.
- S30 case management/investigative command: task and case handoffs.
- S32 scene/evidence collection: scene preservation and evidence referrals.
- S35 intelligence/analysis: source and confidence separation.
- S37 arrest/search/warrants/custody: formal authority and custody interfaces.
- S41 time/calendar/schedules: canonical time and pause.
- S42 simulation engine/causality: coherent world activity.
- S45 maps/diagrams/visual evidence: optional visuals derived from canonical data.
- S48 security/permissions: least privilege, secrets and hidden-truth boundary.
- S51 operations/observability: health, errors and recovery.

The unchanged source JSON remains authoritative for original wording. The 52-to-44 crosswalk maps every source requirement/test. A mapping is not complete design: BP-10 must incorporate applicable requirements or explicitly identify the authoritative owner/interface.

## 25. Operational policy decisions — resolved

All 25 decisions previously listed here are resolved in [BP10-POLICY-BASELINE.md](BP10-POLICY-BASELINE.md), version SW-BP10-OPERATIONAL-POLICY-V1. The baseline assigns each decision to BP10 or its authoritative owning division. It adopts canonical BP02 geography, BP08 staffing/modes, BP33 attendance/fatigue, BP11 dispatch authority, BP30 interagency approval, BP38 retention and BP41 metric ownership. It also adopts text-only operation with no audio/video/body-worn capture, deterministic in-game route costs, independent review of every submitted field report, and fail-closed behaviour for missing evidence or authority.

No permanent beat count, staffing quota, fleet quantity, response-time guarantee, legal threshold or unsupported access mapping is invented. Where a numeric threshold belongs to another division, it remains an explicit owner-managed versioned setting rather than an implicit BP10 constant.

## 26. Completion criteria

BP10 design decisions are resolved. Implementation completion is separate: the original source requirements must map to an owner and tested interface; BP08/BP09/BP11/BP12/BP15/BP16/BP19–BP26/BP30/BP31/BP35/BP37/BP38/BP41/BP42 boundaries must be enforced; authority/time/spatial/population/hidden-truth/player-agency invariants must pass; and PAT-001–PAT-090 must have explicit evidence and final acceptance. User approval for implementation decisions has been provided in the current instruction to complete BP10 autonomously.

Implementation, testing and verification remain separate. This specification authorises no production Neon schema change, migration, seed, import, bulk records or database write.


## 19. Initial implementation status — field activity vertical slice (2026-11-29)

Proposal `0073_bp10_field_activity_lifecycle.sql` introduces the first BP10 persistent operational record: a field activity attached to an existing active BP08 deployment. It records departure (`en_route`), arrival (`on_scene`) and completion, with immutable event history, actor/source/authority provenance, simulation-tick checks and idempotent commands. It does not create or amend a BP08 deployment, personnel assignment, resource, road route or incident master record.

For incident deployments, a successful BP10 arrival writes `UNIT_ARRIVED` into BP12 in the same PostgreSQL transaction, carrying the BP08 deployment, unit and BP10 field-activity references. If the BP12 mirror fails, the BP10 arrival transaction rolls back. BP12 remains the incident chronology; BP10 remains the field-activity record; BP08 remains the deployment authority.

**Boundary:** this is an initial field-task execution slice, not completion of BP10 patrol. It does not yet implement beat/coverage planning, route calculation or movement telemetry, public contacts/observations, traffic activity, assistance/distress, shift activation/handover, full field-task intake, NPC patrol behaviour, or BP42-protected read APIs. The SQL command functions are restricted to the trusted game command role; the initial recipient-authorised Python command/read adapters and current field-activity read model are implemented; full patrol execution remains follow-on work.

**Verification:** disposable PostgreSQL acceptance is registered in `tests/pkg001/bp10_field_activity_acceptance.sql` and `.github/workflows/pkg001-disposable-postgres.yml`. The acceptance checks departure/arrival/completion, idempotent replay, conflicting arrival replay rejection, and the BP12 arrival provenance mirror. The BP10 disposable PostgreSQL acceptance step passed in [workflow 46313202193](https://github.com/Joshuaogri/saltwater/actions/runs/46313202193); the Python authorisation-adapter regression passed in [46313202198](https://github.com/Joshuaogri/saltwater/actions/runs/46313202198); the complete disposable PostgreSQL workflow continues through later BP04/NPC-dispatch checks. Proposal is source-only; production Neon remains unchanged.


## 12. Initial field activity and authorised read interface

The initial persistent field-activity lifecycle is implemented in proposal `0073`: a BP08 deployment can begin a BP10 activity, record actual arrival and complete the field activity, with immutable event history and an atomic BP12 `UNIT_ARRIVED` mirror for incident deployments. Proposal `0074` adds a bounded current-activity read function. Direct table reads remain revoked from game roles; the read function exposes active `en_route` and `on_scene` activity only, joined to BP08 deployment/unit identity. The Python read port validates row shape and identity, and its BP42 wrapper requires officer-level access and independently authorises each field.

`PostgresDispatchBoard.snapshot()` can now include the authorised BP10 field-activity projection when the reader is supplied by the application composition root; its regression test covers the board integration. The BP10 lifecycle acceptance step passed in disposable PostgreSQL workflow [46313202193](https://github.com/Joshuaogri/saltwater/actions/runs/46313202193), while the full workflow was still running later BP04/NPC checks at the time of the latest poll. The new read-model Python and SQL acceptance checks are registered but have not yet reported results. BP10 remains PARTIAL; the read model is not yet connected to the BP11 board, and patrol planning, routes/movement, contacts/observations, traffic, assistance, handover and NPC patrol remain outstanding. Production Neon remains unchanged.


## 13. Officer dispatcher composition

`create_postgres_dispatcher_application(...)` in `runtime/application.py` now composes the BP42-authorised BP10 current-activity reader, BP11 read-only dispatch board, BP08 deployment port, BP11 lifecycle service and officer dispatcher console. The console renders current field activities with unit, status and activity type. The credential is supplied by trusted host context and is not sourced from player/model command text. Regression tests cover composition and rendering. This wires the initial field-activity vertical slice into the officer interface; it does not complete patrol operations.

## Integrated acceptance correction — NPC dispatch (2026-11-30)

PKG-001 run [46406099312](https://github.com/Joshuaogri/saltwater/actions/runs/46406099312) passed the BP05 selection/succession/structure steps and BP10 lifecycle plus authorised-read acceptance steps, but ultimately failed in the later NPC-dispatch integration test; the final database smoke step was skipped. The failure was specific: the NPC workforce loader included two disposable `SWP-TEST-*` personnel while the test's canonical eligible-personnel count excluded them. The loader was corrected on `main` in commit [`1231192`](https://github.com/Joshuaogri/saltwater/commit/1231192f9ec5fa68b9b662a003d1f14c57c22b2f) to exclude that reserved disposable-test namespace. A fresh integrated run is required before this correction can be called verified. Production Neon remains unchanged.


## Accepted field-activity handover (0143)

BP10 now records a two-sided handover when an on-scene field activity is accepted by a crew member of a distinct active BP11 receiving deployment. The source and receiving deployments must be active, belong to the same non-null task reference and deployment type, and have separate active crew members who release and accept responsibility. The handover records the shared scene location, both deployment references, both actor references, effective tick and immutable event provenance. The outgoing field activity closes with status `handed_over`; neither BP11 deployment status nor BP08 roster assignment nor BP33 attendance is changed. Handover acceptance is idempotent and command-role-only. The disposable PostgreSQL acceptance test checks the schema, principal gates and grants; runtime SQL acceptance remains pending until that workflow passes.

## 20. Implementation increment — controlled terminal outcomes (2026-12-05)

Proposal `0175_bp10_field_activity_terminal_outcomes.sql` adds a controlled terminal command for an active field activity to be marked `cancelled` or `unable`. It requires a valid running/player-present BP37 runtime, a non-regressing effective tick, an actor who remains assigned and eligible in the linked BP08 deployment, a reason, source provenance and an idempotency key. The command writes a simulation event and append-only BP10 activity event, and preserves the terminal actor/source/idempotency reference on the activity.

The command is limited to an activity currently `en_route` or `on_scene`. A repeated identical request returns the original terminal event; a conflicting terminal request is rejected. It does not close or modify the BP08 deployment, BP11 dispatch task, or BP12 incident. Handover/recipient acknowledgement, pause/resume, patrol coverage, movement/route calculation, contacts/observations, traffic, assistance/distress and NPC patrol execution remain separate implementation work.

**Status:** proposal-only; not applied to Neon; not tested. Full BP10 acceptance remains deferred under the implementation-first strategy.

## 21. Implementation increment — explicit field-activity handover (2026-12-05)

Proposal `0176_bp10_field_activity_handover.sql` adds a formal offer/resolve workflow. An active field activity can be offered to a named officer in a separate active BP08 deployment. The offering officer and receiving officer are checked against effective deployment membership and active/probationary service at the effective tick. Offers and resolutions require a running, player-present BP37 runtime, non-regressing chronology, source provenance, reason and idempotency identifiers.

The recipient alone may accept or decline; only the offering officer may withdraw. Acceptance is blocked if the receiving deployment already has an open field activity. **Responsibility remains with the outgoing activity while the offer is pending, declined or withdrawn.** Only acceptance marks the outgoing activity `handed_over` and appends the corresponding activity event. The handover ledger separately preserves the offer and decision history. The proposal does not alter BP08 deployment membership, BP11 dispatch ownership or BP12 incident lifecycle.

**Status:** proposal-only; not applied to Neon; not tested. Full BP10 acceptance remains deferred. Recipient continuation, handover bundle completeness, concurrent task changes and all remaining patrol/contact/coverage workflows require later integration review.

## 22. Implementation increment — pause and resume field activity (2026-12-05)

Proposal `0177_bp10_field_activity_pause_resume.sql` adds a pause ledger and controlled pause/resume commands. A pause preserves whether the activity was `en_route` or `on_scene`; resumption restores that exact phase. Both operations require a running, player-present BP37 runtime, non-regressing effective time, an active linked BP08 deployment, and an eligible officer assigned to its crew. Each operation records a simulation event, provenance, reason, idempotency key and immutable pause-history event.

A paused activity is neither completed nor cancelled, and its BP08 deployment remains active. Existing arrival/completion/terminal/handover commands cannot proceed while the activity is paused because they require their normal active phase; resume is required first. The pause ledger permits only one unresolved pause per activity.

**Status:** proposal-only; not applied to Neon; not tested. Integration review must verify constraint replacement against the deployed schema, deployment/member concurrency, handover interaction, and pause-duration treatment in patrol coverage and activity reporting. Full BP10 acceptance remains deferred.

## 23. Implementation increment — operational beats and coverage plans (2026-12-05)

Proposal `0178_bp10_patrol_beats_and_coverage_plans.sql` adds:
- A BP10 operational beat register referencing canonical BP02 area and boundary-version identifiers; it stores no replacement geometry.
- Deployment-linked, versioned coverage plans with ordered beat targets, intended presence minutes, checkpoints, objectives, assumptions, constraints and explicitly recorded uncovered areas.
- Controlled beat registration, draft-plan creation and plan activation commands, with BP37 running/player-present chronology, active BP08 deployment checks, provenance, idempotency and append-only plan events.

A plan is a target, not evidence of execution or actual police presence. BP08 remains authoritative for unit remit and deployment; BP02 remains authoritative for geography; BP09 readiness and actual staffing remain constraints. No beat catalogue or fictional geography has been seeded by this proposal.

**Status:** proposal-only; not applied to Neon; not tested. Deferred integration review must validate BP02 reference formats and boundary-version existence, BP08 deployment/remit compatibility, BP30 approval authority, BP09 capability constraints, target-minute aggregation and active-plan supersession. The current increment does not calculate actual coverage, route feasibility, staffing sufficiency or uncovered-area truth automatically.


### BP09 vehicle-readiness consumer for mobile patrol
Proposal 0186 adds a narrow BP10 consumer of the canonical BP09 `vehicle_dispatch_readiness` projection. At mobile-patrol start and arrival, at least one vehicle must be reserved to the linked BP08 deployment and currently report `resource_eligible`. No generic vehicle requirement is imposed on foot patrol, general patrol or other activity types. The projection is evaluated at command time; the effective tick remains event chronology and is not treated as a forecast. BP09 remains owner of fleet condition/readiness; BP10 remains owner of patrol activity. Proposal-only, unapplied to Neon and untested.


### BP10 current-status freshness for dispatch consumption
The existing BP10 current-activity read model and BP42-authorised reader are already composed into the BP11 dispatch board; no duplicate reader or SQL projection is required. The BP11 dispatcher console now compares each active activity's status-effective tick (departure tick while `en_route`, arrival tick while `on_scene`) with the authoritative BP37 simulation tick supplied by the existing deployment port. It presents the resulting age in simulation ticks and rejects malformed or future-dated chronology. No fixed stale threshold is invented; BP11's configured policy can later decide when an age warrants a stale/uncertain warning. Lightweight regression cases were added but not run under the implementation-first strategy. No database changes.


## 27. Implementation increment — route execution, NPC patrol decisions and verified coverage (2026-12-06)

The following BP10 implementation has been added on `main` without changing production Neon:

- **Canonical route planning:** `runtime/bp10_patrol_routing.py` builds a directed graph from BP02's versioned road segments and calculates deterministic least-cost routes. Closed segments are excluded; mode access, congestion and weather factors affect travel ticks. Equal-cost paths resolve deterministically. A route is rejected when no feasible path exists.
- **Sequential movement:** route progress exposes one next leg at a time, validates the current node and completed-edge count, and calculates the leg's arrival tick. `PostgresPatrolRouteExecutor` records each leg through the existing authorised BP10 movement service with a stable route/graph/leg idempotency key. The officer console and application composition expose this executor. A failed movement write does not advance route progress.
- **NPC patrol decisions:** `runtime/bp10_npc_patrol.py` selects only feasible opportunities for present, qualified, available and resource-ready officers. Workload and existing commitments constrain selection. Demand and coverage influence the score only when their source references are within the NPC's known-information set.
- **NPC patrol scheduling interface:** `runtime/bp10_npc_patrol_scheduler.py` registers a recurring BP37 police schedule. It reads a trusted tick-specific snapshot and delegates an approved decision to an injected durable BP10 activity executor using a deterministic idempotency key. It never changes deployments directly.
- **Verified coverage measurement:** proposal `0192_bp10_patrol_coverage_evidence.sql` adds a bounded read-only measure of distinct planned checkpoints actually reached, missed checkpoints, distinct field activities and first/last verified ticks. The measure reports checkpoint coverage percentage separately from planned presence minutes. No patrol minutes are inferred from a checkpoint alone.
- **Authorised reader integration:** the coverage evidence projection is exposed through the BP42-authorised BP10 operations reader and officer console. Raw checkpoint tables remain inaccessible to game roles.

### Verification evidence

- Disposable PostgreSQL run [47634224839](https://github.com/Joshuaogri/saltwater/actions/runs/47634224839): **PASS**. This run applied and accepted the BP10 lifecycle, coverage-plan, contact/traffic/checkpoint, and verified-coverage SQL chain in disposable PostgreSQL.
- Fast-feedback run [47634224844](https://github.com/Joshuaogri/saltwater/actions/runs/47634224844): **PASS** for the route planner, NPC decision engine and coverage reader.
- Latest fast-feedback run [47634945420](https://github.com/Joshuaogri/saltwater/actions/runs/47634945420): **all 7 jobs PASS**, including compilation, runtime orchestration, patrol operations, sequential route execution and NPC patrol scheduler regressions.

### Operating decisions

- BP02 remains the sole owner of road geometry and network identity. BP10 stores only route/movement references and execution evidence.
- Travel-time factors are explicit simulation configuration inputs. The route planner does not claim real-world traffic or calibrated travel times.
- A route must start at the current authoritative location reference. No implicit teleport or guessed access-point-to-road-node mapping is permitted.
- Actual coverage is evidenced by recorded checkpoint completion. Target minutes are planning intent, not proof of presence.
- NPC patrol initiative is limited by current knowledge, qualification, attendance, unit availability, resource readiness, workload and active commitments. The scheduled executor must use the existing BP10 command boundary.
- Handover transfers responsibility only after the designated recipient accepts. BP08 remains authoritative for deployment and membership; BP33 remains authoritative for attendance/leave; BP11 remains authoritative for assistance dispatch.

### Final acceptance reconciliation (2026-12-06)

The route-provider integration, concrete NPC scheduler reader/executor, evidence-gated access connector, field-report lifecycle and cross-division outbox are implemented and composed. The accepted BP02 graph and versioned BP10 travel policy are invoked by the NPC beat-feasibility reader; unresolved access points fail closed.

No access-point mapping rows are inserted because the operational geography package contains no reviewed physical-entry plus legal-access approval pair. This is the correct safe state, not an invitation to infer mappings from geometry. Direct canonical BP02 road-node locations remain routable; an access-point endpoint becomes routable only after an authorised evidence-backed connector is recorded.

The stateful BP10 field-activity acceptance creates distinct active outgoing and incoming deployments with separate NPC crew members, exercises the Director-managed offer/accept handover, verifies a rejected handover preserves outgoing responsibility, and exercises patrol coverage/checkpoint variance. The field-report acceptance exercises submission, idempotent replay, independent review, return, amendment, acceptance and immutable history. These tests run in the disposable PostgreSQL workflow before the consolidated schema gate.

The PAT matrix records 34 `BP10_PASS` scenarios and 56 `BP10_INTERFACE_PASS` scenarios. An interface pass certifies only BP10's side of the boundary; it does not certify the receiving division's downstream records or acknowledgements. All 90 IDs, source descriptions, owners and evidence paths are structurally reconciled.

Disposable PostgreSQL run [47660113216](https://github.com/Joshuaogri/saltwater/actions/runs/47660113216) passed all 72 executed steps, including the stateful BP10 activity/handover/coverage acceptance and final consolidated BP10 SQL gate. The PAT structural regression was corrected after a later run exposed stale test expectations; the corrected fast-feedback run is the final gate for the matrix change.

**Production Neon remains untouched.** No production migration, seed, import, or operational mapping was written.


## 28. Evidence-gated access connector and PAT ownership reconciliation (2026-12-06)

Proposal 0193 and runtime module runtime/bp10_access_node_connector.py add an explicit BP10 resolver from a BP02 access-point source identity to a BP02 road-node source identity. The database function accepts a mapping only when its geography release is the canonical operational release, the access point and road node both exist in BP02, the mapping is approved, physical access is verified, legal access is authorised, and the mapping is effective at the requested simulation tick. Missing, ambiguous, stale, rejected, unverified or conflicting mappings fail closed. The resolver is composed into the dispatcher application and has focused runtime and disposable-SQL acceptance tests.

This does not convert BP04 geometric candidates into access rights. Proposal 0017 candidates remain unreviewed and cannot populate the approved connector table automatically. Approved connector records must be created only from explicit reviewed evidence. Proposal 0193 is applied by the disposable PostgreSQL validation workflow and, after isolated validation, to the separate Neon game-runtime branch. The Neon default production branch remains untouched.

The complete PAT-001–PAT-090 scenario ownership register and evidence mapping now lives in BP-10-PAT-TRACEABILITY.md. It separates BP10-owned patrol behaviour from BP01–BP09/BP11–BP44 interface ownership and records the consolidated acceptance gate. It is a reconciliation register, not a pass declaration.

**Disposition:** the BP02 graph/travel-policy provider is composed into NPC route feasibility; access-point mapping registration is evidence-gated and correctly has no rows where no approved source evidence exists; stateful shift handover, coverage variance and field-report/review acceptance are exercised by the disposable PostgreSQL workflow. Final division status is governed by the successful consolidated SQL and corrected fast-feedback gates, not by the existence of unsupported access mappings.


### Neon game-runtime connector installation (2026-12-12)

The game-runtime branch `br-small-frog-bdu9xqr9` now has the scheduler/event-dispatch prerequisites (0045/0046), the BP30 authority-record contract (0067), and the BP10 access-node connector (0193). The connector's immutable trigger is self-contained, so it does not require installing the wider BP10 field-activity subsystem solely for that trigger. The focused SQL acceptance passed on the game-runtime branch. A disposable branch also passed a positive registration, event-work creation and exact resolver lookup using clearly labelled test-only BP30 fixtures.

The runtime branch contains 2,948 BP02 access-point records and 367 canonical road nodes. All 2,948 access-point records are still explicitly marked as unreviewed building-boundary or relocated-boundary candidates, with `UNREVIEWED_PROXIMITY_ONLY_NOT_A_CONFIRMED_ROUTE`; the connector table therefore correctly contains zero approved rows. A live resolver request for one such access point fails closed. No mapping, physical-entry verification, legal-access approval or evidence was fabricated. Direct canonical BP02 road-node navigation remains available; access-point endpoints become routable only after genuine reviewed evidence and BP30 authority are recorded.

The Neon default production branch `br-still-cloud-bdvaw8u4` was not modified. No BP02 data was re-uploaded. The existing `sw_ops.schema_migration` ledger on the runtime branch remains a sparse historical ledger (versions 1, 2, 40–44 and 102); its pre-existing gaps and the 0102 naming discrepancy were not silently rewritten as part of this connector installation.


## 29. Concrete NPC patrol runtime integration (2026-12-06)

Runtime module runtime/bp10_npc_patrol_postgres.py now provides the concrete scheduled input reader and durable activity executor. The reader derives an eligible NPC from effective BP08 deployment membership and assignment, BP33 verified attendance, active NPC career/service identity, BP08 dispatch/qualification readiness, BP09 unit resource readiness and the requested BP37 tick. Player-bound identities are excluded. It reads the active BP10 coverage plan and offers only beats for which the route-feasibility check succeeds.

The reader also checks the selected officer's own current, verified qualification for the unit's patrol capability; aggregate unit qualification readiness alone is not treated as proof that every member is qualified. The executor re-reads the authoritative eligibility snapshot in the same database transaction as the BP10 start_field_activity writer, uses the selected NPC person identity, and derives a deterministic activity UUID from the schedule idempotency key. It does not use player credentials. Application composition exposes register_authoritative_npc_patrol_schedule; this wraps route checks through the BP02 node/access resolver before passing canonical road-node references to the route planner/provider. A disposable-PostgreSQL integration test executes the real reader query against the migrated BP08/BP09/BP32/BP33/BP37 schema and confirms that read-only route rejection creates no field activity.

Focused database-free tests cover eligibility inputs, route rejection, no-candidate behaviour, durable writer identity/idempotency and changed-readiness rejection. Fast-feedback run 47637991605 passed all seven jobs; the follow-on canonical-node resolver regression run 47638048412 also passed all seven jobs. Disposable SQL acceptance for proposal 0193 passed its connector install and fail-closed test steps in run 47637924035; that overall run later failed in the separate persisted officer-session integration step, so no whole-workflow pass is claimed.

The route-feasibility boundary still requires the trusted host to supply the current BP02 graph snapshot and approved travel-policy inputs. No candidate connector mapping is inferred from BP04 geometric proximity. The game-runtime Neon branch now has the 0045 scheduler, 0046 event-dispatch, 0067 BP30 authority-record dependencies and the self-contained 0193 connector. Its live SQL acceptance passed; a positive registration/resolution cycle passed on an isolated branch. The default production branch was not modified.


## 30. Authoritative NPC routing, reports and PAT acceptance gate (2026-12-06)

The earlier sections 27–29 remaining lists are superseded by this implementation update.

### NPC patrol now uses the approved BP02 road graph

- runtime/bp10_patrol_route_policy.py adds PostgresBP02RoadGraphReader. It reads only the canonical gameplay-accepted BP02 operational release, checks the road-segment count against the release manifest, rejects mixed graph versions and builds the route payload from BP02 source records.
- BP10PatrolTravelPolicyProvider supplies versioned fictional simulation movement calibration. The current policy is SW-BP10-PATROL-TRAVEL-POLICY-V1: general patrol and public-order patrol use pedestrian movement (80 metres per simulation tick); traffic road policing uses motor-vehicle movement (500 metres per simulation tick). These are in-game tick costs, not civil-time conversions or real-world ETAs. Unknown unit types fail closed.
- The provider accepts tick-specific congestion, weather and closure factors only from an injected conditions reader. The default does not invent live traffic, weather or road closures. BP11/BP35 must supply authoritative dynamic conditions before those effects can be represented as current world facts.
- PostgresBP02PatrolRouteFeasibility resolves the deployment origin and each beat checkpoint through the evidence-gated BP02 access-node resolver, then plans every leg against the accepted BP02 graph. Missing or unverified access mappings, unknown unit modes, closed routes and disconnected paths reject the beat.
- PostgresNPCPatrolInputReader now passes the authoritative unit type into route feasibility and excludes paused as well as en-route/on-scene active commitments. The player application automatically registers the concrete NPC patrol reader and durable activity executor on the shared BP37 scheduler. The executor rechecks current NPC/deployment/readiness eligibility in the same transaction as the BP10 activity writer and uses NPC identity—not the player's credential.

### Access-point evidence rule

The connector can resolve approved BP02 access-point-to-road-node records. Its registration writer now requires a current BP30 governance decision, a matching active authority grant, an evidence reference, physical_access_state=verified_pass and legal_access_state=authorised. No mapping is fabricated from geometric proximity. BP02 access-point locators are not proof of a physical entrance or legal right of access. Until a reviewed source record proves both physical and legal access, the endpoint remains unresolved and patrol routing fails closed. Road-node-to-road-node patrol legs remain usable. No access-point rows were inserted because no reviewed approval/evidence pair was present in the operational package.

### Field reports and review

Proposal 0194_bp10_field_reports_and_review.sql adds append-only field report versions and independent review decisions. A report:
- can be submitted only after a terminal field-activity outcome and by the accountable activity officer;
- records the actual activity end tick separately from the current submission tick;
- uses deterministic idempotency and immutable versions;
- can be amended only after the previous version is returned by review;
- must be reviewed by a different active officer from the originating deployment;
- records accepted/returned outcomes as immutable events; and
- is exposed through the authorised field-activity service and officer console review.

The disposable field-activity acceptance now exercises report submission, exact replay, return, amended version, independent acceptance, history and append-only protection.

### Coverage variance

The coverage evidence projection now selects the latest checkpoint event per planned checkpoint using effective tick and a deterministic event-ID tie-break. It reports reached, missed and unverified checkpoint counts, the planned-minus-reached gap count, coverage percentage and gap percentage. Repeated or corrected checkpoint outcomes cannot double-count the same checkpoint. Planned presence minutes remain separate and never create evidence of actual patrol presence.

### Cross-division referral boundary

Proposal 0195_bp10_external_handoff_outbox.sql adds a durable, append-only, source-bounded referral outbox for BP15/BP16/BP19/BP20/BP21/BP22/BP23/BP25/BP26/BP30/BP31/BP35/BP41/BP42. BP10 can queue only a correctly typed referral referencing evidence already recorded against that field activity, using its accountable officer and original authority. The outbox does not create foreign-domain case, evidence, custody, conduct, environment or performance records. Requests remain queued until the owning division acknowledges them through its own implementation; BP10 never treats a queued referral as an accepted outcome. The authorised field-activity service and officer console expose the request and history.

### PAT-001–PAT-090 reconciliation

BP10-PAT-TRACEABILITY.md contains all 90 source scenarios, exact required outcomes, owner/interface assignments, evidence paths and explicit status. The matrix has 34 `BP10_PASS` rows and 56 `BP10_INTERFACE_PASS` rows. The latter certify only the BP10-side boundary; they do not assert that the receiving division has completed its downstream work or acknowledged a referral. The corrected structural regression enforces all 90 unique IDs, exact source-text matching, existing evidence files, and valid ownership semantics.

### Current verification

- The new BP02 route-policy unit tests cover accepted-release verification, manifest completeness, versioned unit modes, access-node resolution, closed/no-path rejection and tick-specific injected conditions.
- The NPC reader tests exercise the authoritative unit-type and per-officer qualification gates, deterministic durable activity identity, and fail-closed route selection; the disposable integration test executes the real reader query against PostgreSQL.
- Field report service/port tests cover authorised submission, review, history and typed PostgreSQL results.
- External handoff service/port tests cover owner-kind validation, source-reference bounds, durable queued state and history.
- Coverage reader tests enforce reached + missed + unverified = planned and planned-minus-reached gap consistency.
- The fast-feedback workflow passed all seven jobs on commit 5a542d9fc5a6a95a9ba077b208392b5845d492fd, including the 90-scenario structural reconciliation.
- Fast feedback passed all seven jobs on commit f9777f93502670667b6e9633942845527c6937e0.
- Disposable PostgreSQL run 47650876102 passed all 74 steps, including the consolidated BP10 gate, field-report lifecycle, coverage variance, evidence-gated access connector and external handoff outbox.
- The stateful BP10 activity acceptance exercises Director-managed handover between distinct active outgoing/incoming deployments and separate NPC crew members, including accepted and declined outcomes; the outgoing deployment retains responsibility on decline.
- Fast-feedback run [47661493487](https://github.com/Joshuaogri/saltwater/actions/runs/47661493487) passed all seven jobs, including compilation, patrol operations, runtime orchestration, personnel/security, resources, naming and crime/hidden-truth regression.
- Disposable PostgreSQL run [47661287459](https://github.com/Joshuaogri/saltwater/actions/runs/47661287459) passed all 72 executed steps; two conditional steps were skipped. The live NPC eligibility query and the consolidated BP10 SQL gate both passed.
- The stateful BP10 activity acceptance exercises Director-managed handover between distinct active outgoing/incoming deployments and separate NPC crew members, including accepted and declined outcomes; the outgoing deployment retains responsibility on decline.
- The final PAT matrix test confirms 90/90 unique source scenarios, exact source wording, valid owner/interface semantics and existing evidence paths: 34 BP10-owned passes and 56 BP10-side interface passes.

**BP10 IMPLEMENTATION COMPLETE.** The 56 interface passes certify BP10's own boundary only; they do not claim that receiving divisions' downstream work is complete. No access-point mapping was invented: the current operational package contains no reviewed physical-entry plus legal-access approval pair, so those specific endpoints correctly remain fail-closed. Direct canonical BP02 road-node routes remain usable. The Neon default production branch remains untouched; the separate game-runtime branch now has the BP10 connector mechanism, but no unreviewed access-point mapping has been approved or inserted.



### 2026-12-12 live runtime access-point evidence review

A read-only review of the game-runtime Neon branch confirms that the BP10 connector mechanism is installed, but there is still no source-backed access-point approval suitable for registration. The 2,948 BP02 access-point records break down as follows:

- 1,753 `UNREVIEWED_BUILDING_BOUNDARY_CANDIDATE` records with `UNREVIEWED_PROXIMITY_ONLY_NOT_A_CONFIRMED_ROUTE` road links;
- 1,191 `UNREVIEWED_RELOCATED_BUILDING_BOUNDARY_CANDIDATE` records with the same unreviewed road-link status;
- 4 additional building-boundary candidates classified as road-reserve-proximity connections, also unreviewed.

Across all 2,948 records, access type and candidate type remain unclassified/unknown, confidence is estimated, and access modes, control type, availability, accessibility and emergency-egress states are not assessed. Candidate distances range from 3.6 m to 667.4 m; proximity is not proof of a usable route, physical entrance, or legal right of access. The source references identify generated BP04 design records, not a verified field inspection or legal-access instrument.

This does not contradict BP04's earlier structural acceptance of stable, spatially located, effective-dated access locators or the five frontage geometry dispositions. Those checks establish data identity/spatial treatment; they do not establish that every candidate is a real entrance or that a vehicle/person may lawfully use it. The BP10 resolver therefore remains fail-closed and the live connector table remains empty until an actual review supplies the physical-entry evidence and BP30 authority pair. No access-point data or approval was written during this review.


### Automated access-point review and approval policy

The access-point review workflow is automated by default. It must process every BP02 access-point candidate against the same deterministic rule set and create an auditable outcome without requiring a person/NPC to inspect records that clearly satisfy every rule. Automatic approval is permitted only when all of the following are present and mutually consistent:

1. The access point is a canonical, current BP04 record with a valid parent building/premises and effective dates; it is not superseded, relocated-unreviewed, or merely a generated boundary candidate.
2. Physical access is positively verified by a traceable inspection or authoritative source record identifying the actual entrance/gate/loading point and its relationship to the property. A generated point, nearest-road distance, parcel boundary, or inferred frontage is not physical verification.
3. The connection to a canonical BP02 road node is supported by an actual traversable connection/entrance relationship, not straight-line proximity; endpoint and route topology must be valid in the accepted geography release.
4. Legal access is explicitly established for the relevant mode and purpose (public, authorised operational, or other scoped permission), with source, scope and effective dates. Property ownership, public-road adjacency, or a generic access-point label alone is insufficient.
5. There are no contradictory, expired, restricted, emergency-only, blocked, inaccessible-for-the-proposed-mode, or otherwise unresolved conditions.
6. A current BP30 standing delegation explicitly authorises the automated reviewer to approve this exact class of access connector, with bounded scope, permitted action, conditions, effective period and revocation/suspension checks. The automation must not create its own delegation or treat a missing grant as approval.

When every rule passes, the service records the evidence-backed review outcome and invokes the existing BP30-authorised connector registration path automatically. The immutable connector/event history retains the evidence references, rule-set version, decision/delegation reference, source record and effective tick. Repeated runs are idempotent. If any rule fails, is unknown, conflicts with another source, or lacks a current BP30 delegation, the record is automatically classified into a reason-coded exception queue for NPC Director review; it is not silently dropped and is never routed by proximity alone. NPC review may resolve an exception only by recording the missing authoritative evidence and decision, not by overriding failed facts.

**Current runtime disposition:** the existing 2,948 records are generated design candidates with unknown access type, estimated confidence, empty access modes, unassessed control/availability/accessibility/egress, and unreviewed proximity-only road links. None satisfies the automatic-approval rules. No BP30 delegation exists in the game-runtime branch's authority-grant table. Therefore the correct automated result today is 2,948 reason-coded exceptions and zero approved connectors. This is an evidence outcome, not a failure of the automation policy. The automation must not manufacture physical inspection records, legal rights, or BP30 authority to make the count appear complete.


### Automated reviewer implementation checkpoint — 2026-12-12

The deterministic policy engine is implemented in `runtime/bp10_access_point_review.py` with focused tests in `tests/test_bp10_access_point_review.py`. It reviews every supplied candidate, returns stable reason codes, rejects duplicate IDs, produces a reproducible batch summary, and marks a record `AUTO_APPROVAL_READY` only when physical inspection, legal instrument, traversable route evidence, current source facts and a matching active BP30 standing delegation are all present. It does not itself write an approval or connector; the next integration step is a durable review/exception queue and a BP30-authorised execution adapter. No live Neon data was changed.

Validation: GitHub Actions compile and BP10 patrol-operations fast-feedback jobs passed on the implementation commit. The overall Saltwater fast-feedback workflow had a separate BP12 incident-command failure (six existing emergency-override tests rejected approvals without bounded expiry); this is outside BP10 and was not changed as part of this task.


### Durable automated review queue — implementation checkpoint, 2026-12-12

Added proposal `db/proposals/0194_bp10_access_point_review_queue.sql` defining an append-only review ledger, a latest-outcome NPC exception queue, and a latest-outcome automatic-approval-ready queue. The proposal deliberately grants no direct table access to player command/read-only roles. Added structural SQL acceptance checks in `tests/pkg001/bp10_access_point_review_queue_acceptance.sql`. The deterministic reviewer now accepts either a release-scoped standing BP30 delegation or an access-point-scoped delegation, while requiring the reference to match the release or exact access point respectively.

**Not yet live:** proposal 0194 has not been applied to Neon. The durable worker adapter, secure worker identity/permissions, and end-to-end invocation of the existing BP30 connector registration function remain to be implemented and tested before enabling scheduled/runtime processing. No Neon data or schema was changed in this checkpoint.
