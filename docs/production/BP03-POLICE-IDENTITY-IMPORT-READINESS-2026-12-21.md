# BP03 opening police identity import readiness — 21 December 2026

## Purpose

This is the prerequisite identity materialisation for BP06's opening 500-person personnel cohort. It creates 500 canonical BP03 people and reserves their canonical names through the BP01 owner function. It does not create BP06 dossiers or fill BP05 posts.

## Source reconciliation

- 500 police candidate identities, refs SWPSEED-000001–SWPSEED-000500.
- BP03 high-level category split: 418 sworn and 82 civilian.
- 34 Academy staff are part of the 82 civilians and map to candidate refs 419–452.
- The BP06 refinement later marks 20 of the 418 sworn candidates as reserves.
- The 500 police names were compared with the live active BP01 person-name registry using sw_names.normalize_name and sw_names.similarity: 0 exact collisions and 0 near collisions above 0.90.
- db/seed/bp03_opening_police_identity_materialisation.sql embeds the same 500 records as the canonical seed and has a production-only database-size, approval and growth guard.

## Production workflow

.github/workflows/bp03-production-police-identity-import.yml is manual dispatch only and defaults to no import. Its read-only preflight verifies:
- Neon database, role and PostgreSQL 18;
- exact database-size baseline;
- 9,000 people, 9,000 current residences and population counter 9,000;
- 524 BP05 authorised posts;
- no existing police source refs or active police-service identities;
- 9,000 active BP01 person-name reservations;
- no exact or near name collisions;
- runtime tick-zero/bootstrap-open state;
- BP03 and BP01 owner functions and the exact embedded seed checksum.

Only a separate workflow confirmation enables import. The SQL then requires the neondb_owner session to assume sw_people_owner, receives the exact expected database bytes, maximum growth and approval reference, and verifies the growth ceiling inside its transaction. It is idempotent for the exact complete 500-person cohort and rejects partial cohorts.

## Production status

The current production Neon baseline remains 9,000 people and 9,000 residences; the 500 police identities have not been imported. No BP03 or BP01 production writes have been made. If BP06 schema restore runs first, the BP03 workflow's default byte-size baseline must be replaced with the exact current value from a fresh read-only check.
