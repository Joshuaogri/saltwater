# BP-33 — Human Resources

**Project:** Saltwater — fictional, text-first police simulation  
**Design:** APPROVED  
**Implementation:** COMPACT_EXECUTABLE_BASELINE  
**Status:** COMPLETE — compact single-player gameplay scope
**Automated verification:** PASSED — BP33 domain and player-interface tests, plus compile, in GitHub Actions run `48557822018`
**Production Neon persistence (2026-12-28):** BP33 owner migrations 0001–0016 (16/16) are installed. Migrations 0012–0016 add civilian assignment attributes, controlled employment starts, requisitions, candidate evidence and weekly shifts. Read-only production checksum/schema verification passed in run `52339580463`. The 500 existing police employment rows remain unchanged; civilian requisition/evidence/weekly-shift tables are empty. This is a schema/writer release, not a 9,000-person civilian employment materialisation.

## Simple operating model

BP33 records employment administration, approved leave and actual attendance. It references existing BP03 people and BP04 employers; it does not create duplicate people or employer records. The player controls their own officer's choices. The NPC Director handles NPC employers, managers and HR staff.

## Ownership

- BP03 owns people and population accounting.
- BP04 owns employers, businesses and workplaces.
- BP05 owns police posts, rank and authority.
- BP06 owns police personnel dossiers; BP07 owns police career decisions.
- BP08 owns duty rosters, assignments and deployment.
- BP10 owns field activity.
- BP32 owns police training and qualifications.
- BP34 owns payroll calculations, benefits accounting and ledger posting.
- BP37 owns simulation time; BP38/BP39 own future durable storage.

## Compact workflow

1. Reference an existing employment record.
2. Record an authorised leave decision with category, policy and simulation-time interval.
3. Cancel approved leave only with a recorded authority; retain the original decision.
4. Record actual attendance against a planned shift, including status and actual times.
5. Mark attendance reported, verified, disputed or unverified.
6. Expose verified attendance as an input to BP34; BP33 never calculates or posts pay.

## Rules

- Approved leave changes availability; declined leave does not.
- Leave intervals use simulation ticks and do not progress while the game is paused.
- Actual attendance does not rewrite BP08's planned roster or imply operational deployment.
- Reported attendance is not automatically verified or payable.
- Employment, leave and attendance records reference existing person/employment IDs.
- Every action has a unique event ID, player/NPC Director attribution and monotonic simulation tick.
- No off-screen progression, hidden-truth access, unsolicited investigation hints, media or real-world identity checks.
- BP33 civilian HR assignment and employment structures are now installed in production Neon under BP33 owner migrations. No civilian requisition, candidate-evidence or weekly-shift activity was seeded. Existing leave/attendance player commands remain distinct from the newly installed civilian employment foundation.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **10 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.

## Player-facing compact HR workflow

The existing BP33 runtime is connected to the text-first player interface through `hr`. NPC Director HR staff record leave decisions and cancellations and verify attendance; the player can report their own actual attendance.

- `hr list`
- `hr leave <leave-ref> <employment-ref> <category> <APPROVED|DECLINED> <start-tick> <end-tick> <authority-ref> <policy-ref> "<reason>"`
- `hr leave-show <leave-ref>`
- `hr cancel-leave <leave-ref> <authority-ref> "<reason>"`
- `hr attendance <attendance-ref> <employment-ref> <shift-ref> <status> <reported|verified|disputed|unverified> <start-tick|-> <end-tick|-> "<reason>"`
- `hr attendance-show <attendance-ref>`
- `hr payroll-check <attendance-ref>`

Approved leave affects availability only during its simulation-tick interval; declined leave does not. Cancellation requires authority and preserves history. Worked attendance requires actual start/end ticks. Only verified attendance is exposed as a BP34 payroll input; BP33 does not calculate or post pay.

Focused verification run `48557822018` passed compilation and both BP33 domain/player-interface suites. Production migration checksum/schema verification passed in run `52339580463`; the civilian HR schema is durable, while no new civilian activity records were seeded. The earlier in-memory leave/attendance command path is not itself claimed as durable.


---

## Civilian occupations and assignment foundation — initial implementation

The initial civilian employment foundation is implemented in `runtime/bp33_civilian_employment.py`.

- Exactly 120 stable occupation IDs across 12 economic sectors.
- Shared skill identifiers and sector-level specialisation options; no duplicated skill catalogue per occupation.
- Five reusable career levels: entry, junior, experienced, senior and lead.
- Regulated occupations require explicit qualification references at assignment time.
- Six reusable work-pattern templates; they are not BP37 event IDs or actual employee rosters.
- Assignments reference existing BP03 person IDs and BP04 employer IDs. They do not create people, employers, vacancies or database rows.
- Basic validation covers occupation/specialisation, skills, qualifications, employer type, hours and known work-pattern templates. Reusing a template is allowed; actual shift conflicts cannot be inferred until an employee-roster owner exists.
- Assignment closure preserves the original immutable assignment value and returns an ended version.

Focused tests are in `tests/test_bp33_civilian_employment.py`. The catalogue and assignment module is a pure in-memory domain foundation. It is **not** yet a complete operational civilian employment service: BP03/BP04 reference resolution, employee roster creation/conflict checking, vacancy management, NPC Director hiring decisions, BP33 durable employment records, contract/leave/attendance integration and BP34 payroll hand-off remain to be connected and verified. No Neon migration, seed, upload or production write is authorised or performed.


## Civilian assignment persistence clarification — 2026-12-13

The 120-occupation catalogue and assignment rules are a domain foundation only. The existing BP37 `sw_runtime.schedule` table is a tick-based due-event queue; it is **not** a recurring employee roster. BP04 business operating profiles describe establishment opening and staff-shift patterns, not an individual's confirmed work roster. The earlier `schedule_ref` field incorrectly implied an existing BP37 employee schedule ID. The domain field is now `schedule_template_id`; template reuse is allowed and no employee-roster conflict check is claimed.

An additive schema proposal is now recorded at `db/proposals/0285_bp33_civilian_assignment_attributes.sql`. It extends the existing `sw_hr.employment` record with the catalogue ID, specialisation, career level, reusable skill and qualification references, work-pattern template and contracted weekly hours. It deliberately does not create another employment table or mislabel a BP37 due-event as a work roster.

**Proposal status: DISPOSABLE TEST PASSED; NOT APPLIED TO NEON.** GitHub Actions run `49113784587` applied the prerequisite migration prefix through 0049, applied this proposal to disposable PostgreSQL, and passed the schema acceptance assertions. No production database was changed. The proposal does not establish a complete occupation-catalogue foreign key, a recurring roster, shift-conflict detection, or a live BP03/BP04 resolver. Those remain explicit integration work. Existing BP33 compact HR completion status is separate from this new civilian employment extension.

## Civilian employment start writer — proposal 0286

- Added `db/proposals/0286_bp33_civilian_employment_start_writer.sql` as an additive proposal only.
- The controlled `sw_hr.start_civilian_employment(...)` function writes to the existing canonical `sw_hr.employment` table and requires an existing BP03 person and BP04 business or organisation.
- The writer is idempotent, uses a fixed `SECURITY DEFINER` search path, and grants execution only to `sw_game_command`; direct table writes remain revoked from the game roles.
- The writer stores the BP33 occupation and assignment attributes added by proposal 0285. Its work-pattern value is a reusable BP33 template, not a BP37 event ID or a live employee roster.
- Disposable acceptance checks function security and rejection of an unknown BP03 person. The successful end-to-end fixture using a canonical BP03 person and BP04 employer passed in disposable PostgreSQL run 49115764607.
- Status: **DISPOSABLE SCHEMA AND WRITER ACCEPTANCE PASSED; NOT APPLIED TO NEON.**

### Writer validation update

- The disposable writer workflow passed its initial security/fail-closed run: GitHub Actions run 49115055234.
- The writer now explicitly rejects NULL employment status, evidence class, career level and schedule template values rather than relying on SQL three-valued logic or later table constraints.
- The acceptance suite now adds disposable BP03 person and BP04 business fixtures, checks first employment creation, verifies an identical idempotent replay, and asserts exactly one employment row and one start event.
- Positive-path verification passed in GitHub Actions run 49115764607, including one-row/one-event idempotency checks. No production Neon changes.


## Civilian employment runtime adapter — 2026-12-13

Added `runtime/bp33_civilian_employment_store.py`, a deliberately thin adapter that calls only `sw_hr.start_civilian_employment(...)` with bound parameters. It performs no direct table DML, creates no identities, and returns the writer's employment ID/status/idempotent-replay result. Database errors are wrapped without exposing database message text.

The adapter expects a trusted connection already operating as `sw_game_command`; it does not change database roles or bypass BP42. It is not yet composed into the live player command application because proposals 0285/0286 have not been installed in the production database and the authenticated NPC Director service-identity path still needs to be connected. The focused workflow compiled and tested the adapter in isolation successfully in GitHub Actions run 49116240856. This is an adapter milestone, not a claim that civilian hiring is live or durable in the running game.


## Player-facing civilian occupation catalogue — 2026-12-13

Added read-only BP33 catalogue browsing to the existing `hr` command, using the canonical 120-occupation catalogue (no duplicate catalogue or employer/person records):

- `hr occupations` lists all 120 occupations grouped into the 12 sectors.
- `hr occupations RET` filters to one sector by its stable sector code.
- `hr occupation OCC-HEA-002` shows the occupation's specialisations, required skills, career levels, eligible employer types and regulated-qualification requirement.
- Both catalogue actions require BP42 read permission for `catalogue:bp33:occupations`.

GitHub Actions run 49116581992 passed: compile plus 27 BP33 domain/player tests, including sector filtering, occupation details and denied catalogue access. This exposes the catalogue in the player interface only; it does not yet create civilian jobs, resolve live BP03/BP04 references, or create recurring employee rosters.


## NPC Director civilian assignment service — 2026-12-13

Added `runtime/bp33_civilian_employment_service.py`. The service permits only an NPC Director actor, checks BP42 authorisation for the person, employer and employment record, resolves an existing BP03 person and exactly one canonical BP04 business or organisation, verifies BP32 qualifications through an injected verifier, validates the assignment with the BP33 catalogue, and delegates persistence to the controlled BP33 writer. It creates no person, employer, qualification or roster and performs no direct SQL table writes.

Focused GitHub Actions run 49116809301 passed: 34 BP33 tests, including seven new NPC Director service tests for the successful path and fail-closed cases (non-Director actor, missing BP03 person, missing BP04 employer, ambiguous employer identity, BP42 denial and failed BP32 qualification verification).

This is a tested service boundary, not yet a live hiring cycle. The running Simulation Director does not yet supply canonical BP03/BP04 resolvers, a BP32 qualification verifier, or the trusted BP42 command-role database connection to this service. Proposals 0285/0286 remain unapplied in production; no Neon changes were made. Employee recurring rosters and BP37 conflict checks remain unimplemented.


## Canonical BP03/BP04 reference resolver — 2026-12-13

Added `runtime/bp33_civilian_employment_postgres.py`, a read-only resolver using the existing trusted PostgreSQL connection factory. It resolves BP03 integer person IDs and BP04 business/organisation IDs; retrieves a business's primary establishment; rejects cross-register ID ambiguity; and fails closed for unsupported organisation types. All SQL is parameterised SELECT-only. It does not create records, change roles, or write Neon.

Focused GitHub Actions run 49116969061 passed: 41 BP33 tests, including seven resolver tests. The resolver and NPC Director service are tested independently; they are not yet composed into the live Simulation Director or production command runtime. The live integration still requires the approved BP33 schema proposals, trusted command-role connection, BP32 qualification verifier and canonical BP42 policy wiring.


## BP33 service composition factory — 2026-12-13

Added `create_postgres_bp33_civilian_employment_service(...)` to the Postgres adapter module. It composes the read-only BP03/BP04 resolver and controlled BP33 writer over the same trusted connection factory while requiring the caller to inject BP42 authorisation and BP32 qualification verification. No role switching, new database layer, direct table DML or production writes are introduced.

GitHub Actions run 49117072552 passed all 42 BP33 tests, including the composition-factory check. The resulting service is ready for a future authenticated NPC Director integration, but is not yet wired into the live Simulation Director. Production Neon remains unchanged.


## Simulation Director hiring-cycle integration — 2026-12-13

Added `runtime/bp33_civilian_employment_supervisor.py`, a bounded supervisor that asks an injected NPC Director requisition provider for at most one assignment candidate per simulation cycle. It fixes the actor identity to the configured `npc-director:` reference (the queue cannot spoof a player or another actor), and delegates all assignment validation, BP03/BP04 resolution, BP32 qualification verification, BP42 checks and persistence to the existing BP33 employment service.

Extended `runtime/simulation_director.py` with an optional BP33 supervisor hook. When configured, the Director requires the explicit BP42 `npc.employment.process` permission before running it. The hook runs only during an active simulation with the player present; paused/stopped cycles do not process civilian hiring. It does not advance time or create vacancies, people, employers or rosters.

GitHub Actions run 49117330879 passed all 65 BP33 and Simulation Director tests, including active-cycle execution, pause freeze, BP42 denial, queue identity protection and fail-closed queue errors.

**Integration status:** the shared Simulation Director now supports the BP33 hiring supervisor, but the production application has not yet supplied a durable requisition queue/provider or composed the trusted BP33 service with the real BP42 service-principal credential resolver and BP32 qualification store. Therefore no civilian hiring is yet claimed to occur in the live running game. Production Neon remains unchanged; proposals 0285/0286 remain unapplied.


## Trusted application composition — 2026-12-13

The BP33 civilian employment supervisor is now an optional dependency of the existing `create_postgres_player_application(...)` composition root. When a trusted host supplies a supervisor, the application exposes it on `PostgresPlayerApplication` and passes that exact instance to the existing shared Simulation Director. Invalid supervisor objects are rejected during composition. No second director or separate application runtime is created.

GitHub Actions run 49117558494 passed 109 BP33, Simulation Director and player-application tests, including both application composition and invalid-injection checks.

The supervisor remains opt-in. The current production host does not yet supply a BP33 requisition provider, BP33 restricted command-role connection, BP36 NPC Director credential-backed authorizer, or BP32 qualification verifier as one configured set. Therefore the default application does not run civilian hiring and no live employment writes are claimed. No production Neon changes were made.


## Civilian requisition register proposal — 2026-12-13

Added `db/proposals/0287_bp33_civilian_requisition_register.sql` and disposable acceptance test `tests/pkg001/bp33_civilian_requisition_acceptance.sql`. This is a one-seat vacancy register referencing existing BP04 businesses/organisations, with occupation, specialisation, career level, skill and qualification requirements, schedule template, hours, provenance and idempotency. The controlled opening writer accepts only an `npc-director:` actor, checks establishment/business consistency, and does not create an employer, person or employment record. It has no public direct-DML grant; only the controlled command role can execute the writer.

The first disposable PostgreSQL run (49117846741) applied BP03/BP04 prerequisites and proposals 0285/0286 successfully, then caught a mismatch in the declared PostgreSQL function signature used by the 0287 grants. That signature was corrected in commit `7935bdb`, and the acceptance test's privilege-check signature was corrected in `999350f`. The corrected disposable PostgreSQL verification run 49117926173 passed. It applied proposals 0285, 0286 and 0287 in order, verified a new open requisition, verified idempotent replay without duplicate rows, checked restricted table/function privileges, and rejected a non-Director actor. Proposal 0287 is verified in disposable PostgreSQL only; it remains unapplied in production.

This proposal has not been applied to production Neon. The requisition lifecycle still needs controlled fill/withdraw transitions and a candidate-matching provider before it can feed the Simulation Director's one-assignment-per-cycle supervisor.


## Requisition lifecycle and candidate matching — 2026-12-13

Proposal 0287 now includes controlled `fill_civilian_requisition` and `withdraw_civilian_requisition` transitions. Filling requires an existing BP33 employment row whose employer, role, occupation, specialisation, career level, skill/qualification references, work-pattern template and hours exactly match the open requisition. Withdrawal and fill are NPC Director-only, tick-recorded, idempotent transitions; closed requisitions cannot be reopened or switched between terminal states. The transition audit records actor, source, evidence class and recorded tick.

Disposable PostgreSQL run [49118435951](https://github.com/Joshuaogri/saltwater/actions/runs/49118435951) passed after the lifecycle SQL and acceptance tests were added. Tests cover open/replay, matching employment fill/replay, withdrawal/replay, duplicate prevention and restricted command privileges.

Added `runtime/bp33_civilian_requisition_matcher.py`, a small deterministic matching adapter. It consumes an injected open-requisition provider, an injected existing-BP03 candidate provider and BP32 qualification verifier. It filters candidates by required skills, career-level experience floor and verified qualifications, then chooses the least-overqualified eligible candidate with a stable person-reference tie-break. It produces the existing assignment-service payload and creates no people or employer records. The adapter is designed to be passed as the supervisor's `next_assignment` callback.

**Integration boundary:** the actual BP03 candidate-profile provider and BP32 qualification verifier are not yet configured in the live application. The matcher is not a database-backed candidate search, and the requisition fill transition is not yet composed atomically with the employment service. The BP33 focused verification run [49118572306](https://github.com/Joshuaogri/saltwater/actions/runs/49118572306) passed compilation and the complete focused BP33/player test suite, including the new matcher tests. Proposal 0287 remains unapplied to production Neon.



## BP03 identity contract correction — 2026-12-13

The BP33 candidate matcher now requires `person_ref` to be the canonical positive decimal string form of the BP03 `person_id`. This matches the existing read-only `PostgresBP33CanonicalResolver`; descriptive references such as `BP03:PERSON:17` are rejected instead of reaching the resolver and failing later. The injected BP32 qualification verifier now receives the integer BP03 `person_id`, matching the BP33 employment service's verifier contract. Deterministic selection uses the numeric person ID as its final tie-break.

This is a contract correction only. It does not claim a live BP03 candidate-profile provider or a civilian qualification registry exists. The existing BP03 attribute-claim model can hold occupation/skill claims, but does not by itself establish a verified years-of-experience profile. The existing BP32 runtime learner records are in-memory police training records, not a durable general civilian qualification source. The matcher therefore remains an injected integration boundary and must fail closed until authoritative candidate and qualification providers are supplied.



## Read-only BP03 candidate profile adapter — 2026-12-13

Added `runtime/bp33_civilian_candidate_profiles.py` as a read-only adapter over the existing BP03 `sw_people.person_attribute_claim_current` view. It returns only candidates with current, confirmed, high-confidence occupation claims and confirmed skill claims; disputed, reported and low-confidence claims are excluded. The matcher now passes the current simulation tick to this provider.

Important limitation: BP03 migration 0055 has no authoritative years-of-experience attribute. The adapter therefore returns `years_experience=None`, never an invented value. The existing matcher rejects candidates whose experience cannot be established against the requisition's career-level minimum. This means the provider is connected as a safe read-only source, but it cannot yet produce a hireable candidate by itself. BP32's current learner/qualification records are police-training records and are not treated as general civilian qualifications. No BP03 claim data is created or modified by this adapter.



### BP03 PostgreSQL numeric decoding correction — 2026-12-13

The BP03 candidate adapter now accepts PostgreSQL `numeric` confidence values decoded by common drivers as `Decimal`, as well as ordinary numeric values. The test fixture now uses `Decimal` values to exercise the actual database-driver representation. Boolean values remain invalid confidence values. This prevents valid high-confidence claims from being silently excluded by a Python type check.



## Civilian candidate experience and qualification evidence — proposal 0288

Added `db/proposals/0288_bp33_civilian_candidate_evidence.sql` with a single compact BP33 evidence register for both occupation-specific experience and civilian qualifications. It references existing BP03 person IDs; it creates no identities and does not treat police training as a universal civilian credential source.

- Experience records carry a bounded years value and occupation ID.
- Qualification records carry a qualification reference and occupation ID.
- Evidence can be pending, verified or rejected. Only verified evidence is eligible for future candidate matching.
- Verification decisions require an NPC Director actor, a decision tick and a reason; every record retains an evidence reference and provenance class.
- The register is append-only. Corrections use a new superseding evidence record rather than editing history.
- A controlled idempotent writer is executable by the game command role; direct table inserts and public access are not granted.

A disposable acceptance test covers verified experience, verified qualification, pending evidence, idempotent replay, immutable history, rejection of unknown BP03 people and restricted privileges. The proposal is added after 0287 in the disposable PostgreSQL workflow. It is not a production migration and has not been applied to Neon.

**Integration remains pending:** the read-only candidate profile adapter and qualification verifier still need to consume this register, and the live NPC Director must be connected to its authenticated verification path. A recorded evidence reference is provenance, not proof that an external issuer has been contacted; the NPC Director's verified decision is the in-world authority. No hiring is claimed live.



## Verified evidence connected to civilian vacancy matching — 2026-12-13

The read-only candidate profile adapter now reads two canonical sources in one request cycle:
- BP03 confirmed, high-confidence occupation and skill claims, effective by the current simulation tick.
- BP33 candidate evidence records for the same occupation, limited to `verification_status='verified'` and decisions effective by the current simulation tick.

The adapter supplies occupation-specific verified experience and qualification references to the deterministic requisition matcher. It uses the greatest verified experience value rather than summing potentially overlapping periods. Pending and rejected evidence cannot satisfy a requisition. Candidates with unknown experience are safely skipped for career levels requiring a minimum; the matcher no longer risks comparing `None` to a number. Required qualifications must be present in the candidate's verified BP33 evidence before the existing qualification-verifier callback is consulted.

Focused verification: [GitHub Actions run 49119903645](https://github.com/Joshuaogri/saltwater/actions/runs/49119903645) — passed, including provider and matcher tests.

**Remaining boundary:** this is tested code, not live hiring. The production application still needs the restricted read-only BP03/BP33 provider connection, requisition provider, BP32 qualification verifier, BP42 authorization and NPC Director provider wired together. Proposal 0288 remains unapplied to production Neon.


## PostgreSQL requisition-to-hire composition — 2026-12-13

Added a small composition path for civilian hiring:
- `PostgresBP33CivilianRequisitionProvider` reads one open requisition due by the current simulation tick from the BP33 register.
- `PostgresBP33CandidateProfileProvider` reads BP03 occupation/skill claims and BP33 verified experience/credentials.
- `PostgresBP33CivilianQualificationVerifier` rechecks civilian credentials against BP33's verified evidence register. BP32 police-academy awards are deliberately not treated as the civilian credential authority.
- BP04 employer and BP03 person resolution use the restricted read connection; the controlled BP33 employment writer and vacancy-fill transition use the separate `sw_game_command` connection.
- The matcher passes the requisition ID through the assignment. After employment persistence succeeds, the supervisor invokes the controlled `fill_civilian_requisition` transition. If vacancy closure fails after employment persistence, the supervisor reports a safe retry; the employment writer and vacancy transition are idempotent.

The application factory now accepts optional `civilian_employment_read_connect` and `civilian_employment_command_connect` dependencies and composes the supervisor into the existing Simulation Director. It builds BP42 authorisation against that director's policy and adds narrowly scoped NPC Director grants for assignment and persistence. Supplying an already-built supervisor remains supported; the two connection factories cannot be combined with it.

**Deployment conditions:** the read factory must use a least-privilege read-only role; the command factory must use `sw_game_command`. The application does not open either connection during composition. Production hiring remains disabled unless the host explicitly supplies both trusted factories and the proposal schemas are installed. Proposals 0285–0288 remain unapplied to production Neon; no production data was changed.


## NPC Director employer vacancy generation — 2026-12-13

Added a compact staffing planner in `runtime/bp33_civilian_vacancy_generator.py` and connected it to the existing BP33 hiring cycle. It uses the existing fictional BP04 business sector, primary establishment and weekly staff-shift patterns; counts active BP33 employees and open BP33 vacancies; and opens at most one new vacancy per active simulation cycle when the schedule-derived staffing target is not met.

- One baseline occupation is mapped to each of the 15 existing BP04 business sectors. It reuses the 120-role BP33 catalogue, shared skills and existing specialisation list.
- Staffing targets are deliberately simple: 3 for standard daytime businesses, 2 for appointment/on-call services, and 8 for continuous rotating operations.
- BP04 schedule patterns map to the existing BP33 work-pattern templates. They do not create an employee roster or assert an individual shift assignment.
- Only active existing BP04 businesses with a primary establishment and a known schedule pattern are considered. Unknown or inconsistent patterns are skipped rather than guessed.
- The planner never creates employers or people. It creates one-seat vacancies through the controlled `sw_hr.open_civilian_requisition` function and uses deterministic IDs/idempotency keys.
- BP42 separately authorizes the NPC Director's vacancy-opening action. The existing hiring matcher then processes the oldest eligible open vacancy in the same active simulation cycle.

This is fictional NPC world simulation, not a real hiring service. The generator is opt-in with the BP33 supervisor and remains unavailable in production until proposals 0285–0288 are separately authorized and applied and the host supplies the restricted read/command connections. No Neon writes or imports were performed.


### BP04 business growth and lifecycle hand-off — 2026-12-13

Civilian employment is now complemented by a small BP04 lifecycle planner. It can use explicit game-economy signals to propose a business expansion, temporary closure or reopening event. The planner does not infer closure from an empty workforce and does not create a person or business. Economy signal generation and the controlled BP04 event persistence adapter remain separate follow-up work; this module does not make business growth or closures live in the running game.


## Explicit civilian weekly roster validation — 2026-12-13

Added `runtime/bp33_civilian_roster.py` as a compact BP33 domain layer for recurring employee shift slots. It validates explicit day/time intervals against an existing BP33 employment assignment, checks contracted weekly hours, rejects duplicate shift IDs and detects overlapping shifts for the same BP03 person across employers. Adjacent shifts are allowed. Effective tick ranges permit a successor roster to replace an earlier one without a false conflict. Rotating and flexible templates require explicit shift times; the system does not invent them.

This is pure validation logic with focused tests in `tests/test_bp33_civilian_roster.py`; it creates no people, employers, employment records, BP37 events or database rows. It does not yet persist recurring rosters or expose roster-edit commands in the player interface. GitHub Actions run [49124604097](https://github.com/Joshuaogri/saltwater/actions/runs/49124604097) passed compilation and the complete focused BP33/player suite (**156 tests**). No Neon schema or production data was changed.

## Civilian recurring employee shifts — proposal 0289

Added `db/proposals/0289_bp33_civilian_weekly_shift_register.sql` as an additive proposal against the existing `sw_hr.employment` record.

- Stores explicit recurring weekly slots against an existing employment ID; no duplicate person, employer or employment register.
- Uses Monday–Sunday and same-day local minutes (start inclusive, end exclusive); templates never fabricate actual times.
- Effective simulation-tick intervals allow future roster versions without overwriting prior history.
- The controlled writer serializes roster writes per employee, checks active employment, contracted weekly hours and overlap across all of that employee's employers.
- Shift and event records are append-only; identical requests replay idempotently. Direct table writes are revoked from game roles.
- Disposable acceptance covers successful insert/replay, adjacent slots, overlap rejection, contracted-hours rejection, event uniqueness and least-privilege grants.

**Status: disposable PostgreSQL acceptance PASSED in GitHub Actions run `49125345624`; proposal committed to GitHub and NOT applied to Neon.** This is a storage boundary only. It does not yet expose player roster commands, a roster read adapter, automatic shift generation, attendance, or payroll integration.

### Civilian roster persistence adapter

Added `runtime/bp33_civilian_roster_store.py` as a thin adapter over proposal 0289.

- Records one explicit `WeeklyShift` through the controlled database function using bound parameters; it performs no direct table DML.
- Reads the current effective shifts for one employment at a supplied simulation tick and reconstructs the existing domain record.
- Wraps database failures without exposing database error text and validates returned rows.
- Six adapter tests cover bound writes, idempotent replay, safe errors, tick-scoped reads and input validation.

GitHub Actions run `49125526324` passed compilation and the complete focused BP33/player suite: **162 tests passed in 0.074 seconds**. Disposable PostgreSQL schema/writer acceptance passed separately in run `49125345624`.

**Boundary:** the adapter is not yet wired into the live Simulation Director or player command interface. Proposal 0289 remains unapplied to Neon; no production data or schema was changed. The next small step is a read-only player roster command plus an NPC Director-controlled roster creation path, gated behind the approved BP42 policy and the installed database function.

### Player read-only civilian roster command

Connected the existing roster store to the text-first player interface through an optional injected adapter.

- New command: `hr roster <employment-ref> <simulation-tick>`.
- Reads only the requested employment's shifts effective at that tick; it does not advance game time or mutate the roster.
- BP42 checks both the roster-read grant and employment-record read before accessing the store.
- Displays explicit Saltwater-local weekly times and shift IDs; reports an empty roster honestly when no shift is active.
- If the persistent reader is not configured, the command reports that clearly rather than falling back to fabricated or in-memory shift data.

GitHub Actions run `49125921584` passed compilation and the focused BP33/player suite: **165 tests passed in 0.084 seconds**.

**Remaining integration:** the Simulation Director still needs a small authorised roster-planning hook to submit NPC-created explicit shifts through the controlled writer. The player command is read-only; players cannot create or alter NPC schedules. Proposal 0289 remains unapplied to Neon.

### Player roster inspection composition

The existing PostgreSQL player application now composes `PostgresCivilianRosterStore` using only the separately supplied BP33 restricted read connection. The player command receives the reader adapter; it does not receive the command connection or a shift-writing capability.

- Player command: `hr roster <employment-ref> <simulation-tick>`.
- BP42 checks are required for both the BP33 roster-read purpose and the named employment record before the store is called.
- Results are limited to shifts effective at the requested simulation tick and are displayed Monday–Sunday in Saltwater local simulation time.
- If BP33's restricted read connection is not configured, the command reports that the reader is unavailable; it does not silently fall back to unrestricted access.
- Composition test confirms the player reader uses the restricted read connection while the existing NPC hiring supervisor retains the separate command connection.

GitHub Actions run `49126163147` passed compilation and the focused BP33/player suite: **166 tests passed in 0.095 seconds**.

**Remaining boundary:** no NPC shift-creation cycle has been enabled. The NPC Director still needs a trusted source of explicit shift plans grounded in employer opening hours, contract hours and staffing demand. No shift times are fabricated from generic templates. Proposal 0289 remains unapplied to Neon.

### NPC Director explicit civilian roster workflow

Added `runtime/bp33_civilian_roster_supervisor.py` and composed it as an optional supervisor in the shared Simulation Director.

- The provider must return an existing `EmploymentAssignment` plus explicit `WeeklyShift` entries, source reference, evidence class and idempotency-key prefix. It may return no plan; the Director then records nothing.
- The supervisor processes at most one complete roster plan per simulation cycle. It rejects backdated shifts, invalid or inactive assignments, invalid slots, internal overlaps and hours above the employee's contracted weekly total.
- BP42 authorizes the simulation-cycle activity and the specific employment roster write. The Director identity and recorded simulation tick are fixed by the trusted supervisor; the provider cannot spoof them.
- `PostgresCivilianRosterStore.record_roster` writes every slot through the controlled database function on one connection/transaction. Any rejected slot aborts the complete roster write. The database remains the final authority for cross-employer conflicts and active employment.
- The application accepts an optional trusted `civilian_roster_plan_provider`. It is intentionally not enabled by default: no provider is allowed to infer real shift times from generic templates or fabricate employer hours/demand.

GitHub Actions run `49126797979` passed compilation and the focused BP33/player suite: **179 tests passed in 0.089 seconds**.

**Status:** NPC Director roster workflow and application composition are implemented and tested. Actual automatic plan supply remains gated on a trusted provider backed by authoritative employer operating hours, approved staffing demand and the employee's contract. No Neon migration or production data was applied; proposal 0289 remains GitHub-only.


## Civilian roster read-port adapter — 2026-12-13

Added `runtime/bp33_civilian_roster_plan_provider.py`, a small adapter between trusted, read-only BP33/BP04 data readers and the deterministic weekly roster planner. It accepts one existing active employment assignment, explicit employer status and daily operating-hour intervals, plus employee-wide existing shifts. It returns at most one validated plan for the current simulation tick.

The adapter performs no SQL, opens no database connections, creates no staffing demand, and invents no operating hours or shift times. Missing hours or a non-fixed template produce no plan; malformed or unavailable canonical data fails closed. The trusted host must still provide the read callbacks using the restricted database role. It is not enabled by default and is not a claim of live roster generation.

Focused GitHub Actions verification includes the adapter's fail-closed and deterministic-plan tests. Proposals 0019, 0285 and 0289 remain unapplied to production Neon; no production database changes were made.


### Read-only PostgreSQL roster source adapter — 2026-12-13

Added `runtime/bp33_civilian_roster_postgres.py` to supply the existing roster plan provider from canonical records without requiring the host to write SQL callbacks.

- Selects one active civilian employment that has no current/future weekly roster, joined to its canonical BP03 person and BP04 business.
- Reads effective-dated BP04 business opening hours from `sw_property.business_daily_schedule`; closed days are not treated as open, and missing or malformed opening times fail closed.
- Reads all current/future effective BP33 shifts for that person across employers so the planner can reject conflicts.
- Uses only parameter-bound SELECT statements and a trusted connection factory; it creates no employment, staffing demand, shifts or other records.
- Organisation employers can use the BP04 organisation-level weekly operating-hours proposal through the read-only BP33 adapter. The proposal remains GitHub-only until separately authorised for production.
- The existing application's optional `civilian_roster_plan_provider` can receive this adapter; it remains opt-in and does not enable production scheduling by itself.

Added focused fake-connection tests for employment selection, schedule mapping, employee-wide conflict reads, inactive employer preservation, malformed data and safe database errors. The BP33 focused workflow now compiles and runs these tests.

**Boundary:** this adapter requires the BP03/BP04/BP33 schema chain and proposals 0285/0289 to be installed in the target database. It is not connected to the production Neon branch, and no Neon schema or data has been changed. Employer opening hours constrain possible shift times; they do not establish approved staffing demand or prove an individual employee's actual work pattern.


The PostgreSQL adapter now also exposes `create_postgres_bp33_civilian_roster_plan_provider(connect)`, which composes the read port with the existing deterministic planner. The returned callable can be supplied to the application's existing optional `civilian_roster_plan_provider` parameter. It remains opt-in and must be constructed with a restricted read-only connection; no production connection or roster generation is enabled automatically.


### End-to-end NPC Director acceptance — 2026-12-13

Added a full pipeline test in `tests/pkg001/test_simulation_director.py`: canonical employment snapshot -> deterministic BP04-hours-constrained roster planner -> BP33 roster supervisor -> BP42 Director authorisation -> atomic roster-store call. It verifies five explicit shifts are handed to the writer with the fixed `npc-director:main` actor and current simulation tick. The test also verifies the Director's cycle-level employment-process authorisation. The first assertion run exposed a mismatch in the expected planner provenance string; the assertion was corrected to the actual deterministic provenance emitted by the planner.

Latest BP33 focused run: **207 tests passed** in 0.098 seconds, including the Director pipeline test. This verifies the orchestration path with a test store; the separate disposable PostgreSQL workflow verifies the SQL reader and persistence primitives. Production application configuration remains opt-in and no production Neon roster writes have been enabled.


The disposable PostgreSQL acceptance was extended to exercise `PostgresCivilianRosterStore.list_for_employment(...)` against the five shifts persisted by the BP33 weekly-shift acceptance fixture. It confirms the player-facing roster read adapter returns the actual stored week, while the separate NPC planner read still detects the employee-wide cross-employer conflict. Latest disposable PostgreSQL run: **49130265913 — success**.

### Application composition with the real PostgreSQL roster provider — 2026-12-13

Strengthened `tests/pkg001/test_player_application.py`: the application composition test now constructs the actual `create_postgres_bp33_civilian_roster_plan_provider(read_connect)` adapter rather than passing a mock provider. It verifies the application passes that real provider callable into the BP33 roster supervisor, gives the supervisor the separate command connection for writes, and attaches the supervisor to the existing shared Simulation Director. Composition remains lazy; the read connection is not opened during application construction.

GitHub Actions run [49130752749](https://github.com/Joshuaogri/saltwater/actions/runs/49130752749) passed the complete BP33 focused suite: **207 tests passed in 0.071 seconds**. This closes the code-level application-composition test gap. It does not enable production roster generation: host configuration and proposal installation remain explicit deployment gates, and Neon remains untouched.


### BP04 organisation operating-hours bridge — 2026-12-13

Added proposal `db/proposals/0290_bp04_organisation_operating_schedules.sql` and extended the existing read-only BP33 PostgreSQL roster adapter to resolve organisation-employed civilians. The new BP04 register stores one explicit weekly schedule per organisation/day with effective ticks, operating status, open/closed state, whole-day opening/closing times and source provenance.

The BP33 reader now selects either the existing BP04 business schedule or the BP04 organisation-level schedule based on the canonical employment employer reference. Proposal 0290 is tested on disposable PostgreSQL only. Its effective-dated uniqueness permits a new weekly schedule version, while the reader fails closed if overlapping effective rows produce duplicate weekdays. Both paths feed the same deterministic planner and existing roster supervisor; no second planner or roster writer was introduced. Missing/inactive status, missing hours, invalid times and malformed records still fail closed. Organisation-level hours are only a planning constraint; they are not treated as facility-specific hours, approved staffing demand or actual individual shifts.

Added fake-reader coverage for organisation employment and updated the disposable PostgreSQL fixture to create an organisation, its explicit weekly schedule and a BP33 organisation employment record. The disposable PostgreSQL workflow applies proposal 0290 only in its temporary database before exercising the full reader and overlap checks.

**Deployment boundary:** proposal 0290 is a GitHub proposal, not a production migration. It has not been applied to Neon. Business schedule support remains unchanged.

## NPC civilian hiring and staffing-demand boundary — 2026-12-13

Civilian employers, applicants, employees and HR decision-makers are NPCs. The NPC Director owns vacancy generation, candidate matching, qualification checks, hiring, employment persistence and vacancy closure; the player does not operate civilian HR.

The vacancy generator does not treat opening hours alone as proof of staffing need. It uses the canonical BP04 employee band as a minimum staffing floor, plus an explicit fixed BP33 work template. It does not infer an exact workforce size from a band or guess rotating/flexible contract hours.

## Canonical employer staffing demand integration — 2026-12-13

The NPC Director vacancy generator reads the canonical BP04 `business.employee_band` column (for example `1-4`, `5-19`, `20-99`, or `100-499`). Proposal `0291_bp04_business_employee_band.sql` adds this nullable, constrained field to the existing business table so older records without an imported band fail closed. It uses only the lower bound as a minimum staffing floor; it does not convert the band into an invented exact headcount. The previous SQL-side fixed targets based on opening patterns have been removed.

The production composition supplies this deterministic adapter to the generator. A vacancy is eligible only when active employees plus open vacancies are below the canonical band floor. The adapter supplies 40 contracted weekly hours only for the existing fixed standard-day work pattern (the BP33 template is 09:00–17:00, Monday–Friday). Rotating, on-call, appointment-only, malformed, or unknown patterns remain idle until explicit contract hours exist; no hours are guessed.

This reuses the existing BP04 business and schedule tables, adding one constrained field through a GitHub-only proposal. It creates no new database table, people or employers. It opens at most one requisition per simulation cycle and still requires BP42 authorisation. The NPC Director then matches only existing canonical BP03 people against the open requisition. The business registry generator already emits employee bands; the registry-to-database import must populate this new column before real employer records can drive vacancies.

Employer scanning is tick-rotated in bounded 100-business windows across the eligible BP04 registry. This prevents the first 100 business IDs from monopolising vacancy generation after their staffing floors are met. The scan remains one vacancy maximum per NPC Director cycle.
### Disposable PostgreSQL vacancy-generation acceptance — 2026-12-13

Proposal 0291 and a schema acceptance check now verify that `sw_property.business.employee_band` exists and rejects values outside the four registry bands. `tests/pkg001/test_bp33_vacancy_generator_postgres.py` seeds one fictional BP04 business and explicit weekday schedule in disposable PostgreSQL, runs the actual `PostgresBP33CivilianVacancyGenerator`, and checks that one NPC Director requisition is persisted with the expected occupation, entry level, standard-day template and 40-hour week. A repeated cycle confirms the open requisition prevents a duplicate. This is a real PostgreSQL execution, not a mocked cursor test.

**Boundary:** proposal 0291 remains unapplied to production Neon. The existing 10,000-business registry generator emits employee bands, but the production/authoritative BP04 registry import path still needs to map those values into `business.employee_band`; the disposable fixture proves the database/runtime path, not that a live 10,000-record import has occurred.
### Fair NPC candidate selection — 2026-12-13

Candidate matching continues to prioritise the least overqualified eligible experience cohort and requires confirmed BP03 occupation/skill claims plus verified BP33 civilian qualification evidence. Within an equally qualified cohort, selection rotates by simulation tick in stable BP03 person-ID order. This avoids permanently favouring the lowest person ID while keeping same-tick retries deterministic. Person references with leading zeros are rejected as noncanonical. Civilian qualification checks are BP33-owned; BP32 is not the police qualification authority for civilian jobs.
Verification after the candidate-selection and business employee-band changes:
- [BP33 focused verification](https://github.com/Joshuaogri/saltwater/actions/runs/49135098338): **214 tests passed**.
- [Disposable PostgreSQL vacancy generation](https://github.com/Joshuaogri/saltwater/actions/runs/49135098375): **success**; actual BP04 business and schedule produced one persisted BP33 requisition, and a repeated cycle did not create a duplicate.
- [Disposable PostgreSQL schema acceptance](https://github.com/Joshuaogri/saltwater/actions/runs/49134691161): **success** for proposal 0291's employee-band field and constraint.

These checks verify the bounded vacancy-generation and candidate-selection components. They do not prove the 10,000-business registry has been imported into the database or that the entire BP33 blueprint is complete.
### End-to-end NPC hiring acceptance — 2026-12-13

- [Disposable PostgreSQL BP33 hiring workflow](https://github.com/Joshuaogri/saltwater/actions/runs/49136701845): **SUCCESS**.
- The workflow now applies the independent BP02 schema-only domain prefix (versions 1–2) and the global prerequisite migration prefix through BP03 migration 0055 in a disposable PostgreSQL database. It imports no BP02 geography records and performs no production Neon writes.
- `tests/pkg001/test_bp33_civilian_hiring_postgres.py` exercises one complete database-backed path: existing canonical BP03 NPC -> confirmed, effective-dated BP03 occupation/skill claims -> verified BP33 occupation experience and qualification evidence -> open BP33 requisition -> candidate matcher -> BP42-authorised NPC Director employment service -> controlled employment-start function -> controlled requisition-fill function.
- The test confirms the requisition is filled against the persisted employment and the next simulation cycle is idle, with no duplicate hire.
- Proposals 0286 and 0287 now canonicalise skill and qualification arrays (sorted, unique) at both employment and requisition writers. This keeps exact requisition/employment matching stable regardless of input array order.
- [BP33 focused verification](https://github.com/Joshuaogri/saltwater/actions/runs/49136381790): **SUCCESS**, including the supervisor hand-off and typed writer parameter tests.

**Scope boundary:** this verifies one complete fictional NPC hiring transaction in disposable PostgreSQL. It does not materialise the 9,000-resident opening population, import the full employer registry, prove all 120 occupations against live employer demand, or complete BP33 as a whole. BP33 database proposals remain unapplied to production Neon.
### BP03 living-person eligibility gate — 2026-12-13

- [Disposable PostgreSQL end-to-end hiring acceptance](https://github.com/Joshuaogri/saltwater/actions/runs/49136943719): **SUCCESS** after adding a deceased BP03 NPC with otherwise valid occupation, skill, experience and qualification evidence to the fixture.
- `PostgresBP33CandidateProfileProvider` now joins the effective BP03 claim view to `sw_people.population_state` and only returns people with `life_status=1`. A deceased person with valid historical claims/evidence is excluded before matching.
- The same end-to-end test confirms the living NPC is the only candidate returned, receives the job through the controlled writer, and fills the requisition. This is a database-backed eligibility check, not merely a mocked unit test.
- [BP33 focused verification](https://github.com/Joshuaogri/saltwater/actions/runs/49136891797): **SUCCESS** for the profile-provider eligibility query tests.

### Current civilian candidate evidence and supersession — 2026-12-13

BP33 candidate profiles and the final qualification recheck now exclude any verified evidence record that has a successor recorded by the relevant simulation tick. A successor supersedes its predecessor when recorded, regardless of whether the new record is pending, verified or rejected; this prevents an old verified credential from remaining valid while its replacement is awaiting review or has been rejected. A successor recorded in a future tick does not rewrite earlier simulation history.

- Candidate profile reads use the requested world tick and a bound `NOT EXISTS` successor check.
- The final qualification verifier applies the same rule against the canonical current `sw_runtime.state.world_tick`.
- The disposable PostgreSQL hiring acceptance now seeds an otherwise eligible living NPC whose verified qualification is superseded by a rejected record. That NPC retains their occupation and experience profile but has no current qualification and cannot satisfy the vacancy's qualification gate. The living NPC with current evidence is hired; the deceased NPC remains excluded.
- Focused BP33 verification: [run 49137964062](https://github.com/Joshuaogri/saltwater/actions/runs/49137964062) — **SUCCESS**.
- Disposable PostgreSQL hiring/schema acceptance: [run 49137964086](https://github.com/Joshuaogri/saltwater/actions/runs/49137964086) — **SUCCESS**. The evidence proposal and all prerequisite schemas were applied only to disposable PostgreSQL.

No production Neon changes were made. This closes the stale-evidence qualification gap in the tested hiring path; it does not complete BP33's full 120-occupation employer coverage or opening-world population materialisation.


### Vacancy requirements use the canonical occupation catalogue — 2026-12-13

Removed the separate hard-coded sector-to-skill list from the NPC vacancy generator. Each generated vacancy now takes its required skill IDs directly from the selected occupation's `minimum_skills` in the 120-occupation catalogue. This prevents a vacancy from advertising fewer skills than the catalogue requires for that occupation.

- The existing 15 sector-to-baseline-occupation mappings remain compact and unchanged; this step does not pretend every employer has demand for all 120 occupations.
- Unit coverage checks every one of the 15 mapped roles and confirms its vacancy carries the full catalogue minimum-skill set.
- The disposable PostgreSQL vacancy acceptance now checks the persisted, canonicalised skill array as well as the occupation, career level, schedule, hours and NPC Director provenance.
- [BP33 disposable PostgreSQL acceptance](https://github.com/Joshuaogri/saltwater/actions/runs/49138784935): **SUCCESS**; actual BP04 business and schedule produced one persisted vacancy with all four catalogue-required retail skills. A repeated cycle did not create a duplicate.
- [Saltwater fast feedback](https://github.com/Joshuaogri/saltwater/actions/runs/49138785133): **SUCCESS**.
- [BP11 disposable PostgreSQL acceptance](https://github.com/Joshuaogri/saltwater/actions/runs/49138785335): **SUCCESS**.

This is a catalogue-consistency improvement, not full employer-to-occupation coverage. Sector-to-specific-role matching still uses one conservative baseline role per sector until canonical employer activity data supports more specific role demand. No production Neon changes were made.

### Employer activity-to-occupation matching — 2026-12-13

Completed the simple employer matching gap without adding another catalogue or database table. The existing vacancy generator now reads BP04 `business.primary_activity` alongside the existing sector and resolves the activity through 120 transparent, deterministic phrase rules—one for each occupation in the existing 12-sector BP33 catalogue. Examples include restaurant activity → Chef, hair salon → Hairdresser, pharmacy → Pharmacist, port operations → Port operations officer, and software development → Software developer.

- Activity-specific matches take precedence over broad sector defaults.
- Missing or unfamiliar activity descriptions safely fall back to the existing sector baseline; unsupported sectors produce no vacancy.
- Generated vacancies continue to inherit the selected occupation's canonical minimum skills, specialisation and stable occupation ID.
- No employer, person, occupation, skill or database table is created by the matcher.
- The BP33 focused workflow on the resulting main-branch revision passed compilation and **219 tests**.
- The disposable PostgreSQL workflow continues to verify the BP04/BP33 schema and writer path; this change does not apply proposals or data to production Neon.

**Item status: IMPLEMENTED AND FOCUSED-TEST VERIFIED.** This closes the code-level employer-activity-to-occupation matching gap. It does not claim that the full 10,000-business registry has been imported or that every source activity description has been individually reviewed. Remaining population materialisation and production activation remain separate BP33 scope.

## Simple employer staffing demand — 2026-12-13

Implemented a compact staffing-position calculation in `runtime/bp33_civilian_vacancy_generator.py`, using existing BP04 employee bands and BP33 employment/requisition counts.

- **Target:** lower bound of the employer's canonical employee band (for example, `5-19` means a conservative target of 5, not an invented midpoint).
- **Assigned:** count of active BP33 employment records for that employer.
- **Already recruiting:** count of open BP33 requisitions.
- **Still required:** `max(0, target - assigned - open requisitions)`.
- The NPC Director opens at most one vacancy per employer per simulation cycle, only when remaining need is positive and existing work-pattern rules can safely determine hours.
- The default policy uses the canonical employee-band minimum; an injected NPC Director policy may override it. Unknown bands and unsupported shift patterns fail closed.
- Vacancy results expose all four staffing-position values for audit/debugging.

This catalogue-consistency change itself added no employer records, civilian identities or guessed sector-wide staffing totals. BP33 owner migrations 0012–0016 separately installed the civilian HR tables as documented above; full-population employment allocation remains separate.

The bounded vacancy-generation cycle also returns a staffing-position row for every employer in the current 100-employer batch, plus aggregate totals for that batch. Each row reports target, active assigned staff, open vacancies and remaining need. This is a live read/calculation over the existing BP04/BP33 records; it does not claim a full-city result when the cycle is processing only one batch.

