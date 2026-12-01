# Saltwater Master Blueprint

**Baseline:** Kingswell Master Blueprint BP-01–BP-44, approved 2026-11-20; adopted and adapted for Saltwater by user instruction 2026-11-22.  
**Status:** HISTORICAL 44-DIVISION BASELINE — the former BP01–BP44 framework and its binding canon were approved on 2026-11-23. On 2026-11-30, the user approved the streamlined BP01–BP15 active scope. The 44-division catalogue below is retained as historical source and traceability material; it is not the active development structure. The current active authority is [SALTWATER-STREAMLINED-BP01-15-SCOPE.md](SALTWATER-STREAMLINED-BP01-15-SCOPE.md).  
**Source:** [Kingswell Master Blueprint](https://github.com/Joshuaogri/Kingswell-Police-Simulation/blob/main/docs/blueprint/MASTER-BLUEPRINT.md) and [Division Register](https://github.com/Joshuaogri/Kingswell-Police-Simulation/blob/main/docs/blueprint/DIVISION-REGISTER.md).

## Current active blueprint authority (effective 2026-11-30)\n\nThe active Saltwater blueprint has a maximum of **15 divisions (BP01–BP15)**. BP01–BP05 are retained unchanged. BP06–BP15 consolidate the essential gameplay responsibilities formerly spread across BP06–BP44. Former BP16–BP44 documents remain historical/source references; they are not separate active workstreams. Do not create a BP16 or later as a standalone division. Preserve useful requirements, source code, migrations, tests and evidence under the canonical active owner without duplicate subsystems.\n\n- [Approved streamlined scope and full 15-division ownership map](SALTWATER-STREAMLINED-BP01-15-SCOPE.md)\n- [Active BP01–BP15 gameplay acceptance dashboard](BP01-15-GAMEPLAY-ACCEPTANCE-DASHBOARD.md)\n- [Consolidated BP06–BP15 requirements and 33-test acceptance baseline](BP06-15-CONSOLIDATED-REQUIREMENTS-AND-ACCEPTANCE.md)\n\n## Binding Saltwater canon
- Fictional sovereign **city-state** named Saltwater; one city, one sovereign jurisdiction; no second playable city, territory or world expansion.
- Population ceiling **10,000 living people total**, police included. Initial design: 9,000 residents + 500 police = 9,500; 500 capacity reserve. Entries/deaths/permanent exits reconcile atomically.
- At least **10,000 businesses**; all entities have stable IDs and coherent premises, people, schedules and records.
- **SW-UNS-001 Universal Naming Standard is CORE and mandatory across all 15 active divisions and every named entity.** One shared registry enforces globally unique canonical names, normalization, collision prevention, permanent reservations and immutable name history. The sole user-approved shared-name exception permits the sovereign territory and playable city to both be named Saltwater while retaining separate IDs; no other entity may use that canonical name. [SW-UNS-001](decisions/SW-UNS-001-universal-naming-standard.md).
- Police is the deepest simulation; all other systems function sufficiently to support and affect policing, without equal simulation depth.
- **Single-player, NPC-world rule:** There is exactly one human player (the user). The player controls one individual officer; every other person in Saltwater is an NPC, including all other police officers, commanders, staff, residents, business owners, officials, suspects, witnesses and criminals. There are no other human players or player-controlled factions. NPCs have persistent identities, roles, knowledge boundaries, routines, relationships and independent decision-making; they interact with one another and the world without requiring the player to control each action. The simulation responds to the player's decisions while preserving NPC agency and causal continuity. Text-first is permanent and complete; maps/graphics are optional.
- No simulation time advances while the player is absent.
- Neon PostgreSQL = persistence; GitHub = versioned source/specifications; ChatGPT = AI partner/interface.
- Extreme storage efficiency. Measure baseline and projected/actual bytes before and after every proposed database write; no Neon migration, seed, import or bulk write without explicit user approval.
- Preserve player agency, hidden information, causal continuity, provenance and historical records. Never reveal hidden case perpetrators unless the player types exactly **“bingo”**.

## Historical master divisions — former BP01–BP44 structure (retained source only)
| ID | Saltwater division | Scope |
|---|---|---|
| BP-01 | Game Identity, Foundations and Governing Rules | Canon, experience, agency, boundaries, authority and change control |
| BP-02 | Sovereign City-State and Geographical Architecture | Jurisdiction, districts, parcels, addresses, terrain, roads and spatial IDs |
| BP-03 | Population and Individual Simulation | 10k cap, identity, lifecycle, demographics, persistent NPCs and processing tiers |
| BP-04 | Built World, Property, Businesses and Organisations | Buildings, premises, ownership, tenancy, 10k+ businesses, public bodies, infrastructure and supporting city services |
| BP-05 | Police Architecture | Mandate, hierarchy, ranks, divisions, units, authority and command |
| BP-06 | Police Personnel | Individual employee records, recruitment, service, status and history |
| BP-07 | Career System | Recruit entry, training gates, promotion, transfer, discipline and retirement |
| BP-08 | Units and Deployment | Unit structure, staffing, qualifications, assignment and deployment lifecycle |
| BP-09 | Police Resources | Fleet, equipment, facilities, budgets, availability and maintenance |
| BP-10 | Patrol Operations | Beats, patrol, response, traffic, field activity and supervision |
| BP-11 | Emergency Communications | 911, call-taking, radio, CAD, triage and dispatch |
| BP-12 | Incident Management | Incident creation, attendance, command, reports, resources and closure |
| BP-13 | Crime Architecture | Complete offence/non-offence taxonomy, elements and classification |
| BP-14 | Crime Generation | Causal, varied crime and incident occurrence; no arbitrary outcomes |
| BP-15 | Case Management | Case lifecycle, ownership, objectives, links, reviews and closure |
| BP-16 | Investigation | Investigative actions, plans, leads, decisions and case progression |
| BP-17 | Victims and Witnesses | Identity, roles, welfare, vulnerability, statements and contact |
| BP-18 | Suspects and Offenders | Person status, links, risk, history and legal-status distinctions |
| BP-19 | Interviews and Interrogations | Planning, participants, records, statements, versions and safeguards |
| BP-20 | Surveillance | CCTV, observation, technical monitoring, coverage, retrieval and continuity |
| BP-21 | Intelligence | Sources, reliability, confidence, analysis, dissemination and review |
| BP-22 | Crime Scenes | Control, boundaries, access, searches, examination and release |
| BP-23 | Evidence Management | Recovery, exhibits, packaging, seals, custody, transfer and disclosure |
| BP-24 | Forensics | Disciplines, submissions, methods, results, limitations and review |
| BP-25 | Arrests and Warrants | Grounds, authority, applications, execution, search and seizure |
| BP-26 | Custody Management | Booking, detention, welfare, property, review, release and continuity |
| BP-27 | Legal Processes | Charging, disclosure, prosecution and procedural workflow |
| BP-28 | Courts and Outcomes | Hearings, evidence, rulings, verdicts, sentencing and appeals |
| BP-29 | Corrections | Sentence execution, supervision, rehabilitation, release and recall |
| BP-30 | Department Governance | Policy, command, delegation, oversight and institutional decisions |
| BP-31 | Professional Standards | Complaints, misconduct, investigations, hearings and accountability |
| BP-32 | Training and Development | Training catalogue, qualifications, competency and progression |
| BP-33 | Human Resources | Employment, contracts, attendance, leave, pay, welfare and workforce |
| BP-34 | Finance and Procurement | Public/police finance, budgets, revenue, purchasing, assets and accounting |
| BP-35 | Simulation Engine | Authoritative state, event processing, causality, NPC activity and time controls |
| BP-36 | Relationships and Social Context | Households, relationships, social networks and community context |
| BP-37 | Time and Scheduling | One clock, calendar, shifts, routines, deadlines and no offline time advance |
| BP-38 | Records and Databases | Neon schemas, IDs, constraints, provenance, migrations and data ownership |
| BP-39 | Persistence and Recovery | Save state, backups, restore, recovery and continuity |
| BP-40 | Interface | Laptop-style text interface, commands, records and complete text gameplay |
| BP-41 | Notifications and Reporting | Alerts, reports, briefings, summaries and delivery rules |
| BP-42 | Security and Permissions | Roles, access, clearances, secrets and hidden-information boundaries |
| BP-43 | Testing and Quality Assurance | Unit, integration, replay, edge, population, storage and acceptance tests |
| BP-44 | Configuration and Change Control | Canon versions, settings, traceability, controlled amendments; no world expansion |

## Core cross-cutting standards

- [SW-UNS-001 — Universal Naming Standard](decisions/SW-UNS-001-universal-naming-standard.md) is an adopted foundational requirement. All 15 active divisions must comply; domain-specific vocabularies do not create exemptions or competing registries. Former source divisions are consolidated under their current BP owners. Policy adoption is distinct from registry implementation and testing.

## Specification progress

- [52→44 crosswalk and semantic audit](SALTWATER-52-TO-44-CROSSWALK.md)
- [44-division specification register](DIVISION-SPECIFICATION-REGISTER.md)
- All 44 former BP specification drafts are retained as historical/source material; they are not 44 active workstreams.
- The full S01–S52 semantic audit and integrated 44-division consistency audit are complete.
- [Implementation sequence and dependency plan](../implementation/IMPLEMENTATION-SEQUENCE-AND-DEPENDENCY-PLAN.md)
- The former 44-division specification register records its historical design state. Current active division scope and acceptance status are governed by the BP01–BP15 scope map and dashboard. BP01–BP05 are retained without reopening; BP06–BP15 use consolidated specifications and acceptance.
- Platform foundation migration 0001 and database/benchmark workflows are implemented; the full domain simulation runtime is not yet implemented.
- Blueprint acceptance-test execution and full-system verification remain incomplete; see the whole-blueprint audit for the verified current state.

## Division specification contract
Every BP division must define: purpose; scope/exclusions; entities and fields; lifecycle/state transitions; rules and invariants; inputs/outputs; dependencies and ownership; permissions; exceptions/edge cases; cross-system effects; acceptance tests; evidence. No placeholder coverage or implied implementation.

## Governance and delivery
- BP01–BP15 are the fixed active top-level structure. Do not create standalone divisions beyond BP15. The approved consolidation is not a restart; preserve legacy requirements and evidence under the active owner.
- The existing Saltwater 52-division draft is source material only. The historical 52→44 crosswalk remains source material. The approved BP01–BP15 consolidation is now the active ownership map; preserve relevant requirements, not the former division count. Record unresolved conflicts; do not silently discard requirements.
- Blueprint approval, implementation, testing and verification are separate states. Documentation alone never proves implementation.
- Keep the Kingswell master unchanged. Saltwater adaptations belong only in the Saltwater repository.
- No Neon writes are authorised by this blueprint adoption.
