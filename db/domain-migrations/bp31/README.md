# BP31 professional-standards case and finding interface

## Migrations

- `0001_bp31_minimum_professional_standards_interface.sql` creates the
  complaint/matter, allegation, investigator-assignment and final-finding
  records; idempotent case-management writers; active BP06 supervision-conflict
  screening; immutable records; and the downstream finding-reference view.
- `0002_bp31_bp07_finding_reader_grant.sql` grants the BP07 career owner
  SELECT on the downstream view only.
- The view exposes final finding outcome, subject, standard and provenance.
  It does not expose complaint narratives or evidence material to BP07.
- Game command can invoke BP31 case-management functions but has no direct
  table access. Read-only can read only the downstream view. BP07 career owner
  can read only the downstream view.
- BP31 owns its schema and case records. BP03 owns identities, BP06 owns
  personnel/supervision, BP37 owns time, and BP35/core owns simulation events.

## Disposable validation and production boundary

The guarded runner creates the owner-controlled schema before applying
migration 0001. Its preflight therefore checks for pre-existing domain tables,
not the expected schema itself. The BP31 disposable workflow installs BP07's
500-person career foundation, applies BP31 0001/0002, runs the acceptance suite,
and verifies the ledger read-only.

## Production boundary

BP31 schema is absent from Neon production at the latest read-only audit
(ledger 0/2). Migrations 0001/0002 and the disposable workflow in this branch
are not yet production-installed. No production matters, allegations,
investigator assignments or findings are created by these migrations.

The case-management writers require a running, player-present runtime and
active BP06 personnel. The investigator and independent screener must be
different people, matter participants are excluded, and active BP06
supervision conflicts prevent assignment. Findings are allegation-specific,
reasoned and immutable.

The BP31 downstream view is evidence for BP07 eligibility review; it does not
by itself impose a promotion ban or determine career consequences. BP07 must
apply its own BP30/BP42 decision and permission gates. Synthetic test matters
are created only in disposable PostgreSQL and never copied to production.

## Production Neon installation — 2026-12-26

**Installed and independently verified in production Neon:** BP31 migrations 0001/0002 are recorded in `sw_professional_standards.bp31_schema_migration` (2/2). The schema and its four owner tables plus downstream finding-reference view are owned by `sw_professional_standards_owner`. The four game-command writer functions are executable by `sw_game_command`; direct matter-table reads remain denied to both game roles; `sw_game_readonly` and `sw_police_career_owner` receive only the downstream finding-reference view. Migration checksums match the current `main` SQL files. No matters, allegations, investigator assignments or findings were seeded (all counts zero). Database size increased from 156,131,328 to 156,532,736 bytes (401,408 bytes, approximately 0.38 MiB), below the runner's 2 MiB growth ceiling.
