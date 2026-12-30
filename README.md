## Saltwater private test website

> **Binding population policy — SW-CANON-003:** Saltwater has no fixed, temporary, configurable or dynamic citywide population admission ceiling. The opening cohort target is 9,000 civilian residents plus 500 police-service people (9,500 distinct living people); this is not a maximum. Earlier 10,000-person cap/headroom decisions are historical and superseded. Valid people are counted once in the canonical population ledger; capacity metrics are advisory and cannot impose a citywide admission limit.


> **MANDATORY FIRST READ — NO FEATURE EXPANSION:** Before any Saltwater task or work session, read [Project Operating Rules](docs/PROJECT-OPERATING-RULES.md). Feature expansion is frozen. Only fix, finish, integrate, test, audit, or document already-approved scope. Preserve completed work; do not duplicate it.

> **MANDATORY GITHUB–NEON PARITY:** Every Saltwater schema or migration change committed to GitHub must also be applied to its explicitly intended Neon branch and verified there. A GitHub commit or disposable test alone is not database completion. Production Neon writes still require specific user approval and a measured size report in MB. See [Project Operating Rules §5B](docs/PROJECT-OPERATING-RULES.md).

> **MANDATORY SPECIFICATION STANDARD — READ BEFORE EDITING ANY BLUEPRINT**
>
> **Use the original BP-01–BP-44 division specifications only. BP-44 is the required structural and documentation standard for all division work.** Follow its level of detail and control discipline: purpose, binding canon, scope and exclusions, ownership, entities/data, lifecycle and state transitions, rules/invariants, inputs/outputs and interfaces, dependencies, permissions, exceptions, cross-system effects, acceptance criteria/tests, evidence, and change control. Tailor sections to the domain; do not copy BP-44's domain content into other divisions.
>
> **DO NOT use the historical BP01–BP15 consolidated documents as active specifications, merge divisions, or recreate work already completed.** In particular, BP-06 means the original **Police Personnel** specification in `docs/blueprint/divisions/BP-06-POLICE-PERSONNEL.md`; BP-07 Career System and BP-15 Case Management remain separate active divisions. Preserve existing successful implementation and evidence, and map it to the original division requirements before claiming completion.

Saltwater's canonical project structure is the approved **44-blueprint framework (BP01–BP44)**, restored by user direction on 2026-12-01 under [SW-CANON-003](docs/blueprint/decisions/SW-CANON-003-restore-44-blueprint-framework.md). The 2026-11-30 BP01–BP15 consolidation is now a historical planning and evidence record only. All 44 original divisions, specifications, ownership boundaries and acceptance catalogues remain active. The private website now presents the 44-division navigation catalogue. Its specialist connected views remain limited; generic BP pages are scope/evidence summaries, not proof that all 44 domain services are implemented or connected. Structural restoration was recorded in [SW-CANON-003](docs/blueprint/decisions/SW-CANON-003-restore-44-blueprint-framework.md) and closed out at commit `2b3298e6cb428cea7f0589735c41100e4cfd66d4`; full BP-by-BP implementation and acceptance reconciliation remains ongoing.

- **Website:** https://saltwater-test.vercel.app
- **Deployment:** private Vercel deployment; Vercel Authentication / SSO remains enabled.
- **Source:** [website/](website/) · [website setup and capability boundaries](website/README.md)
- **Active blueprint authority:** [Saltwater Master Blueprint BP01–BP44](docs/blueprint/SALTWATER-MASTER-BLUEPRINT.md) · [Restoration decision SW-CANON-003](docs/blueprint/decisions/SW-CANON-003-restore-44-blueprint-framework.md)
- **Interface coverage:** 44-division navigation and scope/evidence pages are aligned to BP01–BP44. Specialist views cover BP02 geography, BP04 built-world records, BP32 training references, BP38 geography record search, BP40 player console and BP43 acceptance summary. Other domain APIs and game command execution remain disconnected; a listed workspace does not imply an implemented domain service.
- **Runtime status:** the private website now has a server-side, read-only search API for the 13 approved BP02 geography tables. Its encrypted Neon credential stays server-side. Other domain APIs and game command execution remain disconnected; the site does not fabricate live records or write game data to production Neon.

The site embeds the existing read-only [Saltwater Master City Atlas v2](docs/maps/saltwater-master-map-v2-atlas.svg), including 8 districts, 24 neighbourhoods, 42 named roads, 685 connected road/bridge segments, 420 canonical properties/addresses, 1,474 building footprints and 18 landmarks. See the [map guide and legend](docs/maps/README.md).

## Website record-search domain audit — 2026-12-01

The [domain audit](docs/implementation/website-record-search-domain-audit-2026-12-01.md) confirms that substantial BP03/BP04/BP06–BP10/BP14/BP15 source data, runtime code and disposable acceptance work already exist on `main`. Production Neon currently contains only foundation and BP02 geography schemas; the website reader remains limited to 13 BP02 tables. A gated BP04 archive-backed website search adapter is now implemented on `main` for property, address, building, premises, unit, access point, business and establishment records; six synthetic-fixture unit tests pass. It remains disabled until the BP04 archives are installed and full archive/cold-start integration is verified. The current production workflow stores BP04 archives only; typed relational import remains disposable-only. The older BP03 51/51 criterion record is a historical specification/acceptance measure, not proof of current gameplay readiness. The current BP03 closeout records production BP03 v8 and BP33 v17 schema installation, with 9,500 people, 9,000 current residences and 500 police employment rows; civilian attribute claims, routine plans, candidate evidence, civilian employment, requisitions and weekly shifts remain unmaterialised. The BP03 sleep-cycle handler remains opt-in, and the separate live runtime branch still lacks the BP03 v8/BP33 v17/BP04 archive compatibility path. See [current BP03 gameplay-readiness closeout](docs/implementation/BP03-current-gameplay-readiness-and-repository-closeout-2026-12-29.md).

## Saltwater master city map atlas

**[Open the large-format Saltwater Master City Atlas v2](docs/maps/saltwater-master-map-v2-atlas.svg)** — eight district map sheets with the 42 named roads, 685 connected road segments, 420 canonical property/address records, 1,474 named building footprints and 18 named landmarks. Each district includes a full property and building name register, stable IDs, road labels, and a comprehensive legend. The atlas is built from BP02/BP04 source data and is read-only; see the [map guide and legend](docs/maps/README.md).

## BP01–BP44 completion snapshot — 2026-12-08

The [BP01–BP44 Completion Dashboard](docs/blueprint/BP-01-44-COMPLETION-DASHBOARD.md) is the active progress authority. The original 44-division specifications and acceptance catalogues govern; historical BP01–BP15 consolidated tests are supplementary only.

| Measure | Current verified position |
|---|---:|
| Canonical divisions | 44 (BP01–BP44) |
| Explicit criterion inventories | 5 divisions; 232 criteria |
| Criteria passed | 185 |
| Criteria partial or failed | 0 |
| Criteria unverified | 47 (all within BP01) |
| BP02 | COMPLETE — 37/37 criteria (100%) |
| BP03 | CRITERION INVENTORY COMPLETE — 51/51 historical criteria; CURRENT GAMEPLAY READINESS NOT READY (see dated closeout) |
| BP04 | COMPLETE — 48/48 criteria (100%) |
| BP05 | COMPLETE — 49/49 criteria (100%) |
| BP06 | COMPLETE — 30/30 original PERS scenarios; original-specification owner crosswalk closed |
| BP07 | COMPLETE — 44/44 original CAREER scenarios; 0 partial and 0 not evidenced |
| BP08 | PARTIAL — 31 unit profiles and 480 authorised posts; roster/deployment foundations exist, but original UNIT acceptance and operational staffing remain open |

BP02–BP05 percentages use their explicit criterion inventories. BP06 and BP07 completion is reported against their numbered original scenario catalogues, not presented as criterion percentages. BP08's 40 UNIT scenarios are not a completion percentage; see the [BP08 specification](docs/blueprint/divisions/BP-08-UNITS-AND-DEPLOYMENT.md) and active dashboard for remaining work.

**Production boundary:** GitHub source, disposable PostgreSQL acceptance, production Neon schema/data and the live runtime branch are separate states. Production Neon now includes BP02 geography, BP03 v8 and BP33 v17 owner schemas plus the BP04 archive-backed property source. The production population baseline is 9,500 people, 9,000 current residences and 500 police employment rows, but civilian profile claims, routines, civilian candidate evidence, civilian assignments, requisitions and weekly shifts remain at zero. The separate live runtime branch has not received those production schemas/archive and must not be silently synchronised. Schema installation and criterion inventory completion do not establish gameplay readiness; see the current BP03 closeout.

**BP05 restored-scope closeout:** the [BP05 restored 44-blueprint ownership reconciliation](docs/implementation/BP05-restored-44-blueprint-ownership-reconciliation-2026-12-01.md) supersedes the temporary BP01–BP15 owner/scope interpretation for BP05's open criteria. BP31–BP34 and the other original owner divisions are active again; their interfaces must be implemented and tested rather than left blocked as out of scope. BP05 remains open pending AC-C02, AC-C05/C06, AC-E02–E06, AC-F06 and AC-G02 evidence.

**BP05 funded-post work:** the user approved the BP31–BP34 detailed specifications as implementation baselines on 2026-12-02; approval is recorded in each division specification without marking implementation complete. The [BP05–BP34 funded-post interface contract](docs/implementation/BP05-BP34-FUNDED-POST-INTERFACE-2026-12-02.md) defines AC-C02 ownership and 39 acceptance scenarios. Proposal [0101](db/proposals/0101_bp34_police_post_funding_source.sql) provides BP34 budget-version, appropriation, allocation, commitment, immutable commitment-release events, expenditure and BP05 effective-tick funding assessment. The BP34 funded-post/release acceptance and competing-commitment concurrency steps passed in [BP05 workflow 46765707995](https://github.com/Joshuaogri/saltwater/actions/runs/46765707995): released commitments stop funding their post, release replay is idempotent, released capacity is restored at the effective tick, and two simultaneous 300,000-unit requests cannot exceed a 500,000-unit allocation. The full BP05 workflow [46765707995](https://github.com/Joshuaogri/saltwater/actions/runs/46765707995) and Python regression [46765708077](https://github.com/Joshuaogri/saltwater/actions/runs/46765708077) completed successfully. Added appropriation-expiry and historical-query assertions also passed at step 14 of [workflow 46766048821](https://github.com/Joshuaogri/saltwater/actions/runs/46766048821); the subsequent full BP05 workflow [46768474214](https://github.com/Joshuaogri/saltwater/actions/runs/46768474214) and Python regression [46768474260](https://github.com/Joshuaogri/saltwater/actions/runs/46768474260) both completed successfully. These source-side results do not close AC-C02. Frozen-post, abolished-post and unauthorised-approver assertions passed in [BP05 workflow 46766432204](https://github.com/Joshuaogri/saltwater/actions/runs/46766432204). BP30 authority suspension/reactivation/revocation assertions passed in [workflow 46767086579](https://github.com/Joshuaogri/saltwater/actions/runs/46767086579). An explicit time-limited BP30-authorised funding-exception record and resolver state (`funding_exception`, never `funded`) passed acceptance in [workflow 46767280958](https://github.com/Joshuaogri/saltwater/actions/runs/46767280958), including expiry, historical visibility, replay, unauthorised requests, append-only protection and an exception with no underlying funding record. Temporal finance-source availability, outage, degradation, recovery, missing-status, chronology and append-only historical controls passed the BP34 acceptance step in [workflow 46768474214](https://github.com/Joshuaogri/saltwater/actions/runs/46768474214). Authority-controlled expenditure recognition, idempotency, append-only integrity and allocation-capacity checks passed in the BP34 acceptance step of [workflow 46767976144](https://github.com/Joshuaogri/saltwater/actions/runs/46767976144). A further concurrency test in [workflow 46768184131](https://github.com/Joshuaogri/saltwater/actions/runs/46768184131) also passed: commitment and expenditure requests raced for the same remaining allocation, and their combined reservation remained within the limit. BP34 controlled budget-version, appropriation and allocation approval writers are now implemented in proposal `0102`, with BP30 decision/action/scope checks, actor and source provenance, effective-period containment, idempotent replay/conflict rejection, parent-row serialisation and append-only source records. The controlled-writer acceptance step passed in [BP05 workflow 46772709910](https://github.com/Joshuaogri/saltwater/actions/runs/46772709910); the full workflow passed on that commit. A follow-up corrected allocation ceiling evaluation across overlapping effective periods; its approval acceptance step also passed in [workflow 46772790859](https://github.com/Joshuaogri/saltwater/actions/runs/46772790859), while the full workflow is still running. The controlled commitment lifecycle now records full release, cancellation, partial reduction and settlement as separate immutable, BP30-authorised effective-time events. Its acceptance passed in [BP05 workflow 46773612443](https://github.com/Joshuaogri/saltwater/actions/runs/46773612443), including exact replay, partial balances at historical ticks, over-release rejection, unauthorised-event rejection and append-only protection. A further test is being added to verify that partial reductions immediately change the BP05 funded-post assessment; its authority fixture is still under verification. AC-C02 remains Partial pending that consumer-side test, broader adjustment/correction and historical-provenance cases. No production Neon changes.

## Blueprint status — restored BP01–BP44

- The 44-division master blueprint, register and completion dashboard are authoritative.
- The 15-division scope, dashboard and 33-test acceptance baseline are historical only.
- Existing code, migrations, disposable tests, workflows and evidence from the consolidation period are retained. They must be mapped to exact original BP criteria before being counted.
- BP06 is complete against its original Police Personnel specification: 30/30 PERS scenarios verified, with the original-specification owner crosswalk closed in PKG-001 run [47946803161](https://github.com/Joshuaogri/saltwater/actions/runs/47946803161).
- No production Neon write is authorised by the restoration decision.

## Historical BP01–BP15 implementation notes

The following BP06–BP15 implementation notes were written under the temporary consolidated ownership map. They remain useful evidence records but are not current BP ownership/status declarations. Reconcile each item to its original BP01–BP44 owner and criterion before relying on it.

## BP09 — atomic crime occurrence persistence and trusted runtime service (2026-12-01)

BP09 now has a deterministic occurrence generator over the 1,600-archetype catalogue, a canonical BP03/BP02 payload adapter, restricted occurrence/fact/NPC-knowledge/hidden-truth storage (`0099`), and an atomic writer (`0100`) that creates the linked BP12 incident, canonical location and event-backed victim/witness parties together with the facts and concealed solution. Exact replay is idempotent; conflicting replay is rejected; the perpetrator is excluded from ordinary incident parties and report text. `runtime/bp09_crime_occurrence_service.py` now connects the trusted payload adapter to `sw_crime.create_occurrence(jsonb)` and returns only the safe, discovery-timed player brief. Six service regression tests cover projection isolation, discovery timing, invalid writer results, invalid canonical mappings and rejection of future-tick player projections. The service requires a trusted simulation-clock provider and refuses to project facts beyond the current world tick. The disposable PKG-001 workflow includes the service tests and SQL writer acceptance. The integrated database run is pending; BP09-AT-01/02/03 remain Not run until it passes. No production Neon changes were made.

## BP06 — NPC recruit and career progression vertical slice (2026-12-01)

Proposals `0096` and `0097` add a controlled NPC initial Constable-rank writer and NPC recruitment/progression path using existing BP03 people and BP06 service records. The verified lifecycle is recruit intake with an NPC supervisor, recruit career opening, probationary service, confirmation into established service, initial Constable rank and appointment to a Patrol post. Service and career events remain append-only; current personnel and career projections are checked together. The acceptance fixture `tests/pkg001/bp06_npc_recruit_progression_acceptance.sql` passed in PKG-001 run [46636593589](https://github.com/Joshuaogri/saltwater/actions/runs/46636593589), step 11. BP06-AT-01 is Pass. Proposal `0098` adds minimal BP32-sourced qualification references and a required-qualification gate for Investigator posts. BP06-AT-02 passed in PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346), step 12; BP06-AT-03 passed in the same run, step 13, covering leave/return, authorised post transfer, rank closure, current-view changes and retained history. All three consolidated BP06 acceptance tests now pass, so BP06 is VERIFIED against its approved minimum gameplay scope. This is a fictional NPC simulation pathway, not a new human approval workflow. The overall PKG-001 run is still completing later checks. Production Neon remains unchanged.

## BP07 — complete core deployment and vehicle-reservation acceptance (2026-12-01)

BP07's three consolidated gameplay acceptance tests pass in disposable PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346). Step 22 proves a positively staffed and supervised Patrol unit, effective availability, required resources, eligible deployment creation, unavailable/understrength rejection, crew double-booking prevention, issue, acknowledgement, mobilisation, operational start, completion, crew release, unit availability restoration and BP12 acknowledgement provenance. Proposal `0095_bp11_deployment_vehicle_reservation.sql` adds explicit vehicle-to-deployment reservation: only an allocated, serviceable vehicle of the deploying unit can be assigned; a partial unique index prevents concurrent double-booking; exact replay is idempotent; terminal deployment events release the reservation while keeping the vehicle in its unit pool. The vehicle acceptance at step 19 verifies assignment, replay, competing-deployment rejection, automatic release and reuse on a subsequent deployment. BP07-AT-01, AT-02 and AT-03 are evidenced as passing in the current integrated run. BP07 remains PARTIAL as a wider division because shift/duty assignment and broader patrol gameplay are not yet complete. The overall PKG-001 workflow is still running later checks; no overall workflow pass is claimed. Production Neon remains unchanged.

## BP08 — call-to-response and incident continuity (2026-12-01)

All three consolidated BP08 acceptance tests now pass in PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128): step 24 verifies persistent police-call source lineage, canonical incident location, incident state history, idempotent intake and close/reopen continuity; step 25 verifies the call-to-response lifecycle through triage, assessment, dispatch, field activity, canonical movement checkpoints, arrival and resolution. The tests use SW-GEO-V1 identities for Police Headquarters (`SW-POI-004`), Central General Hospital (`SW-POI-005`) and road checkpoints (`SWR-H10`, `SWR-H15`), and verify agreement with staffed Patrol, unit readiness and resources. BP08 is VERIFIED against its approved minimum gameplay scope. See [BP08 consolidated reconciliation](docs/implementation/BP08-consolidated-reconciliation-2026-12-01.md). The overall PKG-001 workflow is still running later project-wide checks; no overall workflow pass is claimed. Production Neon remains unchanged.

## BP07 — effective-tick unit readiness and supervision (2026-12-01)

Proposal `0093_bp07_effective_unit_supervisory_readiness.sql` corrects unit readiness to evaluate the live simulation tick. Crew counts now require an effective membership interval, active personnel service and current BP05 post ownership; substantive rank history is used to identify rank-qualified supervisory presence. Dispatchable units cannot be marked staffing-eligible without minimum crew and a supervisory-rank member. Unit availability and resource allocations are also evaluated at the current tick, preventing future-dated status or allocations from being treated as present. Memberships follow effective post ownership after reorganisation rather than a stale unit identifier, while primary, attachment and temporary-task-group memberships can contribute to operational crew. Acceptance verifies the existing one-Constable Patrol and Traffic fixtures remain non-deployable. Focused BP05 disposable workflow [46622867442](https://github.com/Joshuaogri/saltwater/actions/runs/46622867442) passed all 45 completed steps, including the existing BP05 reorganisation regression and the new BP07 readiness acceptance. Production Neon remains unchanged.

## BP07 — controlled NPC inter-unit transfer (2026-12-01)

Proposal `0092_bp07_controlled_npc_post_transfer.sql` adds an atomic NPC transfer from one authorised post to another. It writes a distinct transfer event, vacates the source post and appoints the NPC to a compatible destination post at the same next-tick boundary. The immutable career and rank histories remain intact; BP08 closes the source unit membership and creates the destination unit membership. The disposable acceptance transfers a constable-level NPC from Patrol to Traffic, verifies exact replay and both unit histories, then appoints the remaining unassigned NPC to the vacated Patrol post to prove effective-dated vacancy is reusable. A lock-backed post occupancy trigger replaces the static open-row unique index so immutable vacated appointment rows do not prevent successors; source and destination posts are locked in stable order. Focused BP05 disposable workflow [46621229550](https://github.com/Joshuaogri/saltwater/actions/runs/46621229550) passed, including the complete NPC appointment, rank-transition, post-vacating and inter-unit transfer acceptance sequence. Production Neon remains unchanged.

## Historical BP01–BP15 consolidation record — 2026-11-30

The 2026-11-30 BP01–BP15 consolidation is preserved as a historical planning decision and evidence map. It is superseded as the active scope by SW-CANON-003 on 2026-12-01. Its former ownership umbrellas and 33-test minimum acceptance target do not replace the original BP01–BP44 divisions, their independent requirements or their acceptance catalogues.

The [historical BP01–BP15 dashboard](docs/blueprint/BP01-15-GAMEPLAY-ACCEPTANCE-DASHBOARD.md), [historical streamlined scope](docs/blueprint/SALTWATER-STREAMLINED-BP01-15-SCOPE.md) and [historical consolidated acceptance baseline](docs/blueprint/BP06-15-CONSOLIDATED-REQUIREMENTS-AND-ACCEPTANCE.md) remain available for traceability. Evidence from those records may be reused only after mapping to an exact original BP01–BP44 requirement, test, implementation and evidence record.



## BP06 — first consolidated reconciliation (2026-11-30)

Former BP06 Personnel and BP07 Career are now one active gameplay division: **BP06 Police Personnel and Careers**. Existing identity linkage, personnel dossiers, service engagements, service-number/event history, supervision references, officer-session binding and the 500-person/500-career opening cohort evidence are preserved. The two opening-cohort workflows passed in disposable PostgreSQL, not production Neon. The reduced BP06 acceptance suite has three tests. All three consolidated BP06 acceptance tests pass; BP06 is VERIFIED against the approved minimum gameplay scope. See the [BP06 consolidated reconciliation](docs/implementation/BP06-consolidated-reconciliation-2026-11-30.md), [33-test acceptance baseline](docs/blueprint/BP06-15-CONSOLIDATED-REQUIREMENTS-AND-ACCEPTANCE.md) and [active dashboard](docs/blueprint/BP01-15-GAMEPLAY-ACCEPTANCE-DASHBOARD.md). Production Neon remains unchanged.

## BP07 — controlled NPC post-vacating lifecycle (2026-12-01)

Proposal `0091_bp07_controlled_npc_post_vacating.sql` adds a controlled NPC post-vacating writer. It records an immutable career event effective at the next simulation tick, closes the linked BP08 unit membership on the preceding inclusive tick, preserves the original BP07 appointment and substantive rank, and makes current-post and unit-establishment projections resolve the effective vacancy. Disposable acceptance covers exact idempotent replay, the future/effective boundary, membership closure, rank preservation and rejection of a second vacating attempt. Focused BP05 disposable workflow [46619862815](https://github.com/Joshuaogri/saltwater/actions/runs/46619862815) passed with this proposal applied after the retirement reader so the post-vacating event remains part of the authoritative occupancy resolver. Python regression [46619467617](https://github.com/Joshuaogri/saltwater/actions/runs/46619467617) also passed. This is a post-lifecycle foundation, not proof of a staffed or deployable unit; BP07-AT-01/02/03 remain Not run. Production Neon remains unchanged.

## BP07 — units, deployment and essential resources reconciled (2026-11-30)

Former BP08 Units and Deployment plus former BP09 Police Resources are consolidated into **BP07 Police Units, Deployment and Essential Resources**. Existing source proposals define 31 unit profiles, effective-dated personnel membership, deployment records, unit readiness, 15 resource models, 527 asset records, 500 allocations and resource requirements for dispatchable units. Existing disposable acceptance verifies the opening catalogues, resource-readiness projections and BP05 temporal post ownership; it also confirms the opening unit establishment remains 480 vacant posts with no fabricated unit memberships. These foundations do not yet prove a staffed, deployable unit or a complete deployment/return lifecycle. All three reduced BP07 acceptance tests remain Not run. See [BP07 consolidated reconciliation](docs/implementation/BP07-consolidated-reconciliation-2026-11-30.md) and the [active acceptance dashboard](docs/blueprint/BP01-15-GAMEPLAY-ACCEPTANCE-DASHBOARD.md). The former BP08/BP09 detailed specifications are retained as historical source material, not separate active build targets. Production Neon remains unchanged.

## Historical progress records

The [BP-01–BP-44 Completion Dashboard](docs/blueprint/BP-01-44-COMPLETION-DASHBOARD.md) is the active audit snapshot. The BP01–BP15 Gameplay Acceptance Dashboard is historical only. Do not infer completion from a green workflow alone.

## BP06 — personnel administration baseline reconciled (2026-11-30)

BP06 is approved but remains PARTIAL. The existing implementation already includes canonical BP03 person linkage, personnel dossiers and service engagements, append-only service and service-number history, supervision links, population-qualification synchronisation, temporal BP05/BP07 reporting readers, and officer-session/personnel binding. Disposable workflow [46496067117](https://github.com/Joshuaogri/saltwater/actions/runs/46496067117) passed materialisation and provisioning of the 500-person opening cohort with the approved 418 sworn / 82 civilian allocation; workflow [46496588055](https://github.com/Joshuaogri/saltwater/actions/runs/46496588055) separately passed 500 BP07 NPC career episodes. These are disposable acceptance runs, not production Neon imports. BP06's remaining work is limited to service-state transition and historical-time acceptance, population reconciliation across lifecycle states, service-number correction, supervision lifecycle, bounded personnel/count projections, cross-domain contract tests and final PERS-001–PERS-030 traceability. BP03 identity, BP05 structure, BP07 career/post appointments, BP08 deployment, BP31 casework, BP32 qualifications, BP33 HR, BP34 finance and BP42 permissions remain owned by their respective divisions. See [BP06 implementation reconciliation](docs/implementation/BP06-implementation-reconciliation-2026-11-30.md). Production Neon remains unchanged.

## BP05 — closeout scope fixed (2026-11-30)

The BP05 core architecture and focused acceptance paths pass; do not add feature expansion or duplicate systems. The opening police cohort category allocation is approved at 418 sworn / 82 civilian. Disposable workflow [46496067117](https://github.com/Joshuaogri/saltwater/actions/runs/46496067117) passed canonical BP03 identity materialisation, SW-UNS reservations and 500 BP06 dossiers/service engagements; workflow [46496588055](https://github.com/Joshuaogri/saltwater/actions/runs/46496588055) passed 500 BP07 NPC career episodes. No substantive ranks, post appointments or BP08 unit memberships were fabricated, and no production Neon import was made. Focused BP05 architecture workflow [46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407) and full Python regression [46483169514](https://github.com/Joshuaogri/saltwater/actions/runs/46483169514) passed. BP05 must not implement BP31 findings, BP32 qualifications, BP33 employment, BP34 finance, BP06 personnel, BP07 careers or BP08 deployments; it only owns its structural contracts and integration points. Genuine closeout evidence still required is limited to the BP05/BP34 funded-post boundary, occupied-post acceptance when BP07 appointments exist, final BP06/BP08/BP33 workforce reconciliation, AC-F06 requirement-to-test traceability, and applicable interagency interface evidence. See the [superseding BP05 closeout reconciliation](docs/implementation/BP05-closeout-reconciliation-2026-11-30.md). Production Neon remains unchanged.

## Core game model — one human player, all other characters are NPCs

Saltwater is a single-player simulation. The user is the only human player; every other person in the city and police service is simulated as an NPC. NPCs are not additional players and do not need player-facing account, session, approval or interaction workflows. NPC behaviour should be driven by the simulation's own world state, schedules, decisions and event systems.

Keep mechanics and safeguards only where they materially support believable gameplay, continuity, fair player control, or protection of the simulation state. Do not add real-world operational bureaucracy, unnecessary identity/permission layers, or approval gates to ordinary fictional NPC activity. The player's commands should be direct and understandable. This rule applies across all blueprint divisions and takes precedence over designs that accidentally treat NPCs as human users.

## BP05 — incumbent review and NPC intention data contract (2026-11-30)

The follow-on schema audit confirms BP07 NPC career episodes are career-state records, not office-renewal intentions. The minimal design is specified in [the BP05 incumbent review and NPC career-intention data contract](docs/implementation/BP05-incumbent-review-and-NPC-intention-data-contract-2026-11-30.md): an immutable six-dimension Chief-term review with sourced qualitative evidence, plus a separate effective-dated NPC office-intention ledger. These remain separate from candidate interview assessments and player identity. Allegations cannot be treated as findings; player-bound characters cannot receive NPC intention records; missing or conflicting evidence remains unresolved. The next implementation step is the proposal/migration and disposable PostgreSQL acceptance. Production Neon remains unchanged.

## PKG — BP06 sworn-personnel gate for officer sessions (2026-11-30)

The PostgreSQL officer application now wraps persisted session verification with `PostgresOfficerSessionVerifier`. An officer-labelled session is accepted only when it carries the active `officer` role, its active-person ID exactly matches the canonical person bound to its principal, and that person has a current BP06 dossier with `service_status='active'`, `personnel_category='sworn_officer'` and `service_state='active'`. The check uses only the identity bound to the persisted session, never model-supplied identity. The officer command boundary also enforces timezone-aware issue/expiry timestamps and rejects expired or future-dated sessions before constructing database-backed operations. Database errors fail closed. Disposable PostgreSQL coverage selects a real active sworn officer and verifies that a principal cannot switch its session to another officer's person dossier. Unit coverage includes active, missing, non-sworn, roleless, malformed and database-failure cases. This closes the gap between an authentication label and authoritative current police service. Production Neon remains unchanged.

## PKG — PostgreSQL-backed officer tool composition (2026-11-30)

`runtime/officer_application.py` now provides `create_postgres_officer_tool_application(...)`, composing the persisted PostgreSQL session verifier, durable audit sink and scoped grant provider with the authenticated officer command runtime and trusted host adapter. The host credential provider and `TrustedHostContext` remain injected by trusted server-side infrastructure; the model can submit only command text and an optional request reference. Construction is lazy and performs no connection, credential issuance, migration or database write. The new composition contract tests verify adapter wiring, trusted-context forwarding, rejection of model-supplied identity/credentials and no database access during construction. Python regression run [46397480254](https://github.com/Joshuaogri/saltwater/actions/runs/46397480254) passed the preceding officer runtime/tool boundary changes. The new composition test is now part of the regression workflow; its result is pending. Production Neon remains unchanged.

## BP10 — field-activity vertical slice status reconciled (2026-11-30)

The earlier README statement that BP10 had no runtime or field-activity schema is superseded. Proposals 0073–0080 now provide the lifecycle, BP12 actual-arrival mirror, BP08 crew eligibility and explicit attendance, movement checkpoints, observations, bounded current/history/review projections and completed-activity retrieval. The dispatcher console exposes the corresponding trusted officer operations and review. The current PKG-001 run [46406099312](https://github.com/Joshuaogri/saltwater/actions/runs/46406099312) has passed the BP10 lifecycle and authorised-read acceptance steps; at the audit snapshot, the later NPC-dispatch integration and final database smoke steps were still pending. Python regression [46406099255](https://github.com/Joshuaogri/saltwater/actions/runs/46406099255) passed. This is a verified field-activity slice, not completion of BP10 patrol operations. Patrol beats/coverage, route planning, shift briefing/handover, broader task intake, NPC patrol behaviour, traffic, welfare/assistance, distress response and full supervisory/performance workflows remain outstanding. Production Neon remains unchanged.

## BP10 — authorised current field-activity read model (2026-11-29)

Proposal `0074_bp10_field_activity_read_model.sql` adds a bounded SECURITY DEFINER projection for active `en_route` and `on_scene` field activities, joined to canonical BP08 deployment/unit identity. Direct SELECT remains revoked on BP10 activity and immutable event tables for both game roles. A new Python PostgreSQL read port uses only this function, validates returned identity/state, and applies an officer-only BP42 board grant plus independent field-level authorisation for every returned field. Python regression [46315699978](https://github.com/Joshuaogri/saltwater/actions/runs/46315699978) passed the read-model, application-composition and dispatch-console tests. Disposable SQL ACL acceptance is queued in [workflow 46315886441](https://github.com/Joshuaogri/saltwater/actions/runs/46315886441). The trusted officer composition root `create_postgres_dispatcher_application(...)` now wires the BP42-authorised BP10 reader into the BP11 board, BP08 deployment port and BP11 lifecycle console. The console renders active field activity by unit, state and type. Composition and console tests are included in the Python regression suite. Production Neon remains unchanged.

## BP10 — initial field activity lifecycle (2026-11-29)

Proposal `0073_bp10_field_activity_lifecycle.sql` adds a persistent BP10 field activity linked to an active BP08 deployment, with departure (`en_route`), actual arrival (`on_scene`) and completion states plus append-only provenance history. Incident arrivals mirror `UNIT_ARRIVED` into BP12 in the same transaction, carrying the activity, deployment, unit, actor and source references. BP08 remains the deployment authority and BP12 the incident chronology. The BP10 disposable PostgreSQL acceptance step passed in [workflow 46313202193](https://github.com/Joshuaogri/saltwater/actions/runs/46313202193); the Python authorisation-adapter regression also passed in [46313202198](https://github.com/Joshuaogri/saltwater/actions/runs/46313202198). The full database workflow continues through later BP04/NPC-dispatch checks. BP10 remains PARTIAL; patrol planning, routes/movement, contacts/observations, traffic, assistance, NPC patrol and BP42-protected read integration are not claimed complete. Production Neon remains unchanged.

## BP11 → BP12 — atomic dispatch acknowledgement mirror (2026-11-29)

The canonical BP11 deployment transition writer now mirrors an incident deployment's `acknowledged` transition into BP12's `DISPATCH_ACKNOWLEDGED` incident chronology in the same transaction. The mirror carries the deployment ID, unit, verified actor reference, authority and source reference; a failed mirror aborts the deployment transition. BP08 remains the canonical deployment ledger and BP12 remains the incident chronology. Disposable SQL acceptance verifies event provenance and idempotent replay. Python regression [46312045338](https://github.com/Joshuaogri/saltwater/actions/runs/46312045338) passed. Full disposable PostgreSQL validation [46312045283](https://github.com/Joshuaogri/saltwater/actions/runs/46312045283) is queued behind the earlier 20,000-name BP04 acceptance workflow; do not treat the SQL bridge as verified until it passes. Production Neon remains unchanged.

**Status correction (2026-11-30):** BP10 now has a persistent field-activity lifecycle, BP12 actual-arrival bridge, BP08 crew and explicit attendance gates, sequential movement checkpoints, field observations, bounded authorised read models, completed-activity review and dispatcher-console command integration. The earlier statement that BP10 had no runtime or field-activity schema is obsolete. Disposable PostgreSQL and Python acceptance now cover these implemented slices; see the BP10 blueprint and latest PKG-001 workflow. BP10 remains PARTIAL because the wider patrol operating model is not yet implemented.

## BP11 — NPC dispatch now requires BP09 resource readiness (2026-11-29)

`runtime/postgres_npc_dispatch.py` now joins the canonical `sw_police.unit_readiness` projection and marks a unit dispatchable only when both its BP08 unit profile permits dispatch and BP09 returns `dispatch_eligible = true`. NPC dispatch can no longer select a unit based only on staffing and operational status while vehicle/device/resource readiness is missing or denied. The regression suite adds both negative (resource-unready) and positive (resource-ready) selection tests. The NPC factory remains read-only; persistent deployment lifecycle remains owned by BP11/BP08. Python and disposable PostgreSQL validation are pending. Production Neon remains unchanged.

## BP05 — Chief renewal identity and decision acceptance (2026-11-30)

The BP05 disposable PostgreSQL fixture now exercises both unbound-NPC and player-bound incumbent decision paths against the existing sw_police.record_chief_term_event(...) writer. It verifies incumbent acceptance and rejection, exact idempotent replay, rejection of a different player's principal, rejection of a player-bound incumbent's personnel UUID, rejection without a prior offer, and conflicting source-reference/idempotency-key replay. The fixture preserves the existing NPC acceptance path and rolls back each isolated decision scenario so the same synthetic Chief term can be safely reused. [BP05 workflow 46422730297](https://github.com/Joshuaogri/saltwater/actions/runs/46422730297) passed, including the expanded Chief renewal acceptance step. Commit: [3b7eb677](https://github.com/Joshuaogri/saltwater/commit/3b7eb677f5f35d068f61cbd4047c537d1751aeed). Production Neon remains unchanged.

## BP05 — coordinated reorganisation rollback and concurrency acceptance (2026-11-30)

The disposable PostgreSQL acceptance fixture injects a failure at the final function-coverage supersession write after the coordinated writer has already written earlier structure, ownership, reporting, coverage and support records. It confirms that the transaction leaves no partial structure version, reorganisation header, item ledger, ownership transfer, reporting history, replacement coverage or support records. A separate disposable fixture opens independent PostgreSQL sessions to race identical requests and different competing requests: identical retries return one canonical event and one consistent ledger; competing requests produce one committed winner and one expected rejection, with no partial loser records. [BP05 workflow 46424397021](https://github.com/Joshuaogri/saltwater/actions/runs/46424397021) passed all steps, including both acceptance paths. The workflow uses only its disposable PostgreSQL 16 service; production Neon remains unchanged.

## BP05 — atomic coordinated organisational reorganisation (2026-11-29)

Proposals `0062`/`0069` and migrations `0068`/`0069` implement `sw_police.apply_coordinated_organisation_reorganisation(...)`. The command requires a running/player-present simulation at the exact committed tick and a BP30 governance decision authorising the actor, action and exact police-service scope. Its canonical manifest supports independent position-definition and authorised-post ownership transfers, immutable function-coverage replacement, component-parent version changes, component-to-component reporting-link replacement and post-to-post reporting-link replacement.

Component versions and old reporting relationships are preserved. Reparenting creates a new component version; component links use the existing termination ledger; post reporting uses a new append-only termination ledger and tick-aware `position_reporting_at_tick(tick)` resolver. Stable position, post and personnel references are not recreated. An ordered immutable reorganisation-item ledger records all manifest item types under one canonical event, structure version, SHA-256 manifest digest and effective tick. The operation is atomic; identical replay is idempotent and conflicting replay fails. Direct ledger writes remain unavailable to game roles.

**Verification:** full BP05 disposable PostgreSQL workflow [46291419962](https://github.com/Joshuaogri/saltwater/actions/runs/46291419962) passed all steps, including the combined ownership/function/hierarchy/component-reporting/post-reporting acceptance, existing BP05 suites and the BP07 NPC retirement positive path. Production Neon is unchanged; migrations 0068 and 0069 are source-only.

**Still outstanding:** complete dependency reconciliation; the full cycle/omission/duplicate negative-path matrix; historical BP03 life/scope eligibility; player/NPC decision routing and NPC decision policy; and atomic acceptance/rejection-to-vacancy/successor lifecycle. Player/NPC renewal decision attribution, acceptance, rejection, replay and negative identity/provenance cases have passing disposable PostgreSQL coverage in [BP05 workflow 46422730297](https://github.com/Joshuaogri/saltwater/actions/runs/46422730297), committed as [3b7eb677](https://github.com/Joshuaogri/saltwater/commit/3b7eb677f5f35d068f61cbd4047c537d1751aeed). Coordinated-reorganisation late-failure rollback and independent-session duplicate/competing request concurrency now also pass in [BP05 workflow 46424397021](https://github.com/Joshuaogri/saltwater/actions/runs/46424397021); see the acceptance commits [0761d14d](https://github.com/Joshuaogri/saltwater/commit/0761d14d8ce7347638d797bc9efba82921c0cb9b) and [44f1e942](https://github.com/Joshuaogri/saltwater/commit/44f1e942fa7b821bb83bc3c9f750f75ec4457107). These tests do not yet verify the NPC decision policy or successor appointment transitions. BP06/BP08/BP42 temporal-reader integrations have since landed for the verified readers and should not be described as wholly pending; remaining consumers and the full cross-blueprint matrix still require audit. BP05 remains **PARTIAL**.

## BP05 — coordinated reorganisation ownership-model correction (2026-11-29)

A source-level review of the canonical establishment found that position definitions are reusable catalogue entries: the same position identity can support authorised posts across multiple components. The BP05 reorganisation contract has therefore been corrected to distinguish position-definition ownership from individual authorised-post ownership. Posts may move independently while retaining their stable position reference, slot, status, occupancy and downstream personnel/unit links. The writer validates these dimensions independently and now supports their separate historical transfers. This correction prevents valid baseline arrangements from being rejected or posts from moving unintentionally. Contract correction commit: `9d06fbd79fb206e5db8c4f0826e0ca731025892a`. Production Neon remains unchanged.

## BP05 — committed-tick structural execution guard (2026-11-29)

Proposal `0058` and migration `0064` add a final-write runtime guard to the controlled organisational structure-change event. The guard locks the runtime singleton and permits the change only when the simulation is running, the player is present, and the requested effective tick exactly equals the committed world tick. Because the event insert is the final write in the existing transaction, a paused/absent/future/past request rolls back every preceding component-version and reporting-link write. The disposable structural acceptance now advances its synthetic clock one tick at a time and tests running, paused, player-absent and future-effective rejection. BP05 remains PARTIAL; this closes the paused-clock/effective-time gap for the single-component writer only. Coordinated multi-component migration, BP30 authority-record resolution and cross-blueprint acceptance remain open. Focused BP05 disposable verification passed in [run 46286439167](https://github.com/Joshuaogri/saltwater/actions/runs/46286439167), and the full Python regression passed in [run 46286439103](https://github.com/Joshuaogri/saltwater/actions/runs/46286439103), both at source commit `6fc8cb7b16098f6a0bc329c8b0d7e3a75977554b`. Production Neon remains unchanged.

## BP05 — automatic final-tick Chief renewal offer scheduling (2026-11-30)

Added `runtime/bp05_chief_term_scheduler.py` with a PostgreSQL term registrar and a `police_chief` schedule handler. The registrar schedules each unresolved Chief term at `ends_at_tick_exclusive - 1`, with an idempotent schedule key and exact-tick expiry. The handler records only the `renewal_offered` lifecycle event through the existing controlled writer; it never chooses a player's answer or invents an NPC decision. The police tick coordinator now runs the Chief registrar alongside mandatory-retirement scheduling and holds the clock at the same tick if offer recording fails. The player application wires both police schedule handlers into the scheduler; this also corrects the prior handler-map copy issue that left the retirement handler unwired. Python unit and application-composition tests passed in [Python regression 46425659389](https://github.com/Joshuaogri/saltwater/actions/runs/46425659389). The disposable PostgreSQL fixture verifies `police_chief` schedule registration, exact final-tick expiry, idempotent registration and the offer event in [BP05 workflow 46425659258](https://github.com/Joshuaogri/saltwater/actions/runs/46425659258). Commits: [7fe609f7](https://github.com/Joshuaogri/saltwater/commit/7fe609f72204d12717230f76943819839be32ed5) and [1beede51](https://github.com/Joshuaogri/saltwater/commit/1beede51241b34727b9c61fe506cbbc5ee6d8b01). Production Neon remains unchanged.

## BP05 — Police architecture status and five-year Chief tenure (2026-11-29)

Saltwater has a defined and tested police organisational architecture: 1 Police Service, 4 command portfolios, 12 divisions, 31 operational/support units, 48 organisational components, 47 reporting relationships, 9 substantive ranks, 24 positions and 500 authorised posts (initially vacant). BP05 is **PARTIAL, not complete**: structural baseline, reporting/function controls, non-Chief succession/acting command, organisational handover, controlled single-component structure changes, BP37-backed service-year input, and persistent Chief interview assessments/candidate snapshot are implemented and have disposable/Python acceptance evidence.

**New binding Chief rule:** each Police Chief appointment lasts five years. On its final day the incumbent is offered a renewable further five years; a player-controlled Chief decides personally, while an NPC-controlled Chief uses the NPC decision system. Acceptance creates a consecutive term; rejection vacates the post and invokes the ordinary Chief-selection process. The offer/decision repeats every five years with no fixed renewal limit. This never extends the 35-year compulsory police-service retirement boundary. See BP-05 section 6.6 and the BP05 NPC operating contract.

**Remaining BP05 work:** full multi-component dependency, cycle/omission/duplicate negative-path acceptance; player/NPC decision routing and NPC decision policy; atomic renewal/rejection-to-vacancy/successor lifecycle; historical BP03 life/scope eligibility; mandatory-retirement precedence; and the complete cross-blueprint BP05 acceptance matrix. Atomic initial appointment-to-term creation and the controlled term lifecycle event writer are implemented. The single-component structure writer now enforces committed-tick/running/player-present execution. The current completion audit records detailed owners and evidence. Latest focused verification: [disposable PostgreSQL acceptance 46270813423](https://github.com/Joshuaogri/saltwater/actions/runs/46270813423) and [Python regression 46270813395](https://github.com/Joshuaogri/saltwater/actions/runs/46270813395). Production Neon remains unchanged.


## BP07 — Police Chief retirement acceptance (2026-11-29)

Extended the disposable full NPC retirement transaction fixture to create a synthetic incumbent occupying Saltwater's canonical `SWPS-POS-CHIEF` authorised post. The fixture seeds the Chief's BP06 service appointment and BP07 career at tick 0, advances the synthetic BP37 clock to the 35-year boundary, then executes the same mandatory-retirement writer. It verifies the Chief's service and career end and the canonical Chief post becomes vacant at tick 35; no Chief-specific exemption or tenure extension is applied. The full BP05 disposable PostgreSQL workflow passed in [run 46269484012](https://github.com/Joshuaogri/saltwater/actions/runs/46269484012). All NPC identities and the calendar remain disposable test fixtures. Production Neon remains untouched.
## BP07 — Full NPC retirement transaction verified (2026-11-29)

The disposable PostgreSQL integration now creates a complete synthetic NPC record across BP03, BP06, BP07 and BP08, activates a test-only BP37 calendar, and executes `sw_police.retire_career_at_tick` at its synthetic 35-year boundary. It verifies early and late rejection, temporal-configuration mismatch rejection, BP06 service retirement, BP07 career termination, append-only `career_ended` history, post vacancy at/after the boundary, BP08 unit-membership closure and idempotent replay. The full BP05/BP07 disposable workflow passed in [run 46268737909](https://github.com/Joshuaogri/saltwater/actions/runs/46268737909); the Python regression passed in [run 46268741508](https://github.com/Joshuaogri/saltwater/actions/runs/46268741508). The test calendar and NPC are disposable fixtures, not Saltwater canon. The retirement writer now closes active BP08 unit memberships at the same tick as BP06/BP07 retirement. Structured service-credit rules and selection of the actual Saltwater calendar remain open. Production Neon remains untouched; no migrations deployed.

## BP05 — Police Architecture extension (2026-11-29)

The BP05 baseline is verified at 1 Police Service, 4 command portfolios, 12 divisions, 31 units, 48 organisational components, 47 parent reporting relationships, 9 substantive ranks, 24 position definitions and 500 authorised posts (all initially vacant). Follow-on proposal `0041_bp05_architecture_relationships_and_functional_coverage.sql` adds effective-tick reporting snapshots, hierarchy-cycle and overlapping-link rejection, immutable structure-change provenance, and accountable owner/performer/supervisor coverage for all 16 functional domains, plus 499 post-level line-management links (one supervisor for each non-Chief post). Disposable PostgreSQL baseline, architecture-control, command-succession and controlled structure-change acceptance all passed in [BP05 workflow 46202288387](https://github.com/Joshuaogri/saltwater/actions/runs/46202288387). Proposal `0042_bp05_command_succession_and_acting_command.sql` implements non-Chief command succession and time-limited acting command authority. Proposal `0043_bp05_controlled_structure_change_writer.sql` adds idempotent, effective-dated single-component rename/reparent/suspend/reactivate/close commands with immutable provenance, historical reporting-link termination and impact-manifest safeguards. Both new acceptance suites passed in that focused BP05 disposable workflow. Positive-path NPC personnel/career/appointment fixtures passed in [focused BP05 workflow 46203068324](https://github.com/Joshuaogri/saltwater/actions/runs/46203068324). Complex multi-component reorganisation and cross-blueprint authority resolution remain open. Other remaining integrations include post/personnel reconciliation, staffing, operational authority, security, simulation-time enforcement and Chief-selection persistence. See [BP05 architecture completion audit](docs/implementation/BP05-architecture-completion-audit-2026-11-29.md). Production Neon remains unchanged; 0 MB uploaded.

# Saltwater

## BP05 — Police Chief top-three rank shortlist rule (2026-11-28)

The Police Chief selection policy and deterministic selector shortlist the **three highest substantive-ranked serving officers** from the first non-empty service-year cohort in the order 35, 34, 33, 32, 31, 30. Performance scores cannot displace a higher-ranked officer from the shortlist. The shortlisted officers are interviewed on six dimensions; interview results determine the appointment, with substantive rank and stable personnel identity used only to resolve an interview-score tie. If no officer has reached 30 years, the highest-ranked serving officer remains the fallback. The selector remains a pure decision function pending authoritative BP06/BP07 service-year and assessment integration. No production Neon changes; 0 MB uploaded.

## BP05 Police Chief selection — personnel data integration audit (2026-11-28)

The BP05 NPC selector is implemented as a pure decision function, but it is not yet connected to an authoritative database snapshot. The source audit confirms BP06 service engagement and service-number history, and BP07 effective-dated rank assignments/current-rank view. A safe live adapter still depends on BP07's tested service-year calculation and authoritative six-dimension interview assessment records. BP05's numeric substantive-rank ordering and separation of rank from the Chief position are verified. No service-year tick conversion or assessment values have been invented. The full field mapping and remaining dependencies are recorded in [the BP05 candidate data integration audit](docs/implementation/BP05-chief-selection-data-integration-audit-2026-11-28.md). No production Neon changes; 0 MB uploaded.

## BP07 — 35-year compulsory retirement alignment (2026-11-28)

A source audit found an obsolete Police Chief retirement exception in the BP07 career blueprint. It contradicted the binding BP05 rule that every police officer, including the Chief, retires on completing 35 years of service. BP07 section 8.2 has been corrected: there is no Chief extension, additional term or service pause. The BP05 rank source is also verified: `sw_police.rank_definition.rank_order` is the unique 1–9 seniority ordering. The BP05 integration audit records the remaining blocker: BP37 has not yet defined a fictional calendar or tick-to-year conversion, and BP07 has not yet implemented a service-year projection or authoritative performance-assessment store. A regression test now confirms year 35 is eligible and year 36 is rejected. No production Neon changes; 0 MB uploaded.

## BP05 Chief selection — CI fixture correction (2026-11-28)

The corrected selector suite contains 18 tests, including the three-highest-substantive-rank shortlist rule. Python regression run 46199563675 completed successfully. The selector logic is deterministic and pure; disposable PostgreSQL validation remains separate. Production Neon remains untouched (0 MB uploaded).

## BP05 — Chief post eligibility aligned with selection rules (2026-11-28)

The Chief of Police position now accepts serving sworn officers across substantive rank orders 1–9. Selection is an appointment to the Chief position and does not automatically promote the officer or rewrite their substantive rank; service-wide command authority derives from the position. This resolves the mismatch between the cohort/performance selection policy and the prior rank-9-only post eligibility. The disposable PostgreSQL acceptance test asserts this range. No production Neon changes; 0 MB uploaded.

## Current division status

- **BP03 — COMPLETE:** design/source acceptance passed 23/23 lightweight checks; full relational population materialisation remains a separate operational activity.
- **BP04 — COMPLETE / VERIFIED:** source/gameplay acceptance passed all 48 criteria (**48 PASS / 0 PARTIAL / 0 BLOCKED / 0 NOT VERIFIED / 0 FAIL**). The accepted release is for the single-player NPC simulation. Production Neon migration/import remains separate and has not been applied.

## BP03 production deployment preparation — migrations 0048–0054 (2026-11-28)

Migrations `0048_universal_name_registry.sql` through `0054_bp03_person_knowledge_boundaries.sql` are authored on `main`; all remain un-applied in production and require the complete deployment preflight and review. Migration 0048 adapts proposal 0009 into the production migration sequence, adds fail-closed checks for the 0040 execution roles and BP02/BP03/BP04 prerequisite relations, validates `pg_trgm` extension placement, removes the proposal's premature storage-operation success write, removes `public` from the generation-preflight function search path, and explicitly revokes direct table/sequence access. It preserves immutable name reservations and event history, atomic reservations, versioned normalisation, exact/near-duplicate checks and controlled generation-manifest preflight. Initial typed adapters are geography and person only; BP04 and other SW-UNS entity adapters remain outstanding. Static source review only; no PostgreSQL execution and no production Neon write occurred.

- Migration 0048 source: **33,073 bytes / 0.033 MB**.
- Working SQL package after 0050: **241,184 bytes / 0.241 MB**.
- Accepted BP03 compressed data: **511,826 bytes / 0.512 MB**.
- Combined source package after 0050: **753,010 bytes / 0.753 MB**.
- Projected Neon storage growth: **not yet measured**; no upload has occurred.

## BP03 production deployment preparation — qualification union migration 0049 authored (2026-11-28)

Migration `0049_bp03_population_qualification_union.sql` is on `main`. It adapts proposal 0010 and follows 0041/0048. It adds three independently tracked population qualifications (usual resident, physically present, active police service) counted as a distinct-person union under the former 10,000 cap (historical; superseded by SW-CANON-003); append-only qualification history; population summary; and controlled canonical person creation, qualification and death transitions. The preflight requires empty person and population-state tables and exactly one zeroed population-counter row, because legacy scope categories cannot be inferred. The person-creation writer serializes source references with a transaction advisory lock. Trigger writers use fixed-search-path SECURITY DEFINER functions; direct history access is read-only and write functions are command-role-only. Static source review only; no PostgreSQL execution and no Neon write occurred.

- Migration 0049 source: **18,434 bytes / 0.018 MB**.
- Working SQL package: **248,300 bytes / 0.248 MB**.
- Accepted BP03 compressed data: **511,826 bytes / 0.512 MB**.
- Combined source package: **760,126 bytes / 0.760 MB**.
- Projected Neon storage growth: **not measured**; production upload remains **0 MB**.

## BP03 production deployment preparation — person residence migration 0050 authored (2026-11-28)

Migration `0050_bp03_person_residence.sql` is on `main`. It adapts proposal 0034 to link a canonical BP03 person to an active BP02 gameplay address, preserving current and ended residence intervals, effective ticks, source references, actor/reason provenance and immutable residence history. Set/end operations emit `POPULATION_STATE_CHANGED` events and update the usual-resident qualification through migration 0049's controlled writer. Preflight checks execution roles, BP02 address schema/columns, BP03 person/population/runtime/event relations and required event type. Person-row and source-reference locks serialize concurrent assignments and endings. Direct table writes are revoked from both game roles; the read-only role receives SELECT and the command role receives only the two writer functions. Migration 0049's malformed PL/pgSQL dollar-quote delimiters were discovered during dependency review and corrected before 0050 was committed. Static source checks only; no PostgreSQL execution and no Neon write occurred.

- Migration 0050 source: **12,130 bytes / 0.012 MB**.
- Working SQL package: **248,300 bytes / 0.248 MB**.
- Accepted BP03 compressed data: **511,826 bytes / 0.512 MB**.
- Combined source package: **760,126 bytes / 0.760 MB**.
- Projected Neon storage growth: **not measured**; production upload remains **0 MB**.

## BP03 production deployment preparation — household membership migration 0051 authored (2026-11-28)

Migration `0051_bp03_household_membership.sql` is committed on `main`. It adds an evidence-adjudicated BP04/BP02 address crosswalk, current household/dwelling records, household membership, event provenance and immutable history. The proposal's `source_record` references were removed because the BP04 phase-one property/address schema does not define those columns. The crosswalk requires explicit evidence and actor provenance; no fuzzy address matching or automatic parcel inference is claimed. Household creation requires an active residential BP04 unit and an existing crosswalk; membership requires a living usual resident with a current residence matching the BP04/BP02 link. Candidate dwelling allocations do not create household or occupancy facts. Static source review only; no PostgreSQL execution and no production Neon write. The migration depends on the earlier BP04 core schema and cannot run against the current live snapshot before those BP04 relations exist.

- Migration 0051 source: **25,124 bytes / 0.025 MB**.
- Working SQL package: **248,300 bytes / 0.248 MB**.
- Accepted BP03 compressed data: **511,826 bytes / 0.512 MB**.
- Combined source package: **760,126 bytes / 0.760 MB**.
- Projected Neon storage growth: **not measured**; production upload remains **0 MB**.

## Historical development notes

The dated BP04 progress entries below are retained as a chronological record of earlier implementation checkpoints. Any interim criterion counts or BP04 labels such as `PARTIAL`, `IN_PROGRESS`, `NOT COMPLETE` or “remains in progress” describe the state at that historical checkpoint only; they are superseded by the current completion status above and the [final 48/48 acceptance audit](docs/implementation/BP04-strict-acceptance-audit-2026-11-26.md). They do not indicate that final acceptance was reversed.

## BP04 AC-A04 global name inventory and representative reservation — passed (2026-11-28)

The focused acceptance workflow [46181712036](https://github.com/Joshuaogri/saltwater/actions/runs/46181712036) passed on `main`. It audited the complete BP04 property, building, premises and organisation source collections in memory: 420/420 properties, 1,474/1,474 buildings, 27,730/27,730 premises and 824/824 organisations had canonical names (100% coverage in each domain), with no normalized exact-name duplicates across those four domains. Representative canonical reservations for all four BP04 entity classes passed against disposable PostgreSQL, including idempotency, searchability and exact/near-duplicate cross-domain rejection against business names. The separate 20,000-business-name reservation suite remains passed.

AC-A04 remains **PARTIAL**, not PASS, because the complete adopted-canonical-name reconciliation across every SW-UNS-001 domain is still outstanding. Full-volume property/organisation database materialisation is deferred as a performance test. Retained evidence: [BP04 global name inventory and representative reservation acceptance](docs/implementation/test-evidence/BP04-global-name-inventory-and-representative-reservation-acceptance-0001.md). The strict audit remains **31 PASS / 17 PARTIAL / 0 BLOCKED / 0 NOT VERIFIED / 0 FAIL**. No production Neon writes, migrations or seeds were performed.

## BP04 AC-G02 organisation/facility reconciliation — partial progress (2026-11-28)

Added a fail-closed reconciliation component for organisation, facility, service, supplier-dependency and service-event identities and links. It rejects duplicate IDs and unresolved references and reports distinct counts, resolved links and drift totals without mutating source records. The complete focused business-registry audit suite passed 33 tests in [workflow 46178337187](https://github.com/Joshuaogri/saltwater/actions/runs/46178337187). Retained evidence: `docs/implementation/test-evidence/BP04-organisation-facility-reconciliation-acceptance-0001.md`. AC-G02 remains PARTIAL until the component is wired to the complete canonical organisation/facility source inventory and wider all-register reconciliation.

## BP04 AC-B06 historical incident-location immutability — passed (2026-11-28)

The incident acceptance test rejects updates and deletes to historical location records and confirms that the original raw description, canonical location reference and address source reference remain unchanged. AC-B06 is PASS in [workflow 46176507394](https://github.com/Joshuaogri/saltwater/actions/runs/46176507394). The current strict audit snapshot is **31 PASS / 17 PARTIAL / 0 BLOCKED / 0 NOT VERIFIED / 0 FAIL**. The criterion-to-test register has been updated. No production Neon write occurred.

## BP04 AC-F03 business-presence inference — passed (2026-11-28)

The disposable PostgreSQL acceptance test passed on PostgreSQL 16 and 18 in [workflow 46176623269](https://github.com/Joshuaogri/saltwater/actions/runs/46176623269). Seven registered/address-linked businesses with no operational observations produce no operational-event history and remain `unknown` / `not_observed`; registration and address therefore do not establish actual trading or historical presence. AC-F03 is now PASS. At that point the strict audit stood at **30 PASS / 18 PARTIAL / 0 BLOCKED / 0 NOT VERIFIED / 0 FAIL**; the current snapshot is maintained in the latest BP04 acceptance update above. Evidence: `tests/pkg001/bp04_business_operational_state_acceptance.sql` and [BP04 business-presence inference acceptance](docs/implementation/test-evidence/BP04-business-presence-inference-acceptance-0001.md). No production Neon write occurred.

## BP04 AC-E03 schedule-versus-actual-state acceptance — passed (2026-11-28)

The existing PostgreSQL 16/18 business and facility operational-state acceptance proves that schedules and timetables are plans, not evidence of actual opening or availability. Without an observation, actual state remains `unknown`; explicit operational events establish opening, closure, restoration and capacity changes. Coverage includes seven business sectors and seven facility classes. AC-E03 is now PASS. The strict 48-criterion BP04 audit stands at **25 PASS / 17 PARTIAL / 1 BLOCKED / 5 NOT VERIFIED / 0 FAIL**. Evidence: [workflow 46149069870](https://github.com/Joshuaogri/saltwater/actions/runs/46149069870) and [retained business/organisation operations acceptance](docs/implementation/test-evidence/BP04-business-organisation-operations-acceptance-0001.md). No production Neon write occurred.

## BP04 AC-D05 off-map organisation containment — passed (2026-11-28)

A disposable PostgreSQL test passed on versions 16 and 18. It snapshots all BP02 geography and BP03 people tables, adds an off-map external-supplier organisation reference, and confirms that no playable geography or population rows are created. AC-D05 is now PASS. The strict BP04 audit stands at **24 PASS / 18 PARTIAL / 1 BLOCKED / 5 NOT VERIFIED / 0 FAIL**. Evidence: [BP04 off-map organisation containment](docs/implementation/test-evidence/BP04-off-map-organisation-containment-acceptance-0001.md). No production Neon write occurred.

## BP04 AC-D02 public-authority separation — passed (2026-11-28)

A dedicated disposable PostgreSQL acceptance test passed on PostgreSQL 16 and 18. An organisation labelled `public_authority` does not gain public powers from its organisation record: the BP04 identity schema has no authority-bearing columns or authority-grant register. AC-D02 is now PASS. The strict 48-criterion BP04 audit stands at **23 PASS / 18 PARTIAL / 1 BLOCKED / 6 NOT VERIFIED / 0 FAIL**. Evidence: [BP04 public-authority separation](docs/implementation/test-evidence/BP04-public-authority-separation-acceptance-0001.md). No production Neon write occurred.

## BP04 business and organisation operations — cross-version acceptance passed (2026-11-28)

The implemented business/facility operational-state foundation passed on both PostgreSQL 16 and 18 in [workflow 46149069870](https://github.com/Joshuaogri/saltwater/actions/runs/46149069870). All three suites passed on both versions: organisation/facility/healthcare/transport/dependency interfaces; actual service availability, capacity and temporary closure; and business schedules versus actual opening, closure, restoration and capacity. The business suite covers seven sectors; the facility suite covers seven facility classes. Full record: [BP04 business and organisation operations acceptance](docs/implementation/test-evidence/BP04-business-organisation-operations-acceptance-0001.md). This closes the operational-state foundation, not the separate remaining strict-audit criteria for authority separation, dependency propagation, stock/supplier event ledgers, lifecycle attribution or staff attendance. No production Neon write occurred.

## BP03 production deployment preparation (2026-11-28)

Read-only inspection confirmed that production Neon currently contains BP02 geography but no BP03 people/residence records or BP04 property archive. The BP03 deployment plan preserves existing migrations 0001–0039 and proposes a dependency-ordered production sequence 0040–0055. Migrations [0040 game execution roles](db/migrations/0040_game_execution_roles.sql) (1,243 bytes), [0041 runtime/population foundation](db/migrations/0041_runtime_population_foundation.sql) (22,166 bytes), [0042 actor/session authorization](db/migrations/0042_actor_session_authorization.sql) (9,097 bytes), [0043 single-player recruit entry](db/migrations/0043_single_player_recruit_entry.sql) (17,344 bytes), [0044 player identity activation](db/migrations/0044_player_identity_activation.sql) (6,048 bytes), [0045 BP37 tick scheduling](db/migrations/0045_bp37_tick_scheduling.sql) (16,170 bytes), [0046 BP35 event dispatch](db/migrations/0046_bp35_event_dispatch.sql) (20,261 bytes) and [0047 BP39 checkpoint/recovery](db/migrations/0047_bp39_checkpoint_recovery.sql) (29,564 bytes) are authored on `main`. Migration 0043 enforces one human player profile, NPCs receive no login accounts, and legacy recruit acceptance checked the former 10,000 ceiling; current admission is uncapped under SW-CANON-003 and records canonical person, police-service and lifecycle events. Migration 0044 binds the sole active player principal/profile to exactly one canonical person resolved through an accepted active recruit career; bindings are immutable and the trusted authentication/session integration must invoke the invoker-rights function transactionally; 0044 does not issue credentials or sessions. Migration 0045 adds deterministic due-tick scheduling, idempotent creation, claim tokens, retries, recurring schedules and lifecycle event history. Migration 0046 adds deterministic event intake/dispatch, handler/schema versions, idempotency, causal prerequisites, bounded retries, quarantine and immutable attempt history. Migration 0047 adds immutable checkpoint consistency manifests and audited recovery of abandoned BP35 event claims. The manifest is not a database backup/export; capture requires a paused/frozen runtime and no active player. BP37 schedule claims deliberately block BP35 claim recovery and still need their own recovery path. Only validated SECURITY DEFINER entry points are executable by the NOLOGIN `sw_game_command` role; internal tables and helpers are not directly accessible. Live inspection found both execution roles absent and `pg_trgm` available but not installed. Migrations 0048–0053 are authored on `main` and still require production review; migrations 0054–0055 remain to be converted. No Neon migration or import has been applied. The accepted compressed BP03 source package is 511,826 bytes (**0.512 MB**): 9,000 civilian candidates, 500 police-person candidates and 9,000 dwelling allocations. The current working SQL set is 253,346 bytes (**0.253 MB**): migrations 0040–0053 plus two remaining proposal sources (0038–0039). Combined SQL and data source package is 765,172 bytes (**0.765 MB**). These are source sizes, not estimated database growth; Neon storage increase must be measured before any upload. See [BP03 production deployment preparation](docs/implementation/BP03-production-deployment-preparation-2026-11-28.md).

## BP03 population and individual simulation — design/source acceptance passed (2026-11-28)

BP03 design and source acceptance are complete. The lightweight acceptance workflow [passed 23/23 tests](https://github.com/Joshuaogri/saltwater/actions/runs/46172452301), verifying the 9,000 civilian and 500 police-subset candidate identities, deterministic manifests, 9,500-person opening arithmetic; no population admission cap applies under SW-CANON-003, and a one-to-one 9,000-resident allocation to unique active dwellings with BP02/BP04 provenance. Existing disposable PostgreSQL runs separately passed the integrated 9,500-person opening world, former 10,000-person final-slot boundary test (historical; superseded), SW-UNS identity reservations and focused individual-simulation/residence/household checks.

The 9,000-row relational residence materialisation is deferred to a later operational integration run; it is not a BP03 design/source-completion blocker. Production Neon provisioning remains separate and has not been performed or authorised. Full evidence: [BP03 lightweight source acceptance](docs/implementation/test-evidence/BP03-lightweight-source-acceptance-0001.md) and [BP03 division specification](docs/blueprint/divisions/BP-03-POPULATION-AND-INDIVIDUAL-SIMULATION.md).

## BP04 naming acceptance policy — practical 90% threshold (2026-11-28)

Generated fictional names are accepted when at least 90% of a reviewed sample are plausible and usable. Minor awkward wording, stylistic repetition or a small number of imperfect names are not release blockers and do not trigger another exhaustive renaming cycle. Stable entity IDs, non-empty names, source lineage and protection against exact identity collisions remain required; obvious unusable names can be corrected opportunistically. Business-world development proceeds without waiting for subjective naming perfection. The 20,000 business public-name reservation stage has passed; the remaining property/building/premises/organisation reservation check is treated as a bounded implementation check, not a reason to hold up business gameplay. No production Neon writes are implied.


## BP04 canonical property/business stack rebuild — passed (2026-11-28)

The full sequential property/business rebuild passed on GitHub Actions [run 46166467165](https://github.com/Joshuaogri/saltwater/actions/runs/46166467165), then published the consistent compressed dataset snapshot directly to `main` in commit [3a71d4988bf31af35c044584c062c6f12f2f0f64](https://github.com/Joshuaogri/saltwater/commit/3a71d4988bf31af35c044584c062c6f12f2f0f64). All stages passed: physical asset inventory; canonical property world; business registry and operations; ownership and utilities; maintenance, security and valuation; development, lifecycle and rights; insurance, facilities and estate audit; compression; global SW-UNS cross-domain reconciliation; and single-snapshot publication. The reproducible global-name reconciliation tests passed all four tests. The repository now stores the property/business datasets as compressed `.json.gz` archives. This is GitHub source-data publication and disposable acceptance only; no production Neon migration, import or write occurred.

The separate persistent database-backed reservation workflow is still running; its result is not inferred from the property-stack pass. BP04 remains IN_PROGRESS until the complete 48-criterion audit is closed.


## Binding single-player NPC-world rule

Saltwater has exactly one human player: the user, who controls one individual police officer. Every other person is an NPC, including all other officers, commanders, staff, residents, business owners, officials, suspects, witnesses and criminals. There are no other human players or player-controlled factions. NPCs maintain persistent identities, roles, knowledge boundaries, routines and relationships; they make decisions and interact with one another and the world autonomously. The simulation responds to the player's actions while preserving NPC agency and causal continuity. This rule applies across all 44 active blueprint divisions.

The binding rule is recorded in the [Saltwater Master Blueprint](docs/blueprint/SALTWATER-MASTER-BLUEPRINT.md).

### BP04 single-player engine-owned record boundary

The user is the only human player. NPCs are simulated entities, not separate accounts or independent database writers. The simulation engine is the sole writer of authoritative game records: player commands and NPC-generated events are validated and persisted through engine-controlled state transitions. No manual NPC record administration or multiplayer business/organisation workflow is part of the game. BP04 closeout reuses existing accepted evidence and does not add tests merely to enumerate hypothetical NPC permutations. See the [BP04 single-player mutation boundary and closeout decision](docs/blueprint/divisions/BP-04-BUILT-WORLD-PROPERTY-BUSINESSES-ORGANISATIONS.md) and [current 48-criterion audit](docs/implementation/BP04-strict-acceptance-audit-2026-11-26.md).

## BP04 property security/access correction — passed (2026-11-28)

The organisation access generator now selects only occupancies with a canonical business occupant, preventing non-business occupancies on the same unit from being selected as the source of a business access assignment. The focused security/access build regenerated and persisted the corrected dataset on `main`; its regression tests passed in [workflow 46165014906](https://github.com/Joshuaogri/saltwater/actions/runs/46165014906). The full Python regression suite also passed in [workflow 46165014895](https://github.com/Joshuaogri/saltwater/actions/runs/46165014895). No production Neon write occurred.

## BP04 spatial integration — accepted (2026-11-28)

BP02 canonical gameplay geography is released and BP04 is explicitly bound to it:

- 420/420 BP04 properties link to BP02 canonical parcel IDs.
- 420/420 BP04 primary addresses link to BP02 canonical address IDs.
- 2,948 building access points bind to BP02 locators; 36 additional BP04 site entrances use the BP02 local coordinate reference.
- All 2,984 BP04 access locators have stable IDs, spatial coordinates, active canonical state and effective dates.
- BP04 player/police lookup exposes the canonical BP02 IDs and access-point state.

Acceptance evidence:
- [BP02 full parcel/address/access audit — PASS](https://github.com/Joshuaogri/saltwater/actions/runs/46144797735)
- [Property-world generation and regression — PASS](https://github.com/Joshuaogri/saltwater/actions/runs/46143969167)
- [BP04 110-table disposable PostgreSQL 16/18 workflow — PASS](https://github.com/Joshuaogri/saltwater/actions/runs/46145689458)
- [Full Python regression suite — PASS](https://github.com/Joshuaogri/saltwater/actions/runs/46145689461)

The BP04 design decisions are resolved. NPCs make ordinary fictional decisions autonomously; no human-player approval gates are used for routine in-game activity. Production Neon writes remain separate and were not performed.

**BP04 source/gameplay acceptance is COMPLETE:** all 48 strict criteria pass (**48 PASS / 0 PARTIAL / 0 BLOCKED / 0 NOT VERIFIED / 0 FAIL**). The final G04 closeout reuses the existing full 113-table typed PostgreSQL 16/18 storage run; no new test matrix was added. Production Neon migrations/import remain a separate release action and have not been applied.

**BP04 NPC ownership/tenancy update — 2026-11-28:** the tenure generator now creates independent tenant/operator business pairs across every generated unit class while retaining self-operated cases. Both direct-owner and third-party manager appointments remain represented. The canonical tenure archive was regenerated on `main`; all 14 focused tests passed in [workflow 46145870349](https://github.com/Joshuaogri/saltwater/actions/runs/46145870349). AC-C01 remains PARTIAL because independent landlord/title-holder and occupant/tenant combinations still need broader coverage. No production Neon write occurred.


## BP04 spatial integration — passed (2026-11-28)

BP02 full parcel/address/access acceptance [run 46144797735](https://github.com/Joshuaogri/saltwater/actions/runs/46144797735) passed on 2026-11-28. It released 420/420 canonical parcels and addresses, 2,948 operational access points, and 2,984 BP04 access locators with effective dates; all structural checks passed, all five frontage exceptions received geometry dispositions, and zero address-road-access exceptions remain unresolved. The run performed no database or Neon write. BP04 criteria AC-B01 and AC-B05 are now PASS. At the time of this spatial-release update, the strict audit recorded 18 PASS, 15 PARTIAL, 1 BLOCKED and 14 NOT VERIFIED; that is a historical snapshot, superseded by the current criterion counts at the top of this README. No production Neon write occurred.

## BP04 competing title-transfer acceptance — passed on PostgreSQL 16/18 (2026-11-28)

Added a real two-session race test for two different title transfers that both expect the same current proprietor. Exactly one succeeds; the registered proprietor, ownership interest, current property-interest record and property-rights schedule all resolve to the winning owner. The existing landlord, tenant, operator, physical occupant and primary business-unit link remain unchanged. The test cleans up its disposable organisation/title fixture so the archive-only importer retains its empty organisation baseline. The full [95-table BP04 disposable workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46138418805) passed on PostgreSQL 16 and 18, including schema/lifecycle acceptance, concurrency, 10k lookup benchmark, archive import, gameplay lookup and repeat-import storage stability. No production Neon write occurred. A further revoked-right regression proves a revoked subletting permission cannot create a new occupancy relationship and does not silently alter existing physical occupancy; the full [95-table disposable workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46138727987) passed on PostgreSQL 16 and 18. BP04 remains IN_PROGRESS; broader third-party occupancy types, subletting end/start interleavings, wider NPC role combinations and cross-register acceptance remain open.


## BP04 joint, disputed and time-bounded ownership interests — partial acceptance (2026-11-28)

Migration [0021](db/migrations/0021_bp04_effective_dated_joint_ownership_interests.sql) persists registered/beneficial/economic/secured/leasehold interest classes, exact fractional shares, effective start/end ticks, interest status, dispute status/reference and recorded tick. Property-row locking serializes share changes and prevents registered co-ownership from exceeding one whole property. A single-interest title transfer is blocked while joint registered interests exist, preventing silent loss of a co-owner. Disposable acceptance covers two 50% co-owners, a disputed beneficial claim with explicit provenance, a historical time-bounded interest, over-allocation and invalid-state rejection, and fail-closed title transfer. The complete [95-table BP04 workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46139346418) passed on PostgreSQL 16 and 18, including archive-only import, gameplay lookup and repeat-import stability. The expanded estate stack now has 106 source collections (up from 105); the archive acceptance baseline was updated and verified. AC-C02 is PARTIAL: occupancy dispute claims and coordinated joint-title transfer are now accepted on PostgreSQL 16/18; wider overlapping-interest lifecycle cases remain open. No production Neon write occurred.

## BP04 occupancy entitlement and consent-dispute register — partial acceptance (2026-11-28)

Migration [0022](db/migrations/0022_bp04_occupancy_dispute_register.sql) adds an occupancy-linked dispute register and append-only event history. It records NPC claimant/respondent identities, entitlement, unauthorised occupancy, lease-term, possession, overlap, subletting-authority and consent-required/revoked claims. Claims can reference only the same occupancy/property/unit and its related agreement, contractual right or subletting relationship. Opening and terminal resolution are idempotent and preserve actor, source, evidence class and effective/recorded ticks. Conflicting replay, cross-unit rights, claim mutation, event deletion and reopening are rejected. A dispute outcome never silently evicts an occupant, ends an agreement or revokes a contractual permission.

The dedicated occupancy-dispute acceptance passed on PostgreSQL 16 and 18 in [BP04 workflow run 46140139671](https://github.com/Joshuaogri/saltwater/actions/runs/46140139671). The complete 97-table archive/performance workflow also passed on PostgreSQL 16 and 18. AC-C02 remains PARTIAL pending wider overlapping-interest lifecycle cases. AC-C04 remains PARTIAL: consent grant/revocation is now implemented and accepted; wider third-party occupancy types and start/end interleavings remain open. No production Neon write occurred.

## BP04 coordinated joint-title transfer — partial acceptance (2026-11-28)

Migration [0023](db/migrations/0023_bp04_joint_title_transfer_writer.sql) adds an atomic writer for a complete set of current registered co-owners. It requires every outgoing interest and expected owner, checks that registered shares total exactly 100%, and blocks unresolved title disputes. It closes each outgoing interest historically, creates a successor interest with the same share, records each old/new owner-interest pair in an immutable transfer register, and updates the title register, current interest records and property-rights schedule together. The title instrument and lifecycle event retain the joint transfer provenance. Existing agreements and physical occupancy are not changed.

Acceptance proves partial transfers fail closed; two 50% co-owners can transfer to two different successor owners; all shares, historical records and title projections reconcile; the continuing tenant/occupancy remains intact; and exact retries do not duplicate events or mappings. The complete [98-table BP04 disposable workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46140515005) passed on PostgreSQL 16 and 18, including archive import, gameplay lookup and repeat-import stability. AC-C02 remains PARTIAL for broader overlapping-interest lifecycle and adversarial multi-party temporal cases. No production Neon write occurred.

## BP04 contractual consent lifecycle — partial acceptance (2026-11-28)

Migration [0024](db/migrations/0024_bp04_contractual_right_consent_lifecycle.sql) adds explicit consent requirements to contractual rights: not required, required, prohibited or unknown. Required rights name the authority organisation. Consent requests and decisions are recorded as append-only events; only that named authority can grant, refuse, withdraw, revoke or expire a request. A new subletting relationship under a required right is allowed only when the grant is current, covers the exact requesting tenant and named subtenant, and is effective at the subletting start tick. Prohibited/unknown requirements fail closed. Revocation blocks future relationships but does not silently end existing subletting or physical occupancy.

The agreement lifecycle acceptance now covers wrong-authority rejection, pending-consent denial, grant and exact replay, successful subletting, revocation, post-revocation denial and immutable consent history. The complete [100-table BP04 disposable workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46140962725) passed on PostgreSQL 16 and 18, including archive import, gameplay lookup and repeat-import stability. AC-C04 remains PARTIAL for broader third-party occupancy types and concurrent start/end interleavings. No production Neon write occurred.

## GitHub Actions main-branch publication race hardening — 2026-11-28

All 16 Saltwater generated-data workflows now use bounded fetch/rebase/push retries before publishing to `main`, rather than failing on a transient concurrent ref update. Their data path filters also include compressed `.json.gz` inputs, matching the canonical archive layout. The facilities workflow previously passed its six regression tests but lost the final push to a simultaneous main update; after the retry fix it passed end-to-end in [run 46136060202](https://github.com/Joshuaogri/saltwater/actions/runs/46136060202). The insurance/claims and rights/boundaries workflows also passed after their compressed-fixture and publisher fixes in [run 46136122138](https://github.com/Joshuaogri/saltwater/actions/runs/46136122138) and [run 46136125204](https://github.com/Joshuaogri/saltwater/actions/runs/46136125204). This is CI reliability work only; all commits remain on `main`, and no production Neon write occurred.

## BP04 ownership and occupancy role audit — passed (2026-11-28)

The runtime audit validates generated owner, manager, landlord, tenant, operator and occupant references against canonical organisation, business, property and establishment identities. It checks 420 ownership interests and management appointments, 10,000 current agreements and 10,000 primary business occupancies. The canonical tenure archive includes nine head-lessee organisations distinct from title holders and managers, nine property-scoped letting authorities, nine immutable grant events and 1,822 current agreements with an authorised non-owner landlord. It also includes 32 secondary organisation occupancies and 32 explicit third-party occupancy relationships, one for each property with active business occupancy; each is linked to the granting tenant business, receiving property manager/title-holder organisation, same-unit agreement and permitted use. The 23-test generator suite passed [46152884916](https://github.com/Joshuaogri/saltwater/actions/runs/46152884916), the full Python regression suite passed [46152967387](https://github.com/Joshuaogri/saltwater/actions/runs/46152967387), and typed import, role-lineage acceptance and repeat-import idempotency passed on PostgreSQL 16/18 [46153386533](https://github.com/Joshuaogri/saltwater/actions/runs/46153386533), verifying 14 datasets, 109 collections, 1,978,514 source rows and 1,442,313 typed rows. Repeat-import database growth was 1,171,456 bytes on PostgreSQL 16 and 237,568 bytes on PostgreSQL 18, within the 2 MiB allowance. AC-C01 remains PARTIAL because wider canonical business/person occupant combinations and additional cross-register role matrices remain open. No production Neon write occurred.


## BP04 record-level business/property/geography lineage — 23 tests passed (2026-11-28)

The business registry audit now cross-checks all 10,000 establishments against the canonical property-world archive: property, building, premises, unit and address identities must resolve and agree through their parent lineage. Each business's registered address must resolve to its primary establishment's property, and each address's district/neighbourhood must exist in BP02 geography and match the establishment. The audit reports 10,000 businesses, 10,000 establishments and zero exceptions; deliberately unknown address references fail closed. The focused [BP04 audit workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46134959362) passed all 23 tests. A branch acceptance adds a second establishment on a valid unused canonical unit/address and confirms 10,001 establishments still represent exactly 10,000 businesses. A second adversarial test places a distinct business in another unit of a building already used by a different business, proving shared-building coexistence without unit or identity collisions. AC-A03, AC-B03 and AC-B04 are now PASS. BP04 remains IN_PROGRESS because other criteria remain open.

## CI separation — Python regression and database acceptance

The Python regression suite now runs independently for runtime, test, data, migration, proposal and script changes in [`.github/workflows/python-regression.yml`](.github/workflows/python-regression.yml). PKG-001 is narrowed to explicit database-acceptance paths, so a Python-only audit/test change no longer queues the 20,000-name disposable PostgreSQL reservation suite. Migration validation is likewise scoped to migration/proposal/runner/database-test changes. The new [Python regression workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46133282609) passed, and [database migration validation](https://github.com/Joshuaogri/saltwater/actions/runs/46133289518) passed. Database-backed naming acceptance remains enabled for its explicit schema, adapter and acceptance paths.

## BP04 subletting and tenant-assignment serialization — PostgreSQL 16/18 passed (2026-11-28)

New migration [0020](db/migrations/0020_bp04_subletting_handover_serialization.sql) aligns subletting creation with the physical unit-before-agreement lock order. A two-session race test blocks both subletting creation and contractual tenant assignment on the same agreement rows, then verifies exactly one succeeds: a newly active subletting relationship blocks assignment, or a successful assignment expires the former tenant's subletting permission and blocks the stale subletting request. The [95-table BP04 disposable schema/archive workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46132997130) passed on PostgreSQL 16 and 18, including all three concurrency tests, archive-only import, gameplay lookup and repeat-import storage stability. [Migration-ledger validation](https://github.com/Joshuaogri/saltwater/actions/runs/46132917277) passed. No production Neon write occurred. BP04 remains IN_PROGRESS; title-transfer and subletting start/end interleavings plus broader cross-register tests remain open.

## BP04 concurrent subletting idempotency — PostgreSQL 16/18 passed (2026-11-28)

A race in subletting creation was closed with new migration [0019](db/migrations/0019_bp04_subletting_idempotency_race_fix.sql). Migration 0015 remains unchanged; 0019 rechecks the idempotency record after locking both agreements. A real two-session regression holds both agreement rows, starts two identical requests, releases the lock and verifies the same relationship result with one relationship row and one append-only agreement event. The full [95-table BP04 disposable schema/archive workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46132286834) passed on PostgreSQL 16 and 18, including archive-only import, gameplay lookup and repeat-import storage stability. [Migration-ledger validation](https://github.com/Joshuaogri/saltwater/actions/runs/46132269015) also passed. No production Neon write occurred. BP04 remains IN_PROGRESS; subletting end/start interleavings and broader cross-register tests remain open.

## BP04 business registry audit hardening — 21 tests passed (2026-11-28)

The business registry audit now handles lifecycle classes with zero records correctly and rejects booleans where strict integer ticks, years or summary counts are required. Its adversarial suite proves that an additional branch establishment, brand and alias records do not inflate the 10,000-business identity count, rejects a primary establishment owned by another business, and reconciles active/seasonal/temporarily inactive counts to the registry total. The focused [audit workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46131679025) passed all 21 tests; [migration validation](https://github.com/Joshuaogri/saltwater/actions/runs/46131679004) passed. The full [PKG-001 disposable PostgreSQL run](https://github.com/Joshuaogri/saltwater/actions/runs/46130013799) also completed successfully, including 20,000 persistent business-name reservations and NPC dispatch integration. No production Neon write or seed occurred. BP04 remains IN_PROGRESS.

## BP04 10,000-business lookup and concurrency benchmark — PostgreSQL 16/18 passed (2026-11-28)

The gameplay archive lookup now builds a normalized bigram inverted index once, then uses it to narrow substring-search candidates instead of normalizing and scanning all 10,000 business rows on every query. The regression test compares indexed results with the previous linear substring semantics for 100 deterministic sample queries and benchmarks 1,000 lookups.

The full [95-table disposable PostgreSQL 16/18 workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46130180118) passed both versions, including real two-session competing handovers, concurrent idempotent replay, and the 10,000-business search benchmark. PostgreSQL 18: index build 2,065.485 ms; p50 0.0981 ms, p95 0.4410 ms, p99 0.7664 ms, maximum 0.8505 ms. PostgreSQL 16: index build 2,008.506 ms; p50 0.1147 ms, p95 0.4544 ms, p99 0.8602 ms, maximum 1.1616 ms. Each run processed 1,000 queries over 10,000 businesses and returned 20,000 result rows, against budgets of p95 <= 10 ms and p99 <= 25 ms. The concurrent handover test passed on both versions. These figures measure the in-memory gameplay lookup path, not database query latency or write throughput; BP04 performance acceptance remains partial for those unmeasured paths.

## BP04-12 agreement event history and lifecycle transitions — disposable acceptance passed (2026-11-28)

The existing canonical `sw_property.occupancy_agreement` and `sw_property.occupancy` projections are retained. Migration [0013 — append-only agreement event history](db/migrations/0013_bp04_agreement_event_history.sql) adds one immutable event register with effective/recorded ticks, actor/source provenance, explicit evidence class, idempotency keys, linked predecessor/successor references and structured payloads. Its writer serializes changes per agreement, returns the original event for exact replay, rejects conflicting replay and backwards chronology, and validates linked agreements against the same property/unit.

Migration [0014 — controlled agreement lifecycle transitions](db/migrations/0014_bp04_agreement_lifecycle_transitions.sql) adds a transactional transition writer for execution, variation, renewal, expiry, termination and surrender. It validates expected states; renewal closes the predecessor and activates a draft successor for the same property, unit and tenant. Expiry, termination and surrender do **not** silently evict occupants, end physical occupancy or mutate population. The occupancy projection remains separate and requires an explicit later occupancy action.

Migration [0015 — explicit subletting occupancy relationships](db/migrations/0015_bp04_subletting_occupancy_relationships.sql) adds a secondary occupancy relationship tied to an explicit current `subletting` right in the existing contractual-rights index, a superior agreement/occupancy, a sublease agreement and a subtenant occupancy record. It does not create a second primary `business_unit_link`. The end writer appends a `subletting_ended` event and closes the relationship without automatically evicting the physical occupant. Acceptance covers permitted and missing-right cases, exact start/end replay, secondary occupancy, primary-link uniqueness and continued physical occupancy after the legal relationship ends.

Migration [0016 — controlled agreement assignment](db/migrations/0016_bp04_agreement_assignment.sql) transfers the contractual tenant only after any active subletting relationship has ended. It updates the existing current contractual-right index, expires subletting permission held by the former tenant, and records an append-only `agreement_assigned` event. It deliberately preserves the separate operator, occupant and primary unit link; a legal assignment does not silently hand over physical possession. The regression also changes the operator after assignment and proves an exact replay does not rewrite that later operator change.

Migration [0017 — event-backed property ownership transfer](db/migrations/0017_bp04_property_ownership_transfer_writer.sql) reuses the existing `property_lifecycle_event` register as the single append-only event history, adding recorded time, actor/source provenance, evidence class, idempotency and structured payload fields. The transfer writer updates the ownership interest, title register, current property-interest record and property-rights schedule; it also records a title instrument and transaction-index entry without creating a BP34 payment. It deliberately leaves occupancy agreements, landlord/tenant/operator roles, occupants and primary business-unit links unchanged. The PostgreSQL acceptance transfers title while an existing tenancy and physical occupancy continue, verifies prior/new owner provenance and rejects event-history mutation.

Migration [0018 — explicit physical occupancy handover](db/migrations/0018_bp04_occupancy_handover.sql) adds an append-only handover event and a transactional writer that closes the outgoing occupancy and primary unit link, creates the incoming occupancy and link, and leaves both legal agreements unchanged. It requires the incoming business to be the tenant or operator under a current agreement for the same property, unit and premises. It fails closed while any other occupant or active subletting relationship remains, and exact replay returns the original handover. No person/population record or financial transaction is created.

The acceptance now includes real multi-session concurrency: two independent writers compete for one unit, exactly one handover succeeds, and the losing transaction observes the closed prior occupancy. A second race replays the same idempotency key concurrently and both callers receive the same event/occupancy/link identifiers without duplicate rows. A failure-injection trigger raises after the handover has changed the occupancy and unit-link projections but before the event insert; the acceptance verifies the whole multi-record operation rolls back with no partial occupancy or link state.

The full [95-table BP04 disposable schema/archive workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46125653046) passed on PostgreSQL 16 and 18, including agreement history, lifecycle transitions, subletting, assignment, title transfer, physical handover, real concurrent handover races, failure-injected rollback, archive-only import, gameplay lookup, repeat-import idempotency and storage stability. Migration checksum/schema validation and the version-dynamic atomic rollback test passed in [run 46125653012](https://github.com/Joshuaogri/saltwater/actions/runs/46125653012).

**Remaining lifecycle scope:** broader subletting end/start concurrency stress, complete BP03/BP34/BP35 cross-register integration, broader multi-register rollback and the remaining BP04 acceptance matrix remain open. This writer does not create rent postings, alter population, infer missing execution dates or dispatch BP35 events. All checks used disposable PostgreSQL; no production Neon write or seed was performed. BP04 remains `IN_PROGRESS`.


## Main and BP02 migration-ledger verification — read-only Neon check passed (2026-11-28)

The main migration fingerprint now covers only schemas owned by `scripts/migrate.py`; it excludes `sw_geo`, which is governed by the independent BP02 migration runner and its own `sw_geo.bp02_schema_migration` ledger. This prevents valid BP02 geography deployment from being misreported as drift by the main `sw_ops` ledger, while changes to main-runner schemas remain fingerprinted and drift-protected.

The production Neon verification passed in [run 46126034226](https://github.com/Joshuaogri/saltwater/actions/runs/46126034226): main `sw_ops` migration checksums and live schema fingerprint matched, and the independent BP02 `sw_geo` ledger checksums matched their source migrations. Both steps ran with `default_transaction_read_only=on`; no production migration or data write occurred. Added `scripts/migrate_bp02.py --verify` as a read-only ledger verifier, with checksum/pending/unknown-version unit tests.

Disposable database migration validation passed in [run 46126084477](https://github.com/Joshuaogri/saltwater/actions/runs/46126084477), including a regression fixture that creates a separate `sw_geo` schema and verifies it does not alter the main migration fingerprint. The main runner continues to detect drift in its own schemas. Production remains unchanged.



## BP03 full integrated opening-world acceptance — passed (2026-11-28)

The integrated [SW-DB-001 disposable world provisioning and capacity proof](https://github.com/Joshuaogri/saltwater/actions/runs/46117963944) completed successfully on `main` at commit `b27c19c03b9cc5f40ab65007a3038558b3d06296`. Both workflow jobs passed: the Python regression job and the disposable PostgreSQL job. All 23 database execution steps completed successfully.

The integrated database run passed BP03 tier progression and permanent police-relevance promotion, sourced attribute claims, person knowledge boundaries, routines and movement, BP02 operational geography package generation and import, BP04 schema measurements, and BP03 residence integration. It then provisioned the deterministic opening-world fixture, materialised exactly **9,000 civilian residents**, rejected a tampered dwelling-allocation replay, verified idempotent repeat materialisation, and reconciled the resident assignments and population. The final opening-world smoke check also passed.

This closes the previously outstanding disposable BP03 end-to-end residence-materialisation acceptance gate. The test used disposable PostgreSQL only. It is not a production population seed or production Neon migration; production Neon remains unchanged and no production seed is authorised by this test result. The earlier candidate allocation remains a planning artifact until a separately approved production operation is undertaken.

## BP02 reconciliation reuses audited geometry (2026-11-28)

The full BP02 audit previously regenerated the same parcel candidates, parcel
dossiers and physical-asset inventory inside BP04 geography reconciliation
immediately after producing them for the audit. The reconciliation function now
accepts those already-built manifests and only generates missing inputs when
called independently. A focused regression test proves that supplied manifests
are reused without invoking any generator again. The full acceptance checks and
canonical counts remain unchanged; this removes a measured duplicate geometry
pass from every operational package build.

## BP04-03 asset-generation performance repair (2026-11-28)

The first timed full BP02 pass measured parcel candidate generation at 5.031s,
parcel dossiers at 0.387s, physical-asset inventory at 154.779s, route-corridor
audit at 38.418s, and then proceeded into BP04 geography reconciliation. The
asset inventory was the dominant measured CPU stage. Its final connector pass
repeatedly scanned every access point to find same-building peers and rebuilt
and rechecked the same 128 boundary samples for multiple access points on one
building. It now groups peer access points and precomputes safe boundary samples
once per building. Substage timings report estate design, connector reconciliation
and profile generation separately. The integrated SW-DB-001 workflow now also
watches every BP02 geometry/reconciliation dependency so these changes cannot
silently bypass the BP03 integrated acceptance run.

## BP04-01 disposable acceptance fixture independence (2026-11-28)

The BP04-01 acceptance transaction no longer assumes the opening resident cohort
has already been seeded. It creates one temporary canonical person through the
BP03 person service inside its rollback-only test transaction, then verifies the
global SW-UNS person/property name collision. This preserves cross-domain name
protection coverage without depending on future opening-world seed order or
leaving canonical person records behind.

## BP02 geometry audit performance and diagnostics (2026-11-28)

The BP02 release gate remains a full structural and operational acceptance audit;
no acceptance checks are skipped. Parcel generation now builds the combined
road/water exclusion geometry once rather than re-unioning it for each 500m grid
cell. Route-corridor clearance uses the existing STRtree with expanding exact
distance queries instead of evaluating every connector against every building.
Focused regressions protect exact nearest-building clearance and the no-other-
building case.

The full audit emits stage start, completion, failure and elapsed-time records.
The integrated BP03 workflow pins Shapely to 2.1.2, uses unbuffered output and
limits the BP02 package step to 45 minutes. The package CLI emits Python stack
traces every five minutes if a geometry operation stalls. These changes improve
runtime and diagnosis without weakening release gates, changing canonical
counts, or writing to production Neon. BP03 still requires a passing integrated
run through BP02 import, BP04 acceptance, exact 9,000-resident materialisation,
tampered replay rejection, idempotency and final population/residence
reconciliation before completion can be claimed.

# Saltwater

## Gemini active-blueprint engineering collaboration

Gemini is used as an independent engineering collaborator for the **currently active
blueprint division**. Every review is explicitly told the active BP identifier and
must focus on that BP rather than conducting an unfocused whole-project audit.
The active division is selected through the workflow's `active_bp` input; the
current default is **BP03 — Population and Individual Simulation**. When project work
moves to another BP, update the default so automatic push and scheduled reviews
target the new active division. Manual runs can select a different BP.

For BP03, Gemini's primary review scope is population accounting and individual simulation: canonical person identity, opening 9,500-person cohort, former 10,000-person ceiling (historical; superseded by SW-CANON-003), population-scope rules, lifecycle and residence history, atomic admissions, demographic/provenance handling, processing tiers, permanent police-relevance promotion, and the BP-02/BP-04/BP-06 interfaces. Other BPs are examined only for concrete dependencies affecting the active BP; they are not independently audited.

For BP02, Gemini's previous review scope was operational geography: deployment
package, source-to-table mapping, stable identity, districts, neighbourhoods,
features, roads, network nodes and segments, routes, parcels, addresses,
access-point locators, referential integrity, deterministic packaging, tests,
measured Neon storage impact, and separation from the completed archive-only
release. Other BPs are examined only for concrete dependencies affecting the
active BP; they are not independently audited.

The workflow runs on pushes to `main`, weekly, and on manual dispatch. It can
collect changed or full repository context, but the review mandate remains
focused on the selected BP. Large JSON datasets are structurally summarised
with bounded samples and hashes; compressed and binary artifacts are excluded.
Gemini must distinguish evidence from hypotheses and must not claim it ran
tests or inspected live Neon.

Gemini is read-only and has no repository write permission or Neon credentials.
ChatGPT checks its findings, implements justified fixes directly on `main`,
and validates them. Production Neon writes remain subject to explicit approval
and a measured storage estimate. The workflow uses the existing
`GEMINI_API_KEY` Actions secret; never place the key in source code or chat.

## BP03 ↔ BP02 canonical residence linkage

BP03 now has a residence record linked by foreign key to the operational BP02 address identity (sw_geo.bp02_address.source_id). A person has one current residence link with effective-dated history; assigning or moving residence updates the same canonical person and usual-resident qualification. Ending residence removes only the residence qualification: a person still physically present or serving in the police remains counted once.

The disposable acceptance fixture creates two BP02 addresses, tests idempotent assignment, moves a person between addresses, confirms the previous residence is closed, and verifies that ending residence does not remove a physically present person. It then removes physical presence and checks the count returns to zero. No production address or resident records have been imported or written.

## BP03 ↔ BP06 police population integration

BP06 service-appointment events now update the BP03 canonical population ledger automatically. The integration uses the existing canonical person ID, preserves resident and physical-presence qualifications, and toggles only the overlapping active-police-service qualification. A person already counted as a resident or physically present remains one person; police membership does not add a second headcount.

Countable service states are active, leave, suspended, secondment-out, secondment-in and notice for primary sworn, civilian, technical-professional and auxiliary appointments. Contractors and terminal/non-service states do not qualify as active police-service members. The sync is driven by the append-only BP06 personnel service event, not by an independently maintained headcount.

Disposable acceptance now reconciles BP06 personnel dossiers against BP03 active-police membership, including leave, suspension, separation, event history and idempotent replay. Production Neon remains unchanged.


## BP03 household membership and residential unit linkage

BP03 has a disposable-only household service linking canonical people to BP04 dwelling units and BP02 operational addresses. The BP04↔BP02 address crosswalk is accepted only when the BP04 property's source parcel identity, BP04 address provenance and BP02 address all resolve to the same canonical parcel; no street-name or approximate-location matching is used. A household is limited to one current household per dwelling unit, and a person can have only one current household membership. Membership requires the person's current BP02 residence to match the household address.

The BP04 importer preserves the source property's `primary_use` as `property_site.use_class`; household eligibility therefore requires an active `unit_class='dwelling'` in an active parent property whose use class is `dwelling` (pure residential) or `mixed_use`. The earlier pure-residential acceptance passed in disposable PostgreSQL (run 46025839757; evidence: `docs/implementation/test-evidence/BP03-household-membership-acceptance-0003.md`); a follow-on fixture now exercises a mixed-use residential site. The property-world generator separately reports pure-residential and mixed-use dwelling counts plus their combined household-eligible inventory. Physical occupancy capacity remains unassessed, so dwelling counts are not treated as a 9,000-person capacity estimate.

Household creation, membership additions and departures retain append-only event history. Household membership does not itself create or remove a person's population qualification: two people in one household remain two canonical people, and ending a household membership does not silently end residence. Disposable acceptance covers exact parcel crosswalk, dwelling validation, two-member household reconciliation, contact uniqueness, membership departure and unchanged population count. The household acceptance runs in the PKG-001 disposable workflow against the canonical BP04 property stack and BP02 operational geography. No production household, unit or resident records have been imported.

## BP03 population service — qualification union implementation in CI

A disposable-only follow-on proposal, db/proposals/0010_bp03_population_qualification_union.sql,
now replaces the earlier single scope_status counter with the binding
SW-CANON-001 union: a living canonical person counts once when any of
usual_resident, physically_present, or active_police_service is true.
The counter row remains the serialization point for concurrent admissions and
lifecycle transitions. A read-only population summary exposes the total and
overlapping category sub-counts.

The proposal adds controlled canonical-person creation through the SW-UNS
name registry, qualification transitions, death handling, idempotency keys,
and append-only qualification history. The disposable acceptance checks cover
single-category counting, overlapping categories counting once, removal of
one qualification while another remains, exit/separation, death, and refusal
to requalify a deceased identity. The old 9,999-to-10,000 final-slot test is
historical under the superseded ceiling; current acceptance must admit valid
people above 10,000 and reconcile the distinct-person ledger.

The migration refuses to infer categories for existing population rows and
requires an empty population state/counter. Existing scope_status values alone
do not identify whether someone is a resident, physically present, or an
active police-service member. No production Neon migration or population
seed has been run. BP03 remains in progress pending disposable PostgreSQL
acceptance and later BP02 address / BP06 service integration.



The 9,000-person civilian candidate set now has a disposable PostgreSQL SW-UNS acceptance test. It stages all candidates, creates canonical person identities in one transaction, verifies that all 9,000 receive unique canonical reservations against the existing global registry, checks the exact 9,000 + 500 opening arithmetic and civilian/police name separation, then rolls back the entire test. The separate 500-person police registry preflight remains in place. These are preflight-only records; no production identities or population qualifications are created.
## BP03 stable BP04-to-BP02 parcel/address crosswalk

The BP03 household crosswalk now validates the shared immutable source parcel identity carried in the BP04 property/address provenance and the BP02 address/parcel records. It separately retains the BP02 stable hashed parcel source ID in the crosswalk; it no longer incorrectly compares that hash with the raw BP04 candidate parcel ID. The disposable household acceptance fixture now uses distinct stable BP02 parcel/address IDs and the matching source-candidate parcel provenance. This is a source/acceptance correction only; it does not alter the already released BP02 production records or create BP03 production links.

## BP03 opening resident-to-dwelling allocation — candidate build

A deterministic allocation builder is now on `main`. It maps the 9,000 civilian identity candidates to unique active dwelling-unit candidates, allocating by largest-remainder proportional shares of eligible dwelling inventory across neighbourhoods and stable unit ordering. It derives the released BP02 stable parcel/address IDs from the same source-identity hashing rules used by BP02. Multiple dwellings may correctly share one site-level BP04/BP02 address.

The allocation is strictly a planning manifest: no canonical person IDs, residence records, household records, occupancy assignments or production imports are created. The builder validates source hashes, parcel/address provenance, property/building/premises/unit eligibility, and exact population arithmetic. Its property-world workflow completed successfully in [run 46032784314](https://github.com/Joshuaogri/saltwater/actions/runs/46032784314), committing both compressed datasets and their summaries to `main` at `89a3ac4cf8cbfbb7894555b5f9387606ba88af4b`. The accepted candidate output contains **9,000 unique candidate-to-dwelling matches** across **55,558 eligible dwelling units**, leaving **46,558 eligible units unallocated**. The allocation file is **244,187 compressed bytes**; manifest SHA-256 is `256d2471eb62a97cd4cacb444aa194d54ba0765b17a3dd0763f460712d8ed993`. Six allocation regression tests passed, covering deterministic output/hash, BP02 identity derivation, unique candidate/unit mapping, exact reconciliation, proportional neighbourhood distribution, and non-materialisation. The manifest remains candidate-only: no canonical person, residence or household rows are created; occupancy capacity remains `NOT_ASSESSED`; `production_seed_authorized=false`.

## BP03 residential dwelling inventory — 2026-11-27

The canonical property-world manifest reports **55,558 household-eligible dwelling units**: **31,785** in pure-residential properties and **23,773** in mixed-use properties. These are active inventory classifications for allocation planning, not a verified person-capacity figure. Physical occupancy capacity remains **NOT_ASSESSED**; resident allocation remains **NOT_ASSIGNED**; the manifest records zero people created and `production_seed_authorized=false`. The 9,000-person civilian candidate cohort must therefore not be described as housed or resident-linked until deterministic BP04-unit/BP04-address/BP02-address mapping and its acceptance checks are complete.

## BP03 opening identity candidate cohorts — 2026-11-27

BP03 now has deterministic, source-controlled candidate datasets for both exact
opening cohorts. The civilian resident build workflow
[46016834874 — success](https://github.com/Joshuaogri/saltwater/actions/runs/46016834874)
generated and committed the resident dataset to `main` at
`e6422fb04ea4d40d6ef33bb973a6375b057f541f`.

- **9,000 civilian usual-resident name candidates** in
  `data/people/saltwater-opening-civilian-resident-seed-v1.json` and its
  deterministic gzip companion.
- **500 police-person name candidates** remain in
  `data/people/saltwater-opening-police-person-seed-v1.json` and its gzip
  companion.
- Exact candidate names are unique within each cohort, and the two cohorts
  have zero exact-name overlap. The 9,000-person cohort is checked for exact
  duplicates; final global/near-duplicate reservation remains the responsibility
  of the authoritative SW-UNS registry.
- Opening arithmetic is exactly **9,000 + 500 = 9,500** distinct people, with
  **No population ceiling or reserved headroom** applies; 9,500 is the opening target.
- Resident dataset manifest SHA-256:
  `e8dcfca02f7a3f2d80d53a90a79eae1b572be135d68653f57a3c451f014dbe43`.
  Readable JSON is 4,603,381 bytes; deterministic gzip is 253,572 bytes.
- Five resident-seed regression tests and five police-seed regression tests
  passed in the build workflow.

These files are **identity candidates only**. They do not create canonical
`sw_people.person` rows, assign BP02 addresses/parcels, invent ages or other
demographic facts, or create BP06 personnel appointments. No production Neon
write or import was performed; `production_import_authorized=false`.

BP03 remains in implementation, not complete. The next substantive runtime
slice is the canonical person/population service, including the approved
deduplicated qualification union (usual residence, physical presence and active
police membership), atomic cap enforcement, lifecycle history and residence
links. The existing disposable population proposal's single inclusion flag is
not sufficient to implement that rule and must not be treated as production
schema.

## BP02 operational geography — production release completed (2026-11-27)

The approved BP02 operational geography release is now deployed to production Neon.
GitHub Actions [run 46014720819](https://github.com/Joshuaogri/saltwater/actions/runs/46014720819)
completed successfully on `main`. The workflow built and validated the approved
package, passed the exact-target production preflight, applied
`0002_operational_geography`, imported the package, verified all records and
relationships, confirmed the repeat import was idempotent with **0 bytes** of
additional growth, and uploaded the exact deployed package.

Production BP02 migration ledger now contains versions 1 and 2. Migration 0002
checksum: `1c483229b407dc824cbb2464944394f8b1e997517e6f95d77372010bdec4eb22`.
The immutable source archive `SW-GEO-V1` remains intact, and the global
`sw_ops.schema_migration` ledger remains unchanged at versions [1, 2].
The production release record is
`SW-BP02-OPERATIONAL-GEOGRAPHY-V1`, package SHA-256
`ee250551239292e16808eb2d063d54dd290a04d001ab2127f2dd3773686ecc10`,
with `production_seed_approved=true` based on the user's explicit approval.

Imported and independently verified production row counts:

- 8 districts; 24 neighbourhoods; 54 geographic features.
- 42 roads; 367 network nodes; 685 road segments.
- 5 routes; 116 route-node links; 111 route-segment links.
- 420 parcels; 420 addresses; 2,948 access-point locators; 4 bridge connectors.
- All 685 road segments resolve to their endpoint nodes and parent roads;
  all 420 addresses resolve to parcels.
- All 2,948 access-point locators and all four bridge connectors retain their
  approved in-game status. Candidate access/bridge semantics were not silently
  promoted to verified physical entrances or routable connectors.

The release workflow measured production at **16,728,064 bytes** after import,
a **6,766,592-byte** increase from the guarded 9,961,472-byte baseline
(approximately 6.45 MiB). A subsequent independent read-only Neon check measured
**16,752,640 bytes**; this is the latest direct database-size reading, or
**6,791,168 bytes** above the same baseline (approximately 6.47 MiB).
The 24,576-byte difference between the two readings is retained transparently;
the workflow's recorded repeat-import check itself showed identical before/after
sizes and **0 bytes** growth. The isolated disposable estimate was a projection,
not a substitute for these production measurements.

The deployed package is 227,656 compressed bytes and 5,354,226 uncompressed
bytes. The exact deployed package and manifest are retained in artifact
[bp02-operational-geography-v1-production-package](https://github.com/Joshuaogri/saltwater/actions/runs/46014720819/artifacts/15206266694)
(212,032-byte ZIP; expires 2027-02-25). The pre-release recovery branch
`br-gentle-moon-bdtc0y32` was preserved unchanged.

This production deployment supersedes the earlier BP02 README notes stating
that operational geography had not been seeded, that migration 0002 was
pending, or that production remained at 9,961,472 bytes. Those entries are
historical preparation records, not the current state.

## BP02 bridge identity and business-naming lock remediation — 2026-11-26

The BP02 bridge assessment builder now selects only the four connector identities
confirmed by the address-frontage exception register. Matching is by bridge road,
property, parcel, access-point candidate and road-access candidate; unrelated
corridors that happen to share a bridge road ID are excluded. Each selected
connector receives a distinct bridge-approach ID and a one-to-one engineering
assessment record. The acceptance audit now verifies all four approach identities.

The BP04 business-name reservation path no longer takes a table-wide
`SHARE ROW EXCLUSIVE` lock on `sw_names.name_reservation`. The global exact/near-
duplicate check is serialized with a transaction-scoped advisory lock in the
reservation guard, allowing autovacuum to work without waiting for a relation lock.
The PostgreSQL regression test checks that the advisory lock is held and the
table-wide lock is absent during a bulk reservation transaction.

The previous disposable PostgreSQL run timed out during the 20,000-name business
reservation acceptance. Its server log repeatedly reported autovacuum skipping
`name_reservation` because the table lock was unavailable. This is a CI-only
disposable database finding: inspection of the connected Neon database found no
`sw_names` schema/table and no active blocking lock or long-running query. No
production Neon data was changed.

The remediation is committed on `main` (latest source/test commit
`f1c4f4ba6fb4705b9e5d3f207ae80a23d3c5e073`). Latest validation status:

- Database migration validation: passed, run [45881868532](https://github.com/Joshuaogri/saltwater/actions/runs/45881868532).
- BP04-03 geography readiness: passed, run [45881868543](https://github.com/Joshuaogri/saltwater/actions/runs/45881868543).
- BP04 player/police/geography integration: passed, run [45881748368](https://github.com/Joshuaogri/saltwater/actions/runs/45881748368).
- BP02 full parcel/address/access acceptance: running, run [45881748459](https://github.com/Joshuaogri/saltwater/actions/runs/45881748459).
- PKG-001 disposable PostgreSQL validation: running the business-name acceptance step, run [45881868578](https://github.com/Joshuaogri/saltwater/actions/runs/45881868578).

The two long-running acceptance workflows have not reported a failure in their
current steps. Their final results are not yet claimed.


Saltwater is a fictional sovereign city-state and a single-city police simulation.

## BP03 active division — population and individual simulation

BP02 is complete and its operational geography is deployed to production Neon.
The active division is now **BP03 — Population and Individual Simulation**.
The BP01–BP44 structure was approved in November 2026, temporarily consolidated for planning on 2026-11-30, and restored as the active canonical structure on 2026-12-01 under SW-CANON-003. No new division approval or project restart is required; the existing 44 division records remain the canonical set.

Binding population canon is SW-CANON-003: Saltwater has no fixed, temporary,
configurable, infrastructure-derived or dynamic citywide population admission
ceiling. The opening target is 9,000 residents plus 500 police (9,500 distinct
living people); it is not a maximum and there is no reserved population
headroom. Police are included once in the same canonical population ledger.
Preserve one canonical person identity per individual.

Existing implementation is partial, not a completed population service:
- Legacy migration 0009 introduced the former 10,000 ceiling. BP03 migration
  0028 removes its counter constraint and cap trigger while preserving
  nonnegative atomic distinct-person accounting.
- SW_CORE migration 0029 retires the legacy `living_population_limit`
  configuration field. These migrations are not production-installed.
- The old disposable 9,999-to-10,000 final-slot test is historical evidence
  under the superseded policy; it is not current uncapped acceptance.
- Current disposable acceptance must admit valid residents and police-service
  appointments above 10,000 and verify exact identity/counter reconciliation.
- A 500-name opening police identity candidate dataset exists, but those names
  are not yet canonical person records or BP06 service dossiers in production.
- The authoritative 9,000-resident opening cohort has not yet been created or
  seeded. No BP03 population/person production seed is authorised by this
  status note.

Next BP03 work is to complete uncapped population service and reproducible
disposable acceptance against current `main`, then prepare the opening
population seed using canonical geography/address links and SW-UNS identity
reservations. Preserve one identity per person and do not write to production
Neon without a separate exact-operation approval and measured storage estimate.

## Single-player NPC world

Saltwater has one human player. Every other person is an NPC: police staff, commanders, dispatchers, residents, business owners, officials, witnesses and suspects. NPCs are world actors, not separate player accounts, and are intended to operate autonomously. BP05 defines 500 authorised posts, but vacancies are not people. The synthetic workforce generator is for tests/sandbox scenarios only; production NPC dispatch loads existing personnel and active unit memberships, excludes the player-bound person, and respects BP08 unit availability. The opening disposable establishment currently has 500 vacant posts and no active memberships, so it correctly has no dispatch-ready units. The opening 500-person police population cohort has not yet been provisioned as BP06 personnel service records; the PKG-001 disposable fixture has zero active personnel service rows. See [single-player NPC world architecture](docs/implementation/single-player-npc-world.md).

## NPC-led police dispatch

The NPC workforce now has a gameplay dispatch layer. Given an incident, the
simulator chooses a suitable available unit, assembles its crew from the
current NPC shift, selects a crew lead and tracks the deployment through
responding, on-scene, busy, returning and available. Specialist units are
preferred when their domain matches; general patrol can cover general
response. The player does not enter officer IDs or manage crew membership.
The console also exposes a priority-ordered autonomous dispatch tick. It is
connected to BP37's authoritative recurring tick scheduler through
`runtime/npc_dispatch_scheduler.py`: `register_npc_dispatch_schedule()` installs
the police owner handler and recurring schedule. The scheduler invokes dispatch
on due world ticks without a player command; unserviceable incidents remain
queued. The game-session host must register this schedule when it composes the
NPC dispatch world and continue running the shared tick scheduler. This is an in-memory gameplay layer, not a production Neon
write or a claim that persistent staffing is complete. See
[the NPC world design](docs/implementation/single-player-npc-world.md).

## Player-operated NPC dispatch commands

The NPC dispatch simulator is now reachable through the player command
interface. Use `dispatch` to view the NPC incident queue and units, or
`dispatch assign <incident-id>` to let NPC dispatch choose a suitable unit
and crew. Deployment progress can be advanced with `dispatch arrive`,
`dispatch begin`, `dispatch finish`, `dispatch clear`,
`dispatch stand_down` and `dispatch available`, each followed by the
deployment ID. The player never enters personnel or membership IDs. The
simulator is currently in-memory; durable workforce persistence is still a
separate future step.

## Canonical NPC workforce source

The NPC dispatch factory now loads existing active personnel and current primary
unit memberships from BP05–BP08 PostgreSQL records using read-only queries. It
excludes the person bound to the human player and does not create staff from
vacant posts. Personnel without a current post/unit membership remain
unassigned; BP08's current unit status is authoritative. The current opening
fixture has 500 vacant posts and no memberships, so no dispatch-ready crew is
fabricated. The roster and deployments remain in-memory gameplay state; the
factory does not write personnel, membership or deployment rows to Neon.

## NPC shift and live-source validation

The synthetic workforce helper preserves sworn, civilian and mixed post types
and distributes test actors across four shifts. Production shift assignment
distributes existing canonical personnel identities; it never multiplies them.
The disposable PostgreSQL integration test now verifies the actual opening
boundary: 500 authorised posts remain vacant, no career appointments or unit
memberships exist, and the adapter does not invent NPCs or dispatch assignments.
This is read-only source integration and does not persist NPC personnel or
deployments to production.

## Business naming rebuild — 2026-11-26

The SW-UNS business-name generator changes are now on `main`. The registry build completed successfully and generated 10,000 businesses with 20,000 public trading/legal names; its generator regression suite passed, and the refreshed registry was committed in [`eae9f7d`](https://github.com/Joshuaogri/saltwater/commit/eae9f7d58f7a04872d735d7966cba353f3d3b6aa). The PostgreSQL reservation run [45852648985](https://github.com/Joshuaogri/saltwater/actions/runs/45852648985) used the preceding source commit and therefore the preceding generated registry: it reported three near-duplicate pairs in that stale input. That failure does not validate or invalidate the newly generated file. A fresh PostgreSQL acceptance run against commit `eae9f7d` is still required before the 20,000 persistent name reservations can be accepted. No production Neon write or persistent name reservation was made.

## BP12 incident operations service — 2026-11-26

The officer-facing BP12 incident operations service now provides an audited, officer-only open-incident queue, incident inspection with ordered location history, incident creation through `sw_incident.create_incident`, and an authorised lifecycle-transition adapter through `sw_incident.transition_incident`. The disposable PostgreSQL acceptance fixture has been expanded to cover resolution, closure, reopening, duplicate linkage and state-event reconciliation; execution is currently blocked earlier in the workflow by a separate BP05 future-effective structure-change acceptance failure. The transition adapter uses a dedicated incident-scoped grant, derives actor/authority references from the verified officer session, validates request shape and idempotency, and leaves state-transition legality and immutable event persistence to the canonical database function. Tests cover default-deny, verified attribution, invalid transition parameters and failed writes. Latest intake hardening regression passed in [run 46307927953](https://github.com/Joshuaogri/saltwater/actions/runs/46307927953); lifecycle adapter validation is running in the current PKG-001 workflow. This is not a claim that CAD/dispatch is complete: BP11 dispatch assignment and its BP08 unit/deployment integration remain separate. No production Neon writes or permission grants were made. See [BP12 Incident Operations Service](docs/implementation/BP12-incident-operations-service.md).

## BP11 dispatcher board — 2026-11-26

The first BP11 dispatcher board is implemented on `main` in [`runtime/bp11_dispatch_board.py`](runtime/bp11_dispatch_board.py). It provides an audited officer-only queue over BP12's canonical active incidents and reads BP08's unit-readiness projection, including capability and ineligibility reasons. It is read-only and does not claim dispatch or deployment. BP08 currently reports `dispatch_eligible=false` while BP09 resource readiness is not integrated; the board surfaces that truth rather than inventing available units. Tests are included in PKG-001 CI. See [BP11 Dispatch Board](docs/implementation/BP11-dispatch-board.md).

### BP11 deployment creation and crew assignment — 2026-11-26

Added proposal `0032_bp11_authorised_deployment_creation.sql` and the officer-authorised `PostgresDispatchCreationService`. Creation is atomic and binds an incident, one existing dispatchable unit, and an explicit list of current unit-membership IDs. The database rejects incidents outside ASSESSED/ALLOCATED, inactive or non-dispatchable units, units not marked dispatch-eligible with verified resource readiness, insufficient/inactive crew, duplicate membership IDs, and units already carrying an active deployment. Successful creation records BP35 event intake, BP08 deployment and append-only authorisation history, plus the selected crew membership links. Added PostgreSQL adapter support, dispatcher-console delegation, tests and disposable PostgreSQL acceptance. The current seed has no memberships or eligible units, so the new guardrails correctly prevent a live deployment until staffing, availability and resources are genuinely recorded. No production Neon writes or grants were made.

### BP11 dispatcher console — 2026-11-26

Added `runtime/bp11_dispatcher_console.py` to compose the audited BP11 incident queue, BP08 unit-readiness board and authorised deployment lifecycle service behind one officer-facing console boundary. The console renders open incidents, dispatchable unit profiles, eligibility and readiness reasons, and delegates lifecycle transitions without accepting credentials from player-entered command text. Added the `dispatch` player command, canonical command-catalogue entry, player-interface tests and dedicated console tests. The board view remains read-only; dispatch mutations still require the separate authorised lifecycle command path and an existing deployment. New deployment creation and live unit assignment are not yet implemented. CI includes the console regression suite. No production Neon writes or grants were made.

### BP11 PostgreSQL deployment writer — 2026-11-26

Added proposal `0031_bp11_dispatch_lifecycle_writer.sql`, which provides an atomic compare-and-transition function over the existing BP08 `unit_deployment` and append-only `unit_deployment_event` records. It validates allowed state transitions, locks the deployment row, uses BP35 event intake with idempotency, records verified officer attribution and source/reason provenance, and returns the resulting deployment/event identifiers. Added `runtime/postgres_deployment_port.py` as the concrete adapter consumed by BP11 orchestration, plus adapter and disposable-schema acceptance tests. CI now applies the proposal only to disposable PostgreSQL and checks its contract. This adds a real persistence path for transitions; it does not yet create new deployments or expose the dispatcher console. Production Neon remains untouched.

### BP11 dispatch lifecycle orchestration — 2026-11-26

Added an officer-authorised dispatch lifecycle command service over the canonical BP08 deployment port. It supports issue, acknowledge, refusal, cancellation, reassignment, mobilisation, start, completion and stand-down, with explicit state-transition validation, stale-state rejection, command idempotency metadata, source provenance and verified active-officer attribution. The BP08 port remains responsible for atomic persistence, BP35 event creation, append-only BP08 deployment history and transactionality; no parallel assignment store was introduced. Added lifecycle tests and included them in PKG-001. This is the command orchestration boundary; the concrete PostgreSQL BP08 command writer and dispatcher/player UI wiring remain subsequent integration work. No production Neon writes or live unit deployments were made.

### BP09 resource readiness service — 2026-11-26

Added an officer-authorised, read-only BP09 service for unit resource readiness and per-model inventory. It reports required, allocated and serviceable quantities from the canonical resource allocation and asset records; it does not allocate equipment or mutate asset state. The service preserves default-deny access and durable audit integration through the existing authorisation boundary. Added focused tests for readiness summaries, inventory counts, denied/player access, unknown units and invalid identifiers. BP09's initial catalogue and resource-readiness schema acceptance already passes in PKG-001; the new service is now included in the Python workflow. The BP11 snapshot test fixture was also corrected to provide separate result sets for incident and unit queries. No production Neon writes or resource allocations were made.

## Latest verified delivery — 2026-11-26

The **full BP04 division is not yet complete**. The latest strict audit records 18 PASS, 15 PARTIAL, 1 BLOCKED, 14 NOT VERIFIED and 0 FAIL. BP02 operational geography is now released: all 420 property/parcel/address bindings and 2,948 operational access points passed the full acceptance audit [46144797735](https://github.com/Joshuaogri/saltwater/actions/runs/46144797735); 2,984 BP04 access locators are effective-dated and no address-road-access exceptions remain. This supersedes the older design-only geography status below. The separate live Neon schema remains unchanged; no production writes were made. Remaining BP04 gaps are tracked in the [strict acceptance audit](docs/implementation/BP04-strict-acceptance-audit-2026-11-26.md).


The BP04-to-BP02 reconciliation emits the deterministic 420-address placement review register (`runtime/bp02_address_review_register.py`). The five frontage/address exception dispositions and operational release are now accepted in the later full audit [46144797735](https://github.com/Joshuaogri/saltwater/actions/runs/46144797735), which supersedes the earlier statement that all 420 addresses remained unapproved. All 420 canonical parcel/address identities are released and validated; see [BP-02 address placement review register](docs/implementation/BP02-address-placement-review-register.md).

### BP02 full parcel/address/access structural acceptance — 2026-11-26

The earlier structural-only acceptance [45831361588](https://github.com/Joshuaogri/saltwater/actions/runs/45831361588) is superseded by the full operational release [46144797735](https://github.com/Joshuaogri/saltwater/actions/runs/46144797735). The later audit confirms all structural and geometry/access checks, 420/420 canonical property-address bindings, 2,948 operational access points, 2,984 effective-dated BP04 access locators and zero unresolved address-road-access exceptions. The operational release result is `PASS`; no Neon writes occurred.

### BP02 no-building-site review — 2026-11-26

### BP02 bridge connector engineering review — 2026-11-26

### BP02 identity lineage correction — 2026-11-26

### BP02 no-building / exception reconciliation — 2026-11-26

A dedicated audit cross-checks all no-building sites against the five frontage exceptions using explicit address, property, parcel and source-road identities. This is now included in the successful full BP02 operational acceptance [46144797735](https://github.com/Joshuaogri/saltwater/actions/runs/46144797735).


Bridge exception resolution uses the explicit BP04 `property_id` from the validated address-to-property relationship rather than deriving a property identifier from an address-ID suffix. This correction is included in the successful full BP02 operational acceptance [46144797735](https://github.com/Joshuaogri/saltwater/actions/runs/46144797735).


The four Customs Bridge/Harbour Bridge connector candidates were subsequently given fictional engineering assessments and reconciled against the connected public-road network. The full acceptance [46144797735](https://github.com/Joshuaogri/saltwater/actions/runs/46144797735) confirms all four bridge approaches match their assessments and the two required bridge access connectors resolve. This supersedes the earlier `UNREVIEWED_GEOMETRIC_LINE_ONLY` status. No Neon write occurred.


The 36 property sites without generated building candidates retain explicit no-building state; they are not assumed vacant, undeveloped or unoccupied. Their status is included in the full BP02 operational acceptance [46144797735](https://github.com/Joshuaogri/saltwater/actions/runs/46144797735). No additional buildings were fabricated and no Neon write occurred.

### BP04-03 Stage E — detailed asset import verified — 2026-11-26

The complete Stage E disposable PostgreSQL workflow passed in [run 45736034489](https://github.com/Joshuaogri/saltwater/actions/runs/45736034489). All 35 steps succeeded, including detailed asset generation/import, same-manifest idempotency, full database acceptance, indexed representative lookups, storage measurement, backup/restore and artifact preservation.

The inventory contains 420 properties, 1,474 buildings, 27,730 premises, 180,733 units, 2,948 access points/connectors, 213,305 profiles, 421,768 physical measurements, 27,730 building levels, 17,688 building components, 83,190 premises rooms, 453,706 utility systems, 246,297 physical features, 251,773 condition assessments and 644,337 asset assertions. Manifest SHA-256: `f67e0493b580e01e2cb655c9fee4077dc0b6da8ca3f55880b9ac0843557d062c`.

The detailed import reported **1,525,071,872 bytes** of disposable database growth. Re-importing the identical manifest produced **0 bytes** of additional growth and 0 new relationships. The generated gzip manifest was 17,788,176 bytes; the retained GitHub Actions artifact ZIP is 6,466,165 bytes. These are CI/disposable measurements, not production Neon storage. **No Stage E data was written to Neon.**

Backup/restore verified 420 property assets, 180,733 units, 4,842 asset geometry candidates, 2,948 access connector candidates and the same manifest checksum. See [BP04-03 Stage E acceptance evidence](docs/implementation/test-evidence/BP04-03-stage-e-run-45736034489.md).

### BP04 gameplay lookup integrity — 2026-11-26

BP12 also exposes `sw_incident.incident_location_history`, an ordered read model joining immutable location rows to their source events. The officer-facing history reader requires a separate `bp12.incident.inspect.location.history` grant, audits access, rejects cross-incident rows and requires provenance fields. PostgreSQL acceptance verifies chronology and caller/address source separation.

`BP04IncidentLocationResolver` now resolves incident addresses under separate audited incident/address grants and hands reviewed candidates to BP12's `add_incident_location` writer. BP12 appends an `INCIDENT_LOCATION_ADDED` simulation event and immutable location record, retains caller/source and BP04 address provenance separately, validates runtime and incident state, and enforces idempotency. No spatial ID is inferred from an address. Regression tests cover authorisation, provenance and the writer handoff.

The officer-only lookup adapter also has regression coverage for revoked sessions and audit-store outages: revoked sessions are denied, and an otherwise authorised lookup is denied if its durable audit decision cannot be recorded. Dispatch/investigation address resolution remains a read-only, permission-checked address dossier operation; no operational access or canonical geography is inferred.

The lookup integrity checks now extend through the corporate/business register: parent-company references must resolve and remain acyclic; registered addresses must exist; each declared primary establishment must belong to that business; and establishment property/building/premises/unit/address links must agree across the physical hierarchy. Added regression tests for missing parent companies, self-parenting/cycles, mismatched primary establishments, missing registered addresses and conflicting establishment location links. This remains read-only and process-local; no Neon writes or operational geography promotion occur.

The archive-backed lookup now fails closed on dangling or inconsistent property/building/premises/unit/access-point relationships. It validates parent-child hierarchy across the detailed property stack before exposing records to gameplay, preventing an apparently valid address or establishment lookup from masking broken physical-location links. Regression coverage includes missing premises buildings, unit-to-premises conflicts and access-point-to-unit conflicts. This remains read-only and process-local; no Neon writes or operational geography promotion occur.

**Release boundary:** Stage E's detailed disposable database acceptance now passes, but generated physical detail and connector geometry remain unapproved candidates. BP04/BP02 gameplay integration and operational geography release gates remain open. This result does not authorise Neon deployment.

## Canonical constraints

- Country and city: **Saltwater**.
- One sovereign city-state; no external playable cities or territory.
- Population admission: **uncapped**; opening target 9,000 residents + 500 police = 9,500 distinct living people.
- Primary experience: exceptionally detailed, permanently text-first simulation; maps and selected graphics are optional.
- Primary simulation: the police service and its operations, supported by a credible, interconnected society.
- Persistent database: Neon PostgreSQL.
- Source, migrations and documentation: this GitHub repository.
- Player interface and AI partner: ChatGPT.

## Development principles

- Preserve meaningful detail and exact recoverability while minimising storage use; the simulation is text-first and narrative may be extensive.
- Prefer the smallest lossless representation (compact JSON, short keys/IDs/enums, normalisation, references and event/delta records); compress structure, never meaning.
- Avoid every unnecessary byte: duplicate payloads, repeated boilerplate, derivable fields, needless indexes/snapshots and oversized database blobs.
- HARD GATE: before every Neon migration, schema change, seed/import, bulk write or upload, calculate and show expected incremental bytes/MB, assumptions/range, current baseline and projected total; wait for explicit user approval. If the estimate is not credible, do not deploy—benchmark first.
- After approval, measure actual database/table/index/TOAST growth and compare it with the estimate.
- Normalise shared facts and reference them rather than duplicating them.
- Use compact identifiers where useful; never sacrifice human-readable records or provenance.
- Record meaningful state changes and chronology without indiscriminate full snapshots.
- Measure actual database growth after each approved deployment; report actual delta against the pre-deployment estimate.
- Do not upload simulation seed data until the schema, validation and storage baseline are ready.
- Never commit credentials. The Neon connection string belongs in a protected secret named `DATABASE_URL`.

## Current database-integrity implementation

BP38-01 is implemented on `main`; disposable PostgreSQL validation passed in [run 45428332686](https://github.com/Joshuaogri/saltwater/actions/runs/45428332686). BP38-02's independent PostgreSQL 18 replay and live baseline comparison passed in [run 45437263676](https://github.com/Joshuaogri/saltwater/actions/runs/45437263676). The guarded version-1 checksum adoption was separately approved, executed and verified. Migration 0002 was then separately approved and applied to Neon production on 2026-11-24. Both constraints and the fingerprint column are present; the authoritative ledger now contains versions 1 and 2 with exact source checksums, and version 2 has a recorded live schema fingerprint. The new [read-only Neon migration-ledger workflow](.github/workflows/neon-migration-ledger-readonly.yml) ran the committed Python migration runner against production with server-enforced read-only mode; checksum and live fingerprint verification passed in [run 45444735686](https://github.com/Joshuaogri/saltwater/actions/runs/45444735686). The migration source is 726 bytes; database size remained 9,306,112 bytes (0-byte measured delta). See [BP38-01 migration 0002 execution evidence](docs/implementation/test-evidence/BP38-01-run-0002.md). The push-triggered Neon production deployment workflow remains disabled; the new workflow is read-only and never applies migrations.

Package: [BP38-01 — Database Integrity and Migration Foundation](docs/implementation/approval-packages/BP38-01-database-integrity-and-migration-foundation.md). [Read-only Neon legacy-baseline verification](docs/implementation/test-evidence/BP38-01-legacy-baseline-read-only-verification.md).


## Repository layout

- `db/migrations/`: ordered PostgreSQL migrations.
- `docs/architecture/`: architecture decisions and storage design.
- `docs/operations/`: operational procedures and measurement records.
- `docs/implementation/`: dependency-led implementation sequence and delivery gates.
- `.github/workflows/`: automated checks.

## Current status

The **platform foundation and BP04 compressed source archive release are deployed**. The full police simulation runtime and several domain interfaces remain in development.

- Neon project: Saltwater (`misty-breeze-20463094`), production branch `br-still-cloud-bdvaw8u4`, database `neondb`.
- Production migration ledger contains versions 1–12; BP04 migrations 0003–0012 are applied.
- BP04 production archive release passed in [workflow run 45675735246](https://github.com/Joshuaogri/saltwater/actions/runs/45675735246). It stores 14 compressed datasets, 105 collections and 1,950,923 source records (29,434,820 compressed bytes); zero typed static source rows were materialised.
- Read-only Neon verification on 2026-11-25 measured `pg_database_size` at **41,525,248 bytes (41.53 MB / 39.60 MiB)**, an increase of **32,219,136 bytes (32.22 MB)** over the 9,306,112-byte pre-BP04 baseline.
- The BP04 schema contains 92 base tables. Archive/provenance ledgers contain the deployed source package; the other static domain tables remain empty by design under the archive-only storage model.
- BP04's full division acceptance audit **has not passed**. The process-local lookup API is integrated with authenticated player commands and ChatGPT's bounded tool contract. The separate police adapter requires an active officer principal, live policy grant and durable audit; no production grants have been provisioned, so it remains default-deny. BP02 now supplies 420/420 stable parcel design IDs and 420/420 stable address design IDs, reconciled to all property and road/district/neighbourhood references. Operationally approved canonical parcel/address identities remain zero because geometry, frontage and address placement have not passed the operational geography release gate. The latest frontage audit found 415 road matches, 3 road conflicts and 2 parcels with no frontage candidate; see the integration record for the exact IDs. See [lookup design](docs/implementation/BP04-gameplay-lookup.md), [player/police/geography integration](docs/implementation/BP04-player-police-geography-integration.md) and [full acceptance audit](docs/implementation/test-evidence/BP04-full-acceptance-audit-2026-11-25.md).
- No resident, police-personnel, case or evidence production seed records have been loaded. Population admission is uncapped under SW-CANON-003. Production simulation seeding beyond the approved BP04 archive release remains blocked.
- The storage/write gate remains mandatory for every future Neon write: measure the current baseline, estimate incremental bytes and MB/MiB with assumptions/range, show the projected total and wait for explicit user approval.

Provider-reported logical-size metadata is a different measurement from PostgreSQL `pg_database_size`; do not compare or substitute the two without an explicit metric definition.

## Latest canon decisions — 2026-11-24

- Adopted [SW-CANON-001 — Population Scope and Foundational Geography](docs/blueprint/decisions/SW-CANON-001-population-scope-and-foundational-geography.md).
- Population accounting has a closed distinct-person counting formula: usual residents ∪ persons physically present ∪ active Saltwater Police Service members; one person ID counts once. Opening target: 9,000 civilian residents + 500 police personnel = 9,500 unique people. There is no population ceiling or headroom.
- Foundational geography is fixed: one contiguous coastal island city-state, 12 km × 9 km fictional local grid, eastern harbour, eight districts and 24 neighbourhoods. Detailed map construction and routing validation remain implementation work.
- BP-02 and BP-03 updated; SW-DB-001 now references the adopted canon. BP04 now has a 10,000-business source registry baseline; full registry and gameplay acceptance remains open.
- The approved BP38-01 migration writes are complete; no operational geography import or simulation seed data has been authorised or performed.

## BP04-03 — citywide terrain/obstacle survey coverage grid

SW-TERRAIN-SURVEY-GRID-001 divides the fictional 12 km × 9 km city planning extent into 432 500 m coverage cells. Each cell carries district/neighbourhood lineage, generated property/building candidate references, road/route candidate coverage, terrain/water intersections and explicit evidence gaps for elevation and physical obstacles. Cells are coverage-planning units, not parcels or physical assets. No terrain or obstacle facts, survey priority, passability or access are inferred. Workflow: .github/workflows/bp04-03-terrain-obstacle-survey-coverage-grid.yml.

## BP04-03 — detailed terrain and physical-obstacle register

The geometry-derived SW-TERRAIN-OBSTACLE-DETAIL-001 register (runtime/terrain_obstacle_detail_register.py) preserves source terrain polygons and adds planar area/perimeter, bounding boxes, centroids, boundary rings/edges, edge lengths/bearings, district/neighbourhood overlays and lineage-linked route-centreline intersections. Obstacle classes remain separately inventoried; classes without supplied source records are marked as coverage gaps, never asserted absent. No elevation, gradient, material, condition, passability, legal access or egress is inferred. Workflow: .github/workflows/bp04-03-terrain-obstacle-detail-register.yml. Generated artifact is read-only and is not an operational terrain/obstacle layer.

## BP04-03 — terrain, elevation and physical-obstacle source model

The read-only source model [SW-TERRAIN-OBSTACLE-001](runtime/terrain_obstacle_source_model.py) inventories terrain and physical-obstacle evidence without inventing missing facts. It recognises elevation surfaces, contours, spot elevations, terrain features, retaining structures, walls, fences, gates, drainage structures and natural/other barriers. Current SW-GEO-V1 supplies one terrain polygon (Central-Western Ridge) and no elevation surfaces, contours, spot elevations or mapped physical-obstacle records. This is a source-coverage statement, not proof that absent features do not exist. Elevation, vertical datum, gradient, obstacle dimensions/material/condition, traversal, accessibility, legal access and emergency egress remain null, unknown or not assessed. The 47 existing route-centreline/ridge intersections remain contextual only. No operational terrain/obstacle records, route approvals or Neon writes are created. Regression workflow: [BP04-03 Terrain and Physical Obstacle Source Inventory](.github/workflows/bp04-03-terrain-obstacle-source-inventory.yml).

## Detailed map and road network — SW-GEO-V1

- [Open the master Saltwater map (SVG)](docs/maps/saltwater-master-map-v1.svg)
- [Machine-readable geography and routable road graph](data/geography/saltwater-geography-v1.json)
- [Map register, network specification and limitations](docs/maps/README.md)

The initial map baseline contains 8 districts, 24 neighbourhoods, 42 named roads, 367 junction nodes, 685 connected road/bridge segments and 5 named route definitions. It uses the fictional `SW-LOCAL-01` metre grid. Structural graph checks passed at generation time; parcel/address/building coverage and full BP-02 operational acceptance remain outstanding. This is planning-grade fictional geometry, not survey-grade, and no Neon production data was changed.


## Core universal naming standard — SW-UNS-001

**Adopted 2026-11-24 as a core, mandatory Saltwater foundation.** The standard applies across all 44 active blueprint divisions and every named entity: people, roads, places, properties, buildings, businesses, organisations, police units, vehicles, equipment and operational records. One shared registry must enforce permanent entity IDs, globally unique canonical names, normalization, exact/near-duplicate checks, reservations, concurrency safety, aliases and immutable historical name records. The sole user-approved exception allows the sovereign territory and playable city to both retain the exact name Saltwater, with separate IDs; no other entity may use that name. Domain-specific naming vocabularies are allowed; domain-specific bypasses or competing registries are not.

- [Read SW-UNS-001 — Universal Naming Standard](docs/blueprint/decisions/SW-UNS-001-universal-naming-standard.md)
- Existing adopted names must be preserved and registered before new names are generated, including the eight districts, 24 neighbourhoods and 42 named SW-GEO-V1 roads.
- Policy adoption is complete. SW-NAM-001 is approved; core disposable SQL/Python/PostgreSQL acceptance passed in runs `45409845359` and `45410340222`. Final storage-detail run `45411243093` passed. Populated registry relations total 12,279,808 bytes (4,546,560 heap; 7,643,136 indexes; 90,112 TOAST/auxiliary). No Neon production changes were made or authorised.

### Universal naming implementation

The adopted core naming policy is being implemented through [SW-NAM-001 — Universal Naming Registry, Generator and Enforcement](docs/implementation/approval-packages/SW-NAM-001-universal-naming-registry-generator-and-enforcement.md). Committed slices include disposable proposal `0009`, Python normalization/registry and transactional PostgreSQL adapter, deterministic candidate generation, geography/person adapters, dry-run canon inventory, immutable generator manifests, SQL/Python/concurrency/rollback/restore tests and disposable PostgreSQL CI. **Core regression and disposable identity mapping are verified**: full Python and PostgreSQL jobs passed in [run 45441551968](https://github.com/Joshuaogri/saltwater/actions/runs/45441551968), including all 100 geography identity-map entries and naming reservations, former 10,000-person boundary test (historical; superseded), access controls, checkpoint-manifest capture and backup/restore. The full 10,000-person fixture grew its disposable database by 2,334,720 bytes (2.226562 MiB); full database size was 32,250,903 bytes. At the full fixture stage, 10,111 name reservations occupied 8,642,560 bytes total (854.77 bytes/reservation). Detailed heap/index/TOAST figures and the restore manifest are in [SW-NAM-001 run evidence](docs/implementation/test-evidence/SW-NAM-001-run-0001.md). The checkpoint validator intentionally remains partial: business-minimum, player-absence-freeze and permission/hidden-truth gates were not executed. BP-04 and other operational entity adapters remain NOT CONNECTED until their authoritative schemas exist. The 100-entry identity map is validated only in disposable PostgreSQL; no operational canon import, production spatial-ID allocation or Neon seed/write occurred. See [SW-NAM-001 integration coverage audit 0001](docs/implementation/test-evidence/SW-NAM-001-integration-coverage-audit-0001.md) for connected/NOT CONNECTED domain coverage.


## BP40-02 — stable player command catalogue and typed parser

The user approved BP40-02 on 2026-11-24. The implementation is committed directly to `main`: [canonical catalogue/parser](runtime/player_commands.py), [player command interface](runtime/player_interface.py), authorization gateway, trusted host adapter and ChatGPT tool handler all use the same parser and command metadata. The registry contains the existing fourteen command forms only; no new police-domain capability or permission was added. Typed parse failures distinguish empty, malformed, unknown, missing-argument, invalid-argument-count and invalid-value input. Help and [machine-readable tool schema](docs/integration/player-command-tool.schema.json) expose the same contract. The full Python regression, dedicated parser acceptance, full disposable PostgreSQL regression and database migration validation passed; see [BP40-02 run 0001 evidence](docs/implementation/test-evidence/BP40-02-run-0001.md). The registry and parse-result structures are immutable. No Neon production change occurred.


## SW-DB-001 — canonical world provisioning (approved; disposable implementation verified)

The user approved SW-DB-001 on 2026-11-24 for GitHub main development and disposable PostgreSQL testing only. [Proposal 0010](db/proposals/0010_canonical_world_provisioning.sql) extends the existing universal naming registry with a business adapter and adds business-owned identity/lifecycle history plus immutable provisioning-batch metadata. The deterministic [opening fixture](tests/pkg001/sw_db_001_world_fixture.sql) targets 9,000 resident-cohort people + 500 police-subset-cohort people = 9,500 distinct living identities, with no population headroom, and 10,000 distinct named businesses. The police subset and business category/legal-form/staff-band variety are test-only labels; no police appointments or detailed geography are fabricated, and business sites remain unassigned. Generator v2 creates deterministic pronounceable pseudowords, while the immutable batch manifest records source revision and separate person/business SHA-256 content checksums. [Manifest](data/fixtures/sw-db-001-opening-manifest.json) and [candidate model](docs/architecture/SW-DB-001-canonical-world-data-model.md) document the boundaries. The [dedicated disposable workflow](.github/workflows/sw-db-001-disposable.yml) passed both Python and PostgreSQL 16 jobs in [run 45456851773](https://github.com/Joshuaogri/saltwater/actions/runs/45456851773). It verified the 9,500-person/10,000-business fixture, 10,000 unique business names, 0-byte same-manifest repeat delta, both restored content checksums, backup/restore, historical 9,999-person final-slot admission under the former 10,000 ceiling; current policy is uncapped and world tick 0. Proposal 0010 schema growth was 278,528 bytes; the opening fixture added 39,632,896 bytes (37.796875 MiB) in 169.295 seconds (115.18 fixture rows/second). Person-domain relations totalled 5,259,264 bytes (553.61 bytes/person); business-domain relations 4,399,104 bytes (439.91 bytes/business). Full measurements and limitations are recorded in [SW-DB-001 run 0001 evidence](docs/implementation/test-evidence/SW-DB-001-run-0001.md). This is disposable test evidence only: no Neon production connection, migration, seed, import, upload or configuration change occurred; production write authority remains NONE.


## BP04 — physical built-world records

[BP04-01 — Property, Building, Premises, Unit and Access-Point Identity Foundation](docs/implementation/approval-packages/BP04-01-property-premises-identity-foundation.md) is approved, implemented and verified on `main`. The corrected disposable PostgreSQL 16 workflow [run 45477359265](https://github.com/Joshuaogri/saltwater/actions/runs/45477359265) passed both Python regression and full disposable PostgreSQL acceptance. The corrected acceptance checks all three access-point creation-history rows, including the deliberately unnamed access point.

**BP04-02 — Deep Physical Asset and Space Profiles** is approved and implemented as a disposable-only candidate migration `0012_bp04_physical_asset_detail_profiles.sql`. It adds versioned typed profiles for all five physical identity types; provenance-rich measurements; building levels/components; premises rooms; utility systems; physical features; element-level condition assessments; defects; and knowledge-state assertions. Profiles and child records are append-only; revisions are additional effective-dated records. Its acceptance tests and workflow integration are committed on `main`; full Python regression and disposable PostgreSQL 16 acceptance passed in [run 45478587738](https://github.com/Joshuaogri/saltwater/actions/runs/45478587738). The completed run applied proposals 0002–0012, measured migration-only schema growth, provisioned and measured the deterministic fixture, passed BP04-01 and BP04-02 SQL acceptance, verified idempotency, query latency and backup/restore, passed the historical concurrent final-slot test under the former cap (superseded by SW-CANON-003), and completed final SW-DB-001 reconciliation. Detailed byte-level step output was not exposed by the available workflow API response, so no new exact BP04-02 storage figure is asserted here. See [BP04-02 run 0001 evidence](docs/implementation/test-evidence/BP04-02-run-0001.md).

**Mandatory physical-record depth:** property, building, premises, unit and access point records must be extensive, structured and individually meaningful. Do not stop at IDs and names. Capture applicable classification/use, physical form, dimensions and measurement basis, floor/space structure, materials/components, utilities/services, facilities, condition by element, defects/hazards, accessibility, security/physical controls, access modes/restrictions, capacity/suitability, lifecycle and inspection/maintenance history. Every material fact must retain source/provenance, confidence/quality and recorded/effective chronology. Unknown, not assessed, not applicable, not present and measured zero must remain distinct. Use typed, normalised child records; do not collapse detail into unstructured notes or one oversized JSON field. Do not invent missing facts or false precision.

The detailed profile model does **not** populate the actual Saltwater property inventory, ownership/tenancy/occupancy, or business operators. No actual Saltwater property/building/premises/unit/access-point population has been seeded. BP04-02 passed full Python and disposable PostgreSQL 16 acceptance in [run 45478587738](https://github.com/Joshuaogri/saltwater/actions/runs/45478587738); see [BP04-02 run evidence](docs/implementation/test-evidence/BP04-02-run-0001.md). [BP04-03 — City Physical Inventory and Geography-Linked Population](docs/implementation/approval-packages/BP04-03-city-physical-inventory-and-geography-linked-population.md) was approved on 2026-11-24 for GitHub `main` implementation and disposable PostgreSQL testing only. Stage A's read-only geography audit is committed in [runtime/geography_readiness.py](runtime/geography_readiness.py), with regression tests in [test_geography_readiness.py](tests/pkg001/test_geography_readiness.py) and a dedicated [GitHub Actions workflow](.github/workflows/bp04-03-geography-readiness.yml). The audit checks the committed district/neighbourhood/road/network structure and keeps the 100 resolved stable source-to-entity_code mappings, absent parcel/address fabric and absent footprints/entrances explicit. It cannot approve BP-02 geography. The audit passed in [run 45480493889](https://github.com/Joshuaogri/saltwater/actions/runs/45480493889): 28/28 checks passed; all 100 source identities are mapped one-to-one to stable entity_code values; no spatial IDs were fabricated or assigned. See [BP04-03 Stage A run evidence](docs/implementation/test-evidence/BP04-03-stage-a-run-0001.md) and the [100-record reconciliation register](data/geography/bp04-03-stage-a-source-spatial-reconciliation-v1.json). Stage A structural audit is verified; all 100 source identity mappings are resolved to stable entity_code values. Database-specific spatial_id surrogates are resolved by entity_code at materialisation. Stage B now has a BP-02-owned candidate schema in [proposal 0013](db/proposals/0013_bp02_parcel_address_candidate.sql), with parcel profiles, structured address locators/frontage, parcel lineage, address aliases, kind guards, checksum verification and append-only controls. Its Python and disposable PostgreSQL acceptance passed in [run 45481959712](https://github.com/Joshuaogri/saltwater/actions/runs/45481959712); schema-only growth was 294,912 bytes and the proposal source is 10,668 bytes. See [Stage B run evidence](docs/implementation/test-evidence/BP04-03-stage-b-schema-run-0001.md). The schema foundation is verified. Stage B now also has a deterministic [parcel/block candidate generator](runtime/parcel_candidate_generator.py), five regression tests and a dedicated [candidate workflow](.github/workflows/bp04-03-parcel-candidates.yml). Run [45482818681](https://github.com/Joshuaogri/saltwater/actions/runs/45482818681) passed: 396 block-scale candidates across all 24 neighbourhoods; 36 water-conflict cells excluded; 392 road-edge matches and 4 frontage-unresolved candidates. The generated artifact is 11,656 bytes compressed and has manifest SHA-256 `6afc12c8e27717523bb581057da8c936481b1950faa5703f52bb5e7560e8cba4`; see [Stage B candidate evidence](docs/implementation/test-evidence/BP04-03-stage-b-parcel-candidates-run-0001.md). These are 500m planning block candidates, not final cadastral parcels. The generator was refined to calculate exact water polygon-to-cell intersection area for the current single-ring SW-GEO-V1 water polygons (Sutherland–Hodgman clipping); unsupported holes/geometry fail closed. Refined [run 45483557867](https://github.com/Joshuaogri/saltwater/actions/runs/45483557867) passed all 7 tests, retained 396 candidates / 36 excluded water cells / 392 road-edge matches / 4 frontage-unresolved, and emitted manifest SHA-256 `4da7999ef7b5f98b3b1214096f11fbce633317ae38585ca231f6f8131c3c39bf`. Its artifact is 11,815 bytes compressed: [candidate artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45483557867/artifacts/14962966036). Evidence: [Stage B candidate run 0001](docs/implementation/test-evidence/BP04-03-stage-b-parcel-candidates-run-0001.md). The generator now also validates candidate containment and pairwise interior overlap: 432 source grid cells reconcile to 396 candidates plus 36 water-excluded cells; zero candidate overlaps and zero out-of-neighbourhood candidates. Eight Python tests passed in [run 45483804394](https://github.com/Joshuaogri/saltwater/actions/runs/45483804394). Latest manifest SHA-256 `83ec53dc09f51483110e1e564b82919d2da63a0f5c5adcd92b42e04bf508f85f`; artifact size 12,033 bytes compressed: [artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45483804394/artifacts/14962257890). This validates generated candidate rectangles only, not cadastral topology. The 15m road-reserve inset remains provisional; the unallocated area is not classified as road, public space or developable land. Road access, land-use capacity and full parcel topology remain. No spatial IDs or canonical addresses were assigned; all 100 source identities are resolved to stable entity_code values; database-specific spatial_id surrogates are looked up during materialisation. No database or Neon production write occurred.


BP04-03 Stage B now imports the 396 generated candidate parcels into disposable PostgreSQL 16 through [the guarded importer](runtime/parcel_candidate_importer.py). [Run 45484639045](https://github.com/Joshuaogri/saltwater/actions/runs/45484639045) passed: 396 candidate identities, 396 checksummed geometry versions and 396 parcel profiles; zero address identities; repeat import inserted zero rows and had 0-byte database growth. First import added 1,187,840 database bytes in the disposable CI database (739.125 ms); proposal 0013 schema growth was 294,912 bytes and its SQL source was 10,668 bytes. Full [ingestion evidence](docs/implementation/test-evidence/BP04-03-stage-b-disposable-ingestion-run-0001.md). These are candidate records only; no operational geography approval, canonical addresses, or Neon writes occurred.


BP04-03 Stage C road-centreline and road-reserve design is now resolved and verified in [run 45487528624](https://github.com/Joshuaogri/saltwater/actions/runs/45487528624). Both bridge lengths now reconcile to 2,019.804m from their stored geometry. Fictional canonical standard SW-RDS-V1 defines 18m local streets, 24m district connectors, 30m primary arterials and 24m bridges. Deterministic geometry generated all 685 segment corridor polygons; zero width or bridge-length exceptions remain. The 42-road, 685-segment, 367-node network remains connected with zero degree/membership/endpoint mismatches. Segment polygons intentionally overlap at junctions and must be dissolved before unique reserve-area calculations. The preserved road register is 23,915 compressed bytes ([artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45487528624/artifacts/14962764058)); [full evidence](docs/implementation/test-evidence/BP04-03-stage-c-road-centreline-audit-run-0001.md).


BP04-03 Stage C parcel coverage area reconciliation passed in [run 45486168411](https://github.com/Joshuaogri/saltwater/actions/runs/45486168411). The 24 neighbourhoods total 108,000,000 m² (432 grid cells); 396 candidate parcel interiors total 87,476,400 m²; exact water intersections in 36 excluded cells total 5,740,000 m². The 14,783,600 m² unallocated balance is decomposed into 11,523,600 m² of provisional 15m inset residual and 3,260,000 m² non-water area inside water-hit cell envelopes. Area balance delta: 0 m². These residuals remain unclassified, not assumed to be roads or developable land. The per-neighbourhood audit is retained as a 1,713-byte compressed [workflow artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45486168411/artifacts/14964432302). [Full evidence](docs/implementation/test-evidence/BP04-03-stage-c-parcel-coverage-area-run-0001.md).


BP04-03 Stage C road-reserve dissolve and neighbourhood-boundary reconciliation passed in [run 45488230508](https://github.com/Joshuaogri/saltwater/actions/runs/45488230508). The 685 segment corridor polygons dissolve into one connected road-reserve geometry of 7,057,146.032 m²; 140,804.555 m² of duplicate junction overlap is removed. The dissolved reserve lies entirely inside the city boundary. All 24 neighbourhood polygons exactly partition the 108,000,000 m² city: zero overlap, zero gap, zero outside area. Neighbourhood road-reserve allocations sum to 7,057,146.032 m² with a 0 m² difference. The topology artifact is 9,850 compressed bytes ([artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45488230508/artifacts/14964976654)). [Full evidence](docs/implementation/test-evidence/BP04-03-stage-c-road-centreline-audit-run-0001.md). Next: regenerate parcel candidates against the dissolved fictional road-reserve and water geometry, replacing the provisional 15m inset.


**BP04-03 Stage D geometry-derived parcel candidates — supersedes the earlier 396-cell / provisional 15m-inset candidate layer:** [Disposable PostgreSQL run 45490203072](https://github.com/Joshuaogri/saltwater/actions/runs/45490203072) and [candidate regression run 45490210942](https://github.com/Joshuaogri/saltwater/actions/runs/45490210942) passed. The generator now subtracts the actual dissolved SW-RDS-V1 road reserve and mapped water geometry from each 500m source lineage cell, then splits the remaining land into deterministic valid polygon components. It creates **420** parcel candidates; **418** have a geometric road-reserve edge-contact candidate. The 36 water-intersected cells are no longer excluded wholesale. Area reconciles exactly: 108,000,000.000 m² = 7,057,146.032 m² road reserve + 5,605,030.589 m² water outside road reserve + 95,337,823.379 m² candidate land; delta 0 m² across all 24 neighbourhoods. Candidate manifest: 28,513 compressed bytes ([artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45490203072/artifacts/14965647916)). Disposable PostgreSQL inserted 420 candidate identities, 420 geometry versions and 420 parcel profiles; first-import growth 1,081,344 bytes. Repeat import inserted zero rows and produced 0-byte growth. Zero canonical addresses were created. The first generic labels tripped SW-UNS-001 near-duplicate checks; deterministic unique fictional names now pass through the existing registry without bypassing it. [Full Stage D evidence](docs/implementation/test-evidence/BP04-03-stage-d-geometry-derived-parcel-candidates-run-0001.md). Next: detailed parcel dossier and boundary/frontage review before detailed property/building/premises/unit/access-point inventory. No Neon writes or operational geography activation occurred.


**BP04-03 Stage D detailed parcel dossiers and relationship layer completed:** [Run 45494991970](https://github.com/Joshuaogri/saltwater/actions/runs/45494991970) passed all eight Python suites (41 tests), disposable SQL acceptance, candidate import, dossier import and repeat-import idempotency. All 420 parcel candidates have measured dossiers (area, perimeter, compactness, centroid, representative point, bounds, ring counts, road frontage and water contact). Results: 418 parcels require frontage review; 2 have no road-edge contact; 1,374 parcel-to-road frontage relationships and unreviewed access-location candidates; 100 shared-boundary relationships; 32 water-adjacent parcels and 32 water relationships. These are candidate geometric relationships, not legal frontage, entrances, addresses or operational access points. The five-table append-only dossier schema is proposal 0014; source 10,311 bytes, disposable schema growth 368,640 bytes. First dossier import growth 1,859,584 bytes; repeat import 0 bytes. The 68,438-byte compressed dossier artifact is [preserved here](https://github.com/Joshuaogri/saltwater/actions/runs/45494991970/artifacts/14968720668). [Full evidence](docs/implementation/test-evidence/BP04-03-stage-d-parcel-dossiers-run-0001.md). Next: full-depth property, building, premises, unit and access-point inventory, with BP04-02 physical profiles and provenance. No Neon writes or operational addresses/access points were created.


**BP04-03 Stage E physical-asset candidate generation — first successful slice:** [Run 45502416189](https://github.com/Joshuaogri/saltwater/actions/runs/45502416189) passed seven regression tests and generated 420 property-site candidates, 384 contained building-footprint candidates, 1,327 floor-level premises, 15,199 units and 768 unreviewed building-boundary access-location candidates. 36 candidate properties have no building footprint and remain sites without fabricated structures. The 10,981,615-byte manifest is preserved as a 356,640-byte compressed [artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45502416189/artifacts/14970964187); SHA-256 `b710fcc3f5d08d24154ede08ebf99ec6a2f099a08c7f9c5d310c93ddb8aa30fe`. All five record classes have deterministic identities/names and provenance; geometry tests confirm each building footprint lies within its property candidate. This is candidate generation only: no asset records have yet been imported into PostgreSQL, and generated access points are not operational entrances. No addresses, operational spatial IDs, ownership, tenancy, occupancy or business assignments were created; all 100 source records resolve to stable entity_code values (100 resolved, 0 unresolved). Production spatial_id surrogates remain unassigned until activation and are looked up by entity_code. Full [Stage E evidence](docs/implementation/test-evidence/BP04-03-stage-e-physical-asset-candidates-run-0001.md). Next: complete BP04-02 profile and typed child-record depth, then disposable PostgreSQL schema/import/idempotency/storage/restore acceptance. No Neon production writes occurred.


**BP04-03 Stage E full physical-asset inventory — verified:** [Disposable PostgreSQL 16 run 45504985010](https://github.com/Joshuaogri/saltwater/actions/runs/45504985010) passed 15 Python tests, proposal 0015 migration, full import/SQL acceptance, repeat-import idempotency, query measurements and PostgreSQL 16 backup/restore. The hierarchy contains **420 property-site candidates, 384 building candidates, 1,327 premises, 15,199 units and 768 unreviewed access-location candidates**. All five identity classes have **18,098 typed BP04-02 profiles** and the inventory includes **181,915 detailed child records**: 34,624 measurements, 1,327 building levels, 4,608 components, 3,981 room allocations, 37,979 utility records, 21,417 features, 22,533 condition assessments and 55,446 knowledge-state assertions. There are no fabricated defect records. Proposal 0015 source SQL is 9,238 bytes and disposable schema growth 303,104 bytes. First asset import growth was 130,441,216 bytes; repeat import inserted zero records and grew 0 bytes. Full compressed inventory artifact: 1,523,057 bytes ([artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45504985010/artifacts/14971474446)). [Full Stage E evidence](docs/implementation/test-evidence/BP04-03-stage-e-physical-asset-inventory-run-0001.md).

All records remain generated, non-operational candidates. No canonical addresses, operational spatial IDs, confirmed entrances, ownership, tenancy, occupancy or business assignments were created. All 100 source records now map to stable entity_code values; database spatial_id is generated per database and looked up by entity_code. No Neon production connection, migration, seed, upload or activation occurred. Next dependency is BP-02 geography approval/versioning and source-to-spatial reconciliation before operational parcel/address/entrance identity creation.


## Geography source-identity reconciliation correction (2026-11-24)

The earlier statement that 100 source-to-spatial mappings remained unresolved is superseded. All **100 source records now map one-to-one to stable `sw_geo.entity.entity_code` values**: 8 districts, 24 neighbourhoods, 18 landmarks, 5 routes, 3 geography zones and 42 roads. The exact source record, entity type/kind, canonical name and parent are checked against SW-GEO-V1 by `runtime/geography_identity_reconciliation.py`; the readiness workflow runs regression tests for full coverage, duplicate IDs, incorrect parents and missing records. The reconciliation register now reports 100 resolved and 0 unresolved source-identity mappings.

PostgreSQL `spatial_id` is a GENERATED ALWAYS AS IDENTITY surrogate, so its integer is database-specific and must be looked up using the stable `entity_code` in each database. The portable source manifest intentionally does not freeze a disposable integer as a production ID. This correction resolves source-to-identity mapping; it does **not** approve SW-GEO-V1 for operational seeding, create parcel/address/entrance geometry, or authorize Neon writes. Those separate geography quality and activation gates remain.


**Disposable database materialisation proof:** the existing PKG-001 geography identity SQL fixture has now materialised all 100 `sw_geo.entity` rows and their database-generated `spatial_id` values, with all 100 version/parent/name relationships and naming-registry activations accepted. The materialisation step passed in [workflow run 45508321133](https://github.com/Joshuaogri/saltwater/actions/runs/45508321133). These integers belong to that disposable database only; production IDs remain unassigned and will be generated/looked up by `entity_code` when the operational geography version is activated.


### SW-GEO-V1 geometric QA extension (read-only)

A dedicated standard-library geometry and routing audit is added at `runtime/geography_geometry_audit.py`, with regression coverage in `tests/pkg001/test_geography_geometry_audit.py`. It checks polygon ring validity/self-intersection, point containment, neighbourhood-to-district containment, neighbourhood interior overlap and area balance, segment geometry against node coordinates and declared lengths, city-boundary containment, graph degree/connectivity, and route segment sequencing. The existing BP04-03 geography-readiness workflow runs this audit on relevant `main` changes. The audit is deliberately read-only and always reports operational seed eligibility as false; it does not approve SW-GEO-V1, validate cadastral parcels, establish legal frontage/access, or authorize Neon writes. Acceptance passed in [run 45510749489](https://github.com/Joshuaogri/saltwater/actions/runs/45510749489): 18 Python tests (4 structural, 9 geometric/routing, 5 identity) passed; the structural audit passed 28/28 checks with 100 resolved/0 unresolved source identities; the geometric/routing audit passed 10/10 checks with zero failed checks. City and neighbourhood areas both measure 108,000,000 m²; all 24 neighbourhoods are contained by their assigned districts with no interior overlaps; 367 road nodes form one connected component across 685 segments, with zero endpoint/length, degree or route-sequence exceptions. Full [SW-GEO-V1 geometric QA run 0001 evidence](docs/implementation/test-evidence/SW-GEO-V1-geometric-qa-run-0001.md). This remains read-only planning-geometry QA; no operational geography approval, cadastral/address/entrance acceptance or Neon write occurred.


### BP04-03 independent parcel-dossier geometry QA (read-only)

A second, independent geometry audit now verifies the 420 geometry-derived parcel candidates and their dossiers against the source road-reserve and water layers. It checks parcel containment/non-overlap, road-reserve/water exclusion, complete frontage-to-road-segment geometry, frontage candidate points, unreviewed access-location candidates, water adjacency and the complete measured parcel adjacency register. Successful [workflow run 45511739957](https://github.com/Joshuaogri/saltwater/actions/runs/45511739957) passed 8 regression tests and all 10 audit checks: 420 valid parcel dossiers, 95,337,823.379 m² candidate land, zero interior overlap, 1,374 frontage candidates, 1,374 unreviewed access-location candidates, 100 parcel adjacency relationships and 32 water adjacency relationships, with zero geometry exceptions. The audit is read-only; it creates no canonical addresses or operational access points and does not approve cadastral or operational geography. Full [BP04-03 parcel-dossier geometry QA evidence](docs/implementation/test-evidence/BP04-03-parcel-dossier-geometry-qa-run-0001.md). Next: reconcile parcel frontage/access candidates with the 768 building-boundary access-location candidates, retaining candidate-only status.


### BP04-03 building access and point-contact road-connection reconciliation

The four building-boundary candidates previously left without frontage links are now resolved through two separately classified road-reserve proximity candidates. The affected parcels are `BPC-SWD04N1-004-02` and `BPC-SWD08N1-018-02`, with point-only contact to bridge roads `SWR-B2`/`SWS-0685` and `SWR-B1`/`SWS-0684`. These are not conventional linear frontages: the dossier preserves them as `POINT_CONTACT_ONLY` proximity candidates, and all four building access candidates link to the corresponding same-parcel candidate. No building candidate remains without a road-connection candidate.

The latest independent audits passed: [parcel dossier QA run 45516792963](https://github.com/Joshuaogri/saltwater/actions/runs/45516792963) passed 9 tests and 10/10 checks (420 parcels, 1,374 true frontage candidates and 1,376 access-location candidates); [building access reconciliation run 45516972156](https://github.com/Joshuaogri/saltwater/actions/runs/45516972156) passed 7 tests and 8/8 checks (768 building-boundary candidates, four point-contact links, zero unlinked); [direct connector feasibility run 45516793015](https://github.com/Joshuaogri/saltwater/actions/runs/45516793015) passed 6 tests and 7/7 checks (768 geometric lines feasible under property/building/water checks, zero blocked and zero unlinked). A geometric line is not a driveway, entrance, legal access or traversable/emergency route.

Disposable PostgreSQL validation also passed: [Stage B/Stage D run 45517627917](https://github.com/Joshuaogri/saltwater/actions/runs/45517627917) and [Stage E run 45516793086](https://github.com/Joshuaogri/saltwater/actions/runs/45516793086). Proposal 0016 adds the separate point-contact/nearest-edge candidate classification; its measured disposable schema growth was 24,576 bytes (2,586-byte SQL source). Dossier import growth was 1,933,312 bytes with zero repeat-import growth. Stage E physical asset import growth was 130,744,320 bytes with zero repeat-import growth; 18,098 identities/profiles, 181,915 details, 1,572 geometry candidates, 420 site links and 16,910 relationships were accepted. All 100 stable source entity-code mappings resolved; zero remained unresolved. No production Neon writes or operational access/address records were created. The read-only Neon size remains 9,306,112 bytes.

Full [four-candidate resolution evidence](docs/implementation/test-evidence/BP04-03-four-unlinked-building-access-candidates-resolution-run-0001.md). Continue to keep frontage and point-contact proximity distinct; never promote either candidate to an actual entrance, driveway, legal access or emergency route without separate evidence and review.


### BP04-03 persistent access connector candidates

Stage E now extends beyond boundary-point proposals to a separate, provenance-bearing connector candidate for every building boundary access-location candidate. Each record carries stable candidate IDs, building access-point lineage, road/frontage or road-reserve relationship IDs, road and segment references, a two-endpoint LineString, measured straight-line length, coordinate reference, source manifest checksum and explicit review status. Construction, surface, gradient, barriers, pedestrian/vehicle suitability, accessibility, legal/public access and emergency-egress states remain unknown or not assessed. The four point-contact-only road-reserve cases remain distinct from frontage. The new append-only table is `sw_property.access_connector_candidate` (proposal 0017); disposable PostgreSQL acceptance requires 768 records, including four point-contact-only proximity records. No operational access or Neon production write is involved.


### BP04-03 persistent access connector candidates — validated

[Stage E disposable PostgreSQL run 45519143869](https://github.com/Joshuaogri/saltwater/actions/runs/45519143869) passed. The physical-asset inventory now persists 768 distinct connector candidates in the append-only `sw_property.access_connector_candidate` table, including four explicitly typed point-contact-only road-reserve connections. All 768 connector records retain road-segment lineage, two-endpoint LineString geometry, length, source manifest checksum and unknown/not-assessed physical and legal attributes. The corrected parcel dossier generator now supplies road segment IDs to every frontage access candidate; missing lineage is rejected before import.

The disposable PostgreSQL import added 130,973,696 bytes (130.97 MB decimal), including 768 connector records, 18,098 profiles and 181,915 typed detail records. The connector table occupies 1,007,616 bytes. Re-import of the same manifest grew the database by 0 bytes; backup/restore preserved the connector rows and manifest checksum. No operational access, canonical addresses, or production Neon writes were created. Neon remains 9,306,112 bytes on read-only measurement. See [complete connector candidate evidence](docs/implementation/test-evidence/BP04-03-persistent-access-connector-candidates-stage-e-run-0002.md).


### BP04-03 independent access connector road topology

The new independent topology audit [45519989730](https://github.com/Joshuaogri/saltwater/actions/runs/45519989730) passed all 9 checks and 6 regression tests. It verifies all 768 connector candidates against their building/property/parcel lineage, source road and segment identity, endpoint coordinates, measured length, parent-property containment and road-reserve geometry. It confirms 764 frontage connectors, four distinct point-contact-only road-reserve connectors, and zero unlinked connectors or topology exceptions. This remains geometric QA only; no built or legally usable access route is inferred and no Neon writes occur. See [independent topology audit evidence](docs/implementation/test-evidence/BP04-03-independent-access-connector-road-topology-run-0001.md).


### BP04-03 route-corridor centreline candidates — validated

[Route-corridor audit 45520905232](https://github.com/Joshuaogri/saltwater/actions/runs/45520905232) passed all 7 checks and 6 regression tests. The generated CI artifact contains 768 traceable two-dimensional centreline candidates: 764 frontage-linked and four point-contact/proximity-linked. There are zero unresolved connectors, mapped building intersections, mapped water intersections, originating-building interior crossings or road-reserve overlaps. Forty-seven centrelines intersect the mapped Central-Western Ridge terrain feature; this is recorded as context, not as an impassable obstacle. Other-building separation ranges from 31.894 m to 480.755 m, which is not available route width or a safety clearance.

No corridor width, available width, gradient, surface, barriers, accessibility, legal/public access or emergency-egress state is inferred: these remain null, unknown or not assessed. The artifact is CI-only; no production database write or operational access activation occurred. See [route-corridor candidate evidence](docs/implementation/test-evidence/BP04-03-route-corridor-centreline-candidates-run-0001.md).

### BP04-03 terrain evidence intake and append-only review register — validated

[Evidence intake and review workflow 45568025845](https://github.com/Joshuaogri/saltwater/actions/runs/45568025845) passed all **12 regression tests** and generated the source-linked [read-only evidence register artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45568025845/artifacts/15001455213) (1,061 bytes; SHA-256 `4142a88b349ae143b9e82a9f1c3c0d47df2d72b7ee79519bc2709bfbef80c446`). The register preserves stable evidence/subject IDs, evidence type, capture and submission times, actor/source references and hashes, collection method, instrument/calibration references, observation geometry, typed measurements, uncertainty, attachment hashes, chain-of-custody, validity intervals, supersession and append-only reviewer decisions. Accepted evidence remains non-operational and cannot automatically activate a physical fact. Terminal review decisions cannot be overwritten; changes require new records. The baseline contains 0 submitted observations, 0 review events, 0 accepted evidence records and 0 operational facts activated; 7/7 model checks passed. No survey facts were fabricated and no production database writes occurred. Full [run 0001 evidence](docs/implementation/test-evidence/BP04-03-terrain-evidence-intake-review-register-run-0001.md). Next: field-survey work orders and inspection protocols tied to survey cells and source subjects, including measurement requirements and instrument/calibration controls.

## BP04-03 — canonical fictional physical world (SW-PHYS-V1)

Saltwater now has a populated, playable physical geography layer in `data/geography/saltwater-physical-world-v1.json`. This is authored fictional game canon, not an empty survey-candidate register. It defines **9 terrain zones** with elevation ranges on the fictional SW-VERT-01 datum, landform, substrate, ground condition and gameplay context. It also defines **32 physical assets** with individual IDs, names, neighbourhood placement, geometry, height, width, construction material, condition and continuity: retaining walls, masonry walls, fences, gates, reservoir embankment, culvert, open/covered drainage, quay walls, flood wall, seawall and acoustic barrier. The dataset includes movement rules for barriers, gates, drainage and road-based vehicle travel. Gates have game operating states and access schedules; the existence of a gate does not imply it is open. All coordinates are fictional SW-LOCAL-01 coordinates. Automated validation checks geometry, parent-neighbourhood containment, unique IDs, dimensions, materials, terrain datum and required feature categories. Workflow: [Saltwater Canonical Physical World Validation](.github/workflows/saltwater-physical-world-validation.yml).

## BP04 — canonical playable property world (SW-PROPERTY-WORLD-V1)

The property-world generator now converts Saltwater's deterministic fictional parcel/building design into persistent in-game records. It creates one canonical property identity and street address per generated property site; links buildings, floor-level premises, units and ownership interests; creates the referenced property-holding organisations; and supplies named rooms, building components, site boundary/yard/parking/drainage/waste features, utility connections, construction profiles and condition states. Building access locations become actual fictional entrances, service entrances and emergency exits, each linked to a constructed in-game route and a named road. The four proximity-only building connections are represented as shared access spurs rather than being left unserved. Sites without buildings receive a site gate and pedestrian/maintenance path. Units remain unassigned: this dataset creates no residents or businesses and does not create population records or impose a population admission ceiling. Output is stored as normalized, columnar textual JSON at `data/property/saltwater-property-world-v1.json` so repeated field names are stored once rather than repeated across thousands of unit/component rows. It is generated and committed to `main` by [Saltwater Canonical Property World Build](.github/workflows/saltwater-property-world-build.yml). Regression tests verify identity uniqueness, property/building/premises/unit lineage, addresses, ownership references, access-route continuity and population isolation.

### Current generated baseline

The committed property-world baseline contains **420 properties, 384 buildings, 1,327 premises, 15,199 units, 420 addresses, 804 access points and 804 constructed access routes**. It also contains 420 ownership interests and property-holding organisations, 4,992 building-component records, 5,308 named room records and 2,100 site-feature records. The 36 sites without a building have a site-level entrance and maintenance path. The four proximity-only cases are represented by shared access spurs. The unit register creates no residents and leaves all units unassigned. The columnar JSON file is **12,788,522 bytes** (about 12.19 MiB), down from the first expanded-object encoding of 23,833,730 bytes. The property-world workflow passed all **11 regression tests**, including parsing the persisted JSON file and checking the record totals.

## BP04 — 10,000-business registry foundation (SW-BUSINESS-REGISTRY-V1)

The next built-world layer is a deterministic registry of **10,000 distinct Saltwater businesses**, distributed across 15 fictional sectors. Every business receives its own immutable business ID, registered name, trading name, activity, legal form, size, employee band, operating status and establishment. Each establishment links to a canonical property, building, premises, unit and street address. Business-to-unit occupancy is stored as a separate time-valid relationship. Home-based businesses are used where needed to represent the full range of local economic activity without inventing extra properties or buildings. Employee bands do not create people: the registry creates zero residents, staff-person records or additional population. Textual columnar JSON is persisted at `data/business/saltwater-business-registry-v1.json` by [Saltwater 10,000 Business Registry Build](.github/workflows/saltwater-business-registry-build.yml).

### Current business registry baseline

The generated registry now contains **10,000 distinct businesses**, **10,000 establishments** and **10,000 business-to-unit links** across **15 sectors**. The baseline comprises 9,400 active, 286 seasonal and 314 temporarily inactive businesses. All 10,000 establishments resolve through the property/building/premises/unit/address hierarchy. No staff or resident person records are created. The compact columnar textual JSON file is **8,025,670 bytes** (about 7.65 MiB). The build and its regression tests passed; the registry is committed on `main`.

### Business operations and opening-hours records

The next textual world layer adds a weekly operating schedule for every registered establishment. Each business has seven explicit weekday rows (70,000 daily records across 10,000 businesses), local customer opening and closing times, service windows, staff shift patterns, delivery windows, operational status and an access reference for dispatch. Seasonal and temporarily inactive businesses receive appropriate closure states. These schedules do not create employee, customer or resident person records and do not create person records or impose a citywide population ceiling. Source: `runtime/business_operations_generator.py`; output: `data/business/saltwater-business-operations-v1.json`; regression tests: `tests/pkg001/test_business_operations_generator.py`.


## SW-CANON-002 — primate city and global international hub

**Adopted 2026-11-25 as binding canon across the active BP01–BP44 blueprint.** Saltwater is the sovereign city-state's single playable metropolis and dominant national and international hub: the highest national and international levels of government, diplomacy, corporate headquarters, banking and finance, entertainment, media, technology, healthcare, education, hospitality, professional services, trade and culture are concentrated here. Saltwater is also a world-leading maritime transit, export, transshipment and logistics exchange hub, comparable in strategic role to the Suez Canal and the world's major port, financial and commercial centres. It must never be modelled as an ordinary small city.

Population admission is uncapped; it does not limit corporate scale, subsidiaries, establishments, institutional capacity, cargo throughput, vessel movements, passenger flows, international reach or economic activity. Transient people must continue to be counted under the existing population rules; this canon does not authorise bypassing canonical person identity or population accounting. The existing 10,000-business registry is an initial baseline, not a ceiling on global corporate presence or a claim that all businesses are small. Future property, business, transport, port, airport, institutional, economic and police systems must reflect this global primate-city role.

- [Read SW-CANON-002 — Primate City and Global International Hub](docs/blueprint/decisions/SW-CANON-002-primate-city-global-hub.md)


## BP-04 — property ownership, tenancy and occupancy (SW-PROPERTY-TENURE-V1)

The first property tenure layer is generated and committed on `main`. The deterministic generator consumes the existing compact property-world and business-registry datasets rather than rebuilding geometry, and writes a compact columnar JSON dataset at [`data/property/saltwater-property-tenure-v1.json`](data/property/saltwater-property-tenure-v1.json) (10,833,623 bytes; approximately 10.33 MiB).

The dataset contains:
- 420 current property ownership interests, with chronological fictional acquisition and transfer events and resolvable historical owner organisations.
- 420 current property-management appointments, with separate property-management organisations where appointed.
- 10,000 current commercial leases, licences or operating concessions, each linked to its landlord, business, establishment, property, building, premises and unit.
- 2,500 expired historical agreement records, retained alongside current agreements.
- 10,000 current business occupancy records.
- 15,199 unit occupancy-state records. Residential units remain unallocated for the separate population-allocation process; no resident or other person records are created.
- Contractual rent bands and repair/renewal terms are references only. Rent postings, balances and accounting remain BP-34.

The output uses the same lossless textual columnar representation as the property-world baseline. The build reuses persisted canonical property and business datasets, avoiding duplicate geometry generation. Regression workflow [45577532056](https://github.com/Joshuaogri/saltwater/actions/runs/45577532056) completed successfully, including generation, six tenure regression tests and persistence to `main`.

## BP-04 — weekly business operating schedules (SW-BUSINESS-OPERATIONS-V1)

The weekly schedule layer is generated and committed at [`data/business/saltwater-business-operations-v1.json`](data/business/saltwater-business-operations-v1.json) (15,319,899 bytes; approximately 14.61 MiB). It contains 70,000 daily opening/service/shift/delivery schedule records (seven per establishment) and 10,000 weekly profiles. Build and regression workflow [45574250446](https://github.com/Joshuaogri/saltwater/actions/runs/45574250446) completed successfully. Schedules do not create staff, customers or resident person records.

These datasets remain in GitHub only. No Neon upload or production seed write has occurred. Neon upload remains scheduled after the property-management layers are completed, with compact import packaging, a fresh live storage measurement, an incremental/projected storage estimate and explicit approval before any production write.


## BP-04 — building systems, utilities and metering (SW-BUILDING-SERVICES-V1)

The first building-services layer is generated, regression-tested and persisted on `main`. It consumes the existing compact property-world and tenure datasets and is stored as compact textual columnar JSON at [`data/property/saltwater-building-services-v1.json`](data/property/saltwater-building-services-v1.json) (16,961,533 bytes; approximately 16.18 MiB).

The dataset contains:
- Four citywide utility operators: electricity, potable water, wastewater and telecommunications.
- 1,680 property utility connections and 1,680 linked master utility accounts across 420 property sites.
- 32,078 meters: property master meters plus dedicated electricity and water submeters for all 15,199 units.
- 2,862 building systems across 384 buildings, including electrical distribution, water distribution, wastewater/sanitary, HVAC, fire protection, security/access control, building controls and vertical transport where installed.
- 6,431 equipment assets with installation year, condition, operational state, maintenance class and replacement priority.
- 2,862 system inspection schedules with intervals, last inspection years and next-due simulation ticks.
- 10,000 business utility-responsibility assignments linked to current occupancy records and dedicated unit submeters.

The layer records service availability, capacity bands, redundancy, account responsibility, equipment condition and inspection schedules. It does not create bills, meter readings, balances, financial postings, residents, employees or other person records. BP-34 retains authority over financial transactions; the population ledger remains unchanged.

Build and seven regression tests passed in workflow [45578689850](https://github.com/Joshuaogri/saltwater/actions/runs/45578689850). The final regression-test optimisation also passed the regenerated workflow [45578778424](https://github.com/Joshuaogri/saltwater/actions/runs/45578778424).

This dataset remains in GitHub only. No Neon upload or production seed write has occurred. Neon preparation remains after the remaining property-management layers, with compact import packaging, a fresh live database storage measurement, projected incremental storage and explicit approval before production writes.


## BP-04 — property maintenance, defects and repairs (SW-PROPERTY-MAINTENANCE-V1)

The maintenance and repair layer is generated from the persisted property-world, tenure and building-services datasets. It establishes:
- 384 integrated building maintenance plans and 1,920 linked maintenance cycles.
- 3,282 inspection schedules covering all 2,862 building systems and all 420 property sites.
- 3,169 equipment-linked defect records with severity, discovery basis, operational and safety implications, urgency, root-cause profile and temporary controls.
- 3,169 linked work requests; 2,119 open corrective work orders with trade requirements, responsible maintenance contractors, managing organisations, duration bands, line items, materials and lifecycle events.
- 2,119 material issue records, 384 building emergency-maintenance procedures, equipment warranties and capital replacement forecasts.
- 11 specialist fictional maintenance contractor organisations; contractor organisations are not individual people.

The generated dataset is compact columnar JSON (9,261,100 bytes). Seven regression tests passed in [workflow 45579288100](https://github.com/Joshuaogri/saltwater/actions/runs/45579288100). The generator and tests verify property/building/system/equipment/work-order linkages, full inspection coverage, deterministic manifests and zero person, population or financial postings.

No invoices, payments, cost ledger, capital commitments, residents, employees or contractor-person records are created. BP-34 retains financial authority. The dataset is committed to GitHub `main` only; no Neon upload or production seed write has occurred.

- [Maintenance dataset](data/property/saltwater-property-maintenance-v1.json)
- [Generator](runtime/property_maintenance_generator.py)
- [Regression tests](tests/pkg001/test_property_maintenance_generator.py)
- [Build workflow](.github/workflows/saltwater-property-maintenance-build.yml)


## BP-04 — property security and access control (SW-PROPERTY-SECURITY-ACCESS-V1)

The property security layer is generated from the canonical property, tenure and building-services records:
- 804 door/gate records and 804 linked lock records, covering every canonical property/building access point.
- 1,233 controlled physical key records across 1,233 mechanical key cylinders, with restricted keyway profiles, duplicate controls and organisation-managed key cabinets.
- Electronic door-controller/reader devices for electronically controlled entrances.
- 18,830 access zones across building entry, building security areas, premises and individual units.
- 10,000 business-occupancy access groups, permission sets and organisation-level assignments linked to current leases/concessions and unit occupancy.
- Door policies cover schedules, contractor/work-order authorisation, visitor passes, lost-credential revocation and emergency override audit.

The model preserves free emergency egress and does not issue credentials to named people. Individual credential assignment, access logs and key issue events are runtime gameplay records, not fabricated baseline history. No residents, employees, person credentials, population records, invoices or financial postings are created.

Generation and seven regression tests passed in [workflow 45579877325](https://github.com/Joshuaogri/saltwater/actions/runs/45579877325). The compact columnar dataset is 13,065,912 bytes.

- [Security and access dataset](data/property/saltwater-property-security-access-v1.json)
- [Generator](runtime/property_security_access_generator.py)
- [Regression tests](tests/pkg001/test_property_security_access_generator.py)
- [Build workflow](.github/workflows/saltwater-property-security-access-build.yml)

No Neon upload or production seed write has occurred.

## BP-04 — property condition, valuation, insurance and taxation (SW-PROPERTY-VALUE-RISK-TAX-V1)

Implemented on `main` and generated from the persisted property, tenure, building-services, maintenance and security datasets. The deterministic compact columnar dataset contains 804 site/building condition assessments; 420 land valuations; 384 building-improvement valuations; 804 whole-property/building asset valuations; 1,327 premises valuations; 420 property insurance policies with 1,260 coverage records; 420 property risk profiles; 420 annual 2026 property-tax assessments; 420 exemption-screening records; five fictional insurer organisations; and one annual property-tax rule. Valuations use fictional SWC simulation units and replacement-cost/land-assessment profiles, not real market quotes. Condition records reference the existing defect and building-system baseline. Tax assessments remain assessed-not-billed; exemption is not presumed. No insurance claims, premiums, tax bills, invoices, payments, financial postings, residents or other person records were created. BP-34 retains transaction authority. Seven regression tests passed and the dataset was persisted in [run 45601885026](https://github.com/Joshuaogri/saltwater/actions/runs/45601885026). Output size: 1,309,420 bytes (~1.25 MiB); manifest SHA-256: `921a3dd9274d74a53e8113c78099224a9a4a5b103532edcb672a21a7c8eb165e`.

- [Property valuation, insurance and tax dataset](data/property/saltwater-property-value-risk-tax-v1.json)
- [Deterministic generator](runtime/property_value_risk_tax_generator.py)
- [Regression tests](tests/pkg001/test_property_value_risk_tax_generator.py)
- [Build workflow](.github/workflows/saltwater-property-value-risk-tax-build.yml)

## BP-04 — property development control, building control and lawful use (SW-PROPERTY-DEVELOPMENT-CONTROL-V1)

Implemented on `main`; the deterministic generator consumes the persisted property, tenure, building-services, maintenance and valuation/condition datasets. It records 420 site development plans; 384 existing-building planning permissions; 384 building-control cases; 384 completion/safe-use certificates; 384 periodic inspection schedules; 1,327 premises lawful-use certificates; 15,199 unique unit-level use-compliance records; 72 approved pre-construction development projects; and four development-control rule profiles covering port/maritime, logistics, residential and critical digital infrastructure. The 384 permissions and completion certificates establish the existing fictional built-world baseline; they are not represented as newly submitted applications or fabricated historical inspection visits. All inspection schedules remain scheduled, not completed. The planning application register is empty until gameplay creates applications. The 72 development projects are approved but have not started construction. No people, population records, invoices, fees, payments or financial commitments were created. Seven regression tests passed in [run 45603224586](https://github.com/Joshuaogri/saltwater/actions/runs/45603224586). Output size: 15,029,136 bytes (~14.33 MiB); manifest SHA-256: `9699f165769898af8bc71a7911a2608f0ec8b464a94e6f950f92deccac7c9f60`.

- [Property development-control dataset](data/property/saltwater-property-development-control-v1.json)
- [Deterministic generator](runtime/property_development_control_generator.py)
- [Regression tests](tests/pkg001/test_property_development_control_generator.py)
- [Build workflow](.github/workflows/saltwater-property-development-control-build.yml)



## BP-04 — property title, transactions and lifecycle register (SW-PROPERTY-LIFECYCLE-TRANSACTIONS-V1)

The deterministic property lifecycle generator is `runtime/property_lifecycle_transactions_generator.py`; its compact columnar output is `data/property/saltwater-property-lifecycle-transactions-v1.json`. It creates a unified title register for all 420 canonical property sites, 420 current property-interest records, 531 title instruments and 531 property-transaction index rows. Each transaction row references the authoritative ownership event ID in `SW-PROPERTY-TENURE-V1`; ownership history is not duplicated or re-authored. It also records baseline lifecycle lineage for all 384 buildings and 1,327 premises, linked to their existing development permissions, completion certificates and lawful-use certificates.

Every property has an encumbrance register, but the absence of supplied mortgage, lien, easement or charge data is explicitly recorded as **not asserted**, not as proof that no such interests exist. Ten future gameplay action types are defined: acquisition, sale/transfer, subdivision, consolidation, redevelopment, demolition, change of use, easement/wayleave, mortgage/charge and lease/concession change. These action definitions do not fabricate completed events or mutate the current physical hierarchy. Subdivision and consolidation require new parcel geometry and parent/child lineage before execution. No financial postings, settlement, payments, people or population records are created.

Eight regression tests passed in [workflow 45604525551](https://github.com/Joshuaogri/saltwater/actions/runs/45604525551). The generated dataset is approximately 1.00 MiB (1,044,637 bytes); manifest SHA-256: `c3d35be72d8175d4c9e096ba0aa4e93a1353bb92902c6f19f54acbf7e82fe1ea`. This is GitHub artifact size, not a PostgreSQL storage estimate. No Neon writes were made.


## BP-04 — property rights, easements, wayleaves and boundary evidence (SW-PROPERTY-RIGHTS-AND-BOUNDARIES-V1)

The deterministic generator `runtime/property_rights_boundaries_generator.py` produces `data/property/saltwater-property-rights-boundaries-v1.json`. It creates 420 property-rights schedules, 12,500 contractual-right indexes (10,000 current and 2,500 expired), 420 parcel-boundary evidence records, 804 physical-access evidence records and 1,680 utility-wayleave requirement records. Contractual-right indexes reference existing lease/licence/concession agreement IDs from `SW-PROPERTY-TENURE-V1`; they do not create duplicate agreements.

The boundary register references the existing planning parcel geometry but explicitly marks it as non-survey-grade and not independently verified as a legal boundary. Physical entrances and constructed routes are recorded as physical access evidence only; no legal right of way is inferred. Utility connections are indexed separately from legal wayleaves: the existence of a connected service does not prove an easement, landowner consent or utility corridor right. Nine instrument templates define evidence required for easements, rights of way, utility wayleaves, covenants, mortgages/charges, liens/caveats, boundary agreements and access licences. The registered-instrument register remains empty because no supporting source instruments were present; missing rights are marked unverified, not presumed absent.

Eight regression tests passed in [workflow 45605593292](https://github.com/Joshuaogri/saltwater/actions/runs/45605593292). The generated compact dataset is 5,011,509 bytes (about 4.78 MiB); manifest SHA-256: `8b3f864c0f524c0482271ae4989ceddafe19ce1124169e7a149008ae9a621e69`. This is a GitHub artifact size, not a PostgreSQL storage estimate. No Neon writes were made.


## BP-04 — property insurance exposure, loss events and claims controls (SW-PROPERTY-INSURANCE-CLAIMS-V1)

The deterministic generator `runtime/property_insurance_claims_generator.py` produces `data/property/saltwater-property-insurance-claims-v1.json`. It indexes all 420 existing property insurance policies and their insurers, coverage references, sums insured, deductibles and property valuations. It creates 384 building insurance schedules, 6,431 equipment insurance schedules, 3,169 defect exposure links and 4,200 peril assessments (10 peril categories for each property). Equipment remains covered within its parent property/building schedule; no separate equipment sum insured or duplicate insurance is invented.

The claims process defines ten stages from first notification and coverage triage through loss mitigation, evidence preservation, adjuster review, quantum assessment, coverage decision, settlement authorisation and closure. Sixteen loss-event types are available for future simulation, including coastal flood, storm surge, extreme rainfall, fire, machinery breakdown, utility outage, port-adjacent property damage and business interruption. The operational claims and loss-event registers remain empty: no historical loss, claim, reserve, settlement, premium posting or payment was fabricated. Known maintenance defects are linked as exposures only; causation and insurable loss remain unassessed. Full policy wording, exclusions, endorsements and site-specific hazard surveys remain unverified inputs for future adjudication.

Eight regression tests passed in [workflow 45606397673](https://github.com/Joshuaogri/saltwater/actions/runs/45606397673). The compact dataset is 4,966,651 bytes (about 4.74 MiB); manifest SHA-256: `54e7b58825b843acc146f57fe604fd47f70f122fd5182dd6787950fc1041f12b`. This is a GitHub artifact size, not a PostgreSQL storage estimate. No Neon writes were made.

## BP-04 — property facilities management and operational services (SW-PROPERTY-FACILITIES-OPERATIONS-V1)

The deterministic generator `runtime/property_facilities_operations_generator.py` produces `data/property/saltwater-property-facilities-operations-v1.json`. The opening operating model covers all 420 property sites, 384 buildings and 1,327 premises. It defines 6,720 property-level facilities framework contracts, 6,720 service zones and target service-level agreements, and 13,243 planned service schedules. Service domains include cleaning, general/recycling/organic and specialist waste, pest management, grounds, water hygiene, fire systems, lifts and vertical transport, HVAC/air quality, security systems, energy management, drainage/flood readiness, roofs/facades and port/cargo specialist operations. Premises and building schedules are linked to canonical property IDs; specialist providers are framework-calloff arrangements where applicable.

The service-failure rules cover missed routine work, critical plant/life-safety failures, waste overflow or misclassification, flood/drainage obstruction and repeated supplier failure. Schedules and SLA values are opening targets, not measured performance. Service requests, completed visits and supplier-performance actuals remain empty until gameplay creates them. No staff/person records, waste tonnage, invoices, payments or financial postings are fabricated; BP-34 remains the sole financial posting authority.

Six regression tests passed in [workflow 45607314182](https://github.com/Joshuaogri/saltwater/actions/runs/45607314182). The compact dataset is 7,150,576 bytes (about 6.82 MiB); manifest SHA-256: `f324312f2764c5dac491ef47235b5e1acc976f9ed0ed5cf35452461f2fe95ba3`. This is a GitHub artifact size, not a PostgreSQL storage estimate. No Neon writes were made.

**Unit-count reconciliation completed:** the 62,585 figure was caused by a duplicate nested premises loop in the development-control generator, which emitted each unit's compliance row repeatedly for every premises in its building. The generator now emits one row per actual unit identity. The corrected property-world, tenure occupancy, utility submeter and development-control registers each resolve to the same 15,199 unit IDs; the facilities-operations dataset now verifies identity-set equality and reports `reconciled`. No units were added or removed to force a count match.


## BP-04 — unit identity reconciliation correction (SW-PROPERTY-UNIT-RECONCILIATION-001)

An integrity review traced the apparent 47,386-unit excess to a duplicate nested premises loop in `runtime/property_development_control_generator.py`. Unit compliance had been emitted repeatedly for every premises in the same building. The generator was corrected to emit one record for each unit under its actual premises, and regression tests now assert both one-to-one count equality and uniqueness of unit IDs. The corrected development-control dataset contains **15,199 unit-use compliance records for 15,199 canonical unit identities**. Seven regression tests passed in [workflow 45608515021](https://github.com/Joshuaogri/saltwater/actions/runs/45608515021). Corrected output size: 4,688,872 bytes; manifest SHA-256: `3c83da9b66389a451fb1997ee0801876305cc25c046bc621cd2eb0b5cb6814fe`. Dataset commit: `a722aa7eae9abd5ee3fbda5f886d738fda8f566a`.

The facilities-operations generator now reads the corrected development-control dataset and compares the actual unit-ID sets across property world, tenure, utility submeters and development control. All four contain the same **15,199** unit IDs and the result is **reconciled**. Six regression tests passed in [workflow 45608676475](https://github.com/Joshuaogri/saltwater/actions/runs/45608676475). Updated facilities dataset size: 7,150,790 bytes (~6.82 MiB); manifest SHA-256: `dd66d415612d66be74662b00d6ecfd2fcd5533b4061c8a18b63f9a520e43d2ca`. Dataset commit: `9a1e949808345fe856a581f968dfa2e985bcceda`. Neither dataset update involved a Neon production write.

## SW-GLOBAL-ESTATE-CAPACITY-AUDIT-001 — global-city estate scale review

The first vertical-intensification phase is now fully regenerated, regression-tested and persisted as one consistent property/business snapshot on `main`. Sequential rebuild workflow: [45611785956](https://github.com/Joshuaogri/saltwater/actions/runs/45611785956), completed successfully. Snapshot commit: `ed0b77e`.

The deterministic district-specific `GLOBAL-ESTATE-VERTICAL-V1` profiles create commercial towers up to 58 storeys, with distinct financial, civic, university and harbour skylines. Industrial, freight, port-yard and utility assets retain appropriately lower-rise forms.

**Verified regenerated estate totals**
- 420 property sites; 384 buildings; 6,954 premises; 80,965 canonical units.
- 12,430,234.506 m² gross floor area; maximum height 58 storeys; mean building height 18.109 storeys.
- 265 buildings have at least 10 storeys; 146 have at least 20 storeys.
- 10,000 businesses and 10,000 establishments.
- 163,610 utility meters; 6,815 equipment assets; 3,054 building systems.
- 90,223 access-control zones; 804 canonical access points and 804 constructed access routes.
- Facilities schedules and service zones have been regenerated against the same canonical unit set.

Unit identity reconciliation is exact across the property world, tenure occupancy, utility submeters, development-control use records and facilities operations: **80,965 unique unit IDs in each register, with no missing or extra IDs**. All sequential rebuild test groups passed, including the final insurance, facilities and estate-capacity audit regression suites.

The uncapped population policy is unchanged. No residents, workers, employees, police personnel or other person records were created. No Neon production writes were made.

**Next physical-estate phase:** replace the single-building-per-property limitation with multi-building campuses and specialist megasites. This includes international port and bonded-logistics terminals, intermodal freight/passenger complexes, export-manufacturing estates, financial/corporate headquarters campuses and major international institutions. Every additional building must receive unique building, premises, unit and access identifiers, site-contained geometry, a connected constructed entrance/route and fully regenerated downstream property records. Existing site-only entrances and no-frontage access solutions must be preserved. The one-contiguous-city-state canon remains binding; population admission is uncapped under SW-CANON-003.

## SW-PROPERTY-ESTATE-V2 — expanded campus estate and regenerated property stack

**Verified and persisted on `main` on 2026-11-25.** This section supersedes all earlier property-estate counts and dataset-size statements above where they describe the pre-campus or single-building estate. The sequential full-stack rebuild and all 13 validation stages passed in [workflow run 45623907617](https://github.com/Joshuaogri/saltwater/actions/runs/45623907617). All dependent registers were regenerated in dependency order, compressed, and persisted together in one consistent snapshot.

### Canonical expanded physical estate

- 420 property sites.
- 1,474 buildings across multi-building campuses and specialist sites.
- 27,730 premises.
- 180,733 canonical units.
- 110,920 named rooms.
- 2,984 building/site access points and constructed access routes.
- 36 sites without buildings retain site-level entrances and maintenance paths.
- Existing shared access spurs continue to resolve the four original frontage-deficient cases.
- No resident, worker, employee, police-personnel or other person records were generated. The distinct-person population remains uncapped.

### Regenerated dependent registers

The same expanded estate was used to regenerate business registry and weekly operations, ownership and occupancy, utility connections/meters/building systems/equipment, maintenance and defects, security and access control, condition/valuation/insurance/tax, development and lawful use, title/lifecycle/transactions, rights/boundary evidence, insurance exposure/claims controls, facilities operations, and the global estate-capacity audit. All 13 workflow validation stages passed, including exact canonical unit-identity reconciliation across the property world, tenure, utility submeters, development-control and facilities records.

### Compressed source inventory

All 14 property/business datasets are stored as deterministic gzip snapshots under `data/property/` and `data/business/`. Their combined GitHub blob size is **23,023,562 bytes (21.96 MiB)**. No uncompressed `.json` dataset files remain in those two folders. The canonical property-world snapshot is 8,924,278 bytes compressed; the building-services snapshot is 4,284,913 bytes compressed. These are source-repository compressed sizes, **not** PostgreSQL storage estimates.

The full-stack workflow restores compressed inputs, rebuilds and validates the complete dependency stack, compresses every output and commits the consistent snapshot to `main`. No Neon production seed/import/upload or population write occurred. Before any proposed Neon import, the compact package must be prepared and benchmarked, the live PostgreSQL baseline remeasured, and projected database growth reported for explicit approval.

## Canonical property-stack import preparation

The expanded 14-dataset property/business stack is persisted and validated on `main`. The next database phase is governed by [BP04 canonical property-stack import and disposable benchmark plan](docs/implementation/BP04-canonical-property-stack-import-plan.md). Existing BP04-01/BP04-02 schema proposals and the BP04-03 Stage E importer are disposable-only candidate assets, not the canonical property-world importer. The production property schema and lossless relational import pipeline must be built and benchmarked in isolated PostgreSQL 16 first. The live Neon database remains unchanged; no property seed rows or production property tables have been written.

### BP04 canonical property relational schema — phase 1

The first typed relational import model is now committed on `main` for isolated PostgreSQL 16 validation. Candidate SQL: `db/proposals/0012_bp04_canonical_property_stack.sql`. The mapping and integrity contract is documented in [BP04 canonical property relational mapping](docs/implementation/BP04-canonical-property-relational-mapping.md). It establishes stable source-ID primary keys and typed property, building, premises, unit, access, room/component, ownership, business, establishment and occupancy tables, with explicit foreign keys, provenance and a deterministic import-release ledger. Original source objects are retained per typed row for lossless round-trip verification; this is not a single opaque JSONB store.

This is a disposable-only schema proposal. It has not been applied to Neon. The deterministic importer, full phase-2 register coverage and PostgreSQL 16 benchmark are the next implementation tasks. No production schema or data writes have occurred.

The phase-1 schema now has a dedicated disposable PostgreSQL 16 acceptance workflow (`.github/workflows/bp04-property-schema-disposable.yml`) and SQL contract checks (`tests/pkg001/bp04_property_schema_acceptance.sql`). The workflow applies only the candidate proposal to an ephemeral CI database, verifies the 19-table inventory, deferred cyclic reference, current-unit uniqueness and release ledger, and records disposable schema size. It has not been run against Neon.

### BP04 phase-1 importer implemented

A deterministic, compressed-columnar importer is now available at `runtime/bp04_property_stack_importer.py`. It reads the canonical property-world, business-registry and tenure snapshots directly from their gzip files, verifies dataset identities and package digests, preserves each complete source row in JSONB alongside typed columns, uses stable source IDs, records an import-release manifest, and imports within one transaction with deferred FK checks. It refuses to connect to any database other than the disposable `saltwater_test` database. The dedicated PostgreSQL 16 workflow now applies the candidate schema, imports the package, repeats the import for row-count/idempotency checks, and reports database/table storage. CI run: [BP04 schema and import](https://github.com/Joshuaogri/saltwater/actions/runs/45628722456). This has no connection to production Neon.

### BP04 compressed-archive import benchmark — passed

The phase-1 schema was optimized after the first disposable benchmark showed that duplicating every complete source row as per-row JSONB inflated the database to 453.5 MiB. The storage-efficient proposal is now `db/proposals/0013_bp04_compressed_source_archive.sql`: complete original datasets are retained once as their original gzip byte streams in `source_dataset_archive`, while the typed relational tables retain stable source IDs and mapped operational columns. The importer is `runtime/bp04_property_stack_importer.py`.

The PostgreSQL 16 disposable workflow passed using this design: [BP04 compressed archive benchmark](https://github.com/Joshuaogri/saltwater/actions/runs/45630476765). It imported and reconciled **402,658 records across 17 typed tables**, covering 420 property sites, 1,474 buildings, 27,730 premises, 180,733 units, 110,920 rooms, 2,984 access points/routes, 10,000 businesses, 10,000 establishments, 10,000 business-unit links, 12,500 occupancy agreements and 10,000 occupancies. Cross-reference violations: **0**.

The three compressed source archives total **10,934,275 bytes (10.43 MiB)**; their uncompressed JSON totals **196,604,988 bytes (187.45 MiB)**. The measured disposable PostgreSQL database is **135,257,111 bytes (128.99 MiB)**, including typed rows, indexes and the compressed source archives. Re-importing the same release left database size unchanged (**135,257,111 bytes before and after**) and all row-count checks passed. This is a **71.6% reduction** against the initial row-level-JSONB design.

This remains a partial import benchmark: only property world, business registry and property tenure are included. The other dependent property registers still need typed mappings and a complete combined benchmark. The 128.99 MiB figure is not a final Neon projection. **No production Neon schema or data writes have occurred.**


## BP04 — complete compressed property-source inventory

The read-only source inventory is implemented in `runtime/bp04_source_inventory.py`, with regression tests in `tests/pkg001/test_bp04_source_inventory.py` and CI workflow `.github/workflows/bp04-source-inventory.yml`. Successful inventory run: [45633081533](https://github.com/Joshuaogri/saltwater/actions/runs/45633081533).

- 14 compressed property/business source datasets.
- 105 columnar collections.
- 1,950,947 source records.
- 23,023,562 compressed bytes (21.96 MiB).
- 559,420,873 uncompressed bytes (533.5 MiB).
- Every collection was checked for valid columnar structure and row-width consistency; inventory records column names, row counts, candidate identity columns, compressed/uncompressed sizes and SHA-256 source digests.
- Canonical dataset IDs are read from source metadata rather than inferred from filenames.
- This is source-package inventory only. It is not a relational import, Neon storage estimate or production upload. The phase-one PostgreSQL benchmark remains limited to the three mapped datasets; typed mapping and full disposable benchmarking of the remaining registers are next.


## BP04 — building services and utilities relational phase 2

The candidate schema `db/proposals/0014_bp04_building_services_utilities.sql` and importer mappings now cover all eight collections in the compressed building-services source: **426,399 records** across building systems, utility connections, utility provider profiles, utility accounts, meters, equipment assets, system inspections and business utility responsibilities. The importer preserves the original gzip dataset once in the source archive and writes typed operational columns with stable source IDs and explicit links to canonical property, building, unit, organisation, business and occupancy records.

The disposable PostgreSQL 16 workflow applies proposals 0013 and 0014 in order and validates the 28-table schema. Successful end-to-end benchmark: [BP04 phase-2 run 45636655387](https://github.com/Joshuaogri/saltwater/actions/runs/45636655387). It imported the complete four-dataset property/business/tenure package plus all eight building-services collections, including 426,399 building-services source records. The resulting database contains **362,093,591 bytes (345.37 MiB)** across typed records, indexes and four compressed source archives. The repeat import passed: **362,093,591 bytes before and after**, with all row counts unchanged and **zero cross-reference violations**. The importer explicitly normalizes source boolean flags encoded as 0/1 and adds the four utility-provider organisations to the canonical organisation register before inserting their provider profiles.

The 4 compressed archives total **15,219,188 bytes (14.51 MiB)**; the phase-2 building-services archive contributes 4,284,913 bytes. The database figure is a measured disposable PostgreSQL result for the four mapped datasets only, not a final full-estate or Neon projection. Phase 2 is accepted; maintenance, security, valuation, development, lifecycle, rights, insurance and facilities registers still need typed mappings and inclusion in the complete benchmark. This remains disposable-only. No Neon production schema or data writes have occurred.


## BP04 — property maintenance and repairs relational phase 3

Candidate schema `db/proposals/0015_bp04_property_maintenance_repairs.sql` adds 13 typed tables for maintenance contractor profiles, building maintenance plans and cycles, site/system inspections, equipment defects, work requests, work orders and lines, material issues, maintenance events, warranties, replacement forecasts and emergency maintenance procedures. The deterministic importer maps the complete `SW-PROPERTY-MAINTENANCE-V1` source and extends the canonical organisation register with its maintenance contractors. Relationships point to the canonical property/building/system/equipment records and maintenance work-order lineage; no person or financial-posting records are introduced.

The disposable PostgreSQL 16 workflow applies all three schema proposals and validates the 41-table inventory. The first attempt exposed colliding inspection identifiers caused by truncating long slugs; the generator now appends a SHA-256 suffix to long identifiers and a new regression test checks all 13 register ID sets. The maintenance build and uniqueness tests passed, and the regenerated gzip archive is 2,536,846 bytes (about 2.42 MiB).

The complete phase-3 disposable benchmark passed: [BP04 phase-3 run 45639343963](https://github.com/Joshuaogri/saltwater/actions/runs/45639343963). The five-source package now loads **947,720 typed domain records across 38 domain tables**, plus the three import/archive ledger tables (41 tables total). Maintenance records include 12,194 inspections, 13,139 defects and work requests, 8,888 work orders, 8,888 work-order lines, 8,888 material issues and events, 26,341 equipment warranties, 16,846 replacement forecasts, 1,474 building emergency procedures and 11 maintenance contractors. Cross-reference violations: **0**.

Measured disposable PostgreSQL size is **420,174,871 bytes (400.71 MiB)**, including typed rows, indexes and five compressed source archives. Those archives total **17,756,034 bytes (16.93 MiB)**; their uncompressed source JSON totals **368,978,617 bytes (351.86 MiB)**. Repeat import passed with **420,174,871 bytes before and after**, and all table counts remained unchanged. This is still a partial import: security/access, valuation/tax, development control, lifecycle, rights/boundaries, insurance/claims and facilities operations remain to be mapped and included before the final full-estate benchmark. Neon production remains unchanged.


## BP04 — property security and access-control relational phase 4

Candidate schema `db/proposals/0016_bp04_property_security_access.sql` adds 12 typed tables for doors/gates, locks, key cylinders and physical keys, electronic security devices, hierarchical access zones, business occupancy access groups, permission sets and normalized permission-to-zone grants, organisation access assignments, key cabinets and access policies. The importer maps the source permissions array into explicit grant rows and retains the compressed source archive once. Database constraints prevent person-bound physical-key issuance and person membership in access groups; credentials remain organisation/group-level until runtime simulation assigns people.

The security generator now uses collision-resistant identifiers for long source IDs, and regression coverage checks uniqueness across all security registers. Its build workflow restores canonical gzip inputs and persists a compressed output (3,025,865 bytes; 2.89 MiB). The first schema acceptance run exposed auto-generated constraint-name assumptions; the person-credential exclusion checks now use explicit stable constraint names.

The complete 53-table disposable PostgreSQL 16 benchmark passed: [BP04 phase-4 run 45640703939](https://github.com/Joshuaogri/saltwater/actions/runs/45640703939). It loaded **1,232,690 typed domain records across 50 domain tables**, plus the three import/archive ledger tables, with **zero cross-reference violations**. Security records include 217,307 access zones, 20,000 permission-to-zone grants, 10,000 business access groups, 10,000 permission sets, 10,000 organisation assignments, 2,984 doors, 2,984 locks, 4,572 physical keys, 1,524 key cylinders, 721 electronic devices, 420 key cabinets and 4,458 access policies. Database constraints enforce empty person membership in access groups and prevent person-bound physical-key assignment.

Measured disposable PostgreSQL size is **532,839,447 bytes (508.16 MiB)**, including typed rows, indexes and six compressed source archives totalling **20,781,899 bytes (19.82 MiB)**. Their uncompressed source JSON totals **430,913,963 bytes (410.95 MiB)**. Repeat import passed with **532,839,447 bytes before and after**, and all row counts remained unchanged. This is still a partial import: valuation/tax, development control, lifecycle, rights/boundaries, insurance/claims and facilities operations remain to be mapped and included before the final full-estate benchmark. Neon production remains unchanged.


## BP04 — property valuation, insurance exposure and taxation relational phase 5

Candidate schema `db/proposals/0017_bp04_property_valuation_tax.sql` adds 12 typed tables for site/building condition, land and improvement valuation, whole-property and premises valuations, insurer profiles, insurance policies and coverage, property risk, annual tax assessments, exemption reviews and tax rules. The importer adds five fictional insurers to the shared organisation register and preserves typed SWC values and explicit valuation/policy/property/owner/manager links. Assessments remain assessed-not-billed; no premiums, claims, invoices, tax bills, payments or financial postings are created.

The valuation generator now uses collision-resistant long identifiers, with uniqueness regression checks across all 12 source collections. Its build workflow restores five compressed canonical dependencies and persists only a compressed dataset. The complete seven-source, 65-table disposable PostgreSQL 16 benchmark passed: [BP04 phase-5 run 45641900441](https://github.com/Joshuaogri/saltwater/actions/runs/45641900441). Valuation/tax records include 1,894 condition assessments, 420 land valuations, 1,474 improvement valuations, 1,894 asset valuations, 27,730 premises valuations, 420 insurance policies, 1,260 coverage records, 420 risk profiles, 420 annual tax assessments, 420 exemption reviews, one tax rule and five insurer profiles. The combined database measured **546,020,375 bytes (520.73 MiB)** with **zero cross-reference violations**. Repeat import passed with **546,020,375 bytes before and after**, and all row counts remained unchanged. Seven mapped gzip sources total **21,190,376 bytes (20.21 MiB)**; their uncompressed source JSON totals **437,861,928 bytes (417.58 MiB)**. This remains a partial import: development control, lifecycle transactions, rights/boundaries, insurance claims and facilities operations still require mapping and inclusion in the final benchmark. Neon production remains unchanged.


## BP04 canonical property stack — source archive, corrected mapping ledger and business operations

The full disposable PostgreSQL 16 workflow [45646271478](https://github.com/Joshuaogri/saltwater/actions/runs/45646271478) passed on main commit `f9e18f63dff763134073050e3409432f82bd5c79`. The workflow applied proposals 0013–0019, passed source-identity unit tests, passed 68-table schema acceptance, imported all 14 gzip sources, passed the post-import ledger/business-schedule acceptance, and passed repeat-import storage/idempotency checks.

A correction was made after reviewing Phase 6's first mapping ledger: its collection keys used some relational target names rather than the original source collection names. The importer now retains each source collection identity directly while expanding columnar records. The corrected ledger reconciles all 105 source collections and 1,950,947 source records. **63 source collections (1,337,925 rows) are typed-mapped; 42 collections (613,022 rows) remain archive-only.** Six datasets are fully mapped, two are partially mapped (property world and tenure), and six are archive-only. All 14 source gzip datasets are retained losslessly regardless of mapping status.

| Measure | Verified result |
|---|---:|
| Source datasets archived | 14 / 14 |
| Source collections reconciled | 105 |
| Total source records | 1,950,947 |
| Typed-mapped source collections / rows | 63 / 1,337,925 |
| Archive-only source collections / rows | 42 / 613,022 |
| Compressed package | 23,023,562 bytes (21.96 MiB) |
| Uncompressed source JSON | 559,420,873 bytes (533.50 MiB) |
| Compressed source archive relation | 23,797,760 bytes |
| Typed relational schema | 68 tables |
| Business daily schedules | 70,000 |
| Business weekly profiles | 10,000 |
| Disposable PostgreSQL database | 577,395,735 bytes (550.65 MiB) |
| Cross-reference violations | 0 |
| Database size after repeat import | 577,395,735 bytes (unchanged) |
| Repeat-import row mutations | 0 |

The business schedule layer records each business's seven-day customer opening status, opening/closing times, service window, shift pattern, delivery window and emergency contact route. It is useful for time-aware dispatch, call-for-service context and scene access; it creates no employee, customer or resident person records. The repeat import produced zero inserts, updates or deletes. Largest measured relations include meter (195,067,904 bytes), access_zone (83,640,320), unit_space (58,318,848), business_daily_schedule (25,821,184), premises_room (23,887,872) and source_dataset_archive (23,797,760).

The remaining archive-only sources are the existing development-control, facilities, insurance-claims, lifecycle/transactions, rights/boundaries and global-estate-audit datasets. Next, map only gameplay-relevant content: lawful-use and development restrictions where useful to investigations/scene access; title/lifecycle and rights evidence where relevant to disputes or property crime; and insurance claim/loss workflows for relevant incidents. Keep the global estate audit as evidence, and avoid expanding facilities-management systems without a direct police-gameplay need.

This is disposable benchmark evidence only. No production Neon schema, seed, import or upload was performed.


### BP04 phase 9 — title, transaction and lifecycle mapping (validation in progress)

Candidate migration `db/proposals/0021_bp04_property_title_lifecycle.sql` adds nine typed tables for the title register, property-interest index, title instruments, transaction index, property/building/premises lifecycle, encumbrance status and runtime lifecycle-action rules. The importer maps all nine source collections from `SW-PROPERTY-LIFECYCLE-TRANSACTIONS-V1` while keeping `SW-PROPERTY-TENURE-V1` authoritative for ownership-event facts. The mapping covers 31,956 source rows: 420 title records, 420 interest records, 531 title instruments, 531 transaction indexes, 420 property registration events, 1,474 building baselines, 27,730 premises baselines, 420 encumbrance registers and 10 action rules.

The first disposable import correctly exposed truncated-ID collisions in the generated premises lifecycle IDs (only 9,461 of 27,730 rows could be inserted). The generator now uses full-source SHA-256-derived identifiers for title, interest, property, building, premises and encumbrance IDs. Its dedicated build and regression workflow [45653180837](https://github.com/Joshuaogri/saltwater/actions/runs/45653180837) passed: **9 tests**, including uniqueness checks across all generated lifecycle ID collections. It regenerated the 27,730 premises and 1,474 building baseline rows without collisions. The full dependent property-stack rebuild [45653180817](https://github.com/Joshuaogri/saltwater/actions/runs/45653180817) completed successfully on main (rebuild commit `85dc08d`). It regenerated the 27,730 premises lifecycle rows with unique identifiers and regenerated the dependent rights/boundary dataset. The rights generator reports 420 property-rights schedules, 12,500 contractual-right indexes, 420 boundary-evidence records, 2,984 physical-access evidence records and 1,680 utility-wayleave requirement records. The 92-table phase-10 disposable import benchmark is running against this rebuilt snapshot. No production Neon writes have occurred.


### BP04 phase 10 — property rights, boundary and access evidence

Added seven typed relational tables and mapped all seven collections from `SW-PROPERTY-RIGHTS-AND-BOUNDARIES-V1`: 420 property-rights schedules, 12,500 contractual-right indexes, 420 boundary-evidence records, 2,984 physical-access evidence records, 1,680 utility-wayleave requirement records, zero registered instruments, and nine future instrument templates (**18,013 source rows**). Contractual rights link to existing tenure agreements; access points/routes remain physical evidence, not inferred legal rights; parcel geometry remains non-survey-grade evidence. Migration: `db/proposals/0022_bp04_property_rights_boundaries.sql`. The disposable import acceptance now checks all seven collections and their principal relationships. No Neon production writes.

### BP04 phases 1–10 — complete disposable import benchmark

The full 14-source package was imported into disposable PostgreSQL 16 using the 92-table schema. Benchmark workflow [45656098435](https://github.com/Joshuaogri/saltwater/actions/runs/45656098435) completed successfully:
- Compressed source package: **29,434,820 bytes (28.07 MiB)**; uncompressed source total: **558,602,287 bytes (532.72 MiB)**.
- Source inventory: **14 datasets, 105 collections and 1,950,923 source records**.
- Mapping: **8 fully mapped datasets, 3 partially mapped, 3 archive-only**; 86 collections mapped and 19 retained archive-only; **1,422,202 rows mapped**.
- Cross-reference violations: **0**.
- Disposable database size after import: **627,792,919 bytes (598.71 MiB)**.
- Repeat import: database size remained **627,792,919 bytes**; **0 inserts, updates or deletes**. Idempotency passed.
- Live Neon baseline (read-only measurement): **9,306,112 bytes (8.875 MiB)**. Estimated incremental storage for this package is approximately **618,486,807 bytes (589.83 MiB)**, giving an estimated post-import total near **627.8 MB (598.71 MiB)**. This is a PostgreSQL 16 benchmark estimate, not a production Neon measurement.
- No production Neon schema or data writes have been made.

The 19 archive-only collections remain losslessly retained in their compressed source datasets; they are not fabricated into gameplay records. The mapped collections provide typed relational access for the core property, business, tenure, operating-hours, building-services, maintenance, security, lawful-use, title/lifecycle, rights and access relationships.


### BP05 — Saltwater Police Service architecture

Implemented the initial fictional police organisation on `main` in `db/proposals/0023_bp05_police_architecture.sql`. The Saltwater Police Service now has **48 canonical components**: one department, four command portfolios, 12 divisions and 31 operational/support units. The structure includes nine substantive ranks (Recruit remains a service standing, not a rank), 24 position definitions and an **authorised establishment of 500 vacant posts** distributed across the service. All 47 parent reporting relationships are recorded. The seed creates no personnel or person records; those are generated and linked in the personnel stage, preserving uncapped population accounting and avoiding fictitious filled posts.

Full Python and disposable PostgreSQL regression [PKG-001 workflow run 45658350599](https://github.com/Joshuaogri/saltwater/actions/runs/45658350599) passed. It verified component hierarchy, rank/position separation, 500-post count, initial vacancy status, append-only post authorisation history and zero personnel created by the structure seed.


### BP06 — personnel service records (first increment)

Added `db/proposals/0024_bp06_personnel_service_records.sql` and a PostgreSQL-backed dossier model for service engagements, immutable service events, service-number history and effective-dated supervision. Every personnel appointment now creates its service engagement and history in the same transaction. Recruit appointments additionally require an active established supervisor and create the formal supervision link; established personnel do not need a recruit-supervisor relationship. The schema preserves canonical BP-03 person identity and does not create duplicate people, ranks or post occupancy.

The dedicated BP06 acceptance and complete PKG-001 disposable regression [run 45659232002](https://github.com/Joshuaogri/saltwater/actions/runs/45659232002) passed, including historical 10,000-person boundary/concurrency, backup/restore and runtime checks; the former cap result is superseded. It verifies dossier/event/service-number completeness, living population linkage, recruit supervision and no automatic filling of the 500 vacant posts.

## Current implementation update — 2026-11-25

This dated update supersedes earlier status statements above where they describe the runtime, police architecture or property stack as not yet implemented.

- **Property stack:** BP04 phases 1–10 are implemented as disposable-only PostgreSQL proposals and imported successfully into a 92-table PostgreSQL 16 benchmark. The package contains 14 compressed datasets, 105 source collections and 1,950,923 source records. 1,422,202 rows are mapped to typed tables; the remaining 19 collections are preserved losslessly in compressed source archives. The package is 29,434,820 compressed bytes (28.07 MiB); the benchmark database is 627,792,919 bytes (598.71 MiB). Cross-reference violations: zero. Repeat import produced zero mutations and no database-size change. Evidence: [BP04 92-table benchmark](https://github.com/Joshuaogri/saltwater/actions/runs/45656098435).
- **Police architecture (BP05):** the disposable proposal defines 48 organisational components, nine substantive ranks, 24 position definitions and 500 authorised posts, initially vacant. The hierarchy and establishment acceptance passed. No officers were fabricated or appointed by the architecture seed.
- **Personnel service records (BP06):** the disposable proposal now creates a personnel dossier, service engagement, immutable appointment event and service-number history when personnel are appointed. Recruit supervision is required only for recruits; established direct-entry supervisors do not need a recruit supervisor of their own. BP06 acceptance passed in the current disposable workflow.
- **Population/runtime:** the disposable regression suite filled a historical fixture to the former 10,000 boundary and verified the then-current final-slot rejection rule. This result is superseded by SW-CANON-003; current policy admits valid people above 10,000. Backup/restore reproduced 10,000 people, population states, histories, events and name-registry records exactly. The checkpoint validator explicitly leaves business-minimum, player-absence-freeze and permission/hidden-truth gates unexecuted; these are not claimed as passed.
- **Production boundary:** all of the above database work is disposable PostgreSQL validation. No BP04 property import or BP05/BP06 schema proposal has been applied to production Neon. The live Neon baseline remains a separate read-only measurement. No production seed data has been written.
- **Execution approach:** fictional canon, NPCs, organisations and gameplay systems are developed directly on GitHub `main` using established engineering and simulation standards. Routine fictional work does not require repeated user approval. Production Neon writes remain separate from fictional design and disposable testing.


### BP07 — career history foundation

Added `db/proposals/0025_bp07_career_rank_and_post_history.sql`: append-only career episode events, separate rank assignments and authorised post appointments, current-rank/current-post projections, and registered career event types. Opening a career episode now records its event automatically. Rank and post assignments remain separate, and a recruit receives neither a substantive rank nor an occupied post automatically. The BP07 career-history acceptance and full PKG-001 disposable regression [run 45660272493](https://github.com/Joshuaogri/saltwater/actions/runs/45660272493) passed, including population-accounting, concurrency, backup/restore and runtime checks.


### BP08 — unit catalogue and deployment readiness foundation

Added `db/proposals/0026_bp08_unit_deployment.sql`. All **31 operational/support units** now have canonical profiles, mandate boundaries, capability codes, crew thresholds and dispatchability classification. Their establishment view reconciles **480 unit posts**, all currently vacant. Unit membership is linked automatically to a BP07 post appointment in a unit; deployment and status histories are append-only. With no staffed memberships or verified status/resource records, all units correctly remain unavailable and none is dispatch-eligible. The schema deliberately does not fabricate crews, deployments, vehicles or radio readiness.

BP08 disposable acceptance passed in [PKG-001 run 45661335150](https://github.com/Joshuaogri/saltwater/actions/runs/45661335150); the complete regression is continuing through the population-accounting and backup/restore tests. BP09 resource readiness is the next dependency before real dispatch eligibility.


## BP04 — production release packaging

The BP04 schema has been promoted from disposable-only proposals into the ordered production migration sequence `db/migrations/0003`–`0012`. The original proposal files remain for design provenance. The 92-table disposable benchmark workflow now applies the production migration copies. The canonical importer defaults to `saltwater_test`; writes to the production database name `neondb` require the explicit `--allow-production` flag. The migration ledger read-only verifier can report pending migrations without treating an un-deployed release as schema drift.

The accepted benchmark package contains 14 compressed datasets, 105 collections and 1,950,923 source records; 1,422,202 typed-mapped rows across 92 tables; 19 archive-only collections; three partially mapped collections; zero cross-reference violations; 29,434,820 compressed bytes; and a 627,792,919-byte (598.71 MiB) disposable PostgreSQL footprint. Repeat import was storage-stable. Benchmark package SHA-256: `54090f74332c1d0fedb09b48ad1fd669b9d62c593c9a5c253e979cbafaf4a3be`.

**Production deployment remains pending.** The current release commit must pass a fresh disposable benchmark, then production preflight must confirm the latest source/package digest, backup/restore point, migration ledger, live schema fingerprint, storage headroom and before/after measurements. The latest read-only Neon baseline on 2026-11-25 is 9,306,112 bytes; five user tables exist and no `sw_property` tables are present. No BP04 production writes have occurred. See [BP04 production release runbook](docs/operations/BP04-production-release-runbook.md).


### BP09 — police resource inventory and readiness

Added `db/proposals/0027_bp09_police_resource_readiness.sql`: 15 resource models, **527 individually tagged assets**, 50 fleet vehicles, 500 initial unit-pool allocations and 27 unallocated central-store assets. Every asset has a registration-history event; each unit-pool allocation has an allocation event. Seven dispatchable units have complete minimum equipment requirements. The readiness projection now requires verified staffing, operational availability and resource sufficiency together. No unit is dispatch-eligible until it has a real roster and an available status; resource inventory alone cannot create a dispatchable unit.

BP09 disposable acceptance passed in [PKG-001 run 45663358864](https://github.com/Joshuaogri/saltwater/actions/runs/45663358864). Full regression is completing historical population-boundary and backup/restore checks. Next is to connect the communications/CAD and incident workflow, then field response, using only units that become genuinely ready.


The current production-release workflow is manual-only: `.github/workflows/neon-production-migrations.yml`. It requires the exact confirmation `APPLY_BP04_TO_NEON`, a pre-release Neon restore-point reference, the pinned source package digest and the production database name `neondb`; no push can trigger it. The final combined migration-runner/import benchmark passed on PostgreSQL 16 and 18 in [run 45664193870](https://github.com/Joshuaogri/saltwater/actions/runs/45664193870). Full disposable database sizes were 628,120,599 bytes (PostgreSQL 16) and 628,569,791 bytes (PostgreSQL 18); repeat imports left both unchanged. Using the PostgreSQL 18 result, expected incremental Neon database growth from the 9,306,112-byte live baseline is approximately 619,263,679 bytes (619.26 MB / 590.58 MiB), with a projected total near 628.57 MB (599.45 MiB). This remains an estimate until measured on Neon. The production workflow has not been executed; no BP04 production schema or data writes have occurred.


The 14 compressed source archives total 29,434,820 bytes (29.43 MB / 28.07 MiB); the ten production migration files total 65,681 bytes; the importer source is 68,115 bytes and executes in the GitHub runner. Combined static release files are 29,568,616 bytes (29.57 MB / 28.20 MiB). This is not the total database growth: typed rows, indexes and PostgreSQL overhead account for the much larger measured disposable footprint.


## BP04 production release checkpoint — 2026-11-25

A manual Neon restore snapshot was created on the production branch before the BP04 production release attempt:

- Neon project: `misty-breeze-20463094`; branch: `production`; database: `neondb`.
- Restore snapshot: `snap-calm-credit-bdfp5tog` (created 2026-11-25T17:37:13Z).
- Read-only PostgreSQL baseline after snapshot: **9,306,112 bytes (9.306 MB / 8.875 MiB)**; five user base tables.
- Migration ledger remains at versions **1 (foundation)** and **2 (migration_integrity)**.
- BP04 migrations **0003–0012 have not been applied**; no BP04 source datasets or typed relational records have been uploaded. Production remains unchanged by BP04.
- The validated BP04 release remains 14 compressed datasets (29,434,820 bytes; 29.43 MB) and ten migrations. The PostgreSQL 18 disposable benchmark projected approximately 619,263,679 bytes (619.26 MB / 590.58 MiB) of incremental database growth; this is not a production measurement.
- The manual production workflow has not been dispatched. The production release must remain pending until the workflow is started from `main`, its required `DATABASE_URL` secret is available, and the workflow completes all migration, import, acceptance and repeat-import checks.

No production BP04 write is claimed by this checkpoint.


## BP04 Neon production upload — result (2026-11-25)

The manual production release workflow ran on `main` at commit `8854d66180a074f0e425d45803590ffbe14dc1a9` (run [45667318478](https://github.com/Joshuaogri/saltwater/actions/runs/45667318478)). The pre-write Neon restore snapshot was verified by the workflow: `snap-calm-credit-bdfp5tog`.

**Production data deployment succeeded; the workflow ended in failure only at the strict repeat-import storage-stability assertion.**

- Migrations **0003–0012** applied successfully; Neon migration ledger now contains versions 1–12.
- All **14/14** compressed source datasets imported.
- Package digest: `54090f74332c1d0fedb09b48ad1fd669b9d62c593c9a5c253e979cbafaf4a3be`.
- Compressed source archives: **29,434,820 bytes (29.43 MB)**; uncompressed source data: **558,602,287 bytes**.
- Source ledger: **1,950,923** source records; **1,422,202** typed mapped records; **0** cross-reference violations.
- Production acceptance: schema acceptance and import acceptance both passed.
- Neon now has **92 BP04 tables** in `sw_property` and **97 user base tables** overall.
- Pre-upload database size: **9,306,112 bytes (9.31 MB)**.
- Before repeat-import test: **624,893,952 bytes (624.89 MB)**.
- After repeat-import test as measured by the workflow: **625,033,216 bytes (625.03 MB)**, an increase of **139,264 bytes (0.139 MB)** during the repeat operation. The workflow's exact-size-equality guard therefore failed; do not record the repeat-import storage-stability check as passed.
- Latest live read-only measurement after the run: **625,811,456 bytes (625.81 MB / 596.82 MiB)**. This is **616,505,344 bytes (616.51 MB)** above the original baseline.
- All 14 dataset ledger rows and all 12 migration ledger rows are present in production.

The BP04 release is present and accepted in Neon. The outstanding item is to explain the small database-size delta during the repeat import, confirm row-count idempotency independently, and adjust the workflow's storage assertion if PostgreSQL maintenance/operation-ledger writes explain the delta. Do not re-import the package merely to retry the size assertion. No rollback was performed; retain the pre-release restore snapshot.


## BP04 storage architecture update — compressed archive only (2026-11-25)

The earlier BP04 Neon import was rolled back to its pre-release restore point at the user's request. Production is currently restored to **9,306,112 bytes (9.31 MB)**, with five original user tables, migration versions 1–2, and no BP04 schema or data. The restored production branch is `br-still-cloud-bdvaw8u4`.

The prior typed-row design stored the 14 compressed source files (29.43 MB) and also expanded 1,422,202 mapped source records into 92 relational tables. That previous representation measured approximately 616.51 MB of incremental Neon database growth. It is superseded for production use.

**Selected model:** store the 14 original gzip datasets exactly once in `sw_property.source_dataset_archive`, preserve release/dataset/collection provenance and exact source counts, and do not permanently materialise the 1.42 million typed rows. The dataset is decompressed and expanded in application memory only when requested through `runtime/bp04_archive_reader.py`; SHA-256 is verified before use. The original compressed archive remains the lossless source of truth. Domain tables remain empty for static BP04 source data; only genuinely changing game state should be stored as transactional records.

The disposable PostgreSQL workflow and manual-only Neon release workflow now select `--archive-only` and the new archive-only acceptance checks. The target is storage close to the 29.43 MB compressed package plus PostgreSQL metadata, TOAST and provenance overhead. The actual archive-only database size is **not yet measured**; do not reuse the former 628 MB typed-row benchmark as the new estimate. No Neon production write has been made as part of this change. The manual Neon workflow still requires fresh explicit user authorisation and a restore point.


## Verified archive-only storage benchmark — PostgreSQL 16 and 18 (2026-11-25)

The archive-only release workflow passed on both PostgreSQL 16 and PostgreSQL 18 in GitHub Actions run [45672135316](https://github.com/Joshuaogri/saltwater/actions/runs/45672135316), commit `a1836b83df980824a5291d7ed67b89cba5c624e9`.

| Measure | PostgreSQL 16 | PostgreSQL 18 (closest Neon benchmark) |
|---|---:|---:|
| Full disposable database size | 40,434,711 bytes (40.43 MB) | 40,875,711 bytes (40.88 MB) |
| Baseline before BP04 import | 9,306,112 bytes | 9,306,112 bytes |
| Incremental database growth | 31,128,599 bytes (31.13 MB) | 31,569,599 bytes (31.57 MB) |
| Compressed source package | 29,434,820 bytes (29.43 MB) | 29,434,820 bytes (29.43 MB) |
| `source_dataset_archive` relation | 28,368,896 bytes | 28,368,896 bytes |
| Typed rows permanently imported | 0 | 0 |
| Repeat-import size change | 0 bytes | 0 bytes |
| Repeat-import row mutations | 0 | 0 |

The import preserved all 14 archives, 105 source collections and 1,950,923 source records. The archive-only acceptance test passed on both PostgreSQL versions, and the second import left database size unchanged. Against the previous typed-row production growth of 616,505,344 bytes, the PostgreSQL 18 archive-only benchmark reduces incremental growth by approximately **94.88%** (about 19.5 times smaller).

The 31.57 MB figure is incremental database growth in the disposable PostgreSQL 18 benchmark, not the production measurement. The later archive-only production deployment is measured separately in the latest status section at the top of this README.


**Safe default:** the importer now defaults to `compressed_archive_only` even when no storage flag is supplied. The previous expanded representation is available only through the explicit `--typed-relational` option for disposable benchmarking; the importer itself rejects typed-relational mode when the target database is `neondb`. The production workflow also explicitly passes `--archive-only`.

## BP-02 frontage exception dispositions and full acceptance audit

The five P1 BP04 address/frontage exceptions have been examined against the SW-GEO-V1 road-reserve and parcel-boundary candidate geometry. Three have a single geometric parcel-frontage candidate (North Coast Road for two parcels; South Coast Road for one), but all three sites have no candidate building, so the original source address road is preserved and no address correction is promoted. The other two have only point-contact proximity to Customs Bridge / Harbour Bridge road reserves; bridge point contact is not street frontage.

New implementation: `runtime/bp02_address_frontage_exception_resolution.py`. The consolidated, read-only BP-02 audit combines city/road geometry, all 420 parcel dossiers, address/property references, 2,948 building-boundary access candidates, connector topology and route-corridor candidate checks.

The first full audit identified 26 connector centrelines crossing other generated building footprints. The asset generator now performs a final connector reconciliation after all buildings are generated, preserving access-point locations and selecting only parent-property-contained candidate lines that do not intersect any other building footprint (including point contacts, matching the independent audit's strict intersection rule). A Shapely spatial index limits each candidate check to nearby building footprints. Where a direct line is obstructed, a visibility-graph pathfinder now searches for a multi-segment route around buffered building/water obstacles while remaining inside the parent parcel; if no path exists, the original candidate remains blocked. Independent route-corridor audit [run 45696915823](https://github.com/Joshuaogri/saltwater/actions/runs/45696915823) passed all 7 checks for 2,948 candidates: zero mapped-building intersections and zero mapped-water intersections. The consolidated full BP-02 acceptance audit [run 45696915906](https://github.com/Joshuaogri/saltwater/actions/runs/45696915906) subsequently passed all structural checks: all 420 property/address source links resolve, all 2,948 building access/connector candidates pass, and all five frontage exceptions have geometry dispositions. Its explicit result is `STRUCTURAL_PASS_OPERATIONAL_RELEASE_BLOCKED`: no canonical addresses or operational access points were promoted, and operational geography/access approval remains blocked. Independent connector-road topology audit [run 45696857582](https://github.com/Joshuaogri/saltwater/actions/runs/45696857582) also passed all 9 checks and 6 regression tests: 2,944 frontage connectors, four separate point-contact/proximity connectors and zero unlinked candidates or topology mismatches. Direct-connector feasibility audit [run 45696857695](https://github.com/Joshuaogri/saltwater/actions/runs/45696857695) passed all 7 checks: 2,926 straight-line candidates are geometrically clear and 22 remain explicitly classified as blocked direct lines; the visibility-graph detours are assessed separately by the passing route-corridor audit. The regenerated Stage E inventory [run 45697967671](https://github.com/Joshuaogri/saltwater/actions/runs/45697967671) also passed all 12 generator regressions and produced 420 properties, 1,474 buildings, 27,730 premises, 180,733 units and 2,948 each of access-point/connector candidates, plus 213,305 profiles and 1,204,450,591 bytes of uncompressed detail in a 17,789,101-byte gzip payload (~67.7:1). The manifest resolves all 100 source entity-code mappings and creates zero operational IDs, addresses or access approvals. The artifact is CI/GitHub-only; no Neon upload was made. Disposable PostgreSQL import, idempotency, storage and restore acceptance are still running. A dedicated synthetic detour regression also passed. This does not establish constructed or operational access.

Operational release remains blocked: SW-GEO-V1 is still a design baseline; canonical operational addresses and operational access-point approvals are absent. No Neon writes or property archive uploads were performed. under separate audited incident/address grants and hands reviewed candidates to BP12's `add_incident_location` writer. BP12 appends an `INCIDENT_LOCATION_ADDED` simulation event and immutable location record, retains caller/source and BP04 address provenance separately, validates runtime and incident state, and enforces idempotency. No spatial ID is inferred from an address. Regression tests cover authorisation, provenance and the writer handoff.

The officer-only lookup adapter also has regression coverage for revoked sessions and audit-store outages: revoked sessions are denied, and an otherwise authorised lookup is denied if its durable audit decision cannot be recorded. Dispatch/investigation address resolution remains a read-only, permission-checked address dossier operation; no operational access or canonical geography is inferred.

The lookup integrity checks now extend through the corporate/business register: parent-company references must resolve and remain acyclic; registered addresses must exist; each declared primary establishment must belong to that business; and establishment property/building/premises/unit/address links must agree across the physical hierarchy. Added regression tests for missing parent companies, self-parenting/cycles, mismatched primary establishments, missing registered addresses and conflicting establishment location links. This remains read-only and process-local; no Neon writes or operational geography promotion occur.

The archive-backed lookup now fails closed on dangling or inconsistent property/building/premises/unit/access-point relationships. It validates parent-child hierarchy across the detailed property stack before exposing records to gameplay, preventing an apparently valid address or establishment lookup from masking broken physical-location links. Regression coverage includes missing premises buildings, unit-to-premises conflicts and access-point-to-unit conflicts. This remains read-only and process-local; no Neon writes or operational geography promotion occur.

**Release boundary:** Stage E's detailed disposable database acceptance now passes, but generated physical detail and connector geometry remain unapproved candidates. BP04/BP02 gameplay integration and operational geography release gates remain open. This result does not authorise Neon deployment.

## Canonical constraints

- Country and city: **Saltwater**.
- One sovereign city-state; no external playable cities or territory.
- Population admission: **uncapped**; opening target 9,000 residents + 500 police = 9,500 distinct living people.
- Primary experience: exceptionally detailed, permanently text-first simulation; maps and selected graphics are optional.
- Primary simulation: the police service and its operations, supported by a credible, interconnected society.
- Persistent database: Neon PostgreSQL.
- Source, migrations and documentation: this GitHub repository.
- Player interface and AI partner: ChatGPT.

## Development principles

- Preserve meaningful detail and exact recoverability while minimising storage use; the simulation is text-first and narrative may be extensive.
- Prefer the smallest lossless representation (compact JSON, short keys/IDs/enums, normalisation, references and event/delta records); compress structure, never meaning.
- Avoid every unnecessary byte: duplicate payloads, repeated boilerplate, derivable fields, needless indexes/snapshots and oversized database blobs.
- HARD GATE: before every Neon migration, schema change, seed/import, bulk write or upload, calculate and show expected incremental bytes/MB, assumptions/range, current baseline and projected total; wait for explicit user approval. If the estimate is not credible, do not deploy—benchmark first.
- After approval, measure actual database/table/index/TOAST growth and compare it with the estimate.
- Normalise shared facts and reference them rather than duplicating them.
- Use compact identifiers where useful; never sacrifice human-readable records or provenance.
- Record meaningful state changes and chronology without indiscriminate full snapshots.
- Measure actual database growth after each approved deployment; report actual delta against the pre-deployment estimate.
- Do not upload simulation seed data until the schema, validation and storage baseline are ready.
- Never commit credentials. The Neon connection string belongs in a protected secret named `DATABASE_URL`.

## Current database-integrity implementation

BP38-01 is implemented on `main`; disposable PostgreSQL validation passed in [run 45428332686](https://github.com/Joshuaogri/saltwater/actions/runs/45428332686). BP38-02's independent PostgreSQL 18 replay and live baseline comparison passed in [run 45437263676](https://github.com/Joshuaogri/saltwater/actions/runs/45437263676). The guarded version-1 checksum adoption was separately approved, executed and verified. Migration 0002 was then separately approved and applied to Neon production on 2026-11-24. Both constraints and the fingerprint column are present; the authoritative ledger now contains versions 1 and 2 with exact source checksums, and version 2 has a recorded live schema fingerprint. The new [read-only Neon migration-ledger workflow](.github/workflows/neon-migration-ledger-readonly.yml) ran the committed Python migration runner against production with server-enforced read-only mode; checksum and live fingerprint verification passed in [run 45444735686](https://github.com/Joshuaogri/saltwater/actions/runs/45444735686). The migration source is 726 bytes; database size remained 9,306,112 bytes (0-byte measured delta). See [BP38-01 migration 0002 execution evidence](docs/implementation/test-evidence/BP38-01-run-0002.md). The push-triggered Neon production deployment workflow remains disabled; the new workflow is read-only and never applies migrations.

Package: [BP38-01 — Database Integrity and Migration Foundation](docs/implementation/approval-packages/BP38-01-database-integrity-and-migration-foundation.md). [Read-only Neon legacy-baseline verification](docs/implementation/test-evidence/BP38-01-legacy-baseline-read-only-verification.md).


## Repository layout

- `db/migrations/`: ordered PostgreSQL migrations.
- `docs/architecture/`: architecture decisions and storage design.
- `docs/operations/`: operational procedures and measurement records.
- `docs/implementation/`: dependency-led implementation sequence and delivery gates.
- `.github/workflows/`: automated checks.

## Current status

The **platform foundation and BP04 compressed source archive release are deployed**. The full police simulation runtime and several domain interfaces remain in development.

- Neon project: Saltwater (`misty-breeze-20463094`), production branch `br-still-cloud-bdvaw8u4`, database `neondb`.
- Production migration ledger contains versions 1–12; BP04 migrations 0003–0012 are applied.
- BP04 production archive release passed in [workflow run 45675735246](https://github.com/Joshuaogri/saltwater/actions/runs/45675735246). It stores 14 compressed datasets, 105 collections and 1,950,923 source records (29,434,820 compressed bytes); zero typed static source rows were materialised.
- Read-only Neon verification on 2026-11-25 measured `pg_database_size` at **41,525,248 bytes (41.53 MB / 39.60 MiB)**, an increase of **32,219,136 bytes (32.22 MB)** over the 9,306,112-byte pre-BP04 baseline.
- The BP04 schema contains 92 base tables. Archive/provenance ledgers contain the deployed source package; the other static domain tables remain empty by design under the archive-only storage model.
- BP04's full division acceptance audit **has not passed**. The process-local lookup API is integrated with authenticated player commands and ChatGPT's bounded tool contract. The separate police adapter requires an active officer principal, live policy grant and durable audit; no production grants have been provisioned, so it remains default-deny. BP02 now supplies 420/420 stable parcel design IDs and 420/420 stable address design IDs, reconciled to all property and road/district/neighbourhood references. Operationally approved canonical parcel/address identities remain zero because geometry, frontage and address placement have not passed the operational geography release gate. The latest frontage audit found 415 road matches, 3 road conflicts and 2 parcels with no frontage candidate; see the integration record for the exact IDs. See [lookup design](docs/implementation/BP04-gameplay-lookup.md), [player/police/geography integration](docs/implementation/BP04-player-police-geography-integration.md) and [full acceptance audit](docs/implementation/test-evidence/BP04-full-acceptance-audit-2026-11-25.md).
- No resident, police-personnel, case or evidence production seed records have been loaded. Population admission is uncapped under SW-CANON-003. Production simulation seeding beyond the approved BP04 archive release remains blocked.
- The storage/write gate remains mandatory for every future Neon write: measure the current baseline, estimate incremental bytes and MB/MiB with assumptions/range, show the projected total and wait for explicit user approval.

Provider-reported logical-size metadata is a different measurement from PostgreSQL `pg_database_size`; do not compare or substitute the two without an explicit metric definition.

## Latest canon decisions — 2026-11-24

- Adopted [SW-CANON-001 — Population Scope and Foundational Geography](docs/blueprint/decisions/SW-CANON-001-population-scope-and-foundational-geography.md).
- Population accounting has a closed distinct-person counting formula: usual residents ∪ persons physically present ∪ active Saltwater Police Service members; one person ID counts once. Opening target: 9,000 civilian residents + 500 police personnel = 9,500 unique people. There is no population ceiling or headroom.
- Foundational geography is fixed: one contiguous coastal island city-state, 12 km × 9 km fictional local grid, eastern harbour, eight districts and 24 neighbourhoods. Detailed map construction and routing validation remain implementation work.
- BP-02 and BP-03 updated; SW-DB-001 now references the adopted canon. BP04 now has a 10,000-business source registry baseline; full registry and gameplay acceptance remains open.
- The approved BP38-01 migration writes are complete; no operational geography import or simulation seed data has been authorised or performed.

## BP04-03 — citywide terrain/obstacle survey coverage grid

SW-TERRAIN-SURVEY-GRID-001 divides the fictional 12 km × 9 km city planning extent into 432 500 m coverage cells. Each cell carries district/neighbourhood lineage, generated property/building candidate references, road/route candidate coverage, terrain/water intersections and explicit evidence gaps for elevation and physical obstacles. Cells are coverage-planning units, not parcels or physical assets. No terrain or obstacle facts, survey priority, passability or access are inferred. Workflow: .github/workflows/bp04-03-terrain-obstacle-survey-coverage-grid.yml.

## BP04-03 — detailed terrain and physical-obstacle register

The geometry-derived SW-TERRAIN-OBSTACLE-DETAIL-001 register (runtime/terrain_obstacle_detail_register.py) preserves source terrain polygons and adds planar area/perimeter, bounding boxes, centroids, boundary rings/edges, edge lengths/bearings, district/neighbourhood overlays and lineage-linked route-centreline intersections. Obstacle classes remain separately inventoried; classes without supplied source records are marked as coverage gaps, never asserted absent. No elevation, gradient, material, condition, passability, legal access or egress is inferred. Workflow: .github/workflows/bp04-03-terrain-obstacle-detail-register.yml. Generated artifact is read-only and is not an operational terrain/obstacle layer.

## BP04-03 — terrain, elevation and physical-obstacle source model

The read-only source model [SW-TERRAIN-OBSTACLE-001](runtime/terrain_obstacle_source_model.py) inventories terrain and physical-obstacle evidence without inventing missing facts. It recognises elevation surfaces, contours, spot elevations, terrain features, retaining structures, walls, fences, gates, drainage structures and natural/other barriers. Current SW-GEO-V1 supplies one terrain polygon (Central-Western Ridge) and no elevation surfaces, contours, spot elevations or mapped physical-obstacle records. This is a source-coverage statement, not proof that absent features do not exist. Elevation, vertical datum, gradient, obstacle dimensions/material/condition, traversal, accessibility, legal access and emergency egress remain null, unknown or not assessed. The 47 existing route-centreline/ridge intersections remain contextual only. No operational terrain/obstacle records, route approvals or Neon writes are created. Regression workflow: [BP04-03 Terrain and Physical Obstacle Source Inventory](.github/workflows/bp04-03-terrain-obstacle-source-inventory.yml).

## Detailed map and road network — SW-GEO-V1

- [Open the master Saltwater map (SVG)](docs/maps/saltwater-master-map-v1.svg)
- [Machine-readable geography and routable road graph](data/geography/saltwater-geography-v1.json)
- [Map register, network specification and limitations](docs/maps/README.md)

The initial map baseline contains 8 districts, 24 neighbourhoods, 42 named roads, 367 junction nodes, 685 connected road/bridge segments and 5 named route definitions. It uses the fictional `SW-LOCAL-01` metre grid. Structural graph checks passed at generation time; parcel/address/building coverage and full BP-02 operational acceptance remain outstanding. This is planning-grade fictional geometry, not survey-grade, and no Neon production data was changed.


## Core universal naming standard — SW-UNS-001

**Adopted 2026-11-24 as a core, mandatory Saltwater foundation.** The standard applies across all 44 active blueprint divisions and every named entity: people, roads, places, properties, buildings, businesses, organisations, police units, vehicles, equipment and operational records. One shared registry must enforce permanent entity IDs, globally unique canonical names, normalization, exact/near-duplicate checks, reservations, concurrency safety, aliases and immutable historical name records. The sole user-approved exception allows the sovereign territory and playable city to both retain the exact name Saltwater, with separate IDs; no other entity may use that name. Domain-specific naming vocabularies are allowed; domain-specific bypasses or competing registries are not.

- [Read SW-UNS-001 — Universal Naming Standard](docs/blueprint/decisions/SW-UNS-001-universal-naming-standard.md)
- Existing adopted names must be preserved and registered before new names are generated, including the eight districts, 24 neighbourhoods and 42 named SW-GEO-V1 roads.
- Policy adoption is complete. SW-NAM-001 is approved; core disposable SQL/Python/PostgreSQL acceptance passed in runs `45409845359` and `45410340222`. Final storage-detail run `45411243093` passed. Populated registry relations total 12,279,808 bytes (4,546,560 heap; 7,643,136 indexes; 90,112 TOAST/auxiliary). No Neon production changes were made or authorised.

### Universal naming implementation

The adopted core naming policy is being implemented through [SW-NAM-001 — Universal Naming Registry, Generator and Enforcement](docs/implementation/approval-packages/SW-NAM-001-universal-naming-registry-generator-and-enforcement.md). Committed slices include disposable proposal `0009`, Python normalization/registry and transactional PostgreSQL adapter, deterministic candidate generation, geography/person adapters, dry-run canon inventory, immutable generator manifests, SQL/Python/concurrency/rollback/restore tests and disposable PostgreSQL CI. **Core regression and disposable identity mapping are verified**: full Python and PostgreSQL jobs passed in [run 45441551968](https://github.com/Joshuaogri/saltwater/actions/runs/45441551968), including all 100 geography identity-map entries and naming reservations, former 10,000-person boundary test (historical; superseded), access controls, checkpoint-manifest capture and backup/restore. The full 10,000-person fixture grew its disposable database by 2,334,720 bytes (2.226562 MiB); full database size was 32,250,903 bytes. At the full fixture stage, 10,111 name reservations occupied 8,642,560 bytes total (854.77 bytes/reservation). Detailed heap/index/TOAST figures and the restore manifest are in [SW-NAM-001 run evidence](docs/implementation/test-evidence/SW-NAM-001-run-0001.md). The checkpoint validator intentionally remains partial: business-minimum, player-absence-freeze and permission/hidden-truth gates were not executed. BP-04 and other operational entity adapters remain NOT CONNECTED until their authoritative schemas exist. The 100-entry identity map is validated only in disposable PostgreSQL; no operational canon import, production spatial-ID allocation or Neon seed/write occurred. See [SW-NAM-001 integration coverage audit 0001](docs/implementation/test-evidence/SW-NAM-001-integration-coverage-audit-0001.md) for connected/NOT CONNECTED domain coverage.


## BP40-02 — stable player command catalogue and typed parser

The user approved BP40-02 on 2026-11-24. The implementation is committed directly to `main`: [canonical catalogue/parser](runtime/player_commands.py), [player command interface](runtime/player_interface.py), authorization gateway, trusted host adapter and ChatGPT tool handler all use the same parser and command metadata. The registry contains the existing fourteen command forms only; no new police-domain capability or permission was added. Typed parse failures distinguish empty, malformed, unknown, missing-argument, invalid-argument-count and invalid-value input. Help and [machine-readable tool schema](docs/integration/player-command-tool.schema.json) expose the same contract. The full Python regression, dedicated parser acceptance, full disposable PostgreSQL regression and database migration validation passed; see [BP40-02 run 0001 evidence](docs/implementation/test-evidence/BP40-02-run-0001.md). The registry and parse-result structures are immutable. No Neon production change occurred.


## SW-DB-001 — canonical world provisioning (approved; disposable implementation verified)

The user approved SW-DB-001 on 2026-11-24 for GitHub main development and disposable PostgreSQL testing only. [Proposal 0010](db/proposals/0010_canonical_world_provisioning.sql) extends the existing universal naming registry with a business adapter and adds business-owned identity/lifecycle history plus immutable provisioning-batch metadata. The deterministic [opening fixture](tests/pkg001/sw_db_001_world_fixture.sql) targets 9,000 resident-cohort people + 500 police-subset-cohort people = 9,500 distinct living identities, with no population headroom, and 10,000 distinct named businesses. The police subset and business category/legal-form/staff-band variety are test-only labels; no police appointments or detailed geography are fabricated, and business sites remain unassigned. Generator v2 creates deterministic pronounceable pseudowords, while the immutable batch manifest records source revision and separate person/business SHA-256 content checksums. [Manifest](data/fixtures/sw-db-001-opening-manifest.json) and [candidate model](docs/architecture/SW-DB-001-canonical-world-data-model.md) document the boundaries. The [dedicated disposable workflow](.github/workflows/sw-db-001-disposable.yml) passed both Python and PostgreSQL 16 jobs in [run 45456851773](https://github.com/Joshuaogri/saltwater/actions/runs/45456851773). It verified the 9,500-person/10,000-business fixture, 10,000 unique business names, 0-byte same-manifest repeat delta, both restored content checksums, backup/restore, historical 9,999-person final-slot admission under the former 10,000 ceiling; current policy is uncapped and world tick 0. Proposal 0010 schema growth was 278,528 bytes; the opening fixture added 39,632,896 bytes (37.796875 MiB) in 169.295 seconds (115.18 fixture rows/second). Person-domain relations totalled 5,259,264 bytes (553.61 bytes/person); business-domain relations 4,399,104 bytes (439.91 bytes/business). Full measurements and limitations are recorded in [SW-DB-001 run 0001 evidence](docs/implementation/test-evidence/SW-DB-001-run-0001.md). This is disposable test evidence only: no Neon production connection, migration, seed, import, upload or configuration change occurred; production write authority remains NONE.


## BP04 — physical built-world records

[BP04-01 — Property, Building, Premises, Unit and Access-Point Identity Foundation](docs/implementation/approval-packages/BP04-01-property-premises-identity-foundation.md) is approved, implemented and verified on `main`. The corrected disposable PostgreSQL 16 workflow [run 45477359265](https://github.com/Joshuaogri/saltwater/actions/runs/45477359265) passed both Python regression and full disposable PostgreSQL acceptance. The corrected acceptance checks all three access-point creation-history rows, including the deliberately unnamed access point.

**BP04-02 — Deep Physical Asset and Space Profiles** is approved and implemented as a disposable-only candidate migration `0012_bp04_physical_asset_detail_profiles.sql`. It adds versioned typed profiles for all five physical identity types; provenance-rich measurements; building levels/components; premises rooms; utility systems; physical features; element-level condition assessments; defects; and knowledge-state assertions. Profiles and child records are append-only; revisions are additional effective-dated records. Its acceptance tests and workflow integration are committed on `main`; full Python regression and disposable PostgreSQL 16 acceptance passed in [run 45478587738](https://github.com/Joshuaogri/saltwater/actions/runs/45478587738). The completed run applied proposals 0002–0012, measured migration-only schema growth, provisioned and measured the deterministic fixture, passed BP04-01 and BP04-02 SQL acceptance, verified idempotency, query latency and backup/restore, passed the historical concurrent final-slot test under the former cap (superseded by SW-CANON-003), and completed final SW-DB-001 reconciliation. Detailed byte-level step output was not exposed by the available workflow API response, so no new exact BP04-02 storage figure is asserted here. See [BP04-02 run 0001 evidence](docs/implementation/test-evidence/BP04-02-run-0001.md).

**Mandatory physical-record depth:** property, building, premises, unit and access point records must be extensive, structured and individually meaningful. Do not stop at IDs and names. Capture applicable classification/use, physical form, dimensions and measurement basis, floor/space structure, materials/components, utilities/services, facilities, condition by element, defects/hazards, accessibility, security/physical controls, access modes/restrictions, capacity/suitability, lifecycle and inspection/maintenance history. Every material fact must retain source/provenance, confidence/quality and recorded/effective chronology. Unknown, not assessed, not applicable, not present and measured zero must remain distinct. Use typed, normalised child records; do not collapse detail into unstructured notes or one oversized JSON field. Do not invent missing facts or false precision.

The detailed profile model does **not** populate the actual Saltwater property inventory, ownership/tenancy/occupancy, or business operators. No actual Saltwater property/building/premises/unit/access-point population has been seeded. BP04-02 passed full Python and disposable PostgreSQL 16 acceptance in [run 45478587738](https://github.com/Joshuaogri/saltwater/actions/runs/45478587738); see [BP04-02 run evidence](docs/implementation/test-evidence/BP04-02-run-0001.md). [BP04-03 — City Physical Inventory and Geography-Linked Population](docs/implementation/approval-packages/BP04-03-city-physical-inventory-and-geography-linked-population.md) was approved on 2026-11-24 for GitHub `main` implementation and disposable PostgreSQL testing only. Stage A's read-only geography audit is committed in [runtime/geography_readiness.py](runtime/geography_readiness.py), with regression tests in [test_geography_readiness.py](tests/pkg001/test_geography_readiness.py) and a dedicated [GitHub Actions workflow](.github/workflows/bp04-03-geography-readiness.yml). The audit checks the committed district/neighbourhood/road/network structure and keeps the 100 resolved stable source-to-entity_code mappings, absent parcel/address fabric and absent footprints/entrances explicit. It cannot approve BP-02 geography. The audit passed in [run 45480493889](https://github.com/Joshuaogri/saltwater/actions/runs/45480493889): 28/28 checks passed; all 100 source identities are mapped one-to-one to stable entity_code values; no spatial IDs were fabricated or assigned. See [BP04-03 Stage A run evidence](docs/implementation/test-evidence/BP04-03-stage-a-run-0001.md) and the [100-record reconciliation register](data/geography/bp04-03-stage-a-source-spatial-reconciliation-v1.json). Stage A structural audit is verified; all 100 source identity mappings are resolved to stable entity_code values. Database-specific spatial_id surrogates are resolved by entity_code at materialisation. Stage B now has a BP-02-owned candidate schema in [proposal 0013](db/proposals/0013_bp02_parcel_address_candidate.sql), with parcel profiles, structured address locators/frontage, parcel lineage, address aliases, kind guards, checksum verification and append-only controls. Its Python and disposable PostgreSQL acceptance passed in [run 45481959712](https://github.com/Joshuaogri/saltwater/actions/runs/45481959712); schema-only growth was 294,912 bytes and the proposal source is 10,668 bytes. See [Stage B run evidence](docs/implementation/test-evidence/BP04-03-stage-b-schema-run-0001.md). The schema foundation is verified. Stage B now also has a deterministic [parcel/block candidate generator](runtime/parcel_candidate_generator.py), five regression tests and a dedicated [candidate workflow](.github/workflows/bp04-03-parcel-candidates.yml). Run [45482818681](https://github.com/Joshuaogri/saltwater/actions/runs/45482818681) passed: 396 block-scale candidates across all 24 neighbourhoods; 36 water-conflict cells excluded; 392 road-edge matches and 4 frontage-unresolved candidates. The generated artifact is 11,656 bytes compressed and has manifest SHA-256 `6afc12c8e27717523bb581057da8c936481b1950faa5703f52bb5e7560e8cba4`; see [Stage B candidate evidence](docs/implementation/test-evidence/BP04-03-stage-b-parcel-candidates-run-0001.md). These are 500m planning block candidates, not final cadastral parcels. The generator was refined to calculate exact water polygon-to-cell intersection area for the current single-ring SW-GEO-V1 water polygons (Sutherland–Hodgman clipping); unsupported holes/geometry fail closed. Refined [run 45483557867](https://github.com/Joshuaogri/saltwater/actions/runs/45483557867) passed all 7 tests, retained 396 candidates / 36 excluded water cells / 392 road-edge matches / 4 frontage-unresolved, and emitted manifest SHA-256 `4da7999ef7b5f98b3b1214096f11fbce633317ae38585ca231f6f8131c3c39bf`. Its artifact is 11,815 bytes compressed: [candidate artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45483557867/artifacts/14962966036). Evidence: [Stage B candidate run 0001](docs/implementation/test-evidence/BP04-03-stage-b-parcel-candidates-run-0001.md). The generator now also validates candidate containment and pairwise interior overlap: 432 source grid cells reconcile to 396 candidates plus 36 water-excluded cells; zero candidate overlaps and zero out-of-neighbourhood candidates. Eight Python tests passed in [run 45483804394](https://github.com/Joshuaogri/saltwater/actions/runs/45483804394). Latest manifest SHA-256 `83ec53dc09f51483110e1e564b82919d2da63a0f5c5adcd92b42e04bf508f85f`; artifact size 12,033 bytes compressed: [artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45483804394/artifacts/14962257890). This validates generated candidate rectangles only, not cadastral topology. The 15m road-reserve inset remains provisional; the unallocated area is not classified as road, public space or developable land. Road access, land-use capacity and full parcel topology remain. No spatial IDs or canonical addresses were assigned; all 100 source identities are resolved to stable entity_code values; database-specific spatial_id surrogates are looked up during materialisation. No database or Neon production write occurred.


BP04-03 Stage B now imports the 396 generated candidate parcels into disposable PostgreSQL 16 through [the guarded importer](runtime/parcel_candidate_importer.py). [Run 45484639045](https://github.com/Joshuaogri/saltwater/actions/runs/45484639045) passed: 396 candidate identities, 396 checksummed geometry versions and 396 parcel profiles; zero address identities; repeat import inserted zero rows and had 0-byte database growth. First import added 1,187,840 database bytes in the disposable CI database (739.125 ms); proposal 0013 schema growth was 294,912 bytes and its SQL source was 10,668 bytes. Full [ingestion evidence](docs/implementation/test-evidence/BP04-03-stage-b-disposable-ingestion-run-0001.md). These are candidate records only; no operational geography approval, canonical addresses, or Neon writes occurred.


BP04-03 Stage C road-centreline and road-reserve design is now resolved and verified in [run 45487528624](https://github.com/Joshuaogri/saltwater/actions/runs/45487528624). Both bridge lengths now reconcile to 2,019.804m from their stored geometry. Fictional canonical standard SW-RDS-V1 defines 18m local streets, 24m district connectors, 30m primary arterials and 24m bridges. Deterministic geometry generated all 685 segment corridor polygons; zero width or bridge-length exceptions remain. The 42-road, 685-segment, 367-node network remains connected with zero degree/membership/endpoint mismatches. Segment polygons intentionally overlap at junctions and must be dissolved before unique reserve-area calculations. The preserved road register is 23,915 compressed bytes ([artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45487528624/artifacts/14962764058)); [full evidence](docs/implementation/test-evidence/BP04-03-stage-c-road-centreline-audit-run-0001.md).


BP04-03 Stage C parcel coverage area reconciliation passed in [run 45486168411](https://github.com/Joshuaogri/saltwater/actions/runs/45486168411). The 24 neighbourhoods total 108,000,000 m² (432 grid cells); 396 candidate parcel interiors total 87,476,400 m²; exact water intersections in 36 excluded cells total 5,740,000 m². The 14,783,600 m² unallocated balance is decomposed into 11,523,600 m² of provisional 15m inset residual and 3,260,000 m² non-water area inside water-hit cell envelopes. Area balance delta: 0 m². These residuals remain unclassified, not assumed to be roads or developable land. The per-neighbourhood audit is retained as a 1,713-byte compressed [workflow artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45486168411/artifacts/14964432302). [Full evidence](docs/implementation/test-evidence/BP04-03-stage-c-parcel-coverage-area-run-0001.md).


BP04-03 Stage C road-reserve dissolve and neighbourhood-boundary reconciliation passed in [run 45488230508](https://github.com/Joshuaogri/saltwater/actions/runs/45488230508). The 685 segment corridor polygons dissolve into one connected road-reserve geometry of 7,057,146.032 m²; 140,804.555 m² of duplicate junction overlap is removed. The dissolved reserve lies entirely inside the city boundary. All 24 neighbourhood polygons exactly partition the 108,000,000 m² city: zero overlap, zero gap, zero outside area. Neighbourhood road-reserve allocations sum to 7,057,146.032 m² with a 0 m² difference. The topology artifact is 9,850 compressed bytes ([artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45488230508/artifacts/14964976654)). [Full evidence](docs/implementation/test-evidence/BP04-03-stage-c-road-centreline-audit-run-0001.md). Next: regenerate parcel candidates against the dissolved fictional road-reserve and water geometry, replacing the provisional 15m inset.


**BP04-03 Stage D geometry-derived parcel candidates — supersedes the earlier 396-cell / provisional 15m-inset candidate layer:** [Disposable PostgreSQL run 45490203072](https://github.com/Joshuaogri/saltwater/actions/runs/45490203072) and [candidate regression run 45490210942](https://github.com/Joshuaogri/saltwater/actions/runs/45490210942) passed. The generator now subtracts the actual dissolved SW-RDS-V1 road reserve and mapped water geometry from each 500m source lineage cell, then splits the remaining land into deterministic valid polygon components. It creates **420** parcel candidates; **418** have a geometric road-reserve edge-contact candidate. The 36 water-intersected cells are no longer excluded wholesale. Area reconciles exactly: 108,000,000.000 m² = 7,057,146.032 m² road reserve + 5,605,030.589 m² water outside road reserve + 95,337,823.379 m² candidate land; delta 0 m² across all 24 neighbourhoods. Candidate manifest: 28,513 compressed bytes ([artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45490203072/artifacts/14965647916)). Disposable PostgreSQL inserted 420 candidate identities, 420 geometry versions and 420 parcel profiles; first-import growth 1,081,344 bytes. Repeat import inserted zero rows and produced 0-byte growth. Zero canonical addresses were created. The first generic labels tripped SW-UNS-001 near-duplicate checks; deterministic unique fictional names now pass through the existing registry without bypassing it. [Full Stage D evidence](docs/implementation/test-evidence/BP04-03-stage-d-geometry-derived-parcel-candidates-run-0001.md). Next: detailed parcel dossier and boundary/frontage review before detailed property/building/premises/unit/access-point inventory. No Neon writes or operational geography activation occurred.


**BP04-03 Stage D detailed parcel dossiers and relationship layer completed:** [Run 45494991970](https://github.com/Joshuaogri/saltwater/actions/runs/45494991970) passed all eight Python suites (41 tests), disposable SQL acceptance, candidate import, dossier import and repeat-import idempotency. All 420 parcel candidates have measured dossiers (area, perimeter, compactness, centroid, representative point, bounds, ring counts, road frontage and water contact). Results: 418 parcels require frontage review; 2 have no road-edge contact; 1,374 parcel-to-road frontage relationships and unreviewed access-location candidates; 100 shared-boundary relationships; 32 water-adjacent parcels and 32 water relationships. These are candidate geometric relationships, not legal frontage, entrances, addresses or operational access points. The five-table append-only dossier schema is proposal 0014; source 10,311 bytes, disposable schema growth 368,640 bytes. First dossier import growth 1,859,584 bytes; repeat import 0 bytes. The 68,438-byte compressed dossier artifact is [preserved here](https://github.com/Joshuaogri/saltwater/actions/runs/45494991970/artifacts/14968720668). [Full evidence](docs/implementation/test-evidence/BP04-03-stage-d-parcel-dossiers-run-0001.md). Next: full-depth property, building, premises, unit and access-point inventory, with BP04-02 physical profiles and provenance. No Neon writes or operational addresses/access points were created.


**BP04-03 Stage E physical-asset candidate generation — first successful slice:** [Run 45502416189](https://github.com/Joshuaogri/saltwater/actions/runs/45502416189) passed seven regression tests and generated 420 property-site candidates, 384 contained building-footprint candidates, 1,327 floor-level premises, 15,199 units and 768 unreviewed building-boundary access-location candidates. 36 candidate properties have no building footprint and remain sites without fabricated structures. The 10,981,615-byte manifest is preserved as a 356,640-byte compressed [artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45502416189/artifacts/14970964187); SHA-256 `b710fcc3f5d08d24154ede08ebf99ec6a2f099a08c7f9c5d310c93ddb8aa30fe`. All five record classes have deterministic identities/names and provenance; geometry tests confirm each building footprint lies within its property candidate. This is candidate generation only: no asset records have yet been imported into PostgreSQL, and generated access points are not operational entrances. No addresses, operational spatial IDs, ownership, tenancy, occupancy or business assignments were created; all 100 source records resolve to stable entity_code values (100 resolved, 0 unresolved). Production spatial_id surrogates remain unassigned until activation and are looked up by entity_code. Full [Stage E evidence](docs/implementation/test-evidence/BP04-03-stage-e-physical-asset-candidates-run-0001.md). Next: complete BP04-02 profile and typed child-record depth, then disposable PostgreSQL schema/import/idempotency/storage/restore acceptance. No Neon production writes occurred.


**BP04-03 Stage E full physical-asset inventory — verified:** [Disposable PostgreSQL 16 run 45504985010](https://github.com/Joshuaogri/saltwater/actions/runs/45504985010) passed 15 Python tests, proposal 0015 migration, full import/SQL acceptance, repeat-import idempotency, query measurements and PostgreSQL 16 backup/restore. The hierarchy contains **420 property-site candidates, 384 building candidates, 1,327 premises, 15,199 units and 768 unreviewed access-location candidates**. All five identity classes have **18,098 typed BP04-02 profiles** and the inventory includes **181,915 detailed child records**: 34,624 measurements, 1,327 building levels, 4,608 components, 3,981 room allocations, 37,979 utility records, 21,417 features, 22,533 condition assessments and 55,446 knowledge-state assertions. There are no fabricated defect records. Proposal 0015 source SQL is 9,238 bytes and disposable schema growth 303,104 bytes. First asset import growth was 130,441,216 bytes; repeat import inserted zero records and grew 0 bytes. Full compressed inventory artifact: 1,523,057 bytes ([artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45504985010/artifacts/14971474446)). [Full Stage E evidence](docs/implementation/test-evidence/BP04-03-stage-e-physical-asset-inventory-run-0001.md).

All records remain generated, non-operational candidates. No canonical addresses, operational spatial IDs, confirmed entrances, ownership, tenancy, occupancy or business assignments were created. All 100 source records now map to stable entity_code values; database spatial_id is generated per database and looked up by entity_code. No Neon production connection, migration, seed, upload or activation occurred. Next dependency is BP-02 geography approval/versioning and source-to-spatial reconciliation before operational parcel/address/entrance identity creation.


## Geography source-identity reconciliation correction (2026-11-24)

The earlier statement that 100 source-to-spatial mappings remained unresolved is superseded. All **100 source records now map one-to-one to stable `sw_geo.entity.entity_code` values**: 8 districts, 24 neighbourhoods, 18 landmarks, 5 routes, 3 geography zones and 42 roads. The exact source record, entity type/kind, canonical name and parent are checked against SW-GEO-V1 by `runtime/geography_identity_reconciliation.py`; the readiness workflow runs regression tests for full coverage, duplicate IDs, incorrect parents and missing records. The reconciliation register now reports 100 resolved and 0 unresolved source-identity mappings.

PostgreSQL `spatial_id` is a GENERATED ALWAYS AS IDENTITY surrogate, so its integer is database-specific and must be looked up using the stable `entity_code` in each database. The portable source manifest intentionally does not freeze a disposable integer as a production ID. This correction resolves source-to-identity mapping; it does **not** approve SW-GEO-V1 for operational seeding, create parcel/address/entrance geometry, or authorize Neon writes. Those separate geography quality and activation gates remain.


**Disposable database materialisation proof:** the existing PKG-001 geography identity SQL fixture has now materialised all 100 `sw_geo.entity` rows and their database-generated `spatial_id` values, with all 100 version/parent/name relationships and naming-registry activations accepted. The materialisation step passed in [workflow run 45508321133](https://github.com/Joshuaogri/saltwater/actions/runs/45508321133). These integers belong to that disposable database only; production IDs remain unassigned and will be generated/looked up by `entity_code` when the operational geography version is activated.


### SW-GEO-V1 geometric QA extension (read-only)

A dedicated standard-library geometry and routing audit is added at `runtime/geography_geometry_audit.py`, with regression coverage in `tests/pkg001/test_geography_geometry_audit.py`. It checks polygon ring validity/self-intersection, point containment, neighbourhood-to-district containment, neighbourhood interior overlap and area balance, segment geometry against node coordinates and declared lengths, city-boundary containment, graph degree/connectivity, and route segment sequencing. The existing BP04-03 geography-readiness workflow runs this audit on relevant `main` changes. The audit is deliberately read-only and always reports operational seed eligibility as false; it does not approve SW-GEO-V1, validate cadastral parcels, establish legal frontage/access, or authorize Neon writes. Acceptance passed in [run 45510749489](https://github.com/Joshuaogri/saltwater/actions/runs/45510749489): 18 Python tests (4 structural, 9 geometric/routing, 5 identity) passed; the structural audit passed 28/28 checks with 100 resolved/0 unresolved source identities; the geometric/routing audit passed 10/10 checks with zero failed checks. City and neighbourhood areas both measure 108,000,000 m²; all 24 neighbourhoods are contained by their assigned districts with no interior overlaps; 367 road nodes form one connected component across 685 segments, with zero endpoint/length, degree or route-sequence exceptions. Full [SW-GEO-V1 geometric QA run 0001 evidence](docs/implementation/test-evidence/SW-GEO-V1-geometric-qa-run-0001.md). This remains read-only planning-geometry QA; no operational geography approval, cadastral/address/entrance acceptance or Neon write occurred.


### BP04-03 independent parcel-dossier geometry QA (read-only)

A second, independent geometry audit now verifies the 420 geometry-derived parcel candidates and their dossiers against the source road-reserve and water layers. It checks parcel containment/non-overlap, road-reserve/water exclusion, complete frontage-to-road-segment geometry, frontage candidate points, unreviewed access-location candidates, water adjacency and the complete measured parcel adjacency register. Successful [workflow run 45511739957](https://github.com/Joshuaogri/saltwater/actions/runs/45511739957) passed 8 regression tests and all 10 audit checks: 420 valid parcel dossiers, 95,337,823.379 m² candidate land, zero interior overlap, 1,374 frontage candidates, 1,374 unreviewed access-location candidates, 100 parcel adjacency relationships and 32 water adjacency relationships, with zero geometry exceptions. The audit is read-only; it creates no canonical addresses or operational access points and does not approve cadastral or operational geography. Full [BP04-03 parcel-dossier geometry QA evidence](docs/implementation/test-evidence/BP04-03-parcel-dossier-geometry-qa-run-0001.md). Next: reconcile parcel frontage/access candidates with the 768 building-boundary access-location candidates, retaining candidate-only status.


### BP04-03 building access and point-contact road-connection reconciliation

The four building-boundary candidates previously left without frontage links are now resolved through two separately classified road-reserve proximity candidates. The affected parcels are `BPC-SWD04N1-004-02` and `BPC-SWD08N1-018-02`, with point-only contact to bridge roads `SWR-B2`/`SWS-0685` and `SWR-B1`/`SWS-0684`. These are not conventional linear frontages: the dossier preserves them as `POINT_CONTACT_ONLY` proximity candidates, and all four building access candidates link to the corresponding same-parcel candidate. No building candidate remains without a road-connection candidate.

The latest independent audits passed: [parcel dossier QA run 45516792963](https://github.com/Joshuaogri/saltwater/actions/runs/45516792963) passed 9 tests and 10/10 checks (420 parcels, 1,374 true frontage candidates and 1,376 access-location candidates); [building access reconciliation run 45516972156](https://github.com/Joshuaogri/saltwater/actions/runs/45516972156) passed 7 tests and 8/8 checks (768 building-boundary candidates, four point-contact links, zero unlinked); [direct connector feasibility run 45516793015](https://github.com/Joshuaogri/saltwater/actions/runs/45516793015) passed 6 tests and 7/7 checks (768 geometric lines feasible under property/building/water checks, zero blocked and zero unlinked). A geometric line is not a driveway, entrance, legal access or traversable/emergency route.

Disposable PostgreSQL validation also passed: [Stage B/Stage D run 45517627917](https://github.com/Joshuaogri/saltwater/actions/runs/45517627917) and [Stage E run 45516793086](https://github.com/Joshuaogri/saltwater/actions/runs/45516793086). Proposal 0016 adds the separate point-contact/nearest-edge candidate classification; its measured disposable schema growth was 24,576 bytes (2,586-byte SQL source). Dossier import growth was 1,933,312 bytes with zero repeat-import growth. Stage E physical asset import growth was 130,744,320 bytes with zero repeat-import growth; 18,098 identities/profiles, 181,915 details, 1,572 geometry candidates, 420 site links and 16,910 relationships were accepted. All 100 stable source entity-code mappings resolved; zero remained unresolved. No production Neon writes or operational access/address records were created. The read-only Neon size remains 9,306,112 bytes.

Full [four-candidate resolution evidence](docs/implementation/test-evidence/BP04-03-four-unlinked-building-access-candidates-resolution-run-0001.md). Continue to keep frontage and point-contact proximity distinct; never promote either candidate to an actual entrance, driveway, legal access or emergency route without separate evidence and review.


### BP04-03 persistent access connector candidates

Stage E now extends beyond boundary-point proposals to a separate, provenance-bearing connector candidate for every building boundary access-location candidate. Each record carries stable candidate IDs, building access-point lineage, road/frontage or road-reserve relationship IDs, road and segment references, a two-endpoint LineString, measured straight-line length, coordinate reference, source manifest checksum and explicit review status. Construction, surface, gradient, barriers, pedestrian/vehicle suitability, accessibility, legal/public access and emergency-egress states remain unknown or not assessed. The four point-contact-only road-reserve cases remain distinct from frontage. The new append-only table is `sw_property.access_connector_candidate` (proposal 0017); disposable PostgreSQL acceptance requires 768 records, including four point-contact-only proximity records. No operational access or Neon production write is involved.


### BP04-03 persistent access connector candidates — validated

[Stage E disposable PostgreSQL run 45519143869](https://github.com/Joshuaogri/saltwater/actions/runs/45519143869) passed. The physical-asset inventory now persists 768 distinct connector candidates in the append-only `sw_property.access_connector_candidate` table, including four explicitly typed point-contact-only road-reserve connections. All 768 connector records retain road-segment lineage, two-endpoint LineString geometry, length, source manifest checksum and unknown/not-assessed physical and legal attributes. The corrected parcel dossier generator now supplies road segment IDs to every frontage access candidate; missing lineage is rejected before import.

The disposable PostgreSQL import added 130,973,696 bytes (130.97 MB decimal), including 768 connector records, 18,098 profiles and 181,915 typed detail records. The connector table occupies 1,007,616 bytes. Re-import of the same manifest grew the database by 0 bytes; backup/restore preserved the connector rows and manifest checksum. No operational access, canonical addresses, or production Neon writes were created. Neon remains 9,306,112 bytes on read-only measurement. See [complete connector candidate evidence](docs/implementation/test-evidence/BP04-03-persistent-access-connector-candidates-stage-e-run-0002.md).


### BP04-03 independent access connector road topology

The new independent topology audit [45519989730](https://github.com/Joshuaogri/saltwater/actions/runs/45519989730) passed all 9 checks and 6 regression tests. It verifies all 768 connector candidates against their building/property/parcel lineage, source road and segment identity, endpoint coordinates, measured length, parent-property containment and road-reserve geometry. It confirms 764 frontage connectors, four distinct point-contact-only road-reserve connectors, and zero unlinked connectors or topology exceptions. This remains geometric QA only; no built or legally usable access route is inferred and no Neon writes occur. See [independent topology audit evidence](docs/implementation/test-evidence/BP04-03-independent-access-connector-road-topology-run-0001.md).


### BP04-03 route-corridor centreline candidates — validated

[Route-corridor audit 45520905232](https://github.com/Joshuaogri/saltwater/actions/runs/45520905232) passed all 7 checks and 6 regression tests. The generated CI artifact contains 768 traceable two-dimensional centreline candidates: 764 frontage-linked and four point-contact/proximity-linked. There are zero unresolved connectors, mapped building intersections, mapped water intersections, originating-building interior crossings or road-reserve overlaps. Forty-seven centrelines intersect the mapped Central-Western Ridge terrain feature; this is recorded as context, not as an impassable obstacle. Other-building separation ranges from 31.894 m to 480.755 m, which is not available route width or a safety clearance.

No corridor width, available width, gradient, surface, barriers, accessibility, legal/public access or emergency-egress state is inferred: these remain null, unknown or not assessed. The artifact is CI-only; no production database write or operational access activation occurred. See [route-corridor candidate evidence](docs/implementation/test-evidence/BP04-03-route-corridor-centreline-candidates-run-0001.md).

### BP04-03 terrain evidence intake and append-only review register — validated

[Evidence intake and review workflow 45568025845](https://github.com/Joshuaogri/saltwater/actions/runs/45568025845) passed all **12 regression tests** and generated the source-linked [read-only evidence register artifact](https://github.com/Joshuaogri/saltwater/actions/runs/45568025845/artifacts/15001455213) (1,061 bytes; SHA-256 `4142a88b349ae143b9e82a9f1c3c0d47df2d72b7ee79519bc2709bfbef80c446`). The register preserves stable evidence/subject IDs, evidence type, capture and submission times, actor/source references and hashes, collection method, instrument/calibration references, observation geometry, typed measurements, uncertainty, attachment hashes, chain-of-custody, validity intervals, supersession and append-only reviewer decisions. Accepted evidence remains non-operational and cannot automatically activate a physical fact. Terminal review decisions cannot be overwritten; changes require new records. The baseline contains 0 submitted observations, 0 review events, 0 accepted evidence records and 0 operational facts activated; 7/7 model checks passed. No survey facts were fabricated and no production database writes occurred. Full [run 0001 evidence](docs/implementation/test-evidence/BP04-03-terrain-evidence-intake-review-register-run-0001.md). Next: field-survey work orders and inspection protocols tied to survey cells and source subjects, including measurement requirements and instrument/calibration controls.

## BP04-03 — canonical fictional physical world (SW-PHYS-V1)

Saltwater now has a populated, playable physical geography layer in `data/geography/saltwater-physical-world-v1.json`. This is authored fictional game canon, not an empty survey-candidate register. It defines **9 terrain zones** with elevation ranges on the fictional SW-VERT-01 datum, landform, substrate, ground condition and gameplay context. It also defines **32 physical assets** with individual IDs, names, neighbourhood placement, geometry, height, width, construction material, condition and continuity: retaining walls, masonry walls, fences, gates, reservoir embankment, culvert, open/covered drainage, quay walls, flood wall, seawall and acoustic barrier. The dataset includes movement rules for barriers, gates, drainage and road-based vehicle travel. Gates have game operating states and access schedules; the existence of a gate does not imply it is open. All coordinates are fictional SW-LOCAL-01 coordinates. Automated validation checks geometry, parent-neighbourhood containment, unique IDs, dimensions, materials, terrain datum and required feature categories. Workflow: [Saltwater Canonical Physical World Validation](.github/workflows/saltwater-physical-world-validation.yml).

## BP04 — canonical playable property world (SW-PROPERTY-WORLD-V1)

The property-world generator now converts Saltwater's deterministic fictional parcel/building design into persistent in-game records. It creates one canonical property identity and street address per generated property site; links buildings, floor-level premises, units and ownership interests; creates the referenced property-holding organisations; and supplies named rooms, building components, site boundary/yard/parking/drainage/waste features, utility connections, construction profiles and condition states. Building access locations become actual fictional entrances, service entrances and emergency exits, each linked to a constructed in-game route and a named road. The four proximity-only building connections are represented as shared access spurs rather than being left unserved. Sites without buildings receive a site gate and pedestrian/maintenance path. Units remain unassigned: this dataset creates no residents or businesses and does not create population records or impose a population admission ceiling. Output is stored as normalized, columnar textual JSON at `data/property/saltwater-property-world-v1.json` so repeated field names are stored once rather than repeated across thousands of unit/component rows. It is generated and committed to `main` by [Saltwater Canonical Property World Build](.github/workflows/saltwater-property-world-build.yml). Regression tests verify identity uniqueness, property/building/premises/unit lineage, addresses, ownership references, access-route continuity and population isolation.

### Current generated baseline

The committed property-world baseline contains **420 properties, 384 buildings, 1,327 premises, 15,199 units, 420 addresses, 804 access points and 804 constructed access routes**. It also contains 420 ownership interests and property-holding organisations, 4,992 building-component records, 5,308 named room records and 2,100 site-feature records. The 36 sites without a building have a site-level entrance and maintenance path. The four proximity-only cases are represented by shared access spurs. The unit register creates no residents and leaves all units unassigned. The columnar JSON file is **12,788,522 bytes** (about 12.19 MiB), down from the first expanded-object encoding of 23,833,730 bytes. The property-world workflow passed all **11 regression tests**, including parsing the persisted JSON file and checking the record totals.

## BP04 — 10,000-business registry foundation (SW-BUSINESS-REGISTRY-V1)

The next built-world layer is a deterministic registry of **10,000 distinct Saltwater businesses**, distributed across 15 fictional sectors. Every business receives its own immutable business ID, registered name, trading name, activity, legal form, size, employee band, operating status and establishment. Each establishment links to a canonical property, building, premises, unit and street address. Business-to-unit occupancy is stored as a separate time-valid relationship. Home-based businesses are used where needed to represent the full range of local economic activity without inventing extra properties or buildings. Employee bands do not create people: the registry creates zero residents, staff-person records or additional population. Textual columnar JSON is persisted at `data/business/saltwater-business-registry-v1.json` by [Saltwater 10,000 Business Registry Build](.github/workflows/saltwater-business-registry-build.yml).

### Current business registry baseline

The generated registry now contains **10,000 distinct businesses**, **10,000 establishments** and **10,000 business-to-unit links** across **15 sectors**. The baseline comprises 9,400 active, 286 seasonal and 314 temporarily inactive businesses. All 10,000 establishments resolve through the property/building/premises/unit/address hierarchy. No staff or resident person records are created. The compact columnar textual JSON file is **8,025,670 bytes** (about 7.65 MiB). The build and its regression tests passed; the registry is committed on `main`.

### Business operations and opening-hours records

The next textual world layer adds a weekly operating schedule for every registered establishment. Each business has seven explicit weekday rows (70,000 daily records across 10,000 businesses), local customer opening and closing times, service windows, staff shift patterns, delivery windows, operational status and an access reference for dispatch. Seasonal and temporarily inactive businesses receive appropriate closure states. These schedules do not create employee, customer or resident person records and do not create person records or impose a citywide population ceiling. Source: `runtime/business_operations_generator.py`; output: `data/business/saltwater-business-operations-v1.json`; regression tests: `tests/pkg001/test_business_operations_generator.py`.


## SW-CANON-002 — primate city and global international hub

**Adopted 2026-11-25 as binding canon across the active BP01–BP44 blueprint.** Saltwater is the country's single primate city and dominant national and international metropolis: the highest national and international levels of government, diplomacy, corporate headquarters, banking and finance, entertainment, media, technology, healthcare, education, hospitality, professional services, trade and culture are concentrated here. Saltwater is also a world-leading maritime transit, export, transshipment and logistics exchange hub, comparable in strategic role to the Suez Canal and the world's major port, financial and commercial centres. It must never be modelled as an ordinary small city.

Population admission is uncapped; it does not limit corporate scale, subsidiaries, establishments, institutional capacity, cargo throughput, vessel movements, passenger flows, international reach or economic activity. Transient people must continue to be counted under the existing population rules; this canon does not authorise bypassing canonical person identity or population accounting. The existing 10,000-business registry is an initial baseline, not a ceiling on global corporate presence or a claim that all businesses are small. Future property, business, transport, port, airport, institutional, economic and police systems must reflect this global primate-city role.

- [Read SW-CANON-002 — Primate City and Global International Hub](docs/blueprint/decisions/SW-CANON-002-primate-city-global-hub.md)


## BP-04 — property ownership, tenancy and occupancy (SW-PROPERTY-TENURE-V1)

The first property tenure layer is generated and committed on `main`. The deterministic generator consumes the existing compact property-world and business-registry datasets rather than rebuilding geometry, and writes a compact columnar JSON dataset at [`data/property/saltwater-property-tenure-v1.json`](data/property/saltwater-property-tenure-v1.json) (10,833,623 bytes; approximately 10.33 MiB).

The dataset contains:
- 420 current property ownership interests, with chronological fictional acquisition and transfer events and resolvable historical owner organisations.
- 420 current property-management appointments, with separate property-management organisations where appointed.
- 10,000 current commercial leases, licences or operating concessions, each linked to its landlord, business, establishment, property, building, premises and unit.
- 2,500 expired historical agreement records, retained alongside current agreements.
- 10,000 current business occupancy records.
- 15,199 unit occupancy-state records. Residential units remain unallocated for the separate population-allocation process; no resident or other person records are created.
- Contractual rent bands and repair/renewal terms are references only. Rent postings, balances and accounting remain BP-34.

The output uses the same lossless textual columnar representation as the property-world baseline. The build reuses persisted canonical property and business datasets, avoiding duplicate geometry generation. Regression workflow [45577532056](https://github.com/Joshuaogri/saltwater/actions/runs/45577532056) completed successfully, including generation, six tenure regression tests and persistence to `main`.

## BP-04 — weekly business operating schedules (SW-BUSINESS-OPERATIONS-V1)

The weekly schedule layer is generated and committed at [`data/business/saltwater-business-operations-v1.json`](data/business/saltwater-business-operations-v1.json) (15,319,899 bytes; approximately 14.61 MiB). It contains 70,000 daily opening/service/shift/delivery schedule records (seven per establishment) and 10,000 weekly profiles. Build and regression workflow [45574250446](https://github.com/Joshuaogri/saltwater/actions/runs/45574250446) completed successfully. Schedules do not create staff, customers or resident person records.

These datasets remain in GitHub only. No Neon upload or production seed write has occurred. Neon upload remains scheduled after the property-management layers are completed, with compact import packaging, a fresh live storage measurement, an incremental/projected storage estimate and explicit approval before any production write.


## BP-04 — building systems, utilities and metering (SW-BUILDING-SERVICES-V1)

The first building-services layer is generated, regression-tested and persisted on `main`. It consumes the existing compact property-world and tenure datasets and is stored as compact textual columnar JSON at [`data/property/saltwater-building-services-v1.json`](data/property/saltwater-building-services-v1.json) (16,961,533 bytes; approximately 16.18 MiB).

The dataset contains:
- Four citywide utility operators: electricity, potable water, wastewater and telecommunications.
- 1,680 property utility connections and 1,680 linked master utility accounts across 420 property sites.
- 32,078 meters: property master meters plus dedicated electricity and water submeters for all 15,199 units.
- 2,862 building systems across 384 buildings, including electrical distribution, water distribution, wastewater/sanitary, HVAC, fire protection, security/access control, building controls and vertical transport where installed.
- 6,431 equipment assets with installation year, condition, operational state, maintenance class and replacement priority.
- 2,862 system inspection schedules with intervals, last inspection years and next-due simulation ticks.
- 10,000 business utility-responsibility assignments linked to current occupancy records and dedicated unit submeters.

The layer records service availability, capacity bands, redundancy, account responsibility, equipment condition and inspection schedules. It does not create bills, meter readings, balances, financial postings, residents, employees or other person records. BP-34 retains authority over financial transactions; the population ledger remains unchanged.

Build and seven regression tests passed in workflow [45578689850](https://github.com/Joshuaogri/saltwater/actions/runs/45578689850). The final regression-test optimisation also passed the regenerated workflow [45578778424](https://github.com/Joshuaogri/saltwater/actions/runs/45578778424).

This dataset remains in GitHub only. No Neon upload or production seed write has occurred. Neon preparation remains after the remaining property-management layers, with compact import packaging, a fresh live database storage measurement, projected incremental storage and explicit approval before production writes.


## BP-04 — property maintenance, defects and repairs (SW-PROPERTY-MAINTENANCE-V1)

The maintenance and repair layer is generated from the persisted property-world, tenure and building-services datasets. It establishes:
- 384 integrated building maintenance plans and 1,920 linked maintenance cycles.
- 3,282 inspection schedules covering all 2,862 building systems and all 420 property sites.
- 3,169 equipment-linked defect records with severity, discovery basis, operational and safety implications, urgency, root-cause profile and temporary controls.
- 3,169 linked work requests; 2,119 open corrective work orders with trade requirements, responsible maintenance contractors, managing organisations, duration bands, line items, materials and lifecycle events.
- 2,119 material issue records, 384 building emergency-maintenance procedures, equipment warranties and capital replacement forecasts.
- 11 specialist fictional maintenance contractor organisations; contractor organisations are not individual people.

The generated dataset is compact columnar JSON (9,261,100 bytes). Seven regression tests passed in [workflow 45579288100](https://github.com/Joshuaogri/saltwater/actions/runs/45579288100). The generator and tests verify property/building/system/equipment/work-order linkages, full inspection coverage, deterministic manifests and zero person, population or financial postings.

No invoices, payments, cost ledger, capital commitments, residents, employees or contractor-person records are created. BP-34 retains financial authority. The dataset is committed to GitHub `main` only; no Neon upload or production seed write has occurred.

- [Maintenance dataset](data/property/saltwater-property-maintenance-v1.json)
- [Generator](runtime/property_maintenance_generator.py)
- [Regression tests](tests/pkg001/test_property_maintenance_generator.py)
- [Build workflow](.github/workflows/saltwater-property-maintenance-build.yml)


## BP-04 — property security and access control (SW-PROPERTY-SECURITY-ACCESS-V1)

The property security layer is generated from the canonical property, tenure and building-services records:
- 804 door/gate records and 804 linked lock records, covering every canonical property/building access point.
- 1,233 controlled physical key records across 1,233 mechanical key cylinders, with restricted keyway profiles, duplicate controls and organisation-managed key cabinets.
- Electronic door-controller/reader devices for electronically controlled entrances.
- 18,830 access zones across building entry, building security areas, premises and individual units.
- 10,000 business-occupancy access groups, permission sets and organisation-level assignments linked to current leases/concessions and unit occupancy.
- Door policies cover schedules, contractor/work-order authorisation, visitor passes, lost-credential revocation and emergency override audit.

The model preserves free emergency egress and does not issue credentials to named people. Individual credential assignment, access logs and key issue events are runtime gameplay records, not fabricated baseline history. No residents, employees, person credentials, population records, invoices or financial postings are created.

Generation and seven regression tests passed in [workflow 45579877325](https://github.com/Joshuaogri/saltwater/actions/runs/45579877325). The compact columnar dataset is 13,065,912 bytes.

- [Security and access dataset](data/property/saltwater-property-security-access-v1.json)
- [Generator](runtime/property_security_access_generator.py)
- [Regression tests](tests/pkg001/test_property_security_access_generator.py)
- [Build workflow](.github/workflows/saltwater-property-security-access-build.yml)

No Neon upload or production seed write has occurred.

## BP-04 — property condition, valuation, insurance and taxation (SW-PROPERTY-VALUE-RISK-TAX-V1)

Implemented on `main` and generated from the persisted property, tenure, building-services, maintenance and security datasets. The deterministic compact columnar dataset contains 804 site/building condition assessments; 420 land valuations; 384 building-improvement valuations; 804 whole-property/building asset valuations; 1,327 premises valuations; 420 property insurance policies with 1,260 coverage records; 420 property risk profiles; 420 annual 2026 property-tax assessments; 420 exemption-screening records; five fictional insurer organisations; and one annual property-tax rule. Valuations use fictional SWC simulation units and replacement-cost/land-assessment profiles, not real market quotes. Condition records reference the existing defect and building-system baseline. Tax assessments remain assessed-not-billed; exemption is not presumed. No insurance claims, premiums, tax bills, invoices, payments, financial postings, residents or other person records were created. BP-34 retains transaction authority. Seven regression tests passed and the dataset was persisted in [run 45601885026](https://github.com/Joshuaogri/saltwater/actions/runs/45601885026). Output size: 1,309,420 bytes (~1.25 MiB); manifest SHA-256: `921a3dd9274d74a53e8113c78099224a9a4a5b103532edcb672a21a7c8eb165e`.

- [Property valuation, insurance and tax dataset](data/property/saltwater-property-value-risk-tax-v1.json)
- [Deterministic generator](runtime/property_value_risk_tax_generator.py)
- [Regression tests](tests/pkg001/test_property_value_risk_tax_generator.py)
- [Build workflow](.github/workflows/saltwater-property-value-risk-tax-build.yml)

## BP-04 — property development control, building control and lawful use (SW-PROPERTY-DEVELOPMENT-CONTROL-V1)

Implemented on `main`; the deterministic generator consumes the persisted property, tenure, building-services, maintenance and valuation/condition datasets. It records 420 site development plans; 384 existing-building planning permissions; 384 building-control cases; 384 completion/safe-use certificates; 384 periodic inspection schedules; 1,327 premises lawful-use certificates; 15,199 unique unit-level use-compliance records; 72 approved pre-construction development projects; and four development-control rule profiles covering port/maritime, logistics, residential and critical digital infrastructure. The 384 permissions and completion certificates establish the existing fictional built-world baseline; they are not represented as newly submitted applications or fabricated historical inspection visits. All inspection schedules remain scheduled, not completed. The planning application register is empty until gameplay creates applications. The 72 development projects are approved but have not started construction. No people, population records, invoices, fees, payments or financial commitments were created. Seven regression tests passed in [run 45603224586](https://github.com/Joshuaogri/saltwater/actions/runs/45603224586). Output size: 15,029,136 bytes (~14.33 MiB); manifest SHA-256: `9699f165769898af8bc71a7911a2608f0ec8b464a94e6f950f92deccac7c9f60`.

- [Property development-control dataset](data/property/saltwater-property-development-control-v1.json)
- [Deterministic generator](runtime/property_development_control_generator.py)
- [Regression tests](tests/pkg001/test_property_development_control_generator.py)
- [Build workflow](.github/workflows/saltwater-property-development-control-build.yml)



## BP-04 — property title, transactions and lifecycle register (SW-PROPERTY-LIFECYCLE-TRANSACTIONS-V1)

The deterministic property lifecycle generator is `runtime/property_lifecycle_transactions_generator.py`; its compact columnar output is `data/property/saltwater-property-lifecycle-transactions-v1.json`. It creates a unified title register for all 420 canonical property sites, 420 current property-interest records, 531 title instruments and 531 property-transaction index rows. Each transaction row references the authoritative ownership event ID in `SW-PROPERTY-TENURE-V1`; ownership history is not duplicated or re-authored. It also records baseline lifecycle lineage for all 384 buildings and 1,327 premises, linked to their existing development permissions, completion certificates and lawful-use certificates.

Every property has an encumbrance register, but the absence of supplied mortgage, lien, easement or charge data is explicitly recorded as **not asserted**, not as proof that no such interests exist. Ten future gameplay action types are defined: acquisition, sale/transfer, subdivision, consolidation, redevelopment, demolition, change of use, easement/wayleave, mortgage/charge and lease/concession change. These action definitions do not fabricate completed events or mutate the current physical hierarchy. Subdivision and consolidation require new parcel geometry and parent/child lineage before execution. No financial postings, settlement, payments, people or population records are created.

Eight regression tests passed in [workflow 45604525551](https://github.com/Joshuaogri/saltwater/actions/runs/45604525551). The generated dataset is approximately 1.00 MiB (1,044,637 bytes); manifest SHA-256: `c3d35be72d8175d4c9e096ba0aa4e93a1353bb92902c6f19f54acbf7e82fe1ea`. This is GitHub artifact size, not a PostgreSQL storage estimate. No Neon writes were made.


## BP-04 — property rights, easements, wayleaves and boundary evidence (SW-PROPERTY-RIGHTS-AND-BOUNDARIES-V1)

The deterministic generator `runtime/property_rights_boundaries_generator.py` produces `data/property/saltwater-property-rights-boundaries-v1.json`. It creates 420 property-rights schedules, 12,500 contractual-right indexes (10,000 current and 2,500 expired), 420 parcel-boundary evidence records, 804 physical-access evidence records and 1,680 utility-wayleave requirement records. Contractual-right indexes reference existing lease/licence/concession agreement IDs from `SW-PROPERTY-TENURE-V1`; they do not create duplicate agreements.

The boundary register references the existing planning parcel geometry but explicitly marks it as non-survey-grade and not independently verified as a legal boundary. Physical entrances and constructed routes are recorded as physical access evidence only; no legal right of way is inferred. Utility connections are indexed separately from legal wayleaves: the existence of a connected service does not prove an easement, landowner consent or utility corridor right. Nine instrument templates define evidence required for easements, rights of way, utility wayleaves, covenants, mortgages/charges, liens/caveats, boundary agreements and access licences. The registered-instrument register remains empty because no supporting source instruments were present; missing rights are marked unverified, not presumed absent.

Eight regression tests passed in [workflow 45605593292](https://github.com/Joshuaogri/saltwater/actions/runs/45605593292). The generated compact dataset is 5,011,509 bytes (about 4.78 MiB); manifest SHA-256: `8b3f864c0f524c0482271ae4989ceddafe19ce1124169e7a149008ae9a621e69`. This is a GitHub artifact size, not a PostgreSQL storage estimate. No Neon writes were made.


## BP-04 — property insurance exposure, loss events and claims controls (SW-PROPERTY-INSURANCE-CLAIMS-V1)

The deterministic generator `runtime/property_insurance_claims_generator.py` produces `data/property/saltwater-property-insurance-claims-v1.json`. It indexes all 420 existing property insurance policies and their insurers, coverage references, sums insured, deductibles and property valuations. It creates 384 building insurance schedules, 6,431 equipment insurance schedules, 3,169 defect exposure links and 4,200 peril assessments (10 peril categories for each property). Equipment remains covered within its parent property/building schedule; no separate equipment sum insured or duplicate insurance is invented.

The claims process defines ten stages from first notification and coverage triage through loss mitigation, evidence preservation, adjuster review, quantum assessment, coverage decision, settlement authorisation and closure. Sixteen loss-event types are available for future simulation, including coastal flood, storm surge, extreme rainfall, fire, machinery breakdown, utility outage, port-adjacent property damage and business interruption. The operational claims and loss-event registers remain empty: no historical loss, claim, reserve, settlement, premium posting or payment was fabricated. Known maintenance defects are linked as exposures only; causation and insurable loss remain unassessed. Full policy wording, exclusions, endorsements and site-specific hazard surveys remain unverified inputs for future adjudication.

Eight regression tests passed in [workflow 45606397673](https://github.com/Joshuaogri/saltwater/actions/runs/45606397673). The compact dataset is 4,966,651 bytes (about 4.74 MiB); manifest SHA-256: `54e7b58825b843acc146f57fe604fd47f70f122fd5182dd6787950fc1041f12b`. This is a GitHub artifact size, not a PostgreSQL storage estimate. No Neon writes were made.

## BP-04 — property facilities management and operational services (SW-PROPERTY-FACILITIES-OPERATIONS-V1)

The deterministic generator `runtime/property_facilities_operations_generator.py` produces `data/property/saltwater-property-facilities-operations-v1.json`. The opening operating model covers all 420 property sites, 384 buildings and 1,327 premises. It defines 6,720 property-level facilities framework contracts, 6,720 service zones and target service-level agreements, and 13,243 planned service schedules. Service domains include cleaning, general/recycling/organic and specialist waste, pest management, grounds, water hygiene, fire systems, lifts and vertical transport, HVAC/air quality, security systems, energy management, drainage/flood readiness, roofs/facades and port/cargo specialist operations. Premises and building schedules are linked to canonical property IDs; specialist providers are framework-calloff arrangements where applicable.

The service-failure rules cover missed routine work, critical plant/life-safety failures, waste overflow or misclassification, flood/drainage obstruction and repeated supplier failure. Schedules and SLA values are opening targets, not measured performance. Service requests, completed visits and supplier-performance actuals remain empty until gameplay creates them. No staff/person records, waste tonnage, invoices, payments or financial postings are fabricated; BP-34 remains the sole financial posting authority.

Six regression tests passed in [workflow 45607314182](https://github.com/Joshuaogri/saltwater/actions/runs/45607314182). The compact dataset is 7,150,576 bytes (about 6.82 MiB); manifest SHA-256: `f324312f2764c5dac491ef47235b5e1acc976f9ed0ed5cf35452461f2fe95ba3`. This is a GitHub artifact size, not a PostgreSQL storage estimate. No Neon writes were made.

**Unit-count reconciliation completed:** the 62,585 figure was caused by a duplicate nested premises loop in the development-control generator, which emitted each unit's compliance row repeatedly for every premises in its building. The generator now emits one row per actual unit identity. The corrected property-world, tenure occupancy, utility submeter and development-control registers each resolve to the same 15,199 unit IDs; the facilities-operations dataset now verifies identity-set equality and reports `reconciled`. No units were added or removed to force a count match.


## BP-04 — unit identity reconciliation correction (SW-PROPERTY-UNIT-RECONCILIATION-001)

An integrity review traced the apparent 47,386-unit excess to a duplicate nested premises loop in `runtime/property_development_control_generator.py`. Unit compliance had been emitted repeatedly for every premises in the same building. The generator was corrected to emit one record for each unit under its actual premises, and regression tests now assert both one-to-one count equality and uniqueness of unit IDs. The corrected development-control dataset contains **15,199 unit-use compliance records for 15,199 canonical unit identities**. Seven regression tests passed in [workflow 45608515021](https://github.com/Joshuaogri/saltwater/actions/runs/45608515021). Corrected output size: 4,688,872 bytes; manifest SHA-256: `3c83da9b66389a451fb1997ee0801876305cc25c046bc621cd2eb0b5cb6814fe`. Dataset commit: `a722aa7eae9abd5ee3fbda5f886d738fda8f566a`.

The facilities-operations generator now reads the corrected development-control dataset and compares the actual unit-ID sets across property world, tenure, utility submeters and development control. All four contain the same **15,199** unit IDs and the result is **reconciled**. Six regression tests passed in [workflow 45608676475](https://github.com/Joshuaogri/saltwater/actions/runs/45608676475). Updated facilities dataset size: 7,150,790 bytes (~6.82 MiB); manifest SHA-256: `dd66d415612d66be74662b00d6ecfd2fcd5533b4061c8a18b63f9a520e43d2ca`. Dataset commit: `9a1e949808345fe856a581f968dfa2e985bcceda`. Neither dataset update involved a Neon production write.

## SW-GLOBAL-ESTATE-CAPACITY-AUDIT-001 — global-city estate scale review

The first vertical-intensification phase is now fully regenerated, regression-tested and persisted as one consistent property/business snapshot on `main`. Sequential rebuild workflow: [45611785956](https://github.com/Joshuaogri/saltwater/actions/runs/45611785956), completed successfully. Snapshot commit: `ed0b77e`.

The deterministic district-specific `GLOBAL-ESTATE-VERTICAL-V1` profiles create commercial towers up to 58 storeys, with distinct financial, civic, university and harbour skylines. Industrial, freight, port-yard and utility assets retain appropriately lower-rise forms.

**Verified regenerated estate totals**
- 420 property sites; 384 buildings; 6,954 premises; 80,965 canonical units.
- 12,430,234.506 m² gross floor area; maximum height 58 storeys; mean building height 18.109 storeys.
- 265 buildings have at least 10 storeys; 146 have at least 20 storeys.
- 10,000 businesses and 10,000 establishments.
- 163,610 utility meters; 6,815 equipment assets; 3,054 building systems.
- 90,223 access-control zones; 804 canonical access points and 804 constructed access routes.
- Facilities schedules and service zones have been regenerated against the same canonical unit set.

Unit identity reconciliation is exact across the property world, tenure occupancy, utility submeters, development-control use records and facilities operations: **80,965 unique unit IDs in each register, with no missing or extra IDs**. All sequential rebuild test groups passed, including the final insurance, facilities and estate-capacity audit regression suites.

The uncapped population policy is unchanged. No residents, workers, employees, police personnel or other person records were created. No Neon production writes were made.

**Next physical-estate phase:** replace the single-building-per-property limitation with multi-building campuses and specialist megasites. This includes international port and bonded-logistics terminals, intermodal freight/passenger complexes, export-manufacturing estates, financial/corporate headquarters campuses and major international institutions. Every additional building must receive unique building, premises, unit and access identifiers, site-contained geometry, a connected constructed entrance/route and fully regenerated downstream property records. Existing site-only entrances and no-frontage access solutions must be preserved. The one-contiguous-city-state canon remains binding; population admission is uncapped under SW-CANON-003.

## SW-PROPERTY-ESTATE-V2 — expanded campus estate and regenerated property stack

**Verified and persisted on `main` on 2026-11-25.** This section supersedes all earlier property-estate counts and dataset-size statements above where they describe the pre-campus or single-building estate. The sequential full-stack rebuild and all 13 validation stages passed in [workflow run 45623907617](https://github.com/Joshuaogri/saltwater/actions/runs/45623907617). All dependent registers were regenerated in dependency order, compressed, and persisted together in one consistent snapshot.

### Canonical expanded physical estate

- 420 property sites.
- 1,474 buildings across multi-building campuses and specialist sites.
- 27,730 premises.
- 180,733 canonical units.
- 110,920 named rooms.
- 2,984 building/site access points and constructed access routes.
- 36 sites without buildings retain site-level entrances and maintenance paths.
- Existing shared access spurs continue to resolve the four original frontage-deficient cases.
- No resident, worker, employee, police-personnel or other person records were generated. The distinct-person population remains uncapped.

### Regenerated dependent registers

The same expanded estate was used to regenerate business registry and weekly operations, ownership and occupancy, utility connections/meters/building systems/equipment, maintenance and defects, security and access control, condition/valuation/insurance/tax, development and lawful use, title/lifecycle/transactions, rights/boundary evidence, insurance exposure/claims controls, facilities operations, and the global estate-capacity audit. All 13 workflow validation stages passed, including exact canonical unit-identity reconciliation across the property world, tenure, utility submeters, development-control and facilities records.

### Compressed source inventory

All 14 property/business datasets are stored as deterministic gzip snapshots under `data/property/` and `data/business/`. Their combined GitHub blob size is **23,023,562 bytes (21.96 MiB)**. No uncompressed `.json` dataset files remain in those two folders. The canonical property-world snapshot is 8,924,278 bytes compressed; the building-services snapshot is 4,284,913 bytes compressed. These are source-repository compressed sizes, **not** PostgreSQL storage estimates.

The full-stack workflow restores compressed inputs, rebuilds and validates the complete dependency stack, compresses every output and commits the consistent snapshot to `main`. No Neon production seed/import/upload or population write occurred. Before any proposed Neon import, the compact package must be prepared and benchmarked, the live PostgreSQL baseline remeasured, and projected database growth reported for explicit approval.

## Canonical property-stack import preparation

The expanded 14-dataset property/business stack is persisted and validated on `main`. The next database phase is governed by [BP04 canonical property-stack import and disposable benchmark plan](docs/implementation/BP04-canonical-property-stack-import-plan.md). Existing BP04-01/BP04-02 schema proposals and the BP04-03 Stage E importer are disposable-only candidate assets, not the canonical property-world importer. The production property schema and lossless relational import pipeline must be built and benchmarked in isolated PostgreSQL 16 first. The live Neon database remains unchanged; no property seed rows or production property tables have been written.

### BP04 canonical property relational schema — phase 1

The first typed relational import model is now committed on `main` for isolated PostgreSQL 16 validation. Candidate SQL: `db/proposals/0012_bp04_canonical_property_stack.sql`. The mapping and integrity contract is documented in [BP04 canonical property relational mapping](docs/implementation/BP04-canonical-property-relational-mapping.md). It establishes stable source-ID primary keys and typed property, building, premises, unit, access, room/component, ownership, business, establishment and occupancy tables, with explicit foreign keys, provenance and a deterministic import-release ledger. Original source objects are retained per typed row for lossless round-trip verification; this is not a single opaque JSONB store.

This is a disposable-only schema proposal. It has not been applied to Neon. The deterministic importer, full phase-2 register coverage and PostgreSQL 16 benchmark are the next implementation tasks. No production schema or data writes have occurred.

The phase-1 schema now has a dedicated disposable PostgreSQL 16 acceptance workflow (`.github/workflows/bp04-property-schema-disposable.yml`) and SQL contract checks (`tests/pkg001/bp04_property_schema_acceptance.sql`). The workflow applies only the candidate proposal to an ephemeral CI database, verifies the 19-table inventory, deferred cyclic reference, current-unit uniqueness and release ledger, and records disposable schema size. It has not been run against Neon.

### BP04 phase-1 importer implemented

A deterministic, compressed-columnar importer is now available at `runtime/bp04_property_stack_importer.py`. It reads the canonical property-world, business-registry and tenure snapshots directly from their gzip files, verifies dataset identities and package digests, preserves each complete source row in JSONB alongside typed columns, uses stable source IDs, records an import-release manifest, and imports within one transaction with deferred FK checks. It refuses to connect to any database other than the disposable `saltwater_test` database. The dedicated PostgreSQL 16 workflow now applies the candidate schema, imports the package, repeats the import for row-count/idempotency checks, and reports database/table storage. CI run: [BP04 schema and import](https://github.com/Joshuaogri/saltwater/actions/runs/45628722456). This has no connection to production Neon.

### BP04 compressed-archive import benchmark — passed

The phase-1 schema was optimized after the first disposable benchmark showed that duplicating every complete source row as per-row JSONB inflated the database to 453.5 MiB. The storage-efficient proposal is now `db/proposals/0013_bp04_compressed_source_archive.sql`: complete original datasets are retained once as their original gzip byte streams in `source_dataset_archive`, while the typed relational tables retain stable source IDs and mapped operational columns. The importer is `runtime/bp04_property_stack_importer.py`.

The PostgreSQL 16 disposable workflow passed using this design: [BP04 compressed archive benchmark](https://github.com/Joshuaogri/saltwater/actions/runs/45630476765). It imported and reconciled **402,658 records across 17 typed tables**, covering 420 property sites, 1,474 buildings, 27,730 premises, 180,733 units, 110,920 rooms, 2,984 access points/routes, 10,000 businesses, 10,000 establishments, 10,000 business-unit links, 12,500 occupancy agreements and 10,000 occupancies. Cross-reference violations: **0**.

The three compressed source archives total **10,934,275 bytes (10.43 MiB)**; their uncompressed JSON totals **196,604,988 bytes (187.45 MiB)**. The measured disposable PostgreSQL database is **135,257,111 bytes (128.99 MiB)**, including typed rows, indexes and the compressed source archives. Re-importing the same release left database size unchanged (**135,257,111 bytes before and after**) and all row-count checks passed. This is a **71.6% reduction** against the initial row-level-JSONB design.

This remains a partial import benchmark: only property world, business registry and property tenure are included. The other dependent property registers still need typed mappings and a complete combined benchmark. The 128.99 MiB figure is not a final Neon projection. **No production Neon schema or data writes have occurred.**


## BP04 — complete compressed property-source inventory

The read-only source inventory is implemented in `runtime/bp04_source_inventory.py`, with regression tests in `tests/pkg001/test_bp04_source_inventory.py` and CI workflow `.github/workflows/bp04-source-inventory.yml`. Successful inventory run: [45633081533](https://github.com/Joshuaogri/saltwater/actions/runs/45633081533).

- 14 compressed property/business source datasets.
- 105 columnar collections.
- 1,950,947 source records.
- 23,023,562 compressed bytes (21.96 MiB).
- 559,420,873 uncompressed bytes (533.5 MiB).
- Every collection was checked for valid columnar structure and row-width consistency; inventory records column names, row counts, candidate identity columns, compressed/uncompressed sizes and SHA-256 source digests.
- Canonical dataset IDs are read from source metadata rather than inferred from filenames.
- This is source-package inventory only. It is not a relational import, Neon storage estimate or production upload. The phase-one PostgreSQL benchmark remains limited to the three mapped datasets; typed mapping and full disposable benchmarking of the remaining registers are next.


## BP04 — building services and utilities relational phase 2

The candidate schema `db/proposals/0014_bp04_building_services_utilities.sql` and importer mappings now cover all eight collections in the compressed building-services source: **426,399 records** across building systems, utility connections, utility provider profiles, utility accounts, meters, equipment assets, system inspections and business utility responsibilities. The importer preserves the original gzip dataset once in the source archive and writes typed operational columns with stable source IDs and explicit links to canonical property, building, unit, organisation, business and occupancy records.

The disposable PostgreSQL 16 workflow applies proposals 0013 and 0014 in order and validates the 28-table schema. Successful end-to-end benchmark: [BP04 phase-2 run 45636655387](https://github.com/Joshuaogri/saltwater/actions/runs/45636655387). It imported the complete four-dataset property/business/tenure package plus all eight building-services collections, including 426,399 building-services source records. The resulting database contains **362,093,591 bytes (345.37 MiB)** across typed records, indexes and four compressed source archives. The repeat import passed: **362,093,591 bytes before and after**, with all row counts unchanged and **zero cross-reference violations**. The importer explicitly normalizes source boolean flags encoded as 0/1 and adds the four utility-provider organisations to the canonical organisation register before inserting their provider profiles.

The 4 compressed archives total **15,219,188 bytes (14.51 MiB)**; the phase-2 building-services archive contributes 4,284,913 bytes. The database figure is a measured disposable PostgreSQL result for the four mapped datasets only, not a final full-estate or Neon projection. Phase 2 is accepted; maintenance, security, valuation, development, lifecycle, rights, insurance and facilities registers still need typed mappings and inclusion in the complete benchmark. This remains disposable-only. No Neon production schema or data writes have occurred.


## BP04 — property maintenance and repairs relational phase 3

Candidate schema `db/proposals/0015_bp04_property_maintenance_repairs.sql` adds 13 typed tables for maintenance contractor profiles, building maintenance plans and cycles, site/system inspections, equipment defects, work requests, work orders and lines, material issues, maintenance events, warranties, replacement forecasts and emergency maintenance procedures. The deterministic importer maps the complete `SW-PROPERTY-MAINTENANCE-V1` source and extends the canonical organisation register with its maintenance contractors. Relationships point to the canonical property/building/system/equipment records and maintenance work-order lineage; no person or financial-posting records are introduced.

The disposable PostgreSQL 16 workflow applies all three schema proposals and validates the 41-table inventory. The first attempt exposed colliding inspection identifiers caused by truncating long slugs; the generator now appends a SHA-256 suffix to long identifiers and a new regression test checks all 13 register ID sets. The maintenance build and uniqueness tests passed, and the regenerated gzip archive is 2,536,846 bytes (about 2.42 MiB).

The complete phase-3 disposable benchmark passed: [BP04 phase-3 run 45639343963](https://github.com/Joshuaogri/saltwater/actions/runs/45639343963). The five-source package now loads **947,720 typed domain records across 38 domain tables**, plus the three import/archive ledger tables (41 tables total). Maintenance records include 12,194 inspections, 13,139 defects and work requests, 8,888 work orders, 8,888 work-order lines, 8,888 material issues and events, 26,341 equipment warranties, 16,846 replacement forecasts, 1,474 building emergency procedures and 11 maintenance contractors. Cross-reference violations: **0**.

Measured disposable PostgreSQL size is **420,174,871 bytes (400.71 MiB)**, including typed rows, indexes and five compressed source archives. Those archives total **17,756,034 bytes (16.93 MiB)**; their uncompressed source JSON totals **368,978,617 bytes (351.86 MiB)**. Repeat import passed with **420,174,871 bytes before and after**, and all table counts remained unchanged. This is still a partial import: security/access, valuation/tax, development control, lifecycle, rights/boundaries, insurance/claims and facilities operations remain to be mapped and included before the final full-estate benchmark. Neon production remains unchanged.


## BP04 — property security and access-control relational phase 4

Candidate schema `db/proposals/0016_bp04_property_security_access.sql` adds 12 typed tables for doors/gates, locks, key cylinders and physical keys, electronic security devices, hierarchical access zones, business occupancy access groups, permission sets and normalized permission-to-zone grants, organisation access assignments, key cabinets and access policies. The importer maps the source permissions array into explicit grant rows and retains the compressed source archive once. Database constraints prevent person-bound physical-key issuance and person membership in access groups; credentials remain organisation/group-level until runtime simulation assigns people.

The security generator now uses collision-resistant identifiers for long source IDs, and regression coverage checks uniqueness across all security registers. Its build workflow restores canonical gzip inputs and persists a compressed output (3,025,865 bytes; 2.89 MiB). The first schema acceptance run exposed auto-generated constraint-name assumptions; the person-credential exclusion checks now use explicit stable constraint names.

The complete 53-table disposable PostgreSQL 16 benchmark passed: [BP04 phase-4 run 45640703939](https://github.com/Joshuaogri/saltwater/actions/runs/45640703939). It loaded **1,232,690 typed domain records across 50 domain tables**, plus the three import/archive ledger tables, with **zero cross-reference violations**. Security records include 217,307 access zones, 20,000 permission-to-zone grants, 10,000 business access groups, 10,000 permission sets, 10,000 organisation assignments, 2,984 doors, 2,984 locks, 4,572 physical keys, 1,524 key cylinders, 721 electronic devices, 420 key cabinets and 4,458 access policies. Database constraints enforce empty person membership in access groups and prevent person-bound physical-key assignment.

Measured disposable PostgreSQL size is **532,839,447 bytes (508.16 MiB)**, including typed rows, indexes and six compressed source archives totalling **20,781,899 bytes (19.82 MiB)**. Their uncompressed source JSON totals **430,913,963 bytes (410.95 MiB)**. Repeat import passed with **532,839,447 bytes before and after**, and all row counts remained unchanged. This is still a partial import: valuation/tax, development control, lifecycle, rights/boundaries, insurance/claims and facilities operations remain to be mapped and included before the final full-estate benchmark. Neon production remains unchanged.


## BP04 — property valuation, insurance exposure and taxation relational phase 5

Candidate schema `db/proposals/0017_bp04_property_valuation_tax.sql` adds 12 typed tables for site/building condition, land and improvement valuation, whole-property and premises valuations, insurer profiles, insurance policies and coverage, property risk, annual tax assessments, exemption reviews and tax rules. The importer adds five fictional insurers to the shared organisation register and preserves typed SWC values and explicit valuation/policy/property/owner/manager links. Assessments remain assessed-not-billed; no premiums, claims, invoices, tax bills, payments or financial postings are created.

The valuation generator now uses collision-resistant long identifiers, with uniqueness regression checks across all 12 source collections. Its build workflow restores five compressed canonical dependencies and persists only a compressed dataset. The complete seven-source, 65-table disposable PostgreSQL 16 benchmark passed: [BP04 phase-5 run 45641900441](https://github.com/Joshuaogri/saltwater/actions/runs/45641900441). Valuation/tax records include 1,894 condition assessments, 420 land valuations, 1,474 improvement valuations, 1,894 asset valuations, 27,730 premises valuations, 420 insurance policies, 1,260 coverage records, 420 risk profiles, 420 annual tax assessments, 420 exemption reviews, one tax rule and five insurer profiles. The combined database measured **546,020,375 bytes (520.73 MiB)** with **zero cross-reference violations**. Repeat import passed with **546,020,375 bytes before and after**, and all row counts remained unchanged. Seven mapped gzip sources total **21,190,376 bytes (20.21 MiB)**; their uncompressed source JSON totals **437,861,928 bytes (417.58 MiB)**. This remains a partial import: development control, lifecycle transactions, rights/boundaries, insurance claims and facilities operations still require mapping and inclusion in the final benchmark. Neon production remains unchanged.


## BP04 canonical property stack — source archive, corrected mapping ledger and business operations

The full disposable PostgreSQL 16 workflow [45646271478](https://github.com/Joshuaogri/saltwater/actions/runs/45646271478) passed on main commit `f9e18f63dff763134073050e3409432f82bd5c79`. The workflow applied proposals 0013–0019, passed source-identity unit tests, passed 68-table schema acceptance, imported all 14 gzip sources, passed the post-import ledger/business-schedule acceptance, and passed repeat-import storage/idempotency checks.

A correction was made after reviewing Phase 6's first mapping ledger: its collection keys used some relational target names rather than the original source collection names. The importer now retains each source collection identity directly while expanding columnar records. The corrected ledger reconciles all 105 source collections and 1,950,947 source records. **63 source collections (1,337,925 rows) are typed-mapped; 42 collections (613,022 rows) remain archive-only.** Six datasets are fully mapped, two are partially mapped (property world and tenure), and six are archive-only. All 14 source gzip datasets are retained losslessly regardless of mapping status.

| Measure | Verified result |
|---|---:|
| Source datasets archived | 14 / 14 |
| Source collections reconciled | 105 |
| Total source records | 1,950,947 |
| Typed-mapped source collections / rows | 63 / 1,337,925 |
| Archive-only source collections / rows | 42 / 613,022 |
| Compressed package | 23,023,562 bytes (21.96 MiB) |
| Uncompressed source JSON | 559,420,873 bytes (533.50 MiB) |
| Compressed source archive relation | 23,797,760 bytes |
| Typed relational schema | 68 tables |
| Business daily schedules | 70,000 |
| Business weekly profiles | 10,000 |
| Disposable PostgreSQL database | 577,395,735 bytes (550.65 MiB) |
| Cross-reference violations | 0 |
| Database size after repeat import | 577,395,735 bytes (unchanged) |
| Repeat-import row mutations | 0 |

The business schedule layer records each business's seven-day customer opening status, opening/closing times, service window, shift pattern, delivery window and emergency contact route. It is useful for time-aware dispatch, call-for-service context and scene access; it creates no employee, customer or resident person records. The repeat import produced zero inserts, updates or deletes. Largest measured relations include meter (195,067,904 bytes), access_zone (83,640,320), unit_space (58,318,848), business_daily_schedule (25,821,184), premises_room (23,887,872) and source_dataset_archive (23,797,760).

The remaining archive-only sources are the existing development-control, facilities, insurance-claims, lifecycle/transactions, rights/boundaries and global-estate-audit datasets. Next, map only gameplay-relevant content: lawful-use and development restrictions where useful to investigations/scene access; title/lifecycle and rights evidence where relevant to disputes or property crime; and insurance claim/loss workflows for relevant incidents. Keep the global estate audit as evidence, and avoid expanding facilities-management systems without a direct police-gameplay need.

This is disposable benchmark evidence only. No production Neon schema, seed, import or upload was performed.


### BP04 phase 9 — title, transaction and lifecycle mapping (validation in progress)

Candidate migration `db/proposals/0021_bp04_property_title_lifecycle.sql` adds nine typed tables for the title register, property-interest index, title instruments, transaction index, property/building/premises lifecycle, encumbrance status and runtime lifecycle-action rules. The importer maps all nine source collections from `SW-PROPERTY-LIFECYCLE-TRANSACTIONS-V1` while keeping `SW-PROPERTY-TENURE-V1` authoritative for ownership-event facts. The mapping covers 31,956 source rows: 420 title records, 420 interest records, 531 title instruments, 531 transaction indexes, 420 property registration events, 1,474 building baselines, 27,730 premises baselines, 420 encumbrance registers and 10 action rules.

The first disposable import correctly exposed truncated-ID collisions in the generated premises lifecycle IDs (only 9,461 of 27,730 rows could be inserted). The generator now uses full-source SHA-256-derived identifiers for title, interest, property, building, premises and encumbrance IDs. Its dedicated build and regression workflow [45653180837](https://github.com/Joshuaogri/saltwater/actions/runs/45653180837) passed: **9 tests**, including uniqueness checks across all generated lifecycle ID collections. It regenerated the 27,730 premises and 1,474 building baseline rows without collisions. The full dependent property-stack rebuild [45653180817](https://github.com/Joshuaogri/saltwater/actions/runs/45653180817) completed successfully on main (rebuild commit `85dc08d`). It regenerated the 27,730 premises lifecycle rows with unique identifiers and regenerated the dependent rights/boundary dataset. The rights generator reports 420 property-rights schedules, 12,500 contractual-right indexes, 420 boundary-evidence records, 2,984 physical-access evidence records and 1,680 utility-wayleave requirement records. The 92-table phase-10 disposable import benchmark is running against this rebuilt snapshot. No production Neon writes have occurred.


### BP04 phase 10 — property rights, boundary and access evidence

Added seven typed relational tables and mapped all seven collections from `SW-PROPERTY-RIGHTS-AND-BOUNDARIES-V1`: 420 property-rights schedules, 12,500 contractual-right indexes, 420 boundary-evidence records, 2,984 physical-access evidence records, 1,680 utility-wayleave requirement records, zero registered instruments, and nine future instrument templates (**18,013 source rows**). Contractual rights link to existing tenure agreements; access points/routes remain physical evidence, not inferred legal rights; parcel geometry remains non-survey-grade evidence. Migration: `db/proposals/0022_bp04_property_rights_boundaries.sql`. The disposable import acceptance now checks all seven collections and their principal relationships. No Neon production writes.

### BP04 phases 1–10 — complete disposable import benchmark

The full 14-source package was imported into disposable PostgreSQL 16 using the 92-table schema. Benchmark workflow [45656098435](https://github.com/Joshuaogri/saltwater/actions/runs/45656098435) completed successfully:
- Compressed source package: **29,434,820 bytes (28.07 MiB)**; uncompressed source total: **558,602,287 bytes (532.72 MiB)**.
- Source inventory: **14 datasets, 105 collections and 1,950,923 source records**.
- Mapping: **8 fully mapped datasets, 3 partially mapped, 3 archive-only**; 86 collections mapped and 19 retained archive-only; **1,422,202 rows mapped**.
- Cross-reference violations: **0**.
- Disposable database size after import: **627,792,919 bytes (598.71 MiB)**.
- Repeat import: database size remained **627,792,919 bytes**; **0 inserts, updates or deletes**. Idempotency passed.
- Live Neon baseline (read-only measurement): **9,306,112 bytes (8.875 MiB)**. Estimated incremental storage for this package is approximately **618,486,807 bytes (589.83 MiB)**, giving an estimated post-import total near **627.8 MB (598.71 MiB)**. This is a PostgreSQL 16 benchmark estimate, not a production Neon measurement.
- No production Neon schema or data writes have been made.

The 19 archive-only collections remain losslessly retained in their compressed source datasets; they are not fabricated into gameplay records. The mapped collections provide typed relational access for the core property, business, tenure, operating-hours, building-services, maintenance, security, lawful-use, title/lifecycle, rights and access relationships.


### BP05 — Saltwater Police Service architecture

Implemented the initial fictional police organisation on `main` in `db/proposals/0023_bp05_police_architecture.sql`. The Saltwater Police Service now has **48 canonical components**: one department, four command portfolios, 12 divisions and 31 operational/support units. The structure includes nine substantive ranks (Recruit remains a service standing, not a rank), 24 position definitions and an **authorised establishment of 500 vacant posts** distributed across the service. All 47 parent reporting relationships are recorded. The seed creates no personnel or person records; those are generated and linked in the personnel stage, preserving uncapped population accounting and avoiding fictitious filled posts.

Full Python and disposable PostgreSQL regression [PKG-001 workflow run 45658350599](https://github.com/Joshuaogri/saltwater/actions/runs/45658350599) passed. It verified component hierarchy, rank/position separation, 500-post count, initial vacancy status, append-only post authorisation history and zero personnel created by the structure seed.


### BP06 — personnel service records (first increment)

Added `db/proposals/0024_bp06_personnel_service_records.sql` and a PostgreSQL-backed dossier model for service engagements, immutable service events, service-number history and effective-dated supervision. Every personnel appointment now creates its service engagement and history in the same transaction. Recruit appointments additionally require an active established supervisor and create the formal supervision link; established personnel do not need a recruit-supervisor relationship. The schema preserves canonical BP-03 person identity and does not create duplicate people, ranks or post occupancy.

The dedicated BP06 acceptance and complete PKG-001 disposable regression [run 45659232002](https://github.com/Joshuaogri/saltwater/actions/runs/45659232002) passed, including historical 10,000-person boundary/concurrency, backup/restore and runtime checks; the former cap result is superseded. It verifies dossier/event/service-number completeness, living population linkage, recruit supervision and no automatic filling of the 500 vacant posts.

## Current implementation update — 2026-11-25

This dated update supersedes earlier status statements above where they describe the runtime, police architecture or property stack as not yet implemented.

- **Property stack:** BP04 phases 1–10 are implemented as disposable-only PostgreSQL proposals and imported successfully into a 92-table PostgreSQL 16 benchmark. The package contains 14 compressed datasets, 105 source collections and 1,950,923 source records. 1,422,202 rows are mapped to typed tables; the remaining 19 collections are preserved losslessly in compressed source archives. The package is 29,434,820 compressed bytes (28.07 MiB); the benchmark database is 627,792,919 bytes (598.71 MiB). Cross-reference violations: zero. Repeat import produced zero mutations and no database-size change. Evidence: [BP04 92-table benchmark](https://github.com/Joshuaogri/saltwater/actions/runs/45656098435).
- **Police architecture (BP05):** the disposable proposal defines 48 organisational components, nine substantive ranks, 24 position definitions and 500 authorised posts, initially vacant. The hierarchy and establishment acceptance passed. No officers were fabricated or appointed by the architecture seed.
- **Personnel service records (BP06):** the disposable proposal now creates a personnel dossier, service engagement, immutable appointment event and service-number history when personnel are appointed. Recruit supervision is required only for recruits; established direct-entry supervisors do not need a recruit supervisor of their own. BP06 acceptance passed in the current disposable workflow.
- **Population/runtime:** the disposable regression suite filled a historical fixture to the former 10,000 boundary and verified the then-current final-slot rejection rule. This result is superseded by SW-CANON-003; current policy admits valid people above 10,000. Backup/restore reproduced 10,000 people, population states, histories, events and name-registry records exactly. The checkpoint validator explicitly leaves business-minimum, player-absence-freeze and permission/hidden-truth gates unexecuted; these are not claimed as passed.
- **Production boundary:** all of the above database work is disposable PostgreSQL validation. No BP04 property import or BP05/BP06 schema proposal has been applied to production Neon. The live Neon baseline remains a separate read-only measurement. No production seed data has been written.
- **Execution approach:** fictional canon, NPCs, organisations and gameplay systems are developed directly on GitHub `main` using established engineering and simulation standards. Routine fictional work does not require repeated user approval. Production Neon writes remain separate from fictional design and disposable testing.


### BP07 — career history foundation

Added `db/proposals/0025_bp07_career_rank_and_post_history.sql`: append-only career episode events, separate rank assignments and authorised post appointments, current-rank/current-post projections, and registered career event types. Opening a career episode now records its event automatically. Rank and post assignments remain separate, and a recruit receives neither a substantive rank nor an occupied post automatically. The BP07 career-history acceptance and full PKG-001 disposable regression [run 45660272493](https://github.com/Joshuaogri/saltwater/actions/runs/45660272493) passed, including population-accounting, concurrency, backup/restore and runtime checks.


### BP08 — unit catalogue and deployment readiness foundation

Added `db/proposals/0026_bp08_unit_deployment.sql`. All **31 operational/support units** now have canonical profiles, mandate boundaries, capability codes, crew thresholds and dispatchability classification. Their establishment view reconciles **480 unit posts**, all currently vacant. Unit membership is linked automatically to a BP07 post appointment in a unit; deployment and status histories are append-only. With no staffed memberships or verified status/resource records, all units correctly remain unavailable and none is dispatch-eligible. The schema deliberately does not fabricate crews, deployments, vehicles or radio readiness.

BP08 disposable acceptance passed in [PKG-001 run 45661335150](https://github.com/Joshuaogri/saltwater/actions/runs/45661335150); the complete regression is continuing through the population-accounting and backup/restore tests. BP09 resource readiness is the next dependency before real dispatch eligibility.


## BP04 — production release packaging

The BP04 schema has been promoted from disposable-only proposals into the ordered production migration sequence `db/migrations/0003`–`0012`. The original proposal files remain for design provenance. The 92-table disposable benchmark workflow now applies the production migration copies. The canonical importer defaults to `saltwater_test`; writes to the production database name `neondb` require the explicit `--allow-production` flag. The migration ledger read-only verifier can report pending migrations without treating an un-deployed release as schema drift.

The accepted benchmark package contains 14 compressed datasets, 105 collections and 1,950,923 source records; 1,422,202 typed-mapped rows across 92 tables; 19 archive-only collections; three partially mapped collections; zero cross-reference violations; 29,434,820 compressed bytes; and a 627,792,919-byte (598.71 MiB) disposable PostgreSQL footprint. Repeat import was storage-stable. Benchmark package SHA-256: `54090f74332c1d0fedb09b48ad1fd669b9d62c593c9a5c253e979cbafaf4a3be`.

**Production deployment remains pending.** The current release commit must pass a fresh disposable benchmark, then production preflight must confirm the latest source/package digest, backup/restore point, migration ledger, live schema fingerprint, storage headroom and before/after measurements. The latest read-only Neon baseline on 2026-11-25 is 9,306,112 bytes; five user tables exist and no `sw_property` tables are present. No BP04 production writes have occurred. See [BP04 production release runbook](docs/operations/BP04-production-release-runbook.md).


### BP09 — police resource inventory and readiness

Added `db/proposals/0027_bp09_police_resource_readiness.sql`: 15 resource models, **527 individually tagged assets**, 50 fleet vehicles, 500 initial unit-pool allocations and 27 unallocated central-store assets. Every asset has a registration-history event; each unit-pool allocation has an allocation event. Seven dispatchable units have complete minimum equipment requirements. The readiness projection now requires verified staffing, operational availability and resource sufficiency together. No unit is dispatch-eligible until it has a real roster and an available status; resource inventory alone cannot create a dispatchable unit.

BP09 disposable acceptance passed in [PKG-001 run 45663358864](https://github.com/Joshuaogri/saltwater/actions/runs/45663358864). Full regression is completing historical population-boundary and backup/restore checks. Next is to connect the communications/CAD and incident workflow, then field response, using only units that become genuinely ready.


The current production-release workflow is manual-only: `.github/workflows/neon-production-migrations.yml`. It requires the exact confirmation `APPLY_BP04_TO_NEON`, a pre-release Neon restore-point reference, the pinned source package digest and the production database name `neondb`; no push can trigger it. The final combined migration-runner/import benchmark passed on PostgreSQL 16 and 18 in [run 45664193870](https://github.com/Joshuaogri/saltwater/actions/runs/45664193870). Full disposable database sizes were 628,120,599 bytes (PostgreSQL 16) and 628,569,791 bytes (PostgreSQL 18); repeat imports left both unchanged. Using the PostgreSQL 18 result, expected incremental Neon database growth from the 9,306,112-byte live baseline is approximately 619,263,679 bytes (619.26 MB / 590.58 MiB), with a projected total near 628.57 MB (599.45 MiB). This remains an estimate until measured on Neon. The production workflow has not been executed; no BP04 production schema or data writes have occurred.


The 14 compressed source archives total 29,434,820 bytes (29.43 MB / 28.07 MiB); the ten production migration files total 65,681 bytes; the importer source is 68,115 bytes and executes in the GitHub runner. Combined static release files are 29,568,616 bytes (29.57 MB / 28.20 MiB). This is not the total database growth: typed rows, indexes and PostgreSQL overhead account for the much larger measured disposable footprint.


## BP04 production release checkpoint — 2026-11-25

A manual Neon restore snapshot was created on the production branch before the BP04 production release attempt:

- Neon project: `misty-breeze-20463094`; branch: `production`; database: `neondb`.
- Restore snapshot: `snap-calm-credit-bdfp5tog` (created 2026-11-25T17:37:13Z).
- Read-only PostgreSQL baseline after snapshot: **9,306,112 bytes (9.306 MB / 8.875 MiB)**; five user base tables.
- Migration ledger remains at versions **1 (foundation)** and **2 (migration_integrity)**.
- BP04 migrations **0003–0012 have not been applied**; no BP04 source datasets or typed relational records have been uploaded. Production remains unchanged by BP04.
- The validated BP04 release remains 14 compressed datasets (29,434,820 bytes; 29.43 MB) and ten migrations. The PostgreSQL 18 disposable benchmark projected approximately 619,263,679 bytes (619.26 MB / 590.58 MiB) of incremental database growth; this is not a production measurement.
- The manual production workflow has not been dispatched. The production release must remain pending until the workflow is started from `main`, its required `DATABASE_URL` secret is available, and the workflow completes all migration, import, acceptance and repeat-import checks.

No production BP04 write is claimed by this checkpoint.


## BP04 Neon production upload — result (2026-11-25)

The manual production release workflow ran on `main` at commit `8854d66180a074f0e425d45803590ffbe14dc1a9` (run [45667318478](https://github.com/Joshuaogri/saltwater/actions/runs/45667318478)). The pre-write Neon restore snapshot was verified by the workflow: `snap-calm-credit-bdfp5tog`.

**Production data deployment succeeded; the workflow ended in failure only at the strict repeat-import storage-stability assertion.**

- Migrations **0003–0012** applied successfully; Neon migration ledger now contains versions 1–12.
- All **14/14** compressed source datasets imported.
- Package digest: `54090f74332c1d0fedb09b48ad1fd669b9d62c593c9a5c253e979cbafaf4a3be`.
- Compressed source archives: **29,434,820 bytes (29.43 MB)**; uncompressed source data: **558,602,287 bytes**.
- Source ledger: **1,950,923** source records; **1,422,202** typed mapped records; **0** cross-reference violations.
- Production acceptance: schema acceptance and import acceptance both passed.
- Neon now has **92 BP04 tables** in `sw_property` and **97 user base tables** overall.
- Pre-upload database size: **9,306,112 bytes (9.31 MB)**.
- Before repeat-import test: **624,893,952 bytes (624.89 MB)**.
- After repeat-import test as measured by the workflow: **625,033,216 bytes (625.03 MB)**, an increase of **139,264 bytes (0.139 MB)** during the repeat operation. The workflow's exact-size-equality guard therefore failed; do not record the repeat-import storage-stability check as passed.
- Latest live read-only measurement after the run: **625,811,456 bytes (625.81 MB / 596.82 MiB)**. This is **616,505,344 bytes (616.51 MB)** above the original baseline.
- All 14 dataset ledger rows and all 12 migration ledger rows are present in production.

The BP04 release is present and accepted in Neon. The outstanding item is to explain the small database-size delta during the repeat import, confirm row-count idempotency independently, and adjust the workflow's storage assertion if PostgreSQL maintenance/operation-ledger writes explain the delta. Do not re-import the package merely to retry the size assertion. No rollback was performed; retain the pre-release restore snapshot.


## BP04 storage architecture update — compressed archive only (2026-11-25)

The earlier BP04 Neon import was rolled back to its pre-release restore point at the user's request. Production is currently restored to **9,306,112 bytes (9.31 MB)**, with five original user tables, migration versions 1–2, and no BP04 schema or data. The restored production branch is `br-still-cloud-bdvaw8u4`.

The prior typed-row design stored the 14 compressed source files (29.43 MB) and also expanded 1,422,202 mapped source records into 92 relational tables. That previous representation measured approximately 616.51 MB of incremental Neon database growth. It is superseded for production use.

**Selected model:** store the 14 original gzip datasets exactly once in `sw_property.source_dataset_archive`, preserve release/dataset/collection provenance and exact source counts, and do not permanently materialise the 1.42 million typed rows. The dataset is decompressed and expanded in application memory only when requested through `runtime/bp04_archive_reader.py`; SHA-256 is verified before use. The original compressed archive remains the lossless source of truth. Domain tables remain empty for static BP04 source data; only genuinely changing game state should be stored as transactional records.

The disposable PostgreSQL workflow and manual-only Neon release workflow now select `--archive-only` and the new archive-only acceptance checks. The target is storage close to the 29.43 MB compressed package plus PostgreSQL metadata, TOAST and provenance overhead. The actual archive-only database size is **not yet measured**; do not reuse the former 628 MB typed-row benchmark as the new estimate. No Neon production write has been made as part of this change. The manual Neon workflow still requires fresh explicit user authorisation and a restore point.


## Verified archive-only storage benchmark — PostgreSQL 16 and 18 (2026-11-25)

The archive-only release workflow passed on both PostgreSQL 16 and PostgreSQL 18 in GitHub Actions run [45672135316](https://github.com/Joshuaogri/saltwater/actions/runs/45672135316), commit `a1836b83df980824a5291d7ed67b89cba5c624e9`.

| Measure | PostgreSQL 16 | PostgreSQL 18 (closest Neon benchmark) |
|---|---:|---:|
| Full disposable database size | 40,434,711 bytes (40.43 MB) | 40,875,711 bytes (40.88 MB) |
| Baseline before BP04 import | 9,306,112 bytes | 9,306,112 bytes |
| Incremental database growth | 31,128,599 bytes (31.13 MB) | 31,569,599 bytes (31.57 MB) |
| Compressed source package | 29,434,820 bytes (29.43 MB) | 29,434,820 bytes (29.43 MB) |
| `source_dataset_archive` relation | 28,368,896 bytes | 28,368,896 bytes |
| Typed rows permanently imported | 0 | 0 |
| Repeat-import size change | 0 bytes | 0 bytes |
| Repeat-import row mutations | 0 | 0 |

The import preserved all 14 archives, 105 source collections and 1,950,923 source records. The archive-only acceptance test passed on both PostgreSQL versions, and the second import left database size unchanged. Against the previous typed-row production growth of 616,505,344 bytes, the PostgreSQL 18 archive-only benchmark reduces incremental growth by approximately **94.88%** (about 19.5 times smaller).

The 31.57 MB figure is incremental database growth in the disposable PostgreSQL 18 benchmark, not the production measurement. The later archive-only production deployment is measured separately in the latest status section at the top of this README.


**Safe default:** the importer now defaults to `compressed_archive_only` even when no storage flag is supplied. The previous expanded representation is available only through the explicit `--typed-relational` option for disposable benchmarking; the importer itself rejects typed-relational mode when the target database is `neondb`. The production workflow also explicitly passes `--archive-only`.

## BP-02 frontage exception dispositions and full acceptance audit

The five P1 BP04 address/frontage exceptions have been examined against the SW-GEO-V1 road-reserve and parcel-boundary candidate geometry. Three have a single geometric parcel-frontage candidate (North Coast Road for two parcels; South Coast Road for one), but all three sites have no candidate building, so the original source address road is preserved and no address correction is promoted. The other two have only point-contact proximity to Customs Bridge / Harbour Bridge road reserves; bridge point contact is not street frontage.

New implementation: `runtime/bp02_address_frontage_exception_resolution.py`. The consolidated, read-only BP-02 audit combines city/road geometry, all 420 parcel dossiers, address/property references, 2,948 building-boundary access candidates, connector topology and route-corridor candidate checks.

The first full audit identified 26 connector centrelines crossing other generated building footprints. The asset generator now performs a final connector reconciliation after all buildings are generated, preserving access-point locations and selecting only parent-property-contained candidate lines that do not intersect any other building footprint (including point contacts, matching the independent audit's strict intersection rule). A Shapely spatial index limits each candidate check to nearby building footprints. Where a direct line is obstructed, a visibility-graph pathfinder now searches for a multi-segment route around buffered building/water obstacles while remaining inside the parent parcel; if no path exists, the original candidate remains blocked. Independent route-corridor audit [run 45696915823](https://github.com/Joshuaogri/saltwater/actions/runs/45696915823) passed all 7 checks for 2,948 candidates: zero mapped-building intersections and zero mapped-water intersections. The consolidated full BP-02 acceptance audit [run 45696915906](https://github.com/Joshuaogri/saltwater/actions/runs/45696915906) subsequently passed all structural checks: all 420 property/address source links resolve, all 2,948 building access/connector candidates pass, and all five frontage exceptions have geometry dispositions. Its explicit result is `STRUCTURAL_PASS_OPERATIONAL_RELEASE_BLOCKED`: no canonical addresses or operational access points were promoted, and operational geography/access approval remains blocked. Independent connector-road topology audit [run 45696857582](https://github.com/Joshuaogri/saltwater/actions/runs/45696857582) also passed all 9 checks and 6 regression tests: 2,944 frontage connectors, four separate point-contact/proximity connectors and zero unlinked candidates or topology mismatches. Direct-connector feasibility audit [run 45696857695](https://github.com/Joshuaogri/saltwater/actions/runs/45696857695) passed all 7 checks: 2,926 straight-line candidates are geometrically clear and 22 remain explicitly classified as blocked direct lines; the visibility-graph detours are assessed separately by the passing route-corridor audit. The regenerated Stage E inventory [run 45697967671](https://github.com/Joshuaogri/saltwater/actions/runs/45697967671) also passed all 12 generator regressions and produced 420 properties, 1,474 buildings, 27,730 premises, 180,733 units and 2,948 each of access-point/connector candidates, plus 213,305 profiles and 1,204,450,591 bytes of uncompressed detail in a 17,789,101-byte gzip payload (~67.7:1). The manifest resolves all 100 source entity-code mappings and creates zero operational IDs, addresses or access approvals. The artifact is CI/GitHub-only; no Neon upload was made. Disposable PostgreSQL import, idempotency, storage and restore acceptance are still running. A dedicated synthetic detour regression also passed. This does not establish constructed or operational access.

Operational release remains blocked: SW-GEO-V1 is still a design baseline; canonical operational addresses and operational access-point approvals are absent. No Neon writes or property archive uploads were performed.

BP04 now exposes two constrained cross-domain location handoffs: dispatch receives only a location reference/confidence/provenance (not a duplicated address record), while investigation history requires both BP16 and BP12 grants. Both paths are independently audited and preserve BP11/BP12/BP16 ownership boundaries.

The BP12 incident location chronology now has a read-only PostgreSQL adapter using a parameterised query, with regression coverage for provenance preservation, invalid IDs and failure handling. Dispatch and investigation adapters can consume this trusted reader without creating duplicate location records.

Investigation history access is additionally bound to an authorised case reference: a trusted case-to-incident verifier must confirm the link before any BP12 history read. An unlinked incident is denied without revealing its location history.

Dispatch-originated location updates now have a BP11-to-BP12 writer handoff. The dispatcher must hold a dedicated record grant; dispatch, incident and address reads are separately authorised and audited. The BP12 writer receives CAD provenance, dispatcher authority, confidence and an idempotency key, and remains the sole owner of the incident-location event and history.
Dispatch-originated location writes additionally verify that the referenced CAD assignment is actually linked to the target incident, under a separate BP11 assignment-inspection grant. A mismatched link is rejected before BP04 address lookup or BP12 persistence.

BP11 dispatch acknowledgements and BP10 field-unit arrivals can now be mirrored into the BP12 incident operational timeline. Both paths verify their originating dispatch/deployment/activity references and enforce separate domain grants. BP12 stores only the append-only event chronology; it does not own CAD acknowledgement, deployment, unit availability or patrol task state. PostgreSQL acceptance covers idempotency and provenance for both event types.
\n\nThe BP12 operational timeline now has a read-only PostgreSQL reader and an audited officer-facing access method. It returns dispatch acknowledgements and verified field-unit arrivals in event order, validates incident identity, event type and actor/authority/source provenance, and requires the dedicated `bp12.incident.inspect.operational_timeline` grant. It does not mutate CAD, deployment or patrol state.\n

The operational chronology now has a compact read-only projection for dispatcher and incident-commander views. It presents dispatch acknowledgements and unit arrivals in canonical world-tick/event-ID order, with source, actor, authority and owning-system references. The projection accepts only rows already obtained through audited officer access; it does not grant access or write to BP11/BP08/BP10 records.


Command handover reconciliation now compares authorised BP08 deployment-assignment snapshots with BP12's incident event chronology. It identifies active assignments without arrival records, arrivals without current assignments, unit-reference mismatches, arrival/state conflicts and active assignments remaining on terminal incidents. It uses canonical BP12 incident statuses, requires snapshot provenance and world-tick context, and reports `handover_ready` only when no unresolved assignments or discrepancies remain. The reconciliation is read-only; callers must obtain each source snapshot through its owning system's authorised reader.


`BP04IncidentLocationResolver.build_authorised_command_handover` now orchestrates the command handover using separate audited permissions for incident inspection, BP08 deployment-assignment inspection and BP12 operational chronology. It calls trusted owner readers only after the corresponding grants pass, then applies the read-only reconciliation. The dispatcher/incident-commander projection cannot independently grant access or bypass owner-system authorisation.


A command-handover record projection now brings together the incident reconciliation, outgoing and incoming commanders, commander decisions and rationales, outstanding actions with named owners, responsibility transfers, and handover acknowledgements. It validates identity, authority/source provenance, chronology, duplicate references, commander attribution and acknowledgement recipients. Readiness requires a clean assignment reconciliation, a recorded transfer from the outgoing to incoming commander, and explicit acceptance by the incoming commander; outstanding actions may remain open when they have named owners and are carried into the handover. The result is explicitly `PROJECTED_NOT_PERSISTED`: no durable handover register or production Neon write is claimed by this projection.


## BP12 durable command handover — implementation in validation

A durable append-only command-handover register has been added in proposal migration `0029_bp12_command_handover.sql`. It records the validated commander handover projection against a BP12 simulation event, preserves outgoing/incoming command identities, effective world tick and source/authority provenance, enforces incoming acceptance and responsibility transfer, supports idempotent replay, and exposes chronological immutable history. PostgreSQL writer/reader adapters and SQL/Python acceptance tests are included. The officer gateway now separately audits handover recording, incident inspection, BP08 assignment inspection and BP12 operational-timeline inspection before persistence; history reads require their own explicit audited grant. Denials stop before protected readers or the writer run. The change is repository/disposable-test only; it has not been applied to production Neon. See [BP12 durable command handover](docs/implementation/BP12-durable-command-handover.md).

### BP12 incident command handover — 2026-11-26

The incident command handover now has a complete read-only reconciliation and audited persistence path. The authorised officer gateway separately checks the command-handover record grant, incident inspection, BP08 assignment inspection and BP12 operational timeline inspection before writing through the BP12-owned register. History reads use a separate audited permission.

Migration proposal `0029_bp12_command_handover.sql` adds an append-only command-handover register, a source simulation event and chronological history reader. Same-key retries are serialised with a transaction advisory lock; identical retries return the original record, while a changed payload using the same key is rejected. The stored document is marked `PERSISTED`. Row-level update/delete and statement-level truncate protections prevent ordinary mutation of the register.

The disposable SQL acceptance test now explicitly activates the test runtime inside its rollback-only transaction, so it exercises the positive persistence path rather than silently taking the inactive-runtime branch. It verifies persistence, successful replay, conflicting replay rejection, update/delete/truncate rejection and rejection of an unready assignment reconciliation. The full PKG-001 disposable PostgreSQL workflow passed in [run 45821133649](https://github.com/Joshuaogri/saltwater/actions/runs/45821133649), including the BP12 SQL acceptance, Python adapter suite, population-accounting, storage and backup/restore checks. Database migration validation also passed in [run 45821133762](https://github.com/Joshuaogri/saltwater/actions/runs/45821133762). **No production Neon writes were made.**


## BP04 completion direction — 2026-11-26

BP04 source inventory is frozen for completion work. No further property/building/premises/unit/room/physical-asset expansion is planned unless a concrete gameplay requirement proves it necessary. Remaining effort is directed to authenticated player lookup, authorised police workflow call sites, bounded operational reference interfaces with real consumers, and one consolidated BP04 acceptance audit. Existing BP11/BP08/BP10/BP12/BP16 handoff adapters are integration contracts, not a claim that full CAD, patrol or investigation applications already exist. BP02 operational parcel/address approval remains a separate dependency. See [BP04 completion plan](docs/implementation/BP04-player-police-geography-integration.md#bp04-completion-plan--integration-and-acceptance-only). No production Neon changes are authorised by this work.


### BP04 player command integration — 2026-11-26

The PostgreSQL 16/18 BP04 disposable workflow now includes a real-archive player-command integration test. It drives the player `find` and `inspect` interface against the compressed BP04 archives imported into disposable PostgreSQL, covering all supported inspect entity types, missing/malformed records and no world-time advancement. The test has been added and wired into CI; its first workflow result is pending. This does not change the frozen property inventory or write to production Neon. See [BP04 player/police integration](docs/implementation/BP04-player-police-geography-integration.md).


### BP04 authenticated handover attribution — 2026-11-26

Authorization decisions now expose the verified session's `active_person_id`. BP12 handover persistence checks the submitted preparer reference against a trusted injected personnel-reference verifier before reading owner snapshots or writing. Missing identity, missing resolver or mismatch is denied. The targeted officer-authorization test step passed in [workflow run 45825332438](https://github.com/Joshuaogri/saltwater/actions/runs/45825332438); full workflow is still running. Production use remains blocked until the personnel-service resolver is wired. No production grants or Neon writes were made. See [BP04 player/police integration](docs/implementation/BP04-player-police-geography-integration.md).


### BP04 closure reassessment — 2026-11-26

The production archive release and frozen source inventory remain complete. Player find/inspect now has real archive-backed integration coverage; the latest BP04 workflow has passed its player command, officer authorization and lookup contract steps but remains in its full 420-address reconciliation stage. Authorization decisions now carry the verified session's active_person_id; BP12 handover requires a trusted personnel-reference verifier to match the preparer before reading protected snapshots or writing. Mismatch and missing identity fail closed. Targeted officer authorization and migration validation passed; full BP04 and PKG-001 disposable PostgreSQL runs were still in progress at the time of this update. BP02 operational geography, five priority exceptions, production grants, personnel-service resolver wiring, owner-service consumers and consolidated acceptance remain open. BP04 is not declared complete. No production Neon writes, grants or geography promotions were made. See [BP04 full acceptance audit](docs/implementation/test-evidence/BP04-full-acceptance-audit-2026-11-25.md).


### BP04 CI closure validation — 2026-11-26

The previously pending closure workflows have now passed: BP04 player/police/geography run [45825332438](https://github.com/Joshuaogri/saltwater/actions/runs/45825332438) (12/12 steps), PKG-001 disposable PostgreSQL run [45825332524](https://github.com/Joshuaogri/saltwater/actions/runs/45825332524) (31 database and 25 Python steps), and database migration validation [45825332455](https://github.com/Joshuaogri/saltwater/actions/runs/45825332455) (21/21 steps). These pass the real archive-backed player integration, officer identity boundary tests, full 420-address BP02 structural reconciliation and regression baseline. They do not approve BP02's five operational frontage exceptions, create production grants, wire the production personnel-reference resolver or implement owner-service consumers. BP04 remains NOT COMPLETED pending those dependencies and consolidated division acceptance. No production Neon changes were made.


### BP04/BP06 personnel identity integration — 2026-11-26

Added `PostgresPersonnelReferenceVerifier`, backed by BP06's `sw_police.personnel_service_current` view. Handover preparer references must be the UUID dossier of the verified session's same canonical person and must be active sworn service. Invalid/mismatched references fail closed; database errors propagate. Added a PostgreSQL resolver factory and unit tests, now included in PKG-001 CI. This is repository implementation only; production deployment, BP42 grants, BP02 operational geography and remaining owner-service integrations remain separate blockers. No production Neon changes were made. See [BP04/BP06 personnel integration](docs/implementation/BP04-player-police-geography-integration.md).


The BP06 personnel-reference verifier's four unit tests have passed in [PKG-001 run 45826593214](https://github.com/Joshuaogri/saltwater/actions/runs/45826593214); all 26 Python-kernel steps passed. Disposable PostgreSQL validation remains in progress, so no full workflow pass is claimed yet.


BP04/BP06 update: the repository-side handover identity resolver is now implemented against `sw_police.personnel_service_current`, matching the authenticated session person to an active sworn personnel UUID. Its tests and the full PKG-001 disposable PostgreSQL workflow passed in [run 45826593214](https://github.com/Joshuaogri/saltwater/actions/runs/45826593214). A further session-person propagation test also passed in the Python job of [run 45826915217](https://github.com/Joshuaogri/saltwater/actions/runs/45826915217); the full disposable PostgreSQL and BP04 geography runs remain underway. Production wiring still depends on BP06 schema deployment and production application composition; grants remain default-deny. No production Neon changes were made.


The latest PKG-001 run [45826915217](https://github.com/Joshuaogri/saltwater/actions/runs/45826915217) completed successfully: 26 Python-kernel and 31 disposable-PostgreSQL steps passed, including verified session person-ID propagation, BP06 personnel-reference matching, population-accounting, database access and backup/restore checks. The separate BP04 420-address reconciliation run 45826915157 remains in progress. BP04 is not yet declared complete.

### BP02 no-building / frontage-exception cross-register audit — 2026-11-26

Added a read-only reconciliation that counts no-building sites from the independent building-access status, then cross-checks all five frontage exceptions against the 420-row address review using exact address, property, parcel and original-road identities. It explicitly prevents duplicate property IDs across different exception addresses, as well as duplicate source addresses, missing review links and provenance mismatches. The output includes the 36-site list, review-class breakdown and five-row exception crosswalk; the structural audit expects three exception overlaps with no-building sites and two exceptions on sites with building candidates. Regression coverage includes the cross-register duplicate-property case. The newest migration validation passed; full BP02 geometry/cross-register acceptance and PKG-001 disposable PostgreSQL checks are still running, so no final acceptance claim is made yet. See [BP02 address placement review register](docs/implementation/BP02-address-placement-review-register.md). No property inventory, Neon data, canonical address or operational access approval was changed.


## BP04 status correction — 2026-11-26

A previous README entry prematurely described BP04 as closed. That declaration is withdrawn. BP04 is **NOT COMPLETE**. The strict criterion-level audit evaluates all 48 BP04 acceptance criteria: 5 PASS, 19 PARTIAL, 3 BLOCKED and 21 NOT VERIFIED. See [BP04 strict acceptance audit](docs/implementation/BP04-strict-acceptance-audit-2026-11-26.md). The earlier [completion record](docs/implementation/BP04-completion-record-2026-11-26.md) has been corrected and is not a division-closure approval.

The five-digit sequence-suffix defect has been corrected. The generator now creates 10,000 normalized-unique names from a versioned SW-UNS-001 vocabulary, screens within-batch near-duplicates, checks exact collisions against 102 adopted geography names and regenerates both textual and compressed registry files. AC-A04 is now PARTIAL, not FAIL: candidates still require persistent reservation against the complete global naming namespace. AC-A01 remains PARTIAL pending that reservation and the full validity audit. The regenerated registry is 8,171,566 bytes as JSON and 638,533 bytes compressed; the gzip is committed alongside the source JSON. This is a GitHub source-data update only—the production Neon archive was not changed. The next blocker is the shared naming SQL adapter: its current bigint owner ID and GEOGRAPHY/PERSON trigger do not support BP04's text business IDs, so a dedicated text-ID BUSINESS adapter must be implemented and tested on disposable PostgreSQL before these names can be persistently reserved. The source inventory, compressed archive deployment, bounded lookup and selected player/police integration tests are completed deliverables. Ownership/tenancy temporal coverage, complete business identity-quality and lifecycle acceptance, operational geography binding, service-provider interfaces, staff/stock/event integrations, security disclosure acceptance, 10,000-business performance and full traceability remain incomplete or unverified. No new production Neon writes, grants, address promotions or access-point approvals were made.


## BP-01 foundations — 2026-11-26

BP-01 version 1.0 has been reconciled against the approved Saltwater master canon, adopted population/geography decision SW-CANON-001, primate-city decision SW-CANON-002 and universal naming standard SW-UNS-001. Its machine-readable immutable canon contract is in `runtime/bp01_foundations.py`; the exact standalone lowercase `bingo` reveal trigger is shared with the authorization service. The dedicated BP01 contract suite is included in PKG-001 disposable validation. BP-01 is design-complete, while implementation and tests remain in progress and global verification remains blocked pending linked evidence for all cross-division requirements, especially NPC knowledge boundaries and hidden-information non-leakage. No production Neon writes or permission changes were made.


The exact `bingo` command is now recognised only as a standalone lowercase token. It is intentionally omitted from ordinary help. The authenticated player gateway maps it to the player-only `reveal_hidden_truth` authorization action and passes the exact raw trigger to the gate before dispatch. A trusted reveal provider can be injected through the durable application/runtime composition; no case-owned provider or production hidden-truth records have been created yet.

BP-01's dedicated contract workflow passed on 2026-11-26: 12 suites, 128 tests, zero failures ([run 45862390355](https://github.com/Joshuaogri/saltwater/actions/runs/45862390355)). This verifies the foundational canon, exact hidden-truth command path, player gateway, runtime absence freeze, causal event processing, scheduling and recovery contracts within the tested scope. BP-01 remains implementation-in-progress and verification-blocked pending the case-owned reveal provider, cross-channel hidden-truth non-leakage, NPC knowledge boundaries and full host composition. Evidence: [BP-01 run 0001](docs/test-evidence/BP01-foundational-contracts-run-0001.md).


BP-01 foundational contract run 0002 passed on 2026-11-26: 16 test steps, 155 tests, zero failures ([run 45863188374](https://github.com/Joshuaogri/saltwater/actions/runs/45863188374)). It covers the foundational command, authorization, time, event, recovery and synthetic NPC shift contracts. Production dispatch has since been corrected to use existing personnel and memberships only; vacancies do not create NPCs, and the player-bound person is excluded. The opening 500-person police population cohort has not yet been provisioned as BP06 personnel service records. The PKG-001 disposable fixture has zero active personnel service rows, no staffed posts and no available units. Full BP-01 verification remains blocked by cross-division information-boundary, staffing and host-persistence gaps. Evidence: [BP-01 run 0002](docs/test-evidence/BP01-foundational-contracts-run-0002.md).


BP-01 foundational contract run 0003 passed on 2026-11-26: 16 test steps, 156 tests, zero failures ([run 45864752181](https://github.com/Joshuaogri/saltwater/actions/runs/45864752181)). It validates the production NPC source-adapter contract: canonical personnel identities only, player exclusion, no staff fabricated from vacant posts, and BP08 unit-status enforcement. The NPC source integration step also passed in [PKG-001 run 45865031957](https://github.com/Joshuaogri/saltwater/actions/runs/45865031957); the overall PKG-001 workflow remains in progress. Evidence: [BP-01 run 0003](docs/test-evidence/BP01-foundational-contracts-run-0003.md).


BP-01 next-step implementation: BP06 opening police cohort provisioning is now specified in [the implementation note](docs/implementation/BP06-opening-police-cohort-provisioning.md) and migration proposal [0033](db/proposals/0033_bp06_opening_personnel_cohort.sql). It links exactly 500 existing BP03 person IDs to BP06 service dossiers, excludes the human player, preserves the population count and leaves BP05 posts/BP07/BP08 assignments untouched. The first disposable PostgreSQL acceptance passed in [PKG-001 run 45868150806](docs/test-evidence/BP06-opening-personnel-cohort-run-0001.md); no 500-person seed data or production Neon write is included.


## Opening police identity candidates — 2026-11-26

A deterministic BP03 opening police identity candidate generator is now on `main`. It produces 500 varied three-part name candidates from a versioned SW-UNS vocabulary, screens internal exact/near-duplicate names, and writes [readable JSON](data/people/saltwater-opening-police-person-seed-v1.json) plus [compressed JSON](data/people/saltwater-opening-police-person-seed-v1.json.gz) under `data/people/`. Build 0001 passed five generator tests; see [build evidence](docs/test-evidence/BP03-opening-police-person-seed-build-0001.md). Each row has a stable candidate reference but no canonical person ID, personnel category, demographic attributes or personnel appointment. Names are not reserved until checked against the authoritative SW-UNS database registry. This is the identity-seed preparation step, not a BP03 population import or a production Neon write. See [the generator](runtime/opening_police_person_seed.py).

## BP-02 bridge connector engineering register — superseded 2026-11-26

The initial evidence-only connector register was superseded by the fictional gameplay engineering assessments in the BP-02 fictional geography release below. The current canonical register uses site-specific, internally consistent Saltwater game-world specifications for all four Customs Bridge and Harbour Bridge approaches, links them to the source access points and route corridors, and promotes them for gameplay. The earlier `NOT_ASSESSED` / `HOLD_NOT_APPROVED` status is historical and is not the current BP-02 state.


### BP-02 completion confirmed — 2026-11-26

The user accepted BP-02 as complete after the full acceptance workflow passed: [run 45889071983](https://github.com/Joshuaogri/saltwater/actions/runs/45889071983), job `140146960703`. The blueprint and division register now record **DESIGNED / IMPLEMENTED / TESTED / VERIFIED** for the fictional gameplay geography release. This covers the canonical geography source, 420 parcel identities, 420 linked address identities, generated building access-point inventory, five resolved address/frontage dispositions and four bridge connector assessments. The source and evidence are on GitHub `main`; **no BP-02 geography data has been uploaded to production Neon**. Database seeding remains separate.

## BP-02 fictional gameplay geography release — 2026-11-26

BP-02 has now been advanced from design-only status to a fictional in-game operational geography release. The four bridge connectors are assessed as game-world infrastructure: two Customs Bridge and two Harbour Bridge approaches. The assessment register supplies consistent fictional specifications for clear width, vertical clearance, gradient, crossfall, surface, load limit, drainage, access control, lighting, pedestrian access, emergency vehicle suitability and egress. These are explicitly fictional Saltwater facts, not claims about real infrastructure.

The canonical geography builder promotes the 420 stable parcel identities and 420 linked address identities into the gameplay register, materialises the generated building access-point inventory, and binds the four bridge connectors to their engineering assessments. The geography source and identity map are marked approved for gameplay. Stable portable string IDs remain authoritative; database-specific integer spatial IDs are not embedded in source data.

The full BP02 audit now checks the fictional release and canonical counts. Regression coverage includes all four assessments, fail-closed missing-connector handling, and 420/420 parcel/address materialisation. GitHub `main` is the source of truth. This release does not write to Neon; a later database seed can be prepared separately if requested.


### BP-02 canonical address/access integration — 2026-11-26

- Canonical address records now carry the resolved in-game road association while preserving the original BP04 source-road ID as provenance.
- The three unique frontage-road dispositions and two bridge-access dispositions are materialised against their five source addresses.
- The two bridge properties carry their paired connector assessment IDs and approved gameplay access modes; all four connectors remain linked to their source access points and route corridors.
- The released identity-register snapshot now explicitly reports `operational_approval: true` and `RELEASED_FOR_GAMEPLAY`; the immutable design identity source remains preserved as lineage.
- BP-02 acceptance audit version 1.1 now fails CI if the overall operational gameplay release is not PASS. The audit remains read-only; no Neon write is performed.

## BP04 engineering review and performance baseline — 2026-11-26

- Independent Gemini review run: [45901239195](https://github.com/Joshuaogri/saltwater/actions/runs/45901239195). The report is retained as the workflow artifact `gemini-bp04-engineering-review`.
- The reviewed disposable PostgreSQL acceptance reserved and validated all 20,000 public business names (10,000 businesses × trading/legal names) and completed its 10 tests successfully in 1,054.518 seconds (about 17.6 minutes).
- The review identified repeated per-name SQL function/trigger work, trigram screening, owner-row locking, and reservation-event writes as areas to measure. It did not provide a per-statement EXPLAIN profile or a granular CPU profile; these remain hypotheses for optimisation, not proven bottleneck attribution.
- **Driver correction for future reviews:** the repository installs `psycopg[binary]>=3.2,<4`. Psycopg 3.1+ uses pipeline mode internally for `executemany()`; therefore it is incorrect to assume 20,000 independent network roundtrips from the Python call alone. Separate per-item SQL executions from actual network synchronization points. Reference: [Psycopg pipeline mode documentation](https://www.psycopg.org/psycopg3/docs/advanced/pipeline.html).
- Gemini's suggested bulk-function sketch is not adopted verbatim. The canonical row trigger must continue to enforce the 0.90 near-duplicate threshold for every writer; moving threshold configuration only into one batch entry point could leave other insert paths dependent on caller session settings. Any batch optimisation must preserve trigger enforcement, exact uniqueness, stable text IDs, owner locking, generator-manifest validation, provenance, idempotency, and atomic rollback.
- Next BP04 experiment: collect phase timings, statement counts, representative `EXPLAIN (ANALYZE, BUFFERS)` output, and lock/wait evidence on disposable PostgreSQL before changing the reservation path.

## SW-DB-001 contract correction — 2026-11-26

- Corrected `tests/pkg001/test_sw_db_001_contract.py` so proposal isolation checks reject the exact disposable proposal `0010_canonical_world_provisioning.sql`, rather than rejecting every source migration with the `0010_` prefix.
- The broader prefix assertion incorrectly rejected the legitimate source migration `0010_bp04_lawful_use_building_control.sql`.
- Fix committed on `main`: `34c72d0ce3057740a8f9c9f268697d8fbb2e1afe`. The new SW-DB-001 Python regression job passed all tests, including the previously failing contract check.


## Claude independent engineering review — 2026-11-26

A separate, manually triggered GitHub Actions workflow, [Claude independent engineering review](.github/workflows/claude-bp04-review.yml), is available alongside the Gemini BP04 reviewer. It accepts a PKG-001 run ID and a Claude model ID (default: `claude-sonnet-5-5`), collects the available BP04 workflow evidence and relevant source files, and publishes a Markdown report plus a 14-day artifact. The workflow uses the Anthropic Messages API and requires the repository Actions secret `ANTHROPIC_API_KEY`.

The Claude workflow has read-only `actions: read` and `contents: read` permissions. It does not write repository files, access production Neon, or make database changes. If a selected PKG-001 run is still active and its full logs are unavailable, Claude receives the available job/step metadata and is instructed not to infer runtime measurements. Keep all universal naming, duplicate-screening, provenance, immutability, idempotency, atomicity and population-accounting safeguards intact. Configure the API key under [GitHub Actions secrets](https://github.com/Joshuaogri/saltwater/settings/secrets/actions) as `ANTHROPIC_API_KEY`; never put the key in source code or chat.

To run it, open [Actions → Claude independent engineering review](https://github.com/Joshuaogri/saltwater/actions/workflows/claude-bp04-review.yml), choose **Run workflow**, enter a PKG-001 run ID, and optionally change the model ID. Current model IDs are listed in [Anthropic's model overview](https://platform.claude.com/docs/en/models/overview). The default Sonnet model is intended as a balanced code-review option; API access and billing must be enabled for the Anthropic account.


## DeepSeek independent engineering review — 2026-11-26

A third, manually triggered read-only reviewer is available through [DeepSeek independent engineering review](.github/workflows/deepseek-bp04-review.yml), alongside Gemini and Claude. It accepts a PKG-001 run ID and a DeepSeek model ID (default: `deepseek-v4-pro`), gathers the BP04 run evidence and the same canonical Python/SQL source files, and publishes a Markdown report plus a 14-day artifact. It uses the official DeepSeek Chat Completions API at `https://api.deepseek.com/chat/completions` with thinking enabled. The workflow requires the repository Actions secret `DEEPSEEK_API_KEY`.

The workflow has only `actions: read` and `contents: read` permissions. It does not commit code, access production Neon, or make database changes. It preserves the universal naming registry, exact and trigram duplicate screening, stable IDs, owner locking, generator manifest validation, provenance, immutable history, idempotency, atomicity and rollback requirements. If the selected PKG-001 run is still active and full logs are unavailable, it supplies available job/step metadata and instructs DeepSeek not to infer runtime measurements.

To run it, open [Actions → DeepSeek independent engineering review](https://github.com/Joshuaogri/saltwater/actions/workflows/deepseek-bp04-review.yml), choose **Run workflow**, enter a PKG-001 run ID, and leave the model as `deepseek-v4-pro` or select `deepseek-flash`. Configure `DEEPSEEK_API_KEY` under [GitHub Actions secrets](https://github.com/Joshuaogri/saltwater/settings/secrets/actions). GitHub does not reveal saved secret values, so successful authentication will be confirmed by the workflow run; never put the key in source code or chat. See [DeepSeek official Chat Completions API documentation](https://api-docs.deepseek.com/api/create-chat-completion/).

## Fast, evidence-backed AI engineering fixes

Gemini and DeepSeek are independent engineering reviewers intended to help resolve verified problems quickly. Their reviews must prioritise the smallest practical, evidence-backed fix rather than lengthy speculative redesigns. When a clear fix is supported by repository/run evidence, they should state the exact files and changes, explain why the fix resolves the failure, and specify focused regression tests.

Saltwater's implementation workflow is to act promptly on a recommendation when it demonstrably addresses the problem and preserves all canonical invariants: implement directly on `main`, run the relevant regression and acceptance checks, inspect the resulting workflow outcomes, and update the README. Do not wait for unnecessary re-approval for ordinary fictional-game code fixes. Do not blindly apply unsupported hypotheses, weaken tests or safeguards, bypass canonical database paths, or write to production Neon without the user's explicit approval. If the evidence is insufficient, identify the fastest targeted experiment needed to establish the cause.

DeepSeek's current run `45905783120` was reached successfully but the API returned HTTP 402 `insufficient_balance_error`; the configured key was present, but the account had insufficient API balance for the request. Add API credit in the [DeepSeek platform](https://platform.deepseek.com/) before rerunning the reviewer.

### Latest PKG-001 population fixture measurement (2026-11-26)

Successful run [45901786454](https://github.com/Joshuaogri/saltwater/actions/runs/45901786454) completed both Python and disposable PostgreSQL jobs. The set-based population baseline fixture ran from approximately 22:21:48 to 22:38:48 UTC (about 17 minutes). The concurrent admission test then passed in under one second. Backup/restore reconciliation matched exactly: 10,000 people, 10,000 population states, 10,000 population-history rows, 30,115 name reservations and 60,233 name events. The deliberate extra admission was rejected under the former 10,000 ceiling; this historical result is superseded by SW-CANON-003.

This elapsed interval identifies a high-priority optimisation target but is not yet a phase-level profile. Do not infer the precise hot operation from elapsed time alone. The next safe experiment is to add phase timings around staging generation, event insertion, person insertion/name-registry trigger work, population-state insertion and final reconciliation in the disposable fixture; preserve all canonical triggers, exact/near-duplicate checks, history and concurrency assertions. Then use Gemini's independent review on this successful run. DeepSeek review remains blocked until the DeepSeek API account has sufficient balance.

The disposable population fixture now emits `BASELINE_FIXTURE_PHASE` timing notices for PERSON_CREATED events, people plus canonical name-registry trigger work, population-state events, population-state/history insertion, and final reconciliation. These are measurement-only notices; they do not change fixture data, triggers, transaction boundaries, safeguards or acceptance criteria. Use the next successful PKG-001 PostgreSQL run to identify the dominant phase before selecting an optimisation.


### BP02 compressed geography release package measurement — 2026-11-26

Added a deterministic, read-only package measurement workflow at [BP02 Geography Release Package Measurement](.github/workflows/bp02-release-package-measurement.yml). The workflow passed in [run 45908083960](https://github.com/Joshuaogri/saltwater/actions/runs/45908083960). It validates all 100 SW-GEO-V1 stable source identities (100 resolved, zero unresolved) and builds a reproducible gzip archive containing the geography source and identity map.

Measured source size: **596,267 bytes**. The initial GNU-tar measurement produced a 25,212-byte archive (SHA-256 `8b185559fa26ef732920afc055b12286d8fd88469e97f5672c7bcbd9a610f007`). The production-importer builder uses a deterministic Python PAX tar format; its canonical package is **25,689 bytes** (0.0257 MB; 4.3083% of source size, a 95.69% reduction), SHA-256 `6b46d62a944334a1853bc7190e33476bb06adc835e433d5592d6b0ee4c700d0c`. The latter is the package measured by the importer acceptance workflow and is the correct size for the archive-only import path.

This is a measured source-package size, **not** a Neon storage-growth estimate. The workflow has no Neon connection and made no database changes. A read-only production check on 2026-11-26 measured `pg_database_size` at **9,781,248 bytes** (9,552 kB); the only application tables are the three `sw_core` tables and two `sw_ops` tables. No `sw_geo` schema or BP02 geography tables exist in production. The package is therefore measured but not deployed. Database growth must be benchmarked against the actual proposed schema/import on a disposable PostgreSQL database before a production estimate or approval request.


### BP02 archive-only importer and disposable storage benchmark — 2026-11-26

Initially, BP-02 archive persistence was added as global migration 0013 and tested in [run 45908582591](https://github.com/Joshuaogri/saltwater/actions/runs/45908582591). That placement incorrectly coupled BP-02 to the BP04 global sequence. It has since been superseded by the independent BP-02 domain migration stream documented below; the former global migration 0013 has been removed from `db/migrations/`, and the legacy archive regression workflow now invokes the independent runner. The original run remains historical evidence for the archive payload and idempotent importer, not for the final independent migration path.

The canonical importer archive is **25,689 bytes**. On disposable PostgreSQL, the first archive insert increased `pg_database_size` by **81,920 bytes**; repeating the identical import increased it by **0 bytes**. The disposable database grew from 11,992,087 to 12,074,007 bytes for the archive insert. The full ordered migrations 0001–0013 increased the empty disposable database from 7,773,207 to 11,992,087 bytes (4,218,880 bytes); that includes the BP04 schema migrations 0003–0012 and must not be attributed to BP02 alone.

**Production remains untouched.** The live Neon migration ledger has only versions 1 and 2 applied; global BP04 migrations 0003–0012 remain pending. BP-02 no longer occupies the global migration sequence: its independent `scripts/migrate_bp02.py` runner applies only `db/domain-migrations/bp02/0001_source_archive.sql` and records it in `sw_geo.bp02_schema_migration`. It does not require BP04 migrations 0003–0012 and does not modify `sw_ops.schema_migration`. The separate BP02 runner defaults to a no-write dry run; production application requires `--apply`, `--expected-database neondb` and `--allow-production`. This archive-only release stores source bytes and does not create operational geography entities, routes, parcels, addresses or access points.


### BP-02 independent domain migration and PostgreSQL 18.7 benchmark — 2026-11-27

BP-02 archive persistence now has an independent migration stream at `db/domain-migrations/bp02/`, separate from the global platform/BP04 sequence in `db/migrations/`. Its dedicated runner, `scripts/migrate_bp02.py`, maintains the checksum-controlled `sw_geo.bp02_schema_migration` ledger and does not read, modify, or require `sw_ops.schema_migration`. It refuses database-name mismatches, defaults to a no-write dry run, and requires both `--apply` and `--allow-production` for the production database name `neondb`.

The isolated migration creates only the BP-02 archive persistence schema and immutable source archive table. It does not apply BP04 migrations 0003–0012 or promote operational geography records. The existing global migrations and the BP04 production release workflow are unchanged.

A dedicated GitHub Actions workflow, [BP02 Independent Domain Migration — PostgreSQL 18.7](.github/workflows/bp02-independent-domain-migration.yml), passed in [run 45910034882](https://github.com/Joshuaogri/saltwater/actions/runs/45910034882). It tested the independent stream on PostgreSQL 18.7, validated 100/100 geography identities, confirmed dry-run creates no schema, applied only the BP-02 domain migration, imported the archive, and verified repeat migration/import idempotency. The global `sw_ops.schema_migration` ledger remained absent throughout the isolated test.

Measured on the clean PostgreSQL 18.7 fixture: baseline **7,935,679 bytes**; after BP-02 schema **8,083,135 bytes** (schema growth **147,456 bytes**); after the 25,689-byte archive import **8,165,055 bytes** (archive insertion growth **81,920 bytes**); identical repeat migration and import **0 bytes** additional growth. Total isolated BP-02 delta: **229,376 bytes**. The source package remains 596,267 bytes and compresses to 25,689 bytes.

For planning only, adding the measured 229,376-byte delta to the last read-only production baseline of 9,781,248 bytes gives a provisional projected total of **10,010,624 bytes**. This is an estimate, not a production measurement: the production database has its existing foundation objects and data, and exact growth must be confirmed by the post-deployment size query. Reconfirm the live baseline immediately before any release.

This implementation is a deployment-path change only. **No production Neon writes have been made.** Production deployment still requires separate explicit approval after a fresh baseline check, backup/restore-point reference and final release plan.


**Production release preparation (2026-11-27):** Reconfirmed the live Neon production database read-only at 9,781,248 bytes on PostgreSQL 18.7, with global migrations 1–2 only and no BP-02 schema/archive tables. The corrected global database migration validation passed in [run 45910255603](https://github.com/Joshuaogri/saltwater/actions/runs/45910255603). A gated [BP-02 production release runbook](docs/deployment/BP02-production-release-runbook.md) now records preflight checks, the measured storage envelope, execution order, post-release verification and recovery handling. It is a prepared procedure only: no production Neon writes have been made, and explicit user approval is still required before execution.


### BP02 current-production recovery-point check — 2026-11-27

A read-only Neon control-plane audit found one manual snapshot, `snap-calm-credit-bdfp5tog` (created 2026-11-25 17:37:13 UTC), named “Saltwater BP04 pre-production release 2026-11-25”. The production branch metadata identifies it as the source used to create the current production branch. Its source branch is no longer present, and the current production branch has no automatic snapshot schedule configured. This is historical restore provenance, not a fresh snapshot of the current production branch immediately before the BP02 release. The runbook now records this finding; a current-production recovery point must be created or otherwise confirmed and its ID/time recorded before any production migration/import. No snapshot or production database write was made during this audit.


The Neon manual snapshot attempt was blocked by the project's snapshot limit. To avoid deleting the only historical snapshot, a no-compute copy-on-write recovery branch was created from the current production branch instead: `br-gentle-moon-bdtc0y32`, parent `br-still-cloud-bdvaw8u4`, parent LSN `0/FFB0F510`, parent timestamp `2026-11-26T23:30:47Z`, created `2026-11-27T00:35:27Z`. Neon reports the branch `ready`; it has no compute, and creation reported zero compute time and data transfer. This is a branch-level recovery point, not a manual snapshot. SQL verification on that no-compute branch was unavailable because it has no endpoint. Preserve it unchanged through the BP02 release; do not add compute or delete it as part of routine cleanup. The runbook records the exact identifiers and limitation.


### BP02 production archive release — 2026-11-27

After explicit user approval, a fresh read-only production check found that the BP02 independent schema migration was already present in Neon. The assistant did not apply that schema migration. Production currently has the BP02 ledger version 1 with checksum `0801ca73441e3170df270d55747ca18ad3b2ede4937dec11c74b106b490c1850`, but **zero** `SW-GEO-V1` archive rows. The global migration ledger remains versions 1 and 2 only.

The current production database baseline is **9,879,552 bytes** on PostgreSQL 18.7. The schema-only increase from the earlier 9,781,248-byte baseline is 98,304 bytes. The remaining archive insertion is benchmarked at 81,920 bytes, giving a provisional projected total of **9,961,472 bytes**. The actual size must be measured after insertion.

Added the manual-only workflow [BP02 archive-only production release](.github/workflows/bp02-production-archive-release.yml). It is restricted to `main`, requires the exact confirmation input and recorded recovery-branch ID, checks the exact live database baseline, verifies the source migration checksum and canonical 25,689-byte archive digest, inserts only the immutable archive, checks that global migrations remain unchanged, and verifies repeat-import idempotency. It uses the existing GitHub Actions `DATABASE_URL` secret. The runbook is updated at [BP02 production release runbook](docs/deployment/BP02-production-release-runbook.md).

**Production release verified complete (2026-11-27):** GitHub Actions run [45990887217](https://github.com/Joshuaogri/saltwater/actions/runs/45990887217) completed successfully. It inserted exactly one immutable `SW-GEO-V1` archive row with SHA-256 `6b46d62a944334a1853bc7190e33476bb06adc835e433d5592d6b0ee4c700d0c`; compressed archive 25,689 bytes, source data 596,267 bytes, two source files, and identity validation 100 resolved / 0 unresolved. The workflow measured production at **9,961,472 bytes**, an actual increase of **81,920 bytes** from the guarded 9,879,552-byte baseline. Repeat import returned `already_present` and added zero bytes. A separate read-only Neon query independently confirmed the row, metadata, checksum, BP02 ledger version 1 and unchanged global migration versions [1, 2]. Release scope remains `SOURCE_ARCHIVE_ONLY`; operational geography was not promoted. Recovery branch `br-gentle-moon-bdtc0y32` remains preserved.

## BP-02 operational geography deployment preparation

The BP02 `SW-GEO-V1` source archive-only production release remains complete and independently verified. A separate operational-geography readiness assessment is now recorded in [BP-02 Operational Geography Deployment — Readiness Assessment](docs/deployment/BP02-operational-geography-readiness.md).

Production Neon was read-only verified at **9,961,472 bytes** on PostgreSQL 18.7. It contains the immutable source archive but no operational geography tables. The source road graph contains 42 roads, 367 nodes, 685 segments and 5 routes; all 100 source identity mappings resolve. The 420 parcel/address records and 768 access-point/connector records remain design candidates, not operational records. The address review queue has 5 P1, 33 P2 and 382 P3 records; none is operationally approved.

No production operational-geography write has been performed. The existing 130,973,696-byte BP04 Stage E disposable benchmark represents a much broader physical-asset inventory and is not used as the BP02 geography estimate. A dedicated PostgreSQL 18.7 geography benchmark and end-to-end deployment test must establish the exact delta before a separate explicit production approval.


## BP02 operational-geography deployment preparation — 2026-11-27

A read-only review of the successful full acceptance artifact from run
[45889071983](https://github.com/Joshuaogri/saltwater/actions/runs/45889071983)
confirms that the approved gameplay release register contains 420 canonical
parcels, 420 canonical addresses, 420 primary property-address links, 2,948
building access-point locators and four bridge connector candidates. The
underlying SW-GEO-V1 source contains 8 districts, 24 neighbourhoods, 54
geographic features, 42 named roads, 367 network nodes, 685 road segments and
five routes. The full acceptance report records operational approval and zero
unresolved address-road-access exceptions; it also records that no database or
Neon write was performed.

Important status semantics must be retained during seeding: the 2,948 access
point records are canonical gameplay locators, but their point status remains
unreviewed and their road links are proximity candidates, not confirmed routes.
The four bridge connector records also retain unreviewed geometry and
not-assessed physical/legal access fields. Importing these records must not
silently promote them to verified entrances or routable connectors.

A source-only sizing check of the canonical geography register measured
5,039,798 bytes as deterministic JSON and 204,098 bytes as gzip. These are
package sizes, not PostgreSQL storage-growth measurements. The full audit
artifact is 9,225,005 bytes and must not be imported wholesale; the deployment
package should contain only the source and canonical gameplay records required
by operational queries.

Production Neon remains unchanged by this preparation. Its current measured
database size is 9,961,472 bytes. It currently has the BP02 migration ledger
and immutable source archive, but no operational geography tables, no
sw_geo.entity/sw_geo.version foundation and no sw_property schema.

The current scripts/migrate_bp02.py is still hard-coded to migration 0001;
it must be extended to a checksum-verified sequential BP02 migration stream
before an operational schema migration can be deployed. The existing global
proposal 0013 is explicitly a disposable candidate-only parcel/address
profile schema and is not an approved production migration. A separate
PostgreSQL 18.7 disposable schema-and-seed benchmark is required before any
production storage estimate or release approval. No production write is
authorised by this preparation note.


## BP02 operational geography package preparation — 2026-11-27

Added `runtime/bp02_operational_geography_package.py`, which reruns the complete BP02 gameplay acceptance audit and builds a deterministic, gzip-compressed, source-hash-pinned operational geography release package. It includes the canonical geography source, identity map, gameplay parcels and addresses, building access points, bridge connectors and their acceptance evidence. The builder refuses to package unless the full acceptance and operational authority gates pass and all expected record counts match. It writes only local build artifacts and explicitly records that no database write occurred.

The package validation workflow is [BP02 Operational Geography Package — PostgreSQL 18.7 Source Validation](.github/workflows/bp02-operational-geography-package.yml). It runs the package regression, measures compressed/uncompressed bytes, verifies source and package checksums, and uploads the package and manifest as a CI artifact. Run [45994846380](https://github.com/Joshuaogri/saltwater/actions/runs/45994846380) was still running at the time this note was added; no package size or test success is claimed until it completes.

This is a release-package build and measurement stage only. It does not create operational Neon tables, write production data, or authorise a production deployment. The next stage is a separate PostgreSQL 18.7 disposable schema/import benchmark, including per-layer growth, total growth, index/relation sizes, idempotency and lookup-plan tests. Production Neon remains at the last independently verified baseline of 9,961,472 bytes until any separately approved deployment.


BP02 release-authority correction (2026-11-27): the operational geography package now distinguishes fictional gameplay acceptance from production database seed authority. Canonical `ACTIVE_IN_GAME` statuses and fictional bridge assessments remain intact; the immutable identity map's `operational_seed_approved=false` is preserved as `production_seed_approved=false`. No production operational-geography write is authorised by gameplay acceptance. See [BP02 readiness assessment](docs/deployment/BP02-operational-geography-readiness.md).

### Gemini collaboration — active-blueprint review sizing

The GitHub Actions Gemini reviewer is explicitly assigned the current active blueprint on every run (BP02 at present). Its BP02 evidence pack is deliberately curated to the operational-geography blueprint, readiness/runbook, package and acceptance code, focused tests, workflow, and canonical geography/identity data. Changed files are added to that pack. Requests are capped at 45,000 characters per slice, and transient Gemini capacity failures use longer exponential retry waits. The reviewer remains read-only and cannot write to production Neon. This reduces request size and irrelevant context; successful Gemini review still depends on the API account's available capacity.


### BP02 simplification — single acceptance pass

The operational-geography package workflow now runs the complete BP02 acceptance audit once, builds the deterministic package from that result, then performs only lightweight checksum/decompression checks before uploading the artifact. The previous separate regression step rebuilt the full audit twice more and was removed from this release workflow. Focused unit tests remain available for code changes that specifically need them; they are not redundantly run alongside the full acceptance build on every package release. This is a CI-efficiency change only: acceptance criteria and production-write protections are unchanged.


## BP02 operational geography schema — preparation

The BP02-owned migration stream now includes `0002_operational_geography.sql`, a compact gameplay schema for districts, neighbourhoods, geographic features, roads, junction nodes, road segments, named routes and ordered route links, plus canonical parcel, address, access-point and bridge-connector records. It uses stable source identifiers, JSON geometry/payloads and ordinary PostgreSQL indexes; it does not require PostGIS or alter the global/BP04 migration ledger.

The BP02 migration runner applies numbered domain migrations in order and verifies each exact SHA-256 checksum. Gameplay records are explicitly labelled `ACTIVE_IN_GAME`; the release record keeps `production_seed_approved=false` unless separately authorised. At the time this note was written, this was schema preparation only. The importer and disposable end-to-end acceptance were subsequently completed; see the dated acceptance and isolated storage measurement below. Production Neon remains unchanged.




## BP02 operational geography — disposable end-to-end acceptance passed (2026-11-27)

The complete [BP02 operational geography workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46001930271) completed successfully on main commit `554da810c7136ebc6c9c113e4ccc26e40c40b14d`. This supersedes the earlier preparation notes above that described the importer and disposable import benchmark as future work.

The workflow built and checksum-verified package SHA-256 `872c1829826336b0901c3de60086038aa4fad324ef289762418b3bcb1a384f03`: 227,468 compressed bytes and 5,353,853 uncompressed bytes. Full BP02 acceptance status was PASS. The package contained 8 districts, 24 neighbourhoods, 54 features, 42 roads, 367 network nodes, 685 road segments, 5 routes, 420 parcels, 420 addresses, 2,948 access-point locators and 4 bridge connector candidates.

Both BP02 domain migrations applied successfully to disposable PostgreSQL 18.7. The operational importer inserted all expected records, including 116 ordered route-node links and 111 route-segment links. The workflow verified per-table counts: districts 8; neighbourhoods 24; features 54; roads 42; nodes 367; segments 685; routes 5; route nodes 116; route segments 111; parcels 420; addresses 420; access points 2,948; bridge connectors 4. The first import produced a measured disposable database size of 14,915,263 bytes from a pre-migration baseline of 7,935,679 bytes (net increase 7,979,584 bytes across schema and data). A repeat import returned `already_present` and added exactly 0 bytes.

The workflow artifact `bp02-operational-geography-v1-package` (211,841-byte ZIP) is available from [run 46001930271](https://github.com/Joshuaogri/saltwater/actions/runs/46001930271). The release record explicitly retains `production_seed_approved=false`; this successful disposable import is not a production authorisation. No production Neon writes were performed. Production sizing and any production release remain a separate decision, using the measured production baseline and avoiding double-counting the already-installed BP02 archive/migration foundation.

The BP02 Gemini review on the same commit did not produce a report: the API returned `RESOURCE_EXHAUSTED` after its configured retries. This is a reviewer-capacity failure, not a BP02 acceptance failure; no Gemini approval is claimed. The main database-migration validation workflow also passed. The wider PKG-001 disposable PostgreSQL workflow was still running when this note was written.


## Free AI coding collaboration

Shared coding-agent rules and the zero-cost toolchain setup are documented in [AGENTS.md](AGENTS.md), [Gemini instructions](GEMINI.md), [Copilot instructions](.github/copilot-instructions.md), and the [free AI coding toolchain guide](docs/development/free-ai-coding-toolchain.md). Development remains on `main` only; production Neon remains protected.


## BP02 isolated operational storage measurement — passed (2026-11-27)

The updated [BP02 operational geography workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46003181718), on main commit `0b3da715f1cd8409446ae23643fcde9a46499ace`, completed successfully. Its new measurement stage applies `0001_source_archive` and measures the database, then applies `0002_operational_geography` and measures again. On disposable PostgreSQL 18.7, the database measured 8,083,135 bytes after 0001 and 8,533,695 bytes after 0002: the incremental 0002 schema growth is exactly **450,560 bytes**.

After importing the operational geography package, the database measured 14,964,415 bytes. Subtracting the post-0002 schema measurement gives **6,430,720 bytes** of operational data/import growth. The combined incremental addition attributable to 0002 plus the operational import is therefore **6,881,280 bytes**. A repeat import added **0 bytes**. Full acceptance and package generation completed successfully in the same workflow.

Production currently measures 9,961,472 bytes and already contains the 0001 archive foundation but not 0002 or operational geography. On that baseline, the estimated post-release total is **16,842,752 bytes** (approximately 16.07 MiB), assuming comparable storage behaviour. This is a disposable-database projection, not a production measurement. The estimate adds only the isolated 0002 and data increments, so 0001 is not double-counted. No production Neon writes were performed; `production_seed_approved=false` remains in force, and operational production release still requires the user's explicit approval.


## BP03 individual simulation — tiering and permanent relevance promotion

BP03 now includes the individual-simulation tier and permanent police-relevance promotion service in `db/proposals/0036_bp03_individual_simulation_promotion.sql`. Each canonical person can carry a processing tier from registry (0) through routine/detail tiers to persistent full detail (3). Tier transitions retain append-only, event-linked history and source, actor, trigger and reason provenance. A material police/case relevance promotion records its trigger and is irreversible: tier 3 cannot be downgraded, including after case closure. The read-only summary exposes current tier and promotion status without creating a second person identity.

The focused disposable acceptance workflow is [BP03 Individual Simulation Acceptance](https://github.com/Joshuaogri/saltwater/actions/workflows/bp03-individual-simulation-acceptance.yml). It exercises default tier, tier progression, promotion provenance, idempotent retry, downgrade rejection and immutable history. The proposal remains a source/disposable implementation; it has not been applied to production Neon. This slice does not claim that routines, movement, NPC knowledge or the complete BP03 division are finished.


The focused acceptance completed successfully on 2026-11-27 in [run 46039112729](https://github.com/Joshuaogri/saltwater/actions/runs/46039112729). The disposable PostgreSQL 16.16 schema-only growth for proposal 0036 was **139,264 bytes**. Acceptance verified tier 0 → 1 → 3, permanent promotion provenance, idempotent retry, downgrade rejection, append-only tier history and exactly one promotion record. The transaction rolled back; no population records were retained. See [BP03 tier and promotion acceptance evidence](docs/implementation/test-evidence/BP03-individual-simulation-tier-promotion-acceptance-0001.md).


## BP03 routines and movement — disposable acceptance passed

BP03 now also has `db/proposals/0037_bp03_person_routines_and_movement.sql`. It records effective-dated, structured person routines separately from attendance, supports explicit routine succession, and stores sourced movement events with origin/destination references, travel mode, certainty, confidence and simulation time. Routine and movement records are append-only; retries are idempotent; future movement and movement chronology regressions are rejected. The current-routine view respects the simulation tick and successor chain.

The expanded focused workflow [46039460668](https://github.com/Joshuaogri/saltwater/actions/runs/46039460668) passed on 2026-11-27. It verified routine replay, replacement/supersession, movement certainty, movement summary, future-event rejection and immutable history. See [BP03 routines and movement acceptance evidence](docs/implementation/test-evidence/BP03-person-routines-movement-acceptance-0001.md). These records are a person simulation data contract; actual schedule execution remains BP37 and route resolution remains BP02. No production population data was written.


## BP03 person knowledge boundary — disposable acceptance passed

BP03 now includes `db/proposals/0038_bp03_person_knowledge_boundary.sql`. A person's knowledge item must reference a canonical source event and retain its knowledge kind, source person where applicable, acquisition tick, confidence and provenance. The write contract rejects knowledge acquired before its source event or after the current simulation tick. Knowledge history is append-only and stores information references rather than exposing hidden global truth directly.

The focused [BP03 Individual Simulation Acceptance workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46039675633) passed on 2026-11-27, including source/recipient identity, knowledge provenance, idempotent replay, summary reconciliation and immutable-history checks. See [BP03 knowledge-boundary acceptance evidence](docs/implementation/test-evidence/BP03-person-knowledge-boundary-acceptance-0001.md). This establishes a data boundary, not a complete NPC reasoning engine. No Neon production migration or population seed was performed.


## BP03 person attribute claims and registry tier initialisation — passed

Every canonical person now receives a persisted tier-0 registry state and creation-history entry automatically. BP03 also includes `db/proposals/0039_bp03_person_attribute_claims.sql`, an append-only sourced-claim ledger for a bounded set of non-sensitive identity and demographic attributes. It preserves reported, estimated, confirmed and disputed claims, supports explicit supersession and does not silently resolve conflicting values.

The complete focused BP03 workflow [46040104903](https://github.com/Joshuaogri/saltwater/actions/runs/46040104903) passed on 2026-11-27. In one disposable PostgreSQL run it applied proposals 0036–0039 and passed tier/promotion, routine/movement, sourced knowledge and conflicting attribute-claim acceptance. Evidence: [tier and promotion](docs/implementation/test-evidence/BP03-individual-simulation-tier-promotion-acceptance-0001.md), [routines and movement](docs/implementation/test-evidence/BP03-person-routines-movement-acceptance-0001.md), [knowledge boundary](docs/implementation/test-evidence/BP03-person-knowledge-boundary-acceptance-0001.md), and [attribute claims](docs/implementation/test-evidence/BP03-person-attribute-claims-acceptance-0001.md). These are disposable schema and transaction tests; they do not represent a production population seed.


## BP03 opening 9,500 identity names — SW-UNS preflight passed

The dedicated [BP03 Opening Identity Registry Acceptance](https://github.com/Joshuaogri/saltwater/actions/runs/46040287960) passed on 2026-11-27. It reserved all 500 police candidate names and all 9,000 civilian candidate names against the disposable authoritative SW-UNS registry, checking unique canonical identities, unique normalized names, candidate manifest integrity and exact opening arithmetic (9,500 people, no reserved population places; the population is uncapped under SW-CANON-003). Civilian/police exact-name overlap was checked before reservation. Both cohort tests rolled back their transactions; no canonical population or production Neon records were created. See [opening identity preflight evidence](docs/implementation/test-evidence/BP03-opening-9500-identity-name-registry-preflight-0001.md).


## BP03 former 10,000-person cap and concurrency — historical; superseded by SW-CANON-003

The focused [BP03 Individual Simulation Acceptance](https://github.com/Joshuaogri/saltwater/actions/runs/46042030165) passed on 2026-11-27 under the former cap. The disposable fixture reached 9,999 people, then raced two concurrent admissions for the final slot: exactly one succeeded and the other was rejected. This is historical evidence only; current policy admits valid concurrent admissions above 10,000. Final counts reconciled to 10,000 canonical people, 10,000 included living people, 10,000 tier states, 10,000 tier-history rows and a population counter of 10,000. The disposable database measured **37,592,087 bytes**; proposal 0036 schema-only growth was **139,264 bytes**. These are PostgreSQL 16.16 disposable measurements, not Neon estimates. Full evidence: [BP03 10,000-person cap and concurrency](docs/implementation/test-evidence/BP03-10000-person-cap-concurrency-acceptance-0001.md).


## BP03 integrated opening world — passed

The integrated [SW-DB-001 disposable world provisioning and capacity proof](https://github.com/Joshuaogri/saltwater/actions/runs/46041993980) passed on 2026-11-27. BP03's population union and BP02-linked residence service were applied with the individual-simulation proposals. The opening fixture reconciled **9,500 canonical people** (9,000 usual residents and 500 physically present police-subset cohort members), then the historical shared-cap test reached **10,000** with exactly one successful concurrent final-slot admission; this former ceiling is superseded by SW-CANON-003. Final world counts were 10,000 people, 10,000 counted living people, 10,000 businesses and 10,000 business-name reservations; simulation tick remained 0. Residence integration, lifecycle history, rollback, idempotency, query-latency and backup/restore checks passed.

The disposable database measured **57,506,839 bytes** after the 9,500-person / 10,000-business opening fixture, with **43,573,248 bytes** fixture growth. BP03 population + residence schema growth was **212,992 bytes** and BP03 individual simulation schema growth was **532,480 bytes**. These are disposable PostgreSQL measurements, not Neon estimates. See [BP03 integrated opening world evidence](docs/implementation/test-evidence/BP03-integrated-opening-world-acceptance-0001.md).

Boundary: the 500 police-subset members in this structural fixture are counted as physically present, not as active police-service dossiers. Actual BP06 personnel, BP07 careers and BP08 unit assignments remain separate. The 9,000 resident-to-dwelling allocation is still candidate-only; this run did not materialise all residence/household rows or write production Neon data.

## BP03 integrated acceptance workflow — individual simulation coverage added (2026-11-27)

The SW-DB-001 disposable world workflow now executes all four BP03 individual-simulation transaction acceptance scripts immediately after applying proposals 0036–0039: tier progression and irreversible case-relevance promotion, sourced/conflicting attribute claims, event-bounded person knowledge, and effective-dated routines with sourced movement. Each script is also included in the workflow path filters so changes to an acceptance contract trigger the integrated disposable run. These tests execute in the disposable PostgreSQL service and roll back their test transactions; this workflow change does not write to production Neon.

The preceding run [46043958824](https://github.com/Joshuaogri/saltwater/actions/runs/46043958824) was cancelled during the BP02 operational-geography import. Its Python regression job passed, but the disposable database job did not reach the BP03 acceptance steps; no integrated database pass is claimed from that run. The workflow update is committed on main as [4b2a174](https://github.com/Joshuaogri/saltwater/commit/4b2a174c594b59c303be6d198865fc9ec635b5ff). The next run will provide the integrated result.

## BP03 resident identity crosswalk and repeat-run integrity — verification in progress (2026-11-27)

The disposable BP03 residence materialiser now resolves each of the 9,000 civilian candidates through its stable `SWCIV-######` reference to the corresponding existing fixture person key. It updates those existing canonical person profiles with sourced profile-history events, preflights all candidate names against the global SW-UNS exact/near-duplicate registry, and reserves each canonical name before linking the person to the allocation's BP02 address. It does not create additional people or alter the separate 500-person police-subset cohort.

The idempotent repeat path now checks the full 9,000-row identity crosswalk, exact person names and source references, distinct people and dwelling units, current permanent residences against active BP02 addresses, usual-resident status, active canonical name reservations, and preservation of all 500 police-subset people. The integrated workflow invokes the materialiser twice so the second invocation exercises these checks rather than treating matching row counts as sufficient evidence.

The latest integrated disposable run is [46048619576](https://github.com/Joshuaogri/saltwater/actions/runs/46048619576); its Python regression job passed, while the PostgreSQL job is still building the BP02 operational geography package before it can reach the resident materialisation steps. The BP03 Gemini review is running in [46048619487](https://github.com/Joshuaogri/saltwater/actions/runs/46048619487). An earlier Gemini attempt ended with the API's `RESOURCE_EXHAUSTED` capacity response and produced no review report; the current attempt has not yet produced a report. No production Neon data has been written, and no BP03 residence-materialisation pass is claimed yet.

## BP03 focused opening identity registry acceptance — passed (2026-11-27)

The dedicated disposable PostgreSQL workflow [46060309607](https://github.com/Joshuaogri/saltwater/actions/runs/46060309607) passed both the 500-person police and 9,000-person civilian SW-UNS identity acceptance tests on commit `04ae2929afd8c60ae332251399f8e2e1e01521f5`. The civilian test verified the source manifest, unique normalized candidate names, no normalized-name overlap with the police cohort, set-based authoritative registry preflight, canonical reservation counts and transaction rollback. The duplicate-name negative case was rejected as expected. This is focused disposable identity evidence only: it does not prove resident-to-dwelling materialisation, and it did not write production Neon.

The follow-up trigger correction is committed on `main` as [d1ea709](https://github.com/Joshuaogri/saltwater/commit/d1ea7093d611c2bf8df85eccc90fc4f0b10a27bd), ensuring registry SQL and materialiser changes trigger the BP03 identity workflow. Its rerun [46060745398](https://github.com/Joshuaogri/saltwater/actions/runs/46060745398) also passed on that commit: all 500 police and all 9,000 civilian identity tests succeeded. The integrated SW-DB-001 residence materialisation and replay proof remains pending.

## BP03 individual-simulation disposable acceptance — passed (2026-11-27)

The PostgreSQL portion of SW-DB-001 run [46060435097](https://github.com/Joshuaogri/saltwater/actions/runs/46060435097) has passed the BP03 proposal 0036–0039 acceptance steps: tier progression and irreversible police-relevance promotion, sourced/conflicting attribute claims, event-bounded person knowledge, and effective-dated routines with sourced movement. The same run's Python regression job passed 28/28. The integrated job was still building the current BP02 operational geography package and had not yet reached residence integration or the 9,000-person materialiser; no full SW-DB-001 pass is claimed.

## BP03 residence integration — passed (2026-11-27)

The disposable PostgreSQL job in [SW-DB-001 run 46060435097](https://github.com/Joshuaogri/saltwater/actions/runs/46060435097) has now passed BP03 individual simulation acceptance (proposals 0036–0039), the full BP02 operational geography package build/import, BP04-01 and BP04-02 schema growth measurements, and **BP03 residence integration acceptance**. Its Python regression job also passed 28/28. The run is now provisioning the deterministic opening population and business fixture. Full-scale resident materialisation, tampered-dwelling replay rejection, idempotency, backup/restore, capacity and final reconciliation have not yet run; BP03 is not marked complete.

## BP03 Gemini independent review — completed (2026-11-27)

The active-blueprint engineering review [run 46061236478](https://github.com/Joshuaogri/saltwater/actions/runs/46061236478) completed successfully and produced the artifact `gemini-saltwater-project-review-46061236478`. Gemini was explicitly assigned **BP03 — Population and Individual Simulation**. It reviewed 27 changed files across 13 focused slices, including population accounting and historical cap enforcement (superseded by SW-CANON-003), SW-UNS identity registry, residence and household linkage, individual simulation tiers, routines/movement, knowledge and sourced attributes, candidate identity/dwelling allocation, and the disposable resident materialiser.

The report found **no confirmed defects** in the reviewed BP03 scope. It supports the architectural review of the candidate data and runtime code, but explicitly states that it is independent review evidence—not proof of test execution or live production inspection. Its recommendations include continued disposable integration verification of candidate-to-canonical identity foreign keys and downstream BP06 links. The integrated SW-DB-001 run [46060435097](https://github.com/Joshuaogri/saltwater/actions/runs/46060435097) has passed 25 of 33 PostgreSQL steps; the 9,000-resident materialisation and tampered-dwelling replay rejection are currently running. Resident idempotency, latency, backup/restore, historical population-boundary concurrency and final reconciliation remain pending. No BP03 completion is claimed, and production Neon remains untouched.


## BP03 opening identity registry acceptance — latest rerun passed (2026-11-27)

The dedicated disposable PostgreSQL workflow [46076437297](https://github.com/Joshuaogri/saltwater/actions/runs/46076437297) passed on commit `59cb251c48213ae90764ef38b53aaa34a96fa6c4`. It validated all 500 opening police identities and all 9,000 civilian candidates against SW-UNS. The civilian test verified the committed manifest hash, 9,000 unique normalized names, no police-cohort overlap, batch preflight, 9,000 canonical reservations, and rejection of a duplicate-name negative case. Both test transactions were rolled back. The civilian test completed in 105.073 seconds. This is disposable identity acceptance only; it does not prove full resident-to-dwelling materialisation or authorise production writes.

The same commit separates exact-name and trigram-similarity registry candidate joins to avoid combining equality and similarity in one OR join predicate. The identity acceptance passed with that SQL change; no comparative query-plan or timing claim is made. The integrated SW-DB-001 and PKG-001 database workflows and the active BP03 Gemini solution workflow remain in progress; their final results are not claimed here.


## BP03 Gemini engineering review — completed with findings rejected where unsupported (2026-11-27)

Gemini completed all 13 focused BP03 review slices in [run 46076437303](https://github.com/Joshuaogri/saltwater/actions/runs/46076437303) and produced [review artifact 15235726422](https://github.com/Joshuaogri/saltwater/actions/runs/46076437303/artifacts/15235726422). The configured primary model was repeatedly at capacity, so the workflow completed the slices using its `gemini-3.5-flash-lite` fallback. The report is therefore treated as advisory, not as a verified engineering diagnosis.

The report contains stale or invented schema/table names, proposes population arithmetic inconsistent with the adopted 9,000 civilian + 500 police-subset = 9,500 opening cohort, and recommends re-adding safeguards already present in the source. For example, Gemini's proposed generation-batch existence guard is already enforced inside `sw_names.reserve_name`; the current resident acceptance also sets the transaction-local batch context and verified all 9,000 reservations. Its suggested replacement population triggers and fallback clock behaviour are not supported by evidence and were not applied. No Gemini patch was merged. ChatGPT independently checked these points against current `main` source and the passing disposable identity acceptance. The review artifact is retained as collaboration evidence, not BP03 approval or completion evidence.


## BP02 operational geography source package — disposable validation passed (2026-11-27)

The independent PostgreSQL 18.7 migration workflow [46077021078](https://github.com/Joshuaogri/saltwater/actions/runs/46077021078) passed on commit `2e3a3333189da4bebb6112b9f78e3833f8616c37`. It built release `SW-GEO-V1` as a deterministic source archive (2 source files; 596,679 uncompressed bytes; 25,963 compressed bytes; SHA-256 `a5c711098f9205015e82e6c82102866233ff31c0af6f8edad731a9975994ede8`). Repeating the package operation produced zero database growth (8,615,615 bytes before and after). The workflow explicitly reported `operational_geography_promoted=false` and `release_scope=SOURCE_ARCHIVE_ONLY`; this validates reproducible packaging and idempotency only, not a live operational geography promotion or dispatch-ready road network.


## BP04 business registry audit and BP04-01 disposable acceptance — fixes committed (2026-11-27)

The BP04 business registry audit now reads the existing compressed canonical business registry and expands its columnar representation before auditing it. This avoids rebuilding the full property world just to run an integrity audit. The audit still checks 10,000 business identities, establishment and occupancy links, lifecycle consistency, and public-name uniqueness; it does not reserve names persistently or create people.

The first direct-load attempt exposed that the compressed file is stored in columnar form. Commit `0bfc2b20` corrected the test adapter to expand that representation before running the audit. Separately, commit `6d157295` restored the BP04-01 geography fixture and SQL acceptance execution in the disposable SW-DB-001 workflow after its contract test caught that the workflow only referenced the fixture in its path filter.

PKG-001 disposable PostgreSQL validation [run 46078386662](https://github.com/Joshuaogri/saltwater/actions/runs/46078386662) passed both jobs on commit `0bfc2b20`: the Python regression job passed 40 steps/tests and the disposable PostgreSQL job passed all 19 execution steps, including BP12 schema/runtime boundary checks, representative 1,000-person storage measurement, NPC dispatch against canonical BP05/BP08 records, and the integrated database smoke check. This is disposable validation; no production Neon records were changed.

The latest SW-DB-001 run [46078348599](https://github.com/Joshuaogri/saltwater/actions/runs/46078348599) has passed its Python regression job (28 steps/tests), including BP04-01 and BP04-02 contract checks. Its disposable PostgreSQL job has passed BP03 individual simulation acceptance and is still building the BP02 operational geography package; BP04 SQL acceptance and BP03 residence integration have not yet completed in this run. No full SW-DB-001 pass or full resident materialisation is claimed.


### BP03 attribute-claim replay concurrency guard (2026-11-27)

Gemini's focused BP03 review artifact for commit `9d257fb` contained many stale or unsupported suggestions (including already-implemented household structures, speculative migration rewrites, and incorrect population arithmetic). One narrow issue was independently verified in `db/proposals/0039_bp03_person_attribute_claims.sql`: the function locked the target person row but performed its globally unique `source_ref` replay lookup without serializing calls that use the same source reference for different people. Concurrent cross-person calls could therefore race into the unique constraint instead of producing the function's intended deterministic replay/conflict result.

Fixed on `main` by acquiring a transaction-scoped advisory lock derived from the namespaced source reference before the lookup. Added disposable SQL acceptance for a cross-person source-reference collision. This preserves global uniqueness and does not weaken the claim constraints. Validation is running in BP03 Individual Simulation Acceptance run [46079454252](https://github.com/Joshuaogri/saltwater/actions/runs/46079454252), PKG-001 run [46079458434](https://github.com/Joshuaogri/saltwater/actions/runs/46079458434), and migration validation [46079458432](https://github.com/Joshuaogri/saltwater/actions/runs/46079458432). No pass is claimed until those runs complete.


## BP04 persistent business-name reservation — 20,000-name disposable acceptance passed (2026-11-28)

PKG-001 run [46120150588](https://github.com/Joshuaogri/saltwater/actions/runs/46120150588) completed successfully on `main`. The disposable PostgreSQL 16 job passed all 19 execution steps, including the 20,000-name business reservation acceptance, canonical NPC dispatch integration and final database smoke check. The Python regression job also passed all 36 steps.

The dedicated PostgreSQL test ran 10 tests in 1,043.796 seconds. Its bulk test inserted the canonical 10,000-business source into disposable `sw_property.business`, recorded the deterministic generation manifest, preflighted all 20,000 trading/legal public names against the existing shared reservation namespace and within-batch near-duplicates, and persistently reserved all 20,000 names in bounded transactions. The suite verified stable text business IDs, advisory-lock ordering, exact global collision rejection, idempotent retries, trading/legal namespace collision rejection, near-duplicate review rejection, Python/PostgreSQL similarity agreement, unknown-business fail-closed behaviour and transaction rollback. The intentionally rejected collision/near-duplicate/unknown-owner probes appear as PostgreSQL ERROR log entries but their corresponding tests passed; they are expected negative-path assertions, not workflow failures.

The NPC dispatch integration test passed and confirmed a vacant establishment does not fabricate a dispatch crew. The final smoke check confirmed the disposable database contained 1,000 people and the runtime, naming registry and population-counter relations were present. No production Neon write, production name reservation, operational geography promotion or production seed occurred.

**Acceptance interpretation:** the dedicated persistent BUSINESS adapter and 20,000-name bulk reservation test now pass in disposable PostgreSQL. AC-A04 remains PARTIAL pending the broader adopted-canon namespace inventory and complete global duplicate/near-duplicate reconciliation required by the criterion. AC-A01 remains PARTIAL pending the remaining record-level validity, lifecycle-count and branch/brand/alias anti-inflation evidence. AC-G03 remains NOT VERIFIED: this run proves correctness at 20,000 reservations but does not establish a reproducible query latency/throughput budget. The 17m23s test duration is recorded as a performance observation, not silently treated as an acceptable query budget.


### BP04 ownership and tenancy temporal gap analysis (2026-11-28)

Reviewed the existing tenure and title/lifecycle generators and retained their completed foundations. The focused gap analysis records missing agreement execution events, append-only agreement lifecycle history, expiry-with-continuing-occupancy acceptance, event-backed renewal, explicit subletting/shared occupancy controls, and transfer-with-continuing-tenancy integration. It also separates the historic 1,232-source-agreement reconciliation from generated fictional game-world agreements so missing counterparties or execution dates are not fabricated. See [BP04 ownership and tenancy temporal gap analysis](docs/implementation/BP04-ownership-tenancy-temporal-gap-analysis-2026-11-28.md). This is a targeted implementation plan, not a BP04 completion claim; validation remains disposable-PostgreSQL-only with no production Neon writes.



### BP04 agreement lifecycle history — implementation on main (2026-11-28)

Added a generated append-only `agreement_event_history` projection to the existing property-tenure generator. Each canonical fictional agreement receives a baseline-registration event and commencement event; historical agreements with a defined expiry year also receive an expiry event. Event identifiers are deterministic and unique by agreement/event type. Execution dates remain explicitly `null` with `not_recorded` status; generated commencement/expiry years are marked as year-precision fictional canon, not signing evidence. The output summary reports event totals and confirms zero recorded execution dates. Existing agreement, occupancy and property relationships remain the source projections; no duplicate property model, person, population or financial records are created.

Added regression tests for event coverage/uniqueness, explicit unknown execution dates, and the invariant that expiry of a historical agreement does not automatically end the current physical occupancy. Added the test suite to the PKG-001 Python CI job. Commits: generator `2a6165d`, tests `9c07b51`, CI `cfa9f1b`. Validation is pending in [PKG-001 run 46121990491](https://github.com/Joshuaogri/saltwater/actions/runs/46121990491) and the property build workflows. This is an initial event-history foundation, not yet the complete runtime transition service for renewals, variations, assignments, subletting or termination. No production Neon write was made.


## BP04 explicit physical occupancy handover — disposable acceptance passed (2026-11-28)

Migration `0018_bp04_occupancy_handover.sql` adds an append-only handover event and a transaction that moves a business unit from its outgoing physical occupant to an incoming occupant without conflating the handover with lease execution, assignment or property title transfer. It closes the prior occupancy and primary business-unit link, creates the incoming occupancy and link, and records actor/source/evidence/idempotency provenance. The writer rejects a handover when an active subletting relationship or another current occupant remains, and serializes handovers on the unit record.

The 95-table BP04 schema/archive workflow [46125032346](https://github.com/Joshuaogri/saltwater/actions/runs/46125032346) passed on PostgreSQL 16 and 18. Its agreement-event acceptance exercised blocked and successful handover, prior/new occupancy and link state, legal-agreement separation and exact replay. The workflow also passed archive-only import and repeat-import storage stability. Migration checksum/schema validation [46125032349](https://github.com/Joshuaogri/saltwater/actions/runs/46125032349) passed. These are disposable database results only; no production Neon migration or data write occurred.

BP04 remains in progress. Broader cross-register and concurrent-writer acceptance, business registry reconciliation, global adopted-name inventory, query performance budgets and other outstanding criteria remain open.


## BP04 subletting lifecycle concurrency

Added migration `0025_bp04_subletting_end_start_serialization.sql` and real two-session start/end interleaving acceptance. The existing 100-table PostgreSQL 16/18 disposable workflow now runs the new tests. CI validation is pending; BP04 remains in progress and no production Neon changes have been made.


## BP04 subletting lifecycle concurrency — 2026-11-28

Migration `0025_bp04_subletting_end_start_serialization.sql` makes subletting termination acquire the physical-unit lock before the relationship row, matching the start writer's lock order. New two-session acceptance covers exact start replay racing an end and a new subletting start racing the prior relationship's end. The disposable PostgreSQL 16/18 workflow now includes these tests. CI validation is pending; no pass is claimed. BP04 remains in progress. No production Neon write was made.


## BP04 subletting end/start serialization — disposable acceptance passed (2026-11-28)

Migration 0025 makes subletting termination lock the physical unit before the relationship row. Migration 0026 also makes exact start replays acquire that same unit lock before returning prior state, preventing a stale `active` replay from racing a concurrent end. Two-session tests cover (1) exact start replay versus end and (2) new start versus prior relationship end at the same effective tick, on both PostgreSQL 16 and 18. Both versions passed the complete 100-table schema/archive workflow, including the new interleavings, 10k lookup benchmark, archive import, gameplay lookup and repeat-import storage stability: [workflow https://github.com/Joshuaogri/saltwater/actions/runs/46141933273]. No production Neon write occurred. AC-C03/C04 remain PARTIAL because broader third-party occupancy types and the independent NPC role matrix are still outstanding.


## BP04 requested NPC integration batch — cleared on 2026-11-28

The requested remaining work was implemented directly on `main` and passed the complete disposable PostgreSQL 16/18 workflow: [run 46142915466](https://github.com/Joshuaogri/saltwater/actions/runs/46142915466).

- **Subletting start/end concurrency:** migrations 0025–0026 enforce unit-first serialization for ends and exact replays; real two-session interleavings pass.
- **Third-party occupancy and NPC roles:** migration 0027 adds business, organisation and BP03-person occupancy references plus explicit third-party use relationships and immutable lifecycle events. Distinct owner/landlord, tenant, operator and occupant roles are tested.
- **BP03/BP33 staffing:** migration 0030 adds NPC employment records in `sw_hr`; BP04 staff-role links resolve to BP03 person IDs and BP33 employment IDs. One NPC can hold multiple jobs while counting once in population.
- **BP34 rent/payment separation:** migrations 0031–0032 add rent schedules, charges, payments, allocations and derived balances in `sw_finance`. Partial payment, full settlement, idempotent replay and overpayment rejection pass; finance postings do not mutate BP04 agreements or physical occupancy.
- **Organisation/facility/healthcare/transport:** migration 0028 adds facility/service profiles, healthcare capability metadata, BP02 route/stop and BP37 timetable references, fleet/accessibility metadata, dependencies and append-only disruption events.

The complete run also passed the 110-table BP04 schema/archive acceptance, 10k lookup benchmark, all 14 compressed source archives, gameplay lookup and repeat-import storage stability on both PostgreSQL versions. No production Neon writes were made. The five requested workstreams are cleared; the wider BP04 48-criterion audit remains IN_PROGRESS for unrelated outstanding criteria.


**BP04 management-role audit — 2026-11-28:** the runtime audit now reports direct-owner and third-party management coverage by generated property unit class. All 15 focused property-tenure tests passed in [workflow 46146300199](https://github.com/Joshuaogri/saltwater/actions/runs/46146300199). This adds role-coverage evidence without changing the canonical tenure archive. AC-C01 remains PARTIAL pending independent landlord/title-holder and occupant/tenant combinations and full database-level cross-register coverage.


## BP04 non-owner landlord authority — database acceptance passed (2026-11-28)

Migrations 0033–0034 add explicit title-holder-granted letting authority for head-lessees and other authorised non-owner landlords. Disposable PostgreSQL acceptance [46147360337](https://github.com/Joshuaogri/saltwater/actions/runs/46147360337) passed: valid head-lessee and direct-owner agreements are accepted; missing, wrong-grantor, wrong-unit and out-of-term authority are rejected; authority grant events cannot be updated or deleted. AC-C01 remains PARTIAL until independent landlord/title-holder combinations are generated and imported into the canonical tenure graph and the wider occupant/tenant matrix is covered. No production Neon writes were made.


## BP04 canonical independent landlord roles — 2026-11-28

The canonical property-tenure generator now creates 8 independent head-lessee organisations, 8 title-holder-granted letting authorities and 8 immutable grant events. 1,821 of the 10,000 current business agreements identify an authorised non-owner landlord; the remaining agreements retain the title holder as landlord. The 19-test property-tenure generator suite passed [run 46148027844](https://github.com/Joshuaogri/saltwater/actions/runs/46148027844). Disposable PostgreSQL 16/18 migration and schema acceptance, including the letting-authority guard and concurrent title-transfer cleanup, passed [run 46148246368](https://github.com/Joshuaogri/saltwater/actions/runs/46148246368). AC-C01 remains PARTIAL pending broader occupant/tenant role combinations and typed-import acceptance. The full compressed property-stack rebuild remains in progress. No production Neon writes were made.


## BP04 AC-D03 — operational availability separated from schedules (2026-11-28)

Migrations 0035–0036 add event-derived operational-state views for facilities/services and businesses/establishments. Planned business opening hours and BP37 timetable references are not treated as proof of actual opening or service. Actual status remains unknown until an operational event is recorded; temporary closures, restoration/reopening and capacity changes are separately recorded in immutable event history. Disposable PostgreSQL 16/18 acceptance across seven facility/provider classes and seven business sectors passed [run 46149069870](https://github.com/Joshuaogri/saltwater/actions/runs/46149069870). AC-D03 is now PASS. No production Neon writes were made.


## BP04 lifecycle attribution — acceptance pending (2026-11-28)

- Added migration `0038_bp04_lifecycle_attribution.sql` with a property lifecycle append writer that requires actor, reason, source, effective tick, recorded tick, evidence class and idempotency key.
- Added reason and evidence-class fields to business operational events; existing actor/source/effective/recorded fields remain mandatory.
- Added disposable PostgreSQL acceptance for property event attribution, exact idempotent replay, business event attribution and rejection of blank reasons.
- Acceptance workflow: [run 46175627659](https://github.com/Joshuaogri/saltwater/actions/runs/46175627659) — pending at documentation time.
- This is source implementation and disposable-database testing only; no production Neon migration or write has occurred.


## BP04 AC-F07 hidden-truth firewall — partial acceptance (2026-11-28)

The central hidden-truth authorization gate now has a passing regression suite: exact player-only lowercase `bingo` reveal, denial for non-player principals, default-deny across ordinary information surfaces, and audit records that exclude protected fixture payloads. Python regression workflow [46175832366](https://github.com/Joshuaogri/saltwater/actions/runs/46175832366) passed. Retained evidence: [BP04 AC-F07 firewall evidence](docs/implementation/test-evidence/BP04-hidden-truth-firewall-acceptance-0001.md). AC-F07 is PARTIAL, not PASS, until every live query, map, notification, report, export, cache, NPC and AI-context route is integrated and hidden truth is isolated from ordinary storage/telemetry. The strict 48-criterion snapshot is 25 PASS / 18 PARTIAL / 1 BLOCKED / 4 NOT VERIFIED / 0 FAIL. No production Neon writes occurred.


## BP04 48-criterion traceability register — partial acceptance (2026-11-28)

Added [the complete 48-row BP04 criterion-to-test traceability register](docs/implementation/BP04-criterion-to-test-traceability-register-2026-11-28.md). Every criterion now has an explicit requirement, implementation/test artefact, available workflow/evidence reference and current state; gaps are labelled rather than assumed complete. AC-G05 advances from BLOCKED to PARTIAL. Current strict audit snapshot: **25 PASS / 19 PARTIAL / 0 BLOCKED / 4 NOT VERIFIED / 0 FAIL**. This is an evidence index, not a claim that every criterion has passed.


## BP04 stock, supplier disruption and lifecycle acceptance — passed (2026-11-28)

AC-E04, AC-E05 and AC-E06 now PASS. Disposable PostgreSQL 16 and 18 workflow [46176213303](https://github.com/Joshuaogri/saltwater/actions/runs/46176213303) passed stock movement reconciliation (65 units on hand), supplier causal-event/dependency linkage, and attributed property/business lifecycle events with exact idempotent replay. Retained evidence: [BP04 stock/supplier/lifecycle acceptance](docs/implementation/test-evidence/BP04-stock-supplier-lifecycle-acceptance-0001.md). The traceability register has been updated. Current strict audit snapshot: **28 PASS / 19 PARTIAL / 0 BLOCKED / 1 NOT VERIFIED / 0 FAIL**. No production Neon writes occurred.


## BP04 business presence inference — AC-F03 passed (2026-11-28)

AC-F03 now PASS. Disposable PostgreSQL 16/18 workflow [46176623269](https://github.com/Joshuaogri/saltwater/actions/runs/46176623269) verified that seven businesses with registration/address records but no operational observations generate no operational events and remain `unknown` / `not_observed`. Registration and address therefore do not establish actual or historical trading. Retained evidence: [BP04 business presence inference acceptance](docs/implementation/test-evidence/BP04-business-presence-inference-acceptance-0001.md). Current strict audit snapshot: **29 PASS / 18 PARTIAL / 0 BLOCKED / 1 NOT VERIFIED / 0 FAIL**.


## BP04 duplicate candidate review — AC-G01 passed (2026-11-28)

Added `find_duplicate_business_candidates` and `find_duplicate_organisation_candidates` to flag exact or high-similarity names for review without changing source records or automatically merging identities. Organisation-specific audit workflow [46177834734](https://github.com/Joshuaogri/saltwater/actions/runs/46177834734) and full Python regression workflow [46177830734](https://github.com/Joshuaogri/saltwater/actions/runs/46177830734), attempt 2, both passed. AC-G01 is PASS; retained evidence: `docs/implementation/test-evidence/BP04-duplicate-business-organisation-candidate-review-acceptance-0001.md`. Wider cross-register drift reconciliation remains under AC-G02.


## BP04 duplicate business candidate review — test passed (2026-11-28)

The BP04 business registry audit workflow [46176842709](https://github.com/Joshuaogri/saltwater/actions/runs/46176842709) passed all 26 tests, including candidate-only duplicate detection, invalid-threshold rejection, and proof that no source record is mutated or automatically merged. Retained evidence: [AC-G01 duplicate candidate review](docs/implementation/test-evidence/BP04-duplicate-business-candidate-review-acceptance-0001.md). AC-G01 remains PARTIAL because organisation-wide and all-register coverage is still open.


## BP04 historical incident-location immutability — AC-B06 passed (2026-11-28)

AC-B06 now PASS. The targeted BP12 incident acceptance step in [workflow 46176507394](https://github.com/Joshuaogri/saltwater/actions/runs/46176507394) completed successfully: historical incident-location updates/deletes are rejected, and the history reader preserves the original description and location/address references. Retained evidence: [AC-B06 historical incident-location acceptance](docs/implementation/test-evidence/BP04-historical-incident-location-immutability-acceptance-0001.md). The complete PKG-001 workflow [46176507394](https://github.com/Joshuaogri/saltwater/actions/runs/46176507394) has since passed, including 20,000-name reservation, NPC dispatch and integrated smoke checks. Current strict audit snapshot: **31 PASS / 17 PARTIAL / 0 BLOCKED / 0 NOT VERIFIED / 0 FAIL**.


## BP04 register drift reconciliation — AC-G02 strengthened (2026-11-28)

Added explicit `registry_reconciliation` and expanded `spatial_lineage` reporting to the BP04 business registry audit. The report exposes business/establishment/occupancy-link counts, distinct identity counts, lifecycle/orphan/occupancy drift counters, canonical property-world register counts, resolved business/property relationships and unresolved/drift totals. Tests are running in [workflow 46177103139](https://github.com/Joshuaogri/saltwater/actions/runs/46177103139). AC-G02 remains PARTIAL until organisation/facility and wider all-register reconciliation are included.


## BP04 business/property drift report — targeted tests passed (2026-11-28)

The BP04 business registry audit [workflow 46177114882](https://github.com/Joshuaogri/saltwater/actions/runs/46177114882) passed all 28 tests. The new reconciliation report validates 10,000-business identity counts, establishment/occupancy-link totals, lifecycle/orphan/occupancy drift, canonical property-world register counts and resolved spatial relationships, with zero unresolved relationships or drift in the accepted dataset. Retained evidence: [business/property register drift reconciliation](docs/implementation/test-evidence/BP04-business-property-register-drift-reconciliation-0001.md). AC-G02 remains PARTIAL pending organisation/facility and wider all-register coverage.


BP04 AC-D04 progress: migration `0039_bp04_facility_dependency_impact_projection.sql` adds a read-only facility-service dependency impact view. It carries provider event identity and provenance into the affected facility-service view without fabricating consumer events or changing authoritative service state. The single-player property enquiry now reads and displays the impact view; existing migration/schema validation is pending. Production Neon has not been migrated.


BP04 AC-F01 progress: the read-only gameplay lookup now reads six canonical BP04 archives and builds property/business dossiers spanning occupancies, physical access, utility connections, building systems, meters, and facilities contracts/schedules. Police inspection exposes those record types through the officer-authorised access adapter. Business enquiries now read BP33 employment records joined to BP03 person names through a fresh read-only connection; property enquiries include staff from linked businesses. Staff identities remain BP33-owned.


BP04 AC-F04 is now PASS. Lookup records expose origin/assertion classification, source lineage and explicit uncertainty; property/business enquiries display it. The [BP04 provenance and uncertainty standard](docs/implementation/BP04-provenance-and-uncertainty-standard.md) distinguishes documented sources, generated fictional canon, gameplay events, claims/disputes, estimates, observations, unobserved states and derived summaries without inferring missing facts.


### BP04 final source/gameplay acceptance — 2026-11-28

BP04 is **COMPLETE — 48/48 criteria PASS** for the accepted source/gameplay release. The final storage measurement used the existing [113-table PostgreSQL 16/18 typed import workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46184145127): 14 datasets, 109 collections, 1,978,514 source rows, and repeat-import storage growth of 1,171,456 bytes (PG16) / 1,163,264 bytes (PG18), both below the 2 MiB allowance. See the [retained G04 measurement](docs/implementation/test-evidence/BP04-typed-relational-storage-measurement-acceptance-0001.md), [48-criterion audit](docs/implementation/BP04-strict-acceptance-audit-2026-11-26.md), and [traceability register](docs/implementation/BP04-criterion-to-test-traceability-register-2026-11-28.md). No production Neon writes were made; deployment remains separate.


## BP03 individual simulation migration 0052 (2026-11-28)

Migration `0052_bp03_individual_simulation_promotion.sql` is committed on `main` (12,964 bytes / 0.013 MB). It initializes each newly created canonical person at simulation detail tier 0, keeps immutable tier history, supports controlled tier changes and permanent police-relevance promotion to tier 3. Tier 3 cannot be downgraded. Actor/trigger/reason/source provenance is retained. Fixed-search-path SECURITY DEFINER trigger/writers are restricted to named command-role entry points; the read-only role receives reporting SELECT. A strict empty-person preflight requires this migration to be installed before any population import or recruit creation. Static source review only; no PostgreSQL execution and no production Neon write.

Current working SQL package: **250,034 bytes / 0.250 MB**. Accepted BP03 compressed data: **511,826 bytes / 0.512 MB**. Combined source package: **761,860 bytes / 0.762 MB**. Projected Neon storage growth is not measured; production upload remains **0 MB**. Three proposal conversions remain: 0037–0039 (planned migrations 0053–0055).


## BP03 person routines and movement migration 0053 (2026-11-28)

Migration `0053_bp03_person_routines_and_movement.sql` is committed on `main` (15,435 bytes / 0.015 MB). It adds sourced person routine schedules, successor/version history and append-only movement events, with effective simulation ticks, chronology checks, idempotent replay, actor/source/reason provenance and fixed-search-path SECURITY DEFINER writers. A successor routine does not replace its predecessor in the current view until its effective tick. Verified movement requires confidence 1. Location references remain opaque canonical references; a typed BP02 location crosswalk is still required for full gameplay validation. Static source review only; no PostgreSQL execution and no production Neon write.

Current working SQL package: **253,346 bytes / 0.253 MB**. Accepted BP03 compressed data: **511,826 bytes / 0.512 MB**. Combined source package: **765,172 bytes / 0.765 MB**. Actual/projected Neon storage growth is not measured; production upload remains **0 MB**. Two proposal conversions remain (0038–0039; planned migrations 0054–0055).


## BP03 person knowledge boundaries migration 0054 (2026-11-28)

Migration `0054_bp03_person_knowledge_boundaries.sql` is committed on `main` (**8,838 bytes / 0.009 MB**). It records observed, received and inferred knowledge with opaque information references, source event/person provenance, acquisition/recording ticks, confidence and actor/reason attribution. It prevents knowledge acquisition before its source event or after the current simulation tick, requires a living recipient, and supports append-only, idempotent sourced records. It does not store protected information payloads or itself grant NPCs access to those payloads; authenticated actor checks and the information-reference access firewall remain gameplay/runtime responsibilities. Static source review only; no PostgreSQL execution and no production Neon write.

Current working SQL package: **255,598 bytes / 0.256 MB**. Accepted BP03 compressed data: **511,826 bytes / 0.512 MB**. Combined source package: **767,424 bytes / 0.767 MB**. Actual/projected Neon storage growth is unmeasured; production upload remains **0 MB**. One proposal conversion remains (0039; planned migration 0055).


## BP03 person attribute claims migration 0055 — migration source sequence complete (2026-11-28)

Migration 0055 (db/migrations/0055_bp03_person_attribute_claims.sql) is committed on main (10,539 bytes / 0.011 MB). It records sourced claims about person attributes with explicit status (confirmed, estimated, reported or disputed), confidence, source event, effective/recorded ticks, actor and reason. Claims are immutable; corrections are new claims with optional same-person/same-attribute supersession. The writer enforces source chronology, rejects future-effective claims and conflicting idempotent replays, and permits only one successor per claim. The current-claims view keeps a prior claim visible until its successor becomes effective; unresolved competing claims are not silently collapsed. Static source review only; no PostgreSQL execution and no production Neon write.

The planned BP03 production migration source sequence 0040–0055 is now authored on main; production deployment has not occurred. A consolidated dependency/security review and disposable PostgreSQL execution remain necessary before proposing the exact production operation. Existing integration caveats include BP02 typed location validation for routines/movement, additional SW-UNS domain adapters, authenticated information-access enforcement, and BP37 schedule-claim recovery. These are not claimed complete by migration 0055.

Migrations 0040–0055: 258,443 bytes / 0.258 MB. Remaining proposal conversions: 0. Accepted BP03 compressed data: 511,826 bytes / 0.512 MB. Combined source package: 770,269 bytes / 0.770 MB. Actual/projected Neon storage growth is unmeasured; production upload remains 0 MB.


## BP03 deployment-readiness audit — 2026-11-28

The consolidated read-only audit is recorded at docs/implementation/BP03-deployment-readiness-audit-2026-11-28.md. **BP03 is not ready for production deployment or population import.** Live neondb is 16,752,640 bytes / 16.753 MB; migration ledger versions 1–2 only; BP02 operational geography is present, while BP03 runtime/person and BP04 property relations are absent. The current migration source package (0040–0055) is 0.258 MB; compressed BP03 population data is 0.512 MB; combined source package is 0.770 MB. Production upload remains 0 MB.

Critical blockers: the BP04-labelled release workflow invokes the all-pending migration runner (which would attempt 0003–0055); runtime geography is not bridged to BP02 operational geography; SW-UNS person-name actor attribution is generic; BP03 relational population/household import is not yet deployable; BP37 schedule recovery and the NPC knowledge-access firewall remain incomplete. No production write has been made. See the audit document for the required remediation sequence.


## BP03 deployment preparation — follow-on remediation

Migration 0056 now authors the BP02-to-runtime geography identity bridge and fixes person-name actor provenance. It maps 4,914 existing BP02 source identities, validates hierarchy/location references and uses the actual authorising principal for police recruit naming. The source is 15,998 bytes / 0.016 MB; migrations 0040–0056 total 0.274 MB; compressed BP03 data is 0.512 MB; combined source package is 0.786 MB. These are source sizes, not projected database growth. The migration has only received static review and has not been deployed or executed against PostgreSQL. Production upload remains 0 MB. BP03 is still **NOT READY**: the release workflow applies all pending migrations, population/household import remains incomplete, BP37 schedule recovery and NPC knowledge-access enforcement remain incomplete. See docs/implementation/BP02-runtime-geography-bridge-and-BP03-name-provenance-2026-11-28.md.


## BP04 bounded deployment and BP03 validation correction — 2026-11-28

The migration runner now supports `--through-version`. The manual BP04 production workflow is constrained to migrations **0003–0039** and verifies that no later migration was applied. It retains explicit release confirmation and a required restore-point reference. It has not been dispatched.

The disposable PostgreSQL 18 validation workflow now applies main migrations through 0049, installs and imports the approved BP02 operational geography package into the disposable database, then applies migrations 0050–0056. The first run exposed a PostgreSQL preflight defect in migration 0049: `to_regclass` was used to test for a function. This has been corrected to `to_regprocedure`. Migration 0056 now checks the accepted BP02 release approval and exact source row counts before bridging the 4,914 geography identities. The corrected validation run is queued; do not treat migration execution as verified until it succeeds.

Current migrations 0040–0056: **277,072 bytes / 0.277 MB**. BP03 compressed data: **511,826 bytes / 0.512 MB**. Combined source package: **788,898 bytes / 0.789 MB**. Actual Neon growth is unmeasured; production upload remains **0 MB**. BP03 is still **NOT READY** for production deployment or population import.


## BP03 deployment validation — latest corrections

The migration runner and BP04 workflow are bounded: BP04 production release stops at migration **0039**, with an exact ledger check. Migration 0049 now uses `to_regprocedure` for the SW-UNS function preflight and forwards the generation-batch ID into each canonical person name reservation. Migration 0052's apostrophe syntax error was corrected after disposable PostgreSQL identified it.

Migration 0056 pins the approved live BP02 production package hash `ee250551239292e16808eb2d063d54dd290a04d001ab2127f2dd3773686ecc10` and requires its production approval flag when targeting `neondb`. The current repository BP02 package build is marked unapproved (digest `941fbecf5f06d0f5b321dde91d39d5fcfd38c2bacdf947f7185fda9d8daf8839`) and must not be used to refresh production geography. Disposable tests are permitted to use the gameplay seed without production approval.

Migrations 0040–0056 total **277,072 bytes / 0.277072 MB**. BP03 compressed source data is **511,826 bytes / 0.511826 MB**. Combined source package is **788,898 bytes / 0.788898 MB**. Actual Neon growth is unmeasured; production upload remains **0 MB**. Latest disposable PostgreSQL 18 validation run [46195146627](https://github.com/Joshuaogri/saltwater/actions/runs/46195146627) has passed through migration 0049 and is still running its BP02 package/import stage. BP03 remains **NOT READY** for production deployment or population import.


## BP03 opening population import feasibility

The 9,000-person resident source can be imported through the canonical BP03 `create_person` and `set_person_residence` functions after the migration sequence is validated. The existing SW-DB-001 materialiser is disposable-only and must not be used in production. The 500 police-person candidates have no authoritative BP06 personnel category manifest yet; the tested 400/75/25 category split is fixture data only. Household materialisation is deferred because it requires typed BP04 residential records and an evidence-backed BP04/BP02 address crosswalk. All seed source flags remain `production_import_authorized=false`; production import remains disabled. See docs/implementation/BP03-opening-population-import-feasibility-2026-11-28.md.


## BP03 migration 0056 — SW-UNS geography naming boundary

The BP02 runtime bridge now registers SW-UNS canonical names only for districts, neighbourhoods and roads. Structured address labels and technical parcel/node/segment/access-point identifiers remain runtime display/reference data, not proper names. This corrects the near-duplicate rejection found in the disposable PostgreSQL 18 run. Migrations 0050–0055 had already passed; the latest validation run [46195729489](https://github.com/Joshuaogri/saltwater/actions/runs/46195729489) is testing the corrected 0056 migration. Migrations 0040–0056 total **277,072 bytes / 0.277072 MB**; BP03 data is **0.511826 MB**; combined source package **0.788898 MB**. Production upload remains 0 MB.


## BP05 — Police Architecture: user-directed service rules (2026-11-28)

The BP05 structural foundation already exists on `main`: 48 organisational components (one department, four command portfolios, 12 divisions and 31 units), 47 parent reporting links, nine substantive ranks, 24 position definitions and 500 authorised posts. The full disposable PostgreSQL and Python regression passed in [workflow 45658350599](https://github.com/Joshuaogri/saltwater/actions/runs/45658350599). The 500 posts are initially vacant; this structure seed creates no people or personnel records.

The binding BP05 player/service rules are recorded in [the BP05 service rules and NPC operating contract](docs/implementation/BP05-service-rules-and-NPC-operating-contract-2026-11-28.md):

- The user is the only player; every other person is an NPC.
- NPCs act autonomously. Routine NPC activity does not require user approval or create artificial challenges.
- Compulsory police retirement occurs on completion of 35 years of service, with no rank or Chief exemption.
- Academy admission is allowed through age 35 inclusive; anyone older than 35 is ineligible.
- Police Chief selection checks service-year cohorts in order 35, 34, 33, 32, 31, 30; it interviews up to the three highest substantive-ranked candidates from the first non-empty cohort; performance cannot displace a higher rank from the shortlist. If all six cohorts are empty, the highest-ranked serving officer is selected.
- The Chief interview evaluates leadership/command, operational performance, integrity/professional conduct, decision-making, staff development/welfare, and strategic/administrative performance.

BP05 owns the structure and Chief-selection procedure. BP06/BP07 own authoritative service records and retirement enforcement; BP32 owns academy admission enforcement. These cross-blueprint enforcement checks remain to be implemented and tested. The policy is not represented as production-deployed. No production Neon writes were made.


## BP05 — NPC Police Chief selection runtime (2026-11-28)

Added `runtime/police_chief_selection.py`, a deterministic NPC decision function, and `tests/pkg001/test_police_chief_selection.py`. The selector checks service-year cohorts in order 35, 34, 33, 32, 31, 30, stops at the first non-empty cohort, shortlists the three highest substantive-ranked officers (or all available if fewer than three), and chooses the strongest interview performer. If all six cohorts are empty, it selects the highest-ranked serving officer. It excludes non-serving personnel, validates metric completeness/ranges, rejects duplicate identities, and uses stable tie-breakers.

The GitHub Actions disposable PostgreSQL workflow now also runs the pure selector unit suite on relevant changes. This is decision logic only: it does not yet load authoritative BP06/BP07 records or persist a Chief post appointment. Production Neon remains unchanged.


## BP05 — Historical command-authority resolution (2026-11-29)

Added `db/proposals/0045_bp05_historical_command_authority_resolution.sql`. Non-Chief succession now resolves BP06 service events, BP07 career status, substantive rank, post occupancy and direct reporting relationships at the requested simulation tick. Acting-command validation uses the same effective-time records for the appointee and authorising superior. The positive-path fixture verifies a future-effective promotion: the officer is excluded before tick 10 and eligible from tick 10. Focused disposable PostgreSQL acceptance passed in [workflow 46203979016](https://github.com/Joshuaogri/saltwater/actions/runs/46203979016). Historical BP03 life/scope status is still a separate dependency; current population status is not misrepresented as historical evidence. Production Neon remains unchanged.


## BP05 — Organisational command handover (2026-11-29)

Added `db/proposals/0046_bp05_organisational_command_handover.sql`. BP05 now has a dedicated append-only organisational command handover ledger and writer, separate from BP12 incident command handover. It supports substantive and acting command-post transitions, validates outgoing/incoming authority at the effective tick and a substantive superior authoriser, requires release/acceptance acknowledgements and responsibility transfer, records the decision/action registers and simulation event, and supports idempotent replay and historical post/tick lookup. Police Chief selection remains on its dedicated BP05 route. The NPC positive-path acceptance fixture now exercises both acting and substantive command handovers at tick 10, including acknowledgement, authoriser rejection, idempotent replay and BP35 event-work scheduling. Focused disposable acceptance passed in [workflow 46207279193](https://github.com/Joshuaogri/saltwater/actions/runs/46207279193); integrated PKG-001 validation remains pending. Production Neon remains untouched.


## BP37 — Time and Scheduling (2026-11-29)

BP37-01 tick-based scheduling is implemented and verified on disposable PostgreSQL. The runtime supports deterministic due ordering, one-off and interval schedules, expiry, claim tokens, idempotent registration, retryable failure, owner-domain handler dispatch and pause-aware execution. Python and disposable PostgreSQL acceptance passed in [workflow 45310150181](https://github.com/Joshuaogri/saltwater/actions/runs/45310150181); migration validation passed in [workflow 45310150194](https://github.com/Joshuaogri/saltwater/actions/runs/45310150194). The measured schedule schema growth was 131,072 bytes; the 1,001-row fixture measured 466,944 bytes including indexes and was rolled back.

BP37-02 has added configurable calendar cycles, reversible date/day-index conversion, versioned timezone offset histories, deterministic local-time conversion, and explicit detection of ambiguous/nonexistent local times. Its calendar, epoch, timezone, tick scale and civil-time policy remain configuration inputs, not assumed Saltwater canon. A read-only runtime clock projection now derives civil date/time and weekday from the committed `world_tick`, reports configuration versions and remains frozen during pause. The runtime clock also exposes a deterministic canonical JSON representation and SHA-256 fingerprint for the complete temporal configuration. The isolated CI workflow [46207078552](https://github.com/Joshuaogri/saltwater/actions/runs/46207078552) passed compilation and all 15 temporal tests.

Inspection confirmed BP-39 already persists the committed `world_tick` and `last_event_id` in its checkpoint manifest. BP37-03's persistence design is now recorded in [`docs/implementation/design-decisions/BP37-03-temporal-configuration-persistence.md`](docs/implementation/design-decisions/BP37-03-temporal-configuration-persistence.md): immutable temporal configuration ID/version/payload/fingerprint, a controlled event-audited active reference, and extension of the existing BP-39 checkpoint digest/validation/recovery. The existing clock and event watermarks remain authoritative; no duplicate clock or checkpoint mechanism is planned. This is a design milestone, not a completed database implementation.

BP-37 remains **PARTIAL**. Timestamp provenance and uncertainty, durable temporal configuration records, checkpoint integration, recovery, versioned recurrence/exception semantics, occurrence history and the remaining division-level acceptance tests are outstanding. The 130 BP-37 acceptance criteria have not been executed as a complete suite. BP-38 must not begin until BP-37 is complete. No production Neon write occurred; production Neon remains read-only.


## BP07 — Sequential post occupancy (2026-11-29)

Added `db/proposals/0047_bp07_sequential_post_occupancy.sql` to resolve authorised-post occupancy by effective simulation tick, reject overlapping career post appointments, and support successor appointments after a predecessor's recorded end. This is the BP07 dependency required to test substantive BP05 organisational command handovers without treating a filled post as permanently unavailable. Focused BP05 disposable acceptance passed in [workflow 46207279193](https://github.com/Joshuaogri/saltwater/actions/runs/46207279193); integrated PKG-001 validation remains pending. Production Neon remains untouched.


## BP08 — Effective-tick unit membership (2026-11-29)

Added `db/proposals/0048_bp08_effective_unit_membership.sql`. Unit memberships now follow BP07 career-post appointment intervals, reject overlapping post/person primary memberships, and calculate current readiness using the current simulation tick. This supports substantive command handover without duplicate unit-post membership. Focused BP05 disposable acceptance passed in [workflow 46207279193](https://github.com/Joshuaogri/saltwater/actions/runs/46207279193); integrated PKG-001 validation remains pending. Production Neon remains untouched.


## BP05 — Effective-tick handover dispatch (2026-11-29)

Added `db/proposals/0049_bp05_handover_event_dispatch.sql`. Accepted organisational handovers now enqueue a confidential BP35 event-work item due at the handover's effective simulation tick. BP35 retains responsibility for claiming, retrying and completing the work. Focused BP05 disposable acceptance passed in [workflow 46207279193](https://github.com/Joshuaogri/saltwater/actions/runs/46207279193); integrated PKG-001 validation remains pending. Production Neon remains untouched.


## BP05 — Command-role access controls (2026-11-29)

Added `db/proposals/0050_bp05_command_authority_access_controls.sql`. The organisational handover writer is a fixed-search-path SECURITY DEFINER function executable only by `sw_game_command`; game roles have no direct write access to the handover ledger, and the event-work enqueue trigger is internal. Broad police-record reads remain withheld pending BP42 scoped read APIs. Focused BP05 privilege acceptance passed in [workflow 46208124395](https://github.com/Joshuaogri/saltwater/actions/runs/46208124395), including an idempotent replay executed under `sw_game_command`; integrated PKG-001 validation remains pending. Production Neon remains untouched.


## BP05 — Integrated organisational handover verification (2026-11-29)

Correction to the earlier BP05 notes above: integrated PKG-001 validation is no longer pending. The organisational command handover and narrow command-role access-control proposals (0046, 0049 and 0050) are included in the passing disposable integration run [46208124392](https://github.com/Joshuaogri/saltwater/actions/runs/46208124392). Focused BP05 acceptance also passed in [46208124395](https://github.com/Joshuaogri/saltwater/actions/runs/46208124395). The tests cover substantive and acting handover, effective-tick history, acknowledgements, superior authorisation, idempotency, BP35 confidential event-work scheduling and command-role-only writer execution.

BP05 remains **PARTIAL**, not complete. Outstanding dependencies are authoritative BP06/BP07 service-year calculation using BP37 temporal configuration and service-credit history; persisted six-dimension Chief interview assessments and database-backed Chief appointment; historical BP03 life/scope resolution; BP42 scoped read APIs; and the remaining multi-component reorganisation/concurrency/paused-clock acceptance matrix. The full evidence and completion gate are in [the BP05 architecture completion audit](docs/implementation/BP05-architecture-completion-audit-2026-11-29.md).

Both workflows used disposable PostgreSQL. Production Neon remains unchanged; production upload/write amount remains **0 MB**.


## BP06/BP07 — Service-year and retirement integration contract (2026-11-29)

The source audit confirms BP06 already records the initial sworn-service commencement as the canonical `effective_from_tick`, corroborated by its append-only `appointed` event. The civil commencement date must be projected through BP37's selected temporal configuration; a duplicate editable date or assumed ticks-per-year conversion must not be introduced. BP07's generic `service_credit_adjusted` event kind is not yet a structured service-credit ledger. Service treatment for suspension, prior service, career breaks, re-entry, part-time service and secondment remains explicitly unresolved; ordinary leave and absence do not delay retirement under the binding BP05 service rules. The anniversary rule for dates absent from a configured calendar year also remains unresolved. The verified source mapping, safe implementation contract and completion gate are recorded in [the BP06/BP07 service-year integration contract](docs/implementation/BP07-service-year-and-retirement-integration-contract-2026-11-29.md). This is a documentation/source-contract milestone only: no runtime calculator or retirement writer is claimed, and production Neon remains read-only (0 MB written).

## BP37-03 — Temporal configuration and recovery checkpoint binding (2026-11-29)

Added the immutable temporal-configuration registry, versioned payloads, SHA-256 fingerprints, controlled activation history and verified active-configuration reader in proposal `0051` and migration source `0057`. BP39 checkpoint manifests now pin the active configuration ID, version, fingerprint, activation tick and activation event; the fields are included in the manifest digest and a dedicated validation gate. Checkpoint capture fails closed without a valid active configuration. Recovery completion requires the checkpoint ID and refuses a changed calendar configuration or world tick.

The isolated disposable PostgreSQL acceptance workflow passed in [run 46262598122](https://github.com/Joshuaogri/saltwater/actions/runs/46262598122). It tests configuration registration and activation, checkpoint identity, changed-version rejection, checkpoint-bound recovery, and the runtime calendar reader against a real disposable PostgreSQL instance. The player application now exposes a live PostgreSQL-backed clock that reloads the active configuration on each snapshot and verifies its SHA-256 fingerprint. [BP37 calendar engine tests](https://github.com/Joshuaogri/saltwater/actions/runs/46262507188) also pass. Only synthetic calendars were used. Saltwater's actual calendar, epoch and timezone values remain unselected. Production Neon remains untouched; migration 0057 has not been deployed.



## BP07 — BP37-backed service-year projection (2026-11-29)

Added `runtime/bp07_service_year.py` to calculate completed service years and the exact 35-year retirement anniversary from canonical service/evaluation ticks using the selected BP37 temporal configuration. It does not assume ticks per year, retains the commencement local time-of-day, and returns an explicit unresolved result when a configured calendar omits the anniversary date or the timezone maps it to an ambiguous/nonexistent instant. Synthetic calendar tests cover the exact anniversary, one tick before, the 35-year retirement boundary, missing calendar dates and invalid tick order; the Python regression workflow now runs this suite. The player application now exposes `PostgresServiceYearReader`, which reads BP06 engagement and append-only service-event evidence at the committed runtime tick, verifies the matching `appointed` event and then invokes the BP37 calculator. It deliberately returns `unresolved` for multiple prior engagements, suspension, secondment, terminal-state and category-change histories because those credit rules remain undefined. Adapter tests cover valid provenance, mismatched appointment evidence, multiple engagements and suspension. This is not yet a live disposable-PostgreSQL BP06/BP07 acceptance test; authoritative Chief selection and appointment plus the atomic BP06/BP07 exact-boundary retirement writer are now implemented. A structured service-credit ledger and the live disposable-PostgreSQL retirement execution test remain outstanding. No Saltwater calendar values have been selected, and production Neon remains untouched.


### BP05/BP07 — Chief service-year cohort bridge (2026-11-29)

Added `runtime/chief_selection_integration.py` to convert BP07 verified service readings into the BP05 selector's 35-to-30 service-year cohorts. The bridge derives the current service-year cohort as completed calendar service years plus one, excludes officers whose 35-year retirement is already due and known non-serving states, and fails closed when a potentially serving officer has unresolved service history. It accepts substantive `rank_order` only; it does not infer rank from acting appointments. Interview dimensions are now backed by the append-only `sw_police.chief_interview_assessment` record in proposal `0052` and migration source `0058`. Each assessment is scoped to a selection-cycle UUID and candidate UUID, stores exactly the six BP05 metrics in the 0–100 range, records assessor/tick/source provenance, and rejects updates/deletes. A disposable PostgreSQL acceptance test validates the metric contract and immutable trigger. Added `runtime/chief_selection_store.py` and wired it into `PostgresPlayerApplication.chief_selection`. It reads substantive rank assignments, current sworn primary-service identities, service numbers and selection-cycle assessments at the committed world tick, then requests BP07-verified service readings and delegates to the existing exact top-three selection rule. Unit tests cover tick binding, cycle-scoped assessment loading, missing interviews and duplicate identities. Production Neon remains untouched; migration 0058 is source-only.


### BP05 — NPC Chief appointment writer (2026-11-29)

Added `runtime/chief_appointment.py` and exposed `PostgresChiefAppointmentService` as `PostgresPlayerApplication.chief_appointment`. The service runs the authoritative BP05/BP07 selection, rechecks the winner's BP07 retirement/service state, locks the runtime tick and canonical Chief authorised post, revalidates the current BP06 sworn-service state and substantive-rank eligibility, and atomically records the selection decision as a `CAREER_POST_APPOINTED` simulation event plus the BP07 substantive appointment to the existing `SWPS-POS-CHIEF` authorised post. It is idempotent per selection-cycle UUID and refuses stale ticks, non-serving winners, unavailable posts and occupied posts. An occupied Chief post must first complete the existing organisational handover/vacancy process; the writer does not overwrite an incumbent. Dedicated Python tests and CI coverage were added. The full Python regression passed in [run 46265632371](https://github.com/Joshuaogri/saltwater/actions/runs/46265632371), including the atomic appointment and application-wiring tests. Production Neon remains untouched.


### BP07 — Exact-boundary mandatory retirement (2026-11-29)

Added proposal `0053` and migration source `0059` with `sw_police.retire_career_at_tick`. The transaction verifies the committed tick and active BP37 temporal-configuration identity, requires one active sworn BP06 engagement and one active BP07 career, refuses unresolved service-credit histories at the runtime boundary, retires BP06 service through its existing event-backed transition function, records a `CAREER_ENDED` simulation event and career event, and vacates any post whose appointment was pre-scheduled to end immediately before the boundary. Chief appointments now schedule their authorised-post end at the officer's 35th-anniversary tick minus one, so the Chief post becomes vacant at the retirement tick without mutating append-only appointment history. Added `PostgresMandatoryRetirementService`, application wiring and exact/early/late/unresolved/idempotency tests. The Python regression passed in [run 46266266260](https://github.com/Joshuaogri/saltwater/actions/runs/46266266260). The BP05 disposable PostgreSQL workflow passed in [run 46266360258](https://github.com/Joshuaogri/saltwater/actions/runs/46266360258), installing the BP37 active-configuration registry and verifying the coordinated retirement writer contract. Unpaid leave, suspension, prior service, career breaks, re-entry, part-time service and secondment remain unresolved where BP07 does not provide a safe credit rule. The active Saltwater calendar is still unselected; production Neon remains untouched.


### BP07 — Automatic NPC retirement tick scheduling (2026-11-29)

Added `runtime/bp07_retirement_scheduler.py` and wired it into the trusted player application. The registrar discovers active primary sworn NPC engagements that do not already have a pending retirement schedule, resolves each anniversary through the BP07 reader and active BP37 calendar, and creates a one-shot police schedule at the exact 35-year anniversary tick. The retirement schedule expires at that tick, so it cannot be silently executed late. The police owner handler rechecks the current BP37 reading immediately before retirement; stale calendar schedules are replaced with the newly calculated exact tick, and unresolved histories are not retired. `PostgresPlayerApplication.advance_one_tick()` now uses a coordinator that dispatches due schedules at the committed tick before returning control and holds world time at the boundary if a retirement execution fails, allowing a same-tick retry. The workforce registrar runs before every tick advance and only queries officers without a pending schedule, so newly appointed NPCs are discovered without recalculating every existing schedule. Unit and CI coverage passed in [Python regression run 46267541308](https://github.com/Joshuaogri/saltwater/actions/runs/46267541308); production Neon remains untouched.


**Retirement/post-history correction (2026-11-29):** The retirement writer now uses the immutable BP07 `career_ended` event as the effective end boundary for every authorised-post appointment in the retiring career. This preserves the append-only `career_post_appointment` history while making the existing occupancy-at-tick function resolve those posts as vacant at the retirement tick; the transaction then records the post-vacancy events. Officers no longer need every existing post appointment to have been pre-populated with an end tick.


**Automatic retirement verification:** Final verification: the Python regression passed in [run 46267858448](https://github.com/Joshuaogri/saltwater/actions/runs/46267858448), and the disposable PostgreSQL BP05/BP07 schema acceptance passed in [run 46267858475](https://github.com/Joshuaogri/saltwater/actions/runs/46267858475).




## BP07 — Structured service-credit decision ledger (2026-11-29)

Added proposal `0054` and migration source `0060` for an append-only service-credit adjudication ledger linked to BP06 service engagements and BP07 careers. It records explicit credit, exclusion, unresolved and reversal decisions with effective intervals, optional explicitly decided credited-service ticks, policy/version, decision, authority, evidence, reason, source and event provenance. A controlled idempotent writer is restricted to `sw_game_command`. Reversals append a new record; overlapping contradictory active decisions are surfaced by a conflict view rather than silently prioritised. This is persistence infrastructure only: it does not invent policy, calculate service credits, or resolve the still-open suspension, prior-service, career-break, re-entry, part-time and secondment rules. The disposable NPC retirement fixture now tests credit recording, replay, contradiction detection, reversal and unresolved decisions. The BP05 disposable PostgreSQL workflow applies proposal `0054` and runs the expanded positive-path fixture. Production Neon remains untouched; migration `0060` is not deployed.


The BP07 PostgreSQL service-year reader now checks the active ledger projection and fails closed whenever an applicable adjudication exists but no approved calculation policy applies it; overlapping conflicts receive a distinct unresolved result. This prevents the existing service-year/retirement path from ignoring ledger entries. Older schemas without the ledger retain the pre-ledger path until migration `0060` is applied.


## BP05 player/NPC Chief parity update (2026-11-29)

The user may participate through a police character that is either directly player-controlled or operating autonomously as an NPC. Player association and control mode do not change Chief eligibility or selection: the same BP06/BP07 service record, substantive-rank cohort rules, top-three shortlist, six-dimension interview, appointment checks and 35-year retirement boundary apply. A player-controlled Chief personally accepts or rejects a five-year renewal offer; an NPC-controlled Chief's decision is resolved by NPC behaviour. This is now explicit in the BP05 blueprint and operating contract. The controlled Chief appointment writer already exists; the persistent five-year term/renewal runtime remains outstanding.


## BP05 — Chief term ledger foundation (2026-11-29)

Added proposal `0055_bp05_chief_term_ledger.sql` and production-sequence migration `0061_bp05_chief_term_ledger.sql`. The schema stores immutable half-open Chief term intervals tied to the canonical Chief post appointment and the exact BP37 temporal configuration; records renewal lineage separately from a newly selected successor; rejects overlapping terms; and provides append-only, attributable offer/decision/terminal lifecycle events. Renewal offers and decisions are constrained to the final tick of the term. The 35-year BP07 retirement boundary remains able to shorten a five-year term. A disposable schema-contract test is included in the BP05 workflow. This is the ledger foundation only: the existing Chief appointment writer is not yet wired to create the initial term atomically, and no renewal scheduler or decision writer is claimed complete. Production Neon remains unchanged.


The existing `PostgresChiefAppointmentService` now calculates the five-year end tick using the active BP37 calendar and caps it at the BP07 verified 35-year retirement tick. In the same PostgreSQL transaction as the canonical Chief appointment, it inserts the immutable `chief_term` record with calendar identity/version and appointment/event provenance. It locks and rechecks the active BP37 configuration before writing, and idempotent replay fails closed if the appointment has no matching term record. This atomic integration is implemented in source; automated regression and disposable PostgreSQL verification are pending.


BP05 now also includes proposal `0056_bp05_chief_term_lifecycle_writer.sql` and migration `0062_bp05_chief_term_lifecycle_writer.sql`. The controlled `sw_police.record_chief_term_event` writer records attributable, idempotent renewal offers, supplied accept/reject decisions and terminal events against the committed BP37 tick. It deliberately records only a decision supplied by the character-control/NPC decision layer; it does not invent an NPC policy, choose a player decision, or appoint a successor. Disposable acceptance verifies its role boundary and event contract. Full runtime decision routing and successor lifecycle remain outstanding.


### BP05 organisational lifecycle acceptance expansion

The BP05 disposable structure-change acceptance now exercises effective-dated rename, reparent, suspension, reactivation and safe leaf-component closure, including historical snapshots and reporting-link termination. Unsafe reparent/closure, incomplete impact manifests and conflicting idempotency-key reuse remain rejection cases. This is focused single-component lifecycle coverage; coordinated multi-component reorganisation and post/position/function migration remain open. See `docs/implementation/BP05-architecture-completion-audit-2026-11-29.md`.


### BP05 structure-change security boundary

Proposal `0057` / migration `0063` restrict the organisational component-change writer to the trusted game-command role, run it with a fixed search path, and withhold direct structural table writes. A dedicated disposable ACL acceptance is part of the BP05 workflow. This is a controlled single-component change interface; coordinated multi-component reorganisation remains outstanding.


BP05 focused disposable acceptance passed with the expanded component lifecycle and structure-writer access-control checks at commit `505b0ca566ce047251fda3e84ba0e1b4700e093c` ([workflow](https://github.com/Joshuaogri/saltwater/actions/runs/46285347557)). Full Python regression is still pending for that commit.
The full Saltwater Python regression suite also passed for the same implementation commit ([run 46285347617](https://github.com/Joshuaogri/saltwater/actions/runs/46285347617)).


## BP05 — Coordinated multi-component reorganisation contract (2026-11-29)

Source inspection found that positions and authorised posts carry direct component assignments on stable identity rows, without complete effective-dated ownership history. Rewriting those columns would damage historical ownership; recreating identities would break downstream BP06/BP07/BP08 references. Added `docs/implementation/BP05-coordinated-reorganisation-contract-2026-11-29.md` defining append-only position/post ownership history, tick-aware readers, coordinated functional-coverage/reporting changes, one atomic manifest writer, BP30 authority validation and the required disposable acceptance matrix. This is a design contract, not an implementation claim. Existing single-component safety restrictions remain active and BP05 remains PARTIAL. Production Neon remains unchanged.


### BP05 stable-identity establishment ownership history foundation

Proposal `0059` / migration `0065` add append-only position and authorised-post ownership transfer ledgers, a reorganisation header, tick-aware ownership resolvers and current-tick read views. Existing position/post identifiers and baseline component fields are preserved; direct transfer-ledger writes are withheld from application roles. The disposable acceptance checks baseline resolver parity, immutable history and read/write grants. This was the ownership-history foundation; the coordinated writer is now implemented in proposals 0062/0069 and migrations 0068/0069. Downstream reader cutover remains open. BP05 remains PARTIAL. Production Neon remains unchanged.


## BP05 — immutable functional-coverage supersession and temporal reads (2026-11-29)

Proposal `0060` and migration `0066` add an append-only supersession ledger for police functional-coverage versions. A replacement must be the next version of the same function and begin at the exact supersession tick; an earlier coverage version remains unchanged for historical reads. Tick-aware resolver functions return the version and its linked support-component rows that apply at a requested tick, and a current-tick view follows the BP37 runtime clock. Direct ledger writes remain unavailable to both game roles; read-only temporal resolver access is granted. A disposable positive-path acceptance verifies the old version immediately before the boundary, the replacement at/after the boundary, support rows following the selected immutable version, and access controls. This is a history/read-model foundation only: the coordinated reorganisation command does not yet write these rows, BP30 governance authority validation is not implemented, and BP05 remains PARTIAL. Production Neon remains unchanged; migration 0066 is source-only.

**Verification:** focused BP05 disposable workflow [run 46288264079](https://github.com/Joshuaogri/saltwater/actions/runs/46288264079) passed. Source commits: proposal `250e8bd473b3f376b6acf0fb662b2e005d99c410`, migration `4c9bb04d14e46c227e47380410d37cd065934da0`, acceptance `baee1ac71635ca3577d83b655d285e51d388cd5c`, workflow `ab58c8cc726fd589823ec5785c976fd224a79b57`.


## BP30 authority records — BP05 governance-validation interface (2026-11-29)

Added proposal `0061` and migration `0067` as a narrow BP30 governance-record foundation consumed by the BP05 coordinated reorganisation writer. The additive `sw_governance` schema defines immutable authority grants, append-only grant suspension/reactivation/revocation events, immutable governance decisions, and a command-role-only `decision_authorises` resolver. Validation binds the approving actor, decision class/action, exact scope, effective tick, expiry and grant recipient/action/scope; suspended and revoked grants fail closed. Grant transitions advance effective time, and revocation is terminal. The disposable acceptance uses synthetic test-only grant/decision records and checks valid approval, wrong actor/action, pre-effective use, suspension, reactivation, revocation, terminal revocation and role boundaries. No fictional Saltwater authority grants or decisions have been seeded.

This is an authority-record/resolver foundation, not a complete BP30 governance runtime or a completed BP05 reorganisation writer. BP30 controlled record-creation workflows, initial canonically sourced grant setup, BP05 writer integration, manifest validation, position/post/function transfer execution, downstream reader migration and cross-blueprint acceptance remain. BP05 remains **PARTIAL**. Production Neon remains unchanged; migration 0067 is source-only.

**Verification:** focused BP05 disposable workflow [run 46288854072](https://github.com/Joshuaogri/saltwater/actions/runs/46288854072) passed. Source commits: proposal `269d0fdd39cd4a3a3fee9a2a4671eac41b3986dc`, migration `b07a2ef5a43867072e0abe263854cc422ba5fbb5`, acceptance `e56e436bfaec6c4147d4b0c6369a6c67e2fa2d97`.


## BP05 → BP08 temporal ownership reader integration (2026-11-29)

Proposal `0070_bp08_temporal_post_ownership_readers.sql` and migration `0070_bp08_temporal_post_ownership_readers.sql` connect BP08 to BP05's effective-dated authorised-post ownership ledger. Unit establishment now counts posts by the resolved owner at the committed BP37 tick, rather than the immutable opening `authorised_post.component_id`. Unit readiness resolves each membership's post owner at the current tick, so staffing follows a coordinated post transfer without rewriting membership or post identity. New career-post appointments also derive their unit from the post-owner resolver at the appointment's effective tick. The PostgreSQL NPC dispatch workforce reader now resolves each active primary membership's current unit from its post at the committed tick and respects membership start, planned-end and actual-end intervals; it no longer trusts the stored opening unit_id after a transfer. Existing history and stable identifiers remain intact.

The BP05 disposable acceptance now verifies the live transfer from the Recruitment Unit to the Performance Unit inside the same rollback-scoped transaction: establishment strength moves at tick 5, while the historical ownership resolver remains authoritative. A separate BP08 acceptance verifies that establishment totals reconcile across all 31 units and 480 unit-authorised posts, and that establishment, readiness and membership creation all call the BP05 resolver. Focused BP05 workflow [run 46292488089](https://github.com/Joshuaogri/saltwater/actions/runs/46292488089) passed, including all 23 job steps. Full Python regression for source commit `8f898a53c07a6c131e6880907c967a80b8747103` is tracked separately; production Neon remains unchanged and migration 0070 is source-only.

BP08's downstream ownership reader cutover is now implemented for unit establishment, staffing readiness and career-post membership creation. BP06 personnel-supervision and BP42 purpose/scope-filtered read interfaces remain to be audited and integrated. BP05 remains PARTIAL.


## BP06 temporal personnel supervision and post-reporting integration (2026-11-29)

Proposal and migration `0071_bp06_temporal_personnel_reporting_readers.sql` add two tick-aware BP06 read APIs. `personnel_supervision_links_at_tick(p_tick)` resolves the existing person-to-person BP06 supervision ledger (recruit supervisor, line supervisor, acting supervisor, mentor and assessor links) against its effective interval. `personnel_reporting_at_tick(p_tick)` resolves BP05 post-to-post reporting at the requested tick through `position_reporting_at_tick`, then joins BP07 career-post occupancy and BP06 primary service-engagement intervals to identify the people occupying subordinate and supervisor posts. A vacant supervisor post remains visible with a null supervisor person; a subordinate without a valid service engagement is not represented as an occupied-person reporting row. Current-tick views expose both APIs. Read functions are SECURITY DEFINER with fixed search paths, revoked from PUBLIC and granted only to the game read-only and command roles; view access is similarly scoped.

Acceptance checks effective-dated direct supervision, structural post-to-person mapping, both current-tick views, historical tick-zero reads, duplicate prevention and function security/role grants. BP05 disposable architecture workflow [run 46294096845](https://github.com/Joshuaogri/saltwater/actions/runs/46294096845) passed all 25 steps, including the new BP06 acceptance. Full Python regression [run 46294091789](https://github.com/Joshuaogri/saltwater/actions/runs/46294091789) passed all 50 steps. Database migration-runner validation was still running at the time of this update; production Neon remains unchanged and migration 0071 is source-only.

BP06 now has temporal read interfaces for both individually authorised supervision and the personnel occupying structurally reporting posts. BP42 purpose/scope-filtered read APIs, full coordinated dependency reconciliation, multi-change concurrency and injected late-failure rollback acceptance remain. BP05 remains **PARTIAL**.


## BP42 decision-scoped permission grant reader (2026-11-29)

Proposal/migration `0072_bp42_decision_scoped_permission_reader.sql` replaces the broad PostgreSQL permission-grant catalogue read with `sw_auth.matching_permission_grants(session_id, action, resource, purpose, at)`. The database derives principal identity and roles from the persisted session, validates principal/session/policy state and time bounds, then returns only matching grants for the exact action and purpose plus exact resource or the supported trailing-prefix wildcard. Principal, principal-kind and active role constraints are applied in SQL. Grant revocation and role revocation are evaluated at the decision timestamp. The application continues to enforce explicit-deny precedence and performs its existing match checks as defence in depth.

The function is SECURITY DEFINER with a fixed search path; PUBLIC and read-only execution are revoked, command-role execution is granted, and game roles cannot directly SELECT the permission-grant catalogue. `PostgresGrantProvider` now uses the decision-scoped function instead of loading every active grant. Acceptance covers exact/prefix resource scope, wrong purpose, wrong principal and kind, missing role, explicit deny, role/session revocation and ACL boundaries. BP05 disposable architecture workflow [run 46294897511](https://github.com/Joshuaogri/saltwater/actions/runs/46294897511) passed all 26 steps. Full Python regression [run 46294805306](https://github.com/Joshuaogri/saltwater/actions/runs/46294805306) passed all 50 steps. Production Neon remains unchanged; migration 0072 is source-only.

BP42 remains PARTIAL; full record/field redaction, search/count/cache/export/notification/media controls, hidden-truth path coverage, lifecycle governance and the complete acceptance matrix remain outstanding. BP05 also remains PARTIAL pending BP42 broader read controls and coordinated dependency/concurrency/rollback completion.


## BP42 — recipient-specific field redaction (2026-11-29)

Added a reusable field-level redaction boundary in `runtime/redaction.py`. After the owning service authorizes the record, each configured field is independently authorized; only allowed fields are returned. Unknown fields are omitted, explicit deny is preserved, invalid credentials fail closed, and the source record is not mutated. Added focused regression tests and registered them in the main-branch Python workflow.

Verification run [46301584314](https://github.com/Joshuaogri/saltwater/actions/runs/46301584314) was pending at documentation time. This is a foundation primitive, not yet full integration across all read, search, cache, export, notification, media and hidden-truth paths. BP42/BP05 remain PARTIAL; production Neon remains unchanged.


### BP42 redaction hardening follow-up (2026-11-29)

The first focused run [46301584314](https://github.com/Joshuaogri/saltwater/actions/runs/46301584314) exposed an incorrect test expectation: the authorization service correctly wrote three denial audit events for an invalid credential, while the test incorrectly expected no audit records. The implementation was hardened to deep-copy allowed nested values, use the request purpose unless a field rule explicitly overrides it, and reject unsafe resource-suffix path segments. Regression tests now assert that invalid credentials return no data while all field denials are audited, and cover purpose fallback, nested-value isolation and path validation. The corrected full regression is running as [46302450605](https://github.com/Joshuaogri/saltwater/actions/runs/46302450605); result is pending. No service-wide redaction integration is claimed yet. Production Neon remains unchanged.


**Verification update:** corrected full Python regression [46302450605](https://github.com/Joshuaogri/saltwater/actions/runs/46302450605) passed all 51 job steps on commit `1bdf199d85d7083ce3f88d1c663814863cd6fd95`; no failed steps. This verifies the helper and its focused tests only, not downstream service integration.


## BP11 dispatch-board field security (2026-11-29)

Integrated BP42 recipient-specific field redaction into both BP11 dispatch-board reads. The incident queue and BP08 unit-readiness projection now independently authorize each returned field after the board-level read is authorized. Sensitive incident rationale, unit capability details and eligibility fields can be denied without leaking them; the snapshot treats a redacted eligibility value as unavailable rather than raising or counting the unit as eligible. Added regression tests for incident rationale denial, unit capability denial, eligibility-field denial and snapshot composition. Full Python regression [46303392683](https://github.com/Joshuaogri/saltwater/actions/runs/46303392683) passed on commit `38aaa99d744c3ad6b9f9feb392425681a047bc48`; all 49 job steps succeeded. BP12 incident queue/inspection integration separately passed [46302764704](https://github.com/Joshuaogri/saltwater/actions/runs/46302764704). These are service-specific field-read integrations, not completion of all BP42 search/count/cache/export/notification/media/hidden-truth controls. Production Neon remains unchanged.

## BP09 — resource-view field redaction integration (2026-11-29)

Integrated the shared BP42 field-redaction boundary into BP09 unit-readiness and unit-inventory reads. Each explicitly returned field is independently authorized with `bp09.resources.read_field`, scoped to its unit or unit/model resource. Tests verify denial of `satisfied_requirements` and `serviceable_quantity` while permitted readiness/allocation fields remain available and denial decisions are audited. Full Python regression [run 46303559311](https://github.com/Joshuaogri/saltwater/actions/runs/46303559311) passed all workflow steps on commit `6cd116fe951fb0364bdd4e92e8f0888b9e3378dd`. BP09 is now a third service family using field redaction alongside BP11 and BP12. This is not full BP42 completion; other domain readers and search/count/cache/export/notification/media/hidden-truth surfaces remain. Production Neon remains unchanged.


## BP10 — concrete field-activity command persistence (2026-11-29)

Added a concrete PostgreSQL adapter for BP10 departure, actual arrival and completion, calling the canonical lifecycle functions and validating returned identities, states and event references. Wired the adapter and officer-authorised service into the trusted dispatcher application alongside the existing BP10 current-activity feed. Added command-port and application-composition regression tests and registered them in the main Python workflow. The adapter receives actor identity only from the authorised service boundary; it does not accept player-supplied actor references. BP10 remains PARTIAL: officer command-surface integration, crew/attendance checks and the broader field-operations gameplay loop remain. Production Neon is unchanged.


The BP11 dispatcher console now also exposes the BP10 departure, arrival and completion operations through the trusted officer-authorised service. The console does not accept credentials or actor identities from player command text; unconfigured field-activity commands fail closed. The service is now connected through the trusted application composition, with console and composition regression coverage. This is not yet the complete patrol/player command workflow.


BP10 crew integrity has been tightened at the database boundary: departure, arrival and completion now require the minimum active crew assigned to the BP08 deployment, with effective membership/service checks at the command tick; the acting officer must belong to that deployment crew. Acceptance now builds a real BP08 crew fixture and checks rejection of a non-crew actor without persistence. This validates crew assignment and eligibility, not physical attendance or roll-call; a separate attendance gameplay workflow remains outstanding. Updated disposable PostgreSQL acceptance is running. BP10 remains PARTIAL.


The BP10 SQL acceptance fixture is isolated from the empty baseline: it creates three temporary canonical people, their BP06 service records and BP07 career/post appointments, allowing the normal BP08 trigger to create a minimum-size assigned crew. The transaction rolls back all fixture identities and appointments. It then verifies non-crew rejection and the full departure/arrival/completion path with BP12 incident provenance.


BP10 now has explicit crew roll-call: present, absent and excused states are recorded against the canonical BP08 deployment memberships, with immutable attendance history and idempotent corrections. Arrival is blocked until every active assigned member has an attendance record, minimum crew strength is present, and the arriving officer is recorded present. The officer-authorised attendance command is available through the trusted dispatcher console. Disposable PostgreSQL acceptance covers the attendance gate; production Neon remains unchanged.


BP10 departure, arrival and completion crew-eligibility checks have passed disposable PostgreSQL acceptance, including rejection of a non-crew officer. The test uses a temporary BP03/BP06/BP07/BP08 crew fixture and rolls all fixture data back. See [run 46319566416](https://github.com/Joshuaogri/saltwater/actions/runs/46319566416); the workflow continued into the longer BP04 acceptance after BP10 passed.


**BP10 attendance SQL verification update:** The first disposable run exposed an ambiguous `ON CONFLICT` target in the attendance writer. It was corrected to target the named primary-key constraint. In the corrected disposable PostgreSQL run [46322089355](https://github.com/Joshuaogri/saltwater/actions/runs/46322089355), the BP10 field-activity lifecycle/crew/attendance acceptance and the authorised current-activity/read-model table ACL acceptance both passed, including attendance table access controls. The full workflow was still progressing through later storage/calendar/NPC checks at the time of this update. Python regression [46320122351](https://github.com/Joshuaogri/saltwater/actions/runs/46320122351) also passed. Production Neon remains unchanged.


### BP10 — field movement checkpoints (2026-11-30)

Added proposal `0076_bp10_field_activity_movement.sql` for append-only movement checkpoints that connect existing location references in sequence. The writer requires an en-route activity, running player-present simulation, a monotonic world tick, a continuous from/to location chain, and an active assigned crew officer recorded present at roll-call. It records source, authority, actor and idempotency provenance; conflicting replays and discontinuous origins fail closed. Arrival must match the final checkpoint destination when movement checkpoints exist. No coordinates, GPS stream, duplicate geography or route geometry is fabricated.

The SQL acceptance fixture now checks checkpoint persistence, replay, sequence continuity and arrival consistency. Table/function ACL checks and the proposal are registered in disposable PostgreSQL CI. The Python PostgreSQL port, officer-authorised BP10 service and trusted dispatcher-console command are implemented with regression tests. Verification is pending; BP10 remains PARTIAL and production Neon is unchanged.


### Authorised movement history projection (2026-11-30)

Proposal `0077_bp10_field_movement_read_model.sql` adds the bounded SECURITY DEFINER function `current_field_activity_movements(activity_id, limit)`. It returns the selected activity's movement checkpoints in descending sequence order, with a maximum of 100 rows. The immutable movement table remains inaccessible directly to game roles; only the bounded projection is executable by the read/command roles.

The Python movement-history port validates UUID identity, event IDs, sequence, tick, field types and ordering. Its BP42 wrapper requires the separate officer grant `bp10.field_activity.movement.read` and independently authorises each disclosed field using `bp10.field_activity.movement.read_field`. The dispatcher application now composes this reader and exposes it through the trusted dispatcher console. Disposable PostgreSQL ACL acceptance and Python tests are registered. Verification remains pending; BP10 stays PARTIAL and production Neon is unchanged.


### BP10 — field observations (2026-11-30)

Added proposal `0078_bp10_field_activity_observations.sql` for append-only observations linked to an existing on-scene BP10 activity. Each record preserves observation category, narrative, optional subject reference, existing location reference, effective tick, verified officer actor, BP08-derived authority, source and idempotency key. The writer requires a running player-present simulation and an assigned crew officer recorded present; it rejects observations before arrival, unsupported categories and conflicting replay. The observation table is not directly readable or writable by game roles. Disposable SQL acceptance and Python service/port/dispatcher tests have been added; verification is pending. No duplicate person, vehicle, premises or geography entities are created. BP10 remains PARTIAL; production Neon is unchanged.


### BP10 — authorised field observation history (2026-11-30)

Added proposal `0079_bp10_field_observation_read_model.sql`, a bounded 1–100 row history projection scoped to one field activity. The PostgreSQL port validates observation and activity identities, controlled categories, tick, provenance fields and canonical ordering. The BP42 reader requires an officer-level activity grant and independently authorises each field on each observation; unknown or denied fields are omitted. The dispatcher console and application composition root now expose the authorised history reader. Python tests cover bounded projection use, cross-activity rejection, field redaction and default-deny. Disposable PostgreSQL acceptance now passes the BP10 lifecycle, BP12 arrival bridge, field-activity read model and ACL checks in run 46325757065; the complete workflow is still running its later BP04 20,000-name acceptance. BP10 remains PARTIAL and production Neon is unchanged.


### BP10 — integrated patrol activity review (2026-11-30)

The trusted dispatcher console now provides `review_field_activity(activity_id)`. It verifies the activity is present on the authorised current BP10 board, then assembles its current redacted activity state, bounded movement checkpoints and bounded observation history. Each source remains independently authorised and field-redacted. Cross-activity history rows are rejected. Application composition and console tests cover the workflow. Python and disposable PostgreSQL verification are pending; BP10 remains PARTIAL.


The BP10 review workflow now has a text presentation: the dispatch board displays active activity IDs, and `render_field_activity_review(review)` formats the authorised activity state, movement checkpoints and field observations for officer review. Sensitive values remain subject to upstream field redaction.


### BP10 — completed field-activity review (2026-11-30)

The patrol review now retrieves a selected activity through a bounded, officer-authorised single-record projection, including after completion. It displays the completion tick alongside the activity, movement checkpoints and observations. The active dispatch feed remains active-only; historical review does not broaden that feed or grant direct access to BP10 tables. Proposal 0080's completed-activity retrieval and ACL acceptance passed in disposable PostgreSQL run `46326687506`; the Python regression including completed-review authorisation passed in `46326992884`. The full disposable workflow is still processing the BP04 20,000-name acceptance. BP10 remains PARTIAL; production Neon is unchanged.

## BP10 — authenticated officer patrol-review command entry (2026-11-30)

Added `runtime/officer_command_runtime.py` as a distinct officer-session command boundary, separate from the player command router. It verifies the supplied session is an active officer context with a valid bound person identity before constructing the trusted dispatcher application. The initial read-only command grammar supports `help`, `dispatch`, and `patrol review <activity-uuid>`; patrol review retrieves the selected active or completed activity through the existing BP42-authorised console readers and renders the text review. Credentials, actor IDs and principal IDs are never accepted from command text. Player sessions, malformed UUIDs, unknown commands and malformed quoting fail closed.

Added eight focused runtime tests and registered them in the main-branch Python regression workflow. This closes the gap between the callable dispatcher-console method and an authenticated officer text-command entry point; it does not complete the wider patrol lifecycle or BP10 division. Production Neon remains unchanged.

## BP10 — authenticated officer patrol operations (2026-11-30)

Extended `runtime/officer_command_runtime.py` from a review-only command entry to a strict officer patrol command grammar. Alongside `help`, `dispatch` and `patrol review activity_id=<uuid>`, officers can now issue `patrol start`, `patrol attendance`, `patrol move`, `patrol observe`, `patrol arrive` and `patrol complete`. Multi-word values use shell-style quotes; arguments are allowlisted, duplicates and unknown keys are rejected, UUID and world-tick fields are converted and validated before the application is constructed. Every command delegates to the existing BP42-authorised service through the trusted dispatcher console; actor identity and credentials are never accepted from command text. Tests cover all six operation routes, typed arguments, player-session denial and malformed/duplicate/missing inputs. The existing Python workflow automatically discovers the expanded test file. This closes the command-parser connection to the field-activity service, but does not claim a complete patrol game loop or BP10 completion. Production Neon remains unchanged.


## BP10 — trusted officer host and ChatGPT command boundary (2026-11-30)

Added a separate PKG-008/PKG-009 officer transport boundary alongside the player host adapter. Model-controlled tool arguments are limited to one bounded command string and an optional bounded request reference; credential, principal, actor and host-session identity cannot be supplied in the request. The trusted host context resolves the officer credential, then the authenticated officer runtime independently verifies active officer principal/session state and delegates to the BP42-authorised BP10/BP11 services. Invalid, expired, malformed, oversized or forged requests fail closed, and credentials/host references/internal errors are not returned. Focused host-adapter and ChatGPT tool-handler tests are registered in the main Python regression workflow. This exposes a secure host integration contract; it does not itself configure a production ChatGPT tool, identity provider or production Neon database. BP10 remains PARTIAL pending end-to-end operational scenario acceptance and the remaining patrol workflows. No production Neon changes.


The officer transport chain now also has a composition regression: ChatGPT tool arguments → trusted host context → host credential provider → active officer-session verification → officer command runtime → dispatcher console. It verifies dispatch and a typed patrol arrival command, and rejects forged identity fields before credentials are resolved. This is an in-process integration test; database-backed BP10 lifecycle acceptance remains separately exercised by the disposable PostgreSQL workflow.


### Officer-session denial matrix hardening (2026-11-30)

Expanded the officer command runtime tests to exercise every non-active principal state (suspended, locked and disabled), every non-active session state (restricted, expired, revoked and terminated), and invalid active-person bindings (missing, zero, negative, wrong type and boolean). Each case must return the same generic access-denied response and must be rejected before the database-backed application is constructed. This is a test-strengthening change; runtime behaviour and production Neon are unchanged.

## Integrated acceptance correction — NPC dispatch (2026-11-30)

PKG-001 run [46406099312](https://github.com/Joshuaogri/saltwater/actions/runs/46406099312) passed the BP05 selection/succession/structure steps and BP10 lifecycle plus authorised-read acceptance steps, but ultimately failed in the later NPC-dispatch integration test; the final database smoke step was skipped. The failure was specific: the NPC workforce loader included two disposable `SWP-TEST-*` personnel while the test's canonical eligible-personnel count excluded them. The loader was corrected on `main` in commit [`1231192`](https://github.com/Joshuaogri/saltwater/commit/1231192f9ec5fa68b9b662a003d1f14c57c22b2f) to exclude that reserved disposable-test namespace. A fresh integrated run is required before this correction can be called verified. Production Neon remains unchanged.


## BP05 — incumbent-bound Chief renewal decision attribution (2026-11-30)

Added `db/proposals/0081_bp05_chief_term_decision_actor_binding.sql` as an additive replacement for the Chief lifecycle writer. Renewal acceptance/rejection now requires the actor reference to resolve either to the active player principal immutably bound to the incumbent Chief's canonical person, or to the incumbent's personnel UUID when that person is not player-bound. A player cannot decide for another incumbent; an NPC cannot decide for a player-bound character; malformed or unrelated actor references fail closed. The BP05 disposable workflow now applies this proposal after the original Chief term ledger/writer and its SQL contract checks assert the identity-binding guard. The first run exposed a migration declaration error (`CREATE FUNCTION` against an existing signature); proposal 0081 was corrected to `CREATE OR REPLACE FUNCTION` in commit `370cc1604333f6ae8c9b55ea913b15cf14ac2712`. BP05 disposable workflow [run 46414951369](https://github.com/Joshuaogri/saltwater/actions/runs/46414951369) passed all steps, including applying proposal 0081 and the existing Chief lifecycle-writer contract. **Runtime positive/negative actor-decision calls remain untested; this pass confirms migration integration and existing contract checks, not full decision-path verification.** No production Neon writes.


**NPC renewal decision path now exercised (2026-11-30):** the disposable BP05/BP07 positive-path fixture creates a canonical Chief term, issues a final-tick renewal offer, verifies that another officer cannot accept it, accepts it using the incumbent unbound NPC's personnel UUID, and replays the same decision to verify idempotency. The expanded BP05 disposable workflow [run 46415204326](https://github.com/Joshuaogri/saltwater/actions/runs/46415204326) passed all steps, including this live SQL path and the mandatory-retirement positive path. Player-bound Chief positive/negative decision execution remains outstanding; automatic offer scheduling, NPC decision policy, acceptance-to-next-term transition, rejection-to-vacancy/selection, and retirement-precedence integration also remain open. Production Neon remains untouched.

## BP05 — player-controlled Chief renewal responses (2026-11-30)

The canonical player command catalogue now exposes `chief`, `chief status`, `chief accept` and `chief reject`. `PostgresPlayerChiefRenewalService` resolves a pending offer only through the authenticated player's immutable `identity_binding` to the incumbent person and active player principal. The response uses the bound principal UUID as actor and the existing controlled `record_chief_term_event` writer; no caller-supplied personnel/principal identity is accepted. Exact tick and prior-offer rules remain enforced by the database writer. Missing/ambiguous offers fail closed; failed writes are reported as retryable and do not invent a decision. Python service tests cover player-bound offer visibility, accept/reject event payloads, no-offer and ambiguity cases, invalid decisions and writer failure. Application composition and command grammar are covered in the Python regression suite, which passed [run 46429597377](https://github.com/Joshuaogri/saltwater/actions/runs/46429597377). Commits: [21725a20](https://github.com/Joshuaogri/saltwater/commit/21725a204b74189e7a324be18e54b8e4f2be2759), [08fa894a](https://github.com/Joshuaogri/saltwater/commit/08fa894afbd7f4248ac54ca106b8f6c37ca4019c), [4949b521](https://github.com/Joshuaogri/saltwater/commit/4949b5217c4f9b391af95031da382769c77eed48), [0830a86b](https://github.com/Joshuaogri/saltwater/commit/0830a86b3969da79597931676149e416daa54cda), and [bf997a83](https://github.com/Joshuaogri/saltwater/commit/bf997a835f52a3fab66ffe821906d3c6160c9161). Production Neon remains unchanged.


## BP05 — NPC Chief renewal policy evidence audit (2026-11-30)

The NPC renewal decision policy is **not yet implemented**. The current database supports term/offer events, service-state history, career/rank/post history and explicit service-credit decisions. The six-dimension `chief_interview_assessment` is candidate interview evidence and cannot be reused as an incumbent's performance review. No implemented BP31 professional-standards finding/outcome store or persistent NPC career-intention record was found. BP31's current blueprint file is still marked design draft/pending and is not an executable source of personnel findings.

The next policy must therefore wait for authoritative term-review and NPC-intention inputs. It must distinguish allegations from final findings, fail explicitly on missing/conflicting evidence, apply mandatory-retirement precedence, record a versioned deterministic rationale and use the existing incumbent-bound lifecycle writer. No random choice, fabricated score, automatic acceptance or successor/vacancy creation is permitted. Detailed evidence inventory and acceptance criteria: [BP05 NPC renewal policy evidence gate](docs/implementation/BP05-NPC-renewal-policy-evidence-gate-2026-11-30.md). Production Neon remains unchanged.



## BP05 — incumbent review and NPC career-intention ledger foundation (2026-11-30)

Added disposable proposal 0082 and a PostgreSQL acceptance contract for the two missing NPC renewal evidence sources. The design reuses canonical Chief term/personnel identities and existing player identity bindings. Reviews have six separate evidence-backed dimensions; integrity/conduct is deliberately restricted to `insufficient_evidence` or `not_applicable` until BP31 has authoritative final findings. NPC intention records are effective-dated, exclude player-bound personnel, reject overlapping intervals and are append-only. Safe read projections expose review completeness and the intention effective at the current simulation tick. The new proposal and acceptance test are included in the BP05 disposable PostgreSQL workflow. This is the schema foundation only: controlled record-writer functions and positive/negative row-level acceptance fixtures remain the next step. No production Neon writes.


## BP05 — controlled incumbent review writers and NPC renewal policy v1 (2026-11-30)

Proposal `0083_bp05_chief_review_writers_and_npc_renewal_policy.sql` adds command-role-only SECURITY DEFINER writers for the six-dimension Chief incumbent review and effective-dated NPC career intention. Both write provenance events, enforce source-reference idempotency and preserve the append-only ledgers. The deterministic NPC policy v1 requires a complete incumbent review and a current NPC intention; missing or insufficient evidence holds the final tick rather than guessing. It scores only the five assessable performance dimensions while BP31 final integrity/conduct findings are unavailable. The Chief renewal offer handler now evaluates unbound NPC incumbents automatically; player-bound incumbents still receive the player-facing offer. The disposable BP05 workflow applies and checks these functions. This slice records the NPC accept/reject decision; automatic next-term appointment and rejected-incumbent successor selection remain to be completed and tested. Production Neon remains unchanged.

## BP05 — Chief succession interview workflow (2026-11-30)
The previously identified cycle/interview gap is now closed in source/runtime: immutable term-bound selection cycles, frozen shortlist, controlled assessment writer and foreign key, player interview/appointment commands, and boundary scheduling for rejection and retirement are implemented. Accepted renewal now creates the next same-incumbent term with renewal_of_term_id. Python regression [46466735740](https://github.com/Joshuaogri/saltwater/actions/runs/46466735740) and disposable BP05 PostgreSQL acceptance [46465130952](https://github.com/Joshuaogri/saltwater/actions/runs/46465130952) passed. The new cycle/interview SQL writers now pass disposable row-level positive, negative, replay, immutability and separate-session concurrency checks. Remaining gaps are integrated player/NPC lifecycle end-to-end coverage and the wider cross-blueprint acceptance matrix. Details and remaining criteria are in [BP05 Chief succession interview workflow audit](docs/implementation/BP05-chief-succession-interview-workflow-gap-2026-11-30.md). BP05 remains PARTIAL; production Neon remains unchanged.

**BP05 lifecycle refinement (2026-11-30):** Further inspection confirms the existing BP07 sequential-occupancy and exact-retirement model already vacates the Chief post at the scheduled term/retirement boundary and rejects overlapping appointments. No new vacancy/termination ledger is needed. Accepted same-incumbent renewal now runs at the next term boundary, links `renewal_of_term_id`, and caps the new term at the verified retirement tick. Rejected renewal opens its successor cycle at the boundary after the outgoing appointment ceases occupancy. Details are recorded in the [Chief succession interview workflow gap](docs/implementation/BP05-chief-succession-interview-workflow-gap-2026-11-30.md).


## BP05 — term-bound Chief selection-cycle ledger (2026-11-30)

Proposal `0084_bp05_chief_selection_cycle_and_assessment_writers.sql` adds an immutable selection-cycle ledger tied to the outgoing Chief term, freezes the ordered shortlist and links interview assessments to a real cycle with a foreign key. The controlled cycle writer requires a rejected-renewal or mandatory-retirement event on the outgoing term's final tick, checks current substantive ranks and serving status, and validates the route/cohort and frozen shortlist shape. The controlled assessment writer accepts only one of the frozen candidates, exactly six 0–100 dimensions, and the cycle tick; both writers preserve provenance and replay consistency. Legacy assessment rows are retained, and the proposal deliberately stops if any historical cycle UUID cannot be reconciled rather than deleting or silently remapping records. The disposable BP05 workflow now applies and contract-checks this proposal. Runtime cycle creation, player interview commands and boundary lifecycle handover are now implemented. Direct row-level positive/negative/replay/concurrency fixtures for the cycle and assessment SQL writers remain outstanding. Production Neon remains unchanged.


**BP05 runtime read-model follow-through (2026-11-30):** `PostgresChiefSelectionStore` now reads candidates only from the persisted cycle's frozen shortlist, checks the cycle is current at its opening tick, verifies BP07 service-year readings against the frozen cohort, and rejects assessments for people outside that shortlist. Current rank changes cannot silently replace candidates at selection time. Runtime cycle creation and player interview command wiring are now complete; remaining work is direct row-level SQL writer acceptance and integrated lifecycle coverage.


**BP05 player-operated succession workflow (2026-11-30):** The runtime now exposes chief selection to open a term-bound cycle at the next exclusive term boundary after rejected renewal, or the exact exclusive boundary for mandatory retirement. It derives service years from BP07, freezes the first eligible 35-to-30 cohort and its top three substantive ranks, or the highest substantive-ranked serving officer below 30 years. The chief interview command records player-supplied six-dimension interview evidence through the controlled writer. Chief appoint selects from the frozen cycle and invokes the existing guarded appointment service. Commands are wired through the trusted player application. Unit coverage for cohort, ranking, fallback and exclusion rules has been added; rejected renewals are scheduled to open the frozen cycle at the next term boundary, after the outgoing appointment no longer occupies the Chief post. Player and NPC rejection use the same boundary workflow, with retry at that tick if opening fails. Mandatory retirement takes precedence over a renewal offer at the exact 35-year boundary; the BP07 retirement handler records the terminal Chief-term event and opens the successor cycle there. Full row-level database acceptance remains outstanding. Production Neon is unchanged.


**BP05 accepted-renewal appointment service (2026-11-30):** The Chief appointment service now supports an accepted renewal at the prior term's exact exclusive boundary. It verifies the prior term's accepted decision, retains the same incumbent and canonical post, and creates the next immutable appointment and term with renewal_of_term_id lineage. Accepted renewals are also scheduled automatically at the next term boundary through the Chief renewal appointment scheduler. Production Neon is unchanged.


**BP05 accepted-renewal scheduling (2026-11-30):** Accepted NPC renewals are now scheduled at the next term's exact exclusive boundary. The tick coordinator re-runs idempotent BP05 registrars after final-tick NPC decisions, so an acceptance can schedule the appointment before the clock advances. At the boundary, the renewal handler creates the next immutable appointment for the same incumbent, linked through renewal_of_term_id. Mandatory retirement remains higher priority and suppresses renewal offers when the term ends at the 35-year boundary. Production Neon remains unchanged.


**BP05 rejected-renewal boundary correction (2026-11-30):** A rejected Chief renewal now schedules succession-cycle opening for the next term boundary, when the outgoing appointment has ended and the Chief post is actually vacant. This avoids trying to appoint a successor while the outgoing Chief still occupies the post. The boundary scheduler is registered alongside renewal and retirement registrars; cycle opening and interviews then occur at the same vacant boundary tick. Production Neon remains unchanged.


**BP05 row-level SQL writer verification (2026-11-30):** Disposable PostgreSQL run [46468745964](https://github.com/Joshuaogri/saltwater/actions/runs/46468745964) passed positive cycle/interview writes, idempotent replay, source conflict, outsider rejection, changed-score replay rejection, invalid score rejection and append-only update checks. Full Python regression [46468746092](https://github.com/Joshuaogri/saltwater/actions/runs/46468746092) also passed. BP05 remains PARTIAL while separate-session writer concurrency and integrated end-to-end lifecycle acceptance remain.


**BP05 concurrent writer verification (2026-11-30):** Disposable PostgreSQL workflow [46469914346](https://github.com/Joshuaogri/saltwater/actions/runs/46469914346) passed two independent sessions submitting the same selection-cycle and interview-assessment requests; both sessions returned the same canonical identities and only one row/event was persisted for each. Full Python regression [46469914248](https://github.com/Joshuaogri/saltwater/actions/runs/46469914248) passed. Remaining BP05 work is integrated player/NPC lifecycle end-to-end acceptance and the wider cross-blueprint matrix.


**BP05 lifecycle integration regression (2026-11-30):** The full Python regression [46470506032](https://github.com/Joshuaogri/saltwater/actions/runs/46470506032) passed four composed player/NPC boundary scenarios: acceptance schedules the same-incumbent next term at the boundary, and rejection opens succession only after the outgoing post is vacant. The disposable database concurrency run [46469914346](https://github.com/Joshuaogri/saltwater/actions/runs/46469914346) also passed concurrent duplicate cycle and interview submissions. Remaining: a transaction-level end-to-end lifecycle fixture using real database appointment/succession writes and the wider cross-blueprint matrix.


**BP05 successor/renewal lineage verification (2026-11-30):** Disposable BP05 run [46471230292](https://github.com/Joshuaogri/saltwater/actions/runs/46471230292) passed the real-record path from rejected renewal to cycle/interview, successor appointment, and accepted same-incumbent renewal term linked by `renewal_of_term_id`. The same workflow passed two-session cycle/interview writer concurrency. Full Python regression [46471230447](https://github.com/Joshuaogri/saltwater/actions/runs/46471230447) passed the integrated player/NPC boundary routing tests. Remaining: one authenticated runtime-to-database end-to-end lifecycle including mandatory retirement, plus the wider cross-blueprint completion matrix.


**BP05 runtime/database E2E fixture correction (2026-11-30):** The first authenticated runtime-to-database integration attempt exposed a stale BP07 retirement test calendar payload that predated the BP37 canonical calendar contract. Its abbreviated `epoch_date/ticks_per_year` payload became the active temporal configuration before the BP05 E2E fixture ran, so BP07's later fixture could not supply a complete `month_cycle`. The retirement fixture now uses a complete, explicitly synthetic one-day-year calendar payload; tick 35 remains the exact 35-year boundary for that isolated test. This corrects test data only and does not alter production calendar configuration or Neon. The BP05 disposable workflow is being rerun.


**BP05 E2E fixture isolation refinement (2026-11-30):** The corrected BP07 fixture now provides a valid one-day-year calendar for its exact 35-year retirement scenario. The later BP05 Chief concurrency/runtime fixture must not inherit that calendar: it requires its own ten-tick-year test calendar so a newly appointed candidate remains in the intended below-30 service-year fallback cohort at the next boundary. The BP05 fixture now registers and activates its own versioned synthetic calendar unconditionally at its setup tick. Both calendars are test-only; production temporal configuration and Neon remain unchanged.


**BP05 mandatory-retirement succession E2E added (2026-11-30):** The disposable BP07 retirement fixture now records the terminal Chief-term event at the exact exclusive retirement boundary, creates a newly serving successor, opens a real below-30 fallback selection cycle and records a fresh six-dimension interview. A new authenticated runtime/database test consumes that cycle through the BP05 selection store and appointment service, then verifies the successor Chief term, same-tick appointment and canonical post occupancy. The later organisational-concurrency fixture advances beyond any Chief term boundary created by this earlier test to prevent overlapping test appointments. This acceptance is test-only; production Neon remains unchanged. Verification is pending.


**BP05 runtime/database succession acceptance verified (2026-11-30):** The complete focused disposable BP05 workflow [46475201935](https://github.com/Joshuaogri/saltwater/actions/runs/46475201935) passed, and the full Python regression [46475201951](https://github.com/Joshuaogri/saltwater/actions/runs/46475201951) passed. The database-backed tests now cover rejected renewal → frozen shortlist/interview → successor appointment → accepted same-incumbent renewal lineage, and a separate exact-boundary mandatory-retirement → terminal Chief-term event → controlled successor cycle/interview → runtime appointment to the vacant Chief post. The test calendar fixtures are isolated and no Chief appointment overlaps. BP05 remains PARTIAL: authenticated player/NPC decision-to-database lifecycle acceptance, BP03 historical life/scope-at-tick eligibility, remaining graph dependency negative paths and the full cross-blueprint operational matrix remain. Production Neon remains unchanged.


**BP03 historical life/scope eligibility wired into BP05 (2026-11-30):** Migration `0073_bp03_historical_population_state_reader.sql` and proposal `0085_bp03_historical_population_state_reader.sql` add a historical `population_state_at_tick` reader over immutable population history. The controlled Chief cycle writer and runtime selection store now both reject missing, deceased or out-of-scope candidates at the selection tick. The BP05 disposable workflow checks historical pre/post-death transitions and role grants; the Python store tests cover deceased, excluded and history-less candidates. The two Chief succession fixtures now mark active candidates as active police-service members in the BP03 population scope. Verification pending. Production Neon remains unchanged.


**BP05 coordinated graph dependency acceptance (2026-11-30):** The disposable reorganisation test now submits two simultaneous component-parent moves in one manifest and verifies both temporal parent/reporting-link histories. It also tests rejection of a parent move when its required existing parent-reporting dependency is absent, and rejection of duplicate component-parent manifest entries, with no partial reorganisation records. Verification pending. Production Neon remains unchanged.


**BP05 historical eligibility and graph dependency verification (2026-11-30):** Focused disposable PostgreSQL workflow [46477932627](https://github.com/Joshuaogri/saltwater/actions/runs/46477932627) passed all steps, including the BP03 historical life/scope reader, simultaneous Recruitment/Academy hierarchy moves, missing parent-reporting dependency rejection, duplicate component-parent rejection, both Chief succession E2E paths, and the existing rollback/concurrency suites. Python regression [46477360009](https://github.com/Joshuaogri/saltwater/actions/runs/46477360009) passed, including the new fail-closed deceased/out-of-scope/missing-history selection tests. BP05 remains PARTIAL pending authenticated player/NPC decision-to-database lifecycle acceptance and the remaining cross-blueprint operational reconciliation. Production Neon remains unchanged.


**BP05 authenticated NPC/player renewal lifecycle E2E verified (2026-11-30):** The focused disposable BP05 workflow [46479036642](https://github.com/Joshuaogri/saltwater/actions/runs/46479036642) passed. Its database-backed runtime test now starts from a frozen succession cycle and successor appointment, records evidence-backed NPC review and career intention, advances the real tick scheduler to an NPC renewal decision and same-incumbent renewal appointment, then binds the incumbent to an active player principal and uses the player-facing `chief status` and `chief accept` commands to record an authenticated decision and schedule the next same-incumbent renewal appointment. The run output confirms both NPC policy/scheduler renewal and authenticated player renewal. Full Python regression [46479036649](https://github.com/Joshuaogri/saltwater/actions/runs/46479036649) passed. Combined with the exact-boundary mandatory-retirement successor E2E and the rejected-renewal succession path, all identified BP05 Chief lifecycle E2E paths now have disposable database coverage. Production Neon remains unchanged.


**BP05 paused-clock lifecycle acceptance verified (2026-11-30):** Focused disposable BP05 workflow [46480027092](https://github.com/Joshuaogri/saltwater/actions/runs/46480027092) passed, including a real runtime pause/resume around negative database tests. While paused, the game tick remained unchanged; Chief term event, review, NPC intention, NPC evaluation, selection-cycle, and interview writers all rejected mutations, and the retirement/tick coordinator refused to advance. Runtime resumed cleanly at the same tick. Full Python regression [46480027291](https://github.com/Joshuaogri/saltwater/actions/runs/46480027291) passed. BP35/BP37 pause/clock execution is now verified for the BP05 lifecycle path. Production Neon remains unchanged.


**BP05 player renewal replay correction (2026-11-30):** The runtime/database E2E exposed a mismatch between the first response and same-command retry: the initial controlled writer returns the canonical simulation event ID, while the replay lookup returned the separate Chief-term-event row ID. The player renewal replay now returns `source_event_id`, so both calls return the original canonical event identifier. The SQL contract acceptance checks that replay uses the canonical source event. This is a targeted idempotency correction; no production Neon write was made.


**BP42-scoped Chief renewal read/decision boundary verified (2026-11-30):** Migration `0074_bp05_player_renewal_command_boundary.sql` adds `player_chief_renewal_offer` and `respond_to_player_chief_renewal` SECURITY DEFINER functions. They expose only the active player's current offer, derive the decision actor from the player's active identity binding, write through the controlled Chief lifecycle writer, and return the original canonical simulation event ID on same-term replay. Execution is granted to `sw_game_command`, not `sw_game_readonly`. `PostgresPlayerChiefRenewalService` now calls these functions rather than querying identity, principal, term and event tables directly. The focused BP05 workflow [46481840406](https://github.com/Joshuaogri/saltwater/actions/runs/46481840406) and Python regression [46481840451](https://github.com/Joshuaogri/saltwater/actions/runs/46481840451) both passed. The runtime/database E2E verifies that a different player cannot view or decide the offer, that the bound player can accept it, and that a retry returns the same canonical event. Remaining BP42 read surfaces are still under audit. Production Neon remains unchanged.


**BP05 staffing totals reconciled to the 500-post establishment (2026-11-30):** Directly counted the source slot definitions in `db/proposals/0023_bp05_police_architecture.sql`: 378 explicitly sworn posts, 82 explicitly civilian posts and 40 mixed posts (20 safeguarding, 10 training, 10 custody), totalling exactly 500. The 378/82 groups map directly to BP06's `sworn_officer`/`civilian_employee` categories; the 40 mixed posts cannot safely be assigned one category because the position definitions allow sworn rank ranges but do not state the civilian/sworn incumbent split. This is the actual source-derived distribution, not the 400/75/25 disposable fixture. Individual candidate assignment, BP03 materialisation, BP06 dossiers and BP07/BP08 occupancy remain pending that one mixed-role category rule. Production Neon remains unchanged.


**Approved Saltwater opening police cohort category allocation (2026-11-30):** User approved classifying all 40 mixed BP05 posts as sworn. The 500-post establishment now allocates 418 `sworn_officer` and 82 `civilian_employee`. The reproducible allocation manifest `data/people/saltwater-opening-police-person-category-allocation-v1.json` assigns the first 418 candidate refs to sworn and the remaining 82 to civilian, bound to the source seed blob SHA. This is category assignment only, not individual post/rank/unit allocation. BP03 identity materialisation and persistent SW-UNS reservations remain pending; no BP06 dossiers or BP07/BP08 occupancy created; production import remains false and Neon unchanged.


**BP03 opening police identity materialisation source import (2026-11-30):** Added `db/seed/bp03_opening_police_identity_materialisation.sql`, a reproducible source-side import that consumes the immutable 500-candidate BP03 seed and approved 418/82 category overlay, creates canonical BP03 person identities through `sw_people.create_person`, reserves each canonical name through SW-UNS, and assigns the active-police-service population qualification. It validates the exact 500/418/82 cohort totals and identity/qualification counts. Personnel categories are validated but remain BP06-owned; the script does not create personnel dossiers, ranks, post appointments or BP08 memberships. This source script has not yet been run in disposable PostgreSQL acceptance or production Neon; production import remains unauthorized and Neon unchanged.


**BP03-to-BP06 opening police cohort disposable acceptance passed (2026-11-30):** Workflow [46496067117](https://github.com/Joshuaogri/saltwater/actions/runs/46496067117) passed against fresh PostgreSQL 16. It materialised 500 canonical BP03 person identities, reserved their names through SW-UNS, applied the active-police-service population qualification, reran the import to verify idempotency, and provisioned the BP06 opening cohort from those exact canonical person IDs. Verified totals: 500 BP03 people; 500 BP06 personnel dossiers; 500 primary service engagements; 500 appointment events; 500 cohort links; population counter 500; 418 sworn officers and 82 civilian employees. No ranks, post appointments or BP08 unit memberships were created by this acceptance. Production import remains unauthorized; Neon unchanged.


**BP07 opening NPC career episodes passed disposable acceptance (2026-11-30):** The BP03/BP06/BP07 opening-cohort workflow [46496588055](https://github.com/Joshuaogri/saltwater/actions/runs/46496588055) passed. It created 500 active established NPC career episodes and 500 career-opening history events from the BP06 cohort. The NPC history records the BP06 cohort as its authority source rather than incorrectly labelling the entries as accepted player recruit intakes. No substantive ranks, authorised-post appointments or BP08 unit memberships were assigned or created. This preserves the rule that a person-to-post/rank allocation must not be fabricated. Production import remains unauthorized; Neon unchanged.


**BP08 unit/deployment implementation reconciliation (2026-11-30):** BP08 is now accurately recorded as PARTIAL in `docs/blueprint/divisions/BP-08-UNITS-AND-DEPLOYMENT.md`. The 31-unit catalogue and 480 authorised-post establishment reconcile against BP05's effective-dated ownership ledger; the BP08 temporal-reader acceptance passed within BP05 architecture workflow [46483169407](https://github.com/Joshuaogri/saltwater/actions/runs/46483169407). BP07 career appointments are wired to create effective-dated BP08 memberships using the post's owner at the appointment tick, and proposal 0048 adds membership interval guards and current-tick readiness counting. The 500 opening personnel/career records have not been assigned invented ranks or posts, so no opening-cohort unit memberships are claimed. Command/supervisor assignments, duty rosters, geographic coverage, attachments, deployment lifecycle, and BP06/BP42 roster access remain outstanding. Full UNIT-001–UNIT-040 acceptance has not passed. No production Neon changes were made.


**BP07 deployment crew temporal-eligibility correction (2026-11-30):** Inspection found that authorised deployment creation could count a membership whose effective start was in the future, whose planned end had passed, or whose authorised post had moved to another unit. It also did not block reusing an unreleased membership on another live deployment. Proposal `0032_bp11_authorised_deployment_creation.sql` now checks the membership's effective interval, BP05 post ownership at the deployment tick, and existing live deployment-member assignments. The SQL acceptance file guards these predicates, and the PKG-001 disposable PostgreSQL workflow now triggers when the writer or test changes. Commits: `f7fa061f51832b04f76d698216dcbc2af526de60`, `9fb89830dd514afb789df5ad68b298319ad03246`, `422d16b6cc2a4ad91719504a36a3cca0f2887312`. This is a targeted deployment correctness fix, not a BP07 acceptance pass; BP07-AT-01/02/03 remain Not run until a staffed unit completes the end-to-end lifecycle. Production Neon remains unchanged.


## BP05 — criterion-level traceability (2026-11-30)

The BP05 acceptance specification now has a criterion-by-criterion evidence map covering all 49 AC-A01–AC-G12 requirements, their owners, source implementations, tests, workflow runs and remaining evidence gaps. See [BP05 criterion-to-test traceability matrix](docs/implementation/BP05-criterion-to-test-traceability-2026-11-30.md) and the [BP05 closeout reconciliation](docs/implementation/BP05-closeout-reconciliation-2026-11-30.md). This completes the traceability inventory, not BP05 acceptance: the positive occupied-post fixture is already verified; qualification assertions and several external owner interfaces remain outstanding. The explicit sequential-post/overlap rejection test now passes in BP05 workflow 46530092258. BP34 remains an active division and owns finance/procurement and funded-post authority; BP05 must preserve its structural interface and must not duplicate BP34 finance functions. Production Neon remains unchanged.


**BP05 completion recalculation (2026-11-30):** the criterion-level matrix records 38 Verified, 3 Partial, 6 external owner/scope Blocked and 2 external interagency Not evidenced out of 49. Excluding eight external owner/scope criteria leaves 41 BP05-owned/shared criteria: 92.7% strictly verified and 96.3% evidence-weighted. Across all 49 specification criteria, strict evidence is 77.6% and weighted coverage is 80.6%. The substantive-rank eligibility guard, occupied-post continuity through reorganisation and BP05/BP12 command-scope separation are verified. Full focused BP05 workflow [46533283532](https://github.com/Joshuaogri/saltwater/actions/runs/46533283532) passed all 36 substantive steps. AC-C06 remains Partial until BP32 qualification ownership is resolved; AC-F04 and AC-D03 are Verified. See the criterion matrix and closeout reconciliation for calculation and exclusions.


**AC-C06 update:** BP07 proposal `0088_bp07_position_rank_eligibility_guard.sql` now rejects sworn appointments when the effective substantive rank is outside the authorised position range. The negative-path test and full BP05 workflow [46531750993](https://github.com/Joshuaogri/saltwater/actions/runs/46531750993) passed. Specialist qualification verification remains BP32-owned and unresolved in active BP01–BP44 scope.


**AC-F04 update:** the disposable reorganisation test now starts with an actually occupied BP07 recruitment post and proves that its appointment and BP08 membership persist while the effective owner changes from Recruitment to Performance Assurance. BP08 readiness counts the officer under the new effective owner. The complete focused BP05 workflow [46532457347](https://github.com/Joshuaogri/saltwater/actions/runs/46532457347) passed.


**AC-D03 update:** the BP05 disposable acceptance now proves that permanent organisational command handovers and BP12 incident command handovers persist in separate ledgers. BP12 incident handover writes do not mutate BP05 organisational handover, career-post or structure-version records, and BP05 handovers do not create BP12 incident records. Full workflow [46533283532](https://github.com/Joshuaogri/saltwater/actions/runs/46533283532) passed.


**AC-G02 NPC staffing evidence:** the BP05 disposable acceptance now proves six NPC career/post appointments create six Patrol unit memberships, with five effective staff at both tick 0 and tick 10 across one-for-one command-post succession. BP07 readiness sees five active members, while the unit remains unavailable until independently verified. Workflow [46533868314](https://github.com/Joshuaogri/saltwater/actions/runs/46533868314) passed. AC-G02 remains Partial because a controlled autonomous NPC appointment/progression and fully staffed/deployable unit lifecycle is still outstanding; no blanket 480-post fill has been fabricated.


## BP07 — controlled NPC authorised-post appointment (2026-12-01)

Added source proposal `db/proposals/0089_bp07_controlled_npc_post_appointment.sql`. The SECURITY DEFINER command-role writer appoints an already-active, established NPC career with an existing substantive rank to one authorised post. It checks player-binding exclusion, active BP06 primary service, supported personnel/position category, post authorisation/effective timing/vacancy, no overlapping substantive appointment, and provenance-bound idempotent replay. Existing BP07 rank/post triggers and the BP08 membership trigger remain the authoritative validation and membership path; no parallel staffing or unit-membership model was introduced. The BP05 disposable workflow [46537876085](https://github.com/Joshuaogri/saltwater/actions/runs/46537876085) passed all 36 substantive steps, including successful appointment, exact replay, occupied-post rejection, under-ranked rejection with transaction rollback and duplicate-substantive-post rejection. PKG-001 workflow [46537876153](https://github.com/Joshuaogri/saltwater/actions/runs/46537876153) passed the BP05 appointment acceptance step but failed later in its separate BP10 field-activity/arrival-bridge test; no full PKG-001 pass is claimed. AC-G02 remains PARTIAL pending autonomous NPC progression and a complete staffed/deployable unit lifecycle. All changes are source/test/CI only; production Neon remains unchanged.


### BP07 controlled NPC appointment — concurrency verified (2026-12-01)

Added disposable PostgreSQL concurrency fixtures and a separate-session acceptance script for `sw_police.appoint_npc_to_authorised_post(...)`. Three temporary NPC personnel records are created at the current simulation tick, with active BP06 service, established NPC careers and substantive Constable rank; the fixtures are run after all other BP05 acceptance tests to avoid contaminating their canonical-state checks. Two simultaneous identical appointment calls both succeed and return the same canonical appointment UUID, with one event and one appointment. Two different NPCs competing for one authorised Patrol post produce exactly one successful appointment and one expected vacancy rejection. Full BP05 disposable workflow [46539807423](https://github.com/Joshuaogri/saltwater/actions/runs/46539807423) passed. AC-G02 remains PARTIAL pending autonomous NPC progression and the complete staffed/deployable unit lifecycle. The fixture is disposable CI data only; production Neon remains unchanged.


**BP07 — immutable NPC substantive-rank transition foundation (2026-12-01):** Proposal `0090_bp07_immutable_npc_rank_transition.sql` adds an append-only rank-closure ledger and controlled command-role writer. Rank history remains immutable: the old rank row is preserved, the closure event records its exclusive effective end tick, and current-rank/post-eligibility readers follow that boundary. Tests cover active NPC/player-binding/service checks, exact replay, duplicate closure rejection, and appending a higher-rank history row at the next tick. The final focused BP05 disposable workflow [46547762467](https://github.com/Joshuaogri/saltwater/actions/runs/46547762467) passed, including the new acceptance step. This is the history primitive only; it does not invent promotion policy or BP32 qualification evidence. AC-G02 remains Partial pending autonomous progression and a complete staffed/deployable unit lifecycle. Source, test and disposable CI changes only; production Neon remains unchanged.


## BP07 positive Patrol readiness and BP11 deployment lifecycle (2026-12-01)

The positive Patrol acceptance now uses the established Sergeant NPC from the disposable BP07 rank-transition fixture, appoints that officer to a vacant Patrol Unit Supervisor post through the controlled BP07 writer, records explicit Patrol availability, and verifies two effective Patrol members, one rank-qualified supervisor, ready resources and dispatch eligibility. Traffic remains unavailable and non-dispatchable. Focused BP05 disposable workflow [46624601512](https://github.com/Joshuaogri/saltwater/actions/runs/46624601512) passed all 45 steps.

BP11 proposal 0094_bp11_deployment_unit_state_synchronisation.sql extends the existing deployment transition writer so issue commits the unit, mobilisation marks it deployed, and terminal completion/cancellation/stand-down/rejection/reassignment releases the assigned crew. Availability is restored only if the latest unit state is still deployment-controlled (committed or deployed), preserving independent out-of-service, training or administrative states. The acceptance checks the invoker-scoped writer and these state/release rules.

The PKG-001 disposable workflow [46625595699](https://github.com/Joshuaogri/saltwater/actions/runs/46625595699) has passed the BP11 state-synchronisation acceptance and the combined BP10 field-activity / BP11 issue-acknowledgement-mobilisation-start-return / BP12 acknowledgement and arrival bridge acceptance step. The overall workflow is still running; no full PKG-001 pass is claimed until it completes. The end-to-end test also corrects its disposable crew fixture by adding explicit substantive Constable rank records and selecting rank-compatible authorised posts.

This is disposable PostgreSQL source/test/CI work only. Production Neon remains unchanged. The integrated PKG-001 run [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346), steps 19 and 22, now verifies all three BP07 acceptance tests.


## BP07 consolidated acceptance — vehicle reservation and integrated return (2026-12-01)

The BP07 vehicle-reservation proposal and acceptance now prove that a serviceable vehicle allocated to the responding unit is exclusively reserved to one live deployment, exact replay returns the same assignment/event, competing deployment reservation is rejected, terminal completion releases the deployment reservation, and the vehicle can be reused. The corrected BP12 exact-replay fixture and BP10 primary incident-location assertion also pass. PKG-001 run [46641033128](https://github.com/Joshuaogri/saltwater/actions/runs/46641033128) passed step 22 (vehicle reservation/release) and step 25 (positive Patrol readiness, authorised deployment lifecycle, BP10 field activity, and BP12 arrival/resolution bridge). BP07-AT-01/02/03 are Pass; the wider BP07 division remains PARTIAL because shift/duty assignment and broader patrol gameplay are still incomplete. The full PKG-001 run is still processing the separate BP04 20,000-name acceptance; no overall workflow pass is claimed. All database verification is disposable CI only; production Neon remains unchanged.


## BP09 — crime model and generation audit (2026-12-01)

The BP09 audit confirms that Saltwater already has a deterministic catalogue of **1,600 scenario archetypes** across 16 offence families, with ten method patterns and ten context patterns per family. The catalogue and its unit tests verify template coverage and declare fairness requirements, but they do not generate a live crime occurrence or prove case-world integration. The remaining vertical slice must generate a complete hidden truth before play, link canonical people/location and the BP08 incident, keep NPC knowledge source-bounded, and provide three independent evidence paths plus a credible alternative/exculpatory lead without leaking the solution to the player. BP09-AT-01/02/03 remain Not run. See [BP09 initial reconciliation](docs/implementation/BP09-consolidated-reconciliation-2026-12-01.md). No production Neon changes were made.


### BP09 occurrence-generation foundation (2026-12-01)

Added `runtime/crime_occurrence.py` and `tests/pkg001/test_crime_occurrence.py`. The pure generator uses the existing 1,600 archetypes and caller-supplied canonical world identities, fixes a hidden perpetrator/motive/chronology before play, generates three independent evidence channels plus an alternative lead, and returns a player projection that excludes hidden truth. NPC fact visibility is source-bounded and truth reveal requires the exact `bingo` token. The disposable PKG-001 workflow now runs the catalogue and occurrence unit tests. End-to-end BP09 acceptance remains open pending passing CI and integration with persistent incident/case records; production Neon remains unchanged.


### BP09 canonical persistence adapter foundation (2026-12-01)

Added `runtime/crime_occurrence_persistence.py` with unit coverage for mapping generated people to distinct canonical BP03 identities, validating the BP02 spatial reference, preserving witness-only fact knowledge, and building the trusted write payload including concealed truth. The disposable PKG-001 workflow now runs this test suite. The atomic PostgreSQL writer and end-to-end BP12 incident integration remain outstanding; BP09 acceptance is not yet passed and production Neon remains unchanged. See [BP09 reconciliation](docs/implementation/BP09-consolidated-reconciliation-2026-12-01.md).


### BP09 — atomic crime occurrence persistence writer (2026-12-01)

Proposal `0100_bp09_atomic_occurrence_writer.sql` adds the trusted `sw_crime.create_occurrence(jsonb)` transaction boundary. It validates canonical BP03 people and BP02 location identity, creates and links the BP12 incident/location, records victim and witness party events, and persists public facts, NPC knowledge and concealed truth atomically. Perpetrator identity stays outside ordinary incident parties and player projections; only the trusted command role can invoke the writer. Added disposable end-to-end acceptance for positive persistence, event-backed linkage, witness knowledge, discovery timing, replay, conflict rejection and rollback. A first CI attempt found and corrected a Python test-fixture issue; the fresh validation is pending. Acceptance remains unverified and BP09-AT-01/02/03 remain Not run. Production Neon remains unchanged.


## BP05 AC-C06 / BP06 qualification eligibility contract — 2026-12-01

The consolidated BP01–BP15 ownership map assigns essential specialist training and qualification records to **BP06 — Police Personnel and Careers**. Former BP32 references are legacy traceability only; no standalone BP32 system is to be created. Added [the BP06 specialist qualification eligibility contract](docs/implementation/BP06-specialist-qualification-eligibility-contract-2026-12-01.md), defining the minimum effective-tick qualification/exception decision interface consumed by BP07 post appointments and verified through BP05 AC-C06 acceptance. This is a source contract and scope/ownership correction only: qualification tables, award writers, BP07 enforcement integration and disposable acceptance are not yet implemented or passed. AC-C06 remains Partial. No production Neon changes were made.


## BP06 qualification ownership correction and BP09 next step — 2026-12-01

The BP06 qualification interface is a minimal reference/eligibility layer, not a transfer of training authority: BP32 remains the owner of qualification standards, training and assessment. BP06 stores BP32-sourced verified outcome references and the BP07 appointment path enforces the required Investigator reference. The corrected [BP06 qualification-reference and role-eligibility interface](docs/implementation/BP06-specialist-qualification-eligibility-contract-2026-12-01.md) supersedes the earlier draft wording that incorrectly assigned qualification authority to BP06.

The next incomplete consolidated division is BP09. The prior disposable run [46660066419](https://github.com/Joshuaogri/saltwater/actions/runs/46660066419) failed before BP09 checks because its workflow revision omitted the BP03 migration 0052 invocation before migration 0053. Current main explicitly applies 0052 before 0053; the workflow dependency comment was committed to trigger a fresh disposable run. BP09 remains 0/3 until that run completes its SQL writer and integration checks. Production Neon remains unchanged.


## PKG-001 geography root assertion correction — 2026-12-01

Disposable run [46712934006](https://github.com/Joshuaogri/saltwater/actions/runs/46712934006) built and imported the accepted BP02 operational geography package and applied migration 0056 successfully. The legacy PKG-001 smoke test then failed because it counted every row in `sw_geo.entity` and expected only two roots; migration 0056 correctly adds 4,914 BP02 child identities, producing 4,916 total entities. Corrected `tests/pkg001/database_acceptance.sql` to assert the two stable root identities (`saltwater-state` kind 1 and `saltwater-city` kind 2), and that both have parentless version-one records, without rejecting legitimate child identities. This is a disposable acceptance-test correction, not a change to canonical geography or production data. The new workflow run must pass before BP09 acceptance can proceed. Production Neon remains unchanged.


## BP09 validation update — 2026-12-01

The first fresh disposable run after the BP03 migration-order correction stopped at the general database acceptance check, before BP09, because the geography-root assertion incorrectly counted child geography identities as roots. The assertion now identifies the two canonical roots by stable entity code and validates their parentless version-one records. The PKG-001 workflow now also triggers when this database acceptance test changes. BP09-AT-01/02/03 remain Not run pending a fresh successful integrated disposable run. No production Neon writes were made.


## PKG-001 canonical geography hierarchy assertion correction — 2026-12-01

Disposable run [46714606504](https://github.com/Joshuaogri/saltwater/actions/runs/46714606504) passed BP02 package construction and foundation/migration application, then failed the general database acceptance test. The remaining assertion had incorrectly required both canonical geography entities to be parentless. BP02's actual hierarchy is a parentless sovereign-state root with the playable city as its child. Corrected the test to assert that exact parent relationship, based on proposal 0002's canonical seed. The previous README statement that both records were parentless was incorrect and is superseded. BP09 tests were not reached; BP09-AT-01/02/03 remain Not run. The change is test-only; production Neon remains unchanged.


## PKG-001 geography fixture correction — 2026-12-01

The latest disposable run [46753677526](https://github.com/Joshuaogri/saltwater/actions/runs/46753677526) passed the BP02 package build, foundation/migration application, permission-reader check and general PKG-001 database acceptance. It then stopped in the SW-GEO-V1 identity-map fixture because its canonical names (for example, `Westgate`) were already permanently reserved by the operational geography package. The fixture now prefixes its 100 synthetic display names with `PKG001 ` before inserting versions, keeping fixture-only names distinct from canonical source names. This change is confined to the disposable acceptance fixture; BP09 checks were skipped in that failed run and remain 0/3 verified. A fresh PKG-001 run is required. Production Neon remains unchanged.


## PKG-001 geography fixture SQL delimiter correction — 2026-12-01

The fresh disposable run [46754609819](https://github.com/Joshuaogri/saltwater/actions/runs/46754609819) passed BP02 operational package construction, foundation and PKG-001 migrations, BP42 permission-reader verification, and general database acceptance. It then failed when PostgreSQL parsed the first anonymous block in `tests/pkg001/geography_identity_map_acceptance.sql`: the block ended with `END $;` instead of the required `END $$;`. Corrected the fixture delimiter in commit `3aaee314af5c4ccfd153bba334d5b4311d766100`. This is a disposable test-fixture syntax correction only. BP09 checks were skipped and remain unverified pending a fresh successful run. Production Neon remains unchanged.


## PKG-001 recruit-entry fixture provenance correction — 2026-12-01

The integrated disposable run [46755871943](https://github.com/Joshuaogri/saltwater/actions/runs/46755871943) has now passed the BP02 operational geography package build, foundation and PKG-001 migrations, BP42 permission-reader check, general database acceptance, SW-GEO-V1 identity-map materialisation, and **BP09 occurrence-storage/player-hidden-truth boundary acceptance**. It then failed in the PKG-003 recruit-entry acceptance fixture: the manually inserted supervisor appointment event omitted the required `authorised_by_principal_id` provenance attribute. Corrected the disposable fixture in commit `503f10121d6d0e56903337b5fa790670727d77fb` to include the existing test approver principal in that event payload. This does not weaken the production trigger or alter production data. BP09's later catalogue, occurrence, persistence and atomic-writer checks were skipped after the earlier PKG-003 failure; BP09 is therefore not yet fully accepted. A fresh integrated run is required. Production Neon remains unchanged.


## Production Neon read-only inventory — 2026-12-01

The production Neon inventory was rechecked read-only during the BP01–BP44 restoration. The default `production` branch contains 21 base tables across `sw_core` (3), `sw_geo` (16) and `sw_ops` (2), plus the public schema with no base tables. `sw_core.world_config` has one row; the simulation event/type tables are empty. BP02 geography is populated (8 districts, 24 neighbourhoods, 42 roads, 685 road segments, 420 parcels, 420 addresses and 2,948 access points). No BP03 population or police/case/evidence/justice domain tables are present in production. Database size was 16,752,640 bytes; user-table relation size was 7,012,352 bytes. No writes were performed. See the [full read-only Neon inventory](docs/implementation/neon-production-inventory-2026-12-01.md).


## Test rationalisation — 2026-12-01

The approved coverage-preserving test rationalisation is tracked in [the test rationalisation and coverage-preservation register](docs/implementation/TEST-RATIONALISATION-AND-COVERAGE-PRESERVATION-2026-12-01.md). BP01–BP04 completed evidence is frozen; BP05's substantial architecture coverage is protected. The primary deduplication scope is BP06–BP44. No acceptance scenario is removed merely to reduce counts: every retirement requires a validated replacement and complete requirement-to-test traceability. No production Neon writes are authorised.


The first semantic overlap review covers 722 original acceptance scenarios across BP06–BP14. It identifies shared contract harness candidates for former population cap (historical; superseded), paused time, idempotency, projection rebuild/recovery and access control without retiring any unique scenario. See the [BP06–BP14 cross-division test overlap audit](docs/implementation/BP06-BP14-CROSS-DIVISION-TEST-OVERLAP-AUDIT-2026-12-01.md).

The BP15–BP44 review found no safe basis to retire acceptance IDs: most divisions have no division-wide executable suite yet, while BP35/BP37/BP38/BP39/BP40/BP42/BP43/BP44 contain only bounded implementation/test slices. The reduction opportunity is shared fixtures and harnesses, with unique domain assertions and security/recovery/concurrency gates preserved. See the [BP15–BP44 overlap audit](docs/implementation/BP15-BP44-CROSS-DIVISION-TEST-OVERLAP-AUDIT-2026-12-01.md).


A code-level inventory of current BP06–BP08 disposable acceptance assets found repeated BP06 person/personnel/career fixture setup, but distinct domain assertions; BP07's post/rank/readiness tests are deliberately sequential and fixture-dependent. No test is retired. See the [BP06–BP08 executable test inventory](docs/implementation/BP06-BP08-EXECUTABLE-TEST-INVENTORY-2026-12-01.md).


The [BP06–BP08 canonical traceability matrix](docs/implementation/BP06-BP08-CANONICAL-TEST-TRACEABILITY-2026-12-01.md) now maps inspected SQL assertions conservatively to the restored PERS/CAREER/UNIT catalogues. Legacy consolidated test labels are not treated as canonical IDs; unmapped scenarios remain unverified. No tests or acceptance IDs have been retired.


**CI execution audit:** the BP06–BP08 traceability record now distinguishes repository test files from tests actually invoked by PKG-001. Several BP06/BP07 files are not independent steps in that workflow, so their presence is not counted as executed acceptance evidence. Their fixture dependencies and concurrency runner must be reconciled before enabling them.


The [BP06–BP08 disposable runner plan](docs/implementation/BP06-BP08-DISPOSABLE-RUNNER-PLAN-2026-12-01.md) records fixture preconditions and safe execution boundaries for focused tests missing from PKG-001. It recommends isolated disposable jobs rather than appending state-resetting tests to the existing shared runtime sequence.
