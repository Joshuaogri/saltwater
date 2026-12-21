# BP07 Police Career Progression and Workforce Management

## Release 1 — career foundation (production installed)

The first BP07 release is compatible with the installed BP05/BP06 contracts. It creates:

- one career episode per BP06 personnel dossier;
- append-only career event history;
- append-only rank assignment history, constrained to BP05 rank definitions;
- append-only post appointment history, constrained to BP05 authorised posts;
- deterministic, idempotent opening-career materialisation.

Opening materialisation requires exactly 500 BP06 personnel and 500 active primary engagements. It creates 500 episodes and 500 opening events. The career track is derived only from BP06 category: sworn officer, reserve, or civilian. The BP07 opening-career materialiser itself assigns no rank or post. A separate BP06-owned, policy-pinned writer subsequently recorded the initial substantive Constable baseline for 398 sworn officers and 20 reserves; civilians remain unranked and all posts remain vacant. No promotion, transfer, retirement, or succession decision is invented.

## Release 2 — read models

Migration 0002 adds two read-only runtime views:

- sw_police.v_career_profile: one row per career episode with BP06 dossier/service fields and optional current rank/post assignment.
- sw_police.v_career_timeline: append-only career events joined to the owning personnel dossier.

Both views are owned by sw_police_career_owner, have SELECT granted to the game command and read-only roles, and expose no write privileges.

## Workflow enablement boundary

Promotion and acting-rank decisions require BP30 authority and BP42's installed identity/session/permission schema. BP42 has no verified production principal, session or permission-grant records yet, so restricted decisions remain fail-closed. Unit transfer and post-vacating require BP08 unit interfaces. Retirement checks now have BP06's installed current-service projection and BP37's installed tick-to-date reader. They remain disabled until a BP30-approved active BP37 calendar configuration and verified BP42 player session/permission grant are available. Command succession requires BP05 chief-term lifecycle records. Professional-standards eligibility requires BP31. The BP37 schema and date reader are installed, but no production calendar has been registered or activated. BP30 authority tables remain empty; BP06 current-service projection and controlled service-transition writer are installed. BP42 schema and permission reader are installed, but verified production principal/session provisioning is absent. BP08 unit, BP31 findings, BP32 qualifications and BP05 Chief-term interfaces remain absent. None is replaced with placeholder grants or text-only authority.

The foundation and read models are not the full requested BP07 operational completion. Do not describe live promotion, transfer, retirement, or succession as enabled until their owning interfaces are integrated, validated, and tested against production records.

## Ownership and execution

- Schema: existing sw_police, owned by sw_police_owner.
- BP07 objects: sw_police_career_owner.
- BP07 ledger: sw_police.bp07_schema_migration.
- BP07 migrations are independent of BP05/BP06 ledgers and do not replay historical global migrations.
- Read-only verification is the default. Production application requires exact target, checksum verification, owner-role membership, explicit approval reference and a hard storage-growth ceiling.
