# BP06 police-personnel core migration stream

This is an independent BP06-owned migration stream. It does not replay the
historical global migration sequence or modify BP01–BP05 migration ledgers.

## 0001 scope

Installs six durable BP06 record families in the existing `sw_police` schema:

- personnel dossier linked to the canonical BP03 `sw_people.person` identity;
- service engagements with effective-tick intervals and one-active-primary guard;
- append-only service events;
- append-only service-number history (former numbers remain reserved);
- controlled service-number replacement using the installed production table contract, with command-only execution and idempotent replay;
- effective-dated personnel supervision links;
- metadata-only personnel-file reference index (the source document remains with
  its owning division).

No schema is created. No person is inserted or changed. No BP03 population
qualification, counter, residence or identity data is written. No BP05 post,
rank, position or hierarchy row is changed. All personnel and engagement tables
start empty.

## 0004 production-schema adaptation

`0004_bp06_production_service_number_replacement.sql` adapts PERS-006 to the live
production schema. It records the change in the existing immutable
`personnel_service_event` and `service_number_history` tables, uses the existing
service-number projection trigger, and uses the history source reference as its
idempotency anchor. It deliberately does not add a `sw_core.event_type` or assume
that `personnel_service_event` has an `event_id` (neither exists in the installed
production contract). The writer is executable by `sw_game_command` only.

The migration is forward-only; it does not rewrite the three checksummed
production migrations already recorded in Neon. The opening-cohort provisioner
continues to accept either the installed three-migration baseline or the
four-migration baseline because cohort creation depends only on migrations
0001–0003; migration 0004 is an independent service-number capability.

## Deliberately deferred

Authentication principal FKs, BP03 population-qualification synchronization,
BP05 command delegation, BP07 career, BP08 unit deployment, BP31 conduct
outcomes, BP32 qualifications, BP33 recruitment/HR/leave, BP35 event integration,
BP37 clock semantics and BP42 permission enforcement are not stubbed. Their
historical proposal SQL is retained as source evidence and will be integrated
only against authoritative owner contracts.

## Ownership and execution

The physical schema remains owned by `sw_police_owner`. BP06 objects are
created under the dedicated `sw_police_personnel_owner` role, with only the
schema and BP03 foreign-key privileges required by this migration. The local runner is read-only by default. Disposable PostgreSQL validation is
supported, and production application is exposed only through the manual BP06
guarded production Neon restore workflow. That workflow defaults to read-only
preflight; applying requires its explicit boolean confirmation, an exact
database-size baseline, an approval reference and a hard growth ceiling. The
runner independently enforces the exact neondb target and growth limit. The
migration batch and BP06 ledger rows commit atomically.

The migration is intentionally structural: no 500-person cohort, no new BP03
people, no service appointments, no vacancy filling, and no player/NPC career
creation.


## Production boundary

The production workflow installs only the six empty BP06 structural record
families and the BP06-local checksum ledger. It does not import the 500-person
cohort, create BP03 identities, alter the 9,000-resident population, fill BP05
posts, or create BP07/BP08 career and deployment records. Those are separate
owner-domain integrations and approvals.


## Additive production service-number migration

The guarded workflow `.github/workflows/bp06-production-restore.yml` now targets the existing production baseline rather than the retired empty-core restore. Its read-only preflight requires the verified 9,500-person world and existing 500-person BP06 cohort, confirms BP06 ledger versions 1–3, and checks the exact database-size baseline. Its apply switch defaults to false and the migration runner applies only unapplied migration 0004. The operation adds no people, personnel, appointments or cohort rows. The postflight verifies the command-only writer, BP06 ownership, narrow runtime lock privilege and unchanged 500-person cohort.
