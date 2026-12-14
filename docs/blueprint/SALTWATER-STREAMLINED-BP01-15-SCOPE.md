> **HISTORICAL CONSOLIDATION RECORD — superseded on 2026-12-01 by [SW-CANON-003](decisions/SW-CANON-003-restore-44-blueprint-framework.md).** BP01–BP44 are again the active canonical framework. This 15-division mapping and its scope reductions are retained for audit history only; they do not merge, retire, waive or replace any approved BP01–BP44 requirement or acceptance catalogue. Existing implementation/test evidence must be mapped back to the original 44-division owner before it is counted.

# Historical Saltwater Streamlined Blueprint — BP01–BP15

**Effective scope decision:** 2026-11-30  
**Active blueprint ceiling:** 15 divisions  
**Preserved:** BP01–BP05, unchanged  
**Development rule:** only requirements that directly enable or materially support the single-player police simulation remain active.

## Decision

The former BP01–BP44 catalogue is consolidated into a maximum of fifteen active divisions. BP01–BP05 retain their existing names, ownership and approved content. BP06–BP15 below absorb the essential gameplay responsibilities formerly spread across BP06–BP44.

This is a scope consolidation, not a restart. Existing source code, migrations, tests, evidence and useful specification material are retained and mapped to the new owner. Superseded divisions BP16–BP44 are no longer independent active workstreams. Their documents remain historical/source references until their useful requirements have been reconciled into BP06–BP15.

The player is the only human player; all other characters are NPCs. Do not create human-user workflows for NPCs, unnecessary institutional bureaucracy, or detailed subsystems that do not change gameplay.

## Active blueprint

| New BP | Active division | Consolidated source divisions | Essential scope |
|---|---|---|---|
| BP01 | Game Identity, Foundations and Governing Rules | BP01 | Canon, player agency, command model, governing rules, core state and event principles. Retain unchanged. |
| BP02 | Sovereign City-State and Geographical Architecture | BP02 | City map, districts, addresses, roads, routes and spatial references needed for gameplay. Retain unchanged. |
| BP03 | Population and Individual Simulation | BP03, selected BP36 | Canonical people, population, identity, NPC profiles and only the social context needed for believable behaviour. BP36 gameplay elements are owned by BP14 where they concern simulation behaviour. Retain BP03 unchanged. |
| BP04 | Built World, Property, Businesses and Organisations | BP04 | Essential locations, properties, businesses and institutions that support incidents, investigations and player navigation. Retain unchanged. |
| BP05 | Police Architecture | BP05, essential BP30 | Police-service structure, command portfolios, divisions, units as organisational components, positions, posts and reporting authority. Retain unchanged; absorb only essential governance boundaries from BP30. |
| BP06 | Police Personnel and Careers | BP06, BP07, selected BP32, selected BP33, essential BP31 | Officer/personnel dossiers, service lifecycle, ranks, appointments, career progression, recruitment sufficient to fill posts, essential training/qualifications, leave/availability and basic misconduct/discipline outcomes where gameplay requires them. |
| BP07 | Police Units, Deployment and Resources | BP08, BP09, selected BP30 | Operational units, team composition, duty/shift rosters, deployment, availability, essential vehicles/equipment and dispatch readiness. No standalone procurement or finance system. |
| BP08 | Patrol, Communications and Incident Response | BP10, BP11, BP12 | Patrol activity, emergency calls, call-taking, dispatch, incident intake, response, attendance, scene control, incident chronology and handover. |
| BP09 | Crime Model and Crime Generation | BP13, BP14 | Crime types, offence patterns, victim/offender opportunity, NPC crime generation, incident-to-crime linkage and fair, internally consistent hidden-truth generation. |
| BP10 | Casework and Investigations | BP15, BP16, BP17, BP18, BP19, BP20, BP21, BP22 | Case creation and progression; victims and witnesses; suspects/offenders; interviews; surveillance; intelligence; crime scenes; investigative plans, leads, decisions and case closure. |
| BP11 | Evidence and Forensic Examination | BP23, BP24 | Evidence collection, continuity/provenance, storage, examination requests, forensic results and evidential links to cases. |
| BP12 | Arrests, Warrants and Custody | BP25, BP26 | Arrest decisions and execution, warrant handling, booking, custody, detention events, safeguards represented as gameplay and release/transfer. |
| BP13 | Legal Proceedings and Outcomes | BP27, BP28, selected BP29 | Charging/referral, prosecution, court hearings, verdicts, sentencing and a concise post-sentence outcome. A full corrections/prison-management simulation is out of scope. |
| BP14 | Simulation Runtime, Time and NPC Behaviour | BP35, BP36, BP37, runtime aspects of BP01 | Tick/time progression, schedules, NPC autonomous activity and decisions, relationships that affect behaviour, event processing and consistent world-state evolution. BP01 retains the governing rules; BP14 executes the simulation. |
| BP15 | Player Interface, Records and Game Continuity | BP38, BP39, BP40, BP41, BP42, BP43, BP44, essential reporting aspects of BP30 | Player-facing command/interface, concise notifications and reports, authoritative game records, save/load, persistence/recovery, minimal access safeguards, regression tests and configuration needed to operate the game reliably. |

## Explicitly excluded as standalone systems

The following do not remain separate active blueprint divisions. Keep only a small feature when it directly enables a listed gameplay loop:

- Full police finance, procurement, budgets, accounting and payroll.
- Large-scale HR administration beyond personnel lifecycle and availability needed for play.
- Standalone academy management, elaborate course catalogues and training administration; retain only qualifications and training events that affect officer capability or eligibility.
- Separate professional-standards bureaucracy; retain only player-relevant complaint, investigation or disciplinary outcomes where they affect personnel/career gameplay.
- Full prison, probation, corrections and offender-rehabilitation management; retain sentence and basic custody/post-sentence outcome records.
- Enterprise-style notifications, analytics, reporting and dashboard systems; provide only useful player alerts, case records and concise summaries.
- Excessive permissions, multi-user approval chains or NPC account/session concepts. Preserve technical protections necessary for data integrity and the player's own game state.
- Configuration/change-control bureaucracy that does not affect a player's game.
- Real-world facilities, construction, procurement or property-management simulation beyond the established BP04 gameplay requirements.

## Acceptance-test simplification

The active BP06–BP15 acceptance baseline is [BP06–BP15 Consolidated Gameplay Requirements and Acceptance](BP06-15-CONSOLIDATED-REQUIREMENTS-AND-ACCEPTANCE.md). It replaces the former large catalogues with three essential tests per active division (30 total) and three shared whole-game tests. Legacy test IDs remain historical traceability references; they are not additional active acceptance obligations. Existing implementation-level regression tests may remain where they protect real integrity boundaries.

## Consolidation and preservation rules

1. BP01–BP05 are retained unchanged; do not restart or rewrite them as part of this scope decision.
2. New BP06–BP15 are ownership umbrellas. Existing source divisions are mapped in the table; this does not mean every old requirement is approved for implementation.
3. Keep existing useful implementation, migrations, tests and evidence. Do not delete or bulk-rename historical files merely to make numbering appear tidy.
4. For each old requirement, classify it as **retain**, **merge**, or **defer/drop**. Retain only what supports an essential player action, simulation behaviour, continuity or data integrity.
5. Where two old divisions duplicate the same gameplay responsibility, define one canonical owner and keep the other as a supporting component, not a second subsystem.
6. No new standalone BP beyond BP15. A feature may be a component inside an active BP; it does not justify a new BP by itself.
7. Do not reopen completed BP01–BP05 acceptance work solely because of this consolidation. Update their dashboard references only where necessary to explain ownership.
8. Keep production Neon separate. This scope decision authorises documentation and source planning only; it does not authorise production database writes or imports.

## Practical player gameplay loop

The active blueprint must support this complete loop:

1. Start/resume the world and issue player commands.
2. View the city, people, places and police organisation.
3. Manage personnel, careers, units and deployment.
4. Receive calls, dispatch officers and conduct patrol/incident response.
5. Generate or investigate crimes with coherent NPCs, leads and hidden facts.
6. Collect and examine evidence, interview people and build cases.
7. Make arrest/warrant decisions and manage custody.
8. Progress cases to legal decisions and outcomes.
9. Observe the world and NPCs continue to evolve over game time.
10. Save, resume and review concise records and notifications.

## Status of the former BP01–BP44 dashboard

The former 44-division dashboard is retained as a historical audit snapshot of the previous structure. It is not the active scope or a target to complete. A new BP01–BP15 progress view must be based on the consolidated ownership map and must not add together old division percentages or count duplicated legacy criteria twice.
