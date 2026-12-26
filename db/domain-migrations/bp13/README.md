# BP13 production migrations

BP13 owns the Saltwater crime/non-crime classification catalogue and classification decisions. BP12 remains the owner of incident records; BP14 remains the owner of occurrence generation and hidden causal truth.

## Production installation

**Target:** Saltwater Neon production, database `neondb`, schema `sw_crime`  
**Owner:** `sw_crime_owner` (NOLOGIN, NOINHERIT, non-privileged)  
**Migration ledger:** `sw_crime.bp13_schema_migration`

| Version | Migration | Purpose |
|---:|---|---|
| 1 | `0001_bp13_classification_catalogue.sql` | Native 29 crime categories, 8 non-crime categories and 196 gameplay families |
| 2 | `0002_bp13_classification_decisions.sql` | Append-only decisions, reclassification chain, history/current views and controlled writer |
| 3 | `0003_bp13_owner_security_grants.sql` | Object ownership, default-deny direct DML and command/read grants |
| 4 | `0004_bp13_family_and_hidden_truth_firewall.sql` | Persist optional gameplay family and enforce BP14 hidden-truth exclusion in the database |
| 5 | `0005_bp13_incident_source_projection.sql` | Expose only the BP12 incident identity, category and created tick needed by the BP13 event adapter |

All five migrations are installed in production with SHA-256 source checksums. The ledger is contiguous 5/5.

## Installed catalogue

- 29 crime categories
- 8 non-crime categories
- 196 selectable crime families
- 0 classification decisions seeded

The catalogue rows are BP13-owned reference data. No incidents, occurrence records, people, suspects, NPC actions or player decisions are created by installation.

## Runtime interfaces

- `GET /api/player/crime-classification/catalogue` — authenticated player catalogue and family choices.
- `GET /api/player/incidents/{incident_id}/classification` — authenticated decision history for a BP12 incident.
- `POST /api/player/incidents/{incident_id}/classification` — authenticated player decision/reclassification. Request body: `decision_ref`, `category_code` (nullable), `family_code` (optional), `status`, `reason`, and `supersedes_decision_ref` (optional).
- `PostgresBP13ClassificationService.record_npc_decision` — trusted NPC Director interface for explicit-code classification of incidents or opaque source references.
- BP12's canonical incident-created event handler invokes the BP13 NPC Director adapter. It records an idempotent provisional decision from the explicit BP12 category code only; unknown codes stay unclassified. It does not inspect report narrative or BP14 hidden truth.

The player API verifies the signed-in player principal and active game tick. The service uses the BP42 game-access policy. The database writer enforces canonical BP12 incident references, actor/status/category/family consistency, a single append-only decision chain per source, and a database-level hidden-truth source firewall. The classifier never infers a category from narrative text or determines guilt.

## Security

- `sw_game_command`: SELECT on catalogue/history/current views and the narrow BP12 incident-source projection; EXECUTE on the controlled writer; no direct BP12 table access or BP13 decision-table INSERT/UPDATE/DELETE/TRUNCATE.
- `sw_game_readonly`: SELECT only on catalogue/history/current views.
- `sw_incident_owner`: SELECT only on BP13 history/current views.
- `sw_crime_owner`: owns BP13 objects.
- Public function execution is revoked; the writer is SECURITY DEFINER with a pinned search path.

## Verification and boundaries

The production acceptance test used a transaction-local DO block to create a temporary root decision, a successor/reclassification, a non-crime result and an unclassified result; it checked the current/history views and immutable update rejection, then rolled the entire test back. A subsequent read confirmed zero test decisions remain.

The BP13 code changes add a persistent Postgres service, trusted application composition, automatic BP12 incident-created NPC classification, and authenticated player API routes. A BP13-owned read-only projection grants the game command role access only to the BP12 incident ID, reference, event ID, category code and created tick; it does not grant direct BP12 table access. CI and the hosted API still need to be run/activated before claiming a fully live end-to-end player workflow. No Vercel or Render build/deploy was performed. No simulation time was advanced.
