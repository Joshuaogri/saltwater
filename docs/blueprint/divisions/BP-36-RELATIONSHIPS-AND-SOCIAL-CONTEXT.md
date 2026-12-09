# BP 36 — Relationships and Social Context

**Project:** Saltwater — fictional, text first simulation  
**Design:** APPROVED COePACT SCOPE  
**Implementation:** COePACT BASELINE COMMITTED  
**Automated verification:** PENDING CURRENT WORKFLOW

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
- `runtime/bp36_postgres.py`: additive PostgreSQL writer for relationship assertions, household creation, membership addition and membership ending. Each operation authorizes through the injected BP42 callback before connecting and records its event in the same transaction. Membership ending appends a successor version; re-entry continues the same successor chain, preserving one current leaf per household/person without rewriting history. Active membership is determined by the latest leaf in the successor chain, with per-person/household serialization on additions. All four creation/membership write operations reconcile exact idempotency-key replays under a transaction-scoped advisory lock and reject conflicting reuse. BP42-gated durable read methods now cover relationship, household/current membership leaves and exact membership history.
- `runtime/bp36_postgres_authorization.py`: player-only adapter to BP42's durable `AuthorizationService`, backed by `PostgresSessionVerifier`, `PostgresGrantProvider` and `PostgresAuditSink`. It binds `player:<principal-uuid>` to the verified session principal, checks the expected player principal kind, loads only matching grants through the existing decision-scoped PostgreSQL function, and durably records every decision. NPC Director actor mapping fails closed until a trusted service-principal contract is explicitly added.
- `tests/pkg001/test_bp36_postgres.py`: seventeen isolated fake-connection tests for authorization-before-connect, denial, atomic rollback and household constraints.
- `tests/pkg001/test_bp36_postgres_integration.py`: disposable PostgreSQL lifecycle acceptance that creates fixture identities through the canonical BP03 `sw_people.create_person` service; exercises relationship/household persistence, exact replay, conflicting replay, membership end/re-entry, protected reads and denied-read-before-connect behavior.
- `tests/pkg001/test_bp36_postgres_authorization.py`: adapter contract tests for canonical player principal binding, malformed/incorrect actor rejection, absent credentials, policy denial and resolver failure.
- The `PostgresPlayerApplication` now optionally composes `social_context` when the trusted host supplies `bp36_credential_for_player`; without that resolver the service remains unavailable rather than silently using an in-memory or permissive policy.
- `.github/workflows/pkg001-disposable-postgres.yml` applies the BP36 proposal only inside its disposable PostgreSQL service, runs isolated writer and authorization-adapter tests, then exercises the BP36 lifecycle through actual BP42 PostgreSQL sessions, grants, the decision-scoped grant reader and durable audit. This is not a production migration or Neon upload.
- `tests/pkg001/test_bp36_social_context.py`: eighteen focused acceptance tests, including BP42 protected-read allow/deny/failure cases.
- `read_relationship`, `read_household` and `read_household_membership` delegate each protected read to an injected BP42 authorization adapter using actor, action, exact resource and purpose; missing, failing, false or non-boolean decisions fail closed.
- `PostgresBP03PersonKnowledgeReader` reuses the existing BP03 `sw_people.person_knowledge_item` table, gates reads through the actual BP42 `GameAccessPolicy`, scopes queries to one canonical person, and excludes knowledge acquired or recorded after the requested simulation tick.
- The knowledge projection exposes source and confidence metadata, not the referenced information content; authorization is checked before opening the database connection.
- Immutable records and append-only event history.
- The schema remains a design-only proposal, not a production migration. The initial disposable PostgreSQL lifecycle gate passed in GitHub Actions run `48338053033` (commit `f27a7c8cae188513442ad84746e5d87e768923aa`) using the compact in-memory BP42 policy. A stricter follow-up now replaces that test authorization with real BP42 PostgreSQL sessions, grants, matching-grant reader and durable audit; its result is pending. No production Neon write, import or upload has occurred. Membership addition and ending now have BP42-gated transactional writer methods. Ending appends a successor version rather than mutating the prior record; the proposal models current state as the leaf of an immutable successor chain. The writer and durable read methods now have real disposable PostgreSQL execution evidence. The player authorization path is now optionally composed through the durable BP42 PostgreSQL provider when the trusted host supplies a credential resolver. Its new real-database integration run is pending. NPC Director service-principal mapping, production migration, BP39 restore, BP04 endpoint validation, BP15/BP16 case relevance and NPC Director task/dialogue consumption remain unverified.

## Deferred integrations

Detailed social groups, support networks, household split/merge, specialised safeguarding, NPC Director service-principal mapping, NPC Director task/dialogue consumption, and BP38/BP39 recovery remain deferred to their owning integrations. A design-only PostgreSQL persistence proposal exists at `db/proposals/0233_bp36_social_context_persistence_contract.sql`; it defines normalized relationship, party, household, membership and append-only event records, references canonical BP03 people, and withholds direct table grants. `runtime/bp36_postgres.py` now supplies BP42-gated transactional creation for relationship assertions and households. Membership writes, transition/version records, durable authorized reads, idempotent replay reconciliation, real PostgreSQL acceptance and BP39 restore remain outstanding. The BP03 knowledge reader is a bounded authorized read adapter, not a complete NPC reasoning engine and not a new knowledge store. `bp36_bp03_knowledge_restore_validator` supplies a read-only BP39 owner-domain restore gate for BP03 knowledge chronology and source-event integrity at a specified checkpoint tick; it must be invoked against an isolated restore target. They do not require a second person registry or a duplicate simulation engine.

## Completion boundary

The compact BP36 baseline has fail-closed BP42 hooks on protected operations, an optional player-side durable BP42 PostgreSQL authorization composition, and a bounded read adapter for the existing BP03 per-person knowledge ledger. This does not yet establish complete search, aggregation, generated-dialogue, NPC Director service-principal authorization, NPC Director task or all-domain knowledge enforcement. The expanded durable-BP42 integration is awaiting its current main-branch workflow result.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **9 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.
