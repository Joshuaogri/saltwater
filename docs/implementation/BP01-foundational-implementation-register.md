# BP-01 — Foundational Implementation and Acceptance Register

**Project:** Saltwater  
**Division:** BP-01 — Game Identity, Foundations and Governing Rules  
**Initial audit base:** 73a0faf4abbc19fe38295648c51367e8cc58a6ae; implementation changes are committed on the current `main` branch.  
**Updated:** 2026-12-19  
**Branch:** main only  
**Production Neon:** unchanged

## 1. Design disposition

BP-01 version 1.0 is design-complete. It reconciles the approved master framework and fixed BP-01–BP-44 structure with:

- SW-CANON-001: exact population membership, uncapped admission, 9,000 civilian + 500 police opening cohorts and 9,500 opening target with no reserved headroom; one contiguous island city-state and adopted geographic hierarchy.
- SW-CANON-002: Saltwater as the sole primate city and dominant national/international hub.
- SW-UNS-001: mandatory universal naming authority across all 44 divisions.
- The adopted single-human-player model: every other person is an NPC.
- Text-first complete gameplay, one canonical world clock, no offline progression, causal continuity, player agency and exact standalone lowercase `bingo` reveal trigger.
- Fictional-game boundary: real-world legal/compliance/approval requirements are not imported as gameplay gates. External production database writes and permission changes remain subject to the user's explicit approval.

The old BP-01 draft's references to unresolved population membership and foundational geography are now correctly treated as implementation ownership under BP-02/BP-03, not open canon questions.

## 2. Implemented BP-01 contracts and owner integrations

| BP-01 obligation | Existing implementation | Existing test coverage | Current assessment |
|---|---|---|---|
| Machine-readable core canon | `runtime/bp01_foundations.py` | `test_bp01_foundations.py` | Added in this change |
| Exact hidden-truth reveal command, parser and player-only authorization | `runtime/bp01_foundations.py`, `runtime/player_commands.py`, `runtime/application.py`, `runtime/security.py`, `runtime/bp14_case_hidden_truth_revealer.py` | `test_bp01_foundations.py`, `test_player_commands.py`, `test_player_application.py`, `test_authorization.py`, `test_bp14_case_hidden_truth_revealer.py` | Exact trigger, session case selection, case-scoped authorization and default PostgreSQL provider adapter are implemented; the owner SQL function/storage and cross-channel leak coverage remain outstanding |
| One player application and authenticated command gateway | `runtime/application.py`, `runtime/player_command_runtime.py` | `test_player_application.py`, `test_player_command_runtime.py` | Existing |
| Player identity activation and recruit entry | `runtime/player_activation.py`, `runtime/recruitment.py` | `test_player_activation.py`, `test_recruitment.py` | Existing |
| Canonical command parsing and action classification | `runtime/player_commands.py`, `runtime/player_interface.py` | `test_player_commands.py`, `test_player_interface.py` | Existing |
| One authoritative runtime state and absence freeze | `runtime/kernel.py` | `test_runtime_kernel.py`, PostgreSQL runtime-store tests | Existing |
| Causal event intake, idempotency and dispatch | `runtime/event_engine.py` | `test_event_engine.py`, disposable PostgreSQL acceptance | Existing |
| Canonical clock and scheduled processing | `runtime/scheduling.py` | `test_scheduling.py`, disposable PostgreSQL acceptance | Existing; host composition and complete NPC scheduler integration remain open |
| NPC workforce and autonomous dispatch | `runtime/npc_workforce.py`, `runtime/npc_dispatch.py`, `runtime/npc_dispatch_scheduler.py`, `runtime/postgres_npc_dispatch.py` | `test_npc_workforce.py`, `test_npc_dispatch.py`, `test_npc_dispatch_console.py`, `test_postgres_npc_dispatch_integration.py` | Production loads canonical active personnel, excludes the player, and requires active primary post/unit membership plus BP08 availability. It does not create NPCs from vacancies. The opening 500-person police population cohort has not yet been provisioned in live Neon; the new BP06 opening-cohort provisioner consumes 500 existing BP03 person IDs and creates service dossiers only. The separate PKG-001 disposable fixture starts with zero active personnel service rows. Host registration and persistence remain open |
| Population identity, uncapped accounting and person simulation | BP-03 proposals `0010`, `0034`–`0039` | uncapped concurrent admission/reconciliation, residence/household, tier/promotion, routine/movement, knowledge, attribute-claim and 9,500-name SW-UNS disposable acceptance | All listed service and name-preflight tests pass; 9,500-person disposable world provisioning passes; full resident residence/household materialisation and production integration remain open |
| Business minimum and registry integrity | BP-04 business generator/audit | `test_business_registry_generator.py`, `test_bp04_business_registry_audit.py`, business PostgreSQL acceptance | Owner implementation exists; current-head evidence must be refreshed |
| Universal naming | SW-UNS-001 shared registry and adapters | naming Python/PostgreSQL suites | Owner implementation exists; business near-duplicate acceptance still requires current-head confirmation |
| Persistence/recovery | BP-39 recovery implementation | `test_recovery.py`, backup/restore SQL acceptance | Owner implementation exists; current-head evidence must be refreshed |
| Text-first player surface | BP-40 command/workspace/interface | player command, workspace and interface suites | Existing text surface; full gameplay breadth remains in later divisions |

## 3. Verified BP-01 contract test evidence

The dedicated [BP-01 foundational contract test run 0001](../test-evidence/BP01-foundational-contracts-run-0001.md) passed (128 tests). [Run 0002](../test-evidence/BP01-foundational-contracts-run-0002.md) passed 155 tests. The latest [run 0003](../test-evidence/BP01-foundational-contracts-run-0003.md) passed 16 test steps and 156 tests at source commit `6a7ccc6408ce1aa60a43d6e6a362d3d1d6ff7b67`. Run 0003 covers the production personnel-source adapter contract, player exclusion, vacancy boundary, BP08 status and unassigned/recruit handling. This is focused Python evidence. The canonical NPC source integration step also passed in [PKG-001 run 45865031957](https://github.com/Joshuaogri/saltwater/actions/runs/45865031957), proving the opening vacant establishment does not fabricate NPCs or dispatch readiness; that overall workflow remains in progress. Hidden-truth non-leakage, NPC knowledge and live host-composition acceptance remain outstanding.

## 4. Remaining BP-01 verification work

These are real outstanding items; they are not reasons to reopen settled canon:

1. Add end-to-end tests proving hidden culprit identity cannot leak through reports, summaries, search, notifications, generated dialogue, metadata or tool responses before the exact trigger.
2. Add NPC knowledge-history tests proving NPCs cannot know facts without a plausible perception, access or communication path.
3. Prove player questions and information-only commands do not mutate authoritative world state across the full command gateway. A focused player-interface regression now checks the read-only command set against runtime state and event history.
4. Prove player choices are never silently selected or auto-completed, including investigation direction and consequential decisions.
5. Complete the BP15/BP16 case-owned hidden-truth reveal provider and verify that all outward channels preserve the reveal gate.
6. Provision the opening 500 police-subset person identities as canonical BP06 personnel service records without creating duplicate people. The new BP06 opening-cohort provisioner is implemented and its first disposable PostgreSQL acceptance passed in PKG-001 run 45868150806; the 500-person BP03 opening identity candidate seed has been generated from the versioned SW-UNS vocabulary and passed the dedicated disposable PostgreSQL registry preflight on 2026-11-27; person IDs/categories remain unmaterialised pending BP05/BP06 staffing allocation. BP07 career/post appointments and BP08 unit memberships remain to be connected.
7. Wire the recurring NPC dispatch schedule into the actual game-session host, persist and restore NPC deployment/crew state, and prove scheduled work runs while the player is present and freezes during absence.
8. Run the relevant Python and disposable PostgreSQL acceptance suites against the current main commit and retain reproducible evidence.
9. Reconcile every BP-01 acceptance ID to its owner implementation, test and evidence reference; no criterion is marked verified from documentation alone.

Items 1–5 depend partly on BP-15–BP-24, BP-35–BP-42 and their owning services. BP-01 defines the invariant; it must not duplicate those divisions' substantive data models or algorithms.

## 5. BP06 opening cohort provisioning increment

The first disposable acceptance passed in [run 45868150806](../test-evidence/BP06-opening-personnel-cohort-run-0001.md). This is a step-level result, not a full PKG-001 workflow pass.

`db/proposals/0033_bp06_opening_personnel_cohort.sql` adds a one-time, idempotent 500-person linkage from existing BP03 identities to BP06 personnel dossiers. It does not create people, alter population counts, fill authorised posts, or create BP07/BP08 assignments. The disposable acceptance fixture is `tests/pkg001/opening_personnel_cohort_acceptance.sql`; CI applies the proposal only to disposable PostgreSQL. The 500 candidate identity dataset is generated by `runtime/opening_police_person_seed.py` from `data/naming/saltwater-person-naming-v1.json` and committed as [readable JSON](../../data/people/saltwater-opening-police-person-seed-v1.json) and [compressed JSON](../../data/people/saltwater-opening-police-person-seed-v1.json.gz). Build 0001 passed five generator tests; see [evidence](../test-evidence/BP03-opening-police-person-seed-build-0001.md). It contains no person IDs, personnel categories or invented demographic facts. Name reservation and BP03 person-row materialisation remain separate.

## 5.1 BP03 opening police identity candidate seed

The versioned person vocabulary and deterministic candidate generator now produce 500 unique, three-part opening police identity candidates. Internal exact and pg_trgm-compatible near-duplicate screening is applied. Each row has a stable seed reference but no database `person_id`, personnel category, demographic facts or active service status. Names remain unreserved until checked/reserved through the authoritative SW-UNS registry; the candidate dataset is not a production import or a claim that the opening cohort is already provisioned. A dedicated GitHub build workflow persists readable and gzip forms on `main`; PKG-001 also runs its regression tests.

### BP03 identity-registry evidence update (2026-11-27)

The dedicated disposable PostgreSQL workflow [46060309607](https://github.com/Joshuaogri/saltwater/actions/runs/46060309607) passed the 500-person police and 9,000-person civilian SW-UNS candidate identity tests on commit `04ae2929afd8c60ae332251399f8e2e1e01521f5`. The follow-up trigger correction is on `main` as [d1ea709](https://github.com/Joshuaogri/saltwater/commit/d1ea7093d611c2bf8df85eccc90fc4f0b10a27bd); the identity workflow rerun [46060745398](https://github.com/Joshuaogri/saltwater/actions/runs/46060745398) also passed all 500 police and 9,000 civilian tests on that commit. This establishes candidate registry preflight and rollback only, not canonical residence materialisation. BP03 remains in progress.

## 6. Acceptance and release boundary

- Design: **DESIGNED**.
- Implementation: **IN_PROGRESS**.
- Testing: **IN_PROGRESS** — focused BP-01 Python contract suite passed (156 tests across 16 steps in run 0003). The separate PKG-001 run 45865031957 has also passed the canonical NPC source integration step; the overall disposable workflow and remaining cross-division acceptance evidence are still being completed.
- Verification: **BLOCKED** pending the global evidence listed above.
- No production Neon writes, migrations, seeds, grants or permission changes were performed.
- No new BP division or branch was created.

### BP03 residence integration evidence update (2026-11-27)

[SW-DB-001 run 46060435097](https://github.com/Joshuaogri/saltwater/actions/runs/46060435097) passed the integrated BP03 individual-simulation acceptance, BP02 geography package build/import, BP04-01/BP04-02 schema growth measurements and BP03 residence integration acceptance. Python regression passed 28/28. The run is currently provisioning the deterministic opening population and business fixture; 9,000-resident materialisation, tampered replay rejection, idempotency, restore, capacity and final reconciliation remain pending. BP03 remains in progress.


## BP03 Gemini independent review — completed (2026-11-27)

The active-blueprint engineering review [run 46061236478](https://github.com/Joshuaogri/saltwater/actions/runs/46061236478) completed successfully and produced the artifact `gemini-saltwater-project-review-46061236478`. Gemini was explicitly assigned **BP03 — Population and Individual Simulation**. It reviewed 27 changed files across 13 focused slices, including population accounting and historical cap retirement, SW-UNS identity registry, residence and household linkage, individual simulation tiers, routines/movement, knowledge and sourced attributes, candidate identity/dwelling allocation, and the disposable resident materialiser.

The report found **no confirmed defects** in the reviewed BP03 scope. It supports the architectural review of the candidate data and runtime code, but explicitly states that it is independent review evidence—not proof of test execution or live production inspection. Its recommendations include continued disposable integration verification of candidate-to-canonical identity foreign keys and downstream BP06 links. The integrated SW-DB-001 run [46060435097](https://github.com/Joshuaogri/saltwater/actions/runs/46060435097) has passed 25 of 33 PostgreSQL steps; the 9,000-resident materialisation and tampered-dwelling replay rejection are currently running. Resident idempotency, latency, backup/restore, uncapped population concurrency and final reconciliation remain pending. No BP03 completion is claimed, and production Neon remains untouched.


## 7. BP-01 current-main verification update — 2026-12-07

The focused BP-01 workflow was made push-triggered for relevant BP-01 runtime, security, simulation, test and specification changes. It now includes the previously separate central hidden-truth firewall and Simulation Director/NPC dispatch scheduler regression suites, so changes to these foundations cannot silently bypass the dedicated contract gate.

**Current-main run:** [GitHub Actions 47925399996](https://github.com/Joshuaogri/saltwater/actions/runs/47925399996)  
**Source commit:** `7e5fd5663a8270a1a9314726ca6e788bdcc7cbd6`  
**Result:** SUCCESS — all 20 workflow test steps passed, including the four added regression groups:
- central hidden-truth firewall across ordinary information surfaces;
- shared Simulation Director lifecycle and player-presence boundary;
- NPC deployment progression and paused-runtime boundary;
- NPC dispatch assignment schedule integration.

### Confirmed owner integrations

- The trusted PostgreSQL player-application composition creates one shared `SimulationDirector` over the canonical runtime kernel, durable scheduler and optional event engine.
- BP08 roster planning and BP10 NPC patrol schedules are registered on the shared scheduler. BP11 NPC assignment and deployment-progression schedules are registered when the trusted NPC service credentials/services are supplied.
- The Simulation Director refuses to dispatch work when the runtime is paused or the player is absent; it does not advance the canonical clock itself.
- BP03 has a separate passing disposable PostgreSQL knowledge-provenance acceptance ([run 46039675633](https://github.com/Joshuaogri/saltwater/actions/runs/46039675633)). It proves sourced, append-only, time-valid knowledge references and idempotent replay. It is not a complete NPC reasoning/dialogue or hidden-truth isolation proof.
- The central hidden-truth policy gate passes the current BP-01 workflow, but the owner security checklist explicitly classifies full application-route integration as incomplete. A passing policy-unit test is not evidence that every case query, report, notification, search, export, cache, log and AI-context path is physically isolated and gated.

### Remaining blockers — do not mark BP-01 VERIFIED

1. **Case-owned reveal service and route-level isolation:** `hidden_truth_revealer` is an optional injected dependency in the player application. BP15/BP16 still need to supply and test the case-owned provider, with one authorization decision applied to all outward channels and no hidden payload in ordinary projections, telemetry or AI context. The central firewall remains partial.
2. **NPC knowledge use:** BP03 records provenance; BP21/BP35/BP42 must prove that NPC reasoning, dialogue, event handling and access use only acquired knowledge and cannot read global hidden truth. The current BP03 acceptance is not that end-to-end proof.
3. **Opening police lifecycle:** the 500-person candidate cohort and BP06 personnel-dossier provisioner exist, but the canonical person IDs/service records and BP07 career/post appointments/BP08 unit memberships are not yet a fully evidenced, reconciled opening cohort. No production seed is authorised.
4. **Full player agency:** current player-interface and gateway tests cover important read-only and authenticated boundaries. A single end-to-end acceptance across all consequential workflows is still needed to prove no material decision, investigative direction or successful outcome is silently selected or asserted.
5. **Persistent NPC restoration:** scheduler and deployment transitions are integrated into the shared host, and recovery primitives exist. The full restart/restore path for all NPC deployment, crew and schedule state still needs one reproducible integrated acceptance.
6. **47-criterion cross-division traceability:** the BP-01 specification enumerates A01–A08, B01–B08, AC-C01–C07, AC-D01–D06, AC-E01–E08 and AC-F01–F10. Each must map to its actual owner implementation, executed test and evidence, with dependency status. The 20-step BP-01 workflow is focused regression evidence, not a substitute denominator or proof that all 47 criteria pass.

### Current disposition

- Design: **DESIGNED**.
- Foundational implementation: **SUBSTANTIAL; NOT COMPLETE**.
- Focused current-main contract tests: **PASS** (20 workflow steps in run 47925399996).
- Whole BP-01 acceptance: **BLOCKED** by the cross-division items above.
- Production Neon: **unchanged**; no migrations, seeds, imports, grants or writes were made.

This update corrects the earlier register's host-composition wording: the shared Director and recurring owner schedules are already composed in the trusted player application. The remaining issue is end-to-end durable acceptance and the explicitly conditional BP11 credential/service composition, not absence of a Simulation Director.


## 8. Current-main audit checkpoint — 2026-12-19

This checkpoint supersedes the older implementation observations above where current source or runtime inspection differs. It is an audit update, not a completion claim.

### Current source findings

1. **The PostgreSQL reveal adapter is now composed by default, but its owner function is not installed.** `create_postgres_player_application` now supplies `PostgresCaseHiddenTruthRevealer` unless a trusted provider is injected. It calls only `sw_crime.reveal_case_truth(session_id, player_id, case_id)`, never selects the hidden-truth table directly, and validates the returned payload. The verified BP42 session UUID is supplied from the gateway's authorization decision; the database function must independently recheck that session, the player principal and the exact case reveal grant. The required SECURITY DEFINER function, case/occurrence tables, reveal-event record and least-privilege grant are not in the current production schema, so the adapter remains fail-closed there.
2. **Case selection previously vanished between commands.** `PostgresPlayerCommandRuntime` composes a fresh command interface for each request, so the old instance-local selection could not survive `case show` followed by `bingo`. The runtime now shares a session-scoped in-process selection store across those compositions, and the gateway authorizes the exact `hidden_truth/case/<case-id>` resource before dispatch. This store is UI context only, not world data; it resets on runtime restart and must be shared across workers if the host is multi-process. The BP14-backed provider is now composed by default; the reveal remains fail-closed because its owner schemas and restricted SQL function are not installed.
3. **The current hidden-truth firewall test is policy-level, not route-complete.** `tests/pkg001/test_hidden_truth_firewall.py` tests exact-player trigger decisions, ordinary-surface denial and audit-payload separation. It does not exercise every real report, search, notification, dialogue, export, cache, telemetry, error or AI-context route end to end. The four-test file is not sufficient evidence for AC-C05 by itself.
4. **NPC knowledge integration is still bounded.** The current application can compose BP19 interview-source checks through BP03 knowledge and BP42 credentials. That does not prove every NPC reasoning, dialogue, event, investigation and AI-context consumer is restricted to the NPC's acquired knowledge history. AC-C02 remains open pending owner-level end-to-end tests.
5. **The shared Director is more integrated than the older register describes.** Current application composition includes BP16 NPC investigation supervision and the shared Simulation Director. Current Director tests cover BP12/BP16/BP33/BP41 activity and pause/absence gates. This closes the earlier “Director absent from host” wording, but not durable restart/restore acceptance for all NPC schedules, deployments and work state.
6. **Opening police lifecycle is not present in production.** The current production Neon inventory has 30 application tables across `sw_core`, `sw_geo` and `sw_names`; it has no `sw_people` or `sw_police` tables. The committed opening allocation catalogue remains a 500-person candidate/allocation dataset (370 unit-post allocations, 110 rank-gated vacancies and 20 reserves), not production personnel records. No database writes were made.
7. **Production lacks the BP12/BP14/BP15/BP42 reveal dependencies.** The current production Neon inventory has no `sw_incident`, `sw_crime`, `sw_police` case ledger or `sw_auth` security schema. The Python occurrence generator remains database-free and returns a concealed in-memory truth object. The default reveal adapter is now composed in code, but no durable truth can be returned until those owner migrations and the restricted SQL function are implemented. No Neon schema change was made.
8. **Current-main focused BP01 evidence is refreshed.** Dedicated workflow run `50523009805` passed on commit `ceff42bb9d1688ff51b9d4d9f1d96afbfbb0eaaf`; all 21 test steps succeeded, including 319 individual test cases and the session-bound reveal adapter tests. BP42 focused verification run `50523009817` passed 919 tests across 75 steps. BP02 road-travel run `50523009842` and BP41 focused run `50523009816` also passed. These are focused regression results, not whole-blueprint acceptance.
9. **The BP42 gate now exists inside the reveal command itself.** `PlayerCommandInterface._bingo` independently requires `reveal_hidden_truth` for the exact `hidden_truth/case/<case-id>` resource and `player_requested_reveal` purpose before invoking the provider. The authorized gateway binds its already-approved decision and verified session UUID only for that dispatch, avoiding duplicate authorization audit entries. The adapter passes the session UUID, player ID and selected case ID to the owner function, which must revalidate the session/grant at the database boundary. Direct command-interface use without a trusted BP42 callback or verified session fails closed. The production reveal function is still absent.

### Current disposition

- Design: **DESIGNED**.
- Foundational source: **SUBSTANTIAL; NOT COMPLETE**.
- Current-main dedicated BP01 tests: **PASS** (run `50523009805`; 21 steps; 319 tests). BP42 focused: **PASS** (run `50523009817`; 75 steps; 919 tests). BP02 road travel: **PASS** (run `50523009842`). BP41 focused: **PASS** (run `50523009816`).
- Whole BP01 verification: **BLOCKED**. AC-C02, AC-C03/AC-C05, AC-A05 and the durable NPC recovery/player-agency integration remain unverified; the 47-row criterion-to-owner/test/evidence map is still required.
- Production Neon: **unchanged** (12,713,984 bytes; 30 application tables; 4 migration-ledger rows; latest migration 0004). Schemas are `sw_core`, `sw_geo` and `sw_names`; `sw_auth`, `sw_people`, `sw_incident`, `sw_crime` and `sw_police` are absent. Read-only role inventory found `sw_core_owner`, `sw_geo_owner`, `sw_names_owner`, `sw_migration_executor`, `sw_schema_verifier`, `sw_game_command` and `sw_game_readonly`; all are NOLOGIN. `sw_migration_executor` has CREATEROLE and NOINHERIT, with SET memberships for the three installed owner roles; the production manifest also gives it ADMIN OPTION membership for `sw_geo_owner` and `sw_names_owner`. No `sw_auth_owner` or dedicated player-runtime login exists; `neondb_owner` is the available privileged connection identity. No Neon writes, migrations, seeds or imports were performed.
- Vercel: **not used**; no build or deployment was triggered.

The next implementation work must stay within the existing BP01–BP44 ownership model: reconcile FND-07's runtime role contract and provision a least-privilege player-runtime login; install the BP03/BP12/BP14/BP15/BP42 owner schemas and the restricted `sw_crime.reveal_case_truth` function; then complete BP03/BP21/BP35/BP42 NPC knowledge-consumer tests, durable NPC recovery acceptance through BP35/BP37/BP39, and the 47-row criterion-to-owner/test/evidence map. Do not mark BP01 complete while any of these gates is open.
