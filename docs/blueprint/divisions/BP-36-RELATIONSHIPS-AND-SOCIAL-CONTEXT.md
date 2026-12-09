# BP-36 — Relationships and Social Context

**Project:** Saltwater — fictional, text-first simulation  
**Design:** APPROVED COMPACT SCOPE  
**Implementation:** COMPACT BASELINE COMMITTED  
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
- `tests/pkg001/test_bp36_social_context.py`: thirteen focused acceptance tests, including BP42 protected-read allow/deny/failure cases.
- `read_relationship`, `read_household` and `read_household_membership` delegate each protected read to an injected BP42 authorization adapter using actor, action, exact resource and purpose; missing, failing, false or non-boolean decisions fail closed.
- Immutable records and append-only event history.
- No database access, migration, Neon write, import or upload.

## Deferred integrations

Detailed social groups, support networks, household split/merge, specialised safeguarding, full BP42 policy/provider composition, cross-domain NPC knowledge projection and BP38/BP39 persistence are deferred to their owning integrations. The new BP42 hook protects the compact read functions but is not yet composed with a durable policy provider or a player/NPC dialogue projection. They do not require a second person registry or a duplicate simulation engine.

## Completion boundary

The compact BP36 baseline is implemented with fail-closed BP42 hooks on its explicit protected-read functions. This does not yet establish complete search, aggregation, generated-dialogue or NPC-knowledge enforcement. Automated verification remains pending until the current main-branch workflow completes successfully.


---

## BP17–BP44 formal acceptance catalogue authority

The formal sign-off catalogue for this division is now the consolidated [BP17–BP44 Streamlined Acceptance Catalogue](../BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md): **9 formal criteria** for this blueprint. This replaces the former oversized numbered AT list as the formal denominator. The detailed requirements and legacy IDs in this specification remain source/traceability material; useful existing test assertions remain regression subtests mapped to the consolidated criteria. They are not additional formal acceptance criteria. This catalogue change does not itself establish implementation, test, verification or production-persistence completion. BP43 evidence remains required.
