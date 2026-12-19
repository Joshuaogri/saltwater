# BP03 runtime SQL-to-production privilege mapping — 2026-12-19

Target repository: `Joshuaogri/saltwater`, branch `bp03-clean-schema-integration`.
Production target: project `misty-breeze-20463094`, branch `br-small-frog-bdu9xqr9`, database `neondb`.
This is a static source review plus read-only production catalog comparison. No production writes or permission changes were made.

## Source files reviewed

- `runtime/postgres_npc_action_population.py`
- `runtime/bp33_civilian_candidate_profiles.py`
- `runtime/bp33_civilian_employment_postgres.py`
- `runtime/bp33_civilian_roster_postgres.py`
- `runtime/chief_selection_store.py`
- `runtime/recruitment.py`
- `runtime/postgres_academy_recruitment.py`

The BP03/BP33/NPC files reference canonical schemas `sw_bp03`, `sw_hr` and `sw_property`, along with `sw_police` and `sw_player`. The production snapshot audited on this date has no `sw_bp03`, `sw_hr`, or `sw_property` schema; it still has legacy `sw_people`. Therefore these branch sources cannot be used as proof that the current production runtime needs write privileges on the similarly named legacy relations.

The reviewed sources contain numerous SELECT statements and database cursor executions. The static scan identifies relation references, but does not reliably classify every dynamic SQL path, function side effect, or indirect call. In particular, it is not enough evidence to revoke privileges or to label individual production grants unnecessary.

## Reconciliation conclusion

The production role currently has effective INSERT/UPDATE/DELETE on 67 base tables and 8 views (75 relations), with SELECT on 76 relations. The source branch's BP03 runtime is ahead of the production schema namespace. A trustworthy least-privilege allowlist must therefore be built against the exact deployed runtime commit and its configured SQL paths, not merely against the BP03 development branch.

The next required evidence is:
1. Identify the exact deployed runtime source revision and entrypoints used by production.
2. Inventory all SQL statements and database function calls reachable from those entrypoints.
3. Map each write to the live production relation or SECURITY DEFINER function, including indirect effects.
4. Compare that proven write set to the 75 writable production relations.
5. Prepare a proposed GRANT/REVOKE diff for review only; do not apply it without explicit authorization.

## Cutover impact

This audit does not resolve the schema-only dump or the 123 unaccounted migration identities. BP03 production cutover remains blocked. No production schema, data, migration ledger, ownership, or privileges were changed.
