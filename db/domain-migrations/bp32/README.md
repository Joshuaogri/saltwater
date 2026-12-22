# BP32-owned qualification and assessment migrations

BP32 is the sole owner of qualification definitions, assessment outcomes, qualification award authority and opening-baseline qualification evidence. The source proposals remain preserved under `source-proposals/`; the numbered files in this directory are the reconciled owner migration stream.

## Ordered chain

1. `0001` — BP32 award authority and validator. The historical proposal's trigger on the BP06-owned qualification table is deliberately removed from this BP32 migration.
2. `0002` — controlled versioned qualification definitions and awards.
3. `0003` — exact award-to-definition binding.
4. `0004` — controlled publication through the BP06 qualification-reference writer.
5. `0005` — immutable assessment outcome and passing-assessment gate.
6. `0006` — final NPC Director assessment-authority contract.
7. `0007` — one-time opening-baseline qualification evidence.
8. `0008` — expose the BP32 verified-award validator to the BP06 personnel owner only.

## Provider-owned prerequisites and integration order

- BP05 `0013` grants BP32 owner schema visibility on `sw_police`.
- BP06 `0011` grants BP32 read/reference access to canonical personnel and execute-only access to the BP06 qualification writer.
- BP30 `0004` grants BP32 REFERENCES on governance decisions and execute-only access to the BP30 decision-authorisation reader.
- BP37 `0005` grants BP32 read-only access to the canonical runtime tick.
- Apply BP32 `0001–0008` with `scripts/migrate_bp32.py`.
- Then apply BP06 `0013`, which BP06 owns: it attaches the BP32 validator to the BP06 qualification-reference table. BP32 must not create triggers on BP06-owned tables.

The BP32 owner role `sw_training_owner` must be pre-provisioned as NOLOGIN, NOINHERIT and non-privileged. Provider grants must be installed by their owning migration streams. The runner is read-only by default; disposable apply requires `--apply --allow-disposable`. Production requires separate explicit authorisation, the exact `neondb` target and a measured growth ceiling.

No qualification definitions, awards, assessments or opening-baseline evidence are seeded by the migrations. The disposable workflow uses isolated upstream contract fixtures and verifies controlled registration, passing-assessment gating, BP06 publication, idempotent replay, append-only history, and private ACLs. It does not substitute for the later BP08/BP33 integration or production C09 acceptance.
