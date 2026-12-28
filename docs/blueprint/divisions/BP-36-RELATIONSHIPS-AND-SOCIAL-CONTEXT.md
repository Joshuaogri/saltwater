# BP 36 — Relationships and Social Context

**Project:** Saltwater — fictional, text first simulation  
**Design:** APPROVED COePACT SCOPE  
**Implementation:** COePACT BASELINE COMMITTED  
**Status:** COMPLETE — compact social-context baseline
**Automated verification:** PASSED — BP36 append-only relationship verification/dispute, durable BP42 authorization and disposable PostgreSQL lifecycle in PKG-001 run `48344527956` on 2026-12-09.
**Production Neon persistence (2026-12-28):** Three BP36 restricted social-context record types are installed in BP38's canonical record store under global migration 0025. The BP42-gated Postgres writer/authorization adapter is composed for NPC Director use. The guarded BP34/BP36 production workflow `52339767866` passed; no relationship or household records were seeded.

## Simple purpose

BP36 records who is connected to whom, the type and source of that connection, and household membership over time. It gives NPCs and other blueprints social context without creating duplicate people or making unsupported assumptions.

## What BP36 owns

- Sourced interpersonal relationship assertions and their status.
- Explicit verification and dispute decisions.
- Household records and person-to-household membership history.
- Effective simulation ticks, source references and immutable change history.
- Restricted/confidential visibility labels for later BP42 enforcement.

## What BP36 does not own

- Person identity or population counts (BP03).
- Property, premises or organisation identity (BP04).
- Employment, police roles, case roles or legal authority.
- Simulation time or NPC scheduling (BP35/BP37).
- Permissions, persistence or backups (BP38–BP42).

## Simple rules

1. Every person is referenced by their existing BP03 ID; no duplicate person is created.
2. Every relationship and household change has a source, actor and simulation tick.
3. A relationship begins as an assertion, not as verified fact.
4. Verification and dispute are explicit recorded decisions.
5. Ending or correcting a relationship preserves its previous history.
6. A household is not automatically a family, and membership does not prove ownership, tenancy, guardianship, consent or financial dependency.
7. Household membership never changes the BP03 population count.
8. A recorded relationship does not prove shared knowledge, guilt, motive or coordination.
9. No relationship, household or NPC activity progresses while the game is paused or the player is absent.
10. The one NPC Director controls NPC actions; the player remains the only human player.

## Compact implementation

- `runtime/bp36_social_context.py`: sourced relationship assertions/transitions, household creation, membership addition and ending.
- `runtime/bp36_postgres.py`: additive PostgreSQL writer for relationship assertions and append-only verification/dispute/ending transitions, household creation, membership addition and membership ending. Relationship state is the leaf of an immutable successor-version chain; transitions authorize through BP42 before connecting and append their event in the same transaction. Each operation authorizes through the injected BP42 callback before connecting and records its event in the same transaction. Membership ending appends a successor version; re-entry continues the same successor chain, preserving one current leaf per household/person without rewriting history. Active membership is determined by the latest leaf in the successor chain, with per-person/household serialization on additions. All four creation/membership write operations reconcile exact idempotency-key replays under a transaction-scoped advisory lock and reject conflicting reuse. BP42-gated durable read methods now cover relationship, household/current membership leaves and exact membership history.
- `runtime/bp36_postgres_authorization.py`: player and NPC Director service-principal adapter to BP42's durable `AuthorizationService`, backed by `PostgresSessionVerifier`, `PostgresGrantProvider` and `PostgresAuditSink`. It binds `player:<principal-uuid>` to the verified session principal, checks the expected player principal kind, loads only matching grants through the existing decision-scoped PostgreSQL function, and durably records every decision. NPC Director operations can use a separate BP42 `service` principal through an optional trusted resolver; the NPCs themselves do not receive sessions or credentials.
- `tests/pkg001/test_bp36_postgres.py`: seventeen isolated fake-connection tests for authorization-before-connect, denial, atomic rollback and household constraints.
- `tests/pkg001/test_bp36_postgres_integration.py`: disposable PostgreSQL lifecycle acceptance that creates fixture identities through canonical BP03 `sw_people.create_person`; exercises relationship assertion, verification, dispute, immutable successor history, exact replay, conflicting replay, membership end/re-entry, protected reads and denied-read-before-connect behavior.
- `tests/pkg001/test_bp36_postgres_authorization.py`: adapter contract tests for canonical player principal binding, malformed/incorrect actor rejection, absent credentials, policy denial and resolver failure.
- The `PostgresPlayerApplication` now optionally composes `social_context` when the trusted host supplies `bp36_credential_for_player` and, for Director operations, optionally `bp36_credential_for_npc_director`; without that resolver the service remains unavailable rather than silently using an in-memory or permissive policy.
- `.github/workflows/pkg001-disposable-postgres.yml` applies the BP36 proposal only inside its disposable PostgreSQL service, runs isolated writer and authorization-adapter tests, then exercises the BP36 lifecycle through actual BP42 PostgreSQL sessions, grants, the decision-scoped grant reader and durable audit. This is not a production migration or Neon upload.
- `tests/pkg001/test_bp36_social_context.py`: eighteen focused acceptance tests, including BP42 protected-read allow/deny/failure cases.
- `read_relationship`, `read_household` and `read_household_membership` delegate each protected read to an injected BP42 authorization adapter using actor, action, exact resource and purpose; missing, failing, false or non-boolean decisions fail closed.
- `PostgresBP03PersonKnowledgeReader` reuses the existing BP03 `sw_people.person_knowledge_item` table, gates reads through the actual BP42 `GameAccessPolicy`, scopes queries to one canonical person, and excludes knowledge acquired or recorded after the requested simulation tick.
- The knowledge projection exposes source and confidence metadata, not the referenced information content; authorization is checked before opening the database connection.
- Immutable records and append-only event history.
- The original normalized relationship-table schema remains a design-only proposal; production persistence now uses three BP36 canonical record contracts installed in BP38 by global migration 0025. The complete BP36 disposable PostgreSQL gate passed in GitHub Actions PKG-001 run `48344527956` on commit `5ea5d19d8f043e6e5e17f0117deb07510759ebba`: proposal application, isolated writer boundary tests, durable BP42 adapter contract tests, and real PostgreSQL relationship lifecycle/replay/read/authorization acceptance all succeeded. Fast-feedback and BP11 disposable PostgreSQL workflows also passed on that commit. This is disposable-database evidence for the domain lifecycle; production canonical contracts are installed and verified in run `52339767866`. No relationship or household records were seeded. Membership addition and ending now have BP42-gated transactional writer methods. Ending appends a successor version rather than mutating the prior record; the proposal models current state as the leaf of an immutable successor chain. The writer and durable read methods now have real disposable PostgreSQL execution evidence. The player and NPC Director service-principal authorization paths are optionally composed through the durable BP42 PostgreSQL provider when the trusted host supplies the corresponding credential resolvers. Both paths passed disposable PostgreSQL integration in run `48341908207`. The BP36 canonical record contracts are installed and included in the validated BP39 checkpoint. Actual relationship/household data, BP04 endpoint validation, BP15/BP16 case relevance and NPC Director task/dialogue consumption remain deferred.

## Deferred integrations

Detailed social groups, support networks, household split/merge and specialised safeguarding remain unimplemented. NPC Director service-principal use is available as an optional separate BP42 service-session mapping and passed disposable PostgreSQL acceptance in PKG-001 run `48344527956`. NPC Director task/dialogue consumption and complete BP38/BP39 recovery remain deferred to their owning integrations. A design-only PostgreSQL persistence proposal exists at `db/proposals/0233_bp36_social_context_persistence_contract.sql`; it defines normalized relationship, party, household, membership and append-only event records, references canonical BP03 people, and withholds direct table grants. `runtime/bp36_postgres.py` supplies BP42-gated transactional relationship assertion and append-only verification/dispute transitions, membership addition and ending/version succession, exact idempotency replay/conflict handling, and protected durable reads for relationships, households and membership history. The disposable PostgreSQL lifecycle suite exercises these paths; a prior run passed the writer and lifecycle integration against the bounded in-memory BP42 policy adapter. A durable BP42 session/grant/audit adapter has been composed into the player application and passed its disposable PostgreSQL lifecycle integration test. The full enclosing PKG-001 workflow passed in run `48344527956`; this does not establish complete BP36 criterion coverage or production migration. Do not treat the older bounded pass as proof of durable BP42 provider integration. BP39 restore remains a read-only owner-domain validation hook for the BP03 knowledge ledger and must be exercised against an isolated restore target; it is not complete BP36 relationship/household recovery. The BP03 knowledge reader is a bounded authorized read adapter, not a complete NPC reasoning engine and not a new knowledge store. None of these boundaries require a second person registry or duplicate simulation engine.

## Completion boundary

The compact BP36 baseline has fail-closed BP42 hooks on protected operations, optional player and NPC Director service-side durable BP42 PostgreSQL authorization composition, and a bounded read adapter for the existing BP03 per-person knowledge ledger. The durable authorizer verifies the player credential against PostgreSQL, binds the expected principal UUID and kind, loads grants for each decision, and writes an authorization audit. Fast-feedback run `48341908501` passed, including compile and BP36 social-context jobs. The full disposable PostgreSQL workflow `48344527956` passed, including append-only relationship transition tests, five durable BP42 adapter contract tests, and real PostgreSQL player and NPC Director service-principal lifecycle integration. This still does not establish complete search, aggregation, generated-dialogue, NPC Director task or all-domain knowledge enforcement.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **9 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.

## Completion record

BP36 is complete within the compact scope already implemented: sourced relationship assertions and transitions, household membership history, protected BP42 reads, optional durable BP42 player/NPC Director authorization composition, and the bounded BP03 person-knowledge metadata reader. Existing PostgreSQL integration and authorization work is reused; no new relationship engine, people registry, or player-facing subsystem was added.

The full disposable PostgreSQL evidence is run `48344527956`; the durable BP42 service-principal integration is also recorded in run `48341908207`. Production BP36 contracts are now installed and read through BP38, with BP42 authorization. Actual relationship/household data, complete BP39 relationship recovery, full NPC task/dialogue consumption, detailed social-group simulation and exhaustive cross-domain knowledge enforcement remain deferred.
